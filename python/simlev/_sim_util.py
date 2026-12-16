"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _kal_termin()
  _n_tage()  ``.n_tage()``: "1 Tag" bzw. "n Tage".
  _na()
  _cond_msg()
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_kal_termin); Rechnung in slc_gka_kal.cpp, slc_gka_kal.h
  (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
from typing import Any

import numpy as np

from . import _ext as _cext


def _kal_termin(handel, n, k, rows, lag):
    """Ausführungszeilen (Kern ``sl_kal_termin``, seit 1.7.0): ``handel`` Handelstage n × k (0/1, spaltenweise) oder
    ``None`` (alle Zeilen), ``rows`` Zeilen 1 … n oder ``None`` (alle); lag ≥ 1 der lag-te Handelstag nach der Zeile,
    0 der erste ab der Zeile; nach dem Ende n + 1. Ergebnis int64 (m × k, spaltenweise)."""
    h = None if handel is None else np.ascontiguousarray(np.asarray(handel, dtype=np.int32).ravel(order="F"))
    r = None if rows is None else np.ascontiguousarray(np.asarray(rows, dtype=np.int64).ravel())
    m = int(n) if r is None else r.size
    eff = np.empty(m * int(k), dtype=np.int64)
    _cext.slc_kal_termin(h, int(n), int(k), r, int(lag), eff)
    return eff


def _n_tage(n: Any) -> str:
    """``.n_tage()``: "1 Tag" bzw. "n Tage"."""
    s = n if isinstance(n, str) else "%d" % int(n)
    return "1 Tag" if s == "1" else s + " Tage"


def _na(x: Any) -> bool:
    """NA einer Zahl in einem Ergebnis: ``None`` oder NaN (seit 1.6.4 eine Fassung für die damaligen Dateien result, optimize und dashboard;
    anders als ``_kon_sim_base._isna`` ohne ``pd.NA``/``NaT``)."""
    return x is None or (isinstance(x, (float, np.floating)) and math.isnan(x))


def _cond_msg(e: BaseException) -> str:
    """``conditionMessage(e)`` (seit 1.6.4 eine Fassung für die damaligen Dateien wrapper, param_search und sensitivity)."""
    if isinstance(e, KeyError) and e.args:
        return str(e.args[0])
    return str(e)
