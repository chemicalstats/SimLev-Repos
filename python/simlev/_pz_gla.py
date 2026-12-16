"""Prüfzugang GLA: Funktionen, die nur die Tests rufen (aus _gla_lib_linalg)."""

import numpy as np

from . import _ext
from ._gla_lib_linalg import _fmat
from ._gla_lib_linalg import _is_mat
from ._gla_lib_linalg import _mat
from ._gla_lib_linalg import _vec

__all__ = [
    "chol", "chol_band", "backsolve", "solve_spd", "logdet_spd", "eigen_sym", "crossprod", "tcrossprod", "logit_irls",
    "stineman", "stineman_slopes", "stineman_eval"
]


# ── lineare Algebra ─────────────────────────────────────────────────────────

def chol(x):
    """chol(x): obere Dreiecksmatrix R mit R'R = x (gelesen wird das obere Dreieck)."""
    a, m, n = _fmat(x)
    if m != n:
        raise ValueError("chol: Matrix nicht quadratisch")
    out = np.empty(m * n)
    _ext.slc_chol(a, out, n)
    return _mat(out, n, n)


def chol_band(ab, kd):
    """Band-Cholesky (Prüfung): ab = (kd + 1) x n, unteres Band spaltenweise."""
    a, r, n = _fmat(ab)
    if r != int(kd) + 1:
        raise ValueError("interner Fehler: ab muss kd + 1 Zeilen haben")
    out = a.copy()
    _ext.slc_chol_band(out, n, int(kd))
    return _mat(out, r, n)


def backsolve(r, x, upper_tri=True, transpose=False):
    """backsolve(r, x, upper.tri, transpose) mit k = ncol(r); Vektor bleibt Vektor."""
    ra, m, n = _fmat(r)
    vec = not _is_mat(x)
    b, bm, bn = _fmat(x)
    if m != n or bm != m:
        raise ValueError("backsolve: Dimensionen passen nicht")
    out = b.copy()
    _ext.slc_trisolve(ra, out, n, bn, bool(upper_tri), bool(transpose))
    return out if vec else _mat(out, bm, bn)


def solve_spd(a, b=None):
    """solve(a, b) für symmetrisch positiv definites a (oberes Dreieck gelesen); ohne b die Inverse."""
    aa, m, n = _fmat(a)
    if m != n:
        raise ValueError("solve: Matrix nicht quadratisch")
    if b is None:
        out = np.ascontiguousarray(np.eye(n).ravel(order="F"))
        _ext.slc_solve_spd(aa, out, n, n)
        return _mat(out, n, n)
    vec = not _is_mat(b)
    bb, bm, bn = _fmat(b)
    if bm != n:
        raise ValueError("solve: Dimensionen von a und b passen nicht")
    out = bb.copy()
    _ext.slc_solve_spd(aa, out, n, bn)
    return out if vec else _mat(out, bm, bn)


def logdet_spd(a):
    """log det a für symmetrisch positiv definites a (ersetzt determinant(a)$modulus)."""
    aa, m, n = _fmat(a)
    if m != n:
        raise ValueError("determinant: Matrix nicht quadratisch")
    return _ext.slc_logdet_spd(aa, n)


def eigen_sym(x, only_values=False):
    """eigen(x, symmetric = TRUE): absteigend, gelesen wird das untere Dreieck."""
    a, m, n = _fmat(x)
    if m != n:
        raise ValueError("eigen: Matrix nicht quadratisch")
    val = np.empty(n)
    vec = None if only_values else np.empty(n * n)
    _ext.slc_eigen_sym(a, n, val, vec)
    return {"values": val, "vectors": None if vec is None else _mat(vec, n, n)}


def crossprod(x, y=None):
    """crossprod(x, y) = t(x) %*% y; Vektoren als Spaltenmatrix."""
    a, m, k = _fmat(x)
    b, m2, n = (a, m, k) if y is None else _fmat(y)
    if m != m2:
        raise ValueError("crossprod: nicht passende Argumente")
    out = np.empty(k * n)
    _ext.slc_crossprod(a, b, out, m, k, n)
    return _mat(out, k, n)


def tcrossprod(x, y=None):
    """tcrossprod(x, y) = x %*% t(y)."""
    a, m, k = _fmat(x)
    b, n, k2 = (a, m, k) if y is None else _fmat(y)
    if k != k2:
        raise ValueError("tcrossprod: nicht passende Argumente")
    out = np.empty(m * n)
    _ext.slc_tcrossprod(a, b, out, m, k, n)
    return _mat(out, m, n)


def logit_irls(x, y, maxit=25, tol=1e-8):
    """glm(y ~ x, family = binomial()): Koeffizienten per IRLS (x mit Achsenabschnittsspalte)."""
    a, m, n = _fmat(x)
    yv = _vec(y)
    if yv.size != m:
        raise ValueError("glm: Längen von x und y passen nicht")
    coef = np.empty(n)
    conv = _ext.slc_logit_irls(a, yv, m, n, int(maxit), float(tol), coef)
    return {"coefficients": coef, "converged": bool(conv)}


# ── Stineman ───────────────────────────────────────────────────────────────

def stineman(x, y, xout):
    """stinterp(x, y, xout) (skaliert); NA außerhalb [x_1, x_n]."""
    xv, yv, xo = _vec(x), _vec(y), _vec(xout)
    if xv.size != yv.size:
        raise ValueError("stinterp: x und y ungleich lang")
    out = np.empty(xo.size)
    _ext.slc_stineman(xv, yv, xo, out)
    return out


def stineman_slopes(x, y, scale=True):
    xv, yv = _vec(x), _vec(y)
    if xv.size != yv.size:
        raise ValueError("stinterp: x und y ungleich lang")
    out = np.empty(xv.size)
    _ext.slc_stineman_slopes(xv, yv, bool(scale), out)
    return out


def stineman_eval(x, y, yp, xout):
    xv, yv, pv, xo = _vec(x), _vec(y), _vec(yp), _vec(xout)
    if xv.size != yv.size or xv.size != pv.size:
        raise ValueError("stinterp: x, y und yp ungleich lang")
    out = np.empty(xo.size)
    _ext.slc_stineman_eval(xv, yv, pv, xo, out)
    return out
