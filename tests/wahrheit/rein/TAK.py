"""Reine Fälle TAK: Taktik (tactical_rules, tactical_rotation, tactical_target_volatility)"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ORT, ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401

df = daten.mkdaten(2520, 3, 29)


@fall
def tak_regeln():
    s.tactical_rules(df, [{"when": "A1 > A2", "weights": {"A1": 0.7, "A3": 0.3}}], {"A3": 1.0})


@fall
def tak_rotation():
    s.tactical_rotation(df, ["A1", "A2"], top=1, safe="A3")


@fall
def tak_zielvolatilitaet():
    s.tactical_target_volatility(df, {"A1": 0.6, "A2": 0.4}, "A3", target=10)


ausfuehren()
