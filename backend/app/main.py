import os
from contextlib import contextmanager
from typing import Optional

import psycopg2
from psycopg2.extras import RealDictCursor
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

load_dotenv()

DATABASE_URL = os.getenv("DATABASE_URL", "")
ALLOWED_ORIGINS = [o.strip() for o in os.getenv("ALLOWED_ORIGINS", "*").split(",")]

app = FastAPI(title="Befasım BEFAS API", version="1.0.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=ALLOWED_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@contextmanager
def get_conn():
    if not DATABASE_URL:
        raise HTTPException(status_code=503, detail="DATABASE_URL tanımlı değil.")
    conn = psycopg2.connect(DATABASE_URL, cursor_factory=RealDictCursor)
    try:
        yield conn
    finally:
        conn.close()


class SwitchSimRequest(BaseModel):
    from_fund_code: str
    to_fund_code: str
    amount_try: float = Field(gt=0)
    remaining_rights: int = Field(ge=0, le=12)


class ExitCalcRequest(BaseModel):
    own_balance_try: float = Field(ge=0)
    own_principal_try: float = Field(ge=0)
    state_contrib_try: float = Field(ge=0)
    years_in_system: int = Field(ge=0, le=60)
    age_56_completed: bool = False


class AlertCreateRequest(BaseModel):
    user_id: str
    fund_code: str
    condition_type: str = Field(pattern="^(rise_30d|drop_30d|rank_outside)$")
    threshold_value: float = Field(gt=0, le=100)
    require_min_rights: int = Field(default=0, ge=0, le=12)


@app.api_route("/health", methods=["GET", "HEAD"])
def health():
    return {"status": "ok"}


@app.get("/funds")
def list_funds(
    category: Optional[str] = Query(default=None),
    q: Optional[str] = Query(default=None),
    limit: int = Query(default=100, ge=1, le=500),
):
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute(
            """
            SELECT
              f.code, f.name, f.company_name, f.category, f.risk_value,
              f.sell_valor_days, f.buy_valor_days, f.management_fee_pct,
              fp.price_date, fp.unit_price, fp.ret_30d_pct, fp.ret_90d_pct,
              fp.ret_365d_pct, fp.category_rank_pct
            FROM funds f
            LEFT JOIN LATERAL (
              SELECT * FROM fund_prices p
              WHERE p.fund_code = f.code
              ORDER BY p.price_date DESC
              LIMIT 1
            ) fp ON TRUE
            WHERE f.is_befas_open = TRUE
              AND (%s IS NULL OR f.category = %s)
              AND (%s IS NULL OR f.code ILIKE %s OR f.name ILIKE %s)
            ORDER BY fp.ret_365d_pct DESC NULLS LAST
            LIMIT %s
            """,
            (category, category, q, f"%{q}%", f"%{q}%", limit),
        )
        return {"items": cur.fetchall()}




@app.get("/funds/{fund_code}/history")
def get_fund_history(fund_code: str, days: int = Query(default=90, ge=7, le=1825)):
    code = fund_code.upper().strip()
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute(
            """
            SELECT
              f.code, f.name, f.company_name, f.category, f.risk_value,
              f.sell_valor_days, f.buy_valor_days, f.management_fee_pct,
              fp.price_date, fp.unit_price, fp.investor_count, fp.total_value,
              fp.ret_30d_pct, fp.ret_90d_pct, fp.ret_365d_pct, fp.category_rank_pct
            FROM funds f
            LEFT JOIN LATERAL (
              SELECT * FROM fund_prices p
              WHERE p.fund_code = f.code
              ORDER BY p.price_date DESC
              LIMIT 1
            ) fp ON TRUE
            WHERE f.code = %s
            """,
            (code,),
        )
        fund = cur.fetchone()
        if not fund:
            raise HTTPException(status_code=404, detail="Fon bulunamadı.")

        cur.execute(
            """
            SELECT price_date, unit_price
            FROM fund_prices
            WHERE fund_code = %s
              AND price_date >= CURRENT_DATE - (%s * INTERVAL '1 day')
            ORDER BY price_date ASC
            """,
            (code, days),
        )
        history = cur.fetchall()

        period_return_pct = None
        if len(history) >= 2:
            first_p = float(history[0]["unit_price"])
            last_p = float(history[-1]["unit_price"])
            if first_p > 0:
                period_return_pct = round(((last_p - first_p) / first_p) * 100, 2)

        # 5 yıllık (veya mevcut en eski tarihe kadar) getiri hesabı
        cur.execute(
            """
            SELECT unit_price, price_date
            FROM fund_prices
            WHERE fund_code = %s
              AND price_date <= CURRENT_DATE - INTERVAL '1800 days'
            ORDER BY price_date DESC
            LIMIT 1
            """,
            (code,),
        )
        old_5y = cur.fetchone()
        ret_5y_pct = None
        if old_5y and fund.get("unit_price"):
            p5 = float(old_5y["unit_price"])
            if p5 > 0:
                ret_5y_pct = round(((float(fund["unit_price"]) - p5) / p5) * 100, 2)

        # risk_value boşsa yıllıklandırılmış volatilite üzerinden 1-7 arası hesapla
        if not fund.get("risk_value") and len(history) >= 15:
            import math
            rets = []
            for i in range(1, len(history)):
                prev_p = float(history[i - 1]["unit_price"])
                curr_p = float(history[i]["unit_price"])
                if prev_p > 0:
                    rets.append((curr_p - prev_p) / prev_p)
            if len(rets) >= 10:
                mean = sum(rets) / len(rets)
                var = sum((r - mean) ** 2 for r in rets) / (len(rets) - 1)
                ann_vol_pct = math.sqrt(var) * math.sqrt(252) * 100.0
                if ann_vol_pct < 0.5:
                    rv = 1
                elif ann_vol_pct < 2.0:
                    rv = 2
                elif ann_vol_pct < 5.0:
                    rv = 3
                elif ann_vol_pct < 10.0:
                    rv = 4
                elif ann_vol_pct < 15.0:
                    rv = 5
                elif ann_vol_pct < 25.0:
                    rv = 6
                else:
                    rv = 7
                fund["risk_value"] = rv

        fund["ret_5y_pct"] = ret_5y_pct
        return {
            "fund": fund,
            "history": history,
            "period_return_pct": period_return_pct,
        }

@app.post("/simulate-switch")
def simulate_switch(req: SwitchSimRequest):
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute(
            """
            SELECT f.code, f.sell_valor_days, f.buy_valor_days, fp.ret_365d_pct
            FROM funds f
            LEFT JOIN LATERAL (
              SELECT ret_365d_pct FROM fund_prices
              WHERE fund_code = f.code ORDER BY price_date DESC LIMIT 1
            ) fp ON TRUE
            WHERE f.code IN (%s, %s)
            """,
            (req.from_fund_code.upper(), req.to_fund_code.upper()),
        )
        rows = {r["code"]: r for r in cur.fetchall()}

    if req.from_fund_code.upper() not in rows or req.to_fund_code.upper() not in rows:
        raise HTTPException(status_code=404, detail="Fon kodu bulunamadı.")

    f_from = rows[req.from_fund_code.upper()]
    f_to = rows[req.to_fund_code.upper()]
    valor_gap = max(0, int(f_from["sell_valor_days"]) + int(f_to["buy_valor_days"]) - 1)
    ret_from = float(f_from["ret_365d_pct"] or 0.0)
    ret_to = float(f_to["ret_365d_pct"] or 0.0)
    avg_daily = max(0.0, (ret_from / 100.0) / 252.0)
    cash_cost_try = round(req.amount_try * avg_daily * valor_gap, 2)

    return {
        "from_fund_code": f_from["code"],
        "to_fund_code": f_to["code"],
        "valor_gap_days": valor_gap,
        "estimated_cash_cost_try": cash_cost_try,
        "ret_diff_1y_pct": round(ret_to - ret_from, 2),
        "remaining_rights_after": max(0, req.remaining_rights - 1),
    }


@app.post("/exit-calc")
def exit_calc(req: ExitCalcRequest):
    """2026 BES mevzuatı: Devlet katkısı hak ediş ve getiri üzerinden stopaj."""
    if req.years_in_system >= 10 and req.age_56_completed:
        vest_rate, stopaj_rate = 1.0, 0.05
    elif req.years_in_system >= 10:
        vest_rate, stopaj_rate = 0.60, 0.10
    elif req.years_in_system >= 6:
        vest_rate, stopaj_rate = 0.35, 0.15
    elif req.years_in_system >= 3:
        vest_rate, stopaj_rate = 0.15, 0.15
    else:
        vest_rate, stopaj_rate = 0.0, 0.15

    vested_state = round(req.state_contrib_try * vest_rate, 2)
    gain = max(0.0, req.own_balance_try - req.own_principal_try)
    tax = round(gain * stopaj_rate, 2)
    net = round(req.own_balance_try + vested_state - tax, 2)

    return {
        "vest_rate_pct": int(vest_rate * 100),
        "stopaj_rate_pct": int(stopaj_rate * 100),
        "vested_state_contrib_try": vested_state,
        "stopaj_tax_try": tax,
        "net_payout_try": net,
    }


@app.get("/alerts/{user_id}")
def get_alerts(user_id: str):
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute(
            "SELECT * FROM alert_rules WHERE user_id = %s ORDER BY created_at DESC",
            (user_id,),
        )
        return {"items": cur.fetchall()}


@app.post("/alerts")
def create_alert(req: AlertCreateRequest):
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute(
            """
            INSERT INTO alert_rules (user_id, fund_code, condition_type, threshold_value, require_min_rights)
            VALUES (%s, %s, %s, %s, %s)
            RETURNING *
            """,
            (req.user_id, req.fund_code.upper(), req.condition_type, req.threshold_value, req.require_min_rights),
        )
        row = cur.fetchone()
        conn.commit()
        return row


@app.delete("/alerts/{alert_id}")
def delete_alert(alert_id: int):
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute("DELETE FROM alert_rules WHERE id = %s RETURNING id", (alert_id,))
        if not cur.fetchone():
            raise HTTPException(status_code=404, detail="Alarm bulunamadı.")
        conn.commit()
        return {"deleted": alert_id}
