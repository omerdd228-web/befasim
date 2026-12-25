"""
Günlük BEFAS fon verilerini veritabanına aktaran zamanlanmış görev (cron) iskeleti.
Önerilen çalışma zamanı: iş günleri 19:30 (Europe/Istanbul).
"""
import os
from datetime import date
import psycopg2
from psycopg2.extras import execute_values
from dotenv import load_dotenv

load_dotenv()


def fetch_daily_befas_rows(target_date: date) -> list[dict]:
    """
    Resmi/lisanslı BEFAS-TEFAS veri kaynağı adaptörü.
    Kaynak servisin kullanım koşullarına uygun istek mantığını buraya ekleyin.
    Beklenen dönüş şeması:
      {
        "fund_code": "KOD",
        "unit_price": 1.234567,
        "investor_count": 12000,
        "total_value": 500000000.0
      }
    """
    raise NotImplementedError("Resmi BEFAS/TEFAS veri kaynağı adaptörünü bağlayın.")


def upsert_prices_and_ranks(conn, target_date: date, rows: list[dict]):
    if not rows:
        return
    with conn.cursor() as cur:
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
                (r["fund_code"], target_date, r["unit_price"], r.get("investor_count"), r.get("total_value"))
                for r in rows
            ],
        )

        # 30 günlük getiri ve kategori içi yüzdelik dilim hesabı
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
            (target_date, target_date, target_date, target_date, target_date),
        )
    conn.commit()


if __name__ == "__main__":
    db_url = os.environ["DATABASE_URL"]
    today = date.today()
    data = fetch_daily_befas_rows(today)
    with psycopg2.connect(db_url) as connection:
        upsert_prices_and_ranks(connection, today, data)
    print(f"{len(data)} BEFAS fon fiyatı güncellendi ({today}).")
