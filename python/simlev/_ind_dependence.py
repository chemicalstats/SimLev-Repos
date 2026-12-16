"""Abhängigkeiten, Tail-Risiko und Drittvariablen.

Diese Datei enthält:
  _rvals()  Alle Argumente als ein float64-Feld (R ``c(...)`` für ``min``/``max``).
  _rmin()
"""
from __future__ import annotations


import numpy as np


def _rvals(xs):
    """Alle Argumente als ein float64-Feld (R ``c(...)`` für ``min``/``max``)."""
    return np.concatenate([np.asarray(x, dtype=np.float64).ravel() for x in xs]) if xs else np.empty(0)


def _rmin(*xs):
    """R ``min()``: NA/NaN pflanzt sich fort (NA vor NaN); sonst das erste kleinste Element (seit 1.7.0 im Kern,
    op 58 Art 13)."""
    return float(_dep_rv(13, _rvals(xs), [0], 1)[0])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._abh_dependence import _dep_rv  # noqa: E402
