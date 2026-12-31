"""
Günlük BEFAS senkronizasyonundan sonra çalışır:
- Supabase alert_rules tablosundaki aktif alarmları son gerçek fiyatlarla kontrol eder.
- Koşulu sağlanan alarmların last_triggered_at alanını günceller.
- FCM_SERVICE_ACCOUNT_JSON tanımlıysa ilgili kullanıcının fcm_token'ına gerçek push bildirimi gönderir.
  (Tanımlı değilse hata vermeden sadece veritabanında tetiklenen alarmları işaretler.)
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


def _build_fcm_message(token: str, code: str, cond: str, thresh: float, actual: float) -> dict:
    if cond == "rise_30d":
        body = f"{code} son 30 günde +%{actual:.1f} yükseldi (hedef: +%{thresh:.1f})."
    elif cond == "drop_30d":
        body = f"{code} son 30 günde %{actual:.1f} değişti (eşik: -%{thresh:.1f})."
    else:
        body = f"{code} kategori sıralamasında ilk %{actual:.1f} seviyesine çıktı (eşik: %{thresh:.0f})."
    return {
        "message": {
            "token": token,
            "notification": {
                "title": f"Befasım Alarmı · {code}",
                "body": body,
            },
            "data": {"fund_code": code, "condition_type": cond},
        }
    }


def _send_fcm_batch(notifications: list[dict]) -> int:
    if not notifications:
        return 0
    if not FCM_SA_JSON:
        print(f"FCM_SERVICE_ACCOUNT_JSON tanımlı değil; {len(notifications)} bildirim gönderimi atlandı.")
        return 0

    try:
        import httpx
        from google.auth.transport.requests import Request
        from google.oauth2 import service_account
    except ImportError:
        print("google-auth yüklü değil; push bildirimi gönderimi atlandı.")
        return 0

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
        for payload in notifications:
            try:
                r = client.post(url, headers=headers, json=payload)
                if r.status_code == 200:
                    sent += 1
                else:
                    print(f"FCM gönderim hatası ({r.status_code}): {r.text[:160]}")
            except Exception as exc:
                print(f"FCM istek hatası: {exc}")
    return sent


def main():
    if not DATABASE_URL:
        print("DATABASE_URL tanımlı değil, çıkılıyor.")
        sys.exit(0)

    conn = psycopg2.connect(DATABASE_URL, cursor_factory=RealDictCursor)
    notifications = []
    triggered_ids = []

    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                  a.id, a.user_id, a.fund_code, a.condition_type,
                  a.threshold_value, a.require_min_rights,
                  u.fcm_token,
                  fp.ret_30d_pct, fp.category_rank_pct
                FROM alert_rules a
                JOIN user_profiles u ON u.id = a.user_id
                LEFT JOIN LATERAL (
                  SELECT ret_30d_pct, category_rank_pct
                  FROM fund_prices p
                  WHERE p.fund_code = a.fund_code
                  ORDER BY p.price_date DESC
                  LIMIT 1
                ) fp ON TRUE
                WHERE a.is_active = TRUE
                """
            )
            rules = cur.fetchall()

            for r in rules:
                cond = r["condition_type"]
                thresh = float(r["threshold_value"])
                actual = None
                hit = False

                if cond == "rise_30d" and r["ret_30d_pct"] is not None:
                    actual = float(r["ret_30d_pct"])
                    hit = actual >= thresh
                elif cond == "drop_30d" and r["ret_30d_pct"] is not None:
                    actual = float(r["ret_30d_pct"])
                    hit = actual <= -thresh
                elif cond == "rank_outside" and r["category_rank_pct"] is not None:
                    actual = float(r["category_rank_pct"])
                    hit = actual > thresh

                if hit:
                    triggered_ids.append(r["id"])
                    if r.get("fcm_token"):
                        notifications.append(
                            _build_fcm_message(r["fcm_token"], r["fund_code"], cond, thresh, actual or 0.0)
                        )

            if triggered_ids:
                cur.execute(
                    "UPDATE alert_rules SET last_triggered_at = NOW() WHERE id = ANY(%s)",
                    (triggered_ids,),
                )
                conn.commit()
    finally:
        conn.close()

    sent = _send_fcm_batch(notifications)
    print(f"Kontrol tamamlandı: {len(triggered_ids)} alarm tetiklendi, {sent} push gönderildi.")


if __name__ == "__main__":
    main()
