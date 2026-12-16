"""Python-Hüllen gemeinsamer Rechenkerne (über ``simlev._ext``), Teilmodul.

Diese Datei enthält:
  QuantileRegError()  Fehler aus dem Quantilsregressions-Kern (Rcpp ``stop``).
  kendall_tau_core()  ``.kendall_tau_core(x, y)``: Kendalls Tau-b in O(n log n).
  quantile_reg_core()  ``.quantile_reg_core``; liefert ``(beta, optimal)``.
  tail_reg_boot()
  tail_covar_boot()
Hüllen im Modul simlev._ext: src/_ext_abh.cpp (kendall_tau_core, quantile_reg_core, tail_covar_boot,
  tail_reg_boot).
"""
from __future__ import annotations

import numpy as np

from . import _ext

__all__ = ["kendall_tau_core", "quantile_reg_core", "QuantileRegError", "tail_reg_boot", "tail_covar_boot"]


class QuantileRegError(RuntimeError):
    """Fehler aus dem Quantilsregressions-Kern (Rcpp ``stop``)."""


def kendall_tau_core(x, y):
    """``.kendall_tau_core(x, y)``: Kendalls Tau-b in O(n log n)."""
    x = np.asarray(x, dtype=np.float64).ravel()
    y = np.asarray(y, dtype=np.float64).ravel()
    return _ext.kendall_tau_core(np.ascontiguousarray(x), np.ascontiguousarray(y))


def quantile_reg_core(y, X, tau, beta0, sc, tol, maxit):
    """``.quantile_reg_core``; liefert ``(beta, optimal)``."""
    y = np.asarray(y, dtype=np.float64).ravel()
    X = np.asarray(X, dtype=np.float64)
    if X.ndim == 1:
        X = X.reshape(-1, 1)
    n, p = X.shape
    beta = np.ascontiguousarray(np.asarray(beta0, dtype=np.float64).ravel())
    try:
        b, opt = _ext.quantile_reg_core(np.ascontiguousarray(y), np.ravel(X, order="F"), n, p, float(tau),
                                        beta, float(sc), float(tol), int(maxit))
    except ValueError as e:                 # Fehler des Kerns (stop)
        raise QuantileRegError(str(e)) from None
    if b is None:
        return np.zeros(0), None
    return np.frombuffer(b, dtype=np.float64), opt


def tail_reg_boot(y, X1, tau, est, block, B, stream):
    """Bootstrap von tail_regression aus ``stream``: ``(se, lo, hi, n_failed)``, je p x nq (spaltenweise)."""
    X1 = np.asarray(X1, dtype=np.float64)
    n, p = X1.shape
    tau = _f64(tau)
    m = p * tau.size
    se, lo, hi, info = np.empty(m), np.empty(m), np.empty(m), np.empty(1)
    est = np.ravel(np.asarray(est, dtype=np.float64), order="F")
    _with_state(stream, _ext.tail_reg_boot, _f64(y), np.ravel(X1, order="F"), n, p, tau, est, _f64([block, B]), se, lo, hi,
                info)
    return (se.reshape((p, tau.size), order="F"), lo.reshape((p, tau.size), order="F"),
            hi.reshape((p, tau.size), order="F"), int(info[0]))


def tail_covar_boot(ys, Xa, M, q, block, B, stream):
    """Bootstrap von tail_covar aus ``stream`` (seit 1.7.0): Matrix 7 x na (sd, 5-, 95-%-Quantil von beta und
    delta_covar, Zahl der Ausfälle)."""
    Xa = np.asarray(Xa, dtype=np.float64)
    n, na = Xa.shape
    M = np.zeros((n, 0)) if M is None else np.asarray(M, dtype=np.float64)
    out = np.empty(7 * Xa.shape[1])
    _with_state(stream, _ext.tail_covar_boot, _f64(ys), np.ravel(Xa, order="F"), n, na, np.ravel(M, order="F"), M.shape[1],
                _f64([q, block, B]), out)
    return out.reshape((7, na), order="F")


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_dependence_core import _with_state  # noqa: E402
from ._ueb_dependence_core import _f64  # noqa: E402
