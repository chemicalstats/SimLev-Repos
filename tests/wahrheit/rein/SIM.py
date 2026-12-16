"""Reine Fälle SIM: Simulation mit jeder Assetklasse und jedem Steuerregime, Signalhandel, gestaffeltem Start,
Rebalancing nach Termin, Schwelle und Ereignis (rebalance_trigger jeder Art), Kosten, Splits, Steuer mit Kirchensteuer,
Günstigerprüfung, Einkommen nach Satz und Tarif, Freibetragsernte, Geldzins, Fonds-Wrapper als Asset; Strategie-Werkzeuge,
Tarife und summary. Die Sparpläne kommen vorbereitet aus eingaben.pkl (dca_plan gehört zur Planung), wrapper_config aus
WRA wird nicht gerufen (der Wrapper kommt vorbereitet)."""
import datetime
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402

E = eingaben()
df = daten.mkdaten(2520, 2, 37)
st = s.create_strategy(A1=s.asset_config(share=0.6, partial_exemption=30), A2=s.asset_config(share=0.4, tax_regime="capital_gains"))
# Daten ab 2015 (Vorabpauschale, Tarife), mit Basiszins-, Zins-, Signal-, Hebel- und Ereignisspalten
dj = daten.mkdaten(1300, 3, 39); dj["date"] = pd.to_datetime(daten.werktage(1300, datetime.date(2015, 1, 5)))
dj["basis"] = np.where(dj["date"].dt.year < 2018, 0.5, 2.0); dj["rf"] = 1.5
ma = dj["A1"].rolling(50, min_periods=1).mean()
dj["kauf"] = dj["A1"] > ma; dj["verkauf"] = dj["A1"] < ma
dj["target_leverage"] = 1.5 + 0.3 * np.sin(np.arange(len(dj)) / 40.0)
dj["sigma_ewma"] = 0.15 + 0.05 * np.cos(np.arange(len(dj)) / 30.0)
dj["w1"] = 0.5 + 0.2 * np.sin(np.arange(len(dj)) / 50.0); dj["w2"] = 1.0 - dj["w1"]
st3 = s.create_strategy(A1=s.asset_config(share=0.5), A2=s.asset_config(share=0.5))


@fall
def sim_sparplan():
    s.simulation(df, st, dca=E["dca"], rebalance=s.rebalance_plan(span=1, unit="quarter"))


@fall
def sim_sparplan_steuer_gebuehr():
    s.simulation(df, st, dca=E["dca_ende"], tax=s.tax_profile(base_rate=2), costs=s.sim_costs(order_fee=1, dca_fee=0.5, custody_fee=10), liquidate=True)


@fall
def sim_sparplan_ganze_stuecke_zins():
    s.simulation(df, st, dca=E["dca_quartal"], fractions=False, start_value=50000, cash_rate=2, tax=s.tax_profile(base_rate=2.5), liquidate=True)


@fall
def sim_assetklassen_und_regime():
    for kl, kw in (("etf", {}), ("etn", {}), ("etc", {"deliverable": True}), ("certificate", {}), ("etn_standard", {}),
                   ("etn_deliverable", {})):
        a = s.asset_config(asset_class=kl, share=0.5, spread=0.2, **kw)
        s.simulation(dj, s.create_strategy(A1=a, A2=s.asset_config(share=0.5, partial_exemption=0.3)),
                     tax=s.tax_profile(base_rate="basis"), liquidate=True)
    for rg in ("investment_fund", "capital_gains", "private_sale"):
        s.simulation(dj, s.create_strategy(A1=s.asset_config(share=1.0, tax_regime=rg)), dca=E["dca_tage_ende"],
                     tax=s.tax_profile(base_rate=1.0, private_sale_threshold=600), liquidate=True)


@fall
def sim_signal_und_start():
    sg = s.create_strategy(A1=s.asset_config(share=0.7, trading="signal", signal_buy="kauf", signal_sell="verkauf"),
                           A2=s.asset_config(share=0.3, start="2016-06-01"))
    s.simulation(dj, sg, dca=E["dca_start"], risk_free="rf", tax=s.tax_profile(), liquidate=True)
    s.simulation(dj, sg, rebalance=s.rebalance_plan(span=6, unit="month", skip=True), risk_free=2, details=True)


@fall
def sim_rebalancing_varianten():
    s.simulation(dj, st3, rebalance=s.rebalance_plan(span=1, unit="year", days=[10], anchor="end"))
    s.simulation(dj, st3, rebalance=s.rebalance_plan(span=1, unit="month", thresh=5))
    s.simulation(dj, st3, rebalance=s.rebalance_plan(span=1, unit="quarter", thresh=20, thresh_type="relative", start="2015-03-01"))
    for typ, kw in (("abs_leverage", {"threshold": 10}), ("rel_leverage", {"threshold": 15}), ("vol_band", {"threshold": 20}),
                    ("combined", {"triggers": [{"type": "abs_leverage", "threshold": 10}, {"type": "vol_band", "threshold": 25}]}),
                    ("combined", {"triggers": [{"type": "rel_leverage"}, {"type": "vol_band"}], "combine": "and", "out_col": "ev"})):
        d = s.rebalance_trigger(dj.copy(), typ, **kw)
    d = s.rebalance_trigger(dj.copy(), "vol_band", out_col="ev")
    s.simulation(d, st3, rebalance=s.rebalance_plan(span=1, unit="year", event_col="ev"))
    s.simulation(d, st3, rebalance=s.rebalance_plan(event_col="ev", event_mode="replace", skip=True, event_weight={"A1": "w1", "A2": "w2"}))
    s.simulation(d, st3, rebalance=s.rebalance_plan(event_col="ev", event_mode="replace", event_weight={"A1": "w1", "A2": "w2"}))


@fall
def sim_kosten_splits():
    s.simulation(dj, st3, costs=s.sim_costs(order_fee={"fixed": 1, "percent": 0.25, "min": 2, "max": 20}, dca_fee=0,
                                            custody_fee={"percent": 0.1, "min": 5}), dca=E["dca_jahr"], rebalance=E["rb"])
    s.simulation(dj, st3, costs=None, splits=s.split_rule(thresh=[50, 105]), fractions=False, tax=s.tax_profile(base_rate=1))
    s.simulation(dj, st3, splits=s.split_rule(thresh=[99, 101]))


@fall
def sim_steuer_einkommen():
    ein = s.income_rate(42); ein_soli = s.income_rate(marginal_rate=30, soli_rate=5.5)
    tar = s.income_tariff(45000); tar_j = s.income_tariff({str(j): 30000 + 1000 * (j - 2015) for j in range(2015, 2021)}, tariff=s.tax_tariff(year=2020))
    a = s.create_strategy(A1=s.asset_config(share=0.5, asset_class="etc", deliverable=True), A2=s.asset_config(share=0.5, partial_exemption=30))
    for tp in (s.tax_profile(church_tax=9, base_rate=1), s.tax_profile(rate=25, sparer_pauschbetrag=0, guenstigerpruefung=True, income=ein),
               s.tax_profile(guenstigerpruefung=True, income=ein_soli, church_tax=8), s.tax_profile(income=tar, base_rate="basis"),
               s.tax_profile(guenstigerpruefung=True, income=tar_j, church_tax=9),
               s.tax_profile(harvest=s.harvest_rule(), sparer_pauschbetrag=2000),
               s.tax_profile(harvest=s.harvest_rule(day="11-30", loss_pot=False, cost_check=False))):
        s.simulation(dj, a, dca=E["dca_luecke"], rebalance=E["rb"], tax=tp, cash_rate=1, liquidate=True,
                     costs=s.sim_costs(order_fee=1))


@fall
def sim_wrapper_als_asset():
    s.simulation(dj, E["st_wrapper"], tax=s.tax_profile(base_rate=1), liquidate=True)


@fall
def sim_strategie_werkzeuge():
    x = s.strategy_add_asset(st3, "A3", s.asset_config(share=0.2))
    x = s.strategy_update_asset(x, "A1", share=0.3)
    s.strategy_validate(x, dj)
    s.strategy_remove_asset(x, "A3")
    s.strategy_from_weights({"A1": 0.6, "A2": 0.4})
    s.strategy_from_weights({"A1": 0.6, "A2": 0.4}, spread=0.1, partial_exemption={"A1": 30})
    s.create_strategy(assets={"A1": {"share": 1.0}})
    repr(s.funds_costs()); repr(s.funds_costs(fee=0.5, performance_fee=0))


@fall
def sim_tarife_und_summary():
    s.tax_tariff(); s.tax_tariff(year=2010)
    s.tax_tariff_compare(2020, 2026)
    s.tax_tariff_compare(s.tax_tariff(year=2005), 2015, income=[10000, 80000, 300000])
    r = s.simulation(dj, st3, dca=E["dca"], tax=s.tax_profile(base_rate=1))
    s.summary(r); repr(r); r.trades


ausfuehren()
