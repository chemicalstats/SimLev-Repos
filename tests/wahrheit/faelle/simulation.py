"""Vorbereiteter Lauf (SIM, AUS): vorbereiteter Lauf, Kennzahl-Zusammenstellung, Geldmarktfall – Gegenstück zu simulation.R mit
denselben Kursen (daten.py). Quellen: quellen/simulation/q03_prep.R, q03b.R, q04.R, p05_zins.R."""
import math
import os
import sys
import warnings

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein import fingerabdruck, melde, zahl, simlev as s  # noqa: E402
import daten  # noqa: E402
import simlev._sim_base as B  # noqa: E402
import simlev._sim_blocks as K  # noqa: E402
import simlev._sim_prepared as P  # noqa: E402


def gleit(x, n=50):
    o = [math.nan] * len(x); t = 0.0
    for i, v in enumerate(x):
        t = t + v
        if i >= n: t = t - x[i - n]
        if i >= n - 1: o[i] = t / n
    return o


def sig(df, k, num):
    for j in range(1, k + 1):
        x = df[f"A{j}"].tolist(); m = gleit(x); b = [(not math.isnan(mi)) and xi > mi for xi, mi in zip(x, m)]
        df[f"b{j}"] = [float(v) for v in b] if num else b
        df[f"s{j}"] = [float(not v) for v in b] if num else [not v for v in b]
    return df


def strat(k, **kw):
    return s.create_strategy(**{f"A{j}": s.asset_config(share=1 / k, **kw) for j in range(1, k + 1)})


def mksig(k):
    return s.create_strategy(**{f"A{j}": s.asset_config(share=1 / k, trading="signal", signal_buy=f"b{j}", signal_sell=f"s{j}") for j in range(1, k + 1)})


def inhalt(r):
    d = dict(r); d["trades"] = r.trades; return d


dc = s.dca_plan(value=300, span=1, unit="month"); rbm = s.rebalance_plan(span=1, unit="month")
G = {
    "rbm": (strat, dict(rebalance=rbm), None),
    "fund_dca_fee": (lambda k: strat(k, partial_exemption=30, spread=0.1), dict(rebalance=rbm, dca=dc, tax=s.tax_profile(base_rate=2),
                                                                                  costs=s.sim_costs(order_fee=1, custody_fee=0.3), liquidate=True, risk_free=2), None),
    "band_ganz": (strat, dict(rebalance=s.rebalance_plan(days=list(range(1, 32)), thresh=5), fractions=False, start_value=1e5, cash_rate=1), None),
    "signal01": (mksig, dict(costs=s.sim_costs(order_fee=1)), True),
    "ps_dca": (lambda k: strat(k, tax_regime="private_sale"), dict(dca=dc, rebalance=rbm, tax=s.tax_profile(), liquidate=True), None),
    "signal_logisch": (mksig, dict(costs=s.sim_costs(order_fee=1)), False),
}
gg = gn = ls = ln = 0
for fn, (mk, args, num) in G.items():
    for k in (1, 5):
        for sd in (3, 8):
            st = mk(k); df = daten.mkdaten(2520, k, sd); df2 = daten.mkdaten(2520, k, sd + 100)
            if num is not None: df = sig(df, k, num); df2 = sig(df2, k, num)
            ref = s.simulation(df2, st, **args)
            own = B._sim_study()
            with warnings.catch_warnings(record=True) as w:
                warnings.simplefilter("always")
                for _ in range(3): K._sim_call(df, st, dict(args))
            meld = [str(x.message) for x in w]
            prep = B._StudyCache.prep
            rp = P._prep_run(prep[0][2], df2) if prep else None
            B._sim_study_end(own)
            ok_rp = rp is not None and rp is not getattr(P, "_UNSTABLE", object())
            if fn in ("ps_dca", "signal_logisch"):
                ln += 1
                if not ok_rp and not any(("vorbereit" in m.lower() or "prepared" in m.lower()) for m in meld): ls += 1
            else:
                gn += 1
                if ok_rp and fingerabdruck(inhalt(rp)) == fingerabdruck(inhalt(ref)): gg += 1
melde("SIM-LAUF-1", "vorbereitete Läufe bitgleich zu simulation()", f"{gg}/{gn}", "16/16", gg == 16 and gn == 16)
melde("SIM-LAUF-2", "Gestaltungen ohne vorbereiteten Lauf und ohne Meldung", f"{ls}/{ln}", "0/8", ls == 0)


def rel(a, b):
    return a is not None and b is not None and not (math.isnan(a) or math.isnan(b)) and abs(a - b) <= 1e-12 * max(1, abs(a), abs(b))


def wert(m, n):
    idx = [i for i in m.index if str(i).lower() == n]
    return float(m.loc[idx[0]].iloc[0]) if idx else math.nan


df = daten.mkdaten(2520, 1, 7); r = s.simulation(df, strat(1), risk_free=2)
m0 = s.result_analysis(r)["metrics"]; m2 = s.result_analysis(r, risk_free=2)["metrics"]
for kz in ("sharpe", "sortino"):
    a = float(r["statistics"][kz])
    melde("SIM-LAUF-3", f"{kz} simulation(risk_free = 2) gegen result_analysis(r)", f"{zahl(a)} {zahl(wert(m0, kz))}", "gleich (relativ 1e-12)", rel(a, wert(m0, kz)))
    melde("SIM-LAUF-3", f"{kz} simulation(risk_free = 2) gegen result_analysis(r, risk_free = 2)", f"{zahl(a)} {zahl(wert(m2, kz))}", "gleich (relativ 1e-12)", rel(a, wert(m2, kz)))
import pandas as pd  # noqa: E402
d = [(x - df["date"].iloc[0]).days for x in df["date"]]
gm = pd.DataFrame({"date": df["date"], "A1": [100 * 1.02 ** (t / 365.25) for t in d]})
sv = s.simulation(gm, strat(1), risk_free=2); a = s.result_analysis(sv, risk_free=2)["metrics"]
for kz in ("sharpe", "sortino"):
    v = sv["statistics"][kz]; v = math.nan if v is None else float(v)
    melde("SIM-LAUF-4", f"Geldmarkt {kz} simulation", zahl(v), "NA", math.isnan(v))
    melde("SIM-LAUF-4", f"Geldmarkt {kz} result_analysis", zahl(wert(a, kz)), "NA", math.isnan(wert(a, kz)))
