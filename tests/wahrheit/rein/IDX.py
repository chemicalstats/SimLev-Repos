"""Reine Fälle IDX: Indexreihen (index_bond, index_money_market)"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ORT, ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401

import pandas as pd  # noqa: E402
d = daten.werktage(2520)


@fall
def idx_anleihe():
    s.index_bond(pd.DataFrame({"date": pd.to_datetime(d), "y": [3.0 + 0.001 * i % 2 for i in range(len(d))]}), "y", maturity=10)


@fall
def idx_geldmarkt():
    s.index_money_market(pd.DataFrame({"date": pd.to_datetime(d), "r": 2.0}), "r", basis=360)


ausfuehren()
