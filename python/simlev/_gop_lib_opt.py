"""Hilfen der Optimierer der C-Bibliothek slc (SimLev core), Teilmodul.

Diese Datei enthält die Verfahrenscodes und Steuerwerte (``_METHODS``, ``_KNOWN``, ``_EPS``) und ihre Prüfung
(``_method``, ``_control``, ``_scalar``) sowie ``_bounds`` (Schranken eines Optimierungslaufs auf die Länge der
Parameter bringen, leer: NA). Die Hülle :func:`optim` steht im Prüfzugang ``_pz_gop.py``; Gegenstücke
``r/R/pz_gop.R`` (``.sl_optim``) und ``julia/src/pz_gop.jl`` (``SLib.optim``). Hüllen im Modul ``simlev._ext``:
``src/_ext_gop.cpp`` (slc_opt_ask, slc_opt_init, slc_opt_result, slc_opt_tell, slc_opt_wsize); Rechnung in
``slc_gop_opt.cpp``, ``slc_gop_opt.h`` (``src/core/``, Kopien von ``core/``).
"""
from __future__ import annotations

import math

import numpy as np

from ._ipr_pruefen import chk_stop  # seit 1.6.4

__all__ = []


_METHODS = {"Nelder-Mead": 3, "BFGS": 1, "L-BFGS-B": 2, "PBFGS": 2, "NM": 3}
_KNOWN = ("maxit", "maxfev", "reltol", "factr", "pgtol", "gtol", "xtol", "fnscale", "parscale", "trace")
_EPS = 2.220446049250313e-16


def _method(method):
    if method not in _METHODS:
        raise ValueError("optim: unbekanntes Verfahren %r (erlaubt: %s)" % (method, ", ".join(_METHODS)))
    return _METHODS[method]


def _control(control, m, n):
    """Steuerwerte wie in R (``.sl_opt_control``): Nelder-Mead ``maxit`` = Funktionsauswertungen,
    L-BFGS-B ``factr`` (reltol = factr * eps, Standard 1e7) und ``pgtol`` (= gtol). Abweichung von ``optim``:
    ``maxit = 0`` bzw. ``maxfev = 0`` heißt hier „ohne Grenze“ (kein Aufruf im Paket nutzt 0)."""
    control = dict(control or {})
    bad = [k for k in control if k not in _KNOWN]
    if bad:
        raise ValueError("optim: unbekannte Steuerwerte %s" % ", ".join("'%s'" % k for k in bad))

    def num1(k, default):
        v = control.get(k)
        if v is None:
            return default
        if isinstance(v, bool) or not isinstance(v, (int, float, np.integer, np.floating)) or math.isnan(float(v)):
            raise ValueError("optim: Steuerwert %s muss eine Zahl sein" % k)
        return float(v)

    if control.get("factr") is not None and control.get("reltol") is not None:
        raise ValueError("optim: factr und reltol nicht zugleich angeben")
    if m == 3:
        maxfev = num1("maxfev", num1("maxit", 500.0))
        maxit = 0.0
        reltol = num1("reltol", math.sqrt(_EPS))
    else:
        maxit = num1("maxit", 100.0)
        maxfev = num1("maxfev", 0.0)
        if control.get("factr") is not None:
            reltol = num1("factr", 1e7) * _EPS
        else:
            reltol = num1("reltol", 1e7 * _EPS if m == 2 else math.sqrt(_EPS))
    gtol = num1("gtol", num1("pgtol", 1e-8))
    # seit 1.6.4: maxit/maxfev im Bereich von int (bis 1.6.3 undefinierte Umwandlung)
    for k, v in (("maxit", maxit), ("maxfev", maxfev)):
        if not -2147483648.0 <= v <= 2147483647.0:
            chk_stop("sp.optim_ganz", "optim", k)
    ctrl = (maxit, maxfev, reltol, gtol, num1("xtol", _EPS), num1("fnscale", 1.0))
    ps = control.get("parscale")
    if ps is not None:
        ps = np.asarray(ps, dtype=np.float64).ravel()
        if ps.size not in (1, n):
            raise ValueError("optim: Steuerwert parscale passt nicht zu par")
        ps = np.ascontiguousarray(np.resize(ps, n))
    return ctrl, ps, bool(control.get("trace", False))


def _scalar(v):
    t = type(v)
    if t is float or t is np.float64:   # Schnellweg (seit 1.6.3): gleiche Zahl wie über np.asarray
        return float(v)
    if v is None:   # seit 1.6.4 wie R NULL (Länge 0) ein Fehler (bis 1.6.3 NaN)
        raise ValueError("optim: die Zielfunktion muss eine Zahl liefern (erhalten: Länge 0)")
    a = np.asarray(v)
    if a.size != 1 or not (np.issubdtype(a.dtype, np.number) or a.dtype == np.bool_):
        raise ValueError("optim: die Zielfunktion muss eine Zahl liefern (erhalten: Länge %d)" % a.size)
    return float(a.reshape(()))


def _bounds(b, n):
    v = np.asarray(b, dtype=np.float64).ravel()
    if v.size == 0:   # seit 1.6.5 wie R rep_len als NA (der Kern meldet sie; bis 1.6.4 still 0)
        return np.full(n, math.nan)
    return np.ascontiguousarray(np.resize(v, n))
