"""Entnahme-Simulationen (Ruhestand / Decumulation), Gegenstück zu ``r/R/gnu_withdrawal.R``.

Diese Datei enthält:
  _NAN
  _e3_dates_sorted()
"""
from __future__ import annotations


import numpy as np

from ._ipr_pruefen import chk_stop


_NAN = float("nan")      # R's NaN


def _e3_dates_sorted(d, fn, land=None):
    """Spalte ``date`` (Tage seit 1970) aufsteigend und ohne NA (R ``.e3_dates_sorted``)."""
    d = np.asarray(d, dtype=np.float64)
    if np.isnan(d).any() or (d.size > 1 and (np.diff(d) < 0).any()):
        if land is None:
            chk_stop("e3.datum", fn)
        chk_stop("e3.datum_land", fn, land)
    return d
