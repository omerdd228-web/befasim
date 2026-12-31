"""
TCMB'nin resmi Tüketici Fiyatları sayfasından en güncel yıllık TÜFE (%) oranını çeker
ve Supabase `app_settings` tablosuna kaydeder.
Erişim veya ayrıştırma hatası olursa mevcut kayıtlı değeri korur, uydurma veri yazmaz.
"""
import os
import re
import sys

import httpx
import psycopg2
from dotenv import load_dotenv

load_dotenv()

DATABASE_URL = os.getenv("DATABASE_URL", "").strip()
TCMB_URL = (
    "https://www.tcmb.gov.tr/wps/wcm/connect/TR/TCMB+TR/Main+Menu/"
    "Istatistikler/Enflasyon+Verileri/Tuketici+Fiyatlari"
)

TR_MONTHS = {
    "01": "Ocak",
    "02": "Şubat",
    "03": "Mart",
    "04": "Nisan",
    "05": "Mayıs",
    "06": "Haziran",
    "07": "Temmuz",
    "08": "Ağustos",
    "09": "Eylül",
    "10": "Ekim",
    "11": "Kasım",
    "12": "Aralık",
}


def fetch_latest_tufe() -> tuple[str, float] | None:
    headers = {
        "User-Agent": (
            "Mozilla/5.0 (compatible; BefasimBot/1.0; +https://github.com/omerdd228-web/befasim)"
        )
    }
    try:
        with httpx.Client(timeout=15.0, headers=headers, follow_redirects=True) as client:
            r = client.get(TCMB_URL)
        if r.status_code != 200:
            print(f"TCMB HTTP {r.status_code}; mevcut oran korunuyor.")
            return None
        html = r.text
    except Exception as exc:
        print(f"TCMB bağlantı hatası: {exc}; mevcut oran korunuyor.")
        return None

    # Tablo satırları: <td>MM-YYYY</td><td>yillik</td><td>aylik</td>
    m = re.search(
        r"(\d{2}-\d{4})\s*</td>\s*<td[^>]*>\s*([\d.,]+)\s*</td>",
        html,
        flags=re.IGNORECASE | re.DOTALL,
    )
    if not m:
        # Daha esnek düz metin yedek desen (HTML etiketleri temizlenmişse)
        clean = re.sub(r"<[^>]+>", " ", html)
        clean = re.sub(r"\s+", " ", clean)
        m = re.search(r"\b(\d{2}-\d{4})\s+(\d{1,3}[.,]\d{1,2})\b", clean)

    if not m:
        print("TCMB tablosunda güncel TÜFE satırı bulunamadı; mevcut oran korunuyor.")
        return None

    period = m.group(1)  # ör: 11-2026
    raw_val = m.group(2).replace(",", ".")
    try:
        rate = float(raw_val)
    except ValueError:
        print(f"Geçersiz oran değeri: {raw_val}; mevcut oran korunuyor.")
        return None

    if not (1.0 < rate < 250.0):
        print(f"Mantık dışı TÜFE oranı ({rate}); mevcut oran korunuyor.")
        return None

    return period, rate


def main():
    if not DATABASE_URL:
        print("DATABASE_URL tanımlı değil, çıkılıyor.")
        sys.exit(0)

    res = fetch_latest_tufe()
    if not res:
        sys.exit(0)

    period, rate = res
    mm, yyyy = period.split("-")
    month_name = TR_MONTHS.get(mm, mm)
    rate_tr = f"{rate:.2f}".replace(".", ",")
    label = f"TÜİK {month_name} {yyyy} Yıllık TÜFE: %{rate_tr}"

    conn = psycopg2.connect(DATABASE_URL)
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS app_settings (
                  key TEXT PRIMARY KEY,
                  value TEXT NOT NULL,
                  label TEXT,
                  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
                )
                """
            )
            cur.execute(
                """
                INSERT INTO app_settings (key, value, label, updated_at)
                VALUES ('annual_inflation_pct', %s, %s, NOW())
                ON CONFLICT (key)
                DO UPDATE SET
                  value = EXCLUDED.value,
                  label = EXCLUDED.label,
                  updated_at = NOW()
                """,
                (f"{rate:.2f}", label),
            )
        conn.commit()
        print(f"Güncel TÜFE kaydedildi: {label}")
    finally:
        conn.close()


if __name__ == "__main__":
    main()
