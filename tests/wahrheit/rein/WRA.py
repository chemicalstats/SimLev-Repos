"""Reine Fälle WRA: Fonds-Wrapper (wrapper_config mit Kosten, Ordergebühr und Volumen, wrapper_nav mit und ohne
Rebalancing und Splits). Strategie, Rebalancing-Plan, Fondskosten und Split-Regel kommen vorbereitet aus eingaben.pkl."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, daten, eingaben, fall, s  # noqa: E402,F401

E = eingaben()
df = daten.mkdaten(1260, 2, 11)


@fall
def wra_nav_standard():
    s.wrapper_nav(df, s.wrapper_config(E["st"]))


@fall
def wra_nav_rebalancing():
    s.wrapper_nav(df, s.wrapper_config(E["st"], rebalance=E["rb"]))


@fall
def wra_varianten():
    w = s.wrapper_config(E["st"], rebalance=E["rb_schwelle"], costs=E["fc_ohne_perf"], order_fee={"fixed": 5, "percent": 0.1, "max": 30},
                         volume=1e6)
    repr(w)
    n = s.wrapper_nav(df, w); repr(n)
    s.wrapper_nav(df, s.wrapper_config({"A1": {"share": 0.5}, "A2": {"share": 0.5}}, costs=E["fc_hoch"], order_fee=2, volume=5e4),
                  splits=E["split"])
    d = df.copy(); m = d["A1"].rolling(30, min_periods=1).mean(); d["kauf"] = d["A1"] > m; d["verkauf"] = d["A1"] < m
    s.wrapper_nav(d, s.wrapper_config(E["st_signal"], order_fee={"percent": 0.2}))


ausfuehren()
