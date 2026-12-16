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

df = daten.mkdaten(1500, 2, 3)
st = s.create_strategy(A1=s.asset_config(share=0.6), A2=s.asset_config(share=0.4))
st1 = s.create_strategy(A1=s.asset_config(share=1.0))
rb = s.rebalance_plan(span=1, unit="month")
res = s.simulation(df, st, rebalance=rb)
res_steuer = s.simulation(df, st, rebalance=rb, tax=s.tax_profile(base_rate=2), dca=s.dca_plan(value=200, span=1, unit="month"))
os.makedirs(AUS, exist_ok=True)
with open(os.path.join(AUS, "eingaben.pkl"), "wb") as f:
    pickle.dump({"st": st, "st1": st1, "rb": rb, "res": res, "res_steuer": res_steuer,
                 "sim_args": {"rebalance": rb}, "dca": s.dca_plan(value=500, span=1, unit="month"),
                 "boot_cfg": s.bootstrap_config({"A1": "A1", "A2": "A2"}, input="prices"),
                 "szen": s.scenario_copula(df, ["A1", "A2"], n=2000, seed=1),
                 "dca_ende": s.dca_plan(value=300, span=1, unit="month", anchor="end"),
                 "dca_quartal": s.dca_plan(value=1000, span=1, unit="quarter")}, f)
