"""SIM-Skalentest (Gegenstück zu sim_skalen.R, dieselben Kurse über daten.py): Kurse und alle Geldbeträge mal 10^k lassen
Stückzahlen und dimensionslose Kennzahlen gleich und vervielfachen alle Geldgrößen mit 10^k (relativ ≤ 1e-12); die
Meldungen sind dieselben (Zahlen darin ausgenommen)."""
import math
import os
import re
import sys
import warnings

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein import melde, zahl, simlev as s  # noqa: E402
import daten  # noqa: E402
import numpy as np  # noqa: E402


def lauf(df, cfg, f):
    with warnings.catch_warnings(record=True) as w:
        warnings.simplefilter("always")
        r = cfg(df, f)
    return r, sorted({re.sub(r"[-+]?[0-9][0-9.,eE+-]*", "#", str(x.message)) for x in w})


def strat(k, **kw):
    w = daten.pm_folge(k, 5); sw = sum(w)
    return s.create_strategy(**{f"A{j + 1}": s.asset_config(share=w[j] / sw, **kw) for j in range(k)})


cfgs = {
    "ohne_steuer_gebuehr": lambda df, f: s.simulation(df, strat(3, spread=0.1), rebalance=s.rebalance_plan(span=1, unit="month"),
                                                      dca=s.dca_plan(value=300 * f, span=1, unit="month"), start_value=1e4 * f,
                                                      costs=s.sim_costs(order_fee=1 * f, dca_fee=0.5 * f, custody_fee=0.3 * f)),
    "fonds_steuer": lambda df, f: s.simulation(df, strat(3, partial_exemption=30), rebalance=s.rebalance_plan(days=list(range(1, 29))),
                                               dca=s.dca_plan(value=300 * f, span=1, unit="month"), start_value=2e4 * f,
                                               tax=s.tax_profile(base_rate=2, sparer_pauschbetrag=1000 * f), costs=s.sim_costs(order_fee=1 * f, custody_fee=0.2 * f),
                                               liquidate=True),
    "ganze_stuecke": lambda df, f: s.simulation(df, strat(3), rebalance=s.rebalance_plan(days=list(range(1, 29))), fractions=False, start_value=3e5 * f,
                                                tax=s.tax_profile(base_rate=2, sparer_pauschbetrag=1000 * f, harvest=s.harvest_rule()), costs=s.sim_costs(order_fee=2 * f)),
    "privatverkauf": lambda df, f: s.simulation(df, strat(2, tax_regime="private_sale"), rebalance=s.rebalance_plan(span=1, unit="quarter"), start_value=5e4 * f,
                                                tax=s.tax_profile(private_sale_threshold=1000 * f, sparer_pauschbetrag=1000 * f), liquidate=True),
    "kapital_geldzins": lambda df, f: s.simulation(df, strat(2, tax_regime="capital_gains"), rebalance=s.rebalance_plan(span=1, unit="month"), start_value=1e5 * f,
                                                   cash_rate=2, tax=s.tax_profile(sparer_pauschbetrag=1000 * f),
                                                   costs=s.sim_costs(order_fee=1 * f, custody_fee=0.4 * f), liquidate=True),
}


def cnt(lst):
    return np.array([float(e.get("asset_count")) if e.get("asset_count") is not None else math.nan for e in lst])


df0 = daten.mkdaten(2520, 3, 61)
for nm, cfg in cfgs.items():
    b, bm = lauf(df0, cfg, 1.0)
    for k in (-2, -1, 1, 2, 3, 6):
        f = 10.0 ** k; df = df0.copy()
        for c in df.columns[1:]: df[c] = df[c] * f
        try:
            r, rm = lauf(df, cfg, f)
        except Exception:
            melde("SIM-SKALA-1", f"{nm}, Faktor 1e{k}", "Fehler", "gleich", False); continue
        eg = max(float(np.max(np.abs(np.asarray(r[g]) - np.asarray(b[g]) * f) / np.maximum(np.abs(np.asarray(b[g]) * f), 1e-300))) for g in ("worth", "invested"))
        ed = max([abs(float(r[g]) - float(b[g])) for g in ("cagr", "ttwror")] +
                 [float(np.max(np.abs(np.asarray(r[g]) - np.asarray(b[g])))) for g in ("twr_index", "drawdowns")])
        tb, tr = b.trades, r.trades
        gl = all(len(tb[a]["sells"]) == len(tr[a]["sells"]) and len(tb[a]["buys"]) == len(tr[a]["buys"]) for a in tb)
        st = max([float(np.nanmax(np.abs(cnt(tb[a][x]) - cnt(tr[a][x])), initial=0)) for a in tb for x in ("sells", "buys")]) if gl else math.nan
        ref = max([float(np.nanmax(np.abs(cnt(tb[a]["buys"])), initial=1)) for a in tb] + [1.0])
        melde("SIM-SKALA-1", f"{nm}, Faktor 1e{k}: Geldgrößen relativ", zahl(eg), "≤ 1e-12", eg <= 1e-12)
        melde("SIM-SKALA-1", f"{nm}, Faktor 1e{k}: Rendite, Index, Drawdown absolut", zahl(ed), "≤ 1e-12", ed <= 1e-12)
        melde("SIM-SKALA-1", f"{nm}, Faktor 1e{k}: Buchungen und Stückzahlen", f"{'gleich viele' if gl else 'andere Zahl'}, {zahl(st) if gl else '–'}",
              "gleich viele, Stücke relativ ≤ 1e-12", gl and st <= 1e-12 * ref)
        melde("SIM-SKALA-2", f"{nm}, Faktor 1e{k}: Meldungen", "gleich" if rm == bm else " | ".join(sorted(set(rm) ^ set(bm))), "gleich", rm == bm)
