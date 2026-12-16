"""Reine Fälle UEB: Überanpassung und Parametersuche (param_space, param_range, param_search mit Raster, Zufall und LHS,
param_plateau, param_bootstrap, overfit_pbo, overfit_walk_forward, overfit_reality_check, sharpe_deflated,
sharpe_haircut, sharpe_probabilistic, sharpe_min_track_record, sharpe_test). Strategie, Sparplan, Bootstrap-Konfiguration
und Simulationsergebnis kommen vorbereitet aus eingaben.pkl."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, eingaben, fall, korr_daten, s  # noqa: E402,F401
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402

E = eingaben()
df = daten.mkdaten(2400, 2, 91)
k = korr_daten(1500, 12, rho=0.3, seed=93)
rt = np.diff(k[[f"A{j}" for j in range(1, 13)]].to_numpy(), axis=0) / k[[f"A{j}" for j in range(1, 13)]].to_numpy()[:-1]
tage = k["date"].iloc[1:].to_numpy()
r1, r2 = rt[:, 0], rt[:, 1]


def bauer(p):
    return {"strategy": E["st"], "args": {"rebalance.span": p["span"]}}


S = {}


def suche():
    if "g" not in S:
        S["g"] = s.param_search(df, bauer, s.param_space(span=[1, 2, 3, 4], x=s.param_range(0, 1, n=3)), sim_args=E["sim_args"], cores=1)
    return S["g"]


@fall
def ueb_raum_und_bereich():
    repr(s.param_range(1, 10)); s.param_range(1, 100, n=4, log=True); s.param_range(0, 1, step=0.25); s.param_range(2, 9, integer=True)
    repr(s.param_space(a=[1, 2], b=s.param_range(0, 1), c=["x", "y"], d=[True, False]))
    s.SimLevBoundsPercent("Obergrenze über 1")


@fall
def ueb_suche_raster_zufall_lhs():
    g = suche(); repr(g); g.summary(); g.summary(top=3)
    s.param_search(df, bauer, s.param_space(span=s.param_range(1, 6, integer=True), w=s.param_range(0.1, 10, log=True)),
                   method="random", n=5, seed=1, sim_args=E["sim_args"], cores=1, keep_returns="none")
    s.param_search(df, bauer, s.param_space(span=s.param_range(1, 6, integer=True), w=s.param_range(0, 1)), method="lhs", n=5,
                   seed=2, sim_args=E["sim_args"], cores=1, constraint=lambda p: p["w"] < 0.9, objective="max_drawdown", maximize=False,
                   burn_in=20)
    s.param_search(df, None, s.param_space(**{"rebalance.span": [1, 3]}), strategy=E["st"], sim_args=E["sim_args"], cores=1,
                   metrics=lambda r: {"sharpe": 1.0, "cagr": 0.0})


@fall
def ueb_plateau():
    g = suche()
    s.param_plateau(g); s.param_plateau(g, radius=2, weighted=True); s.param_plateau(g, metric="cagr")
    z = s.param_search(df, bauer, s.param_space(span=s.param_range(1, 6, integer=True), w=s.param_range(0, 1)), method="random", n=6,
                       seed=3, sim_args=E["sim_args"], cores=1)
    s.param_plateau(z, k=3); s.param_plateau(z, k=2, weighted=True)


@fall
def ueb_param_bootstrap():
    g = suche()
    s.param_bootstrap(g, E["boot2_data"], E["boot_cfg"], top=2, n=3, seed=1, cores=1, progress=False, path_length=300)
    s.param_bootstrap(g, E["boot2_data"], E["boot_cfg"], ids=[1, 3], by="plateau", n=3, seed=2, cores=1, progress=False,
                      method="block", params={"block_length": 10}, include={"bh": E["st1"]}, path_length=300)


@fall
def ueb_pbo():
    repr(s.overfit_pbo(suche(), S=4))
    s.overfit_pbo(rt, S=6, metric="sortino", frequency="day")
    s.overfit_pbo(rt, S=4, metric="geometric", dates=tage, frequency="month", risk_free=2)
    s.overfit_pbo(pd.DataFrame(rt), S=8, metric="mean", dates=tage, n_splits=20, seed=1)


@fall
def ueb_walk_forward():
    g = suche()
    repr(s.overfit_walk_forward(g, train=3, test=1))
    s.overfit_walk_forward(g, train=2, test=1, step=0.5, anchored=True, metric="sortino", select="plateau", correlation="kendall")
    s.overfit_walk_forward(g, train=2, test=1, step=2, metric="geometric", risk_free=1, correlation="pearson")
    s.overfit_walk_forward(g, train=2, test=1, metric="mean")


@fall
def ueb_reality_check():
    repr(s.overfit_reality_check(suche(), B=50, seed=1))
    s.overfit_reality_check(rt, benchmark=1, B=50, frequency="day", seed=2)
    s.overfit_reality_check(rt, benchmark=r1 * 0.5, B=50, block=4, frequency="day", seed=3)
    s.overfit_reality_check(rt, benchmark=None, B=30, dates=tage, frequency="month", seed=4)


@fall
def ueb_sharpe_deflated():
    repr(s.sharpe_deflated(suche()))
    s.sharpe_deflated(rt, frequency="day", effective=True, rho_method="linear", expected_max="bailey")
    s.sharpe_deflated(rt, id=2, dates=tage, frequency="month", risk_free=1, n_trials=50)
    s.sharpe_deflated(rt[:, :1], frequency="day", n_trials=10)
    s.sharpe_deflated(rt[:, :1], frequency="day", n_trials=10, var_sr=0.5)


@fall
def ueb_sharpe_haircut():
    s.sharpe_haircut(suche())
    s.sharpe_haircut(rt, frequency="day", distribution="normal", n_tests=40)
    s.sharpe_haircut(np.array([0.4, 0.8, 1.1]), n_obs=260, ppy=52)
    s.sharpe_haircut(rt, dates=tage, frequency="month", risk_free=1)


@fall
def ueb_sharpe_einzeln():
    s.sharpe_probabilistic(r1)
    s.sharpe_probabilistic(r1, benchmark=0.5, ppy=252)
    s.sharpe_min_track_record(r1, frequency="day")
    s.sharpe_min_track_record(E["res"], target=0.3, prob=0.9)
    s.sharpe_min_track_record(pd.DataFrame({"date": df["date"], "value": df["A1"]}), frequency="month", ppy=12)


@fall
def ueb_sharpe_test():
    s.sharpe_test(r1, r2, frequency="day")
    s.sharpe_test(r1, r2, kernel="qs", prewhiten=True)
    s.sharpe_test(r1, r2, method="bootstrap", B=50, seed=1)
    s.sharpe_test(r1, r2, method="bootstrap", B=50, studentize=False, block=5, seed=2)
    s.sharpe_test(r1, r2, method="bootstrap", B=50, kernel="bartlett", prewhiten=False, block=10, seed=3)
    s.sharpe_test(E["res"], E["res_steuer"], frequency="month")
    s.sharpe_test(pd.DataFrame({"date": df["date"], "value": df["A1"]}), pd.DataFrame({"date": df["date"], "value": df["A2"]}), ppy=52)


ausfuehren()
