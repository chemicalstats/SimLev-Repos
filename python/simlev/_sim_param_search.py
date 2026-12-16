"""Parametersuche über Strategie- und Simulationsräume.

Diese Datei enthält:
  _isna()
  summary()  ``summary()`` einer Parametersuche (:class:`SummarySimLevParamSearch`).
"""
from __future__ import annotations

import math

import numpy as np
import pandas as pd

from ._ipr_pruefen import chk_stop  # seit 1.6.4

# Klasse der Parametersuche: _ueb_param_search setzt sie beim Laden (Registrierung an der Engine); vorher gibt es kein
# Objekt dieser Klasse, isinstance(x, ()) ist dann falsch wie isinstance(x, SimLevParamSearch)
SimLevParamSearch = ()


# ─────────────────────────────────────────────────────────────────────────────
# Kleine R-Hilfen
# ─────────────────────────────────────────────────────────────────────────────

def _isna(v):
    if v is None:
        return True
    if isinstance(v, float) and math.isnan(v):
        return True
    if isinstance(v, np.floating) and np.isnan(v):
        return True
    return v is pd.NA or v is pd.NaT


def summary(object, top=10, **kwargs):  # noqa: A002 - R-Argumentname
    """``summary()`` einer Parametersuche (:class:`SummarySimLevParamSearch`)."""
    if isinstance(object, SimLevParamSearch):
        return _summary_param_search(object, top=top)
    if hasattr(object, "summary"):
        return object.summary(**kwargs)
    chk_stop("e5.methode", "summary")   # seit 1.6.5 wie simlev.summary (bis 1.6.4 TypeError)

