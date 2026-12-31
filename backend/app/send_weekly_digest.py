"""
Her Cuma kapanış sonrası çalışır (GitHub Actions cron).
Haftalık özet bildirimi açık olan cihazlara (user_profiles.fcm_token)
sakin bir FCM push özeti gönderir.
"""
import json
import os
import sys

import psycopg2
from psycopg2.extras import RealDictCursor
from dotenv import load_dotenv

load_dotenv()

DATABASE_URL = os.getenv("DATABASE_URL", "").strip()
FCM_SA_JSON = os.getenv("FCM_SERVICE_ACCOUNT_JSON", "").strip()


def _send_fcm(tokens: list[str], title: str, body: str) -> int:
    if not tokens:
        print("Haftalık özet için kayıtlı cihaz yok.")
        return 0
    if not FCM_SA_JSON:
        print(f"FCM_SERVICE_ACCOUNT_JSON tanımlı değil; {len(tokens)} özet atlandı.")
        return 0

    import httpx
    from google.auth.transport.requests import Request
    from google.oauth2 import service_account

    sa_info = json.loads(FCM_SA_JSON)
    project_id = sa_info.get("project_id")
    if not project_id:
        print("Service account JSON içinde project_id bulunamadı.")
        return 0

    creds = service_account.Credentials.from_service_account_info(
        sa_info,
        scopes=["https://www.googleapis.com/auth/firebase.messaging"],
    )
    creds.refresh(Request())
    url = f"https://fcm.googleapis.com/v1/projects/{project_id}/messages:send"
    headers = {"Authorization": f"Bearer {creds.token}"}

    sent = 0
    with httpx.Client(timeout=15.0) as client:
        for tok in tokens:
            payload = {
                "message": {
                    "token": tok,
                    "notification": {"title": title, "body": body},
                    "data": {"type": "weekly_digest"},
                }
            }
            try:
                r = client.post(url, headers=headers, json=payload)
                if r.status_code == 200:
                    sent += 1
                else:
                    print(f"FCM özet hatası ({r.status_code}): {r.text[:140]}")
            except Exception as exc:
                print(f"FCM istek hatası: {exc}")
    return sent


def main():
    if not DATABASE_URL:
        print("DATABASE_URL tanımlı değil, çıkılıyor.")
        sys.exit(0)

    conn = psycopg2.connect(DATABASE_URL, cursor_factory=RealDictCursor)
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS weekly_digest_prefs (
                  user_id TEXT PRIMARY KEY,
                  enabled BOOLEAN NOT NULL DEFAULT FALSE,
                  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
                )
                """
            )
            conn.commit()

            cur.execute(
                """
                SELECT DISTINCT u.fcm_token
                FROM weekly_digest_prefs w
                JOIN user_profiles u ON u.id::text = w.user_id
                WHERE w.enabled = TRUE
                  AND u.fcm_token IS NOT NULL
                  AND LENGTH(TRIM(u.fcm_token)) > 10
                """
            )
            tokens = [row["fcm_token"] for row in cur.fetchall()]

            cur.execute(
                """
                SELECT f.code, f.category, fp.ret_30d_pct
                FROM funds f
                LEFT JOIN LATERAL (
                  SELECT ret_30d_pct
                  FROM fund_prices p
                  WHERE p.fund_code = f.code
                  ORDER BY p.price_date DESC
                  LIMIT 1
                ) fp ON TRUE
                WHERE fp.ret_30d_pct IS NOT NULL
                ORDER BY fp.ret_30d_pct DESC
                LIMIT 3
                """
            )
            top = cur.fetchall()
            if top:
                summary = ", ".join(
                    f"{r['code']} ({'+' if float(r['ret_30d_pct']) >= 0 else ''}%{float(r['ret_30d_pct']):.1f})"
                    for r in top
                )
                body = f"Bu haftanın 30G öne çıkanları: {summary}. Detaylar Befasım'da (yatırım tavsiyesi değildir)."
            else:
                body = "Bu haftanın güncel BEFAS fon verileri ve kategori liderleri hazır."

            sent = _send_fcm(tokens, "Befasım Haftalık Özet", body)
            print(f"Haftalık özet tamamlandı: {sent}/{len(tokens)} cihaz.")
    finally:
        conn.close()


if __name__ == "__main__":
    main()
