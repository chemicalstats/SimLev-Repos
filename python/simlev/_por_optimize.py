"""Portfolio-Optimierung und Risikozerlegung (Gegenstück zu ``r/R/por_optimize.R``).

- :func:`portfolio_optimize`    Minimum-Varianz, Mean-Variance, maximale Sharpe Ratio,
  maximale Diversifikation, Risikoparität (Risikobudgets), Hierarchical Risk Parity,
  minimaler CVaR/CDaR, inverse Volatilität, Gleichgewichtung; Box-Grenzen,
  Kovarianzschätzer (Stichprobe, Ledoit-Wolf, EWMA, Rauschfilter, Gerber),
  Resampling (Michaud)
- :func:`portfolio_frontier`    Effizienzgrenze unter denselben Grenzen
- :func:`portfolio_rolling`  Optimierung in rollierenden Fenstern -> Zielgewichte
  für :func:`simlev.tactical_simulation`
- :func:`portfolio_risk_contributions`    Euler-Zerlegung von Volatilität bzw. CVaR
- :func:`portfolio_cpcv`        kombinatorische Kreuzvalidierung (CPCV)

Löser ohne Zusatzpakete (Kerne in :mod:`simlev._por_optimize_core`): quadratische Programme auf dem
beschränkten Simplex nach Goldfarb & Idnani (seit 1.6.6; FISTA als Rückfall), gedämpftes Newton-Verfahren für die Risikoparität,
CVaR und CDaR als lineares Programm (seit 1.6.6), Clusterbaum (``hclust`` "single") für HRP.
"""
from __future__ import annotations

import math
import warnings
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _por_optimize_core as _core
from ._r import fmt as _fmt
from . import _ext
from . import _gla_lib_linalg
from ._r.rlist import RList
from ._r.rnum import r_sum
from ._r.stats_sort import combn as _combn
from ._tak_tactical import _as_weights_m
from ._por_tactical import _fmt1, _hold_rows_m, _period_last
from ._ind_tactical import _setdiff
from ._gnu_util import _days
from ._kon_util import _unique
from ._iau_svg import _alloc_c, _alloc_ticks, _esc, _jl_max, _jl_min, _jl_str
from ._gnu_util import _dates as _as_dates
from ._ipr_pruefen import _match_arg
from ._por_util import _which_min
from ._gnu_util import _stats as _st
from ._sim_util import _na as _isna
from ._ipr_pruefen import (chk_bool1, chk_cols, chk_col_nofactor, chk_dots, chk_is_factor, chk_msg, chk_num1,
                       chk_scalar, chk_stop)
from ._gnu_util import _message
from ._ipr_pruefen import flach_spalten, flach_stop   # seit 1.7.0

__all__ = ["portfolio_optimize", "portfolio_frontier", "portfolio_rolling", "portfolio_risk_contributions",
           "portfolio_cpcv", "SimLevOptimization", "SimLevFrontier", "SimLevCPCV", "SimLevBoundsPercent",
           "print_SimLevOptimization", "print_SimLevFrontier", "print_SimLevCPCV",
           "plot_SimLevOptimization", "plot_SimLevFrontier"]

_NAN = float("nan")      # R's NaN
_NA = _fmt.NA_REAL       # R's NA_real_

_METHODS = ("min_variance", "max_sharpe", "mean_variance", "max_diversification", "risk_parity", "hrp",
            "min_cvar", "min_cdar", "inverse_vol", "equal")
_COVS = ("sample", "ledoit_wolf", "ewma", "denoise", "gerber", "gerber_a1")
_FREQS = ("week", "day", "month")
_PO_FORMALS = ("x", "assets", "method", "lower", "upper", "cov", "mu", "risk_free", "risk_aversion", "budget",
               "alpha", "frequency", "resample", "block", "seed", "cvar_coarse")   # cvar_coarse seit 1.6.5


class SimLevBoundsPercent(_sw.SimLevWarning):
    """Warnklasse für Obergrenzen > 1 (vermutlich Prozent statt Anteil)."""


def _warn(msg, cat=UserWarning):
    _sw.warn(msg, cat, stacklevel=3)


# ── kleine R-Hilfen ──────────────────────────────────────────────────────


def _cov(R):
    """``stats::cov`` (Matrix -> ndarray)."""
    return np.asarray(_st().cov(np.asarray(R, dtype=np.float64)), dtype=np.float64)


def _mp(x, y):
    """``x %m% y`` (slc-Matrixprodukt; Ergebnis ndarray)."""
    return np.asarray(_gla_lib_linalg.matmul(x, y), dtype=np.float64)


def _mat_vec(R, w):
    """``drop(R %m% w)``."""
    return _mp(np.asarray(R, dtype=np.float64), np.asarray(w, dtype=np.float64).ravel()).ravel()


def _sum(x):
    """``sum(x)`` (long double, sequenziell; seit 1.6.3 ohne die errstate-Hülle von ``_tak_tactical._ldsum``)."""
    return r_sum(np.asarray(x, dtype=np.float64).ravel())


def _named_vec(x):
    """Benannter Vektor -> (Namen oder None, Werte als object/float, numerisch?)."""
    if isinstance(x, pd.Series):
        nm = None if isinstance(x.index, pd.RangeIndex) else [str(k) for k in x.index]
        vals = list(x.to_numpy(dtype=object))
    elif isinstance(x, Mapping):
        nm = [str(k) for k in x.keys()]
        vals = list(x.values())
    elif x is None:
        return None, [], False
    elif isinstance(x, (str, bytes)) or np.ndim(x) == 0:
        nm, vals = None, [x]
    else:
        nm, vals = None, list(np.asarray(x, dtype=object).ravel())
    isnum = all(v is None or (isinstance(v, (int, float, np.integer, np.floating)) and not isinstance(v, (bool, np.bool_)))
                for v in vals)
    return nm, vals, isnum


def _sprintf(fmt, *args):
    return _fmt.sprintf(fmt, *args)


# ═══════════════════════════════════════════════════════════════════════════
# Renditen, Prüfungen
# ═══════════════════════════════════════════════════════════════════════════

class _OptReturns(dict):
    """Interne Renditen mit ppy (R-Klasse ``SimLevOptReturns``, portfolio_cpcv)."""


def _is_numeric_col(s):
    return s.dtype.kind in "iuf"


def _opt_returns(x, assets=None, frequency="week"):
    """``.opt_returns``: Periodenrenditen (einfach) -> {R (DataFrame), ppy, dates}."""
    if isinstance(x, _OptReturns):
        R = x["R"]
        if assets is not None:
            R = R[[str(a) for a in assets]]
        return {"R": R, "ppy": x["ppy"], "dates": None}
    if isinstance(x, pd.DataFrame) and "date" in [str(c) for c in x.columns]:
        if assets is None:
            assets = [str(c) for c in x.columns if _is_numeric_col(x[c]) and str(c) != "date"]
        assets = [str(a) for a in assets]
        from ._por_dependence import _dep_inputs
        miss = [c for c in dict.fromkeys(assets) if c not in x.columns]
        if miss:
            raise ValueError(chk_msg("m.dep_returns", ", ".join(miss)))
        d, dd, hd, X, _, grenze = _dep_inputs(x, assets, [], frequency)
        # seit 1.7.0 im Kern (core/slc_gre_ret.cpp, sl_ret_opt): Periodenrenditen wie _dep_returns, einfache Renditen und
        # ppy; seit 1.6.5: letzter Abstand < halber mittlerer Abstand -> letzte (angebrochene) Periode fällt aus ppy,
        # Mittelwert und Kovarianz (R .opt_returns)
        n, na = dd.size, len(assets)
        R = np.empty((n + 1) * max(na, 1))
        rows = np.empty(n + 1, dtype=np.int64)
        nr, ppy, _, code, _ = _ext.slc_ret_opt(dd, ("day", "week", "month").index(frequency), hd,
                                               np.ascontiguousarray(X.ravel(order="F")), na, 1, n, False, True, R, rows,
                                               grenze)
        if code == 1:
            raise ValueError("subscript out of bounds")       # Tabelle ohne Zeilen bei "week"/"month" (wie R)
        R = pd.DataFrame(R[:nr * na].reshape((nr, na), order="F"), columns=assets)
        # ohne Zeilen ppy leer wie R (seit 1.7.0; bis 1.6.6 NaN)
        return {"R": R, "ppy": float(ppy) if nr else np.zeros(0),
                "dates": pd.DataFrame({"date": d[rows[:nr] - 1]})["date"].to_numpy()}
    if isinstance(x, pd.DataFrame):
        cn = [str(c) for c in x.columns] if not isinstance(x.columns, pd.RangeIndex) else None
        isnum = all(_is_numeric_col(x[c]) for c in x.columns)   # seit 1.6.4 ohne Wahrheitswerte (wie R)
        A = x.to_numpy(dtype=np.float64) if isnum else x.to_numpy(dtype=object)
    else:
        if not isinstance(x, (np.ndarray, pd.Series)):          # seit 1.6.4 wie R: keine Liste
            chk_stop("c.m_opt_returns")
        A = np.asarray(x)
        if A.ndim == 1:
            A = A.reshape(-1, 1)
        cn = None
        isnum = A.dtype.kind in "iuf"                           # seit 1.6.4 ohne Wahrheitswerte (wie R)
        if A.dtype == object:
            isnum = all(isinstance(v, (int, float, np.integer, np.floating)) and not isinstance(v, bool) for v in A.ravel())
            if isnum:
                A = A.astype(np.float64)
        elif isnum:
            A = A.astype(np.float64)
    if cn is None:
        cn = ["A%d" % (j + 1) for j in range(A.shape[1])]
    if assets is not None:
        assets = [str(a) for a in ([assets] if isinstance(assets, str) else assets)]
        miss = _setdiff(assets, cn)
        if miss:
            raise ValueError(chk_msg("m.dep_returns", ", ".join(miss)))
        A = A[:, [cn.index(a) for a in assets]]
        cn = assets
    if not isnum:
        chk_stop("c.m_opt_returns")
    A = np.asarray(A, dtype=np.float64)
    _opt_check_finite(A, cn)
    ok = ~np.isnan(A).any(axis=1)
    ppy = {"day": 252, "week": 52, "month": 12}[frequency]
    return {"R": pd.DataFrame(A[ok, :], columns=cn), "ppy": ppy, "dates": None}


def _opt_check_x(x, assets, fn):
    """Eingabe ``x`` und ``assets`` der Optimierungsfunktionen (seit 1.6.4; R ``.opt_check_x``): ``assets``
    ``None`` oder Namen ohne NA, doppelte und ``'date'``; bei Kursdaten Datumsspalte keine Kategorie und die Anlagen
    als Zahlenspalten; bei einer Renditetabelle nur Zahlenspalten. Ergebnis: ``assets`` als Liste oder ``None``."""
    from ._abh_dependence import _e4_names
    from ._kon_dependence import _e4_numcol
    assets = _e4_names(assets, fn, "assets", null_ok=True)
    if isinstance(x, pd.DataFrame) and "date" in [str(c) for c in x.columns]:
        chk_col_nofactor(x, "date", fn)
        if assets is not None:
            chk_cols(x, assets, fn)
            for a in assets:
                _e4_numcol(x, a, fn)
    elif isinstance(x, pd.DataFrame):
        cols = [str(c) for c in x.columns]
        for a in (assets if assets is not None else cols):
            if a in cols:
                _e4_numcol(x, a, fn)
    return assets


def _opt_check_finite(A, cn):
    """``.opt_check_finite``: unendliche Renditen mit Spalte und Zeile melden."""
    inf = np.isinf(A)
    if not inf.any():
        return
    pos = np.argwhere(inf.T)               # (Spalte, Zeile), spaltenweise wie which(arr.ind = TRUE)
    cols = _unique([cn[j] for j, _ in pos])
    j0 = pos[0][0]
    first = int(min(i for j, i in pos if j == j0)) + 1
    raise ValueError(chk_msg("m.opt_check_finite", ", ".join("'%s'" % c for c in cols), len(pos), first))


def _opt_check_alpha(alpha, fn):
    """``.opt_check_alpha``: Tail-Wahrscheinlichkeit als Anteil in (0, 0.5]."""
    nm, vals, isnum = _named_vec(alpha)
    one = isnum and len(vals) == 1 and vals[0] is not None and math.isfinite(float(vals[0]))
    if one and float(vals[0]) > 0 and float(vals[0]) <= 0.5:
        return
    # seit 1.6.4 ohne den Wert, Hinweise wertfrei (wie 12)
    hint = ""
    if one and not chk_is_factor(alpha):
        a = float(vals[0])
        if a >= 1:
            hint = " - als Anteil angeben (Prozentangaben durch 100 teilen)"
        elif a > 0.5:
            hint = " - gemeint ist der Tail-Anteil, nicht das Konfidenzniveau (alpha = 1 - Konfidenzniveau)"
    chk_stop("e.alpha_anteil", fn, hint)   # seit 1.6.5 aus der Tabelle


def _opt_bounds(b, nm, default, what="upper"):
    """``.opt_bounds``: Skalar, benannter oder positionsweiser Vektor -> Wert je Anlage."""
    names, vals, isnum = _named_vec(b)
    if (not isnum or not len(vals) or any(_isna(v) for v in vals) or chk_is_factor(b)
            or (isinstance(b, np.ndarray) and b.ndim > 1)):   # seit 1.6.4 ohne Wert, keine Kategorie/Matrix
        chk_stop("c.m_opt_bounds", what)
    v = np.array([float(x) for x in vals], dtype=np.float64)
    if names is None:
        if len(v) == 1:
            return np.repeat(v[0], len(nm))
        if len(v) == len(nm):
            return v
        raise ValueError(chk_msg("m.opt_bounds", what, len(v), len(nm)))
    unk = _setdiff(names, nm)
    if unk:
        raise ValueError(chk_msg("m.opt_bounds_2", what, ", ".join("'%s'" % u for u in unk), ", ".join(nm)))
    out = np.repeat(float(default), len(nm))
    for k, x in zip(names, v):
        out[nm.index(k)] = x
    return out


def _opt_check_bounds(lower, upper, nm):
    """``.opt_check_bounds``: Unter- und Obergrenzen prüfen (Long-only, erfüllbar)."""
    lo = _opt_bounds(lower, nm, 0, "lower")
    hi = _opt_bounds(upper, nm, 1, "upper")
    hi[hi == math.inf] = 1.0
    if (hi > 1).any():
        big = np.flatnonzero(hi > 1)
        fb = _fmt1(hi[big])
        _warn(chk_msg("m.opt_check_bounds_2", ", ".join("%s = %s" % (nm[i], s) for i, s in zip(big, fb))),
              SimLevBoundsPercent)
    if (lo < 0).any():
        chk_stop("c.m_opt_check_bounds")   # seit 1.6.4 ohne Wert
    slo = _sum(lo)
    shi = _sum(hi)
    if slo > 1 + 1e-12 or shi < 1 - 1e-12 or (lo > hi).any():
        raise ValueError(chk_msg("m.opt_check_bounds", slo, shi))
    return lo, hi


def _opt_flat(S, nm, method=0):
    """``.opt_flat``: Anlagen ohne Schwankung (seit 1.7.0 im Kern, por_opt_flat; ``method`` 0 alle, sonst nur die
    Verfahren, für die ``.opt_core`` abbricht)."""
    S = np.asarray(S, dtype=np.float64)
    N = S.shape[1]
    o = np.empty(int(N))
    x_s = np.ascontiguousarray(np.asarray(np.ravel(S, order="F"), dtype=np.float64).ravel())
    _ext.por_opt_flat(x_s, float(N), float(method), 1.0 if method else 0.0, o)
    return [nm[i] for i in range(N) if o[i] != 0]


# Verfahren, die bei einer Anlage ohne Schwankung abbrechen (por_opt_flat, regel 1; seit 1.7.0 mit max_sharpe und
# max_diversification)
_OPT_FLACH_ABBRUCH = ("inverse_vol", "risk_parity", "hrp", "max_sharpe", "max_diversification")


def _opt_check_cov(S, nm):
    """``.opt_check_cov`` (seit 1.6.5): Kovarianz nicht darstellbar -> Meldung."""
    S = np.asarray(S, dtype=np.float64)
    if np.isfinite(S).all():
        return
    bad = [nm[j] for j in range(len(nm)) if not np.isfinite(S[:, j]).all()]
    chk_stop("c.cov_ueberlauf", "x", ", ".join("'%s'" % a for a in bad))


def _opt_lw_hint(A, fn):
    """``.opt_lw_hint`` (seit 1.6.5): Hinweis bei Varianzverhältnis über 100."""
    A = np.asarray(A, dtype=np.float64)
    if A.ndim != 2 or A.shape[1] < 2 or A.shape[0] < 2:
        return
    v = np.diag(np.asarray(_cov(A), dtype=np.float64))
    if np.isfinite(v).all() and float(np.max(v)) > 100 * float(np.min(v)):
        _message(chk_msg("c.lw_hinweis", fn))


def _front_op(f):
    sh = np.asarray(f["sharpe"], dtype=np.float64)
    er = np.asarray(f["expected_return"], dtype=np.float64)
    o = np.empty(2)
    x_f = np.ascontiguousarray(np.asarray(np.concatenate([sh, er]), dtype=np.float64).ravel())
    _ext.por_front_best(x_f, float(len(sh)), o)
    return o


def _front_best(f):
    """``.front_best`` (seit 1.6.5; seit 1.7.0 im Kern, por_front_best): Punkt "Max. Sharpe" mit Gleichstandsregel
    (Index ab 0; ohne Sharpe Ratio 0)."""
    k = int(_front_op(f)[0])
    return k - 1 if k > 0 else 0


def _front_flat(f):
    return bool(_front_op(f)[1] != 0)


# ═══════════════════════════════════════════════════════════════════════════
# Kovarianzschätzer
# ═══════════════════════════════════════════════════════════════════════════

_C2C_WARN = "diag(V) had non-positive or NA entries; the non-finite result may be dubious"
_R_NA_BED = "missing value where TRUE/FALSE needed"


def _opt_cov_k(R, type, scale=1.0):  # noqa: A002
    """Kern ``sl_pf_cov`` (seit 1.7.0, core/slc_por_pf.cpp): (S mal ``scale``, Zahl der Warnungen); Warnungen von
    ``cov2cor`` und Meldungen wie bis 1.6.6."""
    S, code, warn, msg = _core.pf_cov(np.asarray(R, dtype=np.float64), _COVS.index(type) + 1, scale)
    for _ in warn:
        _sw.warn(_C2C_WARN, UserWarning, stacklevel=3)
    if code == 1:
        chk_stop("e4.lw")                                     # keine neue Rechnung
    if code in (2, 3):
        raise ValueError(_R_NA_BED)
    if code == 4:
        raise ValueError(msg)
    return S, len(warn)


def _opt_cov_m(R, type, scale=1.0):  # noqa: A002
    """``.opt_cov`` auf einer float-Matrix (ndarray), Ergebnis mal ``scale`` (seit 1.7.0 im Kern)."""
    return _opt_cov_k(R, type, scale)[0]


def _rp_meld(nsq, nlog, code, msg):
    """Meldungen der Risikoparität aus den Zählern und Codes des Kerns (auch über ``opt_weights``) wie bis 1.6.6."""
    if nsq:
        _sw.warn("NaNs produced", UserWarning, stacklevel=3)   # sqrt(diag(S)) wie R
    for _ in range(nlog):
        _sw.warn("NaNs produced", UserWarning, stacklevel=3)   # log(y) wie bis 1.6.6
    if code in (1, 2):
        raise ValueError(_R_NA_BED)
    if code == 4:
        raise ValueError(msg)


def _hrp_meld(nw, code):
    if nw:
        _sw.warn(_C2C_WARN, UserWarning, stacklevel=3)
    if code == 1:
        raise ValueError("NA/NaN/Inf in foreign function call (arg 10)")


def _q_meldung(o):
    """Meldung von ``quantile`` aus dem Merker von por_cvar_hist, por_cdar_hist (wie bis 1.6.6)."""
    if o == 1:
        raise ValueError("missing values and NaN's not allowed if 'na.rm' is FALSE")
    if o == 2:
        raise ValueError("'probs' outside [0,1]")


# ═══════════════════════════════════════════════════════════════════════════
# Kern
# ═══════════════════════════════════════════════════════════════════════════

_NAN_SHARPE_TEXT = "NaNs produced"


def _opt_core(R, method, lo, hi, cov_type, mu, risk_free, risk_aversion, budget, alpha, ppy, cvar_coarse=True):
    """``.opt_core``: ein Optimierungsschritt auf einer Renditematrix (DataFrame); seit 1.7.0 rechnet der Kern
    ``opt_weights`` alle Verfahren samt der Suche entlang der Effizienzgrenze, Prüfungen und Meldungen wie R."""
    nm = [str(c) for c in R.columns]
    A = R.to_numpy(dtype=np.float64)
    N = A.shape[1]
    S = _opt_cov_m(A, cov_type, ppy)
    _opt_check_cov(S, nm)
    if method not in _METHODS_KERN:
        raise ValueError(chk_msg("m.fx", method))
    mi = _METHODS_KERN.index(method) + 1
    fl = _opt_flat(S, nm, mi)
    if fl:
        chk_stop("c.m_fx", method, ", ".join("'%s'" % a for a in fl))
    if not bool((lo == 0).all() and (hi == 1).all()) and method in _FX_WARN:
        _warn(chk_msg(_FX_WARN[method]))
    b = None
    if method == "risk_parity" and budget is not None:
        b = _opt_bounds(budget, nm, 0, "budget")
        if (b < 0).any() or _sum(b) <= 0:
            chk_stop("c.m_fx_5")
    muv = None
    if mu is not None:
        muv = np.full(N, _NA)
        mn, mv = list(mu.index), mu.to_numpy(dtype=np.float64)
        for k, x in zip(mn, mv):
            muv[nm.index(k)] = x
    w, code, nw, info, msg = _core.opt_weights(A, S, muv, lo, hi, b, ppy, mi, risk_free, risk_aversion, alpha, cvar_coarse)
    if code == 7:
        chk_stop("c.m_mu_miss", method, ", ".join("'%s'" % nm[i] for i in range(N) if w[i] != 0))
    if nw[4]:
        _sw.warn(_NAN_SHARPE_TEXT, UserWarning, stacklevel=2)          # sqrt(diag(S)) wie R
    for _ in range(nw[1]):
        _sw.warn(_NAN_SHARPE_TEXT, UserWarning, stacklevel=2)          # sqrt(w'Sw) der Suche wie R
    if nw[0]:
        _warn(chk_msg("c.sharpe_rand", method))
    for _ in range(nw[2]):
        _sw.warn(_NAN_SHARPE_TEXT, UserWarning, stacklevel=2)
    # seit 1.7.0: max_sharpe ohne zulässiges Portfolio mit Überrendite > 0 gibt das Minimum-Varianz-Portfolio (Kern)
    if method == "max_sharpe" and int(info) & 1:
        from ._ipr_pruefen import chk_fmt
        _warn(chk_msg("k.ms_ohne", method, chk_fmt(risk_free)))
    if code in (5, 6):
        raise ValueError(_R_NA_BED)
    if method == "risk_parity":
        _rp_meld(nw[5], nw[6], code, msg)
    if method == "hrp":
        _hrp_meld(nw[7], 1 if code == 3 else 0)
    if code == 4:
        raise ValueError(msg)
    if nw[3]:
        _warn(chk_msg("c.cvar_grenze", "min_cvar", 2000))
    return pd.Series(w, index=nm)


# Verfahren in der Nummernfolge des Kerns (opt_weights) und die Vorab-Warnungen bei Grenzen ungleich [0, 1]
_METHODS_KERN = ("equal", "inverse_vol", "min_variance", "mean_variance", "max_sharpe", "max_diversification", "risk_parity",
                 "hrp", "min_cvar", "min_cdar")
_FX_WARN = {"equal": "c.m_fx_2", "inverse_vol": "c.m_fx_3", "risk_parity": "c.m_fx_4", "hrp": "c.m_fx_6"}


# ═══════════════════════════════════════════════════════════════════════════
# portfolio_optimize
# ═══════════════════════════════════════════════════════════════════════════

class SimLevOptimization(RList):
    """Ergebnis von :func:`portfolio_optimize` (R-Klasse ``SimLevOptimization``)."""

    r_class = ("SimLevOptimization",)

    def format(self):
        return print_SimLevOptimization(self, _return=True)

    # ``plot`` (SVG, ``SimLevPlot``) wird am Modulende über ``_plot_method`` gesetzt.


def portfolio_optimize(x, *, assets=None, method=_METHODS, lower=0, upper=1, cov=_COVS, mu=None, risk_free=0,
                       risk_aversion=4, budget=None, alpha=0.05, frequency=_FREQS, resample=0, block=None, seed=None,
                       cvar_coarse=True):
    """Portfolio optimieren (Long-only, Summe 1, optionale Grenzen je Anlage).

    Bestimmt Gewichte für ein Long-only-Portfolio (Summe 1) mit optionalen Grenzen je Anlage aus historischen
    Periodenrenditen. Eingabe ist entweder ein DataFrame mit Kursen oder eine fertige Renditematrix; Ergebnis sind
    Gewichte, Kennzahlen und Risikobeiträge.

    Reihen ohne Schwankung (seit 1.7.0):
        max_sharpe und max_diversification brechen wie inverse_vol, risk_parity und hrp bei einer Anlage ohne
        Schwankung (Volatilität höchstens 1e-10) mit dem Namen der Anlage ab; die übrigen Verfahren rechnen und geben
        einen Hinweis mit den Spalten ohne Schwankung.

    Args:
        x: DataFrame mit Spalte ``date`` (Date) und Kursspalten (Kursniveaus, keine Renditen) oder numerische
            Matrix bzw. DataFrame ohne ``date`` mit einfachen Periodenrenditen als Anteil (Zeilen = Perioden,
            Spalten = Anlagen; ohne Spaltennamen ``A1``, ``A2``, ...). Nötig sind mindestens Anzahl der Anlagen + 5
            Renditeperioden (bei Kursen nach der Umrechnung auf ``frequency``); sonst Fehler „Zu wenige Beobachtungen
            für die Optimierung“.
        assets: Zeichenvektor der zu verwendenden Spalten. ``None`` (Standard) = alle numerischen Spalten außer
            ``date`` bzw. alle Spalten der Matrix.
        method: Verfahren (siehe Tabelle oben): ``"min_variance"`` (Standard), ``"max_sharpe"``,
            ``"mean_variance"``, ``"max_diversification"``, ``"risk_parity"``, ``"hrp"``, ``"min_cvar"``,
            ``"min_cdar"``, ``"inverse_vol"`` oder ``"equal"``. ``risk_parity``, ``hrp``, ``inverse_vol`` und
            ``equal`` ignorieren ``lower``/``upper`` (mit Warnung, wenn andere als die Standardgrenzen angegeben
            sind). ``risk_parity``, ``hrp``, ``inverse_vol``, ``max_sharpe`` und ``max_diversification`` brechen
            bei Anlagen ohne Schwankung (Volatilität
            0, z. B. Geldmarkt mit festem Zins) mit Fehler ab; seit 1.6.5 erhält eine einzige Anlage in allen
            Verfahren das Gewicht 1 (ohne Schwankung mit dem Hinweis "Portfolio ohne Schwankung"). Suchen
            ``max_sharpe`` und ``max_diversification`` entlang der Effizienzgrenze (seit 1.6.6 nur noch, wenn ihr
            quadratisches Programm nicht lösbar ist), wird der Suchbereich der Risikoaversion (0,05 bis 500) seit
            1.6.5 verlängert, wenn das Optimum am Rand liegt (sehr ruhige Anlagen, sehr kleine Prämie).
        lower, upper: Unter- und Obergrenzen der Gewichte als Anteil (0.6 = 60 %): Skalar für alle Anlagen,
            benannter Vektor (nicht genannte Anlagen erhalten 0 bzw. 1; unbekannte Namen sind ein Fehler) oder
            unbenannter Vektor mit genau einem Wert je Anlage (in der Reihenfolge der Spalten; andere Längen sind
            ein Fehler). Standard 0 und 1. Keine NA; ``lower`` >= 0 (Long-only). Erforderlich ist sum(lower) <= 1
            <= sum(upper) und lower <= upper. ``Inf`` in ``upper`` bedeutet keine Obergrenze und wird als 1
            geführt (auch in ``bounds``); andere Obergrenzen > 1 wirken ebenfalls wie 1, erzeugen aber eine
            Warnung (vermutlich Prozent statt Anteil, z. B. 26 statt 0.26).
        cov: Kovarianzschätzer: ``"sample"`` (Standard, Stichprobe), ``"ledoit_wolf"`` (Schrumpfung auf skalierte
            Einheitsmatrix, Ledoit & Wolf 2004), ``"ewma"`` (exponentiell gewichtet, Halbwertszeit ein Viertel der
            Stichprobe, 5 bis 52 Perioden), ``"denoise"`` (Marchenko-Pastur-Rauschfilter, Laloux et al. 1999) oder
            ``"gerber"`` (Gerber-Statistik, Gerber et al. 2022) oder ``"gerber_a1"`` (seit 1.6.6; bis 1.6.5
            ``"gerber"``). ``"ledoit_wolf"`` rechnet wie Ledoit & Wolf (2004) und bezieht die geschrumpfte Matrix
            auf den Teiler T - 1 der Stichprobenkovarianz, also mit dem Faktor T/(T - 1) gegenüber der Form mit
            Teiler T (etwa in scikit-learn); bei T = 104 sind die Varianzen so rund 1 % größer. Die Gewichte von
            ``min_variance``, ``max_sharpe`` und ``risk_parity`` hängen davon nicht ab, ``mean_variance`` und die
            ausgewiesene Volatilität leicht. ``"ledoit_wolf"`` eignet sich für Anlagen ähnlicher
            Schwankung: das Ziel (mittlere Varianz mal Einheitsmatrix) hebt die Varianz ruhiger Anlagen an (z. B.
            Geldmarkt neben Aktien) und verschiebt die Gewichte; unterscheiden sich die Stichprobenvarianzen um
            mehr als das 100-Fache, kommt ein Hinweis. ``"gerber"`` zählt gemeinsame Bewegungen über der Schwelle
            0,5 Standardabweichungen; die Schwelle hängt an der gewöhnlichen Standardabweichung, ein einzelner
            großer Ausreißer kann die Korrelation einer Anlage deshalb stark verzerren (robust nur gegen kleine
            Bewegungen). Seit 1.6.6 rechnet ``"gerber"`` die Form, die die Autoren verwenden (Gleichung A-3): (n_c - n_d) / (T -
            n_NN) mit n_NN = Perioden, in denen beide Renditen innerhalb der Schwelle liegen; sie ist positiv
            semidefinit. Die bisherige Form (n_c - n_d) / (n_c + n_d) (Gleichung A-1) bleibt als ``"gerber_a1"``
            wählbar; sie ist bei vielen Anlagen oft nicht positiv semidefinit, und ihre Eigenwertkorrektur kann die
            Matrix deutlich verschieben (min_variance-Gewichte bis 14 Prozentpunkte anders als mit A-3).
            ``"denoise"`` setzt alle Eigenwerte unter der Marchenko-Pastur-Grenze (1 + √(N/T))^2
            gleich; die Grenze gilt für viele Anlagen, bei wenigen Anlagen (z. B. 2 oder 3) löscht sie auch echte
            Korrelationen (bei N = 2 gilt jede Korrelation mit |r| < 0,275 als Rauschen, wenn T = 120).
            ``"ewma"``, ``"denoise"`` und ``"gerber_a1"`` heben Eigenwerte unter 1e-12 mal dem größten
            Eigenwert auf diesen Wert an (ist der größte Eigenwert nicht positiv, auf 1e-12), ``"gerber"`` nur, wenn
            ein Eigenwert darunter liegt.
        mu: Optional erwartete Renditen in Prozent p. a. (5 = 5 %), endlich, ohne NA: benannter Vektor (unbekannte
            Namen sind ein Fehler), unbenannter Vektor mit genau einem Wert je Anlage (in der Reihenfolge der
            Spalten) oder Skalar (für alle Anlagen gleich); nur für ``max_sharpe`` und ``mean_variance`` verwendet
            (fehlt dort eine Anlage im benannten Vektor, bricht die Funktion mit ihrem Namen ab). ``None``
            (Standard) = historisches arithmetisches Mittel, annualisiert.
        risk_free: Risikoloser Zins in Prozent p. a. (Standard 0) für ``max_sharpe`` und die ausgewiesene Sharpe
            Ratio.
        risk_aversion: Risikoaversion γ für ``mean_variance`` (Standard 4), bezogen auf Rendite und Varianz als
            Anteil p. a.
        budget: Risikobudgets für ``risk_parity``: Skalar (gleiche Budgets), benannter Vektor (nicht genannte
            Anlagen 0) oder unbenannter Vektor mit einem Wert je Anlage (Spaltenreihenfolge); Werte >= 0, wird auf
            Summe 1 normiert. ``None`` (Standard) = gleiche Risikobeiträge. Anlagen mit Budget 0 erhalten seit 1.6.5
            das Gewicht 0, die Risikoparität gilt dann für die Anlagen mit Budget > 0 (bis 1.6.4 erfüllte das
            Ergebnis die Budgets nicht).
        alpha: Tail-Wahrscheinlichkeit als Anteil für CVaR und CDaR (Standard 0.05 = schlechteste 5 % der Perioden
            bzw. Drawdowns), im Bereich (0, 0.5]; nicht das Konfidenzniveau (0.95) und nicht in Prozent (5) -
            beides ist ein Fehler. Wirkt auf ``min_cvar``, ``min_cdar`` und die ausgewiesenen Kennzahlen.
        frequency: Renditefrequenz: ``"week"`` (Standard), ``"day"`` oder ``"month"``. Bei Kursdaten Aggregation
            (ISO-Woche, Kalendermonat); bei einer Renditematrix nur die Perioden je Jahr (52, 252, 12).
            Seit 1.6.6: bei ``"day"`` nur gemeinsame Handelstage aller Anlagen (Attribut ``filled``
            aus ``series_align()``, ohne ``filled`` die Regel der Indikatoren; fehlende Kurse zählen nicht); die
            Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie ``calendar="intersect"``). Bis 1.6.5 jede Zeile
            mit Nullrenditen an den Feiertagen einzelner Anlagen.
        resample: Anzahl Block-Bootstrap-Stichproben für das Michaud-Resampling (ganze Zahl, Standard 0 = aus);
            die Gewichte sind dann das Mittel der Einzeloptimierungen.
            Seit 1.6.4 höchstens 10^8.
        block: Mittlere Blocklänge des stationären Bootstraps für das Resampling in Perioden. ``None`` (Standard)
            = T^1/3 gerundet, mindestens 2 (T = Anzahl Perioden).
        seed: Startwert für das Resampling. Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis
            reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit ``None`` wird genau einmal
            ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe ``simlev_seed()``), wiederholte Aufrufe
            liefern dann verschiedene Ergebnisse. ``numpy.random.seed()`` wirkt nicht.
        cvar_coarse: Nur ``min_cvar``: ``True`` (Standard) glättet in zwei Stufen (0,05 und 0,005
            Standardabweichungen der Renditen), ``False`` nur in der feinen Stufe - je nach Daten bis rund 40 % schneller, die
            Gewichte ändern sich etwa in der 5. Nachkommastelle (seit 1.6.5). Erreicht die letzte Stufe die
            Schrittgrenze (2000 Schritte), warnt die Funktion. Seit 1.6.6 ohne Wirkung, solange das lineare Programm löst (Regelfall); Glättung und Warnung gelten nur
            im Rückfall.

    Returns:
        Objekt der Klasse ``SimLevOptimization``, eine Liste mit

        - weights: Benannter Gewichtsvektor (Anteile, Summe 1).
        - stats: Benannter Vektor: ``expected_return`` (historisches Mittel, annualisiert, Anteil p. a.; auch wenn
          ``mu`` angegeben ist), ``volatility`` (Anteil p. a.), ``sharpe`` (bei Volatilität 0 wie auch
          ``diversification_ratio``, ``effective_n_risk`` und ``risk_share`` ``NA``, mit Warnung), ``cvar``
          (historischer CVaR je Periode, Verlust positiv, Anteil), ``cdar`` (CDaR der kumulierten, nicht
          aufgezinsten Rendite, Anteil), ``diversification_ratio``, ``effective_n`` (1 / Σ w^2),
          ``effective_n_risk`` (dasselbe für die Risikoanteile).
        - risk: DataFrame je Anlage: ``asset``, ``weight``, ``volatility_contribution`` (Anteil p. a., Summe =
          Volatilität), ``risk_share`` (Anteil an der Volatilität).

        sowie ``alpha``, ``method``, ``bounds`` (Matrix der Grenzen), ``resampled`` (Gewichte je Stichprobe oder
        ``None``), ``cov_type``, ``frequency``, ``n_obs`` (Anzahl Perioden). Methoden ``print`` und ``plot``.

    Details:
        Renditen: Bei einem DataFrame mit Spalte ``date`` werden die Kurse wie in ``dependence_analysis()``
        aufbereitet (Fortschreiben fehlender Werte, letzte Zeile je ISO-Woche bzw. Kalendermonat, bei ``"day"``
        jede Zeile außer Tagen, an denen sich keine Anlage bewegt) und in einfache Renditen P_t / P_t-1 - 1
        (Anteile) umgerechnet; die Perioden je Jahr werden aus den Daten ermittelt ((Anzahl Perioden - 1) /
        (Zeitspanne zwischen erstem und letztem Periodenende in Tagen / 365.25)). Seit 1.6.5 entfällt eine
        angebrochene letzte Periode: ist der Abstand der letzten beiden Periodenenden kürzer als die Hälfte des
        mittleren Abstands (z. B. Daten bis Montag bei Wochenrenditen), zählt diese Periode weder in den Perioden je
        Jahr noch in Mittelwert und Kovarianz (Daten bis zum Periodenende unverändert; ``portfolio_rolling()``
        rechnet seine Fenster wie bisher). Jede andere Eingabe wird als
        Matrix einfacher Periodenrenditen als Anteil (0.01 = 1 %) behandelt; Zeilen mit fehlenden Werten
        entfallen, unendliche Renditen (``Inf``) sind ein Fehler (mit Spalte und Zeile), die Perioden je Jahr sind
        dann fest 252 (``"day"``), 52 (``"week"``) bzw. 12 (``"month"``). Erwartete Renditen und Kovarianz werden
        mit diesen Perioden je Jahr annualisiert.

        - ``min_variance`` | minimale Varianz
        - ``mean_variance`` | max μ'w - (γ)/(2) w'Σ w mit Risikoaversion ``risk_aversion``
        - ``max_sharpe`` | maximale Sharpe Ratio (seit 1.6.6 exaktes Optimum als ein quadratisches Programm nach
          Cornuéjols & Tütüncü 2007; bis 1.6.5 Suche entlang der Effizienzgrenze)
        - ``max_diversification`` | maximales Diversifikationsverhältnis w'σ / √(w'Σ w) (Choueifaty & Coignard
          2008; seit 1.6.6 exaktes Optimum wie ``max_sharpe``)
        - ``risk_parity`` | gleiche (oder vorgegebene, ``budget``) Risikobeiträge (Spinu 2013; Newton-Verfahren
          für ½ y'Σy - Σ b_i log y_i ab y_i ∝ 1/σ_i, Schritt halbiert bis zur Armijo-Bedingung mit 1e-4 oder unter
          1e-12, Ende bei größter Änderung unter 1e-14 oder nach 200 Iterationen; Gewichte y / Σ y)
        - ``hrp`` | Hierarchical Risk Parity (Lopez de Prado 2016; Clusterbaum seit 1.6.5 wie dort auf dem
          euklidischen Abstand der Spalten von d = √((1 - ρ)/2), Verknüpfung single linkage; Varianz jedes
          Teilclusters mit inverse-Varianz-Gewichten innerhalb des Clusters)
        - ``min_cvar`` | minimaler historischer CVaR (Rockafellar & Uryasev 2000; seit 1.6.6 exakt als lineares
          Programm, bis 1.6.5 geglättet)
        - ``min_cdar`` | minimaler Conditional Drawdown at Risk (Chekhlov, Uryasev & Zabarankin 2005; seit 1.6.6
          exakt als lineares Programm)
        - ``inverse_vol``, ``equal`` | einfache Heuristiken (``inverse_vol``: Gewichte proportional zu 1/σ_i, σ_i²
          aus der Diagonale der Kovarianz nach ``cov``, also mit Mittelwertabzug; die Rotation
          ``tactical_rotation(weighting = "inverse_vol")`` rechnet ohne Mittelwertabzug, siehe dort)

        Die quadratischen Programme (``min_variance``, ``mean_variance``, ``max_sharpe``, ``max_diversification``,
        ``portfolio_frontier``) löst SimLev seit 1.6.6 mit dem dualen Verfahren der aktiven
        Menge nach Goldfarb & Idnani (1983) wie R quadprog, nur bei nicht positiv definiter Kovarianz (z. B. mehr
        Anlagen als Perioden) wie bis 1.6.5 mit FISTA; die Gewichte ändern sich dadurch nur in den letzten Stellen.
        ``min_cvar`` und ``min_cdar`` lösen seit 1.6.6 das lineare Programm von Rockafellar & Uryasev (2000) bzw.
        Chekhlov, Uryasev & Zabarankin (2005) exakt (Simplex-Verfahren); bis 1.6.5 lagen die Ergebnisse der Glättung
        bzw. des Subgradientenverfahrens bis rund 0,3 % über dem Optimum (Gewichte bis rund 4 Prozentpunkte
        daneben).
        Das lineare Programm minimiert den CVaR nach Rockafellar & Uryasev: das Mittel über genau die Masse ``alpha``
        der schlechtesten Perioden, die Grenzperiode anteilig (wie ``scenario_risk()``). Die ausgewiesene Kennzahl
        ``cvar`` ist dagegen der historische CVaR wie in ``result_analysis()`` (Mittel aller Verluste ab dem Quantil
        nach
        Typ 7, wie PerformanceAnalytics). Bei ganzzahligem ``alpha`` mal Periodenzahl und ohne gleiche Werte stimmen
        beide
        überein, sonst unterscheiden sie sich.
        Hat das lineare Programm mehrere gleich gute Lösungen (z. B. eine Anlage ohne Verlust wie ein Geldmarkt mit
        festem Zins, die sich bis zu einem Anteil mit der schwankenden Anlage ohne Drawdown mischen lässt), geben
        ``min_cvar`` und ``min_cdar`` eine davon zurück (eine Ecke des Programms, in allen Sprachen dieselbe);
        erwartete Rendite und Volatilität können sich zwischen diesen Lösungen unterscheiden.

        ``max_sharpe`` und ``max_diversification`` lösen seit 1.6.6 ein einziges quadratisches Programm und liefern
        das exakte Optimum (Cornuéjols & Tütüncü 2007, Abschnitt 8.2): mit y = κ w (κ > 0) wird y'Σ y minimiert
        unter (μ - r_f)'y = 1 und lower_i Σ_j y_j ≤ y_i ≤ upper_i Σ_j y_j; die Gewichte sind w = y / Σ_j y_j
        (``max_diversification``: Volatilitäten σ statt μ - r_f). Bis 1.6.5 suchte SimLev die beste Sharpe Ratio
        entlang der Effizienzgrenze (rund 55 Teilprobleme); die Gewichte lagen meist um 1e-8 neben dem Optimum, mit
        Grenzen in Einzelfällen bis rund 1e-3.
        Mit höchstens so vielen Perioden wie Anlagen ist die Stichprobenkovarianz singulär; gibt es dann eine Mischung ohne
        Schwankung in den Daten (w'Σ w = 0, bei ``max_sharpe`` mit Überrendite > 0), haben ``max_sharpe`` und
        ``max_diversification`` kein endliches Optimum, und das Ergebnis ist eine solche Mischung (Volatilität 0 bis
        auf Rundung, oft mit der Warnung „NaNs produced“). Abhilfe: mehr Perioden oder ein anderer Schätzer (``cov``).
        Hat kein zulässiges Portfolio eine erwartete Rendite über ``risk_free`` (dann ist das Programm nicht lösbar),
        ist die maximale Sharpe Ratio nicht sinnvoll definiert (bei negativer Überrendite liegt ihr Maximum nicht unbedingt auf
        der Effizienzgrenze): seit 1.7.0 gibt ``max_sharpe`` dann mit einer Warnung das Minimum-Varianz-Portfolio
        zurück (wie ``min_variance``; bis 1.6.6 still den besten Punkt einer Suche entlang der Effizienzgrenze, in
        einer Probe mit Sharpe Ratio -0,200 statt -0,044 des besten Portfolios); rollierende Optimierungen laufen
        weiter. Ist die Kovarianz nicht positiv definit, sucht SimLev wie bisher entlang der Effizienzgrenze, mit
        einem Hinweis, wenn das beste Portfolio am Rand des Suchbereichs liegt.

        Erwartete Renditen aus der Historie sind sehr unsicher; Verfahren, die sie nutzen (``max_sharpe``,
        ``mean_variance``), reagieren stark auf Schätzfehler. ``resample`` mittelt die Gewichte über
        Block-Bootstrap- Stichproben der Historie (Michaud-Resampling) und glättet diese Abhängigkeit.

    Literatur:
        Ledoit, O. & Wolf, M. (2004), Journal of Multivariate Analysis 88(2); Spinu, F. (2013), SSRN 2297383;
        Lopez de Prado, M. (2016), Journal of Portfolio Management 42(4); Rockafellar, R. T. & Uryasev, S. (2000),
        Journal of Risk 2(3); Michaud, R. (1998), Efficient Asset Management; Choueifaty, Y. & Coignard, Y. (2008),
        Journal of Portfolio Management 35(1); Goldfarb, D. & Idnani, A. (1983), Mathematical Programming 27(1);
        Cornuéjols, G. & Tütüncü, R. (2007), Optimization Methods in Finance, Cambridge University Press.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        R = pd.DataFrame(rng.normal([0.002, 0.001, 0.0005], [0.03, 0.02, 0.01], (520, 3)), columns=["aktien", "reits", "anleihen"])
        print(simlev.portfolio_optimize(R, method="risk_parity"))
    """
    return _portfolio_optimize(x, assets=assets, method=method, lower=lower, upper=upper, cov=cov, mu=mu,
                               risk_free=risk_free, risk_aversion=risk_aversion, budget=budget, alpha=alpha,
                               frequency=frequency, resample=resample, block=block, seed=seed, cvar_coarse=cvar_coarse)


def _portfolio_optimize(x, *, assets=None, method=_METHODS, lower=0, upper=1, cov=_COVS, mu=None, risk_free=0,
                        risk_aversion=4, budget=None, alpha=0.05, frequency=_FREQS, resample=0, block=None, seed=None,
                        cvar_coarse=True, weights_only=False):
    """``portfolio_optimize``; ``weights_only=True`` (portfolio_rolling, seit 1.5.1): nur die Gewichte, von den
    Kennzahlen nur die Prüfung der Volatilität mit ihrer Warnung (gleiche Meldungen wie das volle Ergebnis)."""
    method = _match_arg(method, _METHODS, "method", fn="portfolio_optimize")
    cov = _match_arg(cov, _COVS, "cov", fn="portfolio_optimize")
    frequency = _match_arg(frequency, _FREQS, "frequency", fn="portfolio_optimize")
    fn = "portfolio_optimize"                                  # seit 1.6.4 vor der Rechnung
    chk_bool1(cvar_coarse, fn, "cvar_coarse")                  # seit 1.6.5
    assets = _opt_check_x(x, assets, fn)
    risk_free = chk_num1(risk_free, fn, "risk_free")
    risk_aversion = chk_num1(risk_aversion, fn, "risk_aversion", lo=0)
    from ._kon_dependence import _e4_count
    resample = _e4_count(resample, fn, "resample", lo=0)
    block = chk_num1(block, fn, "block", lo=1, null_ok=True)
    rr = _opt_returns(x, assets, frequency)
    R = rr["R"]
    nm = [str(c) for c in R.columns]
    N = len(nm)
    if len(R) < N + 5:
        raise ValueError(chk_msg("m.portfolio_optimize", len(R), N, N + 5))
    lo, hi = _opt_check_bounds(lower, upper, nm)
    _opt_check_alpha(alpha, "portfolio_optimize")
    if mu is not None:
        mu = pd.Series(_opt_bounds(mu, nm, _NA, "mu"), index=nm)
        if np.isinf(mu.to_numpy()).any():
            chk_stop("c.m_portfolio_optimize")   # seit 1.6.4 ohne Wert
    ppy = rr["ppy"]

    def core(Rx):
        return _opt_core(Rx, method, lo, hi, cov, mu, risk_free, risk_aversion, budget, alpha, ppy, cvar_coarse)

    if cov == "ledoit_wolf" and not weights_only:
        _opt_lw_hint(R.to_numpy(dtype=np.float64), fn)
    # seit 1.7.0: Anlage ohne Schwankung in einem Verfahren, das dafür definiert ist -> Hinweis (die übrigen brechen ab)
    if not weights_only and N > 1 and method not in _OPT_FLACH_ABBRUCH:
        f = flach_spalten(R.to_numpy(dtype=np.float64), nm)
        if f:
            _message(chk_msg("k.flach_hinweis", fn, ", ".join("'%s'" % a for a in f)))
    w = core(R)
    wb = None
    if resample > 0:
        T = len(R)
        if block is None:
            o_blk = np.empty(1)
            _ext.por_block_std(float(T), o_blk)   # seit 1.7.0 im Kern: max(2, round(T^(1/3)))
            block = float(o_blk[0])
        from ._gzu_lib import main_stream
        from ._boo_lib_models import boot_idx_stationary

        A = R.to_numpy(dtype=np.float64)
        S = main_stream(seed, "portfolio_optimize")                           # Hauptstrom
        wbm = np.empty((int(resample), N))
        for bb in range(int(resample)):
            idx = np.asarray(boot_idx_stationary(T, T, block, stream=S), dtype=np.int64) - 1
            wbm[bb, :] = core(pd.DataFrame(A[idx, :], columns=nm)).to_numpy()
        wb = pd.DataFrame(wbm, columns=nm)
        o_w = np.empty(int(N))
        x_wb = np.ascontiguousarray(np.asarray(wbm.ravel(order="F"), dtype=np.float64).ravel())
        _ext.por_resample_mean(x_wb, float(wbm.shape[0]), float(N), o_w)
        w = pd.Series(o_w, index=nm)   # seit 1.7.0 im Kern
    if weights_only:
        _opt_summary(w, R, ppy, cov, risk_free, alpha, weights_only=True)
        return w
    out = _opt_summary(w, R, ppy, cov, risk_free, alpha)
    res = SimLevOptimization(out)
    res["method"] = method
    res["bounds"] = pd.DataFrame(np.vstack([lo, hi]), index=["lower", "upper"])
    res["resampled"] = wb
    res["cov_type"] = cov
    res["frequency"] = frequency
    res["n_obs"] = len(R)
    return res


def _opt_summary(w, R, ppy, cov_type, risk_free, alpha, weights_only=False):
    """``.opt_summary``: Kennzahlen eines Gewichtsvektors (seit 1.7.0 im Kern, por_opt_summary); ``weights_only``
    (portfolio_rolling): nur die Prüfung der Volatilität mit ihrer Warnung."""
    A = R.to_numpy(dtype=np.float64)
    nm = list(w.index)
    wv = w.to_numpy(dtype=np.float64)
    N = wv.size
    S = _opt_cov_m(A, cov_type, ppy)
    x = np.concatenate([wv, S.ravel(order="F")] + ([] if weights_only else [A.ravel(order="F")]))
    o = np.empty(int(9 + 2 * N))
    x = np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())
    _ext.por_opt_summary(x, float(A.shape[0]), float(N), float(ppy), float(risk_free), float(alpha),
                         1.0 if weights_only else 0.0, o)
    fl = o[8 + 2 * N]
    if fl == 2:
        raise ValueError(_R_NA_BED)                             # Volatilität NaN (R: Meldung von if)
    if fl == 1:
        _warn(chk_msg("c.m_opt_summary"))
    if weights_only:
        return None
    rc = o[8:8 + N]
    stats = pd.Series({
        "expected_return": o[0], "volatility": o[1], "sharpe": o[2], "cvar": o[3], "cdar": o[4],
        "diversification_ratio": o[5], "effective_n": o[6], "effective_n_risk": o[7]}, dtype=np.float64)
    risk = pd.DataFrame({"asset": nm, "weight": wv,
                         "volatility_contribution": np.zeros(N) if fl == 1 else rc,
                         "risk_share": o[8 + N:8 + 2 * N]})
    return {"weights": w, "stats": stats, "risk": risk, "alpha": alpha}


def print_SimLevOptimization(x, _return=False):  # noqa: N802 - R-Name
    """``print.SimLevOptimization``."""
    rs = x.get("resampled")
    lines = [_sprintf("SimLev-Optimierung: %s%s (%d Perioden, %s, Kovarianz %s)", x["method"],
                      _sprintf(", Resampling %d", len(rs)) if rs is not None else "", int(x["n_obs"]), x["frequency"],
                      x["cov_type"]), ""]
    r = x["risk"]
    df = pd.DataFrame({"Anlage": list(r["asset"]),
                       "Gewicht": list(np.asarray(_fmt.sprintf("%.1f %%", 100 * r["weight"].to_numpy(dtype=np.float64)),
                                                  dtype=object).ravel()),
                       "Risikoanteil": list(np.asarray(_fmt.sprintf("%.1f %%", 100 * r["risk_share"].to_numpy(
                           dtype=np.float64)), dtype=object).ravel())})
    lines.append(_fmt.print_data_frame(df, row_names=False))
    s = x["stats"]
    lines.append("")
    lines.append(_sprintf("Erwartete Rendite %.2f %% p. a. (historisch), Volatilität %.2f %%, Sharpe %.3f",
                          100 * s["expected_return"], 100 * s["volatility"], s["sharpe"]))
    lines.append(_sprintf("CVaR(%g) %.2f %% je Periode, CDaR(%g) %.2f %% (kumuliert)", float(x["alpha"]),
                          100 * s["cvar"], float(x["alpha"]), 100 * s["cdar"]))
    lines.append(_sprintf("Diversifikationsverhältnis %.2f, effektive Anzahl: Gewichte %.1f, Risiko %.1f",
                          s["diversification_ratio"], s["effective_n"], s["effective_n_risk"]))
    txt = "\n".join(lines)
    if _return:
        return txt
    print(txt)
    return x


def plot_SimLevOptimization(x, width=700, height=420):  # noqa: N802 - R-Name
    """``plot.SimLevOptimization``: Gewichte und Risikoanteile je Anlage als gruppierte Balken (SVG).

    Liefert ``(svg, data)``; ``data["weights"]``: ``asset``, ``weight``, ``risk_share`` (Anteile).
    Über ``x.plot()`` bzw. ``simlev.plot(x)`` entsteht daraus ein ``SimLevPlot``.
    """
    r = x["risk"]
    a = [str(v) for v in r["asset"]]
    wr = np.asarray(r["weight"], dtype=np.float64).ravel()
    sr = np.asarray(r["risk_share"], dtype=np.float64).ravel()
    w = 100 * wr
    s_ = 100 * sr
    vals = [float(v) for v in np.concatenate([w, s_, [0.0]]) if math.isfinite(v)]
    ymax = max(vals) * 1.08
    ymin = _jl_min(0.0, min(vals))
    L, R, T, B = 60.0, 20.0, 40.0, 50.0
    pw = width - L - R
    ph = height - T - B

    def py(v):
        return T + ph * (1 - (v - ymin) / (ymax - ymin))
    out = ["<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%s\" height=\"%s\" viewBox=\"0 0 %s %s\" "
           "font-family=\"sans-serif\">" % (_jl_str(width), _jl_str(height), _jl_str(width), _jl_str(height)),
           "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>",
           "<text x=\"%s\" y=\"22\" text-anchor=\"middle\" font-size=\"15\" font-weight=\"bold\">%s</text>"
           % (_jl_str(width / 2), _esc("Gewichte und Risikoanteile (%s)" % x["method"]))]
    for t in _alloc_ticks(ymin, ymax):
        out.append("<line x1=\"%s\" x2=\"%s\" y1=\"%s\" y2=\"%s\" stroke=\"#e5e5e5\"/>"
                   % (_jl_str(L), _jl_str(L + pw), _alloc_c(py(t)), _alloc_c(py(t))))
        out.append("<text x=\"%s\" y=\"%s\" text-anchor=\"end\" font-size=\"11\">%s</text>"
                   % (_jl_str(L - 6), _alloc_c(py(t) + 4), _alloc_c(t)))
    out.append("<text x=\"16\" y=\"%s\" font-size=\"12\" transform=\"rotate(-90 16 %s)\" text-anchor=\"middle\">%%</text>"
               % (_jl_str(T + ph / 2), _jl_str(T + ph / 2)))
    K = len(a)
    gw = pw / max(K, 1)
    for k in range(K):
        x0 = L + k * gw + gw * 0.15
        bw = gw * 0.35
        for j, (v, col) in enumerate(((float(w[k]), "#2C6E9B"), (float(s_[k]), "#B5562B"))):
            if not math.isfinite(v):
                continue
            y1 = py(_jl_max(v, 0.0))
            y0 = py(_jl_min(v, 0.0))
            out.append("<rect x=\"%s\" y=\"%s\" width=\"%s\" height=\"%s\" fill=\"%s\"/>"
                       % (_alloc_c(x0 + j * bw), _alloc_c(y1), _alloc_c(bw), _alloc_c(y0 - y1), col))
        out.append("<text x=\"%s\" y=\"%s\" text-anchor=\"middle\" font-size=\"11\">%s</text>"
                   % (_alloc_c(L + (k + 1 - 0.5) * gw), _jl_str(T + ph + 18), _esc(a[k])))
    for j, (lab, col) in enumerate((("Gewicht", "#2C6E9B"), ("Risikoanteil", "#B5562B"))):
        yy = T + 6 + j * 16
        out.append("<rect x=\"%s\" y=\"%s\" width=\"10\" height=\"10\" fill=\"%s\"/>" % (_jl_str(L + pw - 110), _jl_str(yy), col))
        out.append("<text x=\"%s\" y=\"%s\" font-size=\"11\">%s</text>" % (_jl_str(L + pw - 95), _jl_str(yy + 9), lab))
    out.append("</svg>")
    data = {"weights": pd.DataFrame({"asset": a, "weight": wr, "risk_share": sr})}
    return "\n".join(out) + "\n", data


# ═══════════════════════════════════════════════════════════════════════════
# portfolio_frontier
# ═══════════════════════════════════════════════════════════════════════════

class SimLevFrontier(RList):
    """Ergebnis von :func:`portfolio_frontier` (R-Klasse ``SimLevFrontier``)."""

    r_class = ("SimLevFrontier",)

    def format(self):
        return print_SimLevFrontier(self, _return=True)

    # ``plot`` (SVG, ``SimLevPlot``) wird am Modulende über ``_plot_method`` gesetzt.


def portfolio_frontier(x, *, assets=None, n=40, lower=0, upper=1, cov=_COVS, risk_free=0, frequency=_FREQS):
    """Effizienzgrenze: für ``n`` Risikoaversionen von 1e4 bis 0.02 (logarithmisch) ``max mu'w - gamma/2 w'Sigma w`` unter denselben Grenzen wie :func:`portfolio_optimize`.

    Berechnet Mean-Variance-effiziente Long-only-Portfolios unter denselben Grenzen wie ``portfolio_optimize()``:
    Für ``n`` Risikoaversionen γ von 1e4 bis 0.02 (logarithmisch gestuft) wird max μ'w - (γ)/(2) w'Σ w gelöst, mit
    historischen Mitteln und Kovarianz (annualisiert). Eingabe und Renditeberechnung wie bei
    ``portfolio_optimize()`` (Kurs-DataFrame mit ``date`` oder Matrix einfacher Periodenrenditen als Anteil); die
    Grenzen werden ebenso geprüft (unerfüllbare Grenzen sind ein Fehler). ``print`` zeigt den Punkt mit der
    kleinsten Volatilität ("Minimum-Varianz") und den mit der höchsten Sharpe Ratio, ``plot`` zeichnet die Grenze
    mit den Einzelanlagen und markiert den Punkt mit der höchsten Sharpe Ratio.

    Args:
        x: DataFrame mit Spalte ``date`` (Date) und Kursspalten (Kursniveaus, keine Renditen) oder numerische
            Matrix bzw. DataFrame ohne ``date`` mit einfachen Periodenrenditen als Anteil (Zeilen = Perioden,
            Spalten = Anlagen; ohne Spaltennamen ``A1``, ``A2``, ...).
        assets: Zeichenvektor der zu verwendenden Spalten. ``None`` (Standard) = alle numerischen Spalten außer
            ``date`` bzw. alle Spalten der Matrix.
        n: Anzahl der Risikoaversionen (ganze Zahl, Standard 40). Punkte mit (auf 6 Stellen) gleicher Rendite und
            Volatilität werden nur einmal behalten; das Ergebnis kann daher weniger Zeilen haben.
            Seit 1.6.4 höchstens 10^6.
        lower, upper: Unter- und Obergrenzen der Gewichte als Anteil (0.6 = 60 %): Skalar für alle Anlagen,
            benannter Vektor (nicht genannte Anlagen erhalten 0 bzw. 1; unbekannte Namen sind ein Fehler) oder
            unbenannter Vektor mit genau einem Wert je Anlage (in der Reihenfolge der Spalten; andere Längen sind
            ein Fehler). Standard 0 und 1. Keine NA; ``lower`` >= 0 (Long-only). Erforderlich ist sum(lower) <= 1
            <= sum(upper) und lower <= upper. ``Inf`` in ``upper`` bedeutet keine Obergrenze und wird als 1
            geführt (auch in ``bounds``); andere Obergrenzen > 1 wirken ebenfalls wie 1, erzeugen aber eine
            Warnung (vermutlich Prozent statt Anteil, z. B. 26 statt 0.26).
        cov: Kovarianzschätzer: ``"sample"`` (Standard, Stichprobe), ``"ledoit_wolf"`` (Schrumpfung auf skalierte
            Einheitsmatrix, Ledoit & Wolf 2004), ``"ewma"`` (exponentiell gewichtet, Halbwertszeit ein Viertel der
            Stichprobe, 5 bis 52 Perioden), ``"denoise"`` (Marchenko-Pastur-Rauschfilter, Laloux et al. 1999) oder
            ``"gerber"`` (Gerber-Statistik, Gerber et al. 2022) oder ``"gerber_a1"`` (seit 1.6.6; bis 1.6.5
            ``"gerber"``; siehe ``portfolio_optimize``).
        risk_free: Risikoloser Zins in Prozent p. a. (Standard 0) für ``max_sharpe`` und die ausgewiesene Sharpe
            Ratio.
        frequency: Renditefrequenz: ``"week"`` (Standard), ``"day"`` oder ``"month"``. Bei Kursdaten Aggregation
            (ISO-Woche, Kalendermonat); bei einer Renditematrix nur die Perioden je Jahr (52, 252, 12).
            Seit 1.6.6: bei ``"day"`` nur gemeinsame Handelstage aller Anlagen (Attribut ``filled``
            aus ``series_align()``, ohne ``filled`` die Regel der Indikatoren; fehlende Kurse zählen nicht); die
            Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie ``calendar="intersect"``). Bis 1.6.5 jede Zeile
            mit Nullrenditen an den Feiertagen einzelner Anlagen.

    Returns:
        Objekt der Klasse ``SimLevFrontier`` mit ``frontier`` (DataFrame je Punkt: ``expected_return``,
        ``volatility`` als Anteil p. a., ``sharpe`` mit ``risk_free`` (``NA`` bei Volatilität 0), dann je Anlage
        eine Gewichtsspalte), ``assets`` (DataFrame der Einzelanlagen: ``asset``, ``expected_return``,
        ``volatility``, Anteil p. a.), ``risk_free`` und ``frequency``. Methoden ``print`` und ``plot``.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        R = pd.DataFrame(rng.normal([0.002, 0.001, 0.0005], [0.03, 0.02, 0.01], (520, 3)), columns=["aktien", "reits", "anleihen"])
        ef = simlev.portfolio_frontier(R, n=20, upper=0.7)
        print(ef["frontier"].head(3))
    """
    cov = _match_arg(cov, _COVS, "cov", fn="portfolio_frontier")
    frequency = _match_arg(frequency, _FREQS, "frequency", fn="portfolio_frontier")
    fn = "portfolio_frontier"                                  # seit 1.6.4 vor der Rechnung
    assets = _opt_check_x(x, assets, fn)
    from ._kon_dependence import _e4_count
    from ._ipr_pruefen import SL_MAX_GITTER
    n = _e4_count(n, fn, "n", hi=SL_MAX_GITTER)
    risk_free = chk_num1(risk_free, fn, "risk_free")
    rr = _opt_returns(x, assets, frequency)
    R = rr["R"]
    nm = [str(c) for c in R.columns]
    lo, hi = _opt_check_bounds(lower, upper, nm)
    A = R.to_numpy(dtype=np.float64)
    if cov == "ledoit_wolf":
        _opt_lw_hint(A, fn)
    S = _opt_cov_m(A, cov, rr["ppy"])
    _opt_check_cov(S, nm)
    # seit 1.7.0 im Kern (frontier): Raster, quadratische Programme, Rendite, Volatilität, Sharpe Ratio, doppelte Punkte
    W, ret, vol, sh, keep, m, avol, nneg, code, msg = _core.frontier(A, S, lo, hi, rr["ppy"], int(n), risk_free)
    if code == 4:
        raise ValueError(msg)
    if nneg:
        _sw.warn("NaNs produced", UserWarning, stacklevel=2)          # sqrt(diag(S)) wie R
    fr = pd.DataFrame({"expected_return": ret, "volatility": vol, "sharpe": sh})
    for j, a in enumerate(nm):
        fr[a] = W[:, j]
    fr = fr.loc[keep].copy()
    fr.index = np.flatnonzero(keep) + 1
    res = SimLevFrontier()
    res["frontier"] = fr
    res["assets"] = pd.DataFrame({"asset": nm, "expected_return": m, "volatility": avol}, index=nm)
    res["risk_free"] = risk_free
    res["frequency"] = frequency
    return res


def print_SimLevFrontier(x, _return=False):  # noqa: N802 - R-Name
    """``print.SimLevFrontier``: Minimum-Varianz und Max.-Sharpe-Punkt."""
    f = x["frontier"]
    sh = f["sharpe"].to_numpy(dtype=np.float64)
    ks = [] if np.isnan(sh).all() else [_front_best(f)]
    j = _which_min(f["volatility"].to_numpy(dtype=np.float64), 0)
    idx = _unique([j] + ks)
    show = f.iloc[idx].copy()
    show.index = ["Minimum-Varianz", "Max. Sharpe"][:len(show)]
    for c in show.columns:
        show[c] = np.asarray(_fmt.r_round(show[c].to_numpy(dtype=np.float64), 4), dtype=np.float64)
    txt = "Effizienzgrenze: %d Punkte\n%s" % (len(f), _fmt.print_data_frame(show))
    if _front_flat(f):
        txt += "\n" + chk_msg("c.front_flach")
    if _return:
        return txt
    print(txt)
    return x


def plot_SimLevFrontier(x, width=700, height=480):  # noqa: N802 - R-Name
    """``plot.SimLevFrontier``: Effizienzgrenze (Linie) mit Einzelanlagen und dem Punkt mit der
    höchsten Sharpe Ratio (SVG).

    Liefert ``(svg, data)`` mit ``frontier`` (``volatility``, ``expected_return``), ``assets``
    (``asset``, ``volatility``, ``expected_return``) und ``max_sharpe`` (Anteile p. a.).
    """
    f = x["frontier"]
    a = x["assets"]
    fvol = np.asarray(f["volatility"], dtype=np.float64).ravel()
    fret = np.asarray(f["expected_return"], dtype=np.float64).ravel()
    avol = np.asarray(a["volatility"], dtype=np.float64).ravel()
    aret = np.asarray(a["expected_return"], dtype=np.float64).ravel()
    fv, fr, av, ar = 100 * fvol, 100 * fret, 100 * avol, 100 * aret
    xmax = 1.18 * max(float(v) for v in np.concatenate([fv, av, [1e-9]]) if math.isfinite(v))
    ys = [float(v) for v in np.concatenate([fr, ar]) if math.isfinite(v)]
    ymin = min(ys) - 0.3
    ymax = max(ys) + 0.3
    L, R, T, B = 60.0, 20.0, 40.0, 50.0
    pw = width - L - R
    ph = height - T - B

    def px(v):
        return L + pw * v / xmax

    def py(v):
        return T + ph * (1 - (v - ymin) / (ymax - ymin))
    out = ["<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%s\" height=\"%s\" viewBox=\"0 0 %s %s\" "
           "font-family=\"sans-serif\">" % (_jl_str(width), _jl_str(height), _jl_str(width), _jl_str(height)),
           "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>",
           "<text x=\"%s\" y=\"22\" text-anchor=\"middle\" font-size=\"15\" font-weight=\"bold\">Effizienzgrenze</text>"
           % _jl_str(width / 2)]
    for t in _alloc_ticks(0.0, xmax):
        out.append("<line x1=\"%s\" x2=\"%s\" y1=\"%s\" y2=\"%s\" stroke=\"#e5e5e5\"/>"
                   % (_alloc_c(px(t)), _alloc_c(px(t)), _jl_str(T), _jl_str(T + ph)))
        out.append("<text x=\"%s\" y=\"%s\" text-anchor=\"middle\" font-size=\"11\">%s</text>"
                   % (_alloc_c(px(t)), _jl_str(T + ph + 16), _alloc_c(t)))
    for t in _alloc_ticks(ymin, ymax):
        out.append("<line x1=\"%s\" x2=\"%s\" y1=\"%s\" y2=\"%s\" stroke=\"#e5e5e5\"/>"
                   % (_jl_str(L), _jl_str(L + pw), _alloc_c(py(t)), _alloc_c(py(t))))
        out.append("<text x=\"%s\" y=\"%s\" text-anchor=\"end\" font-size=\"11\">%s</text>"
                   % (_jl_str(L - 6), _alloc_c(py(t) + 4), _alloc_c(t)))
    out.append("<text x=\"%s\" y=\"%s\" text-anchor=\"middle\" font-size=\"12\">Volatilität (%% p. a.)</text>"
               % (_jl_str(L + pw / 2), _jl_str(height - 10)))
    out.append("<text x=\"16\" y=\"%s\" font-size=\"12\" transform=\"rotate(-90 16 %s)\" text-anchor=\"middle\">"
               "Rendite (%% p. a., historisch)</text>" % (_jl_str(T + ph / 2), _jl_str(T + ph / 2)))
    pts = " ".join("%s,%s" % (_alloc_c(px(v)), _alloc_c(py(r_))) for v, r_ in zip(fv.tolist(), fr.tolist())
                   if math.isfinite(v) and math.isfinite(r_))
    out.append("<polyline points=\"%s\" fill=\"none\" stroke=\"#2C6E9B\" stroke-width=\"2\"/>" % pts)
    for k, nm in enumerate(a["asset"]):
        out.append("<circle cx=\"%s\" cy=\"%s\" r=\"4\" fill=\"#B5562B\"/>"
                   % (_alloc_c(px(av[k])), _alloc_c(py(ar[k]))))
        out.append("<text x=\"%s\" y=\"%s\" text-anchor=\"middle\" font-size=\"10\">%s</text>"
                   % (_alloc_c(px(av[k])), _alloc_c(py(ar[k]) - 8), _esc(nm)))
    sh = np.asarray(f["sharpe"], dtype=np.float64).ravel()
    k = None if np.isnan(sh).all() else _front_best(f)
    if k is not None:
        cx, cy = px(fv[k]), py(fr[k])
        out.append("<polygon points=\"%s,%s %s,%s %s,%s\" fill=\"#3E8E5A\"/>"
                   % (_alloc_c(cx), _alloc_c(cy - 6), _alloc_c(cx - 5), _alloc_c(cy + 4), _alloc_c(cx + 5),
                      _alloc_c(cy + 4)))
    out.append("</svg>")
    ks = [] if k is None else [k]
    data = {"frontier": pd.DataFrame({"volatility": fvol, "expected_return": fret}),
            "assets": pd.DataFrame({"asset": [str(v) for v in a["asset"]], "volatility": avol, "expected_return": aret}),
            "max_sharpe": pd.DataFrame({"volatility": fvol[ks], "expected_return": fret[ks]})}
    return "\n".join(out) + "\n", data


# ═══════════════════════════════════════════════════════════════════════════
# portfolio_rolling
# ═══════════════════════════════════════════════════════════════════════════

def _err_text(e):
    return str(e.args[0]) if getattr(e, "args", None) and isinstance(e.args[0], str) else str(e)


def portfolio_rolling(data, assets, *, method="min_variance", window=3, every=("month", "quarter", "year"),
                         frequency=_FREQS, periods=None, **kwargs):
    """Rollierende Optimierung (Zielgewichte außerhalb der Stichprobe).

    Optimiert an jedem Entscheidungstermin auf den Renditen des zurückliegenden Fensters und hält die Gewichte bis
    zum nächsten Termin. Das Ergebnis ist eine Zielgewichtsreihe für ``tactical_simulation()``; jede Entscheidung
    nutzt nur Daten bis einschließlich des Entscheidungstags (gehandelt wird in ``tactical_simulation()`` mit
    dessen ``lag``).

    Args:
        data: DataFrame mit Spalte ``date`` (Date) und Kursspalten (Kursniveaus, keine Renditen), z. B. aus
            ``series_align()``. Eine Renditematrix ist hier nicht möglich.
        assets: Zeichenvektor der Kursspalten (Pflicht).
        method: Verfahren wie in ``portfolio_optimize()`` (Zeichenkette, Standard ``"min_variance"``).
        window: Fensterlänge in Jahren (Standard 3).
            Seit 1.6.4 eine ganze Zahl von 1 bis 100 (Jahre).
        every: Entscheidungsrhythmus: ``"month"`` (Standard), ``"quarter"`` oder ``"year"``.
        frequency: Renditefrequenz innerhalb des Fensters: ``"week"`` (Standard, ISO-Woche), ``"day"`` oder
            ``"month"``.
            Seit 1.6.6: bei ``"day"`` nur gemeinsame Handelstage aller Anlagen (Attribut ``filled``
            aus ``series_align()``, ohne ``filled`` die Regel der Indikatoren; fehlende Kurse zählen nicht); die
            Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie ``calendar="intersect"``). Bis 1.6.5 jede Zeile
            mit Nullrenditen an den Feiertagen einzelner Anlagen.
        periods: Seit 1.6.6: Fensterlänge als Zahl der Perioden von ``frequency`` (ganze Zahl >= 2, z. B. 26 Wochen
            oder 18 Monate) statt in Jahren; schließt ``window`` aus (``window`` dann nur mit dem Standardwert 3).
            ``None`` (Standard) = Fenster aus ``window``.
            Seit 1.6.6: bei ``frequency="day"`` zählt ``periods`` gemeinsame Handelstage (die
            letzten ``periods`` Tagesrenditen bis zum Termin), bis 1.6.5 Zeilen.
        **kwargs: Weitere Argumente für ``portfolio_optimize()`` (``lower``, ``upper``, ``cov``, ``mu``,
            ``risk_free``, ``budget``, ``alpha``, ``resample``, ...).

    Returns:
        Objekt der Klasse ``SimLevWeights`` (DataFrame mit ``date`` und einer Gewichtsspalte je Anlage, Anteile
        mit Zeilensumme 1, eine Zeile je Zeile von ``data``); vor dem ersten Entscheidungstermin gleich gewichtet.
        Attribute ``source`` (``"rolling <method>"``), ``decision_rows`` (Zeilennummern der Entscheidungstermine),
        ``failed_dates`` (Date-Vektor der Termine mit fehlgeschlagener Optimierung, dort Gleichgewichtung; leer,
        wenn keine) und seit 1.6.5 ``turnover`` (Umschlag je Entscheidungstermin, Summe der Beträge der Änderungen
        der Zielgewichte gegenüber dem vorigen Termin, am ersten Termin gegenüber der Gleichgewichtung; der
        einseitige Umschlag ist die Hälfte).

    Details:
        Entscheidungstermine sind die letzten Zeilen jedes Monats, Quartals bzw. Jahres, deren Datum mindestens
        ``window`` Jahre (``window * 365.25`` Tage, gerundet) nach dem ersten Datum liegt. Das Fenster umfasst die
        Zeilen mit Datum im Zeitraum (Termin - ``window * 365.25`` Tage, Termin]. Seit 1.6.6 mit ``periods``: Das
        Fenster umfasst die letzten ``periods`` Renditen der Häufigkeit ``frequency``, also die Zeilen vom
        ``periods``-ten Periodenende vor dem Termin bis zum Termin (Periodenende = letzte Zeile einer ISO-Woche bzw.
        eines Monats, bei ``"day"`` jede Zeile; der Termin zählt als letztes Ende); Entscheidungstermine sind die
        Termine, vor denen es mindestens ``periods`` Periodenenden gibt. Argumentfehler (unbekanntes
        ``method``, unbekannte Argumente in ``...``, unerfüllbare Grenzen) brechen sofort ab. Schlägt eine
        Optimierung an einem Termin fehl (z. B. zu wenige Perioden im Fenster), gilt dort Gleichgewichtung; die
        Funktion warnt mit der Anzahl und der ersten Fehlermeldung. Die Zeilen von ``data`` werden nach ``date``
        sortiert (mit Hinweis, falls nötig).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1825
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        d["aktien"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        d["anleihen"] = 100 * np.cumprod(1 + rng.normal(1e-4, 0.003, n))
        w = simlev.portfolio_rolling(d, ["aktien", "anleihen"], window=2, every="quarter")
        print(w)
    """
    every = _match_arg(every, ("month", "quarter", "year"), "every", fn="portfolio_rolling")
    frequency = _match_arg(frequency, _FREQS, "frequency", fn="portfolio_rolling")
    fn = "portfolio_rolling"
    method = chk_scalar(method)
    if not isinstance(method, str) or method not in _METHODS:   # seit 1.6.4 ohne Wert
        raise ValueError(chk_msg("m.portfolio_rolling", ", ".join(_METHODS)))
    dots = dict(kwargs)
    allowed = [a for a in _PO_FORMALS if a not in ("x", "assets", "method", "frequency")]
    # seit 1.6.4 einheitlich; x und assets setzt portfolio_rolling selbst
    chk_dots(list(dots), allowed, fn, taken=("x", "assets", "method", "frequency"))
    from ._ipr_pruefen import chk_int1, chk_jahre
    from ._abh_dependence import _e4_names
    from ._kon_dependence import _e4_numcol
    window = chk_jahre(window, fn, "window")                     # (ganze Jahre 1 bis 100)
    # seit 1.6.6: Fenster wahlweise als Zahl der Perioden von frequency (periods, ganze Zahl
    # >= 2 wie vol_window in tactical_rotation); schließt window aus (window dann nur mit dem Standardwert 3)
    if periods is not None:
        periods = int(chk_int1(periods, fn, "periods", lo=2, hi=2147483647))
        if float(window) != 3:
            chk_stop("m.window_periods", fn)
    assets = _e4_names(assets, fn, "assets")
    if not isinstance(data, pd.DataFrame) or "date" not in [str(c) for c in data.columns]:
        chk_stop("c.m_portfolio_rolling_2")
    miss = _setdiff(assets, [str(c) for c in data.columns])
    if miss:
        raise ValueError(chk_msg("m.dep_returns", ", ".join(miss)))
    chk_col_nofactor(data, "date", fn)
    for a in assets:
        _e4_numcol(data, a, fn)
    _opt_check_bounds(0 if dots.get("lower") is None else dots["lower"],
                      1 if dots.get("upper") is None else dots["upper"], assets)
    _opt_check_alpha(0.05 if dots.get("alpha") is None else dots["alpha"], "portfolio_rolling")
    if dots.get("mu") is not None:
        _opt_bounds(dots["mu"], assets, _NA, "mu")
    from ._por_dependence import _dep_sort_naht
    data, grenze = _dep_sort_naht(data, "data")   # seit 1.7.0 mit den Nahtstellen der Episoden
    data = data.reset_index(drop=True)
    d = _days(np.asarray(data["date"]))
    n = len(d)
    N = len(assets)
    rows = _period_last(d, every)
    lo_w = None
    if periods is None:
        # seit 1.7.0 im Kern (por_rolling_dates): Termine ab Tag 1 + Fenster, je Termin die erste Zeile mit
        # d > d[i] - Fenster (1-basiert)
        ro = np.empty(int(1 + 2 * len(rows)))
        x_ro = np.concatenate([np.asarray(d, dtype=np.float64), np.asarray(rows, dtype=np.float64)])
        x_ro = np.ascontiguousarray(np.asarray(x_ro, dtype=np.float64).ravel())
        _ext.por_rolling_dates(x_ro, float(n), float(len(rows)), float(window), ro)
        nk, m0 = int(ro[0]), len(rows)
        rows = ro[1:1 + nk].astype(rows.dtype)
        lo_w = ro[1 + m0:1 + m0 + nk].astype(np.int64) - 1
    else:
        pre = _roll_prep(data, d, assets, frequency, grenze)
        hd = pre["hd"] if pre is not None else None
        if pre is None and frequency == "day":
            # seit 1.6.6 auch im Rückfallweg (z. B. Kursspalte vom Typ object) gemeinsame Handelstage wie R und Julia
            # (bis dahin zählte periods hier Zeilen); bei doppelten Namen die erste Spalte wie R
            from ._por_dependence import _dep_trading
            cols = [str(c) for c in data.columns]
            sub = pd.DataFrame({a: data.iloc[:, cols.index(a)] for a in assets})
            sub.attrs = dict(data.attrs)
            hd = np.ascontiguousarray(_dep_trading(sub, assets, np.asarray(d, dtype=np.float64)), dtype=bool)
        # seit 1.7.0 im Kern (core/slc_gre_ret.cpp, sl_ret_roll_lo): Fenster über die letzten periods + 1 Periodenenden
        # bis zum Termin (bei "day" Handelstage); ohne genug Enden kein Termin. lo_p 0-basiert, -1 = keins
        lo_p = np.empty(len(rows), dtype=np.int64)
        _ext.slc_ret_roll_lo(np.ascontiguousarray(d, dtype=np.float64), ("day", "week", "month").index(frequency), hd,
                             np.ascontiguousarray(rows, dtype=np.int64), int(periods), lo_p)
        lo_p = lo_p - 1
        rows = rows[lo_p >= 0]
        lo_p = lo_p[lo_p >= 0]
    if not len(rows):
        chk_stop("c.m_portfolio_rolling_3")
    msg = [""] * len(rows)
    M = np.empty((len(rows), N))
    sub_cols = ["date"] + assets
    if periods is None:
        pre = _roll_prep(data, d, assets, frequency, grenze)   # seit 1.5.1: Kurse und Perioden einmal statt je Fenster
    for k, i1 in enumerate(rows):
        lo = int(lo_p[k]) if periods is not None else int(lo_w[k])
        w = None
        try:
            with warnings.catch_warnings():
                warnings.filterwarnings("ignore", category=SimLevBoundsPercent)
                if pre is not None and lo <= i1 - 1:
                    rr = _roll_returns(pre, lo, i1 - 1, assets, frequency)
                    w = _portfolio_optimize(rr, method=method, frequency=frequency, weights_only=True, **dots)
                else:
                    sel = np.zeros(n, dtype=bool)
                    sel[lo:i1] = True
                    sub = data.loc[sel, sub_cols].reset_index(drop=True)
                    w = portfolio_optimize(sub, assets=assets, method=method, frequency=frequency, **dots)["weights"]
            w = np.asarray(w, dtype=np.float64)
        except Exception as e:  # noqa: BLE001 - wie tryCatch(error = ...)
            msg[k] = _err_text(e)
            w = np.full(N, _NA)
        if np.isnan(w).any() and not msg[k]:
            msg[k] = "Gewichte NA"
        M[k, :] = w
    failed = [k for k in range(len(rows)) if msg[k]]
    if failed:
        f0 = failed[0]
        _warn(chk_msg("m.portfolio_rolling_2", len(failed), len(rows), _fmt.format(_as_dates([d[rows[f0] - 1]]))[0], msg[f0]))
    # seit 1.7.0 im Kern (por_rolling_weights): gescheiterte Termine gleich gewichtet, Umschlag je Termin
    # (Summe |w_neu - w_vorher|, vor dem ersten Termin gleich gewichtet)
    m = len(rows)
    mo = np.empty(int(1 + m * N + m))
    x_m = np.ascontiguousarray(np.asarray(M.ravel(order="F"), dtype=np.float64).ravel())
    _ext.por_rolling_weights(x_m, float(m), float(N), mo)
    M = mo[1:1 + m * N].reshape((m, N), order="F")
    H = _hold_rows_m(n, rows, M)
    H[:rows[0] - 1, :] = mo[0]
    out = _as_weights_m(_as_dates(d), H, assets, "rolling %s" % method)
    out.attrs["decision_rows"] = rows
    out.attrs["failed_dates"] = _as_dates(d[rows[failed] - 1]) if failed else _as_dates(np.zeros(0))
    out.attrs["turnover"] = mo[1 + m * N:]
    return out


class _RetMat:
    """Renditematrix eines Fensters ohne pandas (portfolio_rolling, seit 1.5.1): ``columns``, ``to_numpy()``,
    ``len()`` wie der DataFrame, den ``_opt_returns`` sonst baut."""

    __slots__ = ("A", "columns")

    def __init__(self, A, columns):
        self.A = A
        self.columns = columns

    def __len__(self):
        return self.A.shape[0]

    def to_numpy(self, dtype=None):
        return self.A


def _roll_prep(data, d, assets, frequency, grenze=None):
    """Einmal je ``portfolio_rolling`` (seit 1.5.1; seit 1.7.0 nur noch die Eingaben des Kerns): Kurse als Matrix
    (Spalten nacheinander), Tage und bei ``"day"`` die gemeinsamen Handelstage (seit 1.6.6). ``None`` bei Spalten, die
    nicht eindeutig numerisch sind (dann je Fenster wie bisher)."""
    from ._abh_dependence import _num
    from ._por_dependence import _dep_trading
    cols = [str(c) for c in data.columns]
    if not assets or len(set(assets)) != len(assets) or "date" in assets or any(cols.count(a) != 1 for a in assets):
        return None
    if any(data[a].dtype.kind not in "fiub" for a in assets):
        return None
    n = len(d)
    V = np.empty((n, len(assets)), order="F")
    for j, a in enumerate(assets):
        V[:, j] = _num(data[a])
    hd = None
    if frequency == "day":                                       # seit 1.6.6
        hd = np.ascontiguousarray(_dep_trading(data, assets, np.asarray(d, dtype=np.float64)), dtype=bool)
    return {"V": V, "Vf": np.ascontiguousarray(V.ravel(order="F")), "day": np.ascontiguousarray(d, dtype=np.float64),
            "dates": _as_dates(d), "hd": hd, "grenze": grenze}


def _roll_returns(pre, lo, hi, assets, frequency):
    """Renditen des Fensters ``lo..hi`` (0-basiert, inklusive) wie ``_opt_returns(_dep_returns(Fenster))`` ohne die
    Regel der angebrochenen letzten Periode (seit 1.7.0 im Kern, core/slc_gre_ret.cpp, sl_ret_opt): Prüfung der Kurse im
    Fenster (Meldung wie ``_dep_check_prices``), Fortschreiben nur innerhalb des Fensters (führende Lücken bleiben),
    letzte Zeile je Periode bzw. bei ``"day"`` die gemeinsamen Handelstage mit dem letzten solchen Tag bis ``lo`` als
    Basis, Log-Differenzen, Zeilen mit NA entfallen (bei ``"day"`` auch Tage ohne Bewegung), einfache Renditen und ppy."""
    from ._gnu_dependence import _dep_check_prices
    na = len(assets)
    cap = hi - lo + 2
    R = np.empty(cap * max(na, 1))
    rows = np.empty(cap, dtype=np.int64)
    nr, ppy, _, code, bc = _ext.slc_ret_opt(pre["day"], ("day", "week", "month").index(frequency), pre["hd"], pre["Vf"],
                                            na, lo + 1, hi + 1, True, False, R, rows, pre.get("grenze"))
    if code == 2:
        _dep_check_prices(pre["V"][lo:hi + 1, bc - 1], assets[bc - 1], pre["dates"][lo:hi + 1])   # meldet wie je Fenster
    return _OptReturns(R=_RetMat(R[:nr * na].reshape((nr, na), order="F"), list(assets)), ppy=float(ppy) if nr else _NAN)


# ═══════════════════════════════════════════════════════════════════════════
# portfolio_risk_contributions
# ═══════════════════════════════════════════════════════════════════════════

def portfolio_risk_contributions(x, weights, *, measure=("volatility", "cvar"), alpha=0.05, frequency=_FREQS, cov=_COVS):
    """Risikobeiträge (Euler-Zerlegung) von Volatilität oder historischem CVaR.

    Zerlegt Volatilität oder historischen CVaR eines Portfolios additiv auf die Anlagen: RC_i = w_i ∂ ρ / ∂ w_i,
    Σ_i RC_i = ρ. Für die Volatilität RC_i = w_i (Σ w)_i / σ_p, für den CVaR der mittlere Verlustbeitrag der
    Anlage in den Perioden jenseits des VaR (historische Perioden, in denen der Portfolioverlust mindestens das (1
    - ``alpha``)-Quantil der Verluste erreicht). Eingabe und Renditeberechnung wie bei ``portfolio_optimize()``.

    Args:
        x: DataFrame mit Spalte ``date`` (Date) und Kursspalten (Kursniveaus) oder Matrix einfacher
            Periodenrenditen als Anteil (siehe ``portfolio_optimize()``).
        weights: Benannter Gewichtsvektor (Anteile; Namen = Spalten von ``x``, nur diese Anlagen gehen ein; wird
            nicht normiert; unbenannte Vektoren oder unbekannte Namen sind ein Fehler) oder Objekt der Klasse
            ``SimLevOptimization`` (dessen ``weights``).
        measure: Risikomaß: ``"volatility"`` (Standard, annualisiert) oder ``"cvar"`` (historischer CVaR je
            Periode).
        alpha: Tail-Wahrscheinlichkeit als Anteil für den CVaR (Standard 0.05 = schlechteste 5 % der Perioden), im
            Bereich (0, 0.5].
        frequency, cov: Siehe ``portfolio_optimize()`` (``cov`` nur für ``measure = "volatility"``).
            Seit 1.6.6: bei ``"day"`` nur gemeinsame Handelstage aller Anlagen (Attribut ``filled``
            aus ``series_align()``, ohne ``filled`` die Regel der Indikatoren; fehlende Kurse zählen nicht); die
            Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie ``calendar="intersect"``). Bis 1.6.5 jede Zeile
            mit Nullrenditen an den Feiertagen einzelner Anlagen.

    Returns:
        DataFrame je Anlage: ``asset``, ``weight``, ``contribution`` (Beitrag RC_i; bei ``"volatility"`` als
        Anteil p. a., bei ``"cvar"`` als Anteil je Periode, Verlust positiv), ``share`` (Anteil am Gesamtrisiko),
        ``marginal`` (marginaler Beitrag ∂ ρ / ∂ w_i, bei ``"cvar"`` der mittlere Verlust der Anlage in den
        Tail-Perioden, also ``contribution / weight``, auch für Gewicht 0 definiert). Attribute ``total``
        (Gesamtrisiko in derselben Einheit), ``measure``, ``effective_n`` (1 / Σ share^2) und nur bei
        ``"volatility"`` ``diversification_ratio``.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        R = pd.DataFrame(rng.normal([0.002, 0.001, 0.0005], [0.03, 0.02, 0.01], (520, 3)), columns=["aktien", "reits", "anleihen"])
        print(simlev.portfolio_risk_contributions(R, {"aktien": 0.5, "reits": 0.2, "anleihen": 0.3}))
    """
    measure = _match_arg(measure, ("volatility", "cvar"), "measure", fn="portfolio_risk_contributions")
    frequency = _match_arg(frequency, _FREQS, "frequency", fn="portfolio_risk_contributions")
    cov = _match_arg(cov, _COVS, "cov", fn="portfolio_risk_contributions")
    _opt_check_alpha(alpha, "portfolio_risk_contributions")
    if isinstance(weights, SimLevOptimization):
        weights = weights["weights"]
    fn = "portfolio_risk_contributions"
    names, vals, isnum = _named_vec(weights)
    # seit 1.6.4 auch ohne Inf, Kategorie und Matrix
    if (not isnum or names is None or any(k == "" for k in names) or any(_isna(v) for v in vals)
            or not all(math.isfinite(float(v)) for v in vals) or chk_is_factor(weights)):
        chk_stop("c.m_portfolio_risk_contribut")
    if len(set(names)) < len(names):
        chk_stop("e2.doppelt", fn, "weights")
    if "date" in names:
        chk_stop("e4.date", fn, "weights")
    if isinstance(x, pd.DataFrame) and "date" in [str(c) for c in x.columns]:
        avail = [str(c) for c in x.columns if str(c) != "date"]
    elif isinstance(x, pd.DataFrame) and not isinstance(x.columns, pd.RangeIndex):
        avail = [str(c) for c in x.columns]
    else:
        nc = np.asarray(x).shape[1] if np.ndim(x) == 2 else 1
        avail = ["A%d" % (j + 1) for j in range(nc)]
    unk = _setdiff(names, avail)
    if unk:
        raise ValueError(chk_msg("m.portfolio_risk_contributions", ", ".join("'%s'" % u for u in unk), ", ".join(a for a in avail if a != "date")))
    _opt_check_x(x, names, fn)
    rr = _opt_returns(x, names, frequency)
    R = rr["R"]
    cn = [str(c) for c in R.columns]
    wmap = {}
    for k, v in zip(names, vals):
        wmap.setdefault(k, float(v))
    w = np.array([wmap[c] for c in cn], dtype=np.float64)
    A = R.to_numpy(dtype=np.float64)
    N = w.size
    # seit 1.7.0 im Kern (por_risk_contrib); Meldungen aus den Merkern an den bisherigen Stellen
    if measure == "volatility":
        S, nwarn = _opt_cov_k(A, cov, rr["ppy"])
        o = np.empty(int(3 * N + 5))
        x_rc = np.ascontiguousarray(np.asarray(np.concatenate([w, S.ravel(order="F")]), dtype=np.float64).ravel())
        _ext.por_risk_contrib(x_rc, float(A.shape[0]), float(N), 0.0, float(alpha), o)
        if o[3 * N + 4] != 0:
            _sw.warn("NaNs produced", UserWarning, stacklevel=2)   # sqrt mit negativem Radikanden wie R
    else:
        nwarn = 0
        o = np.empty(int(3 * N + 5))
        x_rc = np.ascontiguousarray(np.asarray(np.concatenate([w, A.ravel(order="F")]), dtype=np.float64).ravel())
        _ext.por_risk_contrib(x_rc, float(A.shape[0]), float(N), 1.0, float(alpha), o)
        _q_meldung(1 if o[3 * N + 3] == 3 else 0)
    if o[3 * N + 3] == 1:
        chk_stop("e4.risiko0", fn)
    rc = o[:N]
    tot = float(o[3 * N])
    out = pd.DataFrame({"asset": cn, "weight": w, "contribution": rc, "share": o[N:2 * N], "marginal": o[2 * N:3 * N]})
    out.attrs["total"] = tot
    out.attrs["measure"] = measure
    out.attrs["effective_n"] = float(o[3 * N + 1])
    if measure == "volatility":
        if nwarn:
            _opt_cov_m(A, cov, rr["ppy"])                          # Warnungen der zweiten Rechnung wie in R
        out.attrs["diversification_ratio"] = float(o[3 * N + 2])
    return out


# ═══════════════════════════════════════════════════════════════════════════
# portfolio_cpcv
# ═══════════════════════════════════════════════════════════════════════════

class SimLevCPCV(RList):
    """Ergebnis von :func:`portfolio_cpcv` (R-Klasse ``SimLevCPCV``)."""

    r_class = ("SimLevCPCV",)

    def format(self):
        return print_SimLevCPCV(self, _return=True)


def portfolio_cpcv(x, *, assets=None, methods=("equal", "inverse_vol", "min_variance", "risk_parity", "max_sharpe"),
                   n_groups=6, test_groups=2, purge=2, embargo=2, frequency=_FREQS):
    """Kombinatorische Kreuzvalidierung von Optimierungsverfahren (CPCV, Lopez de Prado 2018).

    Teilt die Historie in ``n_groups`` zeitlich zusammenhängende Gruppen und bildet alle Kombinationen von
    ``test_groups`` Testgruppen. Je Aufteilung wird auf den übrigen Gruppen optimiert - mit einer Sperrzone
    (``purge``) von Perioden an den Grenzen zu den Testgruppen und einem ``embargo`` danach, damit sich Trainings-
    und Testdaten nicht über Autokorrelation beeinflussen - und das Ergebnis auf den Testgruppen bewertet. Statt
    eines einzelnen Backtests entsteht so je Verfahren eine Verteilung der Out-of-Sample-Kennzahlen über die
    Aufteilungen (nicht über zusammengesetzte Backtest-Pfade) (Lopez de Prado 2018, Kap. 12).

    Reihen ohne Schwankung (seit 1.7.0):
        Eine Anlage ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs
        oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.

    Args:
        x: DataFrame mit Spalte ``date`` (Date) und Kursspalten (Kursniveaus) oder Matrix einfacher
            Periodenrenditen als Anteil (siehe ``portfolio_optimize()``).
        assets: Zeichenvektor der Spalten. ``None`` (Standard) = alle numerischen Spalten außer ``date`` bzw. alle
            Spalten der Matrix.
        methods: Zeichenvektor von Verfahren aus ``portfolio_optimize()`` (Standard ``["equal", "inverse_vol",
            "min_variance", "risk_parity", "max_sharpe"]``) oder benannte Liste von Argumentlisten für
            ``portfolio_optimize()`` (z. B. ``{"mv": {"method": "min_variance", "cov": "ledoit_wolf"}}``).
        n_groups: Anzahl Gruppen insgesamt (ganze Zahl >= 2, Standard 6).
            Seit 1.6.4 höchstens 10^8.
        test_groups: Anzahl Testgruppen je Aufteilung (ganze Zahl, Standard 2, kleiner als ``n_groups``); es gibt
            choose(n_groups, test_groups) Aufteilungen.
        purge, embargo: Sperrzone und Embargo in Perioden der gewählten Frequenz (Zeilen der Renditen, ganze
            Zahlen >= 0, je Standard 2).
            Seit 1.6.4 höchstens 10^8.
        frequency: Siehe ``portfolio_optimize()``.
            Seit 1.6.6: bei ``"day"`` nur gemeinsame Handelstage aller Anlagen (Attribut ``filled``
            aus ``series_align()``, ohne ``filled`` die Regel der Indikatoren; fehlende Kurse zählen nicht); die
            Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie ``calendar="intersect"``). Bis 1.6.5 jede Zeile
            mit Nullrenditen an den Feiertagen einzelner Anlagen.

    Returns:
        Objekt der Klasse ``SimLevCPCV`` mit

        - splits: DataFrame je Verfahren und Aufteilung: ``method``, ``split``, ``return`` (arithmetisches Mittel,
          annualisiert, Anteil p. a.), ``volatility`` (Anteil p. a.), ``sharpe`` (annualisiert, ohne risikolosen
          Zins), ``cdar`` (CDaR bei 5 % der kumulierten, nicht aufgezinsten Testrenditen, Anteil).
        - summary: DataFrame je Verfahren, absteigend nach mittlerer Sharpe Ratio: ``method``, ``mean``, ``sd``,
          ``q10``, ``q50``, ``q90`` (der Sharpe Ratio über die Aufteilungen), ``volatility``, ``cdar`` (Mittel),
          ``best_share`` (Anteil der Aufteilungen, in denen das Verfahren die höchste Sharpe Ratio hat, 0 bis 1).

        sowie ``n_splits``, ``n_groups``, ``test_groups``, ``frequency`` und ``failed`` (DataFrame der
        fehlgeschlagenen Optimierungen mit ``method``, ``split``, ``message`` oder ``None``). Methode ``print``.

    Details:
        Eingabe und Renditeberechnung wie bei ``portfolio_optimize()``; die Gruppen sind etwa gleich lange,
        zusammenhängende Abschnitte der Periodenrenditen. Konkret werden vor jeder Testgruppe ``purge``
        Trainingsperioden entfernt und nach jeder Testgruppe ``max(purge, embargo)`` Perioden (Sperrzone und
        Embargo beginnen beide direkt nach dem Testende; bei 0 entfällt die jeweilige Sperrzone). Trainiert wird
        mit denselben Perioden je Jahr wie die Bewertung (bei Kursdaten aus den Daten geschätzt). Die Testgruppen
        einer Aufteilung werden für die Kennzahlen aneinandergehängt. Unbekannte Verfahren oder Argumente sind
        sofort ein Fehler; Verfahren, deren Optimierung in einer Aufteilung fehlschlägt, fehlen dort (mit Warnung,
        Einzelheiten in ``failed``); schlagen alle fehl, bricht die Funktion mit der ersten Fehlermeldung ab.

    Literatur:
        Lopez de Prado, M. (2018), Advances in Financial Machine Learning, Wiley, Kap. 7 und 12.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        R = pd.DataFrame(rng.normal([0.002, 0.001, 0.0005], [0.03, 0.02, 0.01], (520, 3)), columns=["aktien", "reits", "anleihen"])
        print(simlev.portfolio_cpcv(R, methods=["equal", "inverse_vol", "min_variance"], n_groups=5, test_groups=2))
    """
    frequency = _match_arg(frequency, _FREQS, "frequency", fn="portfolio_cpcv")
    fn = "portfolio_cpcv"                                      # seit 1.6.4 vor der Rechnung
    assets = _opt_check_x(x, assets, fn)
    from ._abh_dependence import _e4_names
    from ._kon_dependence import _e4_count
    # seit 1.6.4 Bausteine der Tabelle eingabe (ohne Wert); Obergrenze
    n_groups = _e4_count(n_groups, fn, "n_groups", lo=2)
    test_groups = _e4_count(test_groups, fn, "test_groups")
    purge = _e4_count(purge, fn, "purge", lo=0)
    embargo = _e4_count(embargo, fn, "embargo", lo=0)
    n_groups_v, test_groups_v = n_groups, test_groups
    ng = int(n_groups)
    tg = int(test_groups)
    purge = int(purge)
    embargo = int(embargo)
    if tg >= ng:
        chk_stop("c.m_portfolio_cpcv")
    if isinstance(methods, (str, list, tuple, np.ndarray, pd.Series)) and \
            all(isinstance(m, str) for m in ([methods] if isinstance(methods, str) else list(methods))):
        methods = _e4_names(methods, fn, "methods", no_date=False)
    rr = _opt_returns(x, assets, frequency)
    R = rr["R"]
    Tn = len(R)
    flach_stop(fn, R.to_numpy(dtype=np.float64), [str(c) for c in R.columns])   # seit 1.7.0: Abbruch
    if isinstance(methods, str):
        methods = [methods]
    if isinstance(methods, (list, tuple, np.ndarray)) and all(isinstance(m, str) for m in methods) and len(methods):
        specs = {str(m): {"method": str(m)} for m in methods}
    elif isinstance(methods, Mapping) and len(methods) and all(str(k) != "" for k in methods.keys()):
        specs = {str(k): v for k, v in methods.items()}
    else:
        chk_stop("c.m_portfolio_cpcv_2")
    allowed_args = [a for a in _PO_FORMALS if a not in ("x", "assets", "frequency")]
    for nm, sp in specs.items():
        if not isinstance(sp, Mapping) or any(str(k) == "" for k in sp.keys()):
            chk_stop("c.m_portfolio_cpcv_3", nm)
        if sp.get("method") is not None and not isinstance(chk_scalar(sp["method"]), str):
            chk_stop("text", fn, "methods$%s$method" % nm)       # seit 1.6.4
        if sp.get("method") is not None and sp["method"] not in _METHODS:
            raise ValueError(chk_msg("m.portfolio_cpcv", sp["method"], ", ".join(_METHODS)))
        bad = [k for k in sp.keys() if k not in allowed_args]
        if bad:
            chk_stop("c.m_portfolio_cpcv_4", nm, ", ".join("'%s'" % b for b in _unique(bad)))
    grp = np.asarray(_st().cut(np.arange(1, Tn + 1), ng, labels=False), dtype=np.float64).astype(np.int32)
    combos = _combn(ng, tg)                                   # seit 1.7.0 wie utils::combn (Kern sl_r_combn)
    A = R.to_numpy(dtype=np.float64)
    cn = [str(c) for c in R.columns]
    rows = []
    fails = []
    warned = []
    for cidx, comb in enumerate(combos, start=1):
        test, train = _core.pf_cpcv_masks(grp, comb, purge, embargo)   # seit 1.7.0 im Kern (Sperrzonen wie R)
        Rtr = _OptReturns(R=pd.DataFrame(A[train, :], columns=cn), ppy=rr["ppy"])
        Rte = A[test, :]
        for nm, sp in specs.items():
            w = None
            try:
                with warnings.catch_warnings(record=True) as wl:
                    warnings.simplefilter("always")
                    w = portfolio_optimize(Rtr, frequency=frequency, **dict(sp))["weights"]
                _replay(wl, nm, warned)
            except Exception as e:  # noqa: BLE001 - wie tryCatch(error = ...)
                try:
                    _replay(wl, nm, warned)
                except NameError:
                    pass
                fails.append({"method": nm, "split": cidx, "message": _err_text(e)})
                w = None
            if w is None:
                continue
            r = _mat_vec(Rte, w[cn].to_numpy(dtype=np.float64))
            k = np.empty(4)
            x_r = np.ascontiguousarray(np.asarray(r, dtype=np.float64).ravel())
            _ext.por_cpcv_metrics(x_r, float(rr["ppy"]), 0.0, k)   # seit 1.7.0 im Kern (por_cpcv_metrics)
            rows.append({"method": nm, "split": cidx, "return": k[0], "volatility": k[1], "sharpe": k[2], "cdar": k[3]})
    fl = pd.DataFrame(fails, columns=["method", "split", "message"]) if fails else None
    if not rows:
        raise ValueError(chk_msg("m.drop_rows", fl["method"].iloc[0], int(fl["split"].iloc[0]), fl["message"].iloc[0]))
    if fl is not None:
        _warn(chk_msg("m.drop_rows_2", len(fl), len(combos) * len(specs), fl["method"].iloc[0], int(fl["split"].iloc[0]), fl["message"].iloc[0]))
    sp = pd.DataFrame(rows, columns=["method", "split", "return", "volatility", "sharpe", "cdar"])
    from ._r._collate import r_key   # split(): Stufen nach R's Kollation
    lv = sorted(sp["method"].unique().tolist(), key=r_key)
    M = len(lv)
    pos = {m: i + 1 for i, m in enumerate(lv)}
    x = np.concatenate([np.array([pos[m] for m in sp["method"]], dtype=np.float64)] +
                       [sp[c].to_numpy(dtype=np.float64) for c in ("split", "sharpe", "volatility", "cdar")])
    o = np.empty(int(9 * M + 1))
    x = np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())
    _ext.por_cpcv_summary(x, float(len(sp)), float(M), o)   # seit 1.7.0 im Kern (por_cpcv_summary)
    if o[9 * M] > 0:
        _q_meldung(1)                                          # NA in den Sharpe Ratios: Meldung von quantile
    ordn = o[8 * M:9 * M].astype(np.int64) - 1
    summ = pd.DataFrame({"method": lv, "mean": o[:M], "sd": o[M:2 * M], "q10": o[2 * M:3 * M], "q50": o[3 * M:4 * M],
                         "q90": o[4 * M:5 * M], "volatility": o[5 * M:6 * M], "cdar": o[6 * M:7 * M],
                         "best_share": o[7 * M:8 * M]},
                        columns=["method", "mean", "sd", "q10", "q50", "q90", "volatility", "cdar", "best_share"])
    summ = summ.iloc[ordn].reset_index(drop=True)
    res = SimLevCPCV()
    res["splits"] = sp
    res["summary"] = summ
    res["n_splits"] = len(combos)
    res["n_groups"] = n_groups_v
    res["test_groups"] = test_groups_v
    res["frequency"] = frequency
    res["failed"] = fl
    return res


def _replay(wl, nm, warned):
    """Warnungen aus portfolio_optimize weitergeben; SimLevBoundsPercent nur einmal je Verfahren."""
    for w in wl:
        if issubclass(w.category, SimLevBoundsPercent):
            if nm in warned:
                continue
            warned.append(nm)
        warnings.warn_explicit(w.message, w.category, w.filename, w.lineno)


def print_SimLevCPCV(x, _return=False):  # noqa: N802 - R-Name
    """``print.SimLevCPCV``."""
    s = x["summary"]

    def col(fmt_, v):
        return list(np.asarray(_fmt.sprintf(fmt_, np.asarray(v, dtype=np.float64)), dtype=object).ravel())

    df = pd.DataFrame({"Verfahren": list(s["method"]), "Sharpe Mittel": col("%.3f", s["mean"]),
                       "Sharpe Sd": col("%.3f", s["sd"]), "10 %": col("%.3f", s["q10"]), "90 %": col("%.3f", s["q90"]),
                       "Vola": col("%.2f %%", 100 * s["volatility"]), "CDaR": col("%.2f %%", 100 * s["cdar"]),
                       "bestes Verfahren": col("%.0f %%", 100 * s["best_share"])})
    txt = "CPCV: %d Gruppen, je %d Testgruppen, %d Aufteilungen (%s)\n\n%s" % (
        int(x["n_groups"]), int(x["test_groups"]), int(x["n_splits"]), x["frequency"],
        _fmt.print_data_frame(df, row_names=False))
    if _return:
        return txt
    print(txt)
    return x


# plot-Methoden (SVG, ``SimLevPlot``) wie Julias ``_plot_method(plot_SimLevOptimization, …)``
from ._iau_svg import _plot_method  # noqa: E402

SimLevOptimization.plot = _plot_method(plot_SimLevOptimization, "SimLevOptimization")
SimLevFrontier.plot = _plot_method(plot_SimLevFrontier, "SimLevFrontier")

# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402

quiet_fp(globals(), list(__all__) + ["_cov", "_mat_vec", "_opt_summary", "_portfolio_optimize"])
