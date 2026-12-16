"""Eingaben der reinen Fälle, die Bausteine anderer Bereiche brauchen (Strategien, Pläne, Ergebnisse), in einem eigenen,
nicht gezählten Prozess bauen und als Pickle ablegen; die reinen Fälle rufen danach nur Exporte ihres Bereichs.
Aufruf: python3 -I -B vorbereiten.py <Ordner mit dem Paket simlev> <ausgabeordner>"""
import os
import pickle
import sys

PAKET, AUS = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.abspath(PAKET))
sys.path.insert(1, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "faelle"))
import warnings  # noqa: E402
warnings.simplefilter("ignore")
import simlev as s  # noqa: E402
import daten  # noqa: E402
import pandas as pd  # noqa: E402

df = daten.mkdaten(1500, 2, 3)
st = s.create_strategy(A1=s.asset_config(share=0.6), A2=s.asset_config(share=0.4))
st1 = s.create_strategy(A1=s.asset_config(share=1.0))
rb = s.rebalance_plan(span=1, unit="month")
res = s.simulation(df, st, rebalance=rb)
res_steuer = s.simulation(df, st, rebalance=rb, tax=s.tax_profile(base_rate=2), dca=s.dca_plan(value=200, span=1, unit="month"))
# Bootstrap mit zwei Indizes (Abhängigkeit) und eine kleine Studie (Wahrscheinlichkeiten)
boot2_data = df[["date", "A1", "A2"]]
boot2 = s.bootstrap(boot2_data, s.bootstrap_config({"A1": "A1", "A2": "A2"}, input="prices"), "stationary", n=6,
                    params={"L": 20}, seed=5, cores=1, progress=False)
studie = s.bootstrap_study(df[["date", "A1"]], s.bootstrap_config({"A1": "A1"}, input="prices"), "stationary", 6,
                           params={"L": 20}, path_length=300, seed=1, progress=False, cores=1,
                           strategies={"a": s.create_strategy(A1=s.asset_config(share=1.0))})
# Kalendertagstabelle mit Attribut filled (series_align) und eine Spalte mit der Rolle "stufe" für die Indikatoren
kal = daten.mkdaten(700, 2, 101)
ind_tab = s.series_align(A1=kal[["date", "A1"]].rename(columns={"A1": "value"}), A2=kal[["date", "A2"]].rename(columns={"A2": "value"}))
ind_tab["zins"] = 2.0 + (ind_tab.index.to_numpy() // 30) * 0.1
ind_tab = s.series_roles(ind_tab, {"zins": "stufe"})
# Strategie mit einem Fonds-Wrapper als Asset (innere Spalten A1, A2)
st_wrapper = s.create_strategy(F=s.asset_config(share=0.7, asset_class="certificate", wrapper=s.wrapper_config(
    st, rebalance=rb, costs=s.funds_costs(fee=0.8, performance_fee=10), order_fee={"percent": 0.1})), A3=s.asset_config(share=0.3))
# Entnahme: Bootstrap mit Preisindex (Niveau), Inflationsrate und CAPE als Zusatzreihen, Studie mit Jahresrenditen,
# Steuerprofile, Fonds-Wrapper-Anteilswert über 15 Jahre
lang = daten.mkdaten(3800, 1, 111)
lang["cpi"] = 100.0 * (1.0002 ** pd.Series(range(len(lang))))
lang["inf"] = 2.0
lang["cape"] = 20.0 + 5.0 * ((pd.Series(range(len(lang))) % 500) / 500.0)
cfg_ent = s.bootstrap_config({"a": "A1"}, aux={"cpi": "cpi", "inf": "inf", "cape": "cape"}, aux_type={"cpi": "level", "inf": "rate"},
                             input="prices")
cfg_ent_alt = s.bootstrap_config({"a": "A1"}, aux={"cpi": "cpi"}, input="prices")
boot_ent = s.bootstrap(lang, cfg_ent, "stationary", n=5, params={"L": 50}, path_length=252 * 12, seed=7, cores=1, progress=False)
boot_ent_alt = s.bootstrap(lang, cfg_ent_alt, "block", n=4, params={"block_length": 50}, path_length=252 * 12, seed=8, cores=1, progress=False)
studie_ent = s.bootstrap_study(lang, cfg_ent, "stationary", 5, params={"L": 50}, path_length=252 * 12, seed=9, cores=1, progress=False,
                               keep_returns="year", keep_aux=["cpi", "inf"], strategies={"a": s.create_strategy(a=s.asset_config(share=1.0))})
studie_ent_q = s.bootstrap_study(lang, cfg_ent, "stationary", 4, params={"L": 50}, path_length=252 * 12, seed=10, cores=1, progress=False,
                                 keep_returns="quarter", strategies={"a": s.create_strategy(a=s.asset_config(share=1.0))})
wl = daten.mkdaten(3900, 2, 113)
wnav = s.wrapper_nav(wl, s.wrapper_config(st))
lang_res = s.simulation(lang[["date", "A1"]], st1, tax=s.tax_profile(base_rate=1), dca=s.dca_plan(value=300, span=1, unit="month"))
lang_res_bar = s.simulation(lang[["date", "A1"]], st1, liquidate=True)
ent = {"boot_ent": boot_ent, "boot_ent_alt": boot_ent_alt, "studie_ent": studie_ent, "studie_ent_q": studie_ent_q, "wnav": wnav,
       "lang_res": lang_res, "lang_res_bar": lang_res_bar, "tp": s.tax_profile(),
       "tp_kirche_guenst": s.tax_profile(church_tax=9, guenstigerpruefung=True, income=s.income_rate(25)),
       "tp_tarif": s.tax_profile(income=s.income_tariff(30000), sparer_pauschbetrag=2000),
       "tp_guenst_ohne": s.tax_profile(guenstigerpruefung=True)}
# Studien: Signalstrategie, Strategie über einen Spalten-Alias, Hebelstrategie (Asset LEV)
stu = {"st_signal": s.create_strategy(A1=s.asset_config(share=0.5, trading="signal", signal_buy="kauf", signal_sell="verkauf"),
                                      A2=s.asset_config(share=0.5)),
       "st_alias": s.create_strategy(X=s.asset_config(share=1.0)),
       "st_lev": s.create_strategy(LEV=s.asset_config(share=0.5), A2=s.asset_config(share=0.5)),
       "st_a": s.create_strategy(a=s.asset_config(share=1.0)), "lang_ent": lang, "cfg_ent": cfg_ent}
# Szenarien (Entropy Pooling, Vine-Copula), Wrapper-Bausteine, Vergleichsergebnis für das Dashboard
d3 = daten.mkdaten(1500, 3, 3)
klein = {"szen_ep": s.scenario_entropy_pooling(df, ["A1", "A2"], [s.view_mean("A1", 0.2)]),
         "szen_vine": s.scenario_copula(d3, ["A1", "A2", "A3"], n=500, structure="rvine", seed=2),
         "rb_schwelle": s.rebalance_plan(span=1, unit="quarter", thresh=5), "fc_ohne_perf": s.funds_costs(fee=0.5, performance_fee=0),
         "fc_hoch": s.funds_costs(fee=1.5, performance_fee=20), "split": s.split_rule(thresh=[50, 150]),
         "res_vergleich": s.simulation(df, st1),
         "gewichte": s.tactical_rotation(daten.mkdaten(1500, 3, 5), ["A1", "A2"], top=1, safe="A3")}
os.makedirs(AUS, exist_ok=True)
with open(os.path.join(AUS, "eingaben.pkl"), "wb") as f:
    pickle.dump({"st": st, "st1": st1, "rb": rb, "res": res, "res_steuer": res_steuer,
                 "sim_args": {"rebalance": rb}, "dca": s.dca_plan(value=500, span=1, unit="month"),
                 "boot_cfg": s.bootstrap_config({"A1": "A1", "A2": "A2"}, input="prices"),
                 "szen": s.scenario_copula(df, ["A1", "A2"], n=2000, seed=1),
                 "dca_ende": s.dca_plan(value=300, span=1, unit="month", anchor="end"),
                 "dca_quartal": s.dca_plan(value=1000, span=1, unit="quarter"),
                 "boot2": boot2, "boot2_data": boot2_data, "studie": studie, "ind_tab": ind_tab, "st_wrapper": st_wrapper,
                 "dca_tage_ende": s.dca_plan(value=150, span=1, days=[1, 15], unit="month", anchor="end"),
                 "dca_jahr": s.dca_plan(value=2400, span=1, unit="year", skip=True),
                 "dca_luecke": s.dca_plan(value=200, span=2, unit="month", fill_deficits=True, drawdown="worth"),
                 "dca_start": s.dca_plan(value=100, span=1, unit="month", start="2016-03-01"), **ent, **stu, **klein}, f)
