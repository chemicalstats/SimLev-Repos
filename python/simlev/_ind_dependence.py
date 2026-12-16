"""Abhängigkeiten, Tail-Risiko und Drittvariablen.

Diese Datei enthält:
  _rvals()  Alle Argumente als ein float64-Feld (R ``c(...)`` für ``min``/``max``).
  _rmin()
  _dep_rv()
  _rmax()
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


def _dep_rv(art, x, par, nout):
    """Rechnungen von dependence, regimes und vine im Kern (seit 1.7.0; ``research_vec`` op 58, Arten in
    ``core/slk_iba_verteiler.h``)."""
    from ._gnu_signals_core import research_vec
    return research_vec(58, np.asarray(x, dtype=np.float64).ravel(),
                        np.concatenate(([float(art)], np.asarray(par, dtype=np.float64).ravel())), nout)


def _rmax(*xs):
    """R ``max()``: NA/NaN pflanzt sich fort (NA vor NaN); sonst das erste größte Element (seit 1.7.0 im Kern,
    op 58 Art 13)."""
    return float(_dep_rv(13, _rvals(xs), [1], 1)[0])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
