"""Prüfzugang PRN: Funktionen, die nur die Tests rufen (aus _prn_lib_opt)."""

import math
import numpy as np

from . import _ext
from ._gop_lib_opt import _control
from ._gop_lib_opt import _method
from ._prn_lib_opt import _bounds

__all__ = ["opt_testfn", "minimize_test", "numgrad_test"]


# ── Prüfhilfen (Plausibilität, Gleichlauf): Prüffunktionen in C ──────────────

def opt_testfn(id, x, grad=False):  # noqa: A002 (Name wie in R)
    """Wert (``grad=False``) bzw. ``[Wert, Gradient]`` der Prüffunktion ``id`` an ``x``."""
    x = np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())
    if not grad:
        return _ext.slc_opt_testfn(int(id), x, None)
    g = np.empty(x.size, dtype=np.float64)
    f = _ext.slc_opt_testfn(int(id), x, g)
    return [f, g]


def minimize_test(id, par, method="Nelder-Mead", lower=-math.inf, upper=math.inf, control=None, grad=False):  # noqa: A002
    """Direkter C-Weg (``sl_minimize``) mit der Prüffunktion ``id``; Steuerwerte wie :func:`optim`."""
    m = _method(method)
    x = np.array(np.asarray(par, dtype=np.float64).ravel(), dtype=np.float64)
    n = x.size
    ctrl, ps, _ = _control(control, m, n)
    lo = hi = None
    if m == 2:
        lo, hi = _bounds(lower, n), _bounds(upper, n)
    value, code, iters, nfev, ntot = _ext.slc_opt_minimize_test(int(id), m, x, lo, hi, ctrl, ps, bool(grad))
    return {"par": x, "value": value, "convergence": code, "iterations": iters, "nfev": nfev, "evaluations": ntot}


def numgrad_test(id, x, lower=None, upper=None):  # noqa: A002
    """Numerischer Gradient der Prüffunktion ``id`` an ``x`` (Schranken wahlweise)."""
    x = np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())
    n = x.size
    g = np.empty(n, dtype=np.float64)
    _ext.slc_numgrad_test(int(id), x, None if lower is None else _bounds(lower, n),
                          None if upper is None else _bounds(upper, n), g)
    return g
