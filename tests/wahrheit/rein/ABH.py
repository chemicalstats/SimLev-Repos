"""Reine Fälle ABH: Abhängigkeit (copula_fit, copula_vine_fit, dependence_analysis, dependence_dcc, dependence_validate,
quantile_regression, scenario_copula, tail_covar, tail_dependence, tail_regression); jede Copula-Familie mit Drehung,
jede Vine-Struktur, jedes Auswahlkriterium und jede Renditefrequenz. Das Bootstrap-Ergebnis für dependence_validate
kommt vorbereitet aus eingaben.pkl."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, eingaben, fall, garch_daten, korr_daten, s  # noqa: E402,F401
import numpy as np  # noqa: E402

E = eingaben()
df = korr_daten(1300, 3, rho=0.5, seed=41, zustand=2)
r = np.diff(np.log(df[["A1", "A2", "A3"]].to_numpy()), axis=0)
x, y = r[:400, 0], r[:400, 1]
neg = -y


@fall
def abh_copula_standard_kriterien():
    s.copula_fit(x, y)
    s.copula_fit(x, y, "all", criterion="bic")
    s.copula_fit(x, neg, criterion="aic")


@fall
def abh_copula_jede_familie():
    for f in ("gaussian", "t", "frank", "clayton", "gumbel", "joe", "galambos", "tawn1", "tawn2"):
        s.copula_fit(x, y, [f])
    for f in ("clayton", "gumbel", "joe", "galambos", "tawn1", "tawn2"):
        s.copula_fit(x, y, [f + "_180"], criterion="bic_aic")
        s.copula_fit(x, neg, [f + "_90", f + "_270"])


@fall
def abh_vine_strukturen():
    s.copula_vine_fit(df, assets=["A1", "A2", "A3"])
    s.copula_vine_fit(df[["date", "A1", "A2", "A3"]], structure="cvine", criterion="aic", frequency="day")
    s.copula_vine_fit(r[:300], structure="dvine", families=["gaussian", "clayton_180", "gumbel"], criterion="bic")
    v = s.copula_vine_fit(df, assets=["A1", "A2", "A3"], structure="cvine", order=["A2", "A1", "A3"], truncation=1,
                          independence=0.05, frequency="month")
    v.summary(); repr(v)
    s.copula_vine_fit(df, assets=["A1", "A2", "A3"], structure="dvine", order=["A3", "A1", "A2"], families=["t", "frank", "tawn1"])


@fall
def abh_analyse_bedingt():
    a = s.dependence_analysis(df, ["A1", "A2", "A3"], conditions=["Z1"], B=19, seed=1, n_regimes=2)
    repr(a)
    s.dependence_analysis(df, ["A1", "A2"], conditions=["Z1", "Z2"], breaks={"Z1": [-np.inf, 2.0, np.inf]},
                          frequency="month", dcc=False, B=0, window=12, quantiles=[0.1, 0.2])
    s.dependence_analysis(df.iloc[:500], ["A1", "A2"], frequency="day", copulas=False, dcc=True, B=9, block=5, tail_q=0.2, seed=2)


@fall
def abh_dcc():
    s.dependence_dcc(r[:300, :2])
    s.dependence_dcc(r[:200])
    g = garch_daten(800, 3, seed=43, gjr=0.05)
    s.dependence_dcc(np.diff(np.log(g[["A1", "A2", "A3"]].to_numpy()), axis=0))


@fall
def abh_validate():
    s.dependence_validate(E["boot2"], E["boot2_data"])
    s.dependence_validate(E["boot2"], E["boot2_data"], agg=1, q=0.2, max_paths=3)


@fall
def abh_quantilsregression():
    s.quantile_regression(y)
    s.quantile_regression(y, x, tau=0.1)
    s.quantile_regression(y, np.column_stack([x, r[:400, 2]]), tau=0.9, intercept=False)
    s.quantile_regression(np.round(y * 100), np.round(x * 100), tau=0.5)   # Bindungen: entartete Ecken


@fall
def abh_szenarien_copula():
    s.scenario_copula(df, ["A1", "A2", "A3"], n=200, seed=1)
    s.scenario_copula(df, ["A1", "A2"], n=200, family="gaussian", frequency="day", seed=2)
    s.scenario_copula(df, ["A1", "A2", "A3"], n=200, stress={"A1": [0, 0.05]}, frequency="month", seed=3)
    s.scenario_copula(df, ["A1", "A2"], n=200, families="all", seed=4)
    s.scenario_copula(df, ["A1", "A2", "A3"], n=200, structure="dvine", criterion="aic", truncation=1, seed=5)
    s.scenario_copula(df, ["A1", "A2", "A3"], n=200, families=["clayton", "gumbel"], structure="cvine",
                      independence=0.05, stress={"A2": [0.9, 1.0]}, seed=6)
    v = s.copula_vine_fit(df, assets=["A1", "A2", "A3"])
    s.scenario_copula(df, ["A1", "A2", "A3"], n=200, copula=v, stress={"A1": [0, 0.1]}, seed=7)


@fall
def abh_covar():
    repr(s.tail_covar(df, "A1", ["A2", "A3"]))
    s.tail_covar(df, "A1", ["A2"], state=["Z1"], q=0.1, frequency="day", B=9, seed=1)
    s.tail_covar(df, "A1", ["A2", "A3"], q=0.1, frequency="month", B=9, block=3, seed=2)


@fall
def abh_tail_dependence():
    s.tail_dependence(x, y)
    s.tail_dependence(r[:, 0], r[:, 2], q=[0.05, 0.5])


@fall
def abh_tail_regression():
    repr(s.tail_regression(df, "A1", ["Z1"], B=9, seed=1))
    s.tail_regression(df, "A2", ["Z1", "Z2"], quantiles=[0.1, 0.9], frequency="day", B=0)
    s.tail_regression(df, "A3", ["Z2"], frequency="month", B=9, block=3, seed=2)


ausfuehren()
