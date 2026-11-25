"""Hüllen der Modelle der C-Bibliothek slc (SimLev core): GARCH/GJR(1,1), GPD,
DCC(1,1), MS-GARCH und univariates HMM, Bootstrap-Kerne.

Gegenstück zu ``r/R/slc_models.R`` (R) und ``julia/src/slib_models.jl`` (Julia). Die Rechnung
steht in ``src/core/slc_{garch,gpd,dcc,msgarch,boot}.cpp`` (Kopien von ``core/``), die Hülle in
``src/_ext_slc_models.cpp`` (Modul ``simlev._ext``). Fehlertexte und Warnungen kommen aus dem Kern
(Fehler: ``ValueError``; Warnung: ``warnings.warn``). Erreichbar über ``simlev._lib``.

Seit 1.0.0/b rufen die Ports diese Hüllen an denselben Stellen wie R. Die Hüllen liefern
dieselben Strukturen wie die bisherigen Wege (``fit_garch11`` wie ``_fit_garch11``,
``ms_garch_fit`` wie ``_ms_garch_fit``, ``boot_*`` wie die bis 0.10.0 vorhandenen Kerne in ``_bootstrap_core``), gezogen
wird aus einem :class:`simlev._lib.Stream` bzw. dem globalen Zustand.
"""
from __future__ import annotations

import math
import warnings
from . import _warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.6.7)

import numpy as np

from . import _ext
from ._lib_linalg import _fmat, _mat, _vec  # gleiche Hilfen (seit 1.6.1 nur dort)

__all__ = ["garch11_filter", "garch11_nll", "garch11_grad", "garch11_fit", "fit_garch11", "gpd_nll", "gpd_pwm", "gpd_fit",
           "dcc_filter", "dcc_fit", "backcast_obj", "backcast_fit", "backcast_fitn", "backcast_err", "backcast_loss",
           "backcast_grid", "backcast_fit1", "backcast_metric_table", "backcast_diag", "backcast_prep", "backcast_mr",
           "backcast_lag", "backcast_window", "backcast_regpairs", "backcast_fitset", "backcast_k0", "backcast_chain", "backcast_resid", "ms_garch_filter", "ms_garch_nll", "ms_garch_grad", "ms_garch_starts", "ms_garch_fitstarts",
           "ms_garch_fit", "hmm_em_univ", "hmm_viterbi", "boot_idx_iid", "boot_idx_block", "boot_idx_stationary",
           "boot_idx_regime", "boot_idx_tails", "boot_wild", "boot_reset", "boot_evt", "boot_garch",
           "boot_ms_garch", "rolling_vol", "rolling_vol_days", "msgarch_stat", "assign_regimes", "estimate_trans_mat"]

_GARCH_METHODS = ("konstant", "ml", "momente", "konstant")   # seit 1.6.7 Code 3: Randlösung


def _ivec(x):
    if hasattr(x, "to_numpy"):
        x = x.to_numpy()
    return np.ascontiguousarray(np.asarray(x).reshape(-1).astype(np.int32))


# ── GARCH(1,1) / GJR-GARCH(1,1) ──────────────────────────────────────────────

def garch11_filter(eps, omega, alpha, beta, gamma, s2_init):
    """Filter wie der frühere ``.garch_filter``: s2[0] = s2_init, Untergrenze 1e-14."""
    e = _vec(eps)
    out = np.empty(e.size)
    _ext.slc_garch11_filter(e, out, float(omega), float(alpha), float(beta), float(gamma), float(s2_init))
    return out


def garch11_nll(e, par, gjr=False, s2_init=None):
    """NLL an par = (mu, omega, alpha, beta[, gamma]); s2_init None: Stichprobenvarianz."""
    p = np.zeros(5)
    pv = _vec(par)
    if pv.size not in (4, 5):                   # seit 1.6.4 wie R
        raise ValueError("garch11_nll: par muss 4 oder 5 Werte haben (mu, omega, alpha, beta[, gamma]).")
    p[:pv.size] = pv
    return _ext.slc_garch11_nll(_vec(e), p, bool(gjr), math.nan if s2_init is None else float(s2_init))


def garch11_grad(theta, e, gjr=True, s2_init=None):
    """GJR-NLL und analytischer Gradient an ``theta`` = (mu, log omega, a, g, b) (Vorwärtsrekursion der
    Ableitungen von s2, wie im Fit); ``{"value", "gradient"}``, nicht endlich: value = inf, gradient = nan.
    auch sGARCH (``gjr=False``, ``theta`` = (mu, log omega, a, b))."""
    out = np.empty(5 if gjr else 4)
    v = _ext.slc_garch11_grad(_vec(e), _vec(theta), bool(gjr), math.nan if s2_init is None else float(s2_init), out)
    return {"value": v, "gradient": out}


def garch11_fit(e, gjr=False):
    """ML-Punktschätzer; dict(mu, omega, alpha, beta, gamma, loglik, convergence, method)."""
    p = np.empty(5)
    ll, code = _ext.slc_garch11_fit(_vec(e), bool(gjr), p)
    return {"mu": float(p[0]), "omega": float(p[1]), "alpha": float(p[2]), "beta": float(p[3]), "gamma": float(p[4]),
            "loglik": ll, "convergence": code, "method": "ml"}


def fit_garch11(e, gjr=False, quiet=False):
    """GARCH(1,1) / GJR-GARCH(1,1) wie ``_fit_garch11`` (ML -> Momente)."""
    ev = _vec(e)
    p, s2, z = np.empty(5), np.empty(ev.size), np.empty(ev.size)
    ll, code, meth, s2i, pers = _ext.slc_garch11_estimate(ev, bool(gjr), p, s2, z)
    method = _GARCH_METHODS[meth]
    if meth == 3:   # seit 1.6.7: Randlösung, Rückfall auf konstante Schwankung mit Hinweis
        from ._pruefen import chk_msg
        from ._util import _message
        _message(chk_msg("m.garch_rand"))
    # seit 1.6.7 mit persistence = 0 (bis 1.6.6 fehlte das Feld: Fehler "argument is of length zero" im Bootstrap)
    if method == "konstant":
        return {"mu": float(p[0]), "omega": float(p[1]), "alpha": 0.0, "beta": 0.0, "gamma": 0.0, "s2": s2, "z": z,
                "method": "konstant", "persistence": 0.0, "s2_init": s2i}
    if method == "momente" and not quiet:
        from ._pruefen import chk_msg   # seit 1.6.6; hier, damit _lib_models ohne _pruefen lädt
        _sw.warn(chk_msg("m.garch_momente"), UserWarning, stacklevel=2)
    return {"mu": float(p[0]), "omega": float(p[1]), "alpha": float(p[2]), "beta": float(p[3]), "gamma": float(p[4]),
            "s2": s2, "z": z, "method": method, "persistence": pers, "s2_init": s2i}


# ── Verallgemeinerte Pareto-Verteilung ───────────────────────────────────────

def gpd_nll(x, scale, shape):
    return _ext.slc_gpd_nll(_vec(x), float(scale), float(shape))


def gpd_pwm(x):
    sc, sh = _ext.slc_gpd_pwm(_vec(x))
    return {"scale": sc, "shape": sh}


def gpd_fit(x):
    """ML der Überschreitungen (>= 0); dict(scale, shape, loglik, convergence)."""
    sc, sh, ll, code = _ext.slc_gpd_fit(_vec(x))
    return {"scale": sc, "shape": sh, "loglik": ll, "convergence": code}


# ── DCC(1,1) ─────────────────────────────────────────────────────────────────

def dcc_filter(Z, a, b, Qbar, keep):
    """wie ``dcc_filter``: dict(nll, R, ok)."""
    z, n, k = _fmat(Z)
    q, qr, qc = _fmat(Qbar)
    if qr != k or qc != k:
        raise ValueError("interner Fehler: Qbar muss k x k sein")
    np_ = k * (k - 1) // 2
    R = np.empty(n * np_) if keep else None
    nll, ok = _ext.slc_dcc_filter(z, n, k, float(a), float(b), q, bool(keep), R)
    Rm = _mat(R, n, np_) if keep else np.empty((0, 0))
    return {"nll": nll, "R": Rm, "ok": ok}


def dcc_fit(Z, Qbar):
    """Schätzung von (a, b) ganz in C; dict(a, b, nll, convergence, par)."""
    z, n, k = _fmat(Z)
    q, qr, qc = _fmat(Qbar)
    if qr != k or qc != k:
        raise ValueError("interner Fehler: Qbar muss k x k sein")
    a, b, nll, code, t1, t2 = _ext.slc_dcc_fit(z, n, k, q)
    return {"a": a, "b": b, "nll": nll, "convergence": code, "par": np.array([t1, t2])}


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


# seit 1.6.7: Rechenteile von backcast_fit und backcast im Kern (core/slc_backcast.cpp), eine Zielfunktion für alle
# Suchwege; Positionen 1-basiert wie R

def backcast_fitn(prob, par0, fit, lower, upper):
    """Wie :func:`backcast_fit`, dazu ``rand`` (Bit k: Parameter k am Rand)."""
    p, v, code, rand = _ext.slc_backcast_fit(*_bc_prob(prob), _vec(par0), _ivec(fit), _vec(lower), _vec(upper))
    return {"par": np.array(p, dtype=np.float64), "value": v, "convergence": code, "rand": rand}


def backcast_err(prob, par):
    """Zielwert mit Fehlervektoren (``.sl_backcast_err``); dict(value, level, ret)."""
    pr = _bc_prob(prob)
    nobs, h = len(pr[6]), int(pr[10])
    el = np.empty(nobs); er = np.empty(max(nobs - h, 0))
    f = _ext.slc_backcast_err(*pr, _vec(par), el, er)
    return {"value": f, "level": el, "ret": er}


def backcast_loss(e, loss):
    return _ext.slc_backcast_loss(_vec(e), int(loss))


def backcast_grid(prob, par0, which, grid, metrics):
    """Gitter (``.sl_backcast_grid``); dict(vals, best (1-basiert), value, metrics (6 Indizes oder None), rand)."""
    g = _vec(grid)
    vals = np.empty(g.size)
    best, vmin, mb, rand = _ext.slc_backcast_grid(*_bc_prob(prob), _vec(par0), int(which), g, bool(metrics), vals)
    return {"vals": vals, "best": best, "value": vmin, "metrics": mb, "rand": bool(rand)}


def backcast_fit1(prob, par0, which, lower, upper, tol):
    t, v, nbad, rand = _ext.slc_backcast_fit1(*_bc_prob(prob), _vec(par0), int(which), float(lower), float(upper), float(tol))
    return {"par": t, "value": v, "nbad": nbad, "rand": bool(rand)}


def backcast_metric_table(err):
    """Beste Spalte je Kennzahl (1-basiert) einer Fehlermatrix (Zeilen = Beobachtungen)."""
    e = np.asarray(err, dtype=np.float64)
    n, G = e.shape
    return _ext.slc_backcast_metric_table(np.ascontiguousarray(e.ravel(order="F")), n, G)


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
    """Regressionspaare (``.sl_backcast_regpairs``); (y, x, dd), seit 1.6.7 mit den Kalendertagen dd."""
    ps = _ivec(pos)
    y = np.empty(ps.size); xx = np.empty(ps.size); dz = np.empty(ps.size)
    k = _ext.slc_backcast_regpairs(_vec(prod), _vec(x), _vec(dd), ps, int(lo), y, xx, dz)
    return y[:k].copy(), xx[:k].copy(), dz[:k].copy()


def backcast_fitset(modell, leverage, fit):
    return _ext.slc_backcast_fitset(int(modell), float(leverage), _ivec(fit))


def backcast_k0(prod, day, modus, sday):
    return _ext.slc_backcast_k0(_vec(prod), _vec(day), int(modus), float(sday))


def backcast_resid(prod, r_mod, lo, hi, k0, draws=None):
    """Reststreuung (``.sl_backcast_resid``, seit 1.6.7); dict(pool_n, back_n, out)."""
    p = _vec(prod)
    out = None if draws is None else np.empty(p.size)
    dr = None if draws is None else np.ascontiguousarray(np.asarray(draws, dtype=np.int32))
    np_, nb = _ext.slc_backcast_resid(p, _vec(r_mod), int(lo), int(hi), int(k0), dr, out)
    return {"pool_n": np_, "back_n": nb, "out": out}


def backcast_chain(prod, idx, r_mod, k0, fill, rebase, handel=None, resid=None):
    """Verkettung (``.sl_backcast_chain``); dict(value, ret, model, source (0/1/2), last_obs, f0). Seit 1.6.7 mit
    handel (alle Zeilen, 0/1): prod, idx, r_mod und k0 auf den Handelszeilen, Ausgaben auf allen Zeilen."""
    p = _vec(prod)
    hd = None if handel is None else np.ascontiguousarray(np.asarray(handel, dtype=np.int32))
    n = p.size if hd is None else hd.size
    v, rt, md = np.empty(n), np.empty(n), np.empty(n)
    src = np.empty(n, dtype=np.int32)
    last, f0 = _ext.slc_backcast_chain(p, _vec(idx), _vec(r_mod), hd, None if resid is None else _vec(resid), int(k0),
                                       int(fill), float(rebase), v, rt, md, src)
    return {"value": v, "ret": rt, "model": md, "source": src, "last_obs": last, "f0": f0}


# ── MS-GARCH und HMM ─────────────────────────────────────────────────────────

def _gjr(model):
    if model not in ("sGARCH", "gjrGARCH"):
        raise ValueError('interner Fehler: model muss "sGARCH" oder "gjrGARCH" sein')
    return model == "gjrGARCH"


def _h1(h1):
    return math.nan if h1 is None else float(h1)


def ms_garch_filter(y, omega, alpha, beta, gamma, P, xi0, h1):
    """wie ``ms_garch_filter``: dict(loglik, h, pred, filt, lB)."""
    yv = _vec(y)
    om = _vec(omega)
    K = om.size
    if K < 1 or K > 1000:
        raise ValueError("ms_garch_filter: 'omega' muss 1 bis 1000 Werte haben (einen je Regime).")
    Pm, pr, pc = _fmat(P)
    n = yv.size
    h, pd, fl, lb = (np.empty(n * K) for _ in range(4))
    ll = _ext.slc_ms_garch_filter(yv, K, om, _vec(alpha), _vec(beta), _vec(gamma), Pm, _vec(xi0), float(h1),
                                  h, pd, fl, lb)
    return {"loglik": ll, "h": _mat(h, n, K), "pred": _mat(pd, n, K), "filt": _mat(fl, n, K), "lB": _mat(lb, n, K)}


def ms_garch_nll(theta, y, K, model, h1=None):
    return _ext.slc_ms_garch_nll(_vec(y), _vec(theta), int(K), _gjr(model), _h1(h1))


def ms_garch_grad(theta, y, K, model, h1=None):
    """NLL und analytischer Gradient an ``theta`` (vorwärts mitdifferenzierter Hamilton-Filter);
    ``{"value", "gradient"}``, nicht endliche Likelihood: value = inf, gradient = nan."""
    g = _gjr(model)
    out = np.empty(_ext.slc_ms_garch_npar(int(K), g))
    v = _ext.slc_ms_garch_grad(_vec(y), _vec(theta), int(K), g, _h1(h1), out)
    return {"value": v, "gradient": out}


def ms_garch_starts(y, K, model, h1=None, all=False):  # noqa: A002 (Name wie in R)
    """Startpunkte wie ``_ms_garch_fit`` (Spalten: HMM-Start, falls gelungen, dann Rang-Start); ``all``:
    danach die übrigen Rasterpunkte beider Familien (so rechnet :func:`ms_garch_fit`)."""
    g = _gjr(model)
    K = int(K)
    if not 2 <= K <= 64:
        raise ValueError("MS-GARCH: Anzahl Regime muss zwischen 2 und 64 liegen (erhalten: %d)" % K)
    npar = _ext.slc_ms_garch_npar(K, g)
    out = np.empty(_ext.slc_ms_garch_maxstart() * npar)
    ns = _ext.slc_ms_garch_starts(_vec(y), K, g, _h1(h1), bool(all), out)
    return _mat(out[:npar * ns].copy(), npar, ns)


def ms_garch_fitstarts(y, K, model, starts, h1=None):
    g = _gjr(model)
    s, r, c = _fmat(starts)
    th = np.empty(_ext.slc_ms_garch_npar(int(K), g))
    v, code = _ext.slc_ms_garch_fitstarts(_vec(y), int(K), g, s, c, _h1(h1), th)
    return {"par": th, "value": v, "convergence": code}


def _threads(cores):
    """Zahl der Threads aus ``cores`` wie ``.sl_threads`` (ganze Zahl; ungültig oder < 1 -> 1; seit 1.6.4 ``"auto"``:
    Kern-Threads wie außerhalb paralleler Einheiten, :func:`simlev._lib.auto_threads`)."""
    if isinstance(cores, str) and cores == "auto":
        from ._lib import auto_threads
        return auto_threads()
    try:
        nt = int(float(np.asarray(cores, dtype=float).ravel()[0]))
    except (TypeError, ValueError, IndexError, OverflowError):
        return 1
    return nt if nt >= 1 else 1


def ms_garch_fit(y, K, model, cores=1):
    """MS-GARCH-Modell wie ``_ms_garch_fit``, ganz in C (Starts, BFGS, Sortierung, Viterbi); BFGS läuft von
    allen Rasterpunkten der beiden Startfamilien (die zwei bisherigen zuerst; sGARCH 12, gjrGARCH
    20), mit analytischem Gradienten; die Starts auf bis zu ``cores`` Threads verteilt (Ergebnis
    unabhängig davon)."""
    from .ms_garch import _ms_garch_check
    _ms_garch_check(K, model)
    K = int(K)
    yv = _vec(y)
    n = yv.size
    om, al, be, ga = (np.empty(K) for _ in range(4))
    P, reg, s2 = np.empty(K * K), np.empty(n, dtype=np.int32), np.empty(n)
    ll, code = _ext.slc_ms_garch_estimate(yv, K, model == "gjrGARCH", om, al, be, ga, P, reg, s2, _threads(cores))
    return {"omega": om, "alpha": al, "beta": be, "gamma": ga, "P": _mat(P, K, K), "regimes": reg, "s2": s2,
            "loglik": ll, "convergence": code}


def hmm_em_univ(x, K, win=21, max_iter=300, tol=1e-7):
    K = int(K)
    if not 2 <= K <= 64:
        raise ValueError("HMM: Anzahl Zustände muss zwischen 2 und 64 liegen (erhalten: %d)" % K)
    mu, S, A = np.empty(K), np.empty(K), np.empty(K * K)
    ll, it = _ext.slc_hmm_em_univ(_vec(x), K, int(win), int(max_iter), float(tol), mu, S, A)
    return {"mu": mu, "S": S, "A": _mat(A, K, K), "ll": ll, "iter": it}


def hmm_viterbi(lB, lA, lp0):
    b, n, K = _fmat(lB)
    a, ar, ac = _fmat(lA)
    if ar != K or ac != K:
        raise ValueError("interner Fehler: lA muss K x K sein")
    out = np.empty(n, dtype=np.int32)
    _ext.slc_hmm_viterbi(b, n, K, a, _vec(lp0), out)
    return out


# ── Bootstrap-Kerne (Zufall aus stream bzw. dem globalen Zustand) ────────────

def _run(stream, fn, *args):
    from . import _lib as L   # _lib lädt _lib_models am Ende (Zirkelimport), daher im Aufruf
    L._with_state(stream, fn, *args)


def _n(v):
    v = int(v)
    if v < 0:
        raise ValueError("n_out muss >= 0 sein")
    return v


def boot_idx_iid(n_src, n_out, stream=None):
    out = np.empty(_n(n_out), dtype=np.int32)
    _run(stream, _ext.slc_boot_idx_iid, out, int(n_src))
    return out


def boot_idx_block(n_src, n_out, block_length, circular, stream=None):
    out = np.empty(_n(n_out), dtype=np.int32)
    _run(stream, _ext.slc_boot_idx_block, out, int(n_src), int(block_length), bool(circular))
    return out


def boot_idx_stationary(n_src, n_out, L, stream=None):
    out = np.empty(_n(n_out), dtype=np.int32)
    _run(stream, _ext.slc_boot_idx_stationary, out, int(n_src), float(L))
    return out


def boot_idx_regime(regimes, trans, n_out, stream=None):
    t, K, kc = _fmat(trans)
    if kc != K:
        raise ValueError("interner Fehler: trans muss quadratisch sein")
    out = np.empty(_n(n_out), dtype=np.int32)
    _run(stream, _ext.slc_boot_idx_regime, out, _ivec(regimes), K, t)
    return out


def boot_idx_tails(n_out, p_l, p_r, bulk_idx, left_idx, right_idx, stream=None):
    out = np.empty(_n(n_out), dtype=np.int32)
    _run(stream, _ext.slc_boot_idx_tails, out, float(p_l), float(p_r), _ivec(bulk_idx), _ivec(left_idx),
         _ivec(right_idx))
    return out


def boot_wild(returns, type, stream=None):  # noqa: A002 (Name wie in R)
    x, n, k = _fmat(returns)
    out = np.empty(n * k)
    _run(stream, _ext.slc_boot_wild, x, n, k, int(type), out)
    return _mat(out, n, k)


def boot_reset(returns, p_break, stream=None):
    x, n, k = _fmat(returns)
    out = np.empty(n * k)
    _run(stream, _ext.slc_boot_reset, x, n, k, float(p_break), out)
    return _mat(out, n, k)


def boot_evt(returns, base, n_out, p_l, thresh_l, scale_l, shape_l, pool_l,
             p_r, thresh_r, scale_r, shape_r, pool_r, bulk_idx, stream=None, joint=False):
    x, n, k = _fmat(returns)
    no = _n(n_out)
    out, idx = np.empty(no * k), np.empty(no, dtype=np.int32)
    _run(stream, _ext.slc_boot_evt, x, n, k, int(base), bool(joint), no,
         np.array([p_l, thresh_l, scale_l, shape_l], dtype=np.float64), _ivec(pool_l),
         np.array([p_r, thresh_r, scale_r, shape_r], dtype=np.float64), _ivec(pool_r), _ivec(bulk_idx), out, idx)
    return {"ret": _mat(out, no, k), "idx": idx}


def _cross(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross):
    cols = _ivec(cross_cols)
    z = _fmat(z_cross)[0] if cols.size else np.empty(0)
    return (cols, _vec(cmu), _vec(com), _vec(cal), _vec(cbe),
            np.ascontiguousarray(np.asarray(cratio, dtype=bool).reshape(-1).astype(np.int32)), _vec(cs2), z)


def boot_garch(n_out, base, k, mu, omega, alpha, beta, gamma, s2_init, z_base, valid,
               cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross, stream=None):
    no, k = _n(n_out), int(k)
    out, idx = np.empty(no * k), np.empty(no, dtype=np.int32)
    _run(stream, _ext.slc_boot_garch, no, int(base), k,
         np.array([mu, omega, alpha, beta, gamma, s2_init], dtype=np.float64), _vec(z_base), _ivec(valid),
         _cross(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross), out, idx)
    return {"ret": _mat(out, no, k), "idx": idx}


def boot_ms_garch(n_out, base, k, K, mu, omega, alpha, beta, gamma, phi, lambda_,
                  trans, delta, unc_var, stat_prob, pools, z_base, cross_cols,
                  cmu, com, cal, cbe, cratio, cs2, z_cross, stream=None):
    no, k, K = _n(n_out), int(k), int(K)
    pl = [_ivec(p) for p in pools]
    if len(pl) != K:
        raise ValueError("interner Fehler: pools muss K Einträge haben")
    off = np.ascontiguousarray(np.concatenate([[0], np.cumsum([p.size for p in pl])]).astype(np.int32))
    pidx = np.ascontiguousarray(np.concatenate(pl).astype(np.int32)) if pl else np.empty(0, dtype=np.int32)
    m = (_vec(mu), _vec(omega), _vec(alpha), _vec(beta), _vec(gamma), _vec(phi), _vec(lambda_),
         _fmat(trans)[0], _fmat(delta)[0], _vec(unc_var), _vec(stat_prob))
    out, idx, reg = np.empty(no * k), np.empty(no, dtype=np.int32), np.empty(no, dtype=np.int32)
    _run(stream, _ext.slc_boot_ms_garch, no, int(base), k, K, m, off, pidx, _vec(z_base),
         _cross(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross), out, idx, reg)
    return {"ret": _mat(out, no, k), "idx": idx, "regime": reg}


def rolling_vol(x, window):
    v = _vec(x)
    out = np.empty(v.size)
    _ext.slc_rolling_vol(v, int(window), out)
    return out


def rolling_vol_days(x, day, days):
    """seit 1.6.5: Fenster in Kalendertagen (day streng aufsteigend)."""
    v = _vec(x)
    out = np.empty(v.size)
    _ext.slc_rolling_vol_days(v, _vec(day), float(days), out)
    return out


def msgarch_stat(P):
    """seit 1.6.5: stationäre Verteilung wie im Kern (direkt gelöst)."""
    P = np.asarray(P, dtype=np.float64)
    K = int(P.shape[0])
    out = np.empty(K)
    _ext.slc_msgarch_stat(np.ascontiguousarray(P.T).ravel(), K, out)
    return out


def assign_regimes(vol, thresh):
    v = _vec(vol)
    out = np.empty(v.size, dtype=np.int32)
    _ext.slc_assign_regimes(v, _vec(thresh), out)
    return out


def estimate_trans_mat(regimes, K, alpha=0.1):
    K = int(K)
    if K < 1:
        raise ValueError("K muss >= 1 sein")
    out = np.empty(K * K)
    _ext.slc_estimate_trans_mat(_ivec(regimes), K, float(alpha), out)
    return _mat(out, K, K)
