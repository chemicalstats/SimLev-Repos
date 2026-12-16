"""Abhängigkeiten, Tail-Risiko und Drittvariablen.

Diese Datei enthält:
  _rvals()  Alle Argumente als ein float64-Feld (R ``c(...)`` für ``min``/``max``).
  _rmin()
  _rmax()
"""
from __future__ import annotations


import numpy as np

from . import _ext


def _rvals(xs):
    """Alle Argumente als ein float64-Feld (R ``c(...)`` für ``min``/``max``)."""
    return np.concatenate([np.asarray(x, dtype=np.float64).ravel() for x in xs]) if xs else np.empty(0)


def _rmin(*xs):
    """R ``min()``: NA/NaN pflanzt sich fort (NA vor NaN); sonst das erste kleinste Element (seit 1.7.0 im Kern,
    ind_rminmax)."""
    out = np.empty(1)
    _ext.ind_rminmax(np.ascontiguousarray(_rvals(xs)), 0.0, out)
    return float(out[0])


def _rmax(*xs):
    """R ``max()``: NA/NaN pflanzt sich fort (NA vor NaN); sonst das erste größte Element (seit 1.7.0 im Kern,
    ind_rminmax)."""
    out = np.empty(1)
    _ext.ind_rminmax(np.ascontiguousarray(_rvals(xs)), 1.0, out)
    return float(out[0])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
