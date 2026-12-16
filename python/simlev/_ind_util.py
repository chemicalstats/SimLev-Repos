"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _kal_raster()
  _is_num_scalar()
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_kal_raster); Rechnung in slc_gka_kal.cpp, slc_gka_kal.h
  (src/core/, Kopien von core/).
"""
from __future__ import annotations


import numpy as np

from . import _ext as _cext


def _kal_raster(day, cols):
    """Kalenderraster einer Stufenreihe im Kern (``sl_kal_raster``, seit 1.7.0): Zeilentage ``day``, Spalten ``cols``
    -> ``(zeile (0-basiert), [Spalten auf dem Raster], Rastertage)`` bzw. ``None``, wenn die Tage nicht streng
    steigen oder das Raster zu lang wäre."""
    d = _f64(day)
    k = len(cols)
    z = np.empty(d.size, dtype=np.int64)
    g = int(_cext.slc_kal_raster(d, None, k, z, None, None))
    if g < 0:
        return None
    X = np.ascontiguousarray(np.concatenate([_f64(c) for c in cols]) if k else np.empty(0), dtype=np.float64)
    XG = np.empty(g * k)
    tage = np.empty(g)
    if g > 0:
        _cext.slc_kal_raster(d, X, k, None, XG, tage)
    return z - 1, [XG[j * g:(j + 1) * g] for j in range(k)], tage


def _is_num_scalar(x) -> bool:
    """Zahl als Skalar (int, float, numpy), kein Wahrheitswert (seit 1.6.4 eine Fassung für deep_analysis und
    scenarios)."""
    return isinstance(x, (int, float, np.integer, np.floating)) and not isinstance(x, (bool, np.bool_))


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_util import _f64  # noqa: E402
