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



def _clamp_score(val: float, low: float, high: float, max_pts: float) -> float:
    if high == low:
        return round(max_pts * 0.5, 1)
    ratio = (val - low) / (high - low)
    ratio = max(0.0, min(1.0, ratio))
    return round(ratio * max_pts, 1)


@app.get("/funds/{fund_code}/score")
def get_fund_score(fund_code: str):
    """
    12 metrikli şeffaf Befasım Puanı (toplam 100 puan).
    Tüm hesaplamalar doğrudan fund_prices tablosundaki gerçek günlük verilerden yapılır.
    """
    import math

    code = fund_code.upper().strip()
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute(
            """
            SELECT f.code, f.category, fp.ret_30d_pct, fp.ret_90d_pct, fp.ret_365d_pct, fp.category_rank_pct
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
        meta = cur.fetchone()
        if not meta:
            raise HTTPException(status_code=404, detail="Fon bulunamadı.")

        cur.execute(
            """
            SELECT price_date, unit_price, investor_count, total_value
            FROM fund_prices
            WHERE fund_code = %s
              AND price_date >= CURRENT_DATE - INTERVAL '375 days'
            ORDER BY price_date ASC
            """,
            (code,),
        )
        rows = cur.fetchall()

    if len(rows) < 10:
        raise HTTPException(
            status_code=422,
            detail="12 metrikli puan hesabı için en az 10 günlük fiyat geçmişi gerekiyor.",
        )

    prices = [float(r["unit_price"]) for r in rows if r["unit_price"] is not None]
    rets = []
    for i in range(1, len(prices)):
        if prices[i - 1] > 0:
            rets.append((prices[i] - prices[i - 1]) / prices[i - 1])

    # Yıllıklandırılmış getiri ve volatilite
    first_p, last_p = prices[0], prices[-1]
    n_days = max(1, len(rets))
    total_ret = (last_p - first_p) / first_p if first_p > 0 else 0.0
    ann_ret = ((1.0 + total_ret) ** (252.0 / n_days) - 1.0) if total_ret > -0.99 else -0.99
    mean_d = sum(rets) / len(rets)
    var_d = sum((r - mean_d) ** 2 for r in rets) / max(1, len(rets) - 1)
    ann_vol = math.sqrt(var_d) * math.sqrt(252.0)

    # Aşağı yönlü volatilite (Sortino)
    neg_rets = [min(0.0, r) for r in rets]
    down_var = sum(r ** 2 for r in neg_rets) / max(1, len(neg_rets))
    ann_down_vol = math.sqrt(down_var) * math.sqrt(252.0)

    # Varsayılan yıllık risksiz getiri proxy'si (%35 -> TR TL ortamı)
    rf = 0.35
    sharpe = (ann_ret - rf) / ann_vol if ann_vol > 1e-6 else 0.0
    sortino = (ann_ret - rf) / ann_down_vol if ann_down_vol > 1e-6 else (2.5 if ann_ret > rf else 0.0)

    # Max Drawdown
    peak = prices[0]
    max_dd = 0.0
    for p in prices:
        if p > peak:
            peak = p
        if peak > 0:
            dd = (p - peak) / peak
            if dd < max_dd:
                max_dd = dd
    max_dd_pct = abs(max_dd) * 100.0

    # Calmar (yıllık getiri / |max drawdown|)
    calmar = (ann_ret * 100.0) / max_dd_pct if max_dd_pct > 0.1 else (ann_ret * 10.0)

    # Pozitif gün oranı (Win rate)
    pos_days = sum(1 for r in rets if r > 0)
    win_rate_pct = (pos_days / len(rets)) * 100.0

    # VaR %95 (en kötü %5 günlük şok)
    sorted_rets = sorted(rets)
    var_idx = max(0, int(len(sorted_rets) * 0.05))
    var95_pct = abs(min(0.0, sorted_rets[var_idx])) * 100.0

    # 30G / 90G / 1Y getiriler
    r30 = float(meta["ret_30d_pct"]) if meta.get("ret_30d_pct") is not None else round(sum(rets[-21:]) * 100, 2)
    r90 = float(meta["ret_90d_pct"]) if meta.get("ret_90d_pct") is not None else round(sum(rets[-63:]) * 100, 2)
    r1y = float(meta["ret_365d_pct"]) if meta.get("ret_365d_pct") is not None else round(ann_ret * 100, 2)
    rank_pct = float(meta["category_rank_pct"]) if meta.get("category_rank_pct") is not None else 50.0

    # Para girişi (total_value) ve yatırımcı akışı (investor_count) — son 30 gözlem vs önceki
    vals = [float(r["total_value"]) for r in rows if r["total_value"] is not None]
    invs = [int(r["investor_count"]) for r in rows if r["investor_count"] is not None]
    flow_pct = 0.0
    if len(vals) >= 20 and vals[-20] > 0:
        flow_pct = ((vals[-1] - vals[-20]) / vals[-20]) * 100.0
    inv_chg_pct = 0.0
    if len(invs) >= 20 and invs[-20] > 0:
        inv_chg_pct = ((invs[-1] - invs[-20]) / invs[-20]) * 100.0

    metrics = [
        {"name": "Sharpe Oranı", "value": f"{sharpe:.2f}", "score": _clamp_score(sharpe, -0.5, 2.0, 12), "max_score": 12},
        {"name": "Sortino Oranı", "value": f"{sortino:.2f}", "score": _clamp_score(sortino, -0.5, 3.0, 10), "max_score": 10},
        {"name": "Maksimum Düşüş", "value": f"-%{max_dd_pct:.1f}", "score": _clamp_score(-max_dd_pct, -35.0, -2.0, 10), "max_score": 10},
        {"name": "Toparlanma (Calmar)", "value": f"{calmar:.2f}", "score": _clamp_score(calmar, 0.0, 5.0, 8), "max_score": 8},
        {"name": "Kategori Sıralaması", "value": f"İlk %{rank_pct:.1f}", "score": _clamp_score(100.0 - rank_pct, 0.0, 100.0, 10), "max_score": 10},
        {"name": "Uzun Vade (1Y)", "value": f"{r1y:+.1f}%", "score": _clamp_score(r1y, 10.0, 75.0, 8), "max_score": 8},
        {"name": "Orta Vade (90G)", "value": f"{r90:+.1f}%", "score": _clamp_score(r90, -5.0, 25.0, 7), "max_score": 7},
        {"name": "Kısa Vade (30G)", "value": f"{r30:+.1f}%", "score": _clamp_score(r30, -5.0, 12.0, 6), "max_score": 6},
        {"name": "Pozitif Gün Oranı", "value": f"%{win_rate_pct:.1f}", "score": _clamp_score(win_rate_pct, 38.0, 72.0, 8), "max_score": 8},
        {"name": "Şok Riski (VaR %95)", "value": f"-%{var95_pct:.2f}", "score": _clamp_score(-var95_pct, -4.5, -0.3, 6), "max_score": 6},
        {"name": "Para Girişi Trendi", "value": f"{flow_pct:+.1f}%", "score": _clamp_score(flow_pct, -10.0, 15.0, 8), "max_score": 8},
        {"name": "Yatırımcı Akışı", "value": f"{inv_chg_pct:+.1f}%", "score": _clamp_score(inv_chg_pct, -10.0, 12.0, 7), "max_score": 7},
    ]

    total_score = round(sum(m["score"] for m in metrics), 1)
    if total_score >= 75:
        grade = "Güçlü"
    elif total_score >= 55:
        grade = "Dengeli"
    elif total_score >= 38:
        grade = "İzlenmeli"
    else:
        grade = "Yüksek Risk"

    return {
        "fund_code": code,
        "days_analyzed": len(rows),
        "total_score": total_score,
        "grade": grade,
        "metrics": metrics,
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
