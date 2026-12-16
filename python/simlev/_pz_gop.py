"""Prüfzugang GOP: Funktionen, die nur die Tests rufen (aus _gop_lib_opt)."""

import math
import numpy as np

from . import _ext
from ._gop_lib_opt import _control
from ._gop_lib_opt import _method
from ._gop_lib_opt import _scalar
from ._gop_lib_opt import _bounds

__all__ = ["optim"]


def optim(par, fn, gr=None, method="Nelder-Mead", lower=-math.inf, upper=math.inf, control=None, args=()):
    """Minimieren mit den Optimierern der C-Bibliothek slc (wie R's ``optim`` für "Nelder-Mead",
    "BFGS" und "L-BFGS-B"; letzteres ist hier der projizierte BFGS, auch "PBFGS")."""
    m = _method(method)
    x0 = np.ascontiguousarray(np.asarray(par, dtype=np.float64).ravel())
    n = x0.size
    if n == 0:
        raise ValueError("optim: par muss ein nichtleerer Zahlenvektor sein")
    ctrl, ps, trace = _control(control, m, n)
    lo = hi = None
    if m == 2:
        lo, hi = _bounds(lower, n), _bounds(upper, n)
    elif np.isfinite(np.asarray(lower, dtype=np.float64)).any() or np.isfinite(np.asarray(upper, dtype=np.float64)).any():
        raise ValueError("optim: Schranken nur mit L-BFGS-B bzw. PBFGS (nicht %s)" % method)
    ws = np.zeros(_ext.slc_opt_wsize(m, n), dtype=np.float64)
    _ext.slc_opt_init(ws, m, x0, lo, hi, ctrl, ps, gr is not None)
    x = np.empty(n, dtype=np.float64)
    tx, tf, tk = [], [], []
    while True:
        need = _ext.slc_opt_ask(ws, x)
        if need == 0:
            break
        xe = x.copy()
        if need == 1:
            v = _scalar(fn(xe, *args))
            if trace:
                tx.append(xe); tf.append(v); tk.append(1)
            _ext.slc_opt_tell(ws, v, None)
        else:
            g = np.ascontiguousarray(np.asarray(gr(xe, *args), dtype=np.float64).ravel())
            if g.size != n:
                raise ValueError("optim: der Gradient muss %d Zahlen liefern (erhalten: Länge %d)" % (n, g.size))
            if trace:
                tx.append(xe); tf.append(math.nan); tk.append(2)
            _ext.slc_opt_tell(ws, 0.0, g)
    xr = np.empty(n, dtype=np.float64)
    value, code, iters, nfev, ngev, ntot, msg = _ext.slc_opt_result(ws, xr)
    out = {"par": xr, "value": value,
           "counts": {"function": nfev, "gradient": None if m == 3 else ngev},
           "convergence": code, "message": msg, "iterations": iters, "evaluations": ntot}
    if trace:
        out["trace"] = {"x": np.array(tx, dtype=np.float64).reshape(len(tx), n), "f": np.array(tf, dtype=np.float64),
                        "need": np.array(tk, dtype=np.int32)}
    return out
