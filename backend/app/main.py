import math
import os
import re
import time
from collections import defaultdict
from contextlib import contextmanager
from typing import Optional

import httpx
import psycopg2
from psycopg2.extras import RealDictCursor
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

load_dotenv()

DATABASE_URL = os.getenv("DATABASE_URL", "")
ALLOWED_ORIGINS = [o.strip() for o in os.getenv("ALLOWED_ORIGINS", "*").split(",")]
GEMINI_API_KEY = os.getenv("GEMINI_API_KEY", "").strip()
GEMINI_MODEL = os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite").strip()

SPK_DISCLAIMER = "Yatırım tavsiyesi değildir · yalnızca gerçek BEFAS verilerine dayalı analizdir."

# Render RAM'inde 15 dakikalık puan önbelleği (AI ve Keşfet çok daha hızlı yanıt verir)
_SCORE_CACHE_TTL_SEC = 900
_score_cache: dict = {"ts": 0.0, "funds": [], "details": {}}


def _get_cached_scored_funds(cur, force_refresh: bool = False) -> tuple[list[dict], dict[str, dict]]:
    now = time.time()
    if not force_refresh and _score_cache["funds"] and (now - _score_cache["ts"] < _SCORE_CACHE_TTL_SEC):
        return _score_cache["funds"], _score_cache["details"]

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
        ORDER BY fp.ret_365d_pct DESC NULLS LAST
        LIMIT 500
        """
    )
    all_funds = [dict(r) for r in cur.fetchall()]
    details = _attach_batch_scores(cur, all_funds)
    _score_cache["ts"] = now
    _score_cache["funds"] = all_funds
    _score_cache["details"] = details
    return all_funds, details

app = FastAPI(title="Befasım BEFAS API", version="1.1.0")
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


class AiChatRequest(BaseModel):
    question: str = Field(min_length=2, max_length=1200)
    fund_code: Optional[str] = None
    history: list[dict] = Field(default_factory=list)


def _clamp_score(val: float, low: float, high: float, max_pts: float) -> float:
    if high == low:
        return round(max_pts * 0.5, 1)
    ratio = (val - low) / (high - low)
    ratio = max(0.0, min(1.0, ratio))
    return round(ratio * max_pts, 1)


def _grade_for_score(total_score: float) -> str:
    if total_score >= 75:
        return "Güçlü"
    if total_score >= 55:
        return "Dengeli"
    if total_score >= 38:
        return "İzlenmeli"
    return "Yüksek Risk"


def _compute_befasim_score(meta: dict, rows: list[dict]) -> Optional[dict]:
    """
    12 metrikli şeffaf Befasım Puanı (toplam 100 puan).
    En az 10 günlük fiyat geçmişi yoksa None döner.
    """
    if len(rows) < 10:
        return None

    prices = [float(r["unit_price"]) for r in rows if r.get("unit_price") is not None]
    if len(prices) < 10:
        return None

    rets = []
    for i in range(1, len(prices)):
        if prices[i - 1] > 0:
            rets.append((prices[i] - prices[i - 1]) / prices[i - 1])
    if len(rets) < 9:
        return None

    first_p, last_p = prices[0], prices[-1]
    n_days = max(1, len(rets))
    total_ret = (last_p - first_p) / first_p if first_p > 0 else 0.0
    ann_ret = ((1.0 + total_ret) ** (252.0 / n_days) - 1.0) if total_ret > -0.99 else -0.99
    mean_d = sum(rets) / len(rets)
    var_d = sum((r - mean_d) ** 2 for r in rets) / max(1, len(rets) - 1)
    ann_vol = math.sqrt(var_d) * math.sqrt(252.0)

    neg_rets = [min(0.0, r) for r in rets]
    down_var = sum(r ** 2 for r in neg_rets) / max(1, len(neg_rets))
    ann_down_vol = math.sqrt(down_var) * math.sqrt(252.0)

    rf = 0.35
    sharpe = (ann_ret - rf) / ann_vol if ann_vol > 1e-6 else 0.0
    sortino = (ann_ret - rf) / ann_down_vol if ann_down_vol > 1e-6 else (2.5 if ann_ret > rf else 0.0)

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

    calmar = (ann_ret * 100.0) / max_dd_pct if max_dd_pct > 0.1 else (ann_ret * 10.0)

    pos_days = sum(1 for r in rets if r > 0)
    win_rate_pct = (pos_days / len(rets)) * 100.0

    sorted_rets = sorted(rets)
    var_idx = max(0, int(len(sorted_rets) * 0.05))
    var95_pct = abs(min(0.0, sorted_rets[var_idx])) * 100.0

    r30 = float(meta["ret_30d_pct"]) if meta.get("ret_30d_pct") is not None else round(sum(rets[-21:]) * 100, 2)
    r90 = float(meta["ret_90d_pct"]) if meta.get("ret_90d_pct") is not None else round(sum(rets[-63:]) * 100, 2)
    r1y = float(meta["ret_365d_pct"]) if meta.get("ret_365d_pct") is not None else round(ann_ret * 100, 2)
    rank_pct = float(meta["category_rank_pct"]) if meta.get("category_rank_pct") is not None else 50.0

    vals = [float(r["total_value"]) for r in rows if r.get("total_value") is not None]
    invs = [int(r["investor_count"]) for r in rows if r.get("investor_count") is not None]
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
    return {
        "fund_code": meta["code"],
        "days_analyzed": len(rows),
        "total_score": total_score,
        "grade": _grade_for_score(total_score),
        "metrics": metrics,
    }


def _attach_batch_scores(cur, funds: list[dict]) -> dict[str, dict]:
    """Toplu SQL sorgusuyla her fona befasim_score ve score_grade ekler."""
    if not funds:
        return {}
    codes = [f["code"] for f in funds]
    cur.execute(
        """
        SELECT fund_code, unit_price, investor_count, total_value
        FROM fund_prices
        WHERE fund_code = ANY(%s)
          AND price_date >= CURRENT_DATE - INTERVAL '375 days'
        ORDER BY fund_code ASC, price_date ASC
        """,
        (codes,),
    )
    grouped: dict[str, list[dict]] = defaultdict(list)
    for row in cur.fetchall():
        grouped[row["fund_code"]].append(row)

    details: dict[str, dict] = {}
    for f in funds:
        sc = _compute_befasim_score(f, grouped.get(f["code"], []))
        if sc:
            f["befasim_score"] = sc["total_score"]
            f["score_grade"] = sc["grade"]
            details[f["code"]] = sc
        else:
            f["befasim_score"] = None
            f["score_grade"] = None

    # Kategori içi kıyaslama puanı (0-100): her fon sadece kendi kategorisindeki rakipleriyle yarışır
    by_cat: dict[str, list[dict]] = defaultdict(list)
    for f in funds:
        if f.get("befasim_score") is not None:
            by_cat[f.get("category") or "Diğer"].append(f)

    for cat_funds in by_cat.values():
        scores = [float(x["befasim_score"]) for x in cat_funds]
        lo, hi = min(scores), max(scores)
        for x in cat_funds:
            if len(cat_funds) == 1 or hi == lo:
                x["category_score"] = round(float(x["befasim_score"]), 1)
            else:
                norm = (float(x["befasim_score"]) - lo) / (hi - lo)
                # 40-100 aralığına normalize ederek kategori lideri ve sıralamayı net göster
                x["category_score"] = round(40.0 + norm * 60.0, 1)
    for f in funds:
        if "category_score" not in f:
            f["category_score"] = None

    # 3Y (1095 gün) ve 5Y (1800 gün) getirileri tek toplu SQL ile ekle (önbellekte 15 dk saklanır)
    cur.execute(
        """
        SELECT DISTINCT ON (fund_code) fund_code, unit_price
        FROM fund_prices
        WHERE fund_code = ANY(%s)
          AND price_date <= CURRENT_DATE - INTERVAL '1080 days'
        ORDER BY fund_code ASC, price_date DESC
        """,
        (codes,),
    )
    p3y_map = {r["fund_code"]: float(r["unit_price"]) for r in cur.fetchall() if r["unit_price"]}

    cur.execute(
        """
        SELECT DISTINCT ON (fund_code) fund_code, unit_price
        FROM fund_prices
        WHERE fund_code = ANY(%s)
          AND price_date <= CURRENT_DATE - INTERVAL '1800 days'
        ORDER BY fund_code ASC, price_date DESC
        """,
        (codes,),
    )
    p5y_map = {r["fund_code"]: float(r["unit_price"]) for r in cur.fetchall() if r["unit_price"]}

    for f in funds:
        up = float(f["unit_price"]) if f.get("unit_price") else None
        p3 = p3y_map.get(f["code"])
        p5 = p5y_map.get(f["code"])
        f["ret_3y_pct"] = round(((up - p3) / p3) * 100.0, 2) if (up and p3 and p3 > 0) else None
        f["ret_5y_pct"] = round(((up - p5) / p5) * 100.0, 2) if (up and p5 and p5 > 0) else None

    return details


@app.api_route("/health", methods=["GET", "HEAD"])
def health():
    return {"status": "ok"}


@app.get("/funds")
def list_funds(
    category: Optional[str] = Query(default=None),
    q: Optional[str] = Query(default=None),
    sort: str = Query(default="score", pattern="^(score|category_score|ret_365d)$"),
    limit: int = Query(default=100, ge=1, le=500),
):
    with get_conn() as conn, conn.cursor() as cur:
        cached_all, _ = _get_cached_scored_funds(cur)

    items = cached_all
    if category:
        items = [f for f in items if f.get("category") == category]
    if q:
        ql = q.strip().lower()
        items = [
            f for f in items
            if ql in (f.get("code") or "").lower() or ql in (f.get("name") or "").lower()
        ]

    items = list(items)
    if sort == "score":
        items.sort(
            key=lambda x: (
                x.get("befasim_score") is not None,
                x.get("befasim_score") if x.get("befasim_score") is not None else -1.0,
                x.get("ret_365d_pct") if x.get("ret_365d_pct") is not None else -9999.0,
            ),
            reverse=True,
        )
    elif sort == "category_score":
        items.sort(
            key=lambda x: (
                x.get("category_score") is not None,
                x.get("category_score") if x.get("category_score") is not None else -1.0,
                x.get("befasim_score") if x.get("befasim_score") is not None else -1.0,
            ),
            reverse=True,
        )
    else:
        items.sort(
            key=lambda x: (
                x.get("ret_365d_pct") is not None,
                x.get("ret_365d_pct") if x.get("ret_365d_pct") is not None else -9999.0,
            ),
            reverse=True,
        )
    return {"items": items[:limit]}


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

        if not fund.get("risk_value") and len(history) >= 15:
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

        # Kategori ortalaması göreceli (%) eğrisi (15 dk RAM cache)
        import time as _t_cat
        cat_key = (fund.get("category") or "", int(days))
        cached_cat = _cat_avg_cache.get(cat_key)
        cat_avg_history = []
        cat_avg_return_pct = None
        if cached_cat and (_t_cat.time() - cached_cat[0]) < 900:
            cat_avg_history, cat_avg_return_pct = cached_cat[1], cached_cat[2]
        elif fund.get("category") and len(history) >= 2:
            try:
                cur.execute(
                    """
                    WITH cat_funds AS (
                      SELECT code FROM funds WHERE category = %s
                    ),
                    series AS (
                      SELECT
                        p.fund_code,
                        p.price_date,
                        p.unit_price,
                        FIRST_VALUE(p.unit_price) OVER (
                          PARTITION BY p.fund_code ORDER BY p.price_date ASC
                        ) AS base_price
                      FROM fund_prices p
                      JOIN cat_funds cf ON cf.code = p.fund_code
                      WHERE p.price_date >= CURRENT_DATE - (%s * INTERVAL '1 day')
                        AND p.unit_price > 0
                    )
                    SELECT
                      price_date,
                      AVG(((unit_price - base_price) / base_price) * 100.0) AS avg_rel_pct,
                      COUNT(*) AS fund_cnt
                    FROM series
                    WHERE base_price > 0
                    GROUP BY price_date
                    HAVING COUNT(*) >= 2
                    ORDER BY price_date ASC
                    """,
                    (fund["category"], days),
                )
                cat_rows = cur.fetchall()
                cat_avg_history = [
                    {
                        "price_date": str(r["price_date"]),
                        "rel_pct": round(float(r["avg_rel_pct"]), 3),
                    }
                    for r in cat_rows
                ]
                if len(cat_avg_history) >= 2:
                    cat_avg_return_pct = round(cat_avg_history[-1]["rel_pct"], 2)
                _cat_avg_cache[cat_key] = (_t_cat.time(), cat_avg_history, cat_avg_return_pct)
            except Exception:
                cat_avg_history = []
                cat_avg_return_pct = None

        return {
            "fund": fund,
            "history": history,
            "period_return_pct": period_return_pct,
            "category_avg_history": cat_avg_history,
            "category_avg_return_pct": cat_avg_return_pct,
        }


@app.get("/funds/{fund_code}/score")
def get_fund_score(fund_code: str):
    """
    12 metrikli şeffaf Befasım Puanı (toplam 100 puan).
    Tüm hesaplamalar doğrudan fund_prices tablosundaki gerçek günlük verilerden yapılır.
    """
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

    result = _compute_befasim_score(dict(meta), [dict(r) for r in rows])
    if not result:
        raise HTTPException(
            status_code=422,
            detail="12 metrikli puan hesabı için en az 10 günlük fiyat geçmişi gerekiyor.",
        )
    return result


@app.post("/ai/chat")
def ai_chat(req: AiChatRequest):
    """
    Befasım AI: Render üzerinde GEMINI_API_KEY ile çalışan, yalnızca gerçek
    Supabase BEFAS verilerine ve 12 metrikli Befasım Puanı'na dayalı veri analisti.
    """
    if not GEMINI_API_KEY:
        return {
            "configured": False,
            "answer": (
                "Befasım AI henüz aktifleştirilmedi.\n\n"
                "Render → befasim-api → Environment sekmesine GEMINI_API_KEY "
                "değişkenini ekleyip kaydettiğinde, gerçek BEFAS verilerin ve 12 metrikli "
                "Befasım Puanı ile burada sohbete hazır olacak."
            ),
            "referenced_funds": [],
            "disclaimer": SPK_DISCLAIMER,
        }

    mentioned_codes = set(re.findall(r"\b[A-ZÇĞİÖŞÜ]{3}\b", req.question.upper()))
    if req.fund_code:
        mentioned_codes.add(req.fund_code.upper().strip())

    with get_conn() as conn, conn.cursor() as cur:
        all_funds, score_details = _get_cached_scored_funds(cur)

    scored_funds = [f for f in all_funds if f.get("befasim_score") is not None]
    scored_funds.sort(key=lambda x: x["befasim_score"], reverse=True)
    top_funds = scored_funds[:10]

    # Her kategoriden en yüksek puanlı ilk 2 fon (PPF dışındaki çeşitlerin de adil görünmesi için)
    cat_groups: dict[str, list[dict]] = defaultdict(list)
    for f in scored_funds:
        cat_groups[f.get("category") or "Diğer"].append(f)
    cat_leaders_lines = []
    for cat_name, cf in sorted(cat_groups.items()):
        for f in cf[:2]:
            cat_leaders_lines.append(
                f"- [{cat_name}] {f['code']} ({f['name']}) | Genel: {f['befasim_score']}/100 | "
                f"Kategori İçi: {f.get('category_score')}/100 | Risk: {f.get('risk_value') or '—'}/7 | "
                f"1Y: {f.get('ret_365d_pct')}%"
            )

    focused_funds = [f for f in all_funds if f["code"] in mentioned_codes][:4]

    summary_lines = []
    for f in top_funds:
        summary_lines.append(
            f"- {f['code']} ({f['name']}) | Kategori: {f['category']} | "
            f"Befasım Puanı: {f['befasim_score']}/100 ({f['score_grade']}) | "
            f"Risk: {f.get('risk_value') or '—'}/7 | "
            f"30G: {f.get('ret_30d_pct')}% | 90G: {f.get('ret_90d_pct')}% | 1Y: {f.get('ret_365d_pct')}% | "
            f"Satış T+{f['sell_valor_days']} / Alış T+{f['buy_valor_days']}"
        )

    detail_lines = []
    for f in focused_funds:
        sc = score_details.get(f["code"])
        if sc:
            m_str = ", ".join(f"{m['name']}: {m['value']} ({m['score']}/{m['max_score']})" for m in sc["metrics"])
            detail_lines.append(
                f"### {f['code']} - {f['name']} | Toplam: {sc['total_score']}/100 ({sc['grade']})\n{m_str}"
            )

    referenced = [f["code"] for f in focused_funds] or [f["code"] for f in top_funds[:3]]

    system_prompt = (
        "Sen 'Befasım AI'sın — Befasım uygulamasının kendi BEFAS fon veri analisti.\n"
        "KESİN KURALLAR:\n"
        "1. Yalnızca aşağıda verilen gerçek Supabase/BEFAS verilerine ve 12 metrikli Befasım Puanı'na dayan. "
        "Veride olmayan hiçbir rakam, getiri veya fon kodu uydurma.\n"
        "2. SPK uyumluluğu gereği kesin 'al', 'sat' emri veya 'garanti kazanç' ifadesi kullanma; "
        "risk-getiri dengesini objektif veriyle açıkla.\n"
        "3. Kısa, anlaşılır, ferah ve profesyonel Türkçe yaz. Her paragraf ve her fon maddesi arasında MUTLAKA bir boş satır bırak (yazılar birbirine yapışmasın). Her fonu tek tek madde olarak yaz: Kod + Puan + Risk + 1Y Getiri + kısa yorum.\n"
        "4. 12 metrikli Befasım Puanı ağırlıkları: Sharpe (12), Sortino (10), Max Drawdown (10), "
        "Calmar (8), Kategori Sırası (10), 1Y Getiri (8), 90G Getiri (7), 30G Getiri (6), "
        "Pozitif Gün Oranı (8), VaR %95 (6), Para Girişi (8), Yatırımcı Akışı (7).\n"
        "5. 2026 BES kuralları: Devlet katkısı %20, yıllık fon değiştirme hakkı 12.\n\n"
        f"EN YÜKSEK PUANLI İLK {len(top_funds)} BEFAS FONU:\n"
        + ("\n".join(summary_lines) if summary_lines else "Henüz yeterli puanlanmış fon verisi yok.")
        + "\n\nKATEGORİ LİDERLERİ (PPF DIŞI ÇEŞİTLİLİK İÇİN HER KATEGORİDEN İLK 2):\n"
        + ("\n".join(cat_leaders_lines) if cat_leaders_lines else "—")
    )
    if detail_lines:
        system_prompt += "\n\nSORUDA GEÇEN / ODAKLANILAN FONLARIN 12 METRİK DETAYI:\n" + "\n\n".join(detail_lines)

    contents = []
    for turn in req.history[-6:]:
        role = turn.get("role")
        text = str(turn.get("text", "")).strip()
        if role in ("user", "model") and text:
            contents.append({"role": role, "parts": [{"text": text[:1000]}]})
    contents.append({"role": "user", "parts": [{"text": req.question}]})

    url = f"https://generativelanguage.googleapis.com/v1beta/models/{GEMINI_MODEL}:generateContent"
    payload = {
        "system_instruction": {"parts": [{"text": system_prompt}]},
        "contents": contents,
        "generationConfig": {"temperature": 0.35, "maxOutputTokens": 700},
    }

    try:
        with httpx.Client(timeout=25.0) as client:
            resp = client.post(url, params={"key": GEMINI_API_KEY}, json=payload)
        if resp.status_code != 200:
            raise HTTPException(
                status_code=502,
                detail=f"Gemini API hatası ({resp.status_code}). GEMINI_API_KEY değerini kontrol et.",
            )
        data = resp.json()
        candidates = data.get("candidates") or []
        parts = (candidates[0].get("content") or {}).get("parts") or [] if candidates else []
        answer = "".join(p.get("text", "") for p in parts).strip()
        if not answer:
            answer = "Yanıt üretilemedi, lütfen soruyu biraz daha açık sor."
    except httpx.TimeoutException:
        raise HTTPException(status_code=504, detail="Befasım AI yanıt süresi aşıldı, tekrar dene.")
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="Befasım AI servisine bağlanılamadı.")

    return {
        "configured": True,
        "answer": answer,
        "referenced_funds": referenced,
        "disclaimer": SPK_DISCLAIMER,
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
    code = req.fund_code.upper().strip()
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute("SELECT code FROM funds WHERE code = %s", (code,))
        if not cur.fetchone():
            raise HTTPException(status_code=404, detail=f"{code} fon kodu bulunamadı.")
        cur.execute(
            "INSERT INTO user_profiles (id) VALUES (%s) ON CONFLICT (id) DO NOTHING",
            (req.user_id,),
        )
        cur.execute(
            """
            INSERT INTO alert_rules (user_id, fund_code, condition_type, threshold_value, require_min_rights)
            VALUES (%s, %s, %s, %s, %s)
            RETURNING *
            """,
            (req.user_id, code, req.condition_type, req.threshold_value, req.require_min_rights),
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


class FcmTokenRequest(BaseModel):
    user_id: str
    fcm_token: str = Field(min_length=10, max_length=512)


@app.post("/devices/fcm-token")
def save_fcm_token(req: FcmTokenRequest):
    """FCM push bildirimi için cihaz token'ını Supabase user_profiles tablosuna kaydeder."""
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute(
            """
            INSERT INTO user_profiles (id, fcm_token)
            VALUES (%s, %s)
            ON CONFLICT (id) DO UPDATE SET fcm_token = EXCLUDED.fcm_token
            """,
            (req.user_id, req.fcm_token.strip()),
        )
        conn.commit()
        return {"saved": True}


class ParsePortfolioImageRequest(BaseModel):
    image_base64: str = Field(min_length=50)
    mime_type: str = Field(default="image/jpeg")


@app.post("/ai/parse-portfolio-image")
def parse_portfolio_image(req: ParsePortfolioImageRequest):
    """
    BES uygulaması ekran görüntüsünden Gemini multimodal ile
    birikim, devlet katkısı, aylık ödeme ve fon kodlarını JSON olarak çıkarır.
    """
    import json as _json

    if not GEMINI_API_KEY:
        raise HTTPException(status_code=503, detail="GEMINI_API_KEY tanımlı değil.")

    prompt = (
        "Bu görsel bir Türk Bireysel Emeklilik (BES) mobil uygulaması ekran görüntüsüdür. "
        "Görselde NET OLARAK okunabilen sayıları çıkar, okunamayan veya olmayan alanlara null yaz, "
        "kesinlikle tahmin/uydurma yapma. Sadece şu JSON formatında yanıt ver:\n"
        '{"own_balance_try": number|null, "state_contrib_try": number|null, '
        '"monthly_payment_try": number|null, "holdings": [{"code": "ABC", "weight_pct": number|null}]}'
    )
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{GEMINI_MODEL}:generateContent"
    payload = {
        "contents": [
            {
                "parts": [
                    {"text": prompt},
                    {"inline_data": {"mime_type": req.mime_type, "data": req.image_base64}},
                ]
            }
        ],
        "generationConfig": {
            "temperature": 0.1,
            "response_mime_type": "application/json",
            "maxOutputTokens": 400,
        },
    }
    try:
        with httpx.Client(timeout=25.0) as client:
            resp = client.post(url, params={"key": GEMINI_API_KEY}, json=payload)
        if resp.status_code != 200:
            raise HTTPException(status_code=502, detail=f"Görsel okuma hatası ({resp.status_code}).")
        data = resp.json()
        parts = (((data.get("candidates") or [{}])[0].get("content") or {}).get("parts") or [])
        text = "".join(x.get("text", "") for x in parts).strip()
        parsed = _json.loads(text)
        return parsed
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=422, detail="Görseldeki tutarlar net okunamadı. Daha net bir ekran görüntüsü dene.")


class WeeklyDigestPrefRequest(BaseModel):
    user_id: str
    enabled: bool


@app.post("/devices/weekly-digest")
def set_weekly_digest_pref(req: WeeklyDigestPrefRequest):
    """Haftalık sakin özet bildirimi tercihini Supabase üzerinde saklar."""
    uid = req.user_id.strip()
    if not uid:
        raise HTTPException(status_code=400, detail="user_id gerekli.")
    with get_conn() as conn:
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
            cur.execute(
                """
                INSERT INTO weekly_digest_prefs (user_id, enabled, updated_at)
                VALUES (%s, %s, NOW())
                ON CONFLICT (user_id)
                DO UPDATE SET enabled = EXCLUDED.enabled, updated_at = NOW()
                """,
                (uid, bool(req.enabled)),
            )
        conn.commit()
    return {"ok": True, "enabled": bool(req.enabled)}


_cat_avg_cache = {}
_version_cache = {"ts": 0.0, "data": None}


@app.get("/config/inflation")
def get_inflation_config():
    """Resmi yıllık TÜFE referans oranını döner. Render env ANNUAL_INFLATION_PCT veya Supabase app_settings ile APK'sız güncellenir."""
    default_rate = 30.08
    default_label = "TÜİK Kasım 2026 Yıllık TÜFE: %30,08"

    env_val = os.getenv("ANNUAL_INFLATION_PCT", "").strip()
    env_label = os.getenv("ANNUAL_INFLATION_LABEL", "").strip()
    if env_val:
        try:
            rate = float(env_val.replace(",", "."))
            return {
                "annual_inflation_pct": rate,
                "label": env_label or f"Resmi Yıllık TÜFE: %{rate:.2f}",
                "source": "env",
            }
        except ValueError:
            pass

    try:
        with get_conn() as conn:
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
                cur.execute("SELECT value, label FROM app_settings WHERE key = 'annual_inflation_pct' LIMIT 1")
                row = cur.fetchone()
                if row and row[0]:
                    rate = float(str(row[0]).replace(",", "."))
                    return {
                        "annual_inflation_pct": rate,
                        "label": row[1] or f"Resmi Yıllık TÜFE: %{rate:.2f}",
                        "source": "db",
                    }
    except Exception:
        pass

    return {
        "annual_inflation_pct": default_rate,
        "label": default_label,
        "source": "default",
    }


@app.get("/app/version")
def get_latest_app_version():
    """GitHub Releases üzerinde yayınlanan en son APK sürümünü döner (10 dk RAM cache)."""
    import re as _re
    import time as _time

    now = _time.time()
    if _version_cache["data"] is not None and (now - _version_cache["ts"]) < 600:
        return _version_cache["data"]

    repo = os.getenv("GITHUB_REPO", "omerdd228-web/befasim").strip()
    url = f"https://api.github.com/repos/{repo}/releases/latest"
    try:
        with httpx.Client(timeout=8.0, headers={"Accept": "application/vnd.github+json"}) as client:
            r = client.get(url)
        if r.status_code != 200:
            return {"build_number": 0, "tag_name": "", "apk_url": None, "release_url": None}
        j = r.json()
        tag = str(j.get("tag_name") or "")
        m = _re.search(r"(\d+)", tag)
        build_num = int(m.group(1)) if m else 0
        apk_url = None
        for asset in (j.get("assets") or []):
            name = str(asset.get("name") or "").lower()
            if name.endswith(".apk"):
                apk_url = asset.get("browser_download_url")
                break
        data = {
            "build_number": build_num,
            "tag_name": tag,
            "name": j.get("name") or tag,
            "apk_url": apk_url,
            "release_url": j.get("html_url"),
        }
        _version_cache["ts"] = now
        _version_cache["data"] = data
        return data
    except Exception:
        return {"build_number": 0, "tag_name": "", "apk_url": None, "release_url": None}
