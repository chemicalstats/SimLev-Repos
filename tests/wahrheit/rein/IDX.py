"""Reine Fälle IDX: Indexreihen (index_bond mit beiden Rechenwegen und Kuponfrequenzen, index_money_market,
index_currency_hedged, index_total_return mit Ausschüttungen, Dividendenrendite und Quellensteuer)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, fall, s  # noqa: E402,F401
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402

d = daten.werktage(2520)
dd = pd.DataFrame({"date": pd.to_datetime(d)})
dd["y"] = [3.0 + 0.001 * i % 2 for i in range(len(d))]
dd["r"] = 2.0 + 0.5 * np.sin(np.arange(len(d)) / 200.0)
dd["f"] = 4.0
dd["p"] = daten.kurse(len(d), 7)
monat = pd.DataFrame({"date": pd.date_range("1925-01-01", periods=130, freq="MS"), "value": np.linspace(1.0, 5.0, 130)})


@fall
def idx_anleihe():
    s.index_bond(pd.DataFrame({"date": pd.to_datetime(d), "y": [3.0 + 0.001 * i % 2 for i in range(len(d))]}), "y", maturity=10)


@fall
def idx_geldmarkt():
    s.index_money_market(pd.DataFrame({"date": pd.to_datetime(d), "r": 2.0}), "r", basis=360)


@fall
def idx_anleihe_varianten():
    s.index_bond(dd, "y", maturity=10, method="duration")
    s.index_bond(dd, dd["r"].to_numpy(), maturity=2, coupon_frequency=2, start=1)
    s.index_bond(dd, 3.5, maturity=30, coupon_frequency=4, method="duration")
    s.index_bond(dd, monat, maturity=5)
    s.index_bond(dd, **{"yield": "y"})
    s.index_bond(dd, pd.Series([2.0, 4.0], index=["1925-01-05", "1928-01-02"]), maturity=7)


@fall
def idx_geldmarkt_varianten():
    s.index_money_market(dd, "r", spread=0.2, basis=365, start=1)
    s.index_money_market(dd, monat)
    s.index_money_market(dd, -0.5)


@fall
def idx_waehrungsgesichert():
    s.index_currency_hedged(dd, "p", "r", "f")
    s.index_currency_hedged(dd, dd["p"].to_numpy(), 1.0, monat, cost=0.3, basis=365, start=100)


@fall
def idx_gesamtertrag():
    p = dd["p"].to_numpy(); div = np.zeros(len(p)); div[::250] = 1.5
    s.index_total_return(p)
    s.index_total_return(p, dividends=div, withholding=15, dates=dd["date"])
    s.index_total_return(p, yield_=2, start=100)
    s.index_total_return(p, **{"yield": np.full(len(p), 1.5)}, dividends=div, dates=dd["date"])


ausfuehren()
