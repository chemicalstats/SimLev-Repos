"""Abhängigkeiten, Tail-Risiko und Drittvariablen (Gegenstück zu ``r/R/kon_dependence.R``).

Diese Datei enthält:
  _e4_numscalar()
  _e4_numcol()
"""
from __future__ import annotations


import numpy as np


# ═════════════════════════════════════════════════════════════════════════════
# Eingabeprüfung Abhängigkeit, Regime, Optimierung, Backcast, Szenarien (seit 1.6.4; Hilfen in
# _ipr_pruefen.py, Bausteine e4.* der Tabelle eingabe). Gegenstücke in abh_dependence.R und kon_dependence.jl.
# ═════════════════════════════════════════════════════════════════════════════

from ._ipr_pruefen import (chk_bool1, chk_choice, chk_cols, chk_col_nofactor, chk_df, chk_fmt, chk_int1,  # noqa: E402
                       chk_is_factor, chk_max, chk_msg, chk_name1, chk_nofactor, chk_num1, chk_scalar, chk_stop,
                       SL_MAX_N)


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


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._reg_dependence import _e4_isna  # noqa: E402
