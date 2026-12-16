"""Prüfzugang POR: Funktionen, die nur die Tests rufen (aus _por_optimize, _por_optimize_core, _por_tactical, _por_util)."""

import numpy as np
import pandas as pd

from . import _ext
from . import _ext as _cext
from . import _irn_warnung as _sw
from . import _por_optimize_core as _core
from ._ipr_pruefen import quiet_fp
from ._pz_kon import _pow1m1
from ._por_optimize import _COVS
from ._por_optimize import _NAN
from ._por_optimize import _hrp_meld
from ._por_optimize import _opt_cov_m
from ._por_optimize import _q_meldung
from ._por_optimize import _rp_meld
from ._por_tactical import _colmeans
from ._por_tactical import _hold_rows_m
from ._ipr_pruefen import _match_arg
from ._r.rnum import _c64 as _c1

__all__ = [
    "_col_means", "_opt_cov", "_qp_simplex", "_risk_parity", "_hrp", "_cdar_hist", "_cvar_hist", "proj_box_simplex",
    "_hold_rows", "_x39", "_cagr_q", "_pow1m", "_geo_ret", "_geo_ann", "_log1mr2"
]


def _col_means(R):
    return _colmeans(np.asarray(R, dtype=np.float64))


def _opt_cov(R, type="sample"):  # noqa: A002
    """``.opt_cov``: Kovarianzschätzer (``sample``, ``ledoit_wolf``, ``ewma``, ``denoise``, ``gerber``, ``gerber_a1``)."""
    type = _match_arg(type, _COVS)  # noqa: A001
    cn = [str(c) for c in R.columns] if isinstance(R, pd.DataFrame) else None
    S = _opt_cov_m(R.to_numpy(dtype=np.float64) if isinstance(R, pd.DataFrame) else R, type)
    return pd.DataFrame(S, index=cn, columns=cn) if cn is not None else S


# ═══════════════════════════════════════════════════════════════════════════
# Löser
# ═══════════════════════════════════════════════════════════════════════════

def _qp_simplex(Q, cvec, lo, hi, w0=None, maxit=20000, tol=1e-12):
    """``.qp_simplex``: min 0.5 w'Qw + c'w auf dem beschränkten Simplex; seit 1.6.6 mit L = NaN:
    Goldfarb-Idnani im Kern, nur bei nicht positiv definitem Q FISTA wie bisher (L im Kern bestimmt). Seit 1.7.0 ohne
    Aufrufer im Paket (bleibt für den Katalog)."""
    Q = np.asarray(Q, dtype=np.float64)
    N = Q.shape[1]
    w0 = np.repeat(1 / N, N) if w0 is None else w0
    return _core.qp_box_simplex(Q, cvec, lo, hi, w0, _NAN, int(maxit), tol)


def _risk_parity(S, b):
    """``.risk_parity``: Risikobudgets (Spinu 2013, gedämpftes Newton); seit 1.7.0 im Kern (``sl_pf_risk_parity``)."""
    names = [str(c) for c in S.columns] if isinstance(S, pd.DataFrame) else None
    w, code, nsq, nlog, msg = _core.pf_risk_parity(np.asarray(S, dtype=np.float64), np.asarray(b, dtype=np.float64).ravel())
    _rp_meld(nsq, nlog, code, msg)
    return pd.Series(w, index=names) if names is not None else w


def _hrp(S):
    """``.hrp``: Hierarchical Risk Parity (Lopez de Prado 2016); seit 1.7.0 im Kern (``sl_pf_hrp``)."""
    S = np.asarray(S, dtype=np.float64)
    if S.shape[1] == 1:
        return np.array([1.0])
    w, nw, code = _core.pf_hrp(S)
    _hrp_meld(nw, code)
    return w


def _cdar_hist(r, alpha):
    """``.cdar_hist``: CDaR der kumulierten, nicht aufgezinsten Rendite (seit 1.7.0 im Kern, por_cdar_hist)."""
    o = np.empty(2)
    _cext.por_cdar_hist(np.ascontiguousarray(np.asarray(r, dtype=np.float64).ravel()), float(alpha), o)
    _q_meldung(o[1])
    return float(o[0])


def _cvar_hist(r, alpha):
    """``.cvar_hist``: historischer CVaR (Verlust positiv; seit 1.7.0 im Kern, por_cvar_hist)."""
    o = np.empty(2)
    _cext.por_cvar_hist(np.ascontiguousarray(np.asarray(r, dtype=np.float64).ravel()), float(alpha), o)
    _q_meldung(o[1])
    return float(o[0])


def proj_box_simplex(v, lo, hi):
    """``.proj_box_simplex(v, lo, hi)``: Projektion auf den beschraenkten Simplex."""
    va, la, ha = _c1(v), _c1(lo), _c1(hi)
    out = np.empty(va.size)
    _ext.proj_box_simplex(va, la, ha, out)
    return out


def _hold_rows(n, rows, M):
    """``.hold_rows``: Werte an Entscheidungszeilen (1-basiert) bis zur nächsten halten."""
    if isinstance(M, pd.DataFrame):
        return pd.DataFrame(_hold_rows_m(int(n), rows, M.to_numpy(dtype=np.float64)), columns=M.columns)
    return _hold_rows_m(int(n), rows, np.asarray(M, dtype=np.float64))


# Genauere Renditeformeln (seit 1.6.2; gleicher Ausdruck wie .cagr_q, .pow1m, .geo_ret, .geo_ann, .log1mr2
# in r/R/sim_utils.R und im Kern): außerhalb der Bereiche, in denen die genaue Fassung dasselbe bedeutet, die bisherige Formel.
# Seit 1.7.0 rechnet der Kern (core/slc_gnu_num.h, Rechenarten gnu_pow1m bis gnu_near_eq, je Formel eine Bindung) alle; die geometrische TER der
# Rückrechnung elementweise in sl_backcast_prep.
def _x39(a, b=()):
    """Feld x = (a, b) der Formeln und die Längen von a und b."""
    av = np.atleast_1d(np.asarray(a, dtype=np.float64)).ravel()
    bv = np.atleast_1d(np.asarray(b, dtype=np.float64)).ravel()
    return np.ascontiguousarray(np.concatenate([av, bv])), float(av.size), float(bv.size)


def _cagr_q(q, yrs):
    """``q^(1/yrs) - 1`` als ``expm1(log(q) / yrs)`` (q >= 0, yrs endlich und != 0)."""
    out = np.empty(1)
    _cext.gnu_cagr_q(np.array([q, yrs], dtype=np.float64), 1.0, 1.0, 0.0, out)
    return float(out[0])


def _pow1m(x, e):
    """``(1 + x)^e - 1`` als ``expm1(log1p(x) * e)`` (x >= -1, e endlich und != 0)."""
    return _pow1m1(x, e)


def _geo_ret(x):
    """``prod(1 + x) - 1`` als ``expm1(sum(log1p(x)))`` (kein NA, alle x >= -1)."""
    xv, na, nb = _x39(x)
    out = np.empty(1)
    _cext.gnu_geo_ret(xv, na, nb, 0.0, out)
    return float(out[0])


def _geo_ann(x, yrs):
    """``prod(1 + x)^(1/yrs) - 1`` als ``expm1(sum(log1p(x)) / yrs)`` (wie ``_geo_ret`` und ``_cagr_q``)."""
    xv, na, nb = _x39(x)
    out = np.empty(1)
    _cext.gnu_geo_ann(xv, na, nb, float(yrs), out)
    return float(out[0])


def _log1mr2(r):
    """``log(1 - r^2)``: ``log1p(-r^2)`` für r^2 < 1/2, sonst ``log((1 - r)(1 + r))`` (höchstens 1,4 ulp)."""
    xv, na, nb = _x39(r)
    o = np.empty(2)
    _cext.gnu_log1mr2(xv, na, nb, 0.0, o)
    if o[1] > 0:
        _sw.warn("NaNs produced", UserWarning, stacklevel=2)   # wie R's log
    return float(o[0])


quiet_fp(globals(), [
    "_col_means", "_opt_cov", "_qp_simplex", "_risk_parity", "_hrp", "_cdar_hist", "_cvar_hist", "_hold_rows"
])
