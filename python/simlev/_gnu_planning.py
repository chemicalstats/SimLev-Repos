"""Renditeannahmen, Länder-Bootstrap und Zielplanung (Gegenstück zu ``r/R/gnu_planning.R``).

Diese Datei enthält:
  _NAN
  _period_gross()
  _fmt_days()  Tage seit 1970 als Text "JJJJ-MM-TT" (wie R format(Date)).
  _wd()  Modul ``_gnu_withdrawal`` (Eingabeprüfung Entnahme und Planung, spät geladen).
Hüllen im Modul simlev._ext: src/_ext_gre.cpp (slc_ret_period_gross); Rechnung in slc_gre_ret.cpp, slc_gre_ret.h
  (src/core/, Kopien von core/).
"""
from __future__ import annotations


import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from ._r.fmt import NA_REAL
from ._gnu_deep_analysis import _to_date_days
from . import _ext as _cx
from ._gnu_util import _num_col
from ._gnu_util import _dates as _u_dates
from ._gnu_util import _message
from ._ipr_pruefen import chk_stop, chk_msg


_NAN = NA_REAL   # R-NA_real_


# ═══════════════════════════════════════════════════════════════════════════
# Periodenrenditen
# ═══════════════════════════════════════════════════════════════════════════

def _period_gross(df, columns, frequency, fn=None, land=None):
    """Periodenrenditen (brutto) aus Kursreihen, ``.period_gross``; ``DataFrame`` Perioden x Spalten. Mit ``fn``
    (seit 1.6.4): Spalte ``date`` aufsteigend und ohne NA, sonst Meldung."""
    columns = [columns] if isinstance(columns, str) else list(columns)
    if fn is not None:   # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert
        from ._gnu_data_prep import _sl_sort_date
        df = _sl_sort_date(df, fn)
    d = _to_date_days(df["date"], "data$date")
    if fn is not None:
        _wd()._e3_dates_sorted(d, fn, land)
    n, nc = len(d), len(columns)
    X = np.empty((n, nc), order="F")
    for j, k in enumerate(columns):
        X[:, j] = _num_col(df[k])
    # seit 1.7.0 im Kern (core/slc_gre_ret.cpp, sl_ret_period_gross): letzte Zeile je Kalenderperiode, Fortschreiben
    # (führende Lücken bleiben), Prüfung der Periodenkurse, Quotienten, Perioden über eine Lücke, vollständige Zeilen
    cap = max(n, 1)
    end = np.empty(cap, dtype=np.int64)
    G = np.empty(cap * max(nc, 1))
    lk = np.zeros(max(nc, 1), dtype=np.int64)
    # seit 1.7.0 keine Rendite über eine Nahtstelle der Episoden von regime_subset() (Hinweis)
    from ._gnu_dependence import _sl_abschnitt, _sl_grenze
    grenze = _sl_grenze(_sl_abschnitt(df))
    ne, nr, code, bc, br, gn, gf = _cx.slc_ret_period_gross(
        np.ascontiguousarray(d, dtype=np.float64), ("month", "quarter", "year").index(frequency) + 2,
        np.ascontiguousarray(X.ravel(order="F")), nc, end, G, lk[:nc], grenze)
    de = np.asarray(d, dtype=np.float64)[end[:ne] - 1]
    fnm = fn if fn is not None else "portfolio_returns"
    # seit 1.6.5: verwendete Periodenkurse endlich und > 0, sonst Fehler mit Spalte und Datum
    if code == 1:
        chk_stop("b1.niveau", fnm, columns[bc - 1], _fmt_days(de[[br - 1]])[0])
    # seit 1.6.5: Rendite über eine fehlende Periode entfällt, mit Hinweis
    if gf > 0:
        ds = _fmt_days(de[[gf - 1, gf]])
        _message(chk_msg("b1.periode_luecke", fnm, int(gn), "" if land is None else " im Datensatz '%s'" % land,
                         ds[0], ds[1]))
    # seit 1.7.0 Lückenregel: Renditen in und aus Perioden ohne eigenen Kurs entfallen (Hinweis je Spalte); angebrochene
    # Randperioden wie bisher mit Hinweis (R .period_gross)
    wo = "" if land is None else " im Datensatz '%s'" % land
    for j in range(nc):
        if lk[j] > 0:
            _message(chk_msg("kal.luecke_periode", fnm, columns[j], wo, int(lk[j])))
    d0 = np.asarray(d, dtype=np.float64)
    if de.size >= 3 and np.isfinite(de).all() and np.isfinite(d0[0]):
        sp = np.diff(de)
        h = float(np.sum(sp)) / sp.size / 2
        if de[0] - d0[0] >= h:
            _message(chk_msg("kal.rand_erste", fnm, _fmt_days(de[[0]])[0], wo))
        if sp[-1] < h:
            _message(chk_msg("kal.rand_letzte", fnm, _fmt_days(de[[-1]])[0], wo))
    return pd.DataFrame(G[:nr * nc].reshape((nr, nc), order="F").copy(), columns=columns)


def _fmt_days(days):
    """Tage seit 1970 als Text "JJJJ-MM-TT" (wie R format(Date))."""
    return [str(s) for s in _fmt.format_date(_u_dates(np.asarray(days, dtype=np.float64)))]


def _wd():
    """Modul ``_gnu_withdrawal`` (Eingabeprüfung Entnahme und Planung, spät geladen)."""
    from . import _gnu_withdrawal
    return _gnu_withdrawal


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["_period_gross"])
