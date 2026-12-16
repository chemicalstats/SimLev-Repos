"""Kleine Hilfen des Bootstraps ohne Abhängigkeit von anderen Paketmodulen (keine Importzyklen zwischen den
Bootstrap-Modulen, die sie beim Laden brauchen).
"""
from __future__ import annotations

import numpy as np


def _quiet(fn):
    """numpy-Gleitkommawarnungen unterdrücken (R warnt bei Arithmetik nicht)."""
    import functools

    @functools.wraps(fn)
    def wrapper(*args, **kwargs):
        with np.errstate(all="ignore"):
            return fn(*args, **kwargs)
    return wrapper
