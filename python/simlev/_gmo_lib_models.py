"""Hüllen der Modelle der C-Bibliothek slc (SimLev core), Teilmodul.

Diese Datei enthält:
  _GARCH_METHODS
  fit_garch11()  GARCH(1,1) / GJR-GARCH(1,1) wie ``_fit_garch11`` (ML -> Momente).
  _threads()
  ms_garch_fit()
Hüllen im Modul simlev._ext: src/_ext_gmo.cpp (slc_garch11_estimate, slc_ms_garch_estimate); Rechnung in
  slc_gmo_garch.cpp, slc_gmo_msgarch.cpp, slc_models.h (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)

import numpy as np

from . import _ext
from ._gla_lib_linalg import _mat
from ._kon_lib_linalg import _vec  # gleiche Hilfen (seit 1.6.1 nur dort)

__all__ = [
    "fit_garch11", 
    "ms_garch_fit",
]


_GARCH_METHODS = ("konstant", "ml", "momente", "konstant")   # seit 1.7.0 Code 3: Randlösung


def fit_garch11(e, gjr=False, quiet=False, raw=False):
    """GARCH(1,1) / GJR-GARCH(1,1) wie ``_fit_garch11`` (ML -> Momente)."""
    ev = _vec(e)
    p, s2, z = np.empty(5), np.empty(ev.size), np.empty(ev.size)
    ll, code, meth, s2i, pers, wn, lvr = _ext.slc_garch11_estimate(ev, bool(gjr), bool(raw), p, s2, z)
    method = _GARCH_METHODS[meth]
    if meth == 3:   # seit 1.7.0: Randlösung, Rückfall auf konstante Schwankung mit Hinweis
        from ._ipr_pruefen import chk_msg
        from ._kon_util import _message
        _message(chk_msg("m.garch_rand"))
    # seit 1.7.0 mit persistence = 0 (bis 1.6.6 fehlte das Feld: Fehler "argument is of length zero" im Bootstrap)
    if method == "konstant":
        return {"mu": float(p[0]), "omega": float(p[1]), "alpha": 0.0, "beta": 0.0, "gamma": 0.0, "s2": s2, "z": z,
                "method": "konstant", "persistence": 0.0, "s2_init": s2i, "warn": wn, "lv_ratio": lvr}
    if method == "momente" and not quiet:
        from ._ipr_pruefen import chk_msg   # seit 1.6.6; hier, damit _lib_models ohne _pruefen lädt
        _sw.warn(chk_msg("m.garch_momente"), UserWarning, stacklevel=2)
    return {"mu": float(p[0]), "omega": float(p[1]), "alpha": float(p[2]), "beta": float(p[3]), "gamma": float(p[4]),
            "s2": s2, "z": z, "method": method, "persistence": pers, "s2_init": s2i, "warn": wn, "lv_ratio": lvr}


def _threads(cores):
    """Zahl der Threads aus ``cores`` wie ``.sl_threads`` (ganze Zahl; ungültig oder < 1 -> 1; seit 1.6.4 ``"auto"``:
    Kern-Threads wie außerhalb paralleler Einheiten, :func:`simlev._gmo_lib.auto_threads`)."""
    if isinstance(cores, str) and cores == "auto":
        from ._gmo_lib import auto_threads
        return auto_threads()
    try:
        nt = int(float(np.asarray(cores, dtype=float).ravel()[0]))
    except (TypeError, ValueError, IndexError, OverflowError):
        return 1
    return nt if nt >= 1 else 1


def ms_garch_fit(y, K, model, cores=1):
    """MS-GARCH-Modell wie ``_ms_garch_fit``, ganz in C (Starts, BFGS, Sortierung, Viterbi); BFGS läuft von
    allen Rasterpunkten der beiden Startfamilien (die zwei bisherigen zuerst; sGARCH 12, gjrGARCH
    20), mit analytischem Gradienten; die Starts auf bis zu ``cores`` Threads verteilt (Ergebnis
    unabhängig davon)."""
    from ._boo_ms_garch import _ms_garch_check
    _ms_garch_check(K, model)
    K = int(K)
    yv = _vec(y)
    n = yv.size
    om, al, be, ga = (np.empty(K) for _ in range(4))
    P, reg, s2 = np.empty(K * K), np.empty(n, dtype=np.int32), np.empty(n)
    ll, code = _ext.slc_ms_garch_estimate(yv, K, model == "gjrGARCH", om, al, be, ga, P, reg, s2, _threads(cores))
    return {"omega": om, "alpha": al, "beta": be, "gamma": ga, "P": _mat(P, K, K), "regimes": reg, "s2": s2,
            "loglik": ll, "convergence": code}
