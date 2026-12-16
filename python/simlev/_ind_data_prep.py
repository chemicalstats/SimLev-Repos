"""Daten- und Portfolio-Aufbereitung (Gegenstück zu ``r/R/ind_data_prep.R``).

Diese Datei enthält:
  _e5_numcols()
  _e5_data_dates()
  _e5_lookbacks()  Rückblicke in Monaten: ganze Zahlen 1 bis 1200 (R ``.e5_lookbacks``).
  _rolle()
  _e5_sorted()
"""
from __future__ import annotations

import numpy as np


def _e5_numcols(data, cols, fn):
    """Zahlenspalten (keine Kategorie, kein Text, kein Datum); eine Spalte nur aus NA gilt als Zahlenspalte
    (R ``.e5_numcols``)."""
    from ._ipr_pruefen import chk_msg, chk_stop
    from ._kon_sim_base import _column
    from ._kon_sim_base import _isna
    for col in cols:
        k, a = _column(data[col])
        if k == "factor":
            chk_stop("spalte_faktor", fn, col)
        if not (k == "numeric" or (k == "logical" and all(_isna(v) for v in a))):
            chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    return data


def _e5_data_dates(data, fn, what):
    """Tabelle mit Datumsspalte: DataFrame, Spalte ``date`` vorhanden und keine Kategorie, mindestens eine Zeile,
    Datum ohne NA und aufsteigend; Ergebnis das Datum (``datetime64[D]``; R ``.e5_data_dates``)."""
    from ._ipr_pruefen import chk_cols, chk_col_nofactor, chk_df, chk_stop
    chk_df(data, fn, "data")
    chk_cols(data, ["date"], fn)
    chk_col_nofactor(data, "date", fn)
    if len(data) < 1:
        chk_stop("zeilen_keine", fn, "data")
    d = _to_date(data["date"], what)
    if not _e5_sorted(_days(d)):
        chk_stop("e3.datum", fn)
    return d


def _e5_lookbacks(lookbacks, fn):
    """Rückblicke in Monaten: ganze Zahlen 1 bis 1200 (R ``.e5_lookbacks``)."""
    from ._ipr_pruefen import chk_intvec, chk_max, chk_nofactor
    chk_nofactor(lookbacks, fn, "lookbacks")
    chk_intvec(lookbacks, fn, "lookbacks", lo=1)
    chk_max(lookbacks, 1200, fn, "lookbacks")
    return lookbacks


def _rolle(data, col):
    """Rolle einer Spalte: ``"kurs"``, ``"stufe"``, ``"ereignis"`` oder ``None`` (keine Angabe; R ``.sl_rolle``)."""
    return _rollen(data).get(str(col))


def _e5_sorted(d):
    """Tage (float, NaN = NA) ohne NA und aufsteigend (R ``!anyNA(d) && !is.unsorted(d)``)."""
    d = np.asarray(d, dtype=np.float64)
    return not (np.isnan(d).any() or (d.size > 1 and (np.diff(d) < 0).any()))


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_data_prep import _rollen  # noqa: E402
from ._gnu_data_prep import _days, _to_date  # noqa: E402
