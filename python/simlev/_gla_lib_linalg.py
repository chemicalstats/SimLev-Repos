"""Hüllen der C-Bibliothek slc (SimLev core) für lineare Algebra und Glättung, Teilmodul.

Diese Datei enthält: _arr(), _fmat(), _mat(), _is_mat(), matmul(), lsfit(), smspline_fit(), smspline_predict(),
  _vec(), bcs_rv(), _err_mm();
  chol(), backsolve() und crossprod() stehen im Prüfzugang (_pz_gla.py).
Hüllen im Modul simlev._ext: src/_ext_gla.cpp (slc_lsfit, slc_matmul, slc_smspline_fit, slc_smspline_predict);
  Rechnung in slc_gla_matmul.cpp, slc_gla_lsq.cpp, slc_gla_spline.cpp, slc_gla_linalg.h (src/core/, Kopien von
  core/).
"""
from __future__ import annotations

import numpy as np

from . import _ext
from ._gnu_signals_core import research_vec as _research_vec

__all__ = ["matmul", "lsfit", "smspline_fit", "smspline_predict"]


def _arr(x):
    if hasattr(x, "to_numpy"):
        x = x.to_numpy()
    return np.asarray(x, dtype=np.float64)


def _fmat(x):
    """(Puffer spaltenweise, Zeilen, Spalten); 1-D als Spaltenvektor."""
    a = _arr(x)
    if a.ndim == 0:
        a = a.reshape(1, 1)
    elif a.ndim == 1:
        a = a.reshape(-1, 1)
    elif a.ndim != 2:
        raise ValueError("interner Fehler: Matrix erwartet")
    return np.ascontiguousarray(a.ravel(order="F")), a.shape[0], a.shape[1]


def _mat(buf, m, n):
    return buf.reshape((m, n), order="F")


def _is_mat(x):
    return _arr(x).ndim == 2


def matmul(x, y):
    """x %*% y mit den Vektorregeln von %*% (1-D-Felder sind Vektoren). Seit 1.6.3 je Argument eine Umwandlung
    und die flache Fassung nur für Vektoren (eine spaltenweise Matrix wird damit nicht kopiert)."""
    x, y = _arr(x), _arr(y)
    xm, ym = x.ndim == 2, y.ndim == 2
    xv = None if xm else _vec(x)
    yv = None if ym else _vec(y)
    if not xm and not ym:
        nx, ny = xv.size, yv.size
        if nx == ny:
            X, Y = (xv, 1, nx), (yv, ny, 1)
        elif nx == 1:
            X, Y = (xv, 1, 1), (yv, 1, ny)
        elif ny == 1:
            X, Y = (xv, nx, 1), (yv, 1, 1)
        else:
            raise _err_mm()
    elif not xm:
        Y = _fmat(y)
        if xv.size == Y[1]:
            X = (xv, 1, xv.size)
        elif Y[1] == 1:
            X = (xv, xv.size, 1)
        else:
            raise _err_mm()
    elif not ym:
        X = _fmat(x)
        if yv.size == X[2]:
            Y = (yv, yv.size, 1)
        elif X[2] == 1:
            Y = (yv, 1, yv.size)
        else:
            raise _err_mm()
    else:
        X, Y = _fmat(x), _fmat(y)
    (a, m, k), (b, k2, n) = X, Y
    if k != k2:
        raise _err_mm()
    out = np.empty(m * n)
    _ext.slc_matmul(a, b, out, m, k, n)
    return _mat(out, m, n)


# ── kleinste Quadrate, Logit-IRLS ──────────────────────────────────────────

def lsfit(x, y, w=None, tol=1e-7, pivot=1):
    """lm.fit/lm.wfit/qr.coef: Householder-QR mit begrenzter Spaltenpivotisierung; ausgefallene
    Koeffizienten NA; pivot 1-basiert."""
    a, m, n = _fmat(x)
    yv = _vec(y)
    if yv.size != m:
        raise ValueError("lm: Längen von x und y passen nicht")
    wv = None if w is None else _vec(w)
    if wv is not None and wv.size != m:
        raise ValueError("lm: Längen von x und w passen nicht")
    coef, fit, perm = np.empty(n), np.empty(m), np.empty(n, dtype=np.int32)
    rank = _ext.slc_lsfit(a, yv, wv, m, n, float(tol), int(pivot), coef, fit, perm)
    # Residuen seit 1.7.0 im Kern (research_vec op 63 Art 12)
    return {"coefficients": coef, "fitted.values": fit, "rank": rank, "pivot": perm,
            "residuals": bcs_rv(12, np.concatenate([yv, fit]), nout=fit.size)}


# ── Glättungsspline ────────────────────────────────────────────────────────

def smspline_fit(x, y, w=None, lam=None):
    """smooth.spline(x, y, w, cv = FALSE): Knoten an allen verschiedenen x, lambda per GCV (None)."""
    xv, yv = _vec(x), _vec(y)
    if xv.size != yv.size:
        raise ValueError("smooth.spline: x und y ungleich lang")
    wv = None if w is None else _vec(w)
    if wv is not None and wv.size != xv.size:
        raise ValueError("smooth.spline: x und w ungleich lang")
    n = xv.size
    kn, g, gam = np.empty(n), np.empty(n), np.empty(n)
    nk, lo, df, gcv = _ext.slc_smspline_fit(xv, yv, wv, 0.0 if lam is None else float(lam), kn, g, gam)
    return {"x": kn[:nk].copy(), "y": g[:nk].copy(), "gam": gam[:nk].copy(), "lambda": lo, "df": df, "gcv": gcv}


def smspline_predict(fit, x):
    """predict(fit, x)$y; außerhalb der Knoten lineare Fortsetzung."""
    xo = _vec(x)
    out = np.empty(xo.size)
    _ext.slc_smspline_predict(_vec(fit["x"]), _vec(fit["y"]), _vec(fit["gam"]), xo, out)
    return out


def _vec(x):
    return np.ascontiguousarray(_arr(x).reshape(-1))


def bcs_rv(art, x, par=(), nout=None):
    """Rechnungen von backcast und scenarios und der Bindungshüllen im Kern (seit 1.7.0, ``research_vec`` op 63; Arten
    in ``core/slk_iba_verteiler.h`` bei ``research_vec``)."""
    xv = np.asarray(x, dtype=np.float64).ravel()
    pv = np.concatenate([[float(art)], np.asarray(par, dtype=np.float64).ravel()])
    return _research_vec(63, xv, pv, xv.size if nout is None else nout)


def _err_mm():
    return ValueError("%m%: nicht passende Argumente")
