"""
Günlük BEFAS (EMK — Emeklilik Yatırım Fonları) veri aktarım servisi.
2026 TEFAS JSON API'sini pytefas üzerinden kullanır (fonGnlBlgSiraliGetir).
Önerilen çalışma zamanı: iş günleri 19:30 (Europe/Istanbul).
"""
import os
from datetime import date, timedelta
import psycopg2
from psycopg2.extras import execute_values
from dotenv import load_dotenv

load_dotenv()


def _tr_upper(text: str) -> str:
    return (text or "").replace("i", "İ").replace("ı", "I").upper()


def infer_category(name: str) -> str:
    n = _tr_upper(name)
    if any(k in n for k in ("ALTIN", "KIYMETLİ MADEN", "KIYMETLI MADEN", "GÜMÜŞ", "GUMUS")):
        return "Altın"
    if any(k in n for k in ("PARA PİYASASI", "PARA PIYASASI", "LİKİT", "LIKIT", "KISA VADELİ", "KISA VADELI")):
        return "Para Piyasası"
    if any(k in n for k in ("YABANCI", "TEKNOLOJİ", "TEKNOLOJI", "GLOBAL", "S&P", "NASDAQ")):
        return "Yabancı"
    if any(k in n for k in ("DIŞ BORÇLANMA", "DIS BORCLANMA", "EUROBOND")):
        return "Dış Borçlanma"
    if any(k in n for k in ("HİSSE", "HISSE", "BIST", "PAY")):
        return "Hisse"
    if "KATILIM" in n:
        return "Katılım"
    return "Değişken"


def fetch_daily_befas_rows(target_date: date) -> tuple[date, list[dict]]:
    """
    pytefas kullanarak son iş gününe ait EMK (BEFAS/BES) fon fiyatlarını çeker.
    Hafta sonu veya resmi tatilde veri yoksa 7 gün geriye kadar tarar.
    """
    from pytefas import Crawler

    crawler = Crawler()
    for offset in range(7):
        d = target_date - timedelta(days=offset)
        ds = d.strftime("%Y-%m-%d")
        try:
            df = crawler.fetch(ds, columns="info", kind="EMK")
        except Exception as exc:
            print(f"[{ds}] TEFAS isteği başarısız: {exc}")
            continue
        if df is not None and len(df) > 0:
            rows = []
            for rec in df.to_dict(orient="records"):
                code = str(rec.get("fund_code", "")).strip().upper()
                price = rec.get("price")
                if not code or price is None:
                    continue
                name = str(rec.get("fund_name", "")).strip() or code
                company = name.split(" ")[0] if name else "Emeklilik"
                rows.append(
                    {
                        "fund_code": code,
                        "fund_name": name,
                        "company_name": company,
                        "category": infer_category(name),
                        "unit_price": float(price),
                        "investor_count": int(rec["investor_count"]) if rec.get("investor_count") else None,
                        "total_value": float(rec["portfolio_size"]) if rec.get("portfolio_size") else None,
                    }
                )
            if rows:
                return d, rows
    return target_date, []


def upsert_prices_and_ranks(conn, price_date: date, rows: list[dict]):
    if not rows:
        print("Aktarılacak yeni BEFAS kaydı bulunamadı.")
        return
    with conn.cursor() as cur:
        # Yeni fonları ana tabloya otomatik ekle / adını güncelle
        execute_values(
            cur,
            """
            INSERT INTO funds (code, name, company_name, category, is_befas_open)
            VALUES %s
            ON CONFLICT (code) DO UPDATE SET
              name = EXCLUDED.name,
              category = EXCLUDED.category,
              updated_at = NOW()
            """,
            [(r["fund_code"], r["fund_name"], r["company_name"], r["category"], True) for r in rows],
        )

        # Günlük fiyatları ekle / güncelle
        execute_values(
            cur,
            """
            INSERT INTO fund_prices (fund_code, price_date, unit_price, investor_count, total_value)
            VALUES %s
            ON CONFLICT (fund_code, price_date) DO UPDATE SET
              unit_price = EXCLUDED.unit_price,
              investor_count = EXCLUDED.investor_count,
              total_value = EXCLUDED.total_value
            """,
            [
                (r["fund_code"], price_date, r["unit_price"], r["investor_count"], r["total_value"])
                for r in rows
            ],
        )

        # 30/90/365 günlük getiriler ve kategori içi yüzdelik dilim hesabı
        cur.execute(
            """
            WITH calc AS (
              SELECT
                today.fund_code,
                f.category,
                ROUND(((today.unit_price - p30.unit_price) / NULLIF(p30.unit_price, 0)) * 100, 2) AS r30,
                ROUND(((today.unit_price - p90.unit_price) / NULLIF(p90.unit_price, 0)) * 100, 2) AS r90,
                ROUND(((today.unit_price - p365.unit_price) / NULLIF(p365.unit_price, 0)) * 100, 2) AS r365
              FROM fund_prices today
              JOIN funds f ON f.code = today.fund_code
              LEFT JOIN LATERAL (
                SELECT unit_price FROM fund_prices
                WHERE fund_code = today.fund_code AND price_date <= %s - INTERVAL '30 days'
                ORDER BY price_date DESC LIMIT 1
              ) p30 ON TRUE
              LEFT JOIN LATERAL (
                SELECT unit_price FROM fund_prices
                WHERE fund_code = today.fund_code AND price_date <= %s - INTERVAL '90 days'
                ORDER BY price_date DESC LIMIT 1
              ) p90 ON TRUE
              LEFT JOIN LATERAL (
                SELECT unit_price FROM fund_prices
                WHERE fund_code = today.fund_code AND price_date <= %s - INTERVAL '365 days'
                ORDER BY price_date DESC LIMIT 1
              ) p365 ON TRUE
              WHERE today.price_date = %s
            ),
            ranked AS (
              SELECT
                fund_code, r30, r90, r365,
                ROUND(((1 - PERCENT_RANK() OVER (PARTITION BY category ORDER BY r30 NULLS LAST)) * 100)::numeric, 2) AS rank_pct
              FROM calc
            )
            UPDATE fund_prices fp
            SET
              ret_30d_pct = r.r30,
              ret_90d_pct = r.r90,
              ret_365d_pct = r.r365,
              category_rank_pct = r.rank_pct
            FROM ranked r
            WHERE fp.fund_code = r.fund_code AND fp.price_date = %s
            """,
            (price_date, price_date, price_date, price_date, price_date),
        )
    conn.commit()


if __name__ == "__main__":
    db_url = os.environ["DATABASE_URL"]
    effective_date, data = fetch_daily_befas_rows(date.today())
    if not data:
        print("BEFAS verisi alınamadı, mevcut kayıtlar korundu.")
        raise SystemExit(0)
    with psycopg2.connect(db_url) as connection:
        upsert_prices_and_ranks(connection, effective_date, data)
    print(f"{len(data)} BEFAS fon fiyatı güncellendi ({effective_date}).")
