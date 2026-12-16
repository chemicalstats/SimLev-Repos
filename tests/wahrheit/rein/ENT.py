"""Reine Fälle ENT: Entnahme (withdrawal_simulation, withdrawal_max_rate, withdrawal_horizon, withdrawal_cohorts, withdrawal_rule)"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ORT, ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401

df = daten.mkdaten(7560, 1, 23)


@fall
def ent_simulation_konstant():
    x = s.withdrawal_cohorts(df, price="A1", years=20)
    s.withdrawal_simulation(x, s.withdrawal_rule("constant", rate=4), years=20)


@fall
def ent_hoechste_rate():
    x = s.withdrawal_cohorts(df, price="A1", years=20)
    s.withdrawal_max_rate(x, s.withdrawal_rule("percent", rate=4), years=20)


@fall
def ent_horizont():
    s.withdrawal_horizon("uniform", min=20, max=30)


@fall
def ent_kohorten():
    s.withdrawal_cohorts(df.rename(columns={"A1": "value"}), years=10)


ausfuehren()
