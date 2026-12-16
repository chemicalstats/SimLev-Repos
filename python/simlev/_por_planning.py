"""Renditeannahmen, Länder-Bootstrap und Zielplanung (Gegenstück zu ``r/R/por_planning.R``).

- :func:`portfolio_returns`    Periodenrenditen von Kandidaten-Portfolios

Hüllen im Modul simlev._ext: src/_ext_gre.cpp (slc_ret_portfolio); Rechnung in slc_gre_ret.cpp, slc_gre_ret.h
  (src/core/, Kopien von core/).
"""
from __future__ import annotations

from collections.abc import Mapping

import numpy as np
import pandas as pd

from ._r.rnum import r_sum
from . import _ext as _cx
from ._ipr_pruefen import chk_cols, chk_df, chk_stop

__all__ = ["portfolio_returns"]


# ═══════════════════════════════════════════════════════════════════════════
# portfolio_returns
# ═══════════════════════════════════════════════════════════════════════════

def portfolio_returns(data, candidates, *, frequency=("year", "quarter", "month")):
    """Periodenrenditen von Kandidaten-Portfolios (feste Gewichte, Rebalancing je Periode).

    Berechnet aus Kursreihen die Brutto-Periodenrenditen mehrerer Kandidaten-Portfolios mit festen Gewichten
    (Rebalancing auf die Gewichte zu Beginn jeder Periode). Eingabe ist ein DataFrame mit Spalte ``date`` (Klasse
    Date) und Kursspalten (Niveaus, keine Renditen); Periodenwerte sind die Kurse am letzten Datum jeder
    Kalenderperiode (fehlende Kurse werden fortgeschrieben, eine unvollständige letzte Periode zählt mit). Das
    Ergebnis dient als Szenario-Stichprobe für ``planning_goal()``.

    Args:
        data: DataFrame mit Spalte ``date`` und allen in ``candidates`` genannten Kursspalten (Niveaus).
        candidates: Liste von benannten Gewichtsvektoren (Namen = Kursspalten; je Kandidat auf Summe 1 normiert),
            z. B. aus ``lapply(seq(0, 1, 0.1), function(a) {"aktien": a, "anleihen": 1 - a})``. Die Listennamen
            werden Spaltennamen des Ergebnisses; ohne Namen ``"P1"``, ``"P2"``, ...
        frequency: Periodenlänge und Rebalancing-Rhythmus: ``"year"`` (Standard), ``"quarter"`` oder ``"month"``.

    Eingaben (seit 1.6.4): ``data`` nur als Tabelle mit aufsteigender Spalte ``date`` ohne NA; ``candidates``
    nicht leer, je Kandidat benannte Gewichte (Namen = Zahlenspalten), endlich mit Summe > 0 (einzelne negative
    Gewichte erlaubt).

    Returns:
        Numerische Matrix Perioden x Kandidaten mit Brutto-Renditen (z. B. 1.05 = +5 %); nur Perioden, in denen
        alle beteiligten Kursspalten Werte haben.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 3650
        d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
        d["aktien"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        d["anleihen"] = 100 * np.cumprod(1 + rng.normal(1e-4, 0.002, n))
        cand = {"a20": {"aktien": 0.2, "anleihen": 0.8}, "a60": {"aktien": 0.6, "anleihen": 0.4}}
        print(simlev.portfolio_returns(d, cand)[:3])
    """
    from . import _ent_withdrawal as W_ent, _kon_withdrawal as W_kon
    fn = "portfolio_returns"
    frequency = W_ent._e3_choice(frequency, ("year", "quarter", "month"), fn, "frequency")
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Tabelle; Kandidaten als benannte Gewichtsvektoren mit endlichen
    # Werten und positiver Summe (einzelne negative Gewichte bleiben erlaubt); Spalten vorhanden und numerisch
    chk_df(data, fn, "data")
    if isinstance(candidates, Mapping):
        cnames = [str(k) for k in candidates.keys()]
        cands = list(candidates.values())
    elif isinstance(candidates, (list, tuple)):
        cands = list(candidates)
        cnames = ["P%d" % (i + 1) for i in range(len(cands))]
    else:
        cands = []
    ws = []
    for w in cands:
        wv, wn = _numvals(w) if isinstance(w, (Mapping, pd.Series)) else (None, None)
        if wn is None or not len(wv) or not _all_num(wv) or not all(isinstance(k, str) and k != "" for k in wn):
            ws = []
            break
        ws.append((wn, _as_num(wv)))
    if not ws:
        chk_stop("e3.kandidaten", fn)
    for (wn, wv), cnm in zip(ws, cnames):
        if not np.isfinite(wv).all() or r_sum(wv) <= 0:
            chk_stop("e3.kandidat_summe", fn, cnm)
    a = list(dict.fromkeys(k for wn, _ in ws for k in (wn or [])))
    chk_cols(data, ["date"] + a, fn)
    for k in a:
        W_kon._e3_numcol(data, k, fn)
    W_kon._e3_datecol(data, fn)
    G = _period_gross(data, a, frequency, fn)
    Gm = np.asfortranarray(G.to_numpy(dtype=np.float64))
    # seit 1.7.0 im Kern (sl_ret_portfolio): je Kandidat G[, names(w)] %m% (w / sum(w))
    nr = Gm.shape[0]
    M = np.empty(nr * len(ws))
    _cx.slc_ret_portfolio(np.ascontiguousarray(Gm.ravel(order="F")), nr, len(a),
                          np.asarray([len(wn) for wn, _ in ws], dtype=np.int64),
                          np.asarray([a.index(k) + 1 for wn, _ in ws for k in wn], dtype=np.int32),
                          np.ascontiguousarray(np.concatenate([np.asarray(wv, dtype=np.float64) for _, wv in ws])), M)
    return pd.DataFrame(M.reshape((nr, len(ws)), order="F"), columns=cnames)


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["portfolio_returns"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_planning import _period_gross  # noqa: E402
from ._kon_planning import _numvals, _all_num, _as_num  # noqa: E402
