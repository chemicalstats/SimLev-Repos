"""Kerne für Kendalls Tau, Quantilsregression und HMM (Python-Hüllen).

Rufen aus ``core/research_core_impl.h`` (über ``simlev._ext``) ``.kendall_tau_core``, ``.quantile_reg_core``,
``.hmm_em_core``, ``.goal_dp``, ``.pbo_cscv`` und seit 1.6.7 die Bootstrap-Schleifen von ``sharpe_test``,
``overfit_reality_check`` und ``tail_regression`` sowie Fenster und Reihen von ``overfit_walk_forward`` mit denselben Quellen wie R und Julia auf (``.hmm_forward_backward``
ohne Aufrufer im Paket entfällt seit 1.6.4). Seit 1.0.0 entfallen die bitgleichen Python-Ports als Rückfall
(``SIMLEV_NO_EXT=1``, samt der Nachbildung von libstdc++ ``std::sort``) und der Port des DCC-Filters (``.dcc_filter``,
``chol_small``); den DCC-Filter rechnet die C-Bibliothek slc (:func:`simlev._lib.dcc_filter`).
"""
from __future__ import annotations

import numpy as np

from . import _ext

__all__ = ["kendall_tau_core", "quantile_reg_core", "hmm_em", "goal_dp", "pbo_cscv", "QuantileRegError", "sharpe_delta",
           "sharpe_boot", "reality_check", "tail_reg_boot", "goal_forward", "wf_windows", "wf_series",
           "tail_covar_boot"]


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


def hmm_em(X, k, mu, S, A, n_iter, tol, ridge):
    """Baum-Welch-EM aus einem Startwert (R: ``.hmm_em_core``, seit 1.5.0): ``None`` bei Fehler, sonst dict
    ``mu``, ``S`` (Liste k Matrizen), ``A``, ``p0``, ``ll``, ``filtered``, ``smoothed``, ``lB``, ``iter``, seit 1.6.7
    ``abbruch`` (1 = die Schleife endete an der Abbruchschranke)."""
    X = np.asarray(X, dtype=np.float64)
    Tn, d = X.shape
    k = int(k)
    f64 = lambda a: np.ascontiguousarray(np.ravel(np.asarray(a, dtype=np.float64), order="F"))  # noqa: E731
    mu_b = f64(np.asarray(mu, dtype=np.float64).reshape(k, d))
    S_b = np.ascontiguousarray(np.concatenate([f64(np.asarray(s, dtype=np.float64).reshape(d, d)) for s in S]))
    A_b = f64(np.asarray(A, dtype=np.float64).reshape(k, k))
    p0 = np.empty(k)
    out = [np.empty(Tn * k) for _ in range(3)]
    st, ll, it, ab = _ext.hmm_em(f64(X), Tn, d, k, mu_b, S_b, A_b, p0, int(n_iter), float(tol), f64(ridge), *out)
    if st:
        return None
    mat = lambda b, nr, nc: np.ascontiguousarray(b.reshape(nc, nr).T)  # noqa: E731
    return {"mu": mat(mu_b, k, d), "S": [mat(S_b[j * d * d:(j + 1) * d * d], d, d) for j in range(k)],
            "A": mat(A_b, k, k), "p0": p0, "ll": ll, "filtered": mat(out[0], Tn, k), "smoothed": mat(out[1], Tn, k),
            "lB": mat(out[2], Tn, k), "iter": it, "abbruch": ab}


def goal_dp(R, grid, cf, goal, wmin, wmax, start_value, tie_score):
    """Rückwärtsrekursion von ``planning_goal()`` (R: ``.goal_dp``, seit 1.5.0): dict ``static``, ``policy``
    (horizon x ng, ganzzahlig), ``value`` (ng x (horizon + 1)), ``p_dp``, ``collapsed`` (Zahl der approx-Aufrufe
    mit zusammengefassten gleichen log(grid)-Werten)."""
    R = np.asarray(R, dtype=np.float64)
    S, K = R.shape
    grid = np.ascontiguousarray(np.asarray(grid, dtype=np.float64).ravel())
    cf = np.ascontiguousarray(np.asarray(cf, dtype=np.float64).ravel())
    ng, h = grid.size, cf.size
    stat = np.empty(K)
    pol = np.empty(h * ng, dtype=np.int32)
    val = np.empty(ng * (h + 1))
    nc, p_dp = _ext.goal_dp(np.ascontiguousarray(np.ravel(R, order="F")), S, K, grid, cf, float(goal), float(wmin),
                            float(wmax), float(start_value),
                            np.ascontiguousarray(np.asarray(tie_score, dtype=np.float64).ravel()), stat, pol, val)
    return {"static": stat, "policy": pol.reshape(ng, h).T.astype(np.int64), "value": val.reshape(h + 1, ng).T.copy(),
            "p_dp": p_dp, "collapsed": nc}


def pbo_cscv(Bs, Ts, combos, half, metric, S, N):
    """Aufteilungen der CSCV von ``overfit_pbo()`` (R: ``.pbo_cscv``, seit 1.5.0): ``(lambda, is_best, oos_best,
    oos_median)``. ``Bs``: fünf Blocksummen S x N, ``Ts``: deren Spaltensummen, ``combos``: C x S/2 (1-basiert)."""
    Bv = np.ascontiguousarray(np.concatenate([np.ravel(np.asarray(B, dtype=np.float64), order="F") for B in Bs]))
    Tv = np.ascontiguousarray(np.concatenate([np.asarray(t, dtype=np.float64).ravel() for t in Ts]))
    cb = np.ascontiguousarray(np.asarray(combos, dtype=np.int32).ravel())     # je Aufteilung S/2 Blöcke
    C = cb.size // (int(S) // 2)
    out = [np.empty(C) for _ in range(4)]
    _ext.pbo_cscv(Bv, Tv, cb, float(half), ["sharpe", "sortino", "geometric", "mean"].index(metric), int(S), int(N),
                  *out)
    return tuple(out)


def wf_windows(R, day, cols, nb_ptr, nb_idx, par):
    """Fenster von ``overfit_walk_forward()`` (seit 1.6.7; core/research_core_impl.h ``wf_windows``): R n x N, ``day`` n
    Tage, ``cols`` Zeilen in ``x$results`` (1-basiert), Nachbarn als CSR (``nb_ptr`` 0-basiert, ``nb_idx`` 1-basiert) oder
    None, ``par`` 10 wie R. ``(rows nw x 3 (1-basiert), sel (1-basiert), val nw x 8, n_flat, n_val, tl, code, wo)``."""
    R = np.asarray(R, dtype=np.float64)
    n, N = R.shape
    Rv = np.ascontiguousarray(R.ravel(order="F"))
    dv = np.ascontiguousarray(day, dtype=np.float64)
    cv = np.ascontiguousarray(cols, dtype=np.int32)
    pp = None if nb_ptr is None else np.ascontiguousarray(nb_ptr, dtype=np.float64)
    ip = None if nb_idx is None else np.ascontiguousarray(nb_idx, dtype=np.int32)
    pv = np.ascontiguousarray(par, dtype=np.float64)
    cap = _ext.wf_windows(Rv, n, N, dv, cv, pp, ip, pv, None, None, None, None)[0]
    rows = np.zeros(3 * cap, dtype=np.int32)
    sel = np.zeros(cap, dtype=np.int32)
    val = np.zeros(8 * cap)
    tl = np.zeros(N, dtype=np.int32)
    nw, nf, nv, code, wo = (0, 0, 0, 0, 0) if cap == 0 else _ext.wf_windows(Rv, n, N, dv, cv, pp, ip, pv, rows, sel, val, tl)
    return (rows.reshape(3, cap).T[:nw], sel[:nw], val.reshape(8, cap).T[:nw], nf, nv, tl, code, wo)


def wf_series(R, day, rows, sel, val):
    """Reihen und Zusammenfassung von ``overfit_walk_forward()`` (seit 1.6.7; ``wf_series``): ``(trow (1-basiert),
    series m x 3, hind (1-basiert), cagr 3, yrs, smry 5)``."""
    R = np.asarray(R, dtype=np.float64)
    n, N = R.shape
    tr = np.zeros(n, dtype=np.int32)
    se = np.zeros(3 * n)
    out = np.zeros(10)
    m = _ext.wf_series(np.ascontiguousarray(R.ravel(order="F")), n, N, np.ascontiguousarray(day, dtype=np.float64),
                       np.ascontiguousarray(np.asarray(rows, dtype=np.int32).T.ravel()), np.ascontiguousarray(sel, dtype=np.int32),
                       np.ascontiguousarray(np.asarray(val, dtype=np.float64).T.ravel()), tr, se, out)
    return tr[:m], se[:3 * m].reshape(3, m).T, int(out[0]), out[1:4], float(out[4]), out[5:10]


def wrapper_nav_core(G, day, yr, fee, pf, S, d0):
    """Tagesschleife des NAV von ``wrapper_nav()`` (R: ``.wrapper_nav_core``, seit 1.5.1; core/wrapper_core_impl.h):
    ``(bad, nav, gross, fee, perf_fee, perf_paid, hwm)``, ``bad`` -1 oder der erste Tag (0-basiert) ohne Anteilswert."""
    G = np.ascontiguousarray(G, dtype=np.float64)
    n = G.size
    out = [np.zeros(n) for _ in range(6)]
    bad = _ext.wrapper_nav_core(G, np.ascontiguousarray(day, dtype=np.float64), np.ascontiguousarray(yr, dtype=np.int32),
                                float(fee), float(pf), float(S), float(d0), *out)
    return (int(bad),) + tuple(out)



# ── seit 1.6.7: sharpe_test, overfit_reality_check, Bootstrap von tail_regression (core/research_core_impl.h) ──
def _f64(x):
    return np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())


def _with_state(stream, fn, *args):
    from . import _lib    # _lib lädt Module mit diesen Hüllen (Zirkelimport), daher im Aufruf
    _lib._with_state(stream, fn, *args)


def sharpe_delta(ra, rb, day, par):
    """sharpe_test bis vor die Ziehungen: ``(out 9, aux 4, info 4 = block, fertig, code, flags)`` (wie R ``C_sharpe_delta``)."""
    out, aux, info = np.empty(9), np.empty(4), np.empty(4)
    _ext.sharpe_delta(_f64(ra), _f64(rb), _f64(day), _f64(par), out, aux, info)
    return out, aux, info


def sharpe_boot(ra, rb, par, stream):
    """Wiederholungen von sharpe_test aus ``stream``: 10 Werte (9 Ergebnisse, Zahl der Stichproben ohne Schwankung)."""
    out = np.empty(10)
    _with_state(stream, _ext.sharpe_boot, _f64(ra), _f64(rb), _f64(par), out)
    return out


def goal_forward(R, grid, cf, policy, start_value, goal, wmin, n_sim, p_dp, stream):
    """Vorwärtssimulation von ``planning_goal()`` aus ``stream`` (seit 1.6.7; R ``C_goal_forward``): ``(terminal,
    choice (horizon x n_sim, int32), success (int32 0/1), kz = (p_sim, se, tol), warn)``."""
    R = np.asarray(R, dtype=np.float64)
    S, K = R.shape
    grid, cf = _f64(grid), _f64(cf)
    h, n = cf.size, int(n_sim)
    pol = np.ascontiguousarray(np.ravel(np.asarray(policy), order="F").astype(np.int32))
    terminal, choice, success, kz = np.empty(n), np.empty(h * n, dtype=np.int32), np.empty(n, dtype=np.int32), np.empty(3)
    res = []
    _with_state(stream, lambda st, *a: res.append(_ext.goal_forward(st, *a)), np.ravel(R, order="F"), S, K, grid, cf,
                pol, _f64([start_value, goal, wmin, n, p_dp]), terminal, choice, success, kz)
    return terminal, choice.reshape((h, n), order="F"), success, kz, bool(res[0])


def reality_check(R, b, block, B, stream):
    """overfit_reality_check aus ``stream``: ``(fbar, out 6 = p_rc, p_spa, p_spa_lower, p_spa_upper, best, block)``."""
    R = np.asarray(R, dtype=np.float64)
    T, K = R.shape
    fbar, out = np.empty(K), np.empty(6)
    _with_state(stream, _ext.reality_check, np.ravel(R, order="F"), T, K, _f64(b), _f64([block, B]), fbar, out)
    return fbar, out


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
    """Bootstrap von tail_covar aus ``stream`` (seit 1.6.7): Matrix 7 x na (sd, 5-, 95-%-Quantil von beta und
    delta_covar, Zahl der Ausfälle)."""
    Xa = np.asarray(Xa, dtype=np.float64)
    n, na = Xa.shape
    M = np.zeros((n, 0)) if M is None else np.asarray(M, dtype=np.float64)
    out = np.empty(7 * Xa.shape[1])
    _with_state(stream, _ext.tail_covar_boot, _f64(ys), np.ravel(Xa, order="F"), n, na, np.ravel(M, order="F"), M.shape[1],
                _f64([q, block, B]), out)
    return out.reshape((7, na), order="F")
