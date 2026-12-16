"""Reine Fälle REG: Regime (regime_hmm, regime_states, regime_subset)"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ORT, ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401

df = daten.mkdaten(2520, 2, 19)


@fall
def reg_hmm_und_zustaende():
    m = s.regime_hmm(df, ["A1", "A2"], k=2, frequency="week", n_start=2, seed=1)
    s.regime_states(m, df["date"])


@fall
def reg_teilmenge():
    d = df.copy(); d["z"] = (d["A1"] > d["A1"].median())
    s.regime_subset(d, "z")


ausfuehren()
