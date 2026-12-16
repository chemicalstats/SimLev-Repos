"""Hilfe der Optimierer der C-Bibliothek slc (SimLev core), Teilmodul.

Diese Datei enthält ``_bounds`` (Schranken eines Optimierungslaufs auf die Länge der Parameter bringen, leer: NA);
die Hülle :func:`optim` steht im Prüfzugang ``_pz_gop.py``.
"""
from __future__ import annotations

import math

import numpy as np

from . import _ext

__all__ = []


def _bounds(b, n):
    v = np.asarray(b, dtype=np.float64).ravel()
    if v.size == 0:   # seit 1.6.5 wie R rep_len als NA (der Kern meldet sie; bis 1.6.4 still 0)
        return np.full(n, math.nan)
    return np.ascontiguousarray(np.resize(v, n))


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gop_lib_opt import _method, _control  # noqa: E402
