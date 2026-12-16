"""Reine Fälle SZE: Szenarien (scenario_crisis, scenario_risk)"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ORT, ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401

import datetime  # noqa: E402
import pandas as pd  # noqa: E402
df = daten.mkdaten(5040, 3, 13); df["date"] = pd.to_datetime(daten.werktage(5040, datetime.date(2000, 1, 3)))


@fall
def sze_krise():
    s.scenario_crisis(df, {"A1": 0.5, "A2": 0.3, "A3": 0.2})


@fall
def sze_risiko():
    s.scenario_risk(eingaben()["szen"], {"A1": 0.6, "A2": 0.4}, alpha=0.05)


ausfuehren()
