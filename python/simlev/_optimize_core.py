"""Optimierungskerne aus ``r/src/research_core.cpp`` (Python-Hüllen).

- :func:`proj_box_simplex`  exakte Projektion auf {w : sum w = 1, lo <= w <= hi}
  (Knickpunkt-Verfahren), ``.proj_box_simplex``
- :func:`qp_box_simplex`    min 0.5 w'Qw + c'w auf dem beschraenkten Simplex
  (FISTA mit adaptivem Neustart), ``.qp_box_simplex``
- :func:`min_cvar_core`     minimaler CVaR (geglaettete Rockafellar-Uryasev-
  Formulierung, FISTA mit Schrittweitensuche), ``.min_cvar_core``
- :func:`min_cdar_core`     minimaler CDaR (projizierter Subgradient),
  ``.min_cdar_core``
- seit 1.6.7 :func:`pf_cov`, :func:`pf_risk_parity`, :func:`pf_hrp`, :func:`pf_cpcv_masks`  Kovarianzschätzer,
  Risikoparität, HRP und CPCV-Masken (``core/slc_pf.cpp`` über ``_ext.slc_pf_*``; Codes statt Meldungen)
- seit 1.6.7 :func:`opt_weights`, :func:`frontier`  Gewichte von ``.opt_core`` (alle Verfahren samt der Suche entlang
  der Effizienzgrenze; bis 1.6.6 ``qp_max_ratio`` und je Programm ein Aufruf) und ``portfolio_frontier``

Es rechnen die gemeinsamen Kerne von R, Python und Julia (``core/research_core_impl.h`` über
``simlev._ext``). Die bitgleichen Python-Ports als Rückfall (``SIMLEV_NO_EXT=1``),
die Nachbildung von libstdc++ ``std::sort``/``std::nth_element`` und ``quantile7`` sind seit
1.0.0 entfallen.
"""
from __future__ import annotations

import numpy as np

from . import _ext
from ._r.rnum import _c64 as _c1   # zusammenhängendes float64-Feld (seit 1.6.4 eine Fassung)

__all__ = ["proj_box_simplex", "qp_box_simplex", "min_cvar_core", "min_cdar_core", "pf_cov", "pf_risk_parity", "pf_hrp",
           "pf_cpcv_masks", "opt_weights", "frontier"]


def _mat(R):
    """Matrix (Vektor als eine Spalte)."""
    R = np.asarray(R, dtype=np.float64)
    return R.reshape(-1, 1) if R.ndim == 1 else R


def proj_box_simplex(v, lo, hi):
    """``.proj_box_simplex(v, lo, hi)``: Projektion auf den beschraenkten Simplex."""
    va, la, ha = _c1(v), _c1(lo), _c1(hi)
    out = np.empty(va.size)
    _ext.proj_box_simplex(va, la, ha, out)
    return out


def qp_box_simplex(Q, cvec, lo, hi, w0, L, maxit, tol):
    """``.qp_box_simplex``: FISTA mit adaptivem Neustart fuer min 0.5 w'Qw + c'w."""
    Q = np.asarray(Q, dtype=np.float64)
    n = Q.shape[1]
    out = np.empty(n)
    _ext.qp_box_simplex(np.ravel(Q, order="F"), Q.shape[0], n, _c1(cvec), _c1(lo), _c1(hi), _c1(w0), float(L),
                        int(maxit), float(tol), out)
    return out


def opt_weights(R, S, mu, lo, hi, budget, ppy, method, risk_free, risk_aversion, alpha, coarse):
    """Gewichte eines Optimierungsschritts (seit 1.6.7, Kern ``opt_weights``): (w, code, warn 8, info, Text bei Code 4)
    wie R ``C_opt_weights``; ``mu`` (Prozent, nach Spalten) und ``budget`` je ``None`` oder ein Wert je Spalte."""
    R = np.asarray(R, dtype=np.float64)
    S = np.asarray(S, dtype=np.float64)
    T, N = R.shape
    w = np.empty(N)
    warn = np.empty(8)
    # seit 1.6.7 regel 1: max_sharpe ohne Ueberrendite > 0 -> Minimum-Varianz-Portfolio (info Bit 0)
    par = np.array([ppy, method, risk_free, risk_aversion, alpha, 1.0 if coarse else 0.0, 1.0], dtype=np.float64)
    code, info, msg = _ext.opt_weights(np.ravel(R, order="F"), T, N, np.ravel(S, order="F"), None if mu is None else _c1(mu),
                                       _c1(lo), _c1(hi), None if budget is None else _c1(budget), par, w, warn)
    return w, code, warn.astype(np.int64), info, msg


def frontier(R, S, lo, hi, ppy, n, risk_free):
    """Effizienzgrenze (seit 1.6.7, Kern ``frontier``): (W n x N, ret, vol, sharpe, keep, m, avol, nneg, code, Text)
    wie R ``C_frontier``."""
    R = np.asarray(R, dtype=np.float64)
    S = np.asarray(S, dtype=np.float64)
    T, N = R.shape
    n = int(n)
    W = np.empty(n * N)
    ret, vol, sh = np.empty(n), np.empty(n), np.empty(n)
    keep = np.empty(n, dtype=np.int32)
    m, av = np.empty(N), np.empty(N)
    nneg, code, msg = _ext.frontier(np.ravel(R, order="F"), T, N, np.ravel(S, order="F"), _c1(lo), _c1(hi),
                                    np.array([ppy, n, risk_free], dtype=np.float64), W, ret, vol, sh, keep, m, av)
    return W.reshape((n, N), order="F"), ret, vol, sh, keep.astype(bool), m, av, nneg, code, msg


def min_cvar_core(R, alpha, lo, hi, w0, zeta0, scales, maxit):
    """``.min_cvar_core``: minimaler CVaR (geglaettet, FISTA mit Schrittweitensuche)."""
    R = _mat(R)
    T, N = R.shape
    out = np.empty(N + 1)                     # seit 1.6.5: N Gewichte + Grenzmerker
    _ext.min_cvar_core(np.ravel(R, order="F"), T, N, float(alpha), _c1(lo), _c1(hi), _c1(w0), float(zeta0),
                       _c1(scales), int(maxit), out)
    return out


def min_cdar_core(R, alpha, lo, hi, iters):
    """``.min_cdar_core``: minimaler CDaR (projizierter Subgradient, bestes Iterat)."""
    R = _mat(R)
    T, N = R.shape
    out = np.empty(N)
    _ext.min_cdar_core(np.ravel(R, order="F"), T, N, float(alpha), _c1(lo), _c1(hi), int(iters), out)
    return out


# ── Portfolio-Schätzer (seit 1.6.7, core/slc_pf.cpp) ─────────────────────────

def pf_cov(R, type_code, scale=1.0):
    """``sl_pf_cov``: Kovarianzschätzer (1 sample … 6 gerber_a1) als ndarray N x N mal ``scale``;
    -> (S, code, Warnstellen, Text bei code 4)."""
    R = _mat(R)
    T, N = R.shape
    S = np.empty((N, N), order="F")
    code, warn, msg = _ext.slc_pf_cov(np.ravel(R, order="F"), T, N, int(type_code), float(scale), S.reshape(-1, order="F"))
    return S, code, warn, msg


def pf_risk_parity(S, b):
    """``sl_pf_risk_parity``: Risikoparität -> (w, code, sqrt-Warnung, Zahl der log-Warnungen, Text bei code 4)."""
    S = np.asarray(S, dtype=np.float64)
    bv = _c1(b)
    w = np.empty(bv.size)
    code, nsq, nlog, msg = _ext.slc_pf_risk_parity(np.ravel(S, order="F"), bv, w)
    return w, code, nsq, nlog, msg


def pf_hrp(S):
    """``sl_pf_hrp``: Hierarchical Risk Parity -> (w, cov2cor-Warnung, code)."""
    S = np.asarray(S, dtype=np.float64)
    w = np.empty(S.shape[1])
    nw, code = _ext.slc_pf_hrp(np.ravel(S, order="F"), w)
    return w, nw, code


def pf_cpcv_masks(grp, combo, purge, embargo):
    """``sl_pf_cpcv_masks``: (test, train) als bool-Felder einer Aufteilung von ``portfolio_cpcv``."""
    g = np.ascontiguousarray(grp, dtype=np.int32)
    test = np.empty(g.size, dtype=np.bool_)
    train = np.empty(g.size, dtype=np.bool_)
    _ext.slc_pf_cpcv_masks(g, np.ascontiguousarray(combo, dtype=np.int32), int(purge), int(embargo), test, train)
    return test, train
