"""Python-Hüllen gemeinsamer Rechenkerne (über ``simlev._ext``), Teilmodul.

Diese Datei enthält:
  wrapper_nav_core()
Hüllen im Modul simlev._ext: src/_ext_sim.cpp (wrapper_nav_core).
"""
from __future__ import annotations

import numpy as np

from . import _ext


def wrapper_nav_core(G, day, yr, fee, pf, S, d0):
    """Tagesschleife des NAV von ``wrapper_nav()`` (R: ``.wrapper_nav_core``, seit 1.5.1; core/slk_sim_wrapper.h):
    ``(bad, nav, gross, fee, perf_fee, perf_paid, hwm)``, ``bad`` -1 oder der erste Tag (0-basiert) ohne Anteilswert."""
    G = np.ascontiguousarray(G, dtype=np.float64)
    n = G.size
    out = [np.zeros(n) for _ in range(6)]
    bad = _ext.wrapper_nav_core(G, np.ascontiguousarray(day, dtype=np.float64), np.ascontiguousarray(yr, dtype=np.int32),
                                float(fee), float(pf), float(S), float(d0), *out)
    return (int(bad),) + tuple(out)
