"""Prüfzugang GFE: Funktionen, die nur die Tests rufen (aus _gfe_lib_models, _gfe_signals_core)."""

import numpy as np

from . import _ext
from ._gfe_signals_core import _n32
from ._gla_lib_linalg import _vec

__all__ = ["rolling_vol", "rolling_vol_days", "roll_cov_core"]


def rolling_vol(x, window):
    v = _vec(x)
    out = np.empty(v.size)
    _ext.slc_rolling_vol(v, int(window), out)
    return out


def rolling_vol_days(x, day, days):
    """seit 1.6.5: Fenster in Kalendertagen (day streng aufsteigend)."""
    v = _vec(x)
    out = np.empty(v.size)
    _ext.slc_rolling_vol_days(v, _vec(day), float(days), out)
    return out


def roll_cov_core(x, y, n):
    """``.roll_cov_core(x, y, n)``: rollierende Kovarianz (Populationsform, Zwei-Pass).

    ``(sum(dx*dy) - sum(dx)*sum(dy)/n) / n`` je Fenster; NA, wenn das Fenster
    einen nicht endlichen Wert enthält.
    """
    x = np.asarray(x, dtype=np.float64).ravel()
    y = np.asarray(y, dtype=np.float64).ravel()
    out = np.empty(x.size)
    _ext.roll_cov_core(np.ascontiguousarray(x), np.ascontiguousarray(y), _n32(n), out)
    return out


roll_cov_core = np.errstate(invalid="ignore")(roll_cov_core)
