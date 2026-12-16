"""Reine Fälle KON: Konstruktion und Aufbereitung von Reihen (backcast_fit und backcast mit jedem Modell, Ziel,
Fehlermaß, Suchverfahren und Füllverfahren; series_* zum Ausrichten, Prüfen, Umrechnen, Deflationieren, Verketten,
Hebeln, Verschieben und Handelstage)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, fall, korr_daten, s  # noqa: E402,F401
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402

k = korr_daten(900, 2, rho=0.95, seed=71)
bd = pd.DataFrame({"date": k["date"], "idx": k["A1"]})
prod = 50.0 * k["A2"].to_numpy() / k["A2"].iloc[0]
prod[:400] = np.nan                       # Produkt erst ab Zeile 400
prod[[500, 501, 650]] = np.nan            # Lücken im Produkt
bd["etf"] = prod
bd["zins"] = 2.0 + 0.5 * np.sin(np.arange(len(bd)) / 80.0)
bd["fx"] = 1.1 + 0.05 * np.cos(np.arange(len(bd)) / 60.0)
d2 = daten.mkdaten(600, 2, 73)


@fall
def kon_fit_struktur_varianten():
    f = s.backcast_fit(bd, "etf", "idx", ter=0.2)
    repr(f)
    s.backcast_fit(bd, "etf", "idx", ter={"1925-01-05": 0.2, "1927-01-03": 0.3}, leverage=2, rate="zins", fit=["drag", "beta"], objective="return",
                   loss="mae", horizon=5, rate_lag=1, accrual="geometric", validate=False)
    s.backcast_fit(bd, "etf", "idx", ter="zins", fx="fx", fit=["drag", "spread"], leverage=-1, rate=1.0, objective="hybrid",
                   hybrid_weight=0.3, bounds={"drag": [-5, 5]})
    s.backcast_fit(bd, "etf", "idx", fit=["beta"], method="grid", grid=list(np.arange(0.8, 1.2, 0.01)), loss="median")
    s.backcast_fit(bd, "etf", "idx", fit=[], loss="max", index_fill="linear", start="1926-06-01", end="1928-06-01")
    s.backcast_fit(bd, "etf", "idx", loss="mse", lag="auto", index_fill="stine", fixed={"spread": 0.1}, leverage=0.5, fit=["spread"])


@fall
def kon_fit_regression():
    s.backcast_fit(bd, "etf", "idx", model="linear")
    s.backcast_fit(bd, "etf", "idx", model="spline", lag=1)


@fall
def kon_rueckrechnung():
    f = s.backcast_fit(bd, "etf", "idx", ter=0.2)
    for fl in ("locf", "linear", "stine", "model"):
        s.backcast(f, fill=fl)
    repr(s.backcast(f, splice="none", rebase=100))
    s.backcast(f, splice="1927-06-01", residuals="resample", seed=1)
    s.backcast(f, params={"drag": 0.5}, data=bd)
    s.backcast(data=bd, product="etf", index="idx", params={"drag": 0.3, "beta": 1.1}, leverage=2, rate="zins", ter=0.5)
    fl = s.backcast_fit(bd, "etf", "idx", model="linear")
    s.backcast(fl, residuals="resample", seed=2)
    s.backcast(s.backcast_fit(bd, "etf", "idx", model="spline"), fill="model")


@fall
def kon_ausrichten():
    a = pd.DataFrame({"date": d2["date"].iloc[::2].to_numpy(), "value": d2["A1"].iloc[::2].to_numpy()})
    b = pd.DataFrame({"date": d2["date"].iloc[5::3].to_numpy(), "value": d2["A2"].iloc[5::3].to_numpy()})
    v = pd.Series(d2["A1"].iloc[:50].to_numpy(), index=[str(x.date()) for x in d2["date"].iloc[:50]])
    s.series_align(a=a, b=b)
    s.series_align(a=a, b=b, calendar="union", range="all", fill="linear", max_gap=5)
    s.series_align(a=a, b=b, calendar="intersect", fill="none", start="1925-03-01", end="1926-01-01", roles={"a": "kurs"})
    s.series_align(a=a, v=v)


@fall
def kon_makro():
    m = pd.DataFrame({"date": pd.date_range("1924-01-01", periods=40, freq="MS"), "value": 100 + np.arange(40) * 0.3})
    m["rel"] = m["date"] + pd.Timedelta(days=20)
    for t in ("level", "yoy", "mom", "diff", "yoy_diff"):
        s.series_align_macro(d2, m[["date", "value"]], name="m_" + t, transform=t, lag=1, lag_unit="month")
    s.series_align_macro(d2["date"], m[["date", "value"]], lag=15)
    s.series_align_macro(d2, m, release="rel", periods=12, transform="yoy")
    s.series_align_macro(d2, m[["date", "value"]])


@fall
def kon_pruefen_rollen_handelstage():
    x = d2.copy(); x.loc[100, "A1"] *= 1.5; x.loc[200:215, "A2"] = x.loc[200, "A2"]
    c = s.series_check(x); repr(c)
    s.series_check(x, columns=["A1"], jump=10, stale=5, revert=0.5)
    r = s.series_roles(x, {"A1": "kurs", "A2": "stufe"})
    s.series_roles(r); s.series_roles(r, {"A1": None})
    for t in ("auto", "all"):
        s.series_trading_days(x, "A1", trading_days=t)
    ag = s.series_align(a=pd.DataFrame({"date": d2["date"], "value": d2["A1"]}))
    s.series_trading_days(ag, "a", trading_days="filled")


@fall
def kon_waehrung_deflation():
    x = d2.copy(); x["fx"] = 1.2; x["cpi"] = 100 * np.exp(0.0001 * np.arange(len(x)))
    s.series_convert_currency(x, ["A1", "A2"], "fx")
    s.series_convert_currency(x, ["A1"], 1.1, method="multiply", suffix="_eur")
    s.series_convert_currency(x, ["A1"], pd.DataFrame({"date": x["date"].iloc[::100].to_numpy(), "value": np.linspace(1, 1.5, 6)}))
    s.series_deflate(x, ["A1"], "cpi")
    s.series_deflate(x, ["A1", "A2"], x["cpi"].to_numpy(), base_date="1925-06-01", suffix="_r")
    s.series_deflate(x, ["A2"], pd.DataFrame({"date": x["date"].iloc[50::100].to_numpy(), "value": np.linspace(100, 105, 6)}))


@fall
def kon_verketten_hebeln_verschieben():
    s.series_splice(a=np.where(np.arange(600) < 300, np.nan, d2["A1"].to_numpy()), b=d2["A2"].to_numpy(), dates=d2["date"])
    s.series_splice(a=pd.DataFrame({"date": d2["date"].iloc[300:].to_numpy(), "value": d2["A1"].iloc[300:].to_numpy()}),
                    b=pd.DataFrame({"date": d2["date"], "value": d2["A2"]}))
    s.series_leverage(d2, "A1")
    s.series_leverage(bd, "idx", leverage=-2, rate="zins", expense=0.7, spread=0.4, start=1)
    s.series_leverage(d2, "A2", leverage=3, rate=pd.DataFrame({"date": d2["date"].iloc[::100].to_numpy(), "value": 2.0}))
    rr = d2.copy(); rr["A1"] = 1.0 + 0.0001 * np.cos(np.arange(len(rr)))
    s.series_shift_return(rr, ["A1"], 4)
    s.series_shift_return(d2, ["A1", "A2"], {"A1": 5, "A2": 3}, type="prices")
    s.series_shift_return(rr[["A1"]], ["A1"], 2, ppy=252)


ausfuehren()
