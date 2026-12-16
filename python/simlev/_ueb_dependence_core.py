"""Python-Hüllen gemeinsamer Rechenkerne (über ``simlev._ext``), Teilmodul.

Diese Datei enthält:
  pbo_cscv()
  wf_windows()
  wf_series()
  _f64()
  sharpe_delta()
  sharpe_boot()
  reality_check()
Hüllen im Modul simlev._ext: src/_ext_ueb.cpp (pbo_cscv, reality_check, sharpe_boot, sharpe_delta, wf_series,
  wf_windows).
"""
from __future__ import annotations

import numpy as np

from . import _ext

__all__ = ["pbo_cscv", "sharpe_delta", "sharpe_boot", "reality_check", "wf_windows", "wf_series"]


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
    """Fenster von ``overfit_walk_forward()`` (seit 1.7.0; core/slk_por_research.h ``wf_windows``): R n x N, ``day`` n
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
    """Reihen und Zusammenfassung von ``overfit_walk_forward()`` (seit 1.7.0; ``wf_series``): ``(trow (1-basiert),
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


# ── seit 1.7.0: sharpe_test, overfit_reality_check, Bootstrap von tail_regression (core/slk_por_research.h) ──
def _f64(x):
    return np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())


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


def reality_check(R, b, block, B, stream):
    """overfit_reality_check aus ``stream``: ``(fbar, out 6 = p_rc, p_spa, p_spa_lower, p_spa_upper, best, block)``."""
    R = np.asarray(R, dtype=np.float64)
    T, K = R.shape
    fbar, out = np.empty(K), np.empty(6)
    _with_state(stream, _ext.reality_check, np.ravel(R, order="F"), T, K, _f64(b), _f64([block, B]), fbar, out)
    return fbar, out


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_dependence_core import _with_state  # noqa: E402
