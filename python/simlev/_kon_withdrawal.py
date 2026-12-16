"""Entnahme-Simulationen (Ruhestand / Decumulation), Gegenstück zu ``r/R/kon_withdrawal.R``.

Diese Datei enthält:
  _e3_datecol()  Datumsspalte keine Kategorie (R ``.e3_datecol``).
  _e3_numcol()
  _e3_names()
"""
from __future__ import annotations


import numpy as np
import pandas as pd

from ._ipr_pruefen import chk_is_factor, chk_msg, chk_nofactor, chk_stop


def _e3_datecol(data, fn):
    """Datumsspalte keine Kategorie (R ``.e3_datecol``)."""
    if isinstance(data, pd.DataFrame) and "date" in data.columns and chk_is_factor(data["date"]):
        chk_stop("spalte_faktor", fn, "date")
    return data


def _e3_numcol(data, col, fn):
    """Zahlenspalte (keine Kategorie, kein Text, kein Datum); eine Spalte nur aus NA gilt als Zahlenspalte
    (R ``.e3_numcol``)."""
    from ._kon_sim_base import _column
    from ._kon_sim_base import _isna
    k, a = _column(data[col])
    if k == "factor":
        chk_stop("spalte_faktor", fn, col)
    if not (k == "numeric" or all(_isna(v) for v in a)):
        chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    return data


def _e3_names(x, fn, arg):
    """Vektor nicht leerer Namen (Spalten), mindestens einer; Ergebnis als Liste (R ``.e3_names``)."""
    chk_nofactor(x, fn, arg)
    v = [x] if isinstance(x, str) else list(x) if isinstance(x, (list, tuple, np.ndarray, pd.Series, pd.Index)) else None
    if not v or not all(isinstance(c, str) and c != "" for c in v):
        chk_stop("e3.namen", fn, arg)
    return [str(c) for c in v]
