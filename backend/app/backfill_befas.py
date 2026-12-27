"""
Tek seferlik / isteğe bağlı geçmiş BEFAS (EMK) veri doldurma (backfill) servisi.
Belirtilen gün sayısı kadar geriye gidip fund_prices tablosunu doldurur ve
en güncel tarih için 30/90/365 günlük getiriler ile kategori sıralamasını hesaplar.
"""
import os
import time
from datetime import date, timedelta

import psycopg2
from psycopg2.extras import execute_values
from dotenv import load_dotenv

from ingest_befas import infer_category

load_dotenv()


def _normalize_df(df) -> list[dict]:
    if df is None or len(df) == 0:
        return []
    rows = []
    for rec in df.to_dict(orient="records"):
        code = str(rec.get("fund_code", "")).strip().upper()
        price = rec.get("price")
        raw_date = rec.get("date")
        if not code or price is None or raw_date is None:
            continue
        pdate = str(raw_date)[:10]
        name = str(rec.get("fund_name", "")).strip() or code
        company = name.split(" ")[0] if name else "Emeklilik"
        inv = rec.get("investor_count")
        psize = rec.get("portfolio_size")
        rows.append(
            {
                "fund_code": code,
                "fund_name": name,
                "company_name": company,
                "category": infer_category(name),
                "price_date": pdate,
                "unit_price": float(price),
                "investor_count": int(inv) if inv not in (None, "", 0) and inv == inv else None,
                "total_value": float(psize) if psize not in (None, "") and psize == psize else None,
            }
        )
    return rows


def fetch_range_befas(start_date: date, end_date: date) -> list[dict]:
    from pytefas import Crawler

    crawler = Crawler()
    all_rows: dict[tuple[str, str], dict] = {}

    # 28 günlük güvenli parçalara bölerek çek
    chunk_start = start_date
    while chunk_start <= end_date:
        chunk_end = min(end_date, chunk_start + timedelta(days=27))
        s_str = chunk_start.strftime("%Y-%m-%d")
        e_str = chunk_end.strftime("%Y-%m-%d")
        print(f"[{s_str} .. {e_str}] BEFAS EMK verisi çekiliyor...")
        try:
            df = crawler.fetch(s_str, e_str, columns="info", kind="EMK")
            rows = _normalize_df(df)
            for r in rows:
                all_rows[(r["fund_code"], r["price_date"])] = r
            print(f"  -> {len(rows)} satır alındı.")
        except TypeError:
            # Eski tek-günlük imza varsa iş günlerini tek tek dene
            d = chunk_start
            while d <= chunk_end:
                if d.weekday() < 5:
                    ds = d.strftime("%Y-%m-%d")
                    try:
                        df = crawler.fetch(ds, columns="info", kind="EMK")
                        for r in _normalize_df(df):
                            all_rows[(r["fund_code"], r["price_date"])] = r
                    except Exception as inner_exc:
                        print(f"  [{ds}] atlandı: {inner_exc}")
                    time.sleep(10.5)
                d += timedelta(days=1)
        except Exception as exc:
            print(f"  [{s_str}..{e_str}] hata: {exc}")

        chunk_start = chunk_end + timedelta(days=1)
        if chunk_start <= end_date:
            # TEFAS hız sınırına (dakikada ~6 istek) saygı duy
            time.sleep(11)

    return list(all_rows.values())


def save_backfill(conn, rows: list[dict]):
    if not rows:
        print("Kaydedilecek geçmiş veri bulunamadı.")
        return

    unique_funds = {}
    for r in rows:
        unique_funds[r["fund_code"]] = (r["fund_code"], r["fund_name"], r["company_name"], r["category"], True)

    with conn.cursor() as cur:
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
            list(unique_funds.values()),
        )

        execute_values(
            cur,
            """
            INSERT INTO fund_prices (fund_code, price_date, unit_price, investor_count, total_value)
            VALUES %s
            ON CONFLICT (fund_code, price_date) DO UPDATE SET
              unit_price = EXCLUDED.unit_price,
              investor_count = COALESCE(EXCLUDED.investor_count, fund_prices.investor_count),
              total_value = COALESCE(EXCLUDED.total_value, fund_prices.total_value)
            """,
            [
                (r["fund_code"], r["price_date"], r["unit_price"], r["investor_count"], r["total_value"])
                for r in rows
            ],
            page_size=1000,
        )

        # En güncel fiyat tarihi için 30/90/365 günlük getiriler ve kategori sıralaması
        cur.execute("SELECT MAX(price_date) FROM fund_prices")
        latest_date = cur.fetchone()[0]
        if latest_date:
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
                (latest_date, latest_date, latest_date, latest_date, latest_date),
            )
            print(f"Getiri ve kategori sıralamaları güncellendi (son tarih: {latest_date}).")

            # Yıllıklandırılmış volatiliteden gerçek 1-7 risk değeri hesapla
            cur.execute(
                """
                WITH daily AS (
                  SELECT
                    fund_code,
                    (unit_price - LAG(unit_price) OVER (PARTITION BY fund_code ORDER BY price_date))
                      / NULLIF(LAG(unit_price) OVER (PARTITION BY fund_code ORDER BY price_date), 0) AS dr
                  FROM fund_prices
                  WHERE price_date >= %s - INTERVAL '370 days'
                ),
                vol AS (
                  SELECT
                    fund_code,
                    STDDEV_SAMP(dr) * SQRT(252) * 100 AS ann_vol_pct,
                    COUNT(dr) AS cnt
                  FROM daily
                  WHERE dr IS NOT NULL
                  GROUP BY fund_code
                  HAVING COUNT(dr) >= 15
                )
                UPDATE funds f
                SET risk_value = CASE
                  WHEN v.ann_vol_pct < 0.5 THEN 1
                  WHEN v.ann_vol_pct < 2.0 THEN 2
                  WHEN v.ann_vol_pct < 5.0 THEN 3
                  WHEN v.ann_vol_pct < 10.0 THEN 4
                  WHEN v.ann_vol_pct < 15.0 THEN 5
                  WHEN v.ann_vol_pct < 25.0 THEN 6
                  ELSE 7
                END
                FROM vol v
                WHERE f.code = v.fund_code
                """,
                (latest_date,),
            )
            print("Volatilite bazlı 1-7 risk değerleri güncellendi.")
    conn.commit()


if __name__ == "__main__":
    db_url = os.environ["DATABASE_URL"]
    days = int(os.getenv("BACKFILL_DAYS", "120"))
    days = max(7, min(1850, days))
    end_d = date.today()
    start_d = end_d - timedelta(days=days)
    print(f"Backfill başlatılıyor: {start_d} -> {end_d} ({days} gün)")
    fetched = fetch_range_befas(start_d, end_d)
    print(f"Toplam benzersiz kayıt: {len(fetched)}")
    with psycopg2.connect(db_url) as connection:
        save_backfill(connection, fetched)
    print("Backfill tamamlandı.")
