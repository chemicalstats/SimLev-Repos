"""Prüfzugang DSH: Funktionen, die nur die Tests rufen (aus _dsh_dashboard)."""

import numpy as np

from . import _ext

__all__ = ["_r_cor"]


def _r_cor(x: np.ndarray, y: np.ndarray) -> float:
    """``stats::cor(x, y)`` für zwei vollständige Vektoren (C-Kern ``sl_r_cov``, Summen kompensiert nach
    Neumaier; letzte Stellen können von R abweichen; wie Julia)."""
    x = np.ascontiguousarray(x, dtype=np.float64).ravel()
    y = np.ascontiguousarray(y, dtype=np.float64).ravel()
    ans = np.empty(1)
    _ext.slc_r_cov(x, x.size, 1, y, 1, 4, 0, 1, ans)
    return float(ans[0])
