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


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._ueb_param_search import SimLevParamSearch, _summary_param_search  # noqa: E402
