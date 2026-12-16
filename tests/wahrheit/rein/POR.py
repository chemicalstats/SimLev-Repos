"""Reine Fälle POR: Portfolio (portfolio_optimize mit jedem Verfahren und jedem Kovarianzschätzer, Resampling,
portfolio_frontier, portfolio_rolling, portfolio_cpcv, portfolio_risk_contributions, portfolio_returns,
portfolio_template, scenario_entropy_pooling mit allen Annahmearten view_*; Druck und Zeichnung von SimLevWeights auf
vorbereiteten Gewichten aus eingaben.pkl)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, eingaben, fall, korr_daten, s  # noqa: E402,F401
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402

E = eingaben()
df = korr_daten(1300, 4, rho=0.4, seed=81, zustand=1)
A = ["A1", "A2", "A3", "A4"]
rm = np.diff(df[A].to_numpy(), axis=0)[::5] / df[A].to_numpy()[:-1][::5]    # einfache Renditen als Matrix


@fall
def por_jedes_verfahren():
    for m in ("min_variance", "max_sharpe", "mean_variance", "max_diversification", "risk_parity", "hrp", "min_cvar",
              "min_cdar", "inverse_vol", "equal"):
        s.portfolio_optimize(df, assets=A, method=m)


@fall
def por_jede_kovarianz():
    for c in ("sample", "ledoit_wolf", "ewma", "denoise", "gerber", "gerber_a1"):
        s.portfolio_optimize(df, assets=A, cov=c, method="min_variance")
        s.portfolio_optimize(df, assets=A, cov=c, method="risk_parity")


@fall
def por_grenzen_mu_budget_frequenz():
    repr(s.portfolio_optimize(df, assets=A, method="max_sharpe", lower=0.05, upper={"A1": 0.5}, mu=[5, 4, 3, 6], risk_free=1, frequency="month"))
    s.portfolio_optimize(rm, method="mean_variance", risk_aversion=10, mu=4, upper=[0.4, 0.4, 0.4, 0.4])
    s.portfolio_optimize(df, assets=A, method="risk_parity", budget={"A1": 2, "A2": 1, "A3": 1}, frequency="day")
    s.portfolio_optimize(df, assets=A, method="min_cvar", alpha=0.1, cvar_coarse=False, upper=26)
    s.portfolio_optimize(df, assets=A, method="min_cdar", alpha=0.2, upper=float("inf"))
    s.portfolio_optimize(df, assets=["A1"], method="max_diversification")
    s.portfolio_optimize(df, assets=A, method="max_diversification", lower=[0.1, 0, 0, 0], upper=0.6)


@fall
def por_resampling():
    s.portfolio_optimize(df, assets=A, method="min_variance", resample=5, seed=1)
    s.portfolio_optimize(df, assets=A, method="max_sharpe", resample=4, block=3, seed=2)


@fall
def por_effizienzgrenze():
    repr(s.portfolio_frontier(df, assets=A, n=8))
    s.portfolio_frontier(rm, n=6, lower=0.05, upper=0.5, cov="ledoit_wolf", risk_free=1)
    s.portfolio_frontier(df, assets=A, n=5, cov="gerber", frequency="month")


@fall
def por_rollierend():
    s.portfolio_rolling(df, A, window=2, every="quarter")
    s.portfolio_rolling(df, A, method="risk_parity", periods=12, every="year", frequency="month")
    s.portfolio_rolling(df, A, method="max_sharpe", window=2, every="year", cov="ledoit_wolf", upper=0.6)


@fall
def por_cpcv():
    repr(s.portfolio_cpcv(df, assets=A, n_groups=4, test_groups=1))
    s.portfolio_cpcv(rm, methods={"mv": {"method": "min_variance", "cov": "ledoit_wolf"}, "hrp": {"method": "hrp"}},
                     n_groups=5, test_groups=2, purge=1, embargo=0)


@fall
def por_risikobeitraege():
    o = s.portfolio_optimize(df, assets=A)
    s.portfolio_risk_contributions(df, o)
    s.portfolio_risk_contributions(df, {"A1": 0.5, "A2": 0.5}, measure="cvar", alpha=0.1, frequency="day")
    s.portfolio_risk_contributions(rm, {"A1": 0.3, "A2": 0.3, "A3": 0.4}, cov="ewma")


@fall
def por_renditen():
    c = {"a": {"A1": 0.6, "A2": 0.4}, "b": {"A1": 1.0}}
    s.portfolio_returns(df, c)
    s.portfolio_returns(df, [{"A1": 0.5, "A3": 0.5}, {"A2": 1.2, "A4": -0.2}], frequency="quarter")
    s.portfolio_returns(df, c, frequency="month")


@fall
def por_vorlagen():
    s.portfolio_template()
    for n in ("60_40", "permanent", "all_weather", "golden_butterfly", "three_fund", "hfea", "stocks_gold"):
        s.portfolio_template(n)
    s.portfolio_template("60_40", map={"stocks": "A1"}, partial_exemption={"A1": 30})


@fall
def por_entropy_pooling():
    v = [s.view_mean("A1", 0.3), s.view_vol("A2", 2.0, op="<="), s.view_cor("A1", "A2", 0.2, op=">="),
         s.view_prob("A1 < -2", 0.1, op=">="), s.view_rank(["A3", "A4"])]
    s.scenario_entropy_pooling(df, A, v)
    s.scenario_entropy_pooling(df, A, [s.view_mean("Z1", 2.5, op=">="), s.view_prob(lambda d: d["A1"] > d["A2"], 0.6)],
                               states=["Z1"], frequency="month")
    s.scenario_entropy_pooling(pd.DataFrame(rm * 100, columns=A), A, [s.view_mean("A2", 0.1, op="<="), s.view_vol("A1", 1.5), s.view_cor("A3", "A4", -0.1, op="<=")],
                               prior=np.linspace(1, 2, len(rm)))
    s.scenario_entropy_pooling(df, A, [], frequency="day")


@fall
def por_gewichte_objekt():
    w = E["gewichte"]   # SimLevWeights entsteht nur in TAK; Druck und Zeichnung gehören zu POR
    repr(w); w.plot(); w.plot(width=600, height=300, main="Gewichte")


ausfuehren()
