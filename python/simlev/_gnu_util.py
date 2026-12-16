"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _stats()  Modul :mod:`simlev._r.stats` (spät geladen).
  _KAL_EINHEIT
  _kal_spalte()
  _kal_pfadtage()
  _num_col()
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_kal_pfadtage, slc_kal_spalte); Rechnung in slc_gka_kal.cpp
  (src/core/, Kopien von core/).
"""
from __future__ import annotations


import numpy as np
import pandas as pd

from . import _ext as _cext
from ._r.rnum import NA_REAL


def _stats():
    """Modul :mod:`simlev._r.stats` (spät geladen)."""
    from ._r import stats
    return stats


# ── Kalender-, Füll- und Haltebausteine im Kern (seit 1.7.0, core/slc_gka_kal.cpp) ─────────────────────────────────
# Einheiten wie SL_KAL_*: 0 Tag, 1 Woche (ISO), 2 Monat, 3 Quartal, 4 Jahr; Füllungen wie SL_FUELL_*.
_KAL_EINHEIT = {"day": 0, "week": 1, "month": 2, "quarter": 3, "year": 4}


def _kal_spalte(x, fuell, rolle=0):
    """Spalte füllen (Kern ``sl_kal_spalte``; ``fuell`` wie SL_FUELL_*, Rolle seit 1.7.0 nur durchgereicht)."""
    xx = _f64(x)
    out = np.empty(xx.size)
    _cext.slc_kal_spalte(xx, int(rolle), int(fuell), out)
    return out


def _kal_pfadtage(n, start, daten=None):
    """Tage der Pfade ab ``start`` (Kern ``sl_kal_pfadtage``; seit 1.7.0 eine Zeile je Handelstag: Abstände der Tage
    ``daten`` der Daten, ohne sie Montag bis Freitag)."""
    out = np.empty(int(n))
    _cext.slc_kal_pfadtage(float(start), None if daten is None else _f64(daten), out)
    return out


def _num_col(v):
    """``as.numeric`` einer Spalte; NA/NaN-Bitmuster numerischer Spalten bleiben erhalten (sonst NA)."""
    if getattr(v, "dtype", None) is not None and v.dtype.kind == "f":
        return v.to_numpy(dtype=np.float64, copy=True)
    return pd.to_numeric(v, errors="coerce").to_numpy(dtype=np.float64, na_value=NA_REAL)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_util import _f64  # noqa: E402
