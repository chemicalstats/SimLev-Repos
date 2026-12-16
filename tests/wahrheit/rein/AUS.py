"""Reine Fälle AUS: Auswertung (result_analysis, result_heatmap, result_index, Druck und Zusammenfassung der
Analysen und Heatmaps); die Simulationsergebnisse kommen vorbereitet aus eingaben.pkl (simulation gehört zur Simulation)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402

E = eingaben()
res, res_st = E["res"], E["res_steuer"]
df = daten.mkdaten(1500, 2, 61)
wert = pd.DataFrame({"date": df["date"], "value": df["A1"]})
bench = pd.DataFrame({"date": df["date"], "value": df["A2"]})
cpi = pd.DataFrame({"date": df["date"], "value": 100.0 * np.exp(0.00008 * np.arange(len(df)))})
zins = pd.DataFrame({"date": df["date"].iloc[::250].to_numpy(), "rate": [1.0, 2.0, 1.5, 0.5, 3.0, 2.5]})


@fall
def aus_analyse_ergebnis():
    a = s.result_analysis(res)
    repr(a); a.summary()
    for t in ("overview", "growth", "drawdown", "rolling", "annual", "monthly"):
        a.plot(type=t)


@fall
def aus_analyse_liste_benchmark_zins():
    s.result_analysis({"a": res, "b": res_st, "c": wert}, benchmark="a", risk_free=2, rolling_years=1,
                      var_levels=[0.05], top_drawdowns=float("inf"))
    s.result_analysis(wert, benchmark=bench, risk_free=zins, top_drawdowns=0)
    rf = pd.Series([1.0, 2.0], index=[str(df["date"].iloc[0].date()), str(df["date"].iloc[700].date())])
    s.result_analysis([res, res_st], risk_free=rf, inflation=2)


@fall
def aus_analyse_real_preisindex():
    s.result_analysis(wert, inflation=cpi, risk_free=1, benchmark=res)


@fall
def aus_heatmap():
    h = s.result_heatmap(res)
    repr(h); h.plot()
    s.result_heatmap(wert, inflation=2, max_years=3)
    s.result_heatmap(wert, inflation=cpi)


@fall
def aus_index():
    s.result_index(res)
    s.result_index(res_st, base=1)


ausfuehren()
