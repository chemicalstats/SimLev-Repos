"""Prüfzugang ABH: Funktionen, die nur die Tests rufen (aus _abh_dependence, _abh_lib_models, _abh_vine)."""

import math
import numpy as np
import pandas as pd

from . import _gpa_lib
from . import _gzu_lib
from . import _ext
from ._abh_dependence import _COP_R_LEN
from ._abh_dependence import _cop_code
from ._abh_dependence import _cop_name_ok
from ._abh_dependence import _f64
from ._abh_dependence import _i32
from ._abh_dependence import _sl_gpa
from ._abh_vine import _vine_edges
from ._gla_lib_linalg import _fmat
from ._gla_lib_linalg import _mat
from ._gnu_util import _stats
from ._ipr_pruefen import chk_msg
from ._ipr_pruefen import quiet_fp

__all__ = [
    "_rank_avg", "_seq_len_out", "_cop_ll", "_cop_lambda", "_cop_par2", "_cop_eval", "_cop_tau", "_cop_tau_par",
    "_cop_tail", "_cop_indep_test", "_cop_select", "_tail_dep_core", "_dep_reg_cor", "dcc_filter", "dcc_fit",
    "_stress_args", "_vine_sim_u", "_vine_order_core"
]


def _rank_avg(x):
    """``rank(x, ties.method = "average")`` für endliche Werte (C-Kern ``sl_r_rank``, seit 1.5.2)."""
    x = np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())
    out = np.empty(x.size)
    _ext.slc_r_rank(x, 0, out)
    return out


def _seq_len_out(a, b, n):
    """``seq(a, b, length.out = n)`` (seq.default; seit 1.7.0 C-Kern ``sl_r_seq_out`` über ``stats.seq_out``)."""
    return _stats().seq_out(a, b, n)


# ═════════════════════════════════════════════════════════════════════════════
# Copulas
# ═════════════════════════════════════════════════════════════════════════════

def _cop_ll(family, par, u, v):
    """Log-Dichte einer Copula (Summe) der fünf alten Familien inkl. Rotationen (``.cop_ll``); seit 1.7.0 im Kern
    (``sl_cop_loglik``): nicht endlich oder Parameter außerhalb des Bereichs -1e10."""
    if family.split("_", 1)[0] not in ("gaussian", "t", "clayton", "gumbel", "frank") or not _cop_name_ok(family):
        raise ValueError(chk_msg("m.cop_ll", family))
    f, r = _cop_code(family)
    uu = np.ascontiguousarray(np.atleast_1d(np.asarray(u, dtype=np.float64)))
    vv = np.ascontiguousarray(np.atleast_1d(np.asarray(v, dtype=np.float64)))
    return float(_ext.slc_cop_loglik(f, r, _cop_par2(par), uu, vv, _sl_gpa().nthreads()))


def _cop_lambda(family, par):
    """Tail-Koeffizienten einer Copula (unten, oben) als Series (``.cop_lambda``); seit 1.7.0 im Kern (``sl_cop_tail``)."""
    return pd.Series(_cop_tail(family, par), index=["lower", "upper"], dtype=np.float64)


def _cop_par2(par):
    p = [float(x) for x in np.atleast_1d(np.asarray(par, dtype=np.float64))][:2] + [0.0, 0.0]
    return np.array([0.0 if math.isnan(z) else z for z in p[:2]], dtype=np.float64)


def _cop_eval(family, par, u, v, what):
    """Kern-Auswertung (what: 0 Log-Dichte, 1 h1(u | v), 2 h2(v | u), 3 h1^-1, 4 h2^-1, 5 Verteilung) wie .cop_eval."""
    f, r = _cop_code(family)
    uu = np.ascontiguousarray(u, dtype=np.float64)
    vv = np.ascontiguousarray(v, dtype=np.float64)
    out = np.empty(uu.shape[0], dtype=np.float64)
    _ext.slc_cop_eval(f, r, _cop_par2(par), uu, vv, int(what), _sl_gpa().nthreads(), out)
    return out


def _cop_tau(family, par):
    f, r = _cop_code(family)
    return _ext.slc_cop_tau(f, r, _cop_par2(par))


def _cop_tau_par(family, tau, par2=0.0):
    f, r = _cop_code(family)
    return _ext.slc_cop_tau_par(f, r, float(tau), _cop_par2([0.0, par2]))


def _cop_tail(family, par):
    f, r = _cop_code(family)
    return list(_ext.slc_cop_tail(f, r, _cop_par2(par)))


def _cop_indep_test(n, tau):
    return list(_ext.slc_cop_indep_test(int(n), float(tau)))


def _cop_select(families, u, v, criterion="aic"):
    """Auswahl im Kern (sl_cop_select): [Matrix je Kandidat (par1, par2, nll, k, aic, bic, edge, flag), best 1-basiert]."""
    cd = [_cop_code(f) for f in families]
    fam = np.array([c[0] for c in cd], dtype=np.int32)
    rot = np.array([c[1] for c in cd], dtype=np.int32)
    res = np.zeros(len(cd) * _COP_R_LEN, dtype=np.float64)
    best = _ext.slc_cop_select(fam, rot, ["aic", "bic"].index(criterion), np.ascontiguousarray(u, dtype=np.float64),
                               np.ascontiguousarray(v, dtype=np.float64), _sl_gpa().nthreads(), res)
    return [res.reshape(len(cd), _COP_R_LEN), best + 1]


def _tail_dep_core(x, y, u, v, n, p):
    """Kern von ``tail_dependence`` für ein p auf endlichen Paaren (seit 1.6.4; R ``.tail_dep_core``; seit 1.7.0 Hülle
    auf ``sl_dep_tail`` mit gegebenen Rängen). Ergebnis (lower, upper, exceed_lower, exceed_upper, n_lower, n_upper)."""
    out = np.empty(6)
    _ext.slc_dep_tail(_f64(x), _f64(y), _f64(u), _f64(v), float(n), np.array([float(p)]), 1, out)
    return float(out[0]), float(out[1]), float(out[2]), float(out[3]), int(out[4]), int(out[5])


def _dep_reg_cor(X, reg, nlev, pairs, rank=False):
    """Korrelationen je Regime für alle Paare -> Matrix Paare x Regime (seit 1.7.0 Hülle auf ``sl_dep_regime_cor``)."""
    X = np.asarray(X, dtype=np.float64)
    n, d = X.shape
    out = np.empty(len(pairs) * int(nlev))
    _ext.slc_dep_regime_cor(np.ascontiguousarray(X.ravel(order="F")), n, d, _i32(reg), int(nlev),
                            _i32([i + 1 for i, _ in pairs]), _i32([j + 1 for _, j in pairs]), bool(rank), out)
    return out.reshape((len(pairs), int(nlev)), order="F")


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


def _stress_args(fit, stress):
    a = list(fit["assets"])
    if not stress:
        return np.zeros(0, dtype=np.int32), np.zeros(0), np.zeros(0)
    return (np.array([a.index(k) + 1 for k in stress.keys()], dtype=np.int32),
            np.array([float(np.asarray(b, dtype=np.float64)[0]) for b in stress.values()]),
            np.array([float(np.asarray(b, dtype=np.float64)[1]) for b in stress.values()]))


def _vine_sim_u(fit, N, stress=None, seed=1):
    """Für Tests (wie R ``.vine_sim_u``): Ziehung der Pseudo-Beobachtungen {U, hits, drawn, flag}."""
    ed = _vine_edges(fit)
    st, lo, hi = _stress_args(fit, stress)
    rs = _gzu_lib.main_stream(seed, "scenario_copula")
    d = int(ed["d"])
    U = np.zeros(d * int(N), dtype=np.float64)
    res = []
    _gzu_lib._with_state(rs, lambda state: res.append(_ext.slc_vine_sim(
        state, ed["M"], d, ed["var1"], ed["var2"], ed["fam"], ed["rot"], ed["par"], int(N), st, lo, hi, _gpa_lib.nthreads(),
        U)))
    hits, drawn, flag = res[0]
    return {"U": U.reshape(d, int(N)).T, "hits": float(hits), "drawn": drawn, "flag": bool(flag)}


def _vine_order_core(fit, stress=None):
    """Für Tests (wie R ``.vine_order_core``): Ziehreihenfolge als Namen."""
    ed = _vine_edges(fit)
    st, lo, hi = _stress_args(fit, stress)
    d = int(ed["d"])
    out = np.zeros(d, dtype=np.int32)
    _ext.slc_vine_order(ed["M"], d, st, lo, hi, out)
    a = list(fit["assets"])
    return [a[k - 1] for k in out]


quiet_fp(globals(), ["_cop_ll", "_cop_lambda", "_dep_reg_cor"])
