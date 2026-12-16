"""Reine Fälle SIM: Simulation mit Sparplan, Steuer, ganzen Stücken und Geldzins; die Sparpläne kommen vorbereitet aus
eingaben.pkl (dca_plan gehört zur Planung), damit die Fälle nur Exporte der Simulation rufen."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401

E = eingaben()
df = daten.mkdaten(2520, 2, 37)
st = s.create_strategy(A1=s.asset_config(share=0.6, partial_exemption=30), A2=s.asset_config(share=0.4, tax_regime="capital_gains"))


@fall
def sim_sparplan():
    s.simulation(df, st, dca=E["dca"], rebalance=s.rebalance_plan(span=1, unit="quarter"))


@fall
def sim_sparplan_steuer_gebuehr():
    s.simulation(df, st, dca=E["dca_ende"], tax=s.tax_profile(base_rate=2), costs=s.sim_costs(order_fee=1, dca_fee=0.5, custody_fee=10), liquidate=True)


@fall
def sim_sparplan_ganze_stuecke_zins():
    s.simulation(df, st, dca=E["dca_quartal"], fractions=False, start_value=50000, cash_rate=2, tax=s.tax_profile(base_rate=2.5), liquidate=True)


ausfuehren()
