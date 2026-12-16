#!/usr/bin/env python3
"""Messbasis SimLev, Python (tests/werkzeuge/bench). Aufgaben siehe README.md.

Aufruf aus der Repo-Wurzel::

    LC_ALL=C.UTF-8 python3 tests/werkzeuge/bench/bench.py [ausgabe.csv] [aufgaben]

aufgaben: kommagetrennt (z. B. T1,T8), Voreinstellung alle außer P1 (= P1c1,
P1c2: bootstrap mit cores=1 und 2, Fork; nur auf Anforderung). Je Aufgabe 1
Aufwärmlauf (erster_lauf_s), dann 3 gemessene Läufe (Median, Min, Max). Ein
Kern: cores=1, wo die Funktion es kennt; BLAS-Threads setzt run.py. Die Daten
entstehen mit dem Zufall von SimLev (simlev_seed, simlev._gzu_lib; seit 1.0.0)
und sind dieselben Zahlen wie in bench.R (Prüfsumme in der Ausgabe).
"""
import contextlib
import io
import os
import statistics
import sys
import time
import warnings

ROOT = os.getcwd()
sys.path.insert(0, os.path.join(ROOT, "python"))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join("tests", "werkzeuge", "bench", "out", "python.csv")
ONLY = sys.argv[2].split(",") if len(sys.argv) > 2 else None
RUNS = 3

t0 = time.perf_counter()
import simlev as sl  # noqa: E402
T_LOAD = time.perf_counter() - t0

import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402
from simlev import _pz_gzu as rng_pz_gzu, _gzu_lib as rng_gzu  # noqa: E402  (seit 1.0.0: Zufall von SimLev)
from simlev._r.rnum import r_cumprod, r_sum  # noqa: E402
from simlev._boo_ms_garch import _ms_garch_fit  # noqa: E402

# Sprache in der CSV: "Python" (seit 1.0.0 ist die C-Erweiterung simlev._ext Pflicht; die
# frühere Sprache "Python ohne C" mit reinen Python-Kernen und SIMLEV_NO_EXT=1 gibt es nicht mehr)
LANG = "Python"


def dates(start, n):
    return pd.date_range(start, periods=n, freq="D")


def path(level, n, m, s):
    return level * r_cumprod(1 + rng_pz_gzu.rnorm(n, m, s))


# ── Daten wie bench.R ──
sl.simlev_seed(1); n = 10958
A = path(100, n, 3e-4, 0.01); B = path(50, n, 1e-4, 0.003)
d30 = pd.DataFrame({"date": dates("1995-01-01", n), "A": A, "B": B})
sl.simlev_seed(7); n = 7305
cols = {}
for nm, m, s in (("aktien", 3e-4, 0.011), ("bonds", 1e-4, 0.003), ("gold", 2e-4, 0.009), ("em", 3e-4, 0.014)):
    cols[nm] = path(100, n, m, s)
d = pd.DataFrame({"date": dates("2000-01-01", n), **cols})
W = (1 + rng_pz_gzu.rnorm(30 * 2000, 0.05, 0.15)).reshape((30, 2000), order="F")


def sim_msgjr(n, om, al, ga, be, P, seed):
    sl.simlev_seed(seed); K = len(om)
    om, al, ga, be, P = (np.asarray(v, dtype=float) for v in (om, al, ga, be, P))
    hk = om / (1 - al - ga / 2 - be); s = 1; y = np.zeros(n)
    for t in range(1, n + 1):
        if t > 1:
            s = int(rng_gzu.sample(K, 1, prob=P[s - 1, :])[0]); e = y[t - 2]
            hk = om + (al + ga * float(e < 0)) * (e * e) + be * hk
        y[t - 1] = np.sqrt(hk[s - 1]) * rng_pz_gzu.rnorm(1)[0]
    return y


y8 = sim_msgjr(2000, [2e-6, 2e-5], [0.02, 0.05], [0.04, 0.10], [0.92, 0.85], [[0.99, 0.01], [0.03, 0.97]], 7)


def fp(x):
    return "%.17g" % float(r_sum(np.ravel(np.asarray(x), order="F")))


print("Daten: S30 %s, T %s, W %s, T8 %s" % (fp(d30["A"].to_numpy()), fp(d["em"].to_numpy()), fp(W), fp(y8)))
# seit 1.6.5 (Messung gegen 1.6.4): T10 drei Signale aus einer Kursreihe mit 10^6 Zeilen (Seed 3)
sl.simlev_seed(3); x10 = path(100, 1000000, 2e-4, 0.01)
s10 = [sl.signal_sma(x10, n=200), sl.signal_volatility(x10, n=20, threshold=25), sl.signal_momentum(x10, n=60)]
print("Daten2: T10 %s, Signale %s" % (fp(x10), " ".join("%d" % (int(np.sum(np.asarray(z["buy"]) == True)) + 2 * int(np.sum(np.asarray(z["sell"]) == True))) for z in s10)))

st30 = sl.create_strategy(A=sl.asset_config(asset_class="etf", trading="bnh", share=0.7), B=sl.asset_config(asset_class="etf", trading="bnh", share=0.3))
cfg = sl.bootstrap_config({"akt": "aktien"}, input="prices")
st = sl.create_strategy(akt=sl.asset_config(asset_class="etf", trading="bnh"))
A4 = ["aktien", "bonds", "gold", "em"]
# seit 1.6.5: T3s Studie mit zwei Anlagen, Steuer und Rebalancing (Blocklänge fest 20, in 1.6.4 und 1.6.5 gleich);
# T9 bootstrap_pooled aus zwei Ländern (aktien, em als Spalte A)
cfg2 = sl.bootstrap_config({"akt": "aktien", "bo": "bonds"}, input="prices")
st2 = sl.create_strategy(akt=sl.asset_config(asset_class="etf", trading="bnh", share=0.6), bo=sl.asset_config(asset_class="etf", trading="bnh", share=0.4))
ds9 = {"x": pd.DataFrame({"date": d["date"], "A": d["aktien"]}), "y": pd.DataFrame({"date": d["date"], "A": d["em"]})}
# seit 1.6.6 (Messung gegen 1.6.5): T11 quantile_regression, n = 5 000, zwei Regressoren (Seed 11); T14 gleitender
# Median auf den ersten 200 000 Zeilen von x10. Aufgaben mit Funktionen, die es erst seit 1.6.6 gibt (T13, T14, T15),
# entfallen in älteren Ständen.
sl.simlev_seed(11); x11 = np.column_stack([rng_pz_gzu.rnorm(5000), rng_pz_gzu.rnorm(5000)]); y11 = 1 + 0.5 * x11[:, 0] - 0.3 * x11[:, 1] + rng_pz_gzu.rnorm(5000)
x14 = x10[:200000]
print("Daten3: T11 %s %s" % (fp(x11), fp(y11)))
NEU166 = hasattr(sl, "indicator_ma")

TASKS = {
    "S30": lambda: sl.simulation(d30, st30, start_value=1e4, dca=sl.dca_plan(value=200, span=1), rebalance=sl.rebalance_plan(unit="quarter"), tax=sl.tax_profile(base_rate=2)),
    # seit 1.6.6: T1 und T3 mit fester Blocklänge L = 20 (wie bis 1.6.4 der Standard), "auto"
    # (Standard seit 1.6.5) als eigene Aufgaben T1a und T3a
    "T1": lambda: sl.bootstrap(d, cfg, method="stationary", n=200, seed=1, progress=False, path_length=2520, params={"L": 20}, cores=1),
    "T1a": lambda: sl.bootstrap(d, cfg, method="stationary", n=200, seed=1, progress=False, path_length=2520, params={"L": "auto"}, cores=1),
    "T2": lambda: sl.bootstrap(d, cfg, method="garch", n=50, seed=1, progress=False, path_length=2520, cores=1),
    "T3": lambda: sl.bootstrap_study(d, cfg, "stationary", n=50, path_length=2520, seed=1, progress=False, params={"L": 20},
                                     strategies={"a": st}, cores=1),
    "T3a": lambda: sl.bootstrap_study(d, cfg, "stationary", n=50, path_length=2520, seed=1, progress=False, params={"L": "auto"},
                                      strategies={"a": st}, cores=1),
    "T4": lambda: sl.withdrawal_simulation(W, rule=sl.withdrawal_rule(type="constant", rate=4), start_value=1e6),
    # Entnahme mit Steuern (Satz mit Kirchensteuer und Günstigerprüfung) und mit Tarifweg (Veranlagung je Planjahr)
    "T4s": lambda: sl.withdrawal_simulation(W, rule=sl.withdrawal_rule(type="constant", rate=4), start_value=1e6, base_rate=2.5,
                                            cost_basis=60, tax=sl.tax_profile(church_tax=9, guenstigerpruefung=True,
                                                                              income=sl.income_rate(30))),
    "T4t": lambda: sl.withdrawal_simulation(W, rule=sl.withdrawal_rule(type="constant", rate=4), start_value=1e6, base_rate=2.5,
                                            cost_basis=60, tax=sl.tax_profile(church_tax=9, guenstigerpruefung=True,
                                                                              income=sl.income_tariff(40000))),
    "T5": lambda: sl.dependence_analysis(d, A4, copulas=False),
    "T6": lambda: sl.portfolio_optimize(d, assets=A4, method="min_cvar"),
    "T7": lambda: sl.portfolio_optimize(d, assets=A4, method="hrp"),
    "T8": lambda: _ms_garch_fit(y8, 2, "gjrGARCH"),
    "T3s": lambda: sl.bootstrap_study(d, cfg2, "stationary", n=200, path_length=2520, seed=1, progress=False, params={"L": 20},
                                      strategies={"a": st2}, sim_args={"rebalance": sl.rebalance_plan(unit="quarter"),
                                                                        "tax": sl.tax_profile(base_rate=2)}, cores=1),
    "T4m": lambda: sl.withdrawal_max_rate(W, rule=sl.withdrawal_rule(type="constant"), success=0.9),
    "T9": lambda: sl.bootstrap_pooled(ds9, "A", n=2000, years=15, frequency="month", seed=1),
    "T10": lambda: sl.signal_combine(s10[0], s10[1], s10[2]),
    # seit 1.6.6: max_sharpe (auch mit resample), quantile_regression, signal_sma auf 10^6 Zeilen, Indikatoren, Copulas
    "T6s": lambda: sl.portfolio_optimize(d, assets=A4, method="max_sharpe"),
    "T6r": lambda: sl.portfolio_optimize(d, assets=A4, method="max_sharpe", resample=200, seed=1),
    "T11": lambda: sl.quantile_regression(y11, X=x11, tau=0.05),
    "T12": lambda: sl.signal_sma(x10, n=200),
    "T13": lambda: sl.indicator_ma(x10, n=20),
    "T14": lambda: sl.indicator_quantile(x14, n=20, stat="median"),
    "T15": lambda: sl.copula_vine_fit(d, assets=A4),
    "T16": lambda: sl.scenario_copula(d, A4, n=10000, seed=1),
    "P1c1": lambda: sl.bootstrap(d, cfg, method="stationary", n=400, seed=1, progress=False, path_length=2520, cores=1),
    "P1c2": lambda: sl.bootstrap(d, cfg, method="stationary", n=400, seed=1, progress=False, path_length=2520, cores=2),
}
if ONLY:
    ONLY = [t for a in ONLY for t in (["P1c1", "P1c2"] if a == "P1" else [a])]
    TASKS = {k: v for k, v in TASKS.items() if k in ONLY}
else:
    TASKS = {k: v for k, v in TASKS.items() if not k.startswith("P")}
if not NEU166:
    TASKS = {k: v for k, v in TASKS.items() if k not in ("T13", "T14", "T15")}


def el(f):
    with warnings.catch_warnings(), contextlib.redirect_stderr(io.StringIO()), contextlib.redirect_stdout(io.StringIO()):
        warnings.simplefilter("ignore")
        t = time.perf_counter()
        f()
        return time.perf_counter() - t


rows = [("Laden", LANG, T_LOAD, T_LOAD, T_LOAD, T_LOAD)]
for k, f in TASKS.items():
    first = el(f)
    ts = [el(f) for _ in range(RUNS)]
    rows.append((k, LANG, statistics.median(ts), min(ts), max(ts), first))
    print("%-4s median %.3f s (min %.3f, max %.3f; erster Lauf %.3f)" % (k, rows[-1][2], min(ts), max(ts), first), flush=True)
os.makedirs(os.path.dirname(OUT) or ".", exist_ok=True)
with open(OUT, "w", encoding="utf-8") as fh:
    fh.write("aufgabe,sprache,median_s,min_s,max_s,erster_lauf_s\n")
    for r in rows:
        fh.write("%s,%s,%.4f,%.4f,%.4f,%.4f\n" % r)
print("->", OUT)
