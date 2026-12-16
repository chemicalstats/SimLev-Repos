"""Signal-Analyse, statistische Tests und Heatmaps (Gegenstück zu ``r/R/por_analysis_tests.R``).

Diese Datei enthält:
  _oa_rv()
"""
from __future__ import annotations


import numpy as np


def _oa_rv(art, x, par, nout):
    """Übrige Rechnungen von analysis_tests und optimize im Kern (seit 1.7.0, research_vec op 60; Arten in
    ``core/slk_por_research.h``)."""
    from ._dsh_signals_core import research_vec
    return research_vec(60, np.asarray(x, dtype=np.float64).ravel(), [float(art)] + [float(p) for p in par], int(nout))
