"""Eigene ML-Schätzung des MS-GARCH-Modells (Gegenstück zu ``r/R/boo_ms_garch.R``), Teilmodul: Prüfung von
Varianzmodell und Regimezahl.

Diese Datei enthält:
  _ms_garch_check()
"""
from __future__ import annotations

import math

import numpy as np

from ._r import fmt as _fmt
from ._ipr_pruefen import chk_stop

__all__: list[str] = []


def _ms_garch_check(K, model):
    """Varianzmodell und Regimezahl der MS-GARCH-Schätzung prüfen (``.ms_garch_check``)."""
    m = model
    if isinstance(m, (list, tuple, np.ndarray)):
        mv = list(np.asarray(m, dtype=object).ravel())
    else:
        mv = [m]
    ok_m = (len(mv) == 1 and isinstance(mv[0], str) and mv[0] in ("sGARCH", "gjrGARCH"))
    if not ok_m:
        chk_stop("b1.m_ms_garch_check")   # seit 1.6.4 ohne Wert
    kv = K if isinstance(K, (list, tuple, np.ndarray)) else [K]
    kv = list(np.asarray(kv, dtype=object).ravel())
    ok_k = (len(kv) == 1 and isinstance(kv[0], (int, float, np.integer, np.floating))
            and not isinstance(kv[0], (bool, np.bool_)))
    if ok_k:
        k0 = float(kv[0])
        ok_k = math.isfinite(k0) and k0 == float(_fmt.r_round(k0)) and 2 <= k0 <= 64   # seit 1.6.4 bis 64
    if not ok_k:
        chk_stop("b1.m_ms_garch_check_2")   # seit 1.6.4 ohne Wert
    return True


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402

quiet_fp(globals(), ["_ms_garch_check"])
