"""Reine Fälle REG: Regime (regime_hmm mit einer und mehreren Reihen, jeder Frequenz und Zustandszahl, regime_states
mit jedem Typ und jeder Ausgabe, regime_subset mit Vektor und Ausdruck)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, fall, garch_daten, s  # noqa: E402,F401

df = daten.mkdaten(2520, 2, 19)
g = garch_daten(2520, 2, seed=121)


@fall
def reg_hmm_und_zustaende():
    m = s.regime_hmm(df, ["A1", "A2"], k=2, frequency="week", n_start=2, seed=1)
    s.regime_states(m, df["date"])


@fall
def reg_teilmenge():
    d = df.copy(); d["z"] = (d["A1"] > d["A1"].median())
    s.regime_subset(d, "z")


@fall
def reg_hmm_varianten():
    m1 = s.regime_hmm(g, ["A1"], k=2, frequency="day", n_start=1)
    repr(m1)
    s.regime_hmm(g, ["A1", "A2"], k=3, frequency="day", n_start=3, seed=2, max_iter=200, tol=1e-6)
    s.regime_hmm(daten.mkdaten(6000, 1, 123), ["A1"], k=2, frequency="month", seed=None)
    for t in ("filtered", "smoothed", "viterbi"):
        s.regime_states(m1, g, type=t)
    s.regime_states(m1, g["date"], output="probability", state_prob=1, lag=0)
    s.regime_states(m1, g, type="smoothed", output="probability")


@fall
def reg_teilmenge_varianten():
    d = df.copy(); d["inf"] = 2.0 + (d.index % 400) / 100.0
    s.regime_subset(d, (d["A1"] > d["A2"]).to_numpy(), min_run=5)
    s.regime_subset(d, "inf >= schwelle", env={"schwelle": 4})
    s.regime_subset(d.drop(columns="date"), "inf < 3", min_run=20)


ausfuehren()
