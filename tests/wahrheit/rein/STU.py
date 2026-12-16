"""Reine Fälle STU: Studien (bootstrap_study mit Strategielisten samt eigenem Signal, Spalten-Alias, Argumenten und
Vergleichsstrategie, ESS-Gitter, Vorlauf, gespeicherten Renditen, Zusatzreihen, Pfaden und Zwischenablage;
bootstrap_study_metrics, sensitivity_grid, sensitivity_leverage, sensitivity_rebalancing in ihren Formen). Strategien,
Bootstrap-Konfigurationen, Steuerprofil und Ergebnis kommen vorbereitet aus eingaben.pkl."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ORT, ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401
import pandas as pd  # noqa: E402

E = eingaben()
df = daten.mkdaten(1260, 2, 7)
df["zins"] = 2.0


def signal(d):
    m = d["A1"].rolling(30, min_periods=1).mean()
    return {"kauf": (d["A1"] > m).to_numpy(), "verkauf": (d["A1"] < m).to_numpy()}


@fall
def stu_bootstrap_stationaer():
    s.bootstrap_study(df, E["boot_cfg"], method="stationary", n=40, strategies={"S": E["st"]}, seed=3, cores=1)


@fall
def stu_kennzahlen():
    s.bootstrap_study_metrics(E["res"])


@fall
def stu_sensitivity_grid():
    s.sensitivity_grid(df, E["st"], {"rebalance.unit": ["month", "year"]}, sim_args=E["sim_args"], cores=1)


@fall
def stu_sensitivity_leverage():
    s.sensitivity_leverage(df[["date", "A1"]], "A1", leverages=[1, 2, 3], rate=1, expense=0.5, cores=1)


@fall
def stu_sensitivity_rebalancing():
    s.sensitivity_rebalancing(df, E["st"], frequencies={"m": ["month", 1], "q": ["quarter", 1]}, cores=1)


@fall
def stu_strategielisten():
    st_sig = E["st_signal"]
    x = s.bootstrap_study(df, E["boot_cfg"], "block", 6, params={"block_length": 20}, path_length=600, burn_in=100, seed=4, cores=1,
                          progress=False, benchmark="bh", sim_args={"tax": E["tp"], "dca": E["dca"]},
                          strategies={"bh": E["st"], "sig": {"strategy": st_sig, "signal": signal, "args": {"rebalance": E["rb"]}},
                                      "alias": {"strategy": E["st_alias"], "map": {"X": "A1"}}})
    repr(x); repr(x.summary()); s.bootstrap_study_metrics(E["res_steuer"])


@fall
def stu_speichern_und_ess():
    s.bootstrap_study(df, E["boot_cfg"], "stationary", 6, ess=True, path_length=300, seed=5, cores=1, progress=False,
                      strategies={"a": E["st"]}, keep_returns="month", keep_paths=2)
    s.bootstrap_study(df, E["boot_cfg"], "circular", 4, ess=True, ess_grid={"block_length": [10, 30]}, path_length=300, seed=6, cores=1,
                      progress=False, strategies={"a": E["st"]}, keep_returns="quarter", keep_paths=True,
                      dates=pd.date_range("2001-01-01", periods=301, freq="B"))
    s.bootstrap_study(E["lang_ent"], E["cfg_ent"], "raw", 4, path_length=500, seed=7, cores=1, progress=False,
                      strategies={"a": E["st_a"]}, keep_returns="year", keep_aux=["cpi", "inf"], start="2010-01-01",
                      metrics=lambda r: {"wert": float(r["worth"][-1]) if hasattr(r["worth"], "__getitem__") else 0.0})
    d = os.path.join(ORT, "stu_chunks"); os.makedirs(d, exist_ok=True)
    for _ in range(2):   # zweiter Lauf liest die Zwischenablage
        s.bootstrap_study(df, E["boot_cfg"], "stationary", 6, path_length=300, seed=8, cores=1, progress=False, chunk_size=3,
                          chunk_dir=d, strategies={"a": E["st"]}, max_tries=2)


@fall
def stu_raster_varianten():
    s.sensitivity_grid(df, E["st"], {"start_value": [1000, 5000], "tax.church_tax": [0, 9], "rebalance.thresh": [None, 5]},
                       sim_args=dict(E["sim_args"], tax=E["tp"]), cores=1, keep_results=True)
    g = pd.DataFrame({"liquidate": [False, True]}); g["tax"] = pd.Series([None, E["tp"]], dtype=object)
    s.sensitivity_grid(df, E["st"], g, sim_args=E["sim_args"], cores=1)
    s.sensitivity_grid(df, E["st"], {"dca.value": [100, 300]}, sim_args={"dca": E["dca"]}, cores=1,
                       metrics=lambda r: {"x": 1.0})


@fall
def stu_hebel_varianten():
    s.sensitivity_leverage(df, "A1", leverages=[-1, 0.5, 2], rate="zins", spread=0.3, cores=1)
    s.sensitivity_leverage(df, "A1", leverages=[1.5, 2.5], strategy=E["st_lev"], sim_args={"tax": E["tp"]}, cores=1)


@fall
def stu_rebalancing_varianten():
    repr(s.sensitivity_rebalancing(df, E["st"], offsets=[0, 5], bands=[2, 10], include_none=False, cores=1))
    s.sensitivity_rebalancing(df, E["st"], frequencies={"j": ["year", 1]}, bands=[20], band_type="relative", sim_args={"tax": E["tp"]}, cores=1)
    s.sensitivity_rebalancing(df, E["st"], cores=1)


ausfuehren()
