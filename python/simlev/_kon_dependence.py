"""Abhängigkeiten, Tail-Risiko und Drittvariablen (Gegenstück zu ``r/R/kon_dependence.R``).

Diese Datei enthält:
  _e4_numscalar()
  _e4_numcol()
  _e4_count()
  _e4_vec()
  _e4_isna()
"""
from __future__ import annotations


import numpy as np
import pandas as pd


# ═════════════════════════════════════════════════════════════════════════════
# Eingabeprüfung Abhängigkeit, Regime, Optimierung, Backcast, Szenarien (seit 1.6.4; Hilfen in
# _ipr_pruefen.py, Bausteine e4.* der Tabelle eingabe). Gegenstücke in abh_dependence.R und kon_dependence.jl.
# ═════════════════════════════════════════════════════════════════════════════

from ._ipr_pruefen import chk_msg, chk_stop  # noqa: E402
from ._ipr_pruefen import SL_MAX_N, chk_int1, chk_max, chk_nofactor, chk_scalar


def _e4_numscalar(v):
    return isinstance(v, (int, float, np.integer, np.floating)) and not isinstance(v, (bool, np.bool_))


def _e4_numcol(data, col, fn):
    """Zahlenspalte (keine Kategorie, kein Text, keine Wahrheitswerte); eine Spalte nur aus NA gilt als
    Zahlenspalte (R ``.e4_numcol``)."""
    from ._kon_sim_base import _column
    k, a = _column(data[col])
    if k == "factor":
        chk_stop("spalte_faktor", fn, col)
    if not (k == "numeric" or all(_e4_isna(v) for v in a)):
        chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    return data


def _e4_vec(x, fn, arg):
    """Numerischer Vektor (keine Matrix, Tabelle, Liste aus Feldern, kein Text, keine Wahrheitswerte, keine Kategorie);
    NA erlaubt; eine einzelne Zahl zählt als Vektor der Länge 1 (R ``.e4_vec``)."""
    chk_nofactor(x, fn, arg)
    ok = False
    if _e4_numscalar(x):
        ok = True
    elif isinstance(x, pd.Series):
        ok = len(x) >= 1 and pd.api.types.is_numeric_dtype(x.dtype) and not pd.api.types.is_bool_dtype(x.dtype)
    elif isinstance(x, np.ndarray):
        if x.ndim == 1 and x.size >= 1:
            ok = x.dtype.kind in "fiu" or (x.dtype == object and all(_e4_numscalar(v) or _e4_isna(v) for v in x)
                                           and any(_e4_numscalar(v) for v in x))
    elif isinstance(x, (list, tuple)):
        ok = len(x) >= 1 and all(_e4_numscalar(v) or _e4_isna(v) for v in x) and any(_e4_numscalar(v) for v in x)
    if not ok:
        chk_stop("zahlen", fn, arg)
    return x


def _e4_count(x, fn, arg, lo=1, hi=None, null_ok=False):
    """Anzahl: ganze Zahl >= lo, höchstens hi (R ``.e4_count``). Ergebnis: Einzelwert."""
    x = chk_scalar(x)
    if x is None and null_ok:
        return x
    chk_int1(x, fn, arg, lo=lo)
    chk_max(x, SL_MAX_N if hi is None else hi, fn, arg)
    return x


def _e4_isna(v):
    from ._kon_sim_base import _isna
    return _isna(v)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
