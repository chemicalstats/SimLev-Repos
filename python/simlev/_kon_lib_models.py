"""Hüllen der Modelle der C-Bibliothek slc (SimLev core), Teilmodul.

Diese Datei enthält: _ivec(), _bc_prob(), backcast_obj(), backcast_fit(), backcast_fitn(), backcast_grid(),
  backcast_fit1(), backcast_diag(), backcast_prep(), backcast_mr(), backcast_lag(), backcast_window(),
  backcast_regpairs(), backcast_fitset(), backcast_k0(), backcast_resid(), backcast_chain().
Hüllen im Modul simlev._ext: src/_ext_kon.cpp (slc_backcast_chain, slc_backcast_diag, slc_backcast_fit,
  slc_backcast_fit1, slc_backcast_fitset, slc_backcast_grid, slc_backcast_k0, slc_backcast_lag, slc_backcast_mr,
  slc_backcast_obj, slc_backcast_prep, slc_backcast_regpairs, slc_backcast_resid, slc_backcast_window); Rechnung
  in slc_kon_backcast.cpp, slc_models.h (src/core/, Kopien von core/).
"""
from __future__ import annotations


import numpy as np

from . import _ext
from ._kon_lib_linalg import _vec  # gleiche Hilfen (seit 1.6.1 nur dort)

__all__ = [
    "backcast_obj", "backcast_fit", "backcast_fitn", "backcast_grid",
    "backcast_fit1", "backcast_diag", "backcast_prep", "backcast_mr", "backcast_lag",
    "backcast_window", "backcast_regpairs", "backcast_fitset", "backcast_k0", "backcast_chain", "backcast_resid"
]


def _ivec(x):
    if hasattr(x, "to_numpy"):
        x = x.to_numpy()
    return np.ascontiguousarray(np.asarray(x).reshape(-1).astype(np.int32))


# ── Backcast ────────────────────────────────────────────────────────────

def _bc_prob(prob):
    """prob = (x oder None, c1, c2 oder None, lev, sp, dr, pos (1-basiert), logp, (objective, loss, horizon), hw)."""
    x, c1, c2, lev, sp, dr, pos, logp, opt, hw = prob
    return ((None if x is None else _vec(x)), _vec(c1), (None if c2 is None else _vec(c2)), float(lev), _vec(sp), _vec(dr),
            _ivec(pos), _vec(logp), int(opt[0]), int(opt[1]), int(opt[2]), float(hw))


def backcast_obj(prob, par, fit, grad=False):
    """Zielfunktion von backcast_fit in C (``.sl_backcast_obj``); dict(value, gradient)."""
    f, g = _ext.slc_backcast_obj(*_bc_prob(prob), _vec(par), _ivec(fit), bool(grad))
    return {"value": f, "gradient": (np.array(g, dtype=np.float64) if grad else None)}


def backcast_fit(prob, par0, fit, lower, upper):
    """Fit mehrerer Parameter von backcast_fit ganz in C (``.sl_backcast_fit``); dict(par, value, convergence)."""
    p, v, code, _ = _ext.slc_backcast_fit(*_bc_prob(prob), _vec(par0), _ivec(fit), _vec(lower), _vec(upper))
    return {"par": np.array(p, dtype=np.float64), "value": v, "convergence": code}


# seit 1.7.0: Rechenteile von backcast_fit und backcast im Kern (core/slc_kon_backcast.cpp), eine Zielfunktion für alle
# Suchwege; Positionen 1-basiert wie R

def backcast_fitn(prob, par0, fit, lower, upper):
    """Wie :func:`backcast_fit`, dazu ``rand`` (Bit k: Parameter k am Rand)."""
    p, v, code, rand = _ext.slc_backcast_fit(*_bc_prob(prob), _vec(par0), _ivec(fit), _vec(lower), _vec(upper))
    return {"par": np.array(p, dtype=np.float64), "value": v, "convergence": code, "rand": rand}


def backcast_grid(prob, par0, which, grid, metrics):
    """Gitter (``.sl_backcast_grid``); dict(vals, best (1-basiert), value, metrics (6 Indizes oder None), rand)."""
    g = _vec(grid)
    vals = np.empty(g.size)
    best, vmin, mb, rand = _ext.slc_backcast_grid(*_bc_prob(prob), _vec(par0), int(which), g, bool(metrics), vals)
    return {"vals": vals, "best": best, "value": vmin, "metrics": mb, "rand": bool(rand)}


def backcast_fit1(prob, par0, which, lower, upper, tol):
    t, v, nbad, rand = _ext.slc_backcast_fit1(*_bc_prob(prob), _vec(par0), int(which), float(lower), float(upper), float(tol))
    return {"par": t, "value": v, "nbad": nbad, "rand": bool(rand)}


def backcast_diag(r, pos, logp, day):
    """Diagnosen (``.sl_backcast_diag``); dict(out (9), rel, flags)."""
    ps = _ivec(pos)
    out = np.empty(9); rel = np.empty(ps.size)
    fl = _ext.slc_backcast_diag(_vec(r), ps, _vec(logp), _vec(day), out, rel)
    return {"out": out, "rel": rel, "flags": fl}


def backcast_prep(idx, day, ter, rate, leverage, geometric, ter_basis, rate_basis, lag):
    """Rechenteil von ``.bc_prepare``; dict(x, dd, ter_cost, fin, sp_unit, dr_unit)."""
    i = _vec(idx)
    o = [np.empty(i.size) for _ in range(6)]
    _ext.slc_backcast_prep(i, _vec(day), _vec(ter), _vec(rate), float(leverage), bool(geometric), float(ter_basis),
                           float(rate_basis), int(lag), *o)
    return dict(zip(("x", "dd", "ter_cost", "fin", "sp_unit", "dr_unit"), o))


def backcast_mr(modell, x, c1, c2, leverage, ab, sp, dr, par):
    """Modellrenditen (``.sl_backcast_mr``; modell 0 Struktur, 1 linear, 2 Basis c1)."""
    s = _vec(sp)
    out = np.empty(s.size)
    _ext.slc_backcast_mr(int(modell), None if x is None else _vec(x), None if c1 is None else _vec(c1),
                         None if c2 is None else _vec(c2), float(leverage), None if ab is None else _vec(ab), s, _vec(dr),
                         _vec(par), out)
    return out


def backcast_lag(x, prod, leverage):
    cors = np.empty(5)
    sd0, lag, code = _ext.slc_backcast_lag(_vec(x), _vec(prod), float(leverage), cors)
    return {"cors": cors, "sd0": sd0, "lag": lag, "code": code}


def backcast_window(prod, idx, day, start, end, lo=0, hi=0):
    """Fit-Fenster (``.sl_backcast_window``); dict(w0, w1 (1-basiert), pos (relativ, 1-basiert), logp, code)."""
    p = _vec(prod)
    ps = np.empty(p.size, dtype=np.int32); lp = np.empty(p.size)
    w0, w1, no, code = _ext.slc_backcast_window(p, _vec(idx), _vec(day), float(start), float(end), int(lo), int(hi), ps, lp)
    return {"w0": w0, "w1": w1, "pos": ps[:no].copy(), "logp": lp[:no].copy(), "code": code}


def backcast_regpairs(prod, x, dd, pos, lo):
    """Regressionspaare (``.sl_backcast_regpairs``); (y, x, dd), seit 1.7.0 mit den Kalendertagen dd."""
    ps = _ivec(pos)
    y = np.empty(ps.size); xx = np.empty(ps.size); dz = np.empty(ps.size)
    k = _ext.slc_backcast_regpairs(_vec(prod), _vec(x), _vec(dd), ps, int(lo), y, xx, dz)
    return y[:k].copy(), xx[:k].copy(), dz[:k].copy()


def backcast_fitset(modell, leverage, fit):
    return _ext.slc_backcast_fitset(int(modell), float(leverage), _ivec(fit))


def backcast_k0(prod, day, modus, sday):
    return _ext.slc_backcast_k0(_vec(prod), _vec(day), int(modus), float(sday))


def backcast_resid(prod, r_mod, lo, hi, k0, draws=None):
    """Reststreuung (``.sl_backcast_resid``, seit 1.7.0); dict(pool_n, back_n, out)."""
    p = _vec(prod)
    out = None if draws is None else np.empty(p.size)
    dr = None if draws is None else np.ascontiguousarray(np.asarray(draws, dtype=np.int32))
    np_, nb = _ext.slc_backcast_resid(p, _vec(r_mod), int(lo), int(hi), int(k0), dr, out)
    return {"pool_n": np_, "back_n": nb, "out": out}


def backcast_chain(prod, idx, r_mod, k0, fill, rebase, handel=None, resid=None):
    """Verkettung (``.sl_backcast_chain``); dict(value, ret, model, source (0/1/2), last_obs, f0). Seit 1.7.0 mit
    handel (alle Zeilen, 0/1): prod, idx, r_mod und k0 auf den Handelszeilen, Ausgaben auf allen Zeilen."""
    p = _vec(prod)
    hd = None if handel is None else np.ascontiguousarray(np.asarray(handel, dtype=np.int32))
    n = p.size if hd is None else hd.size
    v, rt, md = np.empty(n), np.empty(n), np.empty(n)
    src = np.empty(n, dtype=np.int32)
    last, f0 = _ext.slc_backcast_chain(p, _vec(idx), _vec(r_mod), hd, None if resid is None else _vec(resid), int(k0),
                                       int(fill), float(rebase), v, rt, md, src)
    return {"value": v, "ret": rt, "model": md, "source": src, "last_obs": last, "f0": f0}
