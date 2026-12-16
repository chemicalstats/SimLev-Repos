"""Reine Fälle SZE: Szenarien (scenario_crisis mit eingebauter und eigener Krisenliste, mit und ohne Rebalancing;
scenario_risk auf Copula- und Entropy-Pooling-Szenarien, die vorbereitet aus eingaben.pkl kommen)."""
import datetime
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401
import pandas as pd  # noqa: E402

E = eingaben()
df = daten.mkdaten(5040, 3, 13); df["date"] = pd.to_datetime(daten.werktage(5040, datetime.date(2000, 1, 3)))


@fall
def sze_krise():
    s.scenario_crisis(df, {"A1": 0.5, "A2": 0.3, "A3": 0.2})


@fall
def sze_risiko():
    s.scenario_risk(eingaben()["szen"], {"A1": 0.6, "A2": 0.4}, alpha=0.05)


@fall
def sze_krise_varianten():
    s.scenario_crisis(df, {"A1": 1.0, "A2": 1.0}, rebalance=True)
    k = pd.DataFrame({"crisis": ["a", "b"], "start": pd.to_datetime(["2003-02-01", "2010-05-01"]),
                      "end": pd.to_datetime(["2004-01-31", "2011-03-31"])})
    s.scenario_crisis(df, {"A1": 0.7, "A3": 0.3}, k)
    s.scenario_crisis(df.sort_values("date", ascending=False), {"A2": 1.0}, crises=k, rebalance=True)


@fall
def sze_risiko_varianten():
    repr(E["szen"])
    s.scenario_risk(E["szen"], {"A1": 0.3, "A2": 0.3}, alpha=0.1)
    s.scenario_risk(E["szen_ep"], {"A1": 0.5, "A2": 0.5})
    s.scenario_risk(E["szen_vine"], {"A1": 0.4, "A2": 0.3, "A3": 0.3}, alpha=0.01)


ausfuehren()
