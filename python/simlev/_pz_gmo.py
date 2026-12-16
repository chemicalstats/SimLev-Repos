"""Prüfzugang GMO: Funktionen, die nur die Tests rufen (aus _gmo_lib_models)."""

import math
import numpy as np

from . import _ext
from ._gla_lib_linalg import _fmat
from ._gla_lib_linalg import _mat
from ._kon_lib_linalg import _vec

__all__ = [
    "garch11_filter", "garch11_nll", "garch11_grad", "garch11_fit", "gpd_nll", "gpd_pwm", "gpd_fit", "_gjr", "_h1",
    "ms_garch_filter", "ms_garch_nll", "ms_garch_grad", "ms_garch_starts", "ms_garch_fitstarts", "hmm_em_univ",
    "hmm_viterbi"
]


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
