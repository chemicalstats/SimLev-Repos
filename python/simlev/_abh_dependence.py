"""Abhängigkeiten, Tail-Risiko und Drittvariablen (Gegenstück zu ``r/R/abh_dependence.R``).

- :func:`dependence_analysis`  Korrelationen (Pearson, Spearman, Kendall),
  empirische Tail-Abhängigkeit, Exceedance-Korrelationen, Copula-Fits,
  rollierende Korrelation, DCC(1,1) und bedingte Analyse nach Regimen von
  Drittvariablen mit Block-Bootstrap-Konfidenzintervallen
- :func:`copula_fit`           Gauss, t, Clayton, Gumbel, Frank inkl. Rotationen
- :func:`tail_dependence`      empirische Tail-Koeffizienten und
  Exceedance-Korrelationen je Quantil
- :func:`dependence_dcc`              DCC(1,1) nach Engle (2002)
- :func:`quantile_regression`         lineare Quantilsregression
- :func:`tail_regression`      Renditequantile in Abhängigkeit von Drittvariablen
- :func:`tail_covar`       CoVaR / Delta-CoVaR (Adrian & Brunnermeier 2016)
- :func:`dependence_validate`  erhalten Bootstrap-Pfade die Abhängigkeitsstruktur?

Diese Datei enthält: _RNAN, _boot_boo(), _boot_gnu(), _sl_gla(), _sl_gpa(), _sl_gzu(), _e4_names(),
  _e4_data(), _e4_disjoint(), _e4_probs(), _e4_breaks(), _e4_pick(), _num(), _pobs(),
  _combn2(), _complete_rows(), _sprintf(), _sprintf_vec(), _bincode(), _as_matrix(), _cor(), _cor1(),
  _dep_returns(), _as_names(), _kendall(), _COP_FAM, _COP_R_LEN, _cop_code(), _cop_name_ok(), _cop_default(),
  _COP_EXPERIMENTELL, _cop_experimentell(), _COP_CRIT, _cop_std(), _cop_criterion(), _cop_crit_code(),
  _cop_fit_core(), _finite_pairs(), _tail_frame(), _f64(), _tail_dep_fun(), _signif_str(), _dep_regimes(), _i32(),
  _pairs_cols(), _rbind_named(), SimLevDependence(), _print_dependence(), _plot_dependence(),
  _plot_tail_regression(), _plot_covar(), _qr_decomp(), _qr_scale(), _qr_unscale(), SimLevTailRegression(),
  _lm_coef(), SimLevCoVaR().
Hüllen im Modul simlev._ext: src/_ext_abh.cpp (slc_cop_fit, slc_dep_basis, slc_dep_boot, slc_dep_cond_stats,
  slc_dep_dcc, slc_dep_pair_stats, slc_dep_path_pick, slc_dep_paths_sum, slc_dep_regime_breaks, slc_dep_tail);
  src/_ext_gre.cpp (slc_ret_dep); Rechnung in slc_abh_cop.cpp, slc_abh_cop.h, slc_abh_dep.cpp, slc_abh_dep.h,
  slc_gkx_ctx.cpp, slc_gre_ret.cpp, slc_gre_ret.h (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _abh_dependence_core as _core
from . import _ext
from ._r import fmt as _fmt
from ._r.rlist import RList
from ._r.stats_sort import _bincode as _st_bincode   # C-Kern sl_r_bincode (seit 1.6.0)
from ._r.stats_sort import _warn as _st_warn
from ._ipr_pruefen import _match_arg
from ._gnu_util import _stats
from ._gnu_util import _fmt1
from ._gnu_util import _message as message
from ._ipr_pruefen import flach_stop  # seit 1.7.0

__all__ = [
    "copula_fit", "tail_dependence", "dependence_dcc", "dependence_analysis", "quantile_regression",
    "tail_regression", "tail_covar", "dependence_validate", "SimLevDependence", "SimLevTailRegression", "SimLevCoVaR"
]


_RNAN = float("nan")     # R's NaN


# ═════════════════════════════════════════════════════════════════════════════
# Zugriff auf gemeinsame Bausteine (andere Bearbeiter; erst beim Aufruf laden)
# ═════════════════════════════════════════════════════════════════════════════

def _boot_boo():
    from . import _boo_bootstrap
    return _boo_bootstrap


def _boot_gnu():
    from . import _gnu_bootstrap
    return _gnu_bootstrap


def _sl_gla():
    """Zufall der C-Bibliothek slc: ``simlev._gzu_lib``."""
    from . import _gla_lib_linalg
    return _gla_lib_linalg


def _sl_gpa():
    """Threads der C-Bibliothek slc: ``simlev._gpa_lib``."""
    from . import _gpa_lib
    return _gpa_lib


def _sl_gzu():
    """Zufall der C-Bibliothek slc: ``simlev._gzu_lib``."""
    from . import _gzu_lib
    return _gzu_lib


# ═════════════════════════════════════════════════════════════════════════════
# Eingabeprüfung Abhängigkeit, Regime, Optimierung, Backcast, Szenarien (seit 1.6.4; Hilfen in
# _ipr_pruefen.py, Bausteine e4.* der Tabelle eingabe). Gegenstücke in abh_dependence.R und abh_dependence.jl.
# ═════════════════════════════════════════════════════════════════════════════

from ._ipr_pruefen import (chk_bool1, chk_choice, chk_cols, chk_col_nofactor, chk_df, chk_fmt, chk_int1,  # noqa: E402
                       chk_is_factor, chk_msg, chk_name1, chk_nofactor, chk_num1, chk_scalar, chk_stop)


def _e4_names(x, fn, arg, null_ok=False, no_date=True):
    """Vektor nicht leerer Namen (Spalten) ohne NA und ohne doppelte, mindestens einer; mit ``no_date`` nicht
    ``'date'`` (R ``.e4_names``). Ergebnis als Liste."""
    if x is None and null_ok:
        return None
    chk_nofactor(x, fn, arg)
    v = [x] if isinstance(x, str) else (list(x) if isinstance(x, (list, tuple, pd.Series, pd.Index)) or
                                        (isinstance(x, np.ndarray) and x.ndim == 1) else None)
    if not v or not all(isinstance(c, str) and c != "" for c in v):
        chk_stop("e3.namen", fn, arg)
    v = [str(c) for c in v]
    if len(set(v)) < len(v):
        chk_stop("e2.doppelt", fn, arg)
    if no_date and "date" in v:
        chk_stop("e4.date", fn, arg)
    return v


def _e4_data(data, cols, fn):
    """Kursdaten: Tabelle mit Spalte ``date`` (keine Kategorie) und den Zahlenspalten ``cols``
    (R ``.e4_data``)."""
    chk_df(data, fn, "data")
    chk_cols(data, ["date"] + list(cols), fn)
    chk_col_nofactor(data, "date", fn)
    for k in cols:
        _e4_numcol(data, k, fn)
    return data


def _e4_disjoint(a, b, fn, arg_a, arg_b):
    """Keine gemeinsame Spalte in ``a`` und ``b`` (R ``.e4_disjoint``)."""
    if set(a or []) & set(b or []):
        chk_stop("e4.gemeinsam", fn, arg_a, arg_b)
    return a


def _e4_probs(x, fn, arg):
    """Vektor von Anteilen echt zwischen 0 und 1 ohne doppelte Werte (R ``.e4_probs``). Ergebnis: float64-Feld."""
    chk_nofactor(x, fn, arg)
    try:
        _e4_vec(x, fn, arg)
        a = np.atleast_1d(np.asarray(x.to_numpy() if isinstance(x, pd.Series) else x, dtype=np.float64))
    except (ValueError, TypeError):
        a = None
    if a is None or not (np.isfinite(a).all() and ((a > 0) & (a < 1)).all() and np.unique(a).size == a.size):
        chk_stop("e4.anteile", fn, arg)
    return a


def _e4_breaks(breaks, conditions, fn):
    """breaks: ``None`` oder nach Spalten aus ``conditions`` benannte Liste (dict) streng steigender Zahlengrenzen
    ohne NA (Länge >= 2; R ``.e4_breaks``)."""
    if breaks is None:
        return breaks
    if not isinstance(breaks, Mapping) or not all(isinstance(k, str) and k != "" for k in breaks):
        chk_stop("e4.breaks", fn)
    for k, b in breaks.items():
        if k not in (conditions or []):
            chk_stop("e4.breaks_name", fn, k)
        ok = not chk_is_factor(b)
        if ok:
            try:
                _e4_vec(b, fn, "breaks")
                a = np.atleast_1d(np.asarray(b.to_numpy() if isinstance(b, pd.Series) else b, dtype=np.float64))
                ok = a.size >= 2 and not np.isnan(a).any() and bool((np.diff(a) > 0).all())
            except (ValueError, TypeError):
                ok = False
        if not ok:
            chk_stop("e4.breaks", fn)
    return breaks


def _e4_pick(v, nm, fn, arg):
    """Auswahl als Name aus ``nm`` oder ganze Zahl 1 bis ``len(nm)`` (R ``.e4_pick``). Ergebnis: Einzelwert."""
    v = chk_scalar(v)
    if isinstance(v, str):
        if v not in nm:
            chk_stop("auswahl", fn, arg, ", ".join('"%s"' % c for c in nm))
    else:
        chk_int1(v, fn, arg, lo=1, hi=len(nm))
    return v


# ═════════════════════════════════════════════════════════════════════════════
# Kleine R-Hilfen (base-Semantik)
# ═════════════════════════════════════════════════════════════════════════════


def _num(x):
    """``as.numeric(x)`` für Spalten/Vektoren (nicht Zahlen -> NA)."""
    if isinstance(x, (pd.Series, pd.Index)):
        x = x.to_numpy()
    a = np.asarray(x)
    if a.dtype.kind in "fiub":
        return a.astype(np.float64).ravel()
    out = np.empty(a.size)
    for i, v in enumerate(a.ravel()):
        try:
            out[i] = _NAN if v is None else float(v)
        except (TypeError, ValueError):
            out[i] = _NAN
    return out


def _pobs(x):
    """Pseudo-Beobachtungen (Ränge / (n + 1); seit 1.7.0 im Kern, abh_pobs)."""
    x = np.asarray(x, dtype=np.float64).ravel()
    o = np.empty(x.size)
    _ext.abh_pobs(np.ascontiguousarray(x), o)
    return o


def _combn2(k):
    """``combn(k, 2)`` als Liste von (i, j) (0-basiert) in R-Reihenfolge (seit 1.7.0 über ``sl_r_combn``)."""
    if k < 2:
        return []
    from ._r.stats_sort import combn
    c = np.asarray(combn(int(k), 2), dtype=np.int64)
    return [(int(c[t, 0]) - 1, int(c[t, 1]) - 1) for t in range(c.shape[0])]


def _complete_rows(*cols):
    ok = np.ones(len(cols[0]) if cols else 0, dtype=bool)
    for c in cols:
        a = np.asarray(c)
        if a.dtype.kind == "M":
            ok &= ~np.isnat(a)
        elif a.dtype.kind in "fc":
            ok &= ~np.isnan(a)
        elif a.dtype == object:
            ok &= np.array([not (v is None or (isinstance(v, float) and math.isnan(v))) for v in a], dtype=bool)
    return ok


def _sprintf(fmt, *args):
    r = _fmt.sprintf(fmt, *args)
    if isinstance(r, str):
        return r
    a = np.asarray(r, dtype=object).ravel()
    return a.tolist()


def _sprintf_vec(fmt, *args):
    r = _fmt.sprintf(fmt, *args)
    if isinstance(r, str):
        return [r]
    return [str(s) for s in np.asarray(r, dtype=object).ravel()]


def _bincode(x, breaks, right=True, include_lowest=False):
    """``.bincode`` (Intervallnummern 1..; 0 = NA; seit 1.6.0 C-Kern ``sl_r_bincode``)."""
    code = _st_bincode(np.asarray(x, dtype=np.float64).ravel(), breaks, right, include_lowest)
    return np.where(np.isnan(code), 0, code).astype(np.int64)


def _as_matrix(X):
    """Matrix und Spaltennamen (``as.matrix``)."""
    if isinstance(X, pd.DataFrame):
        return X.to_numpy(dtype=np.float64), [str(c) for c in X.columns]
    if isinstance(X, pd.Series):
        return X.to_numpy(dtype=np.float64).reshape(-1, 1), None
    a = np.asarray(X, dtype=np.float64)
    if a.ndim == 1:
        a = a.reshape(-1, 1)
    return a, None


# ── Statistik-Bausteine (über simlev._r.stats/linalg und die C-Bibliothek simlev._gzu_lib) ──

def _cor(x, y=None, method="pearson"):
    return _stats().cor(x, y, method=method)


def _cor1(x, y, method="pearson"):
    r = _cor(np.asarray(x, dtype=np.float64), np.asarray(y, dtype=np.float64), method=method)
    return float(np.asarray(r, dtype=np.float64).ravel()[0])


def _dep_returns(data, assets, conditions=None, frequency="week", drop_flat=True):
    """Periodenrenditen und verzögerte Zustandsvariablen (R: ``.dep_returns``)."""
    if not isinstance(data, pd.DataFrame) or "date" not in data.columns:
        chk_stop("c.m_dep_returns")
    assets = _as_names(assets)
    conditions = _as_names(conditions)
    miss = [c for c in dict.fromkeys(assets + conditions) if c not in data.columns]
    if miss:
        raise ValueError(chk_msg("m.dep_returns", ", ".join(miss)))
    d, dd, hd, X, Z, grenze = _dep_inputs(data, assets, conditions, frequency)
    nr = d.size
    na, nz = len(assets), len(conditions)
    # seit 1.7.0 im Kern (core/slc_gre_ret.cpp, sl_ret_dep): Periodenenden, Fortschreiben (führende Lücken bleiben),
    # Log-Renditen, Zustand am Ende der Vorperiode, Zeilen ohne fehlende Rendite (bei "day" mit Bewegung)
    cap = max(nr, 1)
    rows = np.empty(cap, dtype=np.int64)
    R = np.empty(cap * max(na, 1))
    Zo = np.empty(cap * max(nz, 1))
    # seit 1.7.0 Lückenregel (Regel 1): keine Rendite über eine Periode ohne eigenen Kurs, mit Hinweis je Spalte
    gap = np.zeros(max(na, 1), dtype=np.int64)
    k, code = _ext.slc_ret_dep(dd, ("day", "week", "month").index(frequency), hd,
                               np.ascontiguousarray(X.ravel(order="F")), na,
                               None if Z is None else np.ascontiguousarray(Z.ravel(order="F")), nz, bool(drop_flat), 1,
                               rows, R, Zo, gap[:na] if na else gap[:0], grenze)
    if code == 1:
        raise ValueError("subscript out of bounds")       # Tabelle ohne Zeilen bei "week"/"month" (wie R)
    for j, a in enumerate(assets):
        if gap[j] > 0:
            message(chk_msg("kal.luecke_rendite", a, int(gap[j])))
    R = R[:k * na].reshape((k, na), order="F")
    Zo = Zo[:k * nz].reshape((k, nz), order="F")
    out = pd.DataFrame({"date": d[rows[:k] - 1]})
    for j, a in enumerate(assets):
        out[a] = R[:, j].copy()
    for j, cn in enumerate(conditions):
        out[cn] = Zo[:, j].copy()
    return out


def _as_names(x):
    if x is None:
        return []
    if isinstance(x, str):
        return [x]
    return [str(v) for v in (x.tolist() if isinstance(x, (np.ndarray, pd.Series, pd.Index)) else x)]


def _kendall(x, y=None):
    """Kendalls Tau-b; für eine Matrix die Korrelationsmatrix (R: ``.kendall``).

    Bei nicht endlichen Werten wie ``stats::cor(method = "kendall")``.
    """
    if y is None and (isinstance(x, pd.DataFrame) or (isinstance(x, np.ndarray) and x.ndim == 2)):
        if isinstance(x, pd.DataFrame):
            names = [str(c) for c in x.columns]
            A = x.to_numpy(dtype=np.float64)
        else:
            names = None
            A = np.asarray(x, dtype=np.float64)
        if not np.isfinite(A).all():
            r = _cor(A if names is None else pd.DataFrame(A, columns=names), None, method="kendall")
            return r
        k = A.shape[1]
        M = np.eye(k)
        for i in range(k - 1):
            for j in range(i + 1, k):
                M[i, j] = M[j, i] = _core.kendall_tau_core(A[:, i], A[:, j])
        if names is not None:
            return pd.DataFrame(M, index=names, columns=names)
        return M
    xa = _num(x)
    ya = _num(y)
    if not np.isfinite(xa).all() or not np.isfinite(ya).all():
        return _cor1(xa, ya, method="kendall")
    return _core.kendall_tau_core(xa, ya)


# ── Familien im Kern (seit 1.6.6; core/slc_abh_cop.h), wie in R/abh_dependence.R ──
_COP_FAM = {"independence": 0, "gaussian": 1, "t": 2, "clayton": 3, "gumbel": 4, "frank": 5, "joe": 6,
            "galambos": 7, "tawn1": 8, "tawn2": 9}
_COP_R_LEN = 8


def _cop_code(fam):
    """Name "<familie>[_<rotation>]" -> (Nummer, Rotation) (Name vorher geprüft)."""
    base = fam.split("_", 1)[0]
    rot = fam.split("_", 1)[1] if "_" in fam else "0"
    return _COP_FAM[base], int(rot)


def _cop_name_ok(f):
    base = f.split("_", 1)[0]
    rot = f.split("_", 1)[1] if "_" in f else ""
    return (base in _COP_FAM and base != "independence" and rot in ("", "90", "180", "270")
            and not (base in ("gaussian", "t", "frank") and rot != ""))


def _cop_default(tau):
    """Standardliste nach dem Vorzeichen von tau (seit 1.7.1 die sechs Familien der Vergleichspakete in der Reihenfolge
    des Kerns, Familie und Drehung 0, 180, 90, 270; bis 1.7.0 dazu Galambos, tawn1, tawn2; Vorzeichen seit 1.7.0 im
    Kern, abh_threshold)."""
    o_thr = np.empty(1)
    _ext.abh_threshold(np.ascontiguousarray(np.asarray([tau], dtype=np.float64).ravel()), 0.0, 0.0, o_thr)
    if o_thr[0] == 1:
        return ["gaussian", "t", "clayton", "clayton_180", "gumbel", "gumbel_180", "frank", "joe", "joe_180"]
    return ["gaussian", "t", "clayton_90", "clayton_270", "gumbel_90", "gumbel_270", "frank", "joe_90", "joe_270"]


# Experimentelle Familien (seit 1.7.1): nur mit Namen in families, Hinweis einmal je Sitzung und Funktion
_COP_EXPERIMENTELL = ("galambos", "tawn1", "tawn2")


def _cop_experimentell(families, fn):
    """Hinweis "experimentell", wenn families Galambos oder Tawn enthält (wie R ``.cop_experimentell``)."""
    from ._ipr_pruefen import _experimentell
    if any(str(f).split("_", 1)[0] in _COP_EXPERIMENTELL for f in families):
        _experimentell("%s(families: galambos, tawn1, tawn2)" % fn)


# Auswahlkriterium "bic_aic" (seit 1.7.1: Unabhängigkeit nach BIC, sonst Familie nach AIC), "aic" oder "bic"
_COP_CRIT = ("bic_aic", "aic", "bic")


def _cop_std(families):
    """families ``None`` oder ``"all"`` (allein): Standardliste."""
    return families is None or (isinstance(families, str) and families == "all") or \
        (isinstance(families, (list, tuple)) and list(families) == ["all"])


def _cop_criterion(criterion, fn, standard="aic"):
    """Auswahlkriterium wie R ``.cop_criterion``: ohne Angabe ``standard`` ("bic_aic" bei der Standardliste, sonst
    "aic" wie bis 1.7.0)."""
    if isinstance(criterion, (tuple, list)) and list(criterion) == list(_COP_CRIT):
        return standard
    return chk_choice(criterion, fn, "criterion", list(_COP_CRIT))


def _cop_crit_code(crit):
    """Kriterium im Kern (SL_COP_AIC 0, SL_COP_BIC 1, SL_COP_BIC_AIC 2)."""
    return ["aic", "bic", "bic_aic"].index(crit)


def _cop_fit_core(family, u, v, opt=0):
    """Anpassung im Kern: SL_COP_R_LEN Felder (par1, par2, nll, k, aic, bic, edge, flag) und Tail unten, oben; opt =
    Schalter SL_COP_FIT_* (core/slc_abh_cop.h; 1 = Güte an den gezeigten Parametern, wie copula_fit)."""
    f, r = _cop_code(family)
    res = np.zeros(_COP_R_LEN + 2, dtype=np.float64)
    _ext.slc_cop_fit(f, r, np.ascontiguousarray(u, dtype=np.float64), np.ascontiguousarray(v, dtype=np.float64),
                     _sl_gpa().nthreads(), res, int(opt))
    return res


def _finite_pairs(x, y):
    x = _num(x)
    y = _num(y)
    ok = np.isfinite(x) & np.isfinite(y)
    return x[ok], y[ok]


def copula_fit(x, y, families=None, *, criterion=("bic_aic", "aic", "bic")):
    """Copulas an zwei Reihen anpassen (Pseudo-ML auf Rängen, Auswahl per AIC oder BIC).

    Passt mehrere bivariate Copula-Familien an zwei Reihen (z. B. Periodenrenditen zweier Anlagen) an und vergleicht
    sie. Seit 1.7.1 entscheidet im Standard zuerst das BIC, ob überhaupt Abhängigkeit vorliegt, danach wählt das AIC die
    Familie (Details). Pseudo-Maximum-Likelihood auf Rängen (Genest, Ghoudi & Rivest 1995): Die Reihen werden in
    Pseudo-Beobachtungen Rang / (n + 1) umgerechnet, die Ränder gehen also nicht ein. Familien: Gauß-, t-, Clayton-,
    Gumbel- und Frank-Copula, seit 1.6.6 auch Joe-, Galambos- und Tawn-Copula. Clayton, Gumbel, Joe, Galambos und Tawn
    erfassen asymmetrische Tails: Clayton die gemeinsamen Abstürze (unterer Tail), die übrigen gemeinsame Anstiege; die
    um 180 Grad rotierten Varianten jeweils umgekehrt. Bei negativer Abhängigkeit (z. B. Aktien und Anleihen in
    Deflationsphasen) werden die um 90/270 Grad rotierten Varianten verwendet. Kendalls Tau wird intern in O(n log n)
    berechnet (gleiches Ergebnis wie ``stats::cor(method = "kendall")``).

    Experimentell: Die Familien ``galambos``, ``tawn1`` und ``tawn2`` (mit allen Drehungen) sind seit 1.7.1
    experimentell: Sie gehören nicht zur Standardliste (auch nicht zu ``"all"``) und werden nur gerechnet, wenn
    ``families`` sie mit Namen nennt. Grund: Die Vergleichspakete kennen Galambos nicht (Tawn schätzt rvinecopulib mit
    drei Parametern), und bei Extremwert-Daten senkt ihre Aufnahme die Treffer der Gumbel-Copula (selbst eine
    Extremwert-Copula): In einem Abgleich nur mit simulierten Daten traf die Wahl bis 1.7.0 (mit Galambos und Tawn)
    bei Gumbel-Daten die wahre Familie in 42,8 % der Fälle, ohne sie in 72,8 % (um 180 Grad gedreht 50,0 gegen
    80,6 %), in der Studie zum Standard (Gumbel-Daten aller Drehungen, Prüfdaten, Wahl nach dem AIC) in 48,5 gegen 82,1 %. Der Fehlgriff ist oft
    knapp: Wo Galambos oder Tawn gewannen, lag die wahre Familie in 59 % der Fälle weniger als 2 AIC-Punkte zurück.
    Daten aus Extremwert-Copulas nähert der Standard mit der Gumbel-Copula an. Auf Daten aus Galambos- oder Tawn-Copulas passen sie besser (in der Studie 2,8 bis 27,9 höhere Log-Likelihood
    je Datensatz bei 250 bis 2 500 Werten); für die Wahl der Familie ist ein Nutzen nicht belegt. Der erste Aufruf mit einer dieser Familien in einer Sitzung gibt einen Hinweis; die
    Umgebungsvariable ``SIMLEV_EXPERIMENTAL=0`` schaltet ihn ab. Aufrufe mit einer eigenen Familienliste rechnen wie bis
    1.7.0.

    Args:
        x, y: Numerische Vektoren gleicher Länge (z. B. Renditen; nur die Ränge zählen). Paare mit nicht endlichen
            Werten werden entfernt; mindestens 20 Paare nötig.
            Seit 1.6.4 nur Zahlenvektoren (keine Matrix, Liste, Wahrheitswerte, Faktor oder Text).
        families: Zeichenvektor der Familien: ``"gaussian"``, ``"t"``, ``"frank"`` sowie ``"clayton"``, ``"gumbel"``,
            ``"joe"``, ``"galambos"``, ``"tawn1"``, ``"tawn2"`` (die letzten vier seit 1.6.6), diese jeweils optional
            mit Rotation ``"_90"``, ``"_180"`` oder ``"_270"`` (z. B. ``"clayton_180"``). Namen gelten wörtlich
            (``"joe"`` ist nur die ungedrehte Joe-Copula). ``None`` (Standard) = Auswahl nach dem Vorzeichen von
            Kendalls Tau, seit 1.7.1 aus den sechs Familien der Vergleichspakete rvinecopulib und VineCopula: bei Tau >=
            0 ``gaussian``, ``t``, ``clayton``, ``clayton_180``, ``gumbel``, ``gumbel_180``, ``frank``, ``joe``,
            ``joe_180``; sonst ``gaussian``, ``t``, ``frank`` und ``clayton``, ``gumbel``, ``joe`` je mit ``_90`` und
            ``_270``. ``"all"`` (allein) ist dieselbe Liste. Bis 1.7.0 gehörten auch ``galambos``, ``tawn1`` und
            ``tawn2`` mit denselben Drehungen zur Standardliste (die Reihenfolge war gaussian, t, clayton, gumbel,
            frank, joe, galambos, tawn1, tawn2, danach die gedrehten Namen); seit 1.7.1 sind sie experimentell und nur
            mit Namen zu wählen (Abschnitt „Experimentell“). Bis 1.6.5 enthielt die Standardliste weder Joe noch
            Galambos noch Tawn. Rotationen gibt es nicht für die radialsymmetrischen Gauß-, t- und Frank-Copulas; andere
            Namen sind ein Fehler, ebenso eine konstante Reihe. Seit 1.6.4 nicht leer.
        criterion: Auswahl und Sortierung der Tabelle (seit 1.6.6; ``"bic_aic"`` seit 1.7.1): ``"bic_aic"`` =
            Unabhängigkeit, wenn keine Familie ein BIC unter 0 hat (0 ist das BIC der Unabhängigkeits-Copula, die keinen
            Parameter hat), sonst die Familie mit dem kleinsten AIC; die Familien stehen nach dem AIC sortiert.
            ``"aic"`` bzw. ``"bic"``: nur Familien, nach AIC bzw. BIC sortiert, ohne Unabhängigkeits-Zeile. Ohne Angabe
            gilt ``"bic_aic"`` mit der Standardliste (``families = None`` oder ``"all"``) und ``"aic"`` mit einer
            eigenen Familienliste (wie bis 1.7.0; solche Aufrufe rechnen unverändert). Bis 1.7.0 war der Standard immer
            ``"aic"``. Die Spalten ``aic`` und ``bic`` stehen immer beide in der Tabelle.

    Returns:
        DataFrame mit einer Zeile je Familie, aufsteigend nach ``criterion`` (bei ``"bic_aic"`` nach dem AIC) sortiert
        (erste Zeile = gewählte Copula; Gleichstand: die Reihenfolge von ``families``). Seit 1.7.1 steht mit
        ``"bic_aic"`` bei Unabhängigkeit davor die Zeile ``independence`` (wie in den Paaren von ``copula_vine_fit()``:
        ``par1`` und ``par2`` ``NA``, ``loglik``, ``aic``, ``bic``, ``lambda_lower`` und ``lambda_upper`` 0); sie ist
        dann die gewählte Copula, und ``dependence_analysis()`` zeigt für das Paar ``independence``. Spalten:
        ``family``, ``par1`` (Korrelation bei Gauß/t, sonst θ bzw. δ bei Galambos), ``par2`` (Freiheitsgrade der
        t-Copula, höchstens 500; ψ bei ``tawn1``/``tawn2``; sonst ``NA``), ``loglik``, ``aic``, ``bic``,
        ``lambda_lower``, ``lambda_upper`` (implizite Tail-Koeffizienten der Copula, Anteile 0 bis 1; für die um 90/270
        Grad rotierten Familien 0). Attribute ``tau`` (Kendalls Tau) und ``n`` (Anzahl Paare).

    Details:
        Die t-Copula wird über die Profil-Likelihood in den Freiheitsgraden ν geschätzt, weil die Likelihood in ν
        sehr flach ist: für jedes ν eines Rasters (ν = 2 + 2^k, k = -4, …, 12, und ν = ∞, der Grenzfall
        Gauß-Copula) das Maximum in der Korrelation, danach eine eindimensionale Suche um den besten Rasterpunkt.
        Liegt das Maximum bei ν > 500 (auch ν = ∞), steht in ``par2`` 500; seit 1.6.6 gelten ``loglik``, ``aic`` und
        ``bic`` dann für die gezeigten Parameter (ρ, 500) (bis 1.6.5 für das gefundene ν).
        Die Gauß-Copula wird seit 1.6.5 wie die t-Copula über atanh ρ geschätzt (ohne die frühere Schranke |ρ| ≤ 0.995).
        Die Log-Dichte der Frank-Copula rechnet seit 1.6.5 ohne Auslöschung (bis 1.6.4 blieb die Schätzung bei starker
        positiver Abhängigkeit bei θ ≈ 37 stehen). Liegt der Parameter von Clayton, Gumbel oder Frank am Rand starker
        Abhängigkeit des Suchbereichs (Clayton θ bis 60, Gumbel θ bis 61, Frank ±60), gibt die Funktion einen Hinweis; Schätzung, Log-Likelihood und
        AIC dieser Familie sind dann unzuverlässig. Andere Programme begrenzen die Parameter früher (VineCopula: Clayton
        28, Gumbel 17, Frank ±35, Joe 30), weil ihre Formeln darüber überlaufen; SimLev rechnet Dichten und
        h-Funktionen im
        Logarithmus und bleibt bis 60 stabil (seit 1.7.1 auch die Umkehrung der h-Funktion der Frank-Copula, mit der
        Szenarien und Vine-Pfade gezogen werden; bis 1.7.0 löschte sie ab θ ≈ 25 aus: Fehler 2e-3 bei θ = 34, 0,38 bei
        60, Szenarien mit zu schwacher Abhängigkeit, in einer Probe mit θ = 53 Kendalls τ 0,898 statt 0,927). Bei so
        starker Abhängigkeit sind die Reihen fast gleich (Clayton θ = 28
        entspricht Kendalls τ ≈ 0,93, θ = 60 τ ≈ 0,97); liegt das Maximum der Likelihood über der Grenze eines anderen
        Programms, bleibt dieses an seiner Grenze stehen, SimLev findet es. Ebenso seit 1.6.5 für Gauß und t bei
        nahezu vollständiger
        Abhängigkeit (1 - |ρ| ≤ 1e-12, z. B. ein Index gegen seinen eigenen Hebelindex): die Log-Likelihood wächst dort
        unbeschränkt, ihr Wert hängt nur von der Rundung ab und gewinnt den AIC-Vergleich ohne Aussage.
        Neue Familien seit 1.6.6 (Rechnung im gemeinsamen C++-Kern): Joe C = 1 - (ū^θ + v̄^θ - ū^θ v̄^θ)^(1/θ),
        ū = 1 - u, θ ≥ 1 (Joe 2014); Galambos C = u v exp((x^-δ + y^-δ)^(-1/δ)), x = -log u, y = -log v, δ > 0
        (Galambos 1975); Tawn (asymmetrisches logistisches Modell, Tawn 1988) C = exp(-(1 - ψ₁) x - (1 - ψ₂) y -
        ((ψ₁ x)^θ + (ψ₂ y)^θ)^(1/θ)), θ ≥ 1, mit ψ₂ = 1 und ψ = ψ₁ ∈ [0, 1] bei ``tawn1`` (die erste Reihe nimmt
        nur zum Anteil ψ an gemeinsamen Extremen teil) bzw. ψ₁ = 1, ψ = ψ₂ bei ``tawn2``; ψ = 1 ist die
        Gumbel-Copula. Tail-Koeffizienten: Joe λ_U = 2 - 2^(1/θ), Galambos 2^(-1/δ), Tawn ψ + 1 - (ψ^θ +
        1)^(1/θ). Schätzung: Joe in log(θ - 1) auf [log 1e-5, log 60] und Galambos in log δ auf [log 0.01, log
        60] mit Brent wie die übrigen Familien; Tawn mit einem projizierten BFGS in (log(θ - 1), ψ) auf [log
        1e-5, log 60] × [0.05, 1] (untere Grenze: darunter passt sich die Tawn-Copula an
        einzelne Randbeobachtungen an) mit zwei Starts aus der Gumbel-Copula derselben Rotation (der bessere
        Endpunkt zählt; die Gumbel-Lösung mit ψ = 1, wenn sie besser ist). Galambos und Gumbel liegen im AIC oft
        dicht beieinander (beide Extremwert-Copulas). Der Randhinweis gilt auch für diese Familien.
        ``tawn1``/``tawn2`` entsprechen den Tawn-Typen 1/2 des R-Pakets VineCopula, auch gedreht (am Paket
        geprüft): ``tawn1``, ``tawn1_180``, ``tawn1_90``, ``tawn1_270`` sind die Familien 104, 114, 124, 134,
        ``tawn2``, ``tawn2_180``, ``tawn2_90``, ``tawn2_270`` die Familien 204, 214, 224, 234 (dort bei 90 und 270 Grad
        mit negativem θ). Seit 1.7.1; bis 1.7.0 waren die Namen bei 90 und 270 Grad vertauscht (``tawn1_90`` rechnete wie
        224, ``tawn2_90`` wie 124, ebenso 270 Grad): Ergebnisse älterer Versionen mit diesen Namen tragen jetzt den
        anderen Namen. rvinecopulib und pyvinecopulib schätzen eine Tawn-Copula mit drei Parametern.
        Suchbereiche aller Parameter (seit 1.7.0 vollständig genannt): Gauß und t atanh ρ ∈ [-20, 20]; t ν ≥ 2 (Raster
        und Suche wie oben, gezeigt höchstens 500); Clayton θ ∈ [1e-4, 60]; Gumbel und Joe θ - 1 ∈ [1e-5, 60]; Frank
        θ ∈ [-60, 60]; Galambos δ ∈ [0.01, 60]; Tawn θ - 1 ∈ [1e-5, 60] und ψ ∈ [0.05, 1]. Seit 1.7.0 gibt es den
        Randhinweis auch für den zweiten Parameter: ν der t-Copula an der Untergrenze 2 (das Maximum der Likelihood liegt
        dann bei noch schwereren Rändern; Schätzung und AIC der t-Zeile sind dort unzuverlässig) und ψ der Tawn-Copula an
        0.05 (die wahre Abhängigkeit ist dann schwächer, als die Untergrenze zulässt).

        Standard seit 1.7.1 (``families = None`` oder ``"all"``, ``criterion`` ohne Angabe): die sechs Familien,
        Unabhängigkeit nach dem BIC, sonst die Familie nach dem AIC. Bis 1.7.0 verglich die Tabelle nur Familien (15
        Namen, AIC); auch bei unabhängigen Reihen stand oben eine schwach abhängige Familie. Grundlage des neuen
        Standards ist eine Studie nur mit simulierten Daten (echte Märkte sind nicht geprüft): wahre Familien Gauß, t,
        Clayton, Gumbel, Frank und Joe mit Drehungen, Kendalls Tau zwischen 0,1 und 0,6 (auch negativ), 250 bis 2 500
        Werte, dazu unabhängige Reihen und Extremwert-Copulas (Galambos, Tawn). Die Zielgröße (zu 75 % die Trefferquote
        der wahren Familie, zu 15 % die Quote „unabhängig“ bei unabhängigen Reihen, zu 10 % die Trefferquote der besten
        Annäherung bei Extremwert-Daten) lag auf frischen Prüfdaten bei 80,5 gegen 76,2 für die Wahl nur nach dem AIC
        mit denselben sechs Familien (die Unabhängigkeit als Kandidat mit AIC 0) und 62,5 für den Standard bis 1.7.0.
        Bei unabhängigen Reihen wählt der Standard bei 1 000 und 2 500 Werten in 2 % der Fälle eine Familie, bei 250
        Werten in 8,3 % (die vorab gesetzte Grenze von 8 % ist dort knapp verfehlt; der Standard wurde dennoch
        übernommen); das AIC mit der Unabhängigkeit als Kandidat wählt dort in rund 34 % der Fälle eine Familie,
        ``criterion = "aic"`` ohne Unabhängigkeits-Zeile immer.

        Abweichung von den Vergleichspaketen: rvinecopulib und VineCopula wählen mit denselben sechs Familien nach dem
        AIC ohne Unabhängigkeit, also auch bei unabhängigen Reihen eine schwach abhängige Familie. Diese Wahl gibt
        ``criterion = "aic"``: In einem Abgleich mit 1 860 simulierten Datensätzen (in den Paketen Kriterium AIC, ohne
        Vorauswahl ``presel = FALSE``, ohne Unabhängigkeit) wählten SimLev, rvinecopulib und VineCopula in allen Fällen
        dieselbe Familie. Die wahre Familie (zehn Modelle aus Gauß, t mit 4 und 10 Freiheitsgraden, Clayton, Gumbel,
        Frank, Joe und drei gedrehten; Kendalls Tau 0,1, 0,3 und 0,6) trafen damit alle drei gleich oft: bei 250 /
        1 000 / 2 500 Werten in 53,5 / 80,5 / 90,8 % der Fälle. Der Standard seit 1.7.1 wählt anders als die Pakete
        (Unabhängigkeit nach dem BIC); für ihn gelten die Zahlen der Studie oben (andere Daten, mit diesen nicht
        unmittelbar vergleichbar). Die Wahl bis 1.7.0 gibt ``criterion = "aic"`` mit den 15 früheren Namen in
        ``families``. Ob
        überhaupt Abhängigkeit vorliegt, zeigt auch Kendalls Tau (Attribut ``tau``) bzw. der Unabhängigkeitstest in
        ``copula_vine_fit()`` (``independence``).

    Literatur:
        Genest, C., Ghoudi, K. & Rivest, L.-P. (1995), Biometrika 82(3); Joe, H. (2014), Dependence Modeling with
        Copulas; Galambos, J. (1975), Journal of the American Statistical Association 70(351), 674–680; Tawn, J. A.
        (1988), Biometrika 75(3), 397–415.

    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(1)
        z = rng.normal(size=(1000, 2)) @ np.linalg.cholesky([[1, 0.6], [0.6, 1]]).T
        w = np.sqrt(rng.chisquare(4, 1000) / 4)
        print(simlev.copula_fit(z[:, 0] / w, z[:, 1] / w)[["family", "par1", "par2", "aic"]])
    """
    _e4_vec(x, "copula_fit", "x")                              # seit 1.6.4
    _e4_vec(y, "copula_fit", "y")
    if families is not None:
        families = _e4_names(families, "copula_fit", "families", no_date=False)
    lx, ly = len(np.atleast_1d(x)), len(np.atleast_1d(y))
    if lx != ly:
        raise ValueError(chk_msg("m.copula_fit", lx, ly))
    x, y = _finite_pairs(x, y)
    n = x.size
    if n < 20:
        chk_stop("c.m_copula_fit")
    # seit 1.6.6: Joe, Galambos, tawn1, tawn2 mit Rotationen; "all" allein =
    # Liste nach dem Vorzeichen von tau (wie None); criterion sortiert die Tabelle; seit 1.7.1 Standard "bic_aic" bei der
    # Standardliste (Unabhängigkeits-Zeile, wenn keine Familie ein BIC unter 0 hat), sonst "aic"
    if families is not None:
        families = _as_names(families)
    alle = families is not None and list(families) == ["all"]
    crit = _cop_criterion(criterion, "copula_fit", "bic_aic" if families is None or alle else "aic")
    if families is not None and not alle:
        if "all" in families:
            chk_stop("co1.copula_fit_all")
        bad = [f for f in families if not _cop_name_ok(f)]
        if bad:
            raise ValueError(chk_msg("co1.copula_fit_familie", ", ".join("'%s'" % b for b in bad)))
    u = _pobs(x)
    v = _pobs(y)
    tau = _kendall(x, y)
    if not math.isfinite(tau):
        chk_stop("c.m_copula_fit_3")
    if families is None or alle:
        families = _cop_default(tau)
    else:
        _cop_experimentell(families, "copula_fit")
    # seit 1.7.0 alle Familien im Kern (core/slc_abh_cop.cpp, sl_cop_fit); Güte an den gezeigten Parametern (t mit nu > 500:
    # Zeile an (rho, 500), seit 1.6.6); Randhinweis aus Bit 0 von edge
    rows = []
    for fam in families:
        base = fam.split("_", 1)[0]
        r = _cop_fit_core(fam, u, v, 1)
        p1 = float(r[0])
        if int(r[6]) & 1:
            message(chk_msg("c.cop_rand", "copula_fit", fam, _fmt.format(p1, digits=6)))
        if int(r[6]) & 2:                                             # seit 1.7.0 zweiter Parameter am Rand
            message(chk_msg("c.cop_rand2", "copula_fit", fam, _fmt.format(float(r[1]), digits=6),
                            "2" if base == "t" else "0.05"))
        rows.append({"family": fam, "par1": p1, "par2": float(r[1]) if base in ("t", "tawn1", "tawn2") else _NAN,
                     "loglik": -float(r[2]), "aic": float(r[4]), "bic": float(r[5]),
                     "lambda_lower": float(r[8]), "lambda_upper": float(r[9])})
    cols = ["family", "par1", "par2", "loglik", "aic", "bic", "lambda_lower", "lambda_upper"]
    if crit == "bic_aic":
        # seit 1.7.1 im Kern (abh_bic_aic_order): Unabhängigkeit, wenn keine Familie ein BIC unter 0 hat; Reihenfolge nach AIC
        o = np.empty(len(rows) + 1)
        x_bic_aic_order = np.ascontiguousarray(np.asarray([r["aic"] for r in rows] + [r["bic"] for r in rows],
                                                          dtype=np.float64).ravel())
        _ext.abh_bic_aic_order(x_bic_aic_order, float(len(rows)), o)
        rows = [rows[int(k) - 1] for k in o[1:]]
        if o[0] == 1:
            rows.insert(0, {"family": "independence", "par1": _NAN, "par2": _NAN, "loglik": 0.0, "aic": 0.0, "bic": 0.0,
                            "lambda_lower": 0.0, "lambda_upper": 0.0})
        out = pd.DataFrame(rows, columns=cols)
    else:
        out = pd.DataFrame(rows, columns=cols)
        o = np.empty(len(out))
        _ext.kon_order_stable(np.ascontiguousarray(out[crit].to_numpy(dtype=np.float64).ravel()), o)   # order() im Kern
        o = o.astype(np.int64) - 1
        out = out.iloc[o].reset_index(drop=True)
    out.attrs["tau"] = tau
    out.attrs["n"] = n
    return out


def tail_dependence(x, y, q=(0.01, 0.025, 0.05, 0.10, 0.20)):
    """Empirische Tail-Abhängigkeit und Exceedance-Korrelationen.

    Misst für zwei Reihen (z. B. Periodenrenditen), wie oft extreme Werte gemeinsam auftreten, ohne ein
    Copula-Modell anzunehmen: λ_L(q) = #{R_i ≤ q (n + 1), S_i ≤ q (n + 1)} / k und λ_U(q) = #{n + 1 - R_i ≤
    q (n + 1), n + 1 - S_i ≤ q (n + 1)} / k mit den Rängen R_i, S_i (Mittel bei Bindungen; seit 1.6.5 beide
    Ränder spiegelbildlich, bis 1.6.4 oben u_i > 1 - q mit u_i = R_i / (n + 1)) und der Zahl der Ränge im Rand
    k = floor(q (n + 1)). Seit 1.7.0 ist der Teiler k (bis 1.6.6 n q): Bei vollständiger Abhängigkeit (y = x) ohne
    Bindungen ergibt sich genau 1 (bei Bindungen auch weniger), und Werte verschieden langer Reihen oder Regime sind vergleichbar; bei q (n + 1) < 1 (kein Rang im
    Rand) sind beide NA (bis 1.6.6 0). Unter Unabhängigkeit ist λ(q) ≈ q, bei
    Gauß-Abhängigkeit fällt es für q → 0 gegen 0, bei echter Tail-Abhängigkeit bleibt es positiv. Die
    Exceedance-Korrelation (Longin & Solnik 2001) ist die Pearson-Korrelation der Beobachtungen, in denen beide
    Reihen höchstens auf ihrem empirischen q-Quantil (bzw. mindestens auf ihrem (1 - q)-Quantil) liegen.

    Args:
        x, y: Numerische Vektoren gleicher Länge (z. B. Periodenrenditen). Paare mit nicht endlichen Werten werden
            entfernt.
            Seit 1.6.4 nur Zahlenvektoren (keine Matrix, Liste, Wahrheitswerte, Faktor oder Text).
        q: Numerischer Vektor von Tail-Wahrscheinlichkeiten als Anteil echt zwischen 0 und 1 (0.05 = die unteren
            bzw. oberen 5 % der Beobachtungen).

    Returns:
        DataFrame mit einer Zeile je Wert von ``q``: ``q``, ``lower``, ``upper`` (λ_L(q), λ_U(q)),
        ``exceed_lower``, ``exceed_upper`` (Exceedance-Korrelationen; ``NA`` bei weniger als 8 gemeinsamen
        Überschreitungen oder Streuung 0), ``n_lower``, ``n_upper`` (Anzahl der Paare, die gemeinsam im unteren
        bzw. oberen Tail liegen).

    Literatur:
        Longin, F. & Solnik, B. (2001), Journal of Finance 56(2).

    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(1)
        z = rng.normal(size=2000)
        print(simlev.tail_dependence(z + rng.normal(size=2000), z + rng.normal(size=2000), q=[0.05, 0.10]))
    """
    _e4_vec(x, "tail_dependence", "x")                         # seit 1.6.4
    _e4_vec(y, "tail_dependence", "y")
    lx, ly = len(np.atleast_1d(x)), len(np.atleast_1d(y))
    if lx != ly:
        raise ValueError(chk_msg("m.tail_dependence", lx, ly))
    chk_nofactor(q, "tail_dependence", "q")
    qa = np.atleast_1d(np.asarray(q.to_numpy() if isinstance(q, pd.Series) else q))
    if (qa.ndim != 1 or qa.dtype.kind not in "fiu" or not qa.size
            or (~np.isfinite(qa.astype(float)) | (qa <= 0) | (qa >= 1)).any()):   # seit 1.6.4 ohne Wert
        chk_stop("c.m_tail_dependence")
    qa = np.ascontiguousarray(qa.astype(np.float64))
    # seit 1.7.0 im Kern (core/slc_abh_dep.cpp, sl_dep_tail: endliche Paare, Ränge, alle q in einem Aufruf)
    tb = np.empty(6 * qa.size)
    _m, code = _ext.slc_dep_tail(_f64(x), _f64(y), None, None, 0.0, qa, 1, tb)   # seit 1.7.0 Teiler k
    if code == 1:
        chk_stop("c.m_tail_dependence_2")
    return _tail_frame(tb.reshape((qa.size, 6), order="F"), qa)


def _tail_frame(tb, q):
    """Tabelle von :func:`tail_dependence` aus den Kernwerten ``tb`` (Zeile je q: lower, upper, exceed_lower,
    exceed_upper, n_lower, n_upper; auch für ``dependence_analysis``)."""
    rows = []
    for k, p in enumerate(np.asarray(q, dtype=np.float64).tolist()):
        rows.append({"q": p, "lower": float(tb[k, 0]), "upper": float(tb[k, 1]), "exceed_lower": float(tb[k, 2]),
                     "exceed_upper": float(tb[k, 3]), "n_lower": int(tb[k, 4]), "n_upper": int(tb[k, 5])})
    return pd.DataFrame(rows, columns=["q", "lower", "upper", "exceed_lower", "exceed_upper", "n_lower", "n_upper"])


def _f64(x):
    """Zahlenvektor als zusammenhängendes float64-Feld (``as.numeric``)."""
    return np.ascontiguousarray(_num(x))


def _tail_dep_fun(q):
    """``tail_dependence(x, y, q=q)`` als (lower, upper, exceed_lower) für ein geprüftes q in Schleifen
    (``dependence_validate``, ``dependence_analysis``; x, y float-Felder): gleiche Filterung und Meldung ohne
    DataFrame (seit 1.6.4; R ``.tail_dep_fun``). q wie in ``tail_dependence`` umgewandelt; ein q, das dort
    nicht als ein Wert durchgeht, läuft wie bisher über ``tail_dependence``."""
    qa = np.atleast_1d(np.asarray(q.to_numpy() if isinstance(q, pd.Series) else q))
    if qa.ndim != 1 or qa.size != 1 or qa.dtype.kind not in "fiu" or chk_is_factor(q):
        def slow(x, y):
            td = tail_dependence(x, y, q=q)
            return float(td["lower"].iloc[0]), float(td["upper"].iloc[0]), float(td["exceed_lower"].iloc[0])
        return slow
    p = qa.astype(np.float64).tolist()[0]
    if not (math.isfinite(p) and 0 < p < 1):
        return lambda x, y: tail_dependence(x, y, q=q)       # Meldung von tail_dependence

    pa = np.array([p])

    def fast(x, y):
        out = np.empty(6)
        _m, code = _ext.slc_dep_tail(_f64(x), _f64(y), None, None, 0.0, pa, 1, out)
        if code == 1:
            chk_stop("c.m_tail_dependence_2")
        return float(out[0]), float(out[1]), float(out[2])
    return fast


# ═════════════════════════════════════════════════════════════════════════════
# DCC
# ═════════════════════════════════════════════════════════════════════════════

def dependence_dcc(R):
    """DCC(1,1)-Modell (Engle 2002).

    Schätzt zeitvariable Korrelationen zwischen mehreren Renditereihen. Zweistufige Schätzung: univariate
    GARCH(1,1) mit Konstante je Reihe (wie im Bootstrap: Maximum Likelihood unter Normalverteilung mit der
    C-Bibliothek von SimLev, notfalls Momentschätzer; am Rand, seit 1.7.1 auch bei omega <= 1e-6 × Stichprobenvarianz, konstante Schwankung mit Weg "konstant"), danach die Korrelationsdynamik der standardisierten
    Residuen z_t: Q_t = (1 - a - b) Q̄ + a z_(t-1) z_(t-1)' + b Q_(t-1) mit Q_1 = Q̄ (Stichproben-Korrelation der
    z_t) und a, b > 0, a + b < 0.999, per Quasi-Maximum-Likelihood (BFGS mit analytischem Gradienten, ganz in der
    C-Bibliothek von SimLev). Die bedingte Korrelation ist R_t = diag(Q_t)^(-1/2) Q_t diag(Q_t)^(-1/2). Die Schätzung
    ist deterministisch: Den früheren zufälligen Rückfall der GARCH-Stufe (gosolnp mit Startwert aus der Uhrzeit)
    gibt es nicht mehr; die GARCH-Stufe meldet ``method = "ml"`` statt ``"rugarch"``/``"optim"`` (seit 1.0.0). Die
    GARCH-Stufe ist dieselbe Schätzung wie bei ``bootstrap(method = "garch")`` (in einer Probe mit 150 Paaren zu 2 500
    Tagen Weg und Parameter Bit für Bit gleich), warnt aber nicht: Eine Persistenz ab 0,99 oder eine
    Langfrist-Volatilität außerhalb des 0,5- bis 2-Fachen der Daten, bei der ``bootstrap()`` warnt, hatten in einer
    Simulationsstudie (nur simulierte Daten) bei 250 / 500 / 1 250 / 2 500 / 5 000 Tagen 6,5 / 5,5 / 2,7 / 1,1 / 0,1 %
    der GARCH(1,1)-Schätzungen (mit GJR-GARCH zusammen 8,7 / 7,6 / 3,4 / 1,1 / 0,05 %). Urteil (trägt eingeschränkt) und
    Grenzen (Ausreißer) bei ``bootstrap()``.

    Seit 1.7.0 mit Startraster: Die Likelihood hat oft mehrere lokale Maxima. Nach der Schätzung vom bisherigen Start
    (a = 0.03, a + b = 0.98) wird sie auf einem Raster ausgewertet (seit 1.7.1 a in 0.003, 0.006, 0.01, 0.03, 0.05,
    0.1, 0.2, 0.3; b in 1e-6, 0.1, 0.2, 0.3, 0.4, 0.5, 0.7, 0.8, 0.9, 0.95, 0.97; a + b < 0.999; bis 1.7.0 nur a ab
    0.01 und b ab 0.5); ist ein Rasterpunkt besser, folgt eine zweite Schätzung von dort, seit 1.7.1 je Teil des
    Rasters (bisheriges Raster, neue Punkte) vom besten Punkt, und das beste Ergebnis zählt (sonst bleibt die
    Schätzung unverändert). Bei a nahe 0 liegt das beste Maximum oft bei kleinem a und b nahe 0: In einer
    Simulationsstudie (nur simulierte Daten, zwei Reihen mit konstanter oder schwach schwankender Korrelation, 1 250
    Tage) fand eine Suche auf einem feineren Raster mit b unter 0,5 bis 1.7.0 in 4 bis 11 % der Läufe ein um mehr als
    0,001 besseres Maximum, seit 1.7.1 in höchstens 0,3 %. Dazu der Vergleich mit konstanter Korrelation (a = b = 0,
    R_t = Q̄): Likelihood-Quotient LR = 2 (l - l_0) und p-Wert P(chi²_2 > LR) = exp(-LR/2). Der p-Wert ist eine
    Näherung: Unter a = 0 ist b nicht bestimmt. Bei a nahe 0 (Korrelation praktisch konstant) hängt die Likelihood
    kaum von b ab; b streut dann stark und ist nicht zu deuten. Der p-Wert ist bei normalen Schocks
    vorsichtig, bei dicken Rändern nicht immer: In derselben Studie
    (konstante Korrelation 0,5, 500 bis 2 500 Tage) lag der Fehlalarm bei 5 % mit normalen Schocks (mit und ohne
    GARCH-Ränder) bei 1,3 bis 2,4 %, mit dicken Rändern (t mit 5 Freiheitsgraden) bei 4,7 bis 8,5 % und mit der Länge
    steigend; schwache Dynamik (a = 0,01, b = 0,95) wurde bei 500 bis 5 000 Tagen nur in 7 bis 64 % erkannt.

    Args:
        R: Numerische Renditematrix oder DataFrame (Zeilen = Zeit, Spalten = Reihen; mindestens zwei Spalten und
            100 Zeilen, keine fehlenden Werte). Die Einheit ist frei (z. B. Log-Renditen als Anteil); die
            Korrelationen hängen nicht davon ab. Spaltennamen werden übernommen (sonst ``V1``, ``V2``, ...).
            Konstante oder (nahezu) perfekt korrelierte Reihen (singuläre Korrelationsmatrix der standardisierten
            Residuen, kleinster Eigenwert unter 1e-8) sind ein Fehler. Grenze der Einheit: eine Reihe mit Varianz
            unter 1e-16 (Streuung unter 1e-8, z. B. Renditen mal 1e-8) gilt als konstant; die geschätzten
            DCC-Parameter hängen etwa ab der 5. bis 6. Stelle von der Einheit ab (gemessen mit Faktor 0,01 und 100: a
            absolut bis 3e-7, b bis 3e-5; Ursache ist die GARCH-Stufe).
            Seit 1.6.4 geprüft: nur Zahlen, alle endlich.

    Returns:
        Liste mit ``a``, ``b`` (DCC-Parameter), ``loglik`` (Korrelationsteil der Quasi-Log-Likelihood), seit 1.7.0
        ``loglik_const`` (derselbe Teil bei konstanter Korrelation, a = b = 0), ``lr_stat`` (2 (loglik -
        loglik_const), mindestens 0) und ``p_value`` (Näherung exp(-lr_stat/2); klein: die Korrelation schwankt),
        ``correlation`` (Matrix Zeit x Paare der bedingten Korrelationen R_t; Spaltennamen wie ``pairs``),
        ``pairs`` (Paarnamen ``"A ~ B"``), ``garch`` (DataFrame je Reihe: ``series``, ``alpha``, ``beta``,
        ``method`` = Schätzweg der GARCH-Stufe: ``"ml"``, ``"momente"`` oder ``"konstant"``), ``z`` (Matrix der
        standardisierten Residuen) und ``Qbar``.

    Literatur:
        Engle, R. (2002), Journal of Business & Economic Statistics 20(3), 339-350.

    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(1)
        a = rng.normal(0, 0.01, 500); b = 0.5 * a + np.sqrt(0.75) * rng.normal(0, 0.01, 500)
        fit = simlev.dependence_dcc(np.column_stack([a, b]))
        print(fit["a"], fit["b"])
    """
    # seit 1.6.4: nur Zahlen (Matrix oder Tabelle mit Zahlenspalten), endlich (Doku: keine fehlenden Werte)
    if isinstance(R, pd.DataFrame):
        for k in R.columns:
            _e4_numcol(R, k, "dependence_dcc")
    elif not (isinstance(R, np.ndarray) and R.ndim == 2 and R.dtype.kind in "fiu"):
        chk_stop("e4.matrix", "dependence_dcc")
    Rm, nm = _as_matrix(R)
    if not np.isfinite(Rm).all():
        chk_stop("e3.werte", "dependence_dcc", "R")
    if Rm.shape[1] < 2 or Rm.shape[0] < 100:
        chk_stop("c.m_dependence_dcc")
    if nm is None:
        nm = ["V%d" % (j + 1) for j in range(Rm.shape[1])]
    fg = _boot_boo()._fit_garch11
    g = [fg(Rm[:, j], quiet=True) for j in range(Rm.shape[1])]
    Z = np.column_stack([np.asarray(gi["z"], dtype=np.float64) for gi in g])
    # seit 1.7.0 ab den Residuen im Kern (core/slc_abh_dep.cpp, sl_dep_dcc): Streuung 0, Qbar, kleinster Eigenwert,
    # Schätzung (deterministisch) und Filter; seit 1.7.0 mit Startraster und Vergleich mit konstanter Korrelation
    # (Regeln 1 und 2 von sl_dep_dcc)
    n_, k_ = Z.shape
    Qb = np.empty(k_ * k_)
    Rt = np.empty(n_ * (k_ * (k_ - 1) // 2))
    fz = np.zeros(k_, dtype=np.uint8)
    ij = np.zeros(2, dtype=np.int32)
    code, a, b, oval, ll0, lr, pv = _ext.slc_dep_dcc(np.ascontiguousarray(Z.ravel(order="F")), n_, k_, 3, Qb, Rt, fz, ij)
    if code == 1:
        raise ValueError(chk_msg("c.m_dependence_dcc_2", ", ".join("'%s'" % nm[j] for j in range(k_) if fz[j])))
    Qb = Qb.reshape((k_, k_), order="F")
    if code == 2:
        i0, j0 = int(ij[0]) - 1, int(ij[1]) - 1
        chk_stop("c.m_dependence_dcc_4", nm[i0], nm[j0], _sprintf("%.6f", float(Qb[i0, j0])))
    if code == 3:
        chk_stop("c.m_dependence_dcc_3")
    fl = {"R": Rt.reshape((n_, k_ * (k_ - 1) // 2), order="F")}
    pn = ["%s ~ %s" % (nm[i], nm[j]) for i, j in _combn2(len(nm))]
    C = pd.DataFrame(fl["R"], columns=pn)
    garch = pd.DataFrame({"series": nm, "alpha": [float(gi["alpha"]) for gi in g],
                          "beta": [float(gi["beta"]) for gi in g], "method": [str(gi["method"]) for gi in g]})
    return {"a": a, "b": b, "loglik": -oval, "loglik_const": float(ll0), "lr_stat": float(lr),
            "p_value": float(pv), "correlation": C, "pairs": pn, "garch": garch, "z": Z, "Qbar": Qb}


# ═════════════════════════════════════════════════════════════════════════════
# Bedingte Analyse
# ═════════════════════════════════════════════════════════════════════════════

def _signif_str(x, dg=3):
    v = float(_fmt.signif(float(x), dg))
    return _fmt1(v) if dg <= 7 else _fmt1(v, digits=dg)


def _dep_regimes(cv, breaks=None, n_regimes=3):
    """Regime aus einer Zustandsvariable; liefert (Kategorien-Codes, Labels, Grenzen)."""
    cv = np.asarray(cv, dtype=np.float64)
    if breaks is None:
        # seit 1.7.0 im Kern (core/slc_abh_dep.cpp, sl_dep_regime_breaks)
        k = int(n_regimes)
        br = np.empty(k)
        nb = _ext.slc_dep_regime_breaks(np.ascontiguousarray(cv), k, br)
        breaks = np.concatenate([[-math.inf], br[:nb], [math.inf]])
    else:
        breaks = np.asarray(breaks, dtype=np.float64).ravel()
    # seit 1.6.5: so viele gültige Stellen (3 bis 15), dass die Grenzen verschieden lauten (R .dep_regimes)
    fb = [float(v) for v in breaks if math.isfinite(v)]
    dg = 3
    while dg < 15 and len(set(_signif_str(v, dg) for v in fb)) < len(fb):
        dg += 1
    lab = []
    for i in range(breaks.size - 1):
        a, b = breaks[i], breaks[i + 1]
        if not math.isfinite(a):
            lab.append("< %s" % _signif_str(b, dg))
        elif not math.isfinite(b):
            lab.append(">= %s" % _signif_str(a, dg))
        else:
            lab.append("%s bis %s" % (_signif_str(a, dg), _signif_str(b, dg)))
    if np.unique(breaks).size < breaks.size:
        raise ValueError("'breaks' are not unique")
    # Einteilung wie cut(cv, breaks, right = FALSE) im Kern (seit 1.7.0, abh_cut_code; Code 0 = NA)
    code = np.empty(cv.size)
    x_cut_code = np.ascontiguousarray(np.asarray(np.concatenate([cv.ravel(), breaks]), dtype=np.float64).ravel())
    _ext.abh_cut_code(x_cut_code, float(cv.size), float(breaks.size), 0.0, 0.0, code)
    code = code.astype(np.int64)
    return code, lab, breaks


def _i32(v):
    return np.ascontiguousarray(np.asarray(v, dtype=np.int64).ravel(), dtype=np.int32)


def _pairs_cols(pidx):
    """Paare (0-basiert) als 1-basierte Spalten pi, pj (int32)."""
    return _i32([i + 1 for i, _ in pidx]), _i32([j + 1 for _, j in pidx])


def _rbind_named(dfs, names):
    """``do.call(rbind, <benannte Liste von data.frames>)`` inkl. Zeilennamen."""
    parts = []
    idx = []
    for nm, df in zip(names, dfs):
        parts.append(df)
        if len(df) == 1:
            idx.append(nm)
        else:
            idx.extend("%s.%d" % (nm, k + 1) for k in range(len(df)))
    out = pd.concat(parts, ignore_index=True)
    out.index = idx
    return out


class SimLevDependence(RList):
    """Ergebnis von :func:`dependence_analysis` (R-Klasse ``SimLevDependence``)."""

    r_class = ("SimLevDependence",)

    def format(self):
        return _print_dependence(self)


def dependence_analysis(data, assets, *, conditions=None, frequency=("week", "day", "month"),
                        quantiles=(0.05, 0.10), breaks=None, n_regimes=3, window=None,
                        dcc=True, copulas=True, B=499, block=None, tail_q=0.10, seed=None):
    """Abhängigkeitsanalyse mit Tail-Risiko und Drittvariablen.

    Untersucht die Abhängigkeit zwischen Anlagen (Kursreihen) über die reine Korrelation hinaus:
    Rangkorrelationen, empirische Tail-Abhängigkeit, Exceedance-Korrelationen, die am besten passende Copula je
    Paar, rollierende Korrelation und DCC. Mit ``conditions`` wird zusätzlich gefragt, wie sich die Abhängigkeit
    mit dem Zustand von Drittvariablen ändert - etwa die Aktien-Anleihen-Korrelation bei hoher gegenüber niedriger
    Inflation oder bei steigenden gegenüber fallenden Zinsen. Unterschiede zwischen Regimen werden mit einem
    stationären Block-Bootstrap abgesichert (Standardtests unterschätzen bei autokorrelierten Reihen die
    Unsicherheit).

    Reihen ohne Schwankung (seit 1.7.0):
        Eine Reihe ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs
        oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab. Fenster der rollierenden Korrelation, in denen
        eine der beiden Reihen ohne Schwankung ist, ergeben NA mit einem Hinweis (bis 1.6.6 0).

    Args:
        data: DataFrame mit Spalte ``date`` (Klasse Date oder in Date umwandelbar), Kursspalten (Kursniveaus,
            keine Renditen) und Zustandsspalten (z. B. mit ``series_align()`` und ``series_align_macro()``
            vorbereitet).
        assets: Zeichenvektor der Kursspalten (mindestens zwei).
            Seit 1.6.4 ohne doppelte Namen und ohne 'date'.
        conditions: Zeichenvektor der Zustandsspalten (Drittvariablen, in ihrer eigenen Einheit); gehen um eine
            Periode verzögert ein. ``None`` (Standard) = keine bedingte Analyse.
            Seit 1.6.4 ohne doppelte Namen und keine Spalte aus assets.
        frequency: Renditefrequenz: ``"week"`` (Standard; ISO-Woche, vermeidet Effekte unterschiedlicher
            Handelszeiten), ``"day"`` oder ``"month"``.
            Seit 1.6.6: bei ``"day"`` nur gemeinsame Handelstage aller Anlagen (Attribut ``filled``
            aus ``series_align()``, ohne ``filled`` die Regel der Indikatoren; fehlende Kurse zählen nicht); die
            Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie ``calendar="intersect"``). Bis 1.6.5 jede Zeile
            mit Nullrenditen an den Feiertagen einzelner Anlagen.
        quantiles: Numerischer Vektor von Tail-Wahrscheinlichkeiten als Anteil (Standard ``[0.05, 0.10]``) für die
            Tail-Kennzahlen über die ganze Stichprobe (siehe ``tail_dependence()``).
            Seit 1.6.4 echt zwischen 0 und 1, ohne doppelte Werte.
        breaks: Optional benannte Liste von Grenzen je Zustandsvariable in deren Einheit, z. B. ``{"inflation":
            [-Inf, 2, 4, Inf]}``; Intervalle links geschlossen, rechts offen. ``None`` (Standard) bzw. fehlender
            Eintrag = ``n_regimes`` gleich besetzte Quantilsgruppen.
            Seit 1.6.4 nur Namen aus conditions, Grenzen streng steigend ohne NA.
        n_regimes: Anzahl Regime ohne ``breaks`` (ganze Zahl, Standard 3: niedrig, mittel, hoch). Fallen
            Quantilsgrenzen zusammen oder bliebe eine Quantilsgruppe leer (diskrete Zustände wie 1/2 aus
            ``regime_states()``), entstehen weniger Regime. Leere Regime aus vorgegebenen ``breaks`` erscheinen
            mit ``n = 0`` und ``NA``-Kennzahlen.
        window: Fenster der rollierenden Pearson-Korrelation in Perioden der gewählten Frequenz. ``None``
            (Standard) = Anzahl Perioden je Jahr (aus den Daten ermittelt, mindestens 10).
            Seit 1.6.4 eine ganze Zahl ≥ 1.
        dcc: Logisch: DCC(1,1) mit ``dependence_dcc()`` schätzen (nur bei mindestens 100 Perioden; Fehler werden
            als Meldung ausgegeben).
        copulas: Logisch: Copula-Fits mit ``copula_fit()`` je Paar (und je Regime ab 40 Perioden). Die Anpassungen
            bestimmen die Laufzeit: sie wachsen mit Paaren mal Regimen (20 Anlagen = 190 Paare; in einer Messung mit
            1043 Wochen rund 93 % der Rechenzeit); ``copulas=False`` spart sie.
        B: Anzahl Bootstrap-Wiederholungen für die Regime-Vergleiche (ganze Zahl, Standard 499; 0 = aus).
            Seit 1.6.4 höchstens 10^8.
        block: Mittlere Blocklänge des stationären Bootstraps in Perioden. ``None`` (Standard) =
            Politis-White-Schätzung auf dem Produkt der standardisierten Renditen (Maximum über die Paare,
            begrenzt auf 2 bis n / 10).
            Seit 1.6.4 eine Zahl ≥ 1.
        tail_q: Tail-Wahrscheinlichkeit als Anteil (Standard 0.10) für die Tail-Kennzahlen je Regime.
        seed: Startwert für den Bootstrap. Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis
            reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit ``None`` wird genau einmal
            ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe ``simlev_seed()``), wiederholte Aufrufe
            liefern dann verschiedene Ergebnisse. ``numpy.random.seed()`` wirkt nicht.

    Returns:
        Objekt der Klasse ``SimLevDependence``, eine Liste mit

        - returns: DataFrame mit ``date`` (Periodenende), den Log-Renditen der Anlagen (Anteile je Periode) und
          den verzögerten Zustandsvariablen.
        - correlation: Liste der Matrizen ``pearson``, ``spearman``, ``kendall``.
        - pairs: DataFrame je Paar: ``pair``, ``pearson``, ``spearman``, ``kendall``, je Wert von ``quantiles``
          ``lambda_lower_``q und ``lambda_upper_``q (z. B. ``lambda_lower_0.05``); mit ``copulas = True`` zusätzlich
          ``copula`` (gewählte Copula nach dem Standard von ``copula_fit()``, seit 1.7.1 sechs Familien und
          ``"independence"``, wenn keine Familie ein BIC unter 0 hat, sonst die Familie mit dem kleinsten AIC; bis 1.7.0
          die beste von 15 Familien nach dem AIC), ``copula_lambda_lower``, ``copula_lambda_upper`` (bei Unabhängigkeit
          0), ``t_rho``, ``t_nu`` (Parameter der t-Copula).
        - tail: Ergebnis von ``tail_dependence()`` je Paar (Spalte ``pair``) und Quantil.
        - copulas: Benannte Liste der ``copula_fit()``-Tabellen je Paar oder ``None``.
        - rolling: DataFrame mit ``date`` und der rollierenden Korrelation je Paar (``None``, wenn die Historie
          nicht länger als ``window`` ist).
        - dcc: Ergebnis von ``dependence_dcc()`` oder ``None``.
        - conditional: Liste je Zustandsvariable: DataFrame je Paar und Regime mit ``n``, ``vol_1``, ``vol_2``
          (annualisierte Volatilität der Log-Renditen als Anteil), ``pearson``, ``spearman``, ``kendall``,
          ``lambda_lower``, ``lambda_upper``, ``exceed_lower`` (bei ``tail_q``), ``t_rho``, ``t_nu``, ``copula``,
          ``copula_lambda_lower`` und mit Bootstrap ``pearson_lo``, ``pearson_hi`` (90-%-Intervall).
          ``copula`` ist je Regime mit mindestens 40 Zeilen die Familie mit dem kleinsten AIC unter t, gaussian,
          clayton und gumbel (bei negativem Kendall-tau des Regimes t, gaussian, clayton_90 und clayton_270), ohne
          Unabhängigkeits-Copula (sonst NA). Der Bootstrap nutzt für jede Zustandsvariable denselben Zufallsstrom
          (gemeinsame Zufallszahlen aus einem Startwert).
        - regimes: Liste je Zustandsvariable: ``regime``, ``n``, ``mean_state`` (mittlerer Zustand im Regime).
        - differences: DataFrame (oder ``None``): oberstes minus unterstes Regime je Paar und Zustandsvariable,
          ``diff_pearson``, ``diff_spearman`` mit 95-%-Bootstrap-Intervall (``lo_``, ``hi_``; Perzentil-Intervall,
          eine Näherung, die die wahre Differenz etwas häufiger als in 5 % der Fälle verfehlt), zweiseitigem p-Wert
          (``p_``) und seit 1.7.0 ``n_boot`` (Zahl der gültigen Wiederholungen: in einer Ziehung kann ein Regime
          weniger als 10 Perioden haben, dann zählt sie nicht). Seit 1.7.0 ist p = min(1, 2 (m + 1) / (n_boot + 1))
          mit m der kleineren der Zahlen der Wiederholungen mit Differenz ≤ 0 bzw. ≥ 0 (nie 0; kleinster Wert
          2 / (n_boot + 1)); bis 1.6.6 ohne den Zuschlag 1. Sind weniger als die Hälfte der B Wiederholungen gültig
          oder fehlt der Schätzwert, sind Intervall und p-Wert NA (ersteres mit Warnung).

        sowie ``assets``, ``conditions``, ``frequency``, ``ppy`` (Perioden je Jahr, aus den Daten), ``window``,
        ``block``, ``B``, ``tail_q``. Methoden ``print`` und ``plot``.

    Details:
        Renditen: Die Zeilen werden nach ``date`` sortiert (mit Hinweis, falls nötig; fehlende oder doppelte Daten
        sind ein Fehler, ebenso Kurse <= 0 oder nicht endliche Kurse). Die Kurse werden je Anlage mit dem letzten
        Wert fortgeschrieben (führende Lücken bleiben leer), auf die letzte vorhandene Zeile jeder Periode
        reduziert (``"week"``: ISO-Woche, ``"month"``: Kalendermonat, ``"day"``: jede Zeile) und in Log-Renditen
        log(P_t / P_t-1) (Anteile, keine Prozent) umgerechnet. Zeilen mit fehlenden Renditen entfallen; bei
        ``"day"`` auch Zeilen, in denen alle Anlagen die Rendite 0 haben (z. B. Feiertage). Zustandsvariablen
        werden ebenfalls fortgeschrieben und gehen mit ihrem Wert am Ende der Vorperiode ein.

    Literatur:
        Politis, D. N. & White, H. (2004), Econometric Reviews 23(1), 53-70, mit der Korrektur von Patton, A.,
        Politis, D. N. & White, H. (2009), Econometric Reviews 28(4), 372-375 (Blocklänge); Engle, R. (2002),
        Journal of Business & Economic Statistics 20(3), 339-350 (DCC); Longin, F. & Solnik, B. (2001), Journal
        of Finance 56(2), 649-676 (Exceedance-Korrelationen). Die Copula-Familien wie bei ``copula_fit`` und
        ``copula_vine_fit``, Quellen dort.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1500
        d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
        infl = 2 + np.cumsum(rng.normal(0, 0.05, n))
        e1, e2 = rng.normal(size=n), rng.normal(size=n)
        rho = np.where(infl > 2, 0.5, -0.3)
        d["stocks"] = 100 * np.exp(np.cumsum(0.01 * e1))
        d["bonds"] = 100 * np.exp(np.cumsum(0.005 * (rho * e1 + np.sqrt(1 - rho ** 2) * e2)))
        d["inflation"] = infl
        da = simlev.dependence_analysis(d, ["stocks", "bonds"], conditions="inflation", B=19, seed=1)
        print(da["correlation"])
    """
    frequency = _match_arg(frequency, ("week", "day", "month"), "frequency", fn="dependence_analysis")
    fn = "dependence_analysis"                                 # seit 1.6.4 vor der Rechnung
    assets = _e4_names(assets, fn, "assets")
    if len(assets) < 2:
        raise ValueError(chk_msg("m.dependence_analysis"))
    conditions = _e4_names(conditions, fn, "conditions", null_ok=True)
    _e4_disjoint(assets, conditions, fn, "assets", "conditions")
    _e4_data(data, assets + (conditions or []), fn)
    quantiles = _e4_probs(quantiles, fn, "quantiles")
    _e4_breaks(breaks, conditions, fn)
    n_regimes = _e4_count(n_regimes, fn, "n_regimes")
    window = _e4_count(window, fn, "window", null_ok=True)
    dcc = chk_bool1(dcc, fn, "dcc")
    copulas = chk_bool1(copulas, fn, "copulas")
    B = _e4_count(B, fn, "B", lo=0)
    block = chk_num1(block, fn, "block", lo=1, null_ok=True)
    tail_q = chk_num1(tail_q, fn, "tail_q", lo=0, hi=1, lo_open=True, hi_open=True)
    td_fun = _tail_dep_fun(tail_q)                             # seit 1.6.4 ohne DataFrame je Paar und Regime
    td_slow = getattr(td_fun, "__name__", "") != "fast"        # tail_q nicht als eine Zahl: Weg über tail_dependence
    if len(data) < 2:
        raise ValueError(chk_msg("m.dependence_analysis_2"))   # wie R (0 oder 1 Zeile)
    rd = _dep_returns(data, assets, conditions, frequency)
    X = rd[assets].to_numpy(dtype=np.float64)
    n = X.shape[0]
    if n < 30:
        raise ValueError(chk_msg("m.dependence_analysis_3", n))
    flach_stop(fn, X, list(assets))              # seit 1.7.0: Reihe ohne Schwankung -> Abbruch mit Spaltennamen
    quantiles = np.atleast_1d(np.asarray(quantiles, dtype=np.float64))
    # seit 1.7.0 im Kern (core/slc_abh_dep.cpp, sl_dep_basis): ppy (sl_kal_ppy, (n - 1) / Spanne in Jahren), Fenster
    # max(10, round(ppy)), Korrelationsmatrizen und Tail-Kennzahlen je Paar und Quantil
    d_ = X.shape[1]
    nq = quantiles.size
    pidx = _combn2(len(assets))
    np_ = len(pidx)
    Cm = np.empty(3 * d_ * d_)
    sd0 = np.zeros(3, dtype=np.int32)
    tl = np.empty(6 * np_ * nq)
    pt = np.empty((3 + 2 * nq) * np_)
    ppy, wk = _ext.slc_dep_basis(np.ascontiguousarray(X.ravel(order="F")), n, d_,
                                 np.ascontiguousarray(_days(rd["date"].to_numpy()), dtype=np.float64),
                                 _RNAN if window is None else float(window), np.ascontiguousarray(quantiles), 1, Cm, sd0,
                                 tl, pt)
    if window is None:
        window = wk
    for k in range(3):
        if sd0[k]:
            _st_warn("the standard deviation is zero")
    Cm = Cm.reshape((d_, d_, 3), order="F")
    tl = tl.reshape((np_, nq, 6), order="F")
    pt = pt.reshape((np_, 3 + 2 * nq), order="F")
    cors = {"pearson": pd.DataFrame(Cm[:, :, 0].copy(), index=assets, columns=assets),
            "spearman": pd.DataFrame(Cm[:, :, 1].copy(), index=assets, columns=assets),
            "kendall": pd.DataFrame(Cm[:, :, 2].copy(), index=assets, columns=assets)}
    pn = ["%s ~ %s" % (assets[i], assets[j]) for i, j in pidx]
    tails = []
    for k in range(np_):
        td = _tail_frame(tl[k, :, :], quantiles)
        td.insert(0, "pair", pn[k])
        tails.append(td)
    cops = None
    if copulas:
        cops = {pn[k]: copula_fit(X[:, i], X[:, j]) for k, (i, j) in enumerate(pidx)}
    ptab = pd.DataFrame({"pair": pn, "pearson": pt[:, 0].copy(), "spearman": pt[:, 1].copy(), "kendall": pt[:, 2].copy()})
    for k, q in enumerate(quantiles.tolist()):
        qn = _sprintf("%g", q)
        ptab["lambda_lower_" + qn] = pt[:, 3 + 2 * k].copy()
        ptab["lambda_upper_" + qn] = pt[:, 4 + 2 * k].copy()
    if cops is not None:
        cl = list(cops.values())
        ptab["copula"] = [c["family"].iloc[0] for c in cl]
        ptab["copula_lambda_lower"] = [float(c["lambda_lower"].iloc[0]) for c in cl]
        ptab["copula_lambda_upper"] = [float(c["lambda_upper"].iloc[0]) for c in cl]
        tf = [c[c["family"] == "t"] for c in cl]
        ptab["t_rho"] = [float(t["par1"].iloc[0]) for t in tf]
        ptab["t_nu"] = [float(t["par2"].iloc[0]) for t in tf]
    roll = None
    Xf = np.ascontiguousarray(X.ravel(order="F"))
    if n > window:
        # seit 1.7.0 im Kern (abh_dep_rollcor: cv / sqrt(pmax(vx vy, 1e-300)) je Paar); Fenster ohne Schwankung NA
        # mit Hinweis (regel 1)
        roll = pd.DataFrame({"date": rd["date"].to_numpy()})
        rc = np.empty(int(n * len(pidx) + 1))
        x_dep_rollcor = np.ascontiguousarray(np.asarray(Xf, dtype=np.float64).ravel())
        _ext.abh_dep_rollcor(x_dep_rollcor, float(n), float(X.shape[1]), float(int(window)), 1.0, rc)
        for k in range(len(pidx)):
            roll[pn[k]] = rc[k * n:(k + 1) * n].copy()
        nfl = int(rc[n * len(pidx)])
        if nfl > 0:
            message(chk_msg("k.flach_fenster", fn, nfl, len(pidx) * (n - int(window) + 1), chk_msg("k.name_rollkor")))
    dc = None
    if dcc and n >= 100:
        try:
            dc = dependence_dcc(pd.DataFrame(X, columns=assets))
        except ValueError as e:
            message("DCC nicht geschätzt: " + str(e))
            dc = None
    cond = diffs = regimes = None
    diff_names = []
    if conditions:
        if block is None:
            # seit 1.6.5: Anlage ohne Schwankung -> klare Meldung (R dependence_analysis); seit 1.7.0 Prüfung und
            # Blocklänge im Kern (abh_dep_block)
            bk = np.empty(int(X.shape[1] + 1))
            _ext.abh_dep_block(np.ascontiguousarray(np.asarray(Xf, dtype=np.float64).ravel()), float(n),
                               float(X.shape[1]), 0.0, bk)
            flat = [assets[j] for j in range(len(assets)) if bk[j] != 0]
            if flat:
                chk_stop("c.dep_konstant", fn, ", ".join("'%s'" % a for a in flat))
            block = float(bk[len(assets)])
        cond, diffs, regimes = {}, [], {}
        for cn in conditions:
            cv = rd[cn].to_numpy(dtype=np.float64)
            keep = np.nonzero(np.isfinite(cv))[0]
            if keep.size < 30:
                _sw.warn(chk_msg("c.m_dependence_analysis", cn))
                continue
            bcn = None
            if breaks is not None:
                bcn = breaks.get(cn) if isinstance(breaks, Mapping) else None
            code, lv, _br = _dep_regimes(cv[keep], bcn, n_regimes)
            Xk = X[keep, :]
            cvk = cv[keep]
            nlv = len(lv)
            nk = Xk.shape[0]
            Xkf = np.ascontiguousarray(Xk.ravel(order="F"))
            pi1, pi2 = _pairs_cols(pidx)
            cd = _i32(code)
            # seit 1.7.0 Kennzahlen je Paar und Regime im Kern (core/slc_abh_dep.cpp); die Copulas bleiben hier
            npl = len(pidx) * nlv
            tb = np.empty(10 * npl)
            ms = np.empty(nlv)
            wr = np.empty(npl, dtype=np.int32)
            _ext.slc_dep_cond_stats(Xkf, nk, Xk.shape[1], np.ascontiguousarray(cvk), cd, nlv, pi1, pi2, float(ppy),
                                    float(tail_q), 1, tb, ms, wr)
            tb = tb.reshape((npl, 10), order="F")
            if td_slow and (tb[:, 0] >= 20).any():
                td_fun(np.zeros(1), np.zeros(1))                # tail_q nicht als Zahl: Meldung wie bisher
            # Zeilen je Regime und Vorzeichen für die Familienwahl im Kern (seit 1.7.0, abh_class_rows, abh_threshold)
            cr_n = np.empty(int(nlv))
            _ext.abh_class_rows(np.ascontiguousarray(np.asarray(code, dtype=np.float64).ravel()), float(nlv), cr_n)
            regimes[cn] = pd.DataFrame({"regime": lv, "n": [int(v) for v in cr_n],
                                        "mean_state": [float(v) for v in ms]}, index=lv)
            neg = np.empty(int(npl))
            _ext.abh_threshold(np.ascontiguousarray(np.asarray(tb[:, 9], dtype=np.float64).ravel()), 0.0, 1.0, neg)
            rows = []
            for k in range(len(pidx)):
                i, j = pidx[k]
                for li, l in enumerate(lv):
                    r = k * nlv + li
                    ns = int(tb[r, 0])
                    fams = (["t", "gaussian", "clayton_90", "clayton_270"] if neg[r] == 1
                            else ["t", "gaussian", "clayton", "gumbel"])
                    tc = None
                    if copulas and ns >= 40:
                        s_ = np.nonzero(code == li + 1)[0]
                        try:
                            tc = copula_fit(Xk[s_, i], Xk[s_, j], families=fams)
                        except Exception:  # noqa: BLE001 - tryCatch(error = NULL)
                            tc = None
                    tt = tc[tc["family"] == "t"] if tc is not None else None
                    if wr[r] & 1:
                        _st_warn("the standard deviation is zero")
                    if wr[r] & 2:
                        _st_warn("the standard deviation is zero")
                    rows.append({
                        "pair": pn[k], "regime": l, "n": ns,
                        "vol_1": float(tb[r, 1]), "vol_2": float(tb[r, 2]), "pearson": float(tb[r, 3]),
                        "spearman": float(tb[r, 4]), "kendall": float(tb[r, 5]), "lambda_lower": float(tb[r, 6]),
                        "lambda_upper": float(tb[r, 7]), "exceed_lower": float(tb[r, 8]),
                        "t_rho": float(tt["par1"].iloc[0]) if tt is not None and len(tt) else _NAN,
                        "t_nu": float(tt["par2"].iloc[0]) if tt is not None and len(tt) else _NAN,
                        "copula": tc["family"].iloc[0] if tc is not None else None,
                        "copula_lambda_lower": float(tc["lambda_lower"].iloc[0]) if tc is not None else _NAN})
            ct = pd.DataFrame(rows)
            if B > 0 and nlv >= 2:
                # seed=None -> einmal k aus G (beim ersten Bootstrap), dann je Zustand wie seed=k
                if seed is None:
                    seed = _sl_gzu().next_seed()
                S = _sl_gzu().main_stream(seed, "dependence_analysis")
                # seit 1.7.0 die Schleife über die Wiederholungen im Kern (core/slc_abh_dep.cpp, sl_dep_boot); seit 1.7.0
                # p = min(1, 2 (Anzahl + 1) / (gültige + 1)) und NA bei weniger als B / 2 gültigen Wiederholungen
                np_ = len(pidx)
                ci = np.empty(2 * np_ * nlv)
                dif = np.empty(8 * np_)
                nfin = np.empty(2 * np_, dtype=np.int64)
                _ext.slc_dep_boot(S.state, Xkf, nk, Xk.shape[1], cd, nlv, pi1, pi2, int(B), float(block),
                                  np.ascontiguousarray(tb.ravel(order="F")), 3, ci, dif, nfin)
                ci = ci.reshape((np_, nlv, 2), order="F")
                dif = dif.reshape((np_, 8), order="F")
                nfin = nfin.reshape((np_, 2), order="F")
                nb = nfin[:, 0]                                         # gültige Wiederholungen (Pearson)
                hi_ = np.full(len(ct), _NAN)
                lo_ = np.full(len(ct), _NAN)
                for r in range(len(ct)):
                    i = pn.index(ct["pair"].iloc[r])
                    j = lv.index(ct["regime"].iloc[r])
                    lo_[r] = ci[i, j, 0]
                    hi_[r] = ci[i, j, 1]
                ct["pearson_hi"] = hi_
                ct["pearson_lo"] = lo_
                dl = []
                last = lv[-1]
                first = lv[0]
                for i in range(len(pn)):
                    dl.append({"pair": pn[i], "condition": cn, "from": first, "to": last,
                               "diff_pearson": float(dif[i, 6]), "lo_pearson": float(dif[i, 0]), "hi_pearson": float(dif[i, 1]),
                               "p_pearson": float(dif[i, 2]), "diff_spearman": float(dif[i, 7]), "lo_spearman": float(dif[i, 3]),
                               "hi_spearman": float(dif[i, 4]), "p_spearman": float(dif[i, 5]), "n_boot": int(nb[i])})
                for i in range(len(pn)):
                    if nb[i] < B / 2:
                        _sw.warn(chk_msg("c.dep_boot_wenige", fn, cn, pn[i], int(nb[i]), int(B)))
                diffs.append(pd.DataFrame(dl))
                diff_names.append(cn)
            cond[cn] = ct
    out = SimLevDependence()
    out["returns"] = rd
    out["assets"] = assets
    out["conditions"] = conditions
    out["frequency"] = frequency
    out["ppy"] = ppy
    out["correlation"] = cors
    out["pairs"] = ptab
    out["tail"] = pd.concat(tails, ignore_index=True)
    out["copulas"] = cops
    out["rolling"] = roll
    out["window"] = window
    out["dcc"] = dc
    out["conditional"] = cond
    out["regimes"] = regimes
    out["differences"] = _rbind_named(diffs, diff_names) if diffs else None
    out["block"] = block
    out["B"] = B
    out["tail_q"] = tail_q
    return out


def _print_dependence(x):
    rd = x["returns"]
    lines = []
    d = rd["date"].to_numpy()
    lines.append("SimLev Abhängigkeitsanalyse: %d Perioden (%s), %s bis %s\n" % (
        len(rd), x["frequency"], _date_str(d[0]), _date_str(d[len(rd) - 1])))
    lines.append("Korrelation (Pearson unten links, Kendall oben rechts)")
    P = x["correlation"]["pearson"]
    M = P.to_numpy(dtype=np.float64).copy()
    K = np.asarray(x["correlation"]["kendall"], dtype=np.float64)
    iu = np.triu_indices(M.shape[0], 1)
    M[iu] = K[iu]
    lines.append(_fmt.print_matrix(pd.DataFrame(_fmt.r_round(M, 3), index=P.index, columns=P.columns)))
    p = x["pairs"]
    lines.append("\nTail-Abhängigkeit je Paar")
    qs = [c for c in p.columns if str(c).startswith("lambda_lower_")]
    y = pd.DataFrame({"Paar": p["pair"].to_numpy(dtype=object),
                      "Kendall": _sprintf_vec("%.3f", p["kendall"].to_numpy(dtype=np.float64))})
    for k in qs:
        q = k[len("lambda_lower_"):]
        y["lamL %s" % q] = _sprintf_vec("%.2f", p[k].to_numpy(dtype=np.float64))
        y["lamU %s" % q] = _sprintf_vec("%.2f", p[k.replace("lower", "upper", 1)].to_numpy(dtype=np.float64))
    if "copula" in p.columns:
        y["Copula"] = p["copula"].to_numpy(dtype=object)
        y["Cop. lamL"] = _sprintf_vec("%.2f", p["copula_lambda_lower"].to_numpy(dtype=np.float64))
        y["Cop. lamU"] = _sprintf_vec("%.2f", p["copula_lambda_upper"].to_numpy(dtype=np.float64))
        y["t: rho/nu"] = _sprintf_vec("%.2f / %.1f", p["t_rho"].to_numpy(dtype=np.float64), p["t_nu"].to_numpy(dtype=np.float64))
    lines.append(_fmt.print_data_frame(y, row_names=False))
    lines.append("  (Unabhängigkeit: lam(q) ~ q; Gauß-Abhängigkeit: lam -> 0 für kleine q)")
    dc = x["dcc"]
    if dc is not None:
        C = dc["correlation"]
        last = np.asarray(C, dtype=np.float64)[len(C) - 1, :]
        txt = ", ".join(_sprintf_vec("%s %.2f", list(dc["pairs"]), last))
        lines.append("\n" + _sprintf("DCC(1,1): a = %.4f, b = %.4f (Persistenz %.4f); Korrelation zuletzt: %s",
                                     dc["a"], dc["b"], dc["a"] + dc["b"], txt))
        if dc.get("p_value") is not None:                              # seit 1.7.0
            lines.append(_sprintf("  gegen konstante Korrelation: LR = %.2f, p = %.4f (Näherung)", float(dc["lr_stat"]),
                                  float(dc["p_value"])))
    diffs = x["differences"]
    for cn in (x["conditional"] or {}):
        ct = x["conditional"][cn]
        lines.append("\nBedingt auf '%s' (Zustand am Ende der Vorperiode)" % cn)
        z = pd.DataFrame({"Paar": ct["pair"].to_numpy(dtype=object), "Regime": ct["regime"].to_numpy(dtype=object),
                          "n": ct["n"].to_numpy(dtype=np.int64),
                          "Pearson": _sprintf_vec("%.2f", ct["pearson"].to_numpy(dtype=np.float64))})
        if "pearson_lo" in ct.columns:
            z["90%-KI"] = _sprintf_vec("[%.2f, %.2f]", ct["pearson_lo"].to_numpy(dtype=np.float64),
                                       ct["pearson_hi"].to_numpy(dtype=np.float64))
        else:
            z["90%-KI"] = ""
        z["Kendall"] = _sprintf_vec("%.2f", ct["kendall"].to_numpy(dtype=np.float64))
        z["lamL %s" % _sprintf("%g", x["tail_q"])] = _sprintf_vec("%.2f", ct["lambda_lower"].to_numpy(dtype=np.float64))
        z["t-rho"] = _sprintf_vec("%.2f", ct["t_rho"].to_numpy(dtype=np.float64))
        z["Copula"] = ct["copula"].to_numpy(dtype=object)
        lines.append(_fmt.print_data_frame(z, row_names=False, types={"Copula": "character"}))
        if diffs is not None:
            dd_ = diffs[diffs["condition"].to_numpy() == cn]
            for r in range(len(dd_)):
                row = dd_.iloc[r]
                lines.append(_sprintf("  %s: Pearson %s -> %s: %+.2f [%+.2f, %+.2f], p = %.3f; Spearman %+.2f, p = %.3f",
                                      row["pair"], row["from"], row["to"], float(row["diff_pearson"]),
                                      float(row["lo_pearson"]), float(row["hi_pearson"]), float(row["p_pearson"]),
                                      float(row["diff_spearman"]), float(row["p_spearman"])))
    if diffs is not None:
        lines.append(_sprintf("  (stationärer Block-Bootstrap, B = %d, mittlere Blocklänge %.1f Perioden)",
                              int(x["B"]), float(x["block"])))
    return "\n".join(lines)


# ═════════════════════════════════════════════════════════════════════════════
# Grafiken (SVG wie julia/src/abh_dependence.jl; Bausteine `_grid_*` in _iau_svg.py)
# ═════════════════════════════════════════════════════════════════════════════
# Nicht bitgleich zu R's Grafik, zeigen aber dieselben Daten.

def _plot_dependence(x, type=("overview", "rolling", "tail", "conditional", "scatter"), pair=1, condition=1,  # noqa: A002
                     width=900, height=650):
    """``plot.SimLevDependence`` (SVG): rollierende/DCC-Korrelation, Tail-Abhängigkeit, Korrelation je Regime
    und Pseudo-Beobachtungen.

    Args:
        type: ``"overview"`` (alle vier im 2 x 2-Raster), ``"rolling"``, ``"tail"``, ``"conditional"`` oder
            ``"scatter"``.
        pair: Paar (Name ``"A ~ B"`` oder Nummer).
        condition: Drittvariable (Name oder Nummer) für ``"conditional"``.
        width, height: Größe in Pixeln.
        file: Dateiname auf ``.svg`` (sonst wird nichts geschrieben).

    Returns:
        :class:`simlev.SimLevPlot`; ``data`` je Panel: ``rolling`` (``date``, ``rolling`` und mit DCC ``dcc``),
        ``tail`` (``q``, ``lower``, ``upper``, ``independence``), ``conditional`` (``regime``, ``pearson``,
        gegebenenfalls ``pearson_lo``, ``pearson_hi``, und ``lambda_lower``), ``scatter`` (``u``, ``v``).
        Ohne rollierende Korrelation bzw. Drittvariable sind ``rolling`` bzw. ``conditional`` leer.
    """
    from ._iau_svg import _jl_log10
    type = _match_arg(type, ("overview", "rolling", "tail", "conditional", "scatter"), "type", fn="plot.SimLevDependence")  # noqa: A001
    pn = [str(v) for v in x["pairs"]["pair"]]
    pair = _e4_pick(pair, pn, "plot.SimLevDependence", "pair")   # seit 1.6.4
    if x["conditional"]:
        condition = _e4_pick(condition, list(x["conditional"].keys()), "plot.SimLevDependence", "condition")
    i = pn.index(pair) if isinstance(pair, str) else int(pair) - 1
    # seit 1.6.5: Anlagen aus der Paarliste, nicht aus dem Text
    ab = [x["assets"][k] for k in _combn2(len(x["assets"]))[i]]
    X = x["returns"]
    data = {}

    def p_roll(c, box):
        if x["rolling"] is None:
            data["rolling"] = pd.DataFrame({"date": np.array([], dtype="datetime64[s]"),
                                            "rolling": np.array([], dtype=np.float64)})
            return
        rl = x["rolling"]
        rv = rl[pn[i]].to_numpy(dtype=np.float64)
        series = [(_days(rl["date"].to_numpy()), rv, "#2C6E9B", "rollierend")]
        d = {"date": rl["date"].to_numpy(), "rolling": rv.copy()}
        if x["dcc"] is not None:
            cv = x["dcc"]["correlation"][pn[i]].to_numpy(dtype=np.float64)
            series.append((_days(X["date"].to_numpy()), cv, "#B5562B", "DCC"))
            d["dcc"] = cv.copy()
        _grid_lines(c, box, series, ylim=(-1.0, 1.0), hline=[(0.0, "grey")], dates=True,
                    title="%s: rollierend (%d) und DCC" % (pn[i], int(x["window"])), ylabel="Korrelation")
        data["rolling"] = pd.DataFrame(d)

    def p_tail(c, box):
        qg = [0.01, 0.02, 0.03, 0.05, 0.075, 0.1, 0.15, 0.2, 0.3, 0.4, 0.5]
        td = tail_dependence(X[ab[0]], X[ab[1]], q=qg)
        lq = [_jl_log10(v) for v in qg]
        lo = np.asarray(td["lower"], dtype=np.float64)
        up = np.asarray(td["upper"], dtype=np.float64)
        series = [(lq, lo, "#B5562B", "unten (gemeinsame Verluste)"),
                  (lq, up, "#2C6E9B", "oben (gemeinsame Gewinne)"),
                  (lq, qg, "#666666", "Unabhängigkeit")]
        hl = []
        if x["copulas"] is not None:
            cp = x["copulas"][pn[i]]
            hl.append((float(cp["lambda_lower"].iloc[0]), "#B5562B"))
            hl.append((float(cp["lambda_upper"].iloc[0]), "#2C6E9B"))
        _grid_lines(c, box, series, ylim=(0.0, 1.0), hline=hl, points=True, xlabel="Quantil q (log)",
                    title="%s: Tail-Abhängigkeit" % pn[i],
                    xticks=[(_jl_log10(v), _sprintf("%g", v)) for v in (0.01, 0.05, 0.1, 0.5)])
        data["tail"] = pd.DataFrame({"q": np.array(qg, dtype=np.float64), "lower": lo.copy(), "upper": up.copy(),
                                     "independence": np.array(qg, dtype=np.float64)})

    def p_cond(c, box):
        if not x["conditional"]:
            data["conditional"] = pd.DataFrame({"regime": np.array([], dtype=object),
                                                "pearson": np.array([], dtype=np.float64),
                                                "lambda_lower": np.array([], dtype=np.float64)})
            return
        cn = condition if isinstance(condition, str) else list(x["conditional"].keys())[int(condition) - 1]
        ct = x["conditional"][cn]
        sel = np.flatnonzero(ct["pair"].to_numpy() == pn[i])
        lo = ct["pearson_lo"].to_numpy(dtype=np.float64)[sel] if "pearson_lo" in ct.columns else None
        hi = ct["pearson_hi"].to_numpy(dtype=np.float64)[sel] if "pearson_hi" in ct.columns else None
        reg = [str(v) for v in ct["regime"].to_numpy()[sel]]
        pe = ct["pearson"].to_numpy(dtype=np.float64)[sel]
        ll = ct["lambda_lower"].to_numpy(dtype=np.float64)[sel]
        _grid_bars(c, box, reg, pe, lo=lo, hi=hi, pts=ll, ylim=(-1.0, 1.0), title="%s nach '%s'" % (pn[i], cn),
                   ylabel="Korrelation")
        d = {"regime": np.array(reg, dtype=object), "pearson": pe.copy()}
        if lo is not None:
            d["pearson_lo"] = lo.copy()
        if hi is not None:
            d["pearson_hi"] = hi.copy()
        d["lambda_lower"] = ll.copy()
        data["conditional"] = pd.DataFrame(d)

    def p_scatter(c, box):
        u = np.asarray(_pobs(X[ab[0]]), dtype=np.float64)
        v = np.asarray(_pobs(X[ab[1]]), dtype=np.float64)
        q = float(x["tail_q"])
        col = ["#B5562B" if (a <= q and bb <= q) else ("#2C6E9B" if (a > 1 - q and bb > 1 - q) else "#A6A6A6")
               for a, bb in zip(u.tolist(), v.tolist())]
        _grid_scatter(c, box, u, v, col, rects=[(0.0, 0.0, q, q, "#B5562B"), (1 - q, 1 - q, 1.0, 1.0, "#2C6E9B")],
                      xlabel="Rang %s" % ab[0], ylabel="Rang %s" % ab[1], title="Pseudo-Beobachtungen")
        data["scatter"] = pd.DataFrame({"u": u.copy(), "v": v.copy()})

    fns = {"rolling": p_roll, "tail": p_tail, "conditional": p_cond, "scatter": p_scatter}
    ks = ["rolling", "tail", "conditional", "scatter"] if type == "overview" else [type]
    svg = _grid_svg(ks, lambda k: fns[k], width=width, height=height)
    return svg, data


def _plot_tail_regression(x, width=900, height=400):
    """``plot.SimLevTailRegression`` (SVG): Koeffizient je Quantil mit Band, OLS-Koeffizient und Null.

    Args:
        width, height: Größe in Pixeln (je Treiber ein Feld nebeneinander).
        file: Dateiname auf ``.svg`` (sonst wird nichts geschrieben).

    Returns:
        :class:`simlev.SimLevPlot`; ``data`` je Treiber (Schlüssel = Name des Treibers): ``quantile``,
        ``estimate``, ``lower``, ``upper``.
    """
    drv = [str(v) for v in x["drivers"]]
    cf = x["coefficients"]
    data = {}

    def make(dv):
        def f(c, box):
            sel = np.flatnonzero(cf["term"].to_numpy() == dv)
            qv = cf["quantile"].to_numpy(dtype=np.float64)[sel]
            est = cf["estimate"].to_numpy(dtype=np.float64)[sel]
            lo = cf["lower"].to_numpy(dtype=np.float64)[sel]
            hi = cf["upper"].to_numpy(dtype=np.float64)[sel]
            _grid_lines(c, box, [(qv, est, "#2C6E9B", "Quantilsregression")],
                        band=None if bool(np.all(np.isnan(lo))) else (qv, lo, hi),
                        hline=[(float(x["ols"][dv]), "#B5562B"), (0.0, "grey")], points=True, xlabel="Quantil",
                        ylabel="Koeffizient", title="%s: Effekt von %s" % (x["asset"], dv))
            data[dv] = pd.DataFrame({"quantile": qv, "estimate": est, "lower": lo, "upper": hi})
        return f

    svg = _grid_svg(drv, make, ncol=len(drv), width=width, height=height)
    return svg, data


def _plot_covar(x, width=800, height=450):
    """``plot.SimLevCoVaR`` (SVG): Delta-CoVaR je Anlage über die Zeit.

    Args:
        width, height: Größe in Pixeln.
        file: Dateiname auf ``.svg`` (sonst wird nichts geschrieben).

    Returns:
        :class:`simlev.SimLevPlot`; ``data``: ``delta_covar`` (``asset``, ``date``, ``delta_covar`` in % je
        Periode wie in ``series``; Zeilen je Anlage in Zeichenreihenfolge).
    """
    s = x["series"]
    cols = ["#2C6E9B", "#B5562B", "#3E8E5A", "#8A5BA8", "#C49A2C"]
    av = np.array([str(v) for v in s["asset"]], dtype=object)
    dts = s["date"].to_numpy()
    dc = s["delta_covar"].to_numpy(dtype=np.float64)
    a = list(dict.fromkeys(av.tolist()))
    series = [(_days(dts[av == aj]), dc[av == aj], cols[j % 5], aj) for j, aj in enumerate(a)]
    svg = _grid_svg(["x"], lambda _: (lambda c, box: _grid_lines(
        c, box, series, dates=True, ylabel="Delta-CoVaR (%)",
        title=_sprintf("Delta-CoVaR für '%s' (q = %g)", x["system"], x["q"]))), width=width, height=height)
    data = {"delta_covar": pd.DataFrame({"asset": np.concatenate([av[av == aj] for aj in a]) if a else av,
                                         "date": np.concatenate([dts[av == aj] for aj in a]) if a else dts,
                                         "delta_covar": np.concatenate([dc[av == aj] for aj in a]) if a else dc})}
    return svg, data


# ═════════════════════════════════════════════════════════════════════════════
# Quantilsregression, Tail-Regression, CoVaR
# ═════════════════════════════════════════════════════════════════════════════

def _qr_decomp(X, y):
    """OLS-Start über ``.sl_lsfit`` (Householder-QR): dict(coefficients, rank, pivot, ...)."""
    return _sl_gla().lsfit(X, y)


def quantile_regression(y, X=None, tau=0.5, *, intercept=True, tol=1e-10, maxit=2000):
    """Lineare Quantilsregression (exakte Lösung mit Optimalitätsnachweis).

    Schätzt die Koeffizienten des bedingten τ-Quantils von ``y`` (Koenker & Bassett 1978), d. h. minimiert Σ_i
    ρ_τ(y_i - x_i'β) mit ρ_τ(r) = r(τ - 1{r < 0}). Geliefert wird die exakte Lösung dieses linearen Programms mit
    Optimalitätsnachweis (Ausnahme: entartete Fälle, siehe unten), berechnet in zwei Schritten (Kern in C++).
    Seit 1.6.5 werden die Regressoren vorher zentriert (mit Konstante) und auf Standardabweichung 1 skaliert, die
    Koeffizienten danach zurückgerechnet; so hängt das Ergebnis nicht von Einheit oder Niveau der Regressoren ab (bis
    1.6.4 bei Indexständen oder Jahreszahlen Steigungen bis 85 % daneben, mit der Warnung "Optimalität nicht
    nachgewiesen"). Seit 1.6.6 beginnt die Rechnung direkt mit den Austauschschritten (siehe unten, Simplex-Verfahren nach Barrodale
    & Roberts 1974 wie quantreg "br") ab der Ecke an der KQ-Lösung, deren Konstante um das τ-Quantil der Residuen
    verschoben ist; gelingt dort der Optimalitätsnachweis (Regelfall), ist diese Ecke das Ergebnis (bei n = 5521, p
    = 3 rund 15- bis 35-mal schneller als bis 1.6.5, Ergebnis gleich). Nur sonst folgen die Schritte wie bis 1.6.5:

    - MM-Algorithmus von Hunter & Lange (2000), ausgehend von der KQ-Lösung: iterativ gewichtete kleinste Quadrate
      mit β ← (X'WX)^(-1) (X'Wy + (τ - 1/2) X'1), W = diag(1 / (2(ε + |r_i|))) in vier Stufen mit ε = sd(y) mal 1e-2,
      1e-4, 1e-6, 1e-8.
    - Ecken-Politur: Aus den p Beobachtungen mit den kleinsten Residuen der Näherung (linear unabhängig gewählt)
      wird die Ecke des linearen Programms berechnet, die diese Beobachtungen exakt interpoliert, und über die
      Subgradientenbedingung auf Optimalität geprüft (an entarteten Ecken wie unten per linearem Programm). Ist
      der Nachweis erbracht (nach jeder Stufe und alle 25 Iterationen geprüft), ist diese Ecke das Ergebnis.

    Gelingt der Nachweis bis zur letzten Stufe nicht (z. B. bei τ nahe 0 oder 1, wenn die Näherung noch weit von
    der Ecke entfernt ist), folgen von dieser Ecke aus Austauschschritten wie im Simplex-Verfahren von Barrodale &
    Roberts (1974): Solange eine Kante der Ecke abwärts führt, wird entlang der steilsten bis zum Minimum
    gegangen; die Zielfunktion fällt dabei streng. Ohne Abstiegskante wird die Optimalität exakt nachgewiesen; an
    entarteten Ecken (weitere Residuen exakt 0, z. B. bei diskreten Regressoren, gerundeten Werten oder doppelten
    Beobachtungen) über die Bedingung, dass 0 im Teildifferential liegt: Es muss λ_j ∈ [τ - 1, τ] für die
    Beobachtungen mit Residuum 0 geben mit Σ_j λ_j x_j = -Σ_r_i ≠ 0 ψ_τ(r_i) x_i; geprüft als lineares
    Zulässigkeitsproblem (Phase 1 des Simplex-Verfahrens mit beschränkten Variablen, gleiche Zeilen x_j
    zusammengefasst). Scheitert der Nachweis, erscheint eine Warnung, und geliefert wird die gefundene Ecke,
    sofern ihr Zielwert nicht größer ist als der der MM-Näherung, sonst die MM-Näherung. Ist die Lösung nicht
    eindeutig (z. B. ohne Regressoren, wenn n * tau ganzzahlig ist), wird eine der optimalen Lösungen geliefert.

    Args:
        y: Numerischer Vektor, Zielvariable (beliebige Einheit).
        X: Regressoren als numerischer Vektor, Matrix oder DataFrame (ohne Konstante). ``None`` (Standard) = nur
            Konstante, d. h. das empirische τ-Quantil von ``y`` als Minimierer der Check-Verlustfunktion (kann von
            R ``quantile()`` mit dem Standard ``type = 7`` abweichen). Zeilen mit nicht endlichen Werten in ``y`` oder
            ``X`` werden entfernt. Erwartet werden ``length(y)`` Zeilen, nur numerische Spalten (Faktoren vorher
            in Indikatorspalten umwandeln) und linear unabhängige Regressoren einschließlich der Konstante; sonst
            bricht die Funktion mit Fehler ab.
        tau: Quantil als Anteil, echt zwischen 0 und 1 (Standard 0.5 = Median-Regression).
        intercept: Logisch: Konstante aufnehmen (Standard ``True``).
        tol: Konvergenzschwelle der MM-Stufen: Eine Stufe endet, wenn sich kein Koeffizient um mehr als ``tol * (1
            + max|beta|)`` ändert (in den ersten drei Stufen wird höchstens 1e-7 verlangt). Standard 1e-10.
            Seit 1.6.4 eine Zahl > 0. Seit 1.6.6 nur im Rückfall (siehe oben) verwendet.
        maxit: Höchstzahl der Iterationen je MM-Stufe (ganze Zahl, Standard 2000).
            Seit 1.6.4 höchstens 10^8. Seit 1.6.6 nur im Rückfall (siehe oben) verwendet.

    Returns:
        Benannter numerischer Koeffizientenvektor in der Einheit von ``y`` je Einheit des Regressors:
        ``"(Intercept)"`` (falls ``intercept = True``) und je Spalte von ``X`` deren Name (sonst ``x1``, ``x2``,
        ...).

    Literatur:
        Koenker, R. & Bassett, G. (1978), Econometrica 46(1); Hunter, D. R. & Lange, K. (2000), Journal of
        Computational and Graphical Statistics 9(1); Barrodale, I. & Roberts, F. D. K. (1974), Communications of
        the ACM 17(6).

    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(1)
        x = rng.normal(size=500); y = 1 + 2 * x + rng.normal(size=500) * (1 + abs(x))
        print(simlev.quantile_regression(y, X=x, tau=0.9))
    """
    tv = np.atleast_1d(np.asarray(tau, dtype=object))
    if (chk_is_factor(tau) or tv.size != 1 or isinstance(tv[0], (bool, np.bool_, str)) or tv[0] is None
            or not isinstance(tv[0], (int, float, np.integer, np.floating))
            or not math.isfinite(float(tv[0])) or float(tv[0]) <= 0 or float(tv[0]) >= 1):   # seit 1.6.4 ohne Wert
        chk_stop("c.m_quantile_regression")
    tau = float(tv[0])
    if chk_is_factor(y):
        chk_stop("c.m_quantile_regression_2")
    ya = np.asarray(y.to_numpy() if isinstance(y, pd.Series) else y)
    if ya.dtype.kind not in "fiu" or ya.ndim > 1:              # seit 1.6.4 Vektor
        chk_stop("c.m_quantile_regression_2")
    fn = "quantile_regression"
    if chk_is_factor(X):
        chk_stop("faktor", fn, "X")
    intercept = chk_bool1(intercept, fn, "intercept")
    tol = chk_num1(tol, fn, "tol", lo=0, lo_open=True)
    maxit = _e4_count(maxit, fn, "maxit")
    y = ya.astype(np.float64).ravel()
    if isinstance(X, pd.DataFrame):
        nn = [str(c) for c, dt in zip(X.columns, X.dtypes) if dt.kind not in "fiu"]   # auch doppelte Namen
        if nn:
            raise ValueError(chk_msg("c.m_quantile_regression_3", ", ".join("'%s'" % c for c in nn)))
    if X is None:
        Xm = np.zeros((y.size, 0))
        nm = []
    else:
        if isinstance(X, pd.DataFrame):
            Xm = X.to_numpy(dtype=np.float64)
            nm = [str(c) for c in X.columns]
        else:
            Xa = np.asarray(X.to_numpy() if isinstance(X, pd.Series) else X)
            if Xa.dtype.kind not in "fiu":
                chk_stop("c.m_quantile_regression_4")
            Xm = Xa.astype(np.float64)
            if Xm.ndim == 1:
                Xm = Xm.reshape(-1, 1)
            nm = None
        if Xm.shape[0] != y.size:
            raise ValueError(chk_msg("m.quantile_regression", Xm.shape[0], y.size))
        if nm is None:
            nm = ["x%d" % (j + 1) for j in range(Xm.shape[1])]
    if intercept:
        Xm = np.column_stack([np.ones(y.size), Xm]) if Xm.size or Xm.shape[1] else np.ones((y.size, 1))
        nm = ["(Intercept)"] + nm
    ok = np.isfinite(y) & np.isfinite(Xm).all(axis=1)
    y = y[ok]
    Xm = Xm[ok, :]
    p = Xm.shape[1]
    if not p:
        chk_stop("c.m_quantile_regression_5")
    if y.size < p:
        raise ValueError(chk_msg("m.quantile_regression_2", y.size, p))
    qx = _qr_decomp(Xm, y)
    rank = int(qx["rank"])
    if rank < p:
        piv = np.asarray(qx["pivot"], dtype=np.int64)
        bad = [nm[int(k) - 1] for k in piv[rank:]]
        raise ValueError(chk_msg("c.m_quantile_regression_6", ", ".join("'%s'" % b for b in bad)))
    # seit 1.6.5: Regressoren zentrieren/skalieren, Koeffizienten zurückrechnen (R .qr_scale)
    sx = _qr_scale(Xm, intercept)
    Z = sx[0]
    beta = np.asarray(_qr_decomp(Z, y)["coefficients"], dtype=np.float64).ravel()
    out_sd = np.empty(1)
    _ext.abh_qr_sd(np.ascontiguousarray(np.asarray(y, dtype=np.float64).ravel()), out_sd)
    sc = float(out_sd[0])                                  # max(sd(y), 1e-12) im Kern (seit 1.7.0, abh_qr_sd)
    g, opt = _core.quantile_reg_core(y, Z, tau, beta, sc, tol, int(maxit))
    if not opt:
        _sw.warn(chk_msg("c.m_quantile_regression_7"))
    return pd.Series(_qr_unscale(np.asarray(g, dtype=np.float64), sx, intercept), index=nm)


def _qr_scale(X, intercept):
    """``.qr_scale`` (seit 1.6.5): (Z, m, s) mit Z = (X - m) / s je Spalte außer der Konstanten (seit 1.7.0 im Kern,
    abh_qr_scale)."""
    X = np.asarray(X, dtype=np.float64)
    n, p = X.shape
    o = np.empty(int(n * p + 2 * p))
    x_qr_scale = np.ascontiguousarray(np.asarray(X.ravel(order="F"), dtype=np.float64).ravel())
    _ext.abh_qr_scale(x_qr_scale, float(n), float(p), 1.0 if intercept else 0.0, o)
    return o[:n * p].reshape((n, p), order="F"), o[n * p:n * p + p].copy(), o[n * p + p:].copy()


def _qr_unscale(g, sx, intercept):
    """``.qr_unscale``: Steigung g_j / s_j, Konstante g_0 - sum(g_j m_j / s_j) (seit 1.7.0 im Kern, abh_qr_unscale)."""
    g = np.asarray(g, dtype=np.float64).ravel()
    x = np.concatenate([g, np.asarray(sx[1], dtype=np.float64).ravel(), np.asarray(sx[2], dtype=np.float64).ravel()])
    o = np.empty(int(g.size))
    _ext.abh_qr_unscale(np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel()), float(g.size),
                        1.0 if intercept else 0.0, o)
    return o


class SimLevTailRegression(RList):
    """Ergebnis von :func:`tail_regression` (R-Klasse ``SimLevTailRegression``)."""

    r_class = ("SimLevTailRegression",)

    def format(self):
        x = self
        fr = {"week": "Woche", "day": "Tag", "month": "Monat"}[x["frequency"]]
        lines = ["Quantilsregression: Rendite '%s' (%% je %s) auf verzögerte %s; %d Perioden\n" % (
            x["asset"], fr, ", ".join(x["drivers"]), int(x["n"]))]
        cf = x["coefficients"]
        se = cf["se"].to_numpy(dtype=np.float64)
        lo = cf["lower"].to_numpy(dtype=np.float64)
        up = cf["upper"].to_numpy(dtype=np.float64)
        y = pd.DataFrame({
            "Quantil": _sprintf_vec("%g %%", 100 * cf["quantile"].to_numpy(dtype=np.float64)),
            "Term": cf["term"].to_numpy(dtype=object),
            "Koeffizient": _sprintf_vec("%.4f", cf["estimate"].to_numpy(dtype=np.float64)),
            "SE": ["" if math.isnan(s) else _sprintf("%.4f", s) for s in se],
            "90%-KI": ["" if math.isnan(a) else _sprintf("[%.4f, %.4f]", a, b) for a, b in zip(lo, up)]})
        lines.append(_fmt.print_data_frame(y, row_names=False))
        ols = x["ols"]
        lines.append("\nOLS (Mittelwert): %s" % ", ".join(_sprintf_vec("%s %.4f", [str(k) for k in ols.index],
                                                                       ols.to_numpy(dtype=np.float64))))
        return "\n".join(lines)


def _lm_coef(y, X1):
    """``.sl_lsfit(X1, y)$coefficients`` (OLS mit Konstante in ``X1``)."""
    return np.asarray(_sl_gla().lsfit(X1, y)["coefficients"], dtype=np.float64)


def tail_regression(data, asset, drivers, *, quantiles=(0.05, 0.25, 0.5, 0.75, 0.95),
                    frequency=("week", "day", "month"), B=199, block=None, seed=None):
    """Renditequantile in Abhängigkeit von Drittvariablen (Quantilsregression).

    Schätzt für mehrere Quantile, wie sich die Verteilung der Periodenrendite einer Anlage mit dem (verzögerten)
    Zustand von Drittvariablen verschiebt (lineare Quantilsregression mit ``quantile_regression()``, zum Vergleich
    OLS für den Mittelwert). Ein negativer Koeffizient der Inflation im 5-%-Quantil heißt z. B.: Bei höherer
    Inflation fallen die schlechten Perioden schlechter aus, auch wenn sich der Median kaum bewegt. Standardfehler
    per stationärem Block-Bootstrap der Perioden (Voraussetzung: Renditen und Treiber sind stationär).

    Args:
        data: DataFrame mit Spalte ``date`` (Date), Kursspalte (Kursniveaus, keine Renditen) und Zustandsspalten.
        asset: Name der Kursspalte (Zeichenkette).
        drivers: Zeichenvektor der Zustandsspalten (Drittvariablen).
            Seit 1.6.4 mindestens einer, ohne doppelte Namen und nicht asset.
        quantiles: Numerischer Vektor der Quantile als Anteil (Standard ``[0.05, 0.25, 0.5, 0.75, 0.95]``).
        frequency: Renditefrequenz: ``"week"`` (Standard, ISO-Woche), ``"day"`` oder ``"month"``.
            Seit 1.6.6: bei ``"day"`` nur gemeinsame Handelstage aller Anlagen (Attribut ``filled``
            aus ``series_align()``, ohne ``filled`` die Regel der Indikatoren; fehlende Kurse zählen nicht); die
            Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie ``calendar="intersect"``). Bis 1.6.5 jede Zeile
            mit Nullrenditen an den Feiertagen einzelner Anlagen.
        B: Anzahl Bootstrap-Wiederholungen (ganze Zahl, Standard 199; 0 = keine Standardfehler und Intervalle).
            Seit 1.6.4 höchstens 10^8.
        block: Mittlere Blocklänge des stationären Bootstraps in Perioden. ``None`` (Standard) =
            Politis-White-Schätzung auf den absoluten Abweichungen der Rendite vom Mittel (begrenzt auf 2 bis n /
            10).
        seed: Startwert für den Bootstrap. Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis
            reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit ``None`` wird genau einmal
            ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe ``simlev_seed()``), wiederholte Aufrufe
            liefern dann verschiedene Ergebnisse. ``numpy.random.seed()`` wirkt nicht.

    Returns:
        Objekt der Klasse ``SimLevTailRegression`` mit ``coefficients`` (DataFrame: ``quantile``, ``term``,
        ``estimate``, ``se`` (Bootstrap-Standardabweichung), ``lower``, ``upper`` (90-%-Bootstrap-Intervall, 5-
        und 95-%-Quantil); Koeffizienten in Prozentpunkten Log-Rendite je Periode bzw. je Einheit des Treibers),
        ``ols`` (OLS-Koeffizienten, gleiche Einheit), ``data`` (aufbereitete Perioden: ``date``, Log-Rendite als
        Anteil, verzögerte Treiber) sowie ``asset``, ``drivers``, ``quantiles``, ``n`` (Anzahl Perioden),
        ``frequency``, ``B``, ``B_failed`` (Anzahl Bootstrap-Stichproben, die nicht schätzbar waren, z. B. weil
        ein Treiber in der Stichprobe konstant ist; sie fehlen in Standardfehlern und Intervallen, mit Warnung),
        ``block``. Methoden ``print`` und ``plot``.

    Details:
        Zielgröße ist die Log-Rendite der Periode in Prozent, 100 log(P_t / P_t-1); die Kurse werden wie in
        ``dependence_analysis()`` aufbereitet (Fortschreiben fehlender Werte, letzte Zeile je ISO-Woche bzw.
        Monat). Die Treiber gehen mit ihrem Wert am Ende der Vorperiode in ihrer eigenen Einheit ein.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1095
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        d["aktien"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        d["inflation"] = 2 + np.cumsum(rng.normal(0, 0.05, n))
        tr = simlev.tail_regression(d, "aktien", "inflation", quantiles=[0.05, 0.5, 0.95], B=49, seed=1)
        print(tr["coefficients"])
    """
    frequency = _match_arg(frequency, ("week", "day", "month"), "frequency", fn="tail_regression")
    fn = "tail_regression"                                     # seit 1.6.4 vor der Rechnung
    asset = chk_name1(asset, fn, "asset")
    if asset == "date":
        chk_stop("e4.date", fn, "asset")
    drivers = _e4_names(drivers, fn, "drivers")
    _e4_disjoint([asset], drivers, fn, "asset", "drivers")
    _e4_data(data, [asset] + drivers, fn)
    quantiles = _e4_probs(quantiles, fn, "quantiles")
    B = _e4_count(B, fn, "B", lo=0)
    block = chk_num1(block, fn, "block", lo=1, null_ok=True)
    rd = _dep_returns(data, [asset], drivers, frequency)
    ok = _complete_rows(*[rd[c].to_numpy() for c in [asset] + drivers])
    rd = rd.loc[ok].reset_index(drop=True) if not ok.all() else rd
    y = 100 * rd[asset].to_numpy(dtype=np.float64)
    X = rd[drivers].to_numpy(dtype=np.float64)
    n = y.size
    if n < 30:
        chk_stop("c.m_tail_regression")
    p = X.shape[1] + 1
    Xdf = pd.DataFrame(X, columns=drivers)
    est = np.column_stack([quantile_regression(y, X=Xdf, tau=q).to_numpy() for q in quantiles.tolist()])
    X1 = np.column_stack([np.ones(n), X])
    terms = ["(Intercept)"] + drivers
    nq = quantiles.size
    se = np.full((p, nq), _NAN)
    lo = se.copy()
    hi = se.copy()
    n_failed = 0
    if B > 0:
        if block is None:
            out_blk = np.empty(1)
            _ext.abh_tail_block(np.ascontiguousarray(np.asarray(y, dtype=np.float64).ravel()), out_blk)
            block = float(out_blk[0])                                   # seit 1.7.0 im Kern (abh_tail_block)

        S = _sl_gzu().main_stream(seed, "tail_regression")                     # Hauptstrom
        # seit 1.7.0 im Kern (tail_reg_boot in core/slk_abh_research.h; bis 1.6.6 hier mit einem Kernaufruf je Quantil
        # und Wiederholung), wie R
        se, lo, hi, n_failed = _core.tail_reg_boot(y, X1, quantiles, est, float(block), int(B), S)
        if n_failed == B:
            _sw.warn(chk_msg("m.qfit", B))
        elif n_failed > 0:
            _sw.warn(chk_msg("m.qfit_2", n_failed, B, B - n_failed))
    coefs = pd.DataFrame({"quantile": np.repeat(quantiles, len(terms)), "term": terms * nq,
                          "estimate": est.ravel(order="F"), "se": se.ravel(order="F"),
                          "lower": lo.ravel(order="F"), "upper": hi.ravel(order="F")})
    ols = pd.Series(_lm_coef(y, X1), index=terms)
    out = SimLevTailRegression()
    out["coefficients"] = coefs
    out["ols"] = ols
    out["asset"] = asset
    out["drivers"] = drivers
    out["quantiles"] = quantiles
    out["n"] = n
    out["frequency"] = frequency
    out["B"] = B
    out["B_failed"] = n_failed
    out["block"] = block
    out["data"] = rd
    return out


class SimLevCoVaR(RList):
    """Ergebnis von :func:`tail_covar` (R-Klasse ``SimLevCoVaR``)."""

    r_class = ("SimLevCoVaR",)

    def format(self):
        x = self
        st = x["state"]
        lines = [_sprintf("CoVaR (q = %g) für System '%s'%s; %d Perioden (%s), Werte in %% je Periode\n",
                          x["q"], x["system"], (", Zustand: %s" % ", ".join(st)) if st else "", int(x["n"]), x["frequency"])]
        s = x["summary"]
        y = pd.DataFrame({"Anlage": s["asset"].to_numpy(dtype=object),
                          "beta": _sprintf_vec("%.3f", s["beta"].to_numpy(dtype=np.float64)),
                          "VaR Anlage": _sprintf_vec("%.2f", s["var"].to_numpy(dtype=np.float64)),
                          "CoVaR": _sprintf_vec("%.2f", s["covar"].to_numpy(dtype=np.float64)),
                          "Delta-CoVaR": _sprintf_vec("%.2f", s["delta_covar"].to_numpy(dtype=np.float64)),
                          "Delta-CoVaR min": _sprintf_vec("%.2f", s["delta_covar_min"].to_numpy(dtype=np.float64))})
        if "beta_se" in s.columns:                                    # seit 1.7.0 mit Bootstrap
            y["beta 90%-KI"] = [_sprintf("[%.3f, %.3f]", float(a), float(b))
                                for a, b in zip(s["beta_lower"], s["beta_upper"])]
            y["Delta-CoVaR 90%-KI"] = [_sprintf("[%.2f, %.2f]", float(a), float(b))
                                       for a, b in zip(s["delta_covar_lower"], s["delta_covar_upper"])]
        lines.append(_fmt.print_data_frame(y, row_names=False))
        if x.get("B") is not None:
            lines.append(_sprintf("  (stationärer Block-Bootstrap, B = %d, mittlere Blocklänge %.1f Perioden)", int(x["B"]),
                                  float(x["block"])))
        return "\n".join(lines)


def tail_covar(data, system, assets, *, state=None, q=0.05, frequency=("week", "day", "month"), B=0, block=None,
               seed=None):
    """CoVaR und Delta-CoVaR (Adrian & Brunnermeier 2016).

    Nach Adrian & Brunnermeier (2016): Wie weit verschiebt sich das ``q``-Quantil der Rendite von ``system`` (z.
    B. das Portfolio), wenn eine Anlage selbst in ihrem ``q``-Quantil steht, gegenüber ihrem Median? Mit ``state``
    (Drittvariablen, verzögert) werden VaR und CoVaR zeitvariabel: X^sys_t = α + β X^i_t + γ' M_t-1 + ε (Quantil
    q) Δ CoVaR_t = β (VaR^i_t(q) - VaR^i_t(0.5)) Dabei ist VaR^i_t(p) das per ``quantile_regression()`` geschätzte
    (bei ``state = None`` konstante) p-Quantil der Rendite der Anlage, also eine Rendite mit Vorzeichen (Verluste
    negativ), und CoVaR_t = α + β VaR^i_t(q) + γ' M_t-1. Renditen sind Log-Renditen der Periode in Prozent, 100
    log(P_t / P_t-1), aufbereitet wie in ``dependence_analysis()`` (Fortschreiben fehlender Kurse, letzte Zeile je
    ISO-Woche bzw. Monat); Zustandsvariablen gehen mit dem Wert am Ende der Vorperiode ein. Perioden mit fehlenden
    Werten entfallen.

    Reihen ohne Schwankung (seit 1.7.0):
        Eine Reihe ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs
        oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.

    Args:
        data: DataFrame mit Spalte ``date`` (Date), Kursspalten (Kursniveaus, keine Renditen) und gegebenenfalls
            Zustandsspalten.
        system: Name der Kursspalte des Systems bzw. Portfolios (Zeichenkette).
        assets: Zeichenvektor der Kursspalten der einzelnen Anlagen.
        state: Optionaler Zeichenvektor der Zustandsspalten (in ihrer eigenen Einheit). ``None`` (Standard) =
            zeitkonstante Quantile.
            Seit 1.6.4 keine Spalte aus system oder assets.
        q: Quantil als Anteil (Standard 0.05 = 5-%-Quantil). Seit 1.6.5 ein Fehler bei weniger Perioden als
            Koeffizienten + 1 und eine Warnung, wenn im Rand erwartet weniger als 5 Beobachtungen liegen (Perioden
            mal min(q, 1 - q) < 5; eigene Schwelle).
        frequency: Renditefrequenz: ``"week"`` (Standard, ISO-Woche), ``"day"`` oder ``"month"``.
            Seit 1.6.6: bei ``"day"`` nur gemeinsame Handelstage aller Anlagen (Attribut ``filled``
            aus ``series_align()``, ohne ``filled`` die Regel der Indikatoren; fehlende Kurse zählen nicht); die
            Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie ``calendar="intersect"``). Bis 1.6.5 jede Zeile
            mit Nullrenditen an den Feiertagen einzelner Anlagen.
        B: Seit 1.7.0: Anzahl Bootstrap-Wiederholungen für die Unsicherheit von ``beta`` und ``delta_covar`` (ganze
            Zahl, Standard 0 = keine Intervalle, Laufzeit wie bisher). Die Werte streuen stark (bei 200 Perioden kann
            ``beta`` einer Anlage zwischen Stichproben um mehr als den Faktor 2 schwanken); Intervalle zeigen das.
        block: Mittlere Blocklänge des stationären Bootstraps in Perioden (nur mit ``B > 0``). ``None`` (Standard) =
            Politis-White-Schätzung auf den absoluten Abweichungen der Systemrendite vom Mittel (begrenzt auf 2 bis
            n / 10), wie in ``tail_regression()``.
        seed: Startwert für den Bootstrap (nur mit ``B > 0``). Mit Startwert (ganze Zahl, |seed| < 2^53) ist das
            Ergebnis reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit ``None`` wird genau
            einmal ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe ``simlev_seed()``), wiederholte
            Aufrufe liefern dann verschiedene Ergebnisse. ``numpy.random.seed()`` wirkt nicht.

    Returns:
        Objekt der Klasse ``SimLevCoVaR`` mit

        - summary: DataFrame je Anlage: ``asset``, ``beta`` (Steigung der Systemrendite auf die Anlagerendite im
          q-Quantil, ohne Einheit), ``var``, ``covar``, ``delta_covar`` (Mittel über die Zeit) und
          ``delta_covar_min`` (kleinster Wert), alle außer ``beta`` in Prozent je Periode (Renditen mit
          Vorzeichen, Verluste negativ). Mit ``B > 0`` zusätzlich ``beta_se``, ``beta_lower``, ``beta_upper``,
          ``delta_covar_se``, ``delta_covar_lower``, ``delta_covar_upper`` (Standardfehler und 90-%-Intervall aus
          dem 5- und 95-%-Quantil der Wiederholungen) und ``B_failed`` (Wiederholungen, in denen eine Regression
          nicht schätzbar war; sie fehlen, mit Warnung).
        - series: DataFrame mit ``date``, ``asset``, ``var``, ``covar``, ``delta_covar`` je Periode und Anlage
          (Prozent je Periode).

        sowie ``system``, ``state``, ``q``, ``frequency`` und ``n`` (Anzahl Perioden). Methoden ``print`` und
        ``plot``.

    Literatur:
        Adrian, T. & Brunnermeier, M. K. (2016), American Economic Review 106(7), 1705-1741.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1095
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        e = rng.normal(size=n)
        d["aktien"] = 100 * np.cumprod(1 + 0.01 * e)
        d["anleihen"] = 100 * np.cumprod(1 + 0.004 * (0.3 * e + rng.normal(size=n)))
        d["portfolio"] = 0.6 * d["aktien"] + 0.4 * d["anleihen"]
        print(simlev.tail_covar(d, "portfolio", ["aktien", "anleihen"], q=0.05))
    """
    frequency = _match_arg(frequency, ("week", "day", "month"), "frequency", fn="tail_covar")
    fn = "tail_covar"                                          # seit 1.6.4 vor der Rechnung
    system = chk_name1(system, fn, "system")
    if system == "date":
        chk_stop("e4.date", fn, "system")
    assets = _e4_names(assets, fn, "assets")
    state = _e4_names(state, fn, "state", null_ok=True)
    _e4_disjoint([system] + assets, state, fn, "system/assets", "state")
    _e4_data(data, list(dict.fromkeys([system] + assets + (state or []))), fn)
    q = chk_num1(q, fn, "q", lo=0, hi=1, lo_open=True, hi_open=True)
    B = _e4_count(B, fn, "B", lo=0)                             # seit 1.7.0
    block = chk_num1(block, fn, "block", lo=1, null_ok=True)
    cols = list(dict.fromkeys([system] + assets))
    rd = _dep_returns(data, cols, state, frequency)
    ok = _complete_rows(*[rd[c].to_numpy() for c in rd.columns])
    rd = rd.loc[ok].reset_index(drop=True)
    flach_stop(fn, rd[cols].to_numpy(dtype=np.float64), cols)   # seit 1.7.0: Abbruch mit Spaltennamen
    M = rd[state].to_numpy(dtype=np.float64) if state else None
    Mdf = pd.DataFrame(M, columns=state) if state else None
    ys = 100 * rd[system].to_numpy(dtype=np.float64)
    summ = []
    series = []
    nr = len(rd)
    # seit 1.6.5: zu wenige Perioden Fehler, wenige Randbeobachtungen Warnung (R tail_covar)
    kc = 2 + (M.shape[1] if M is not None else 0)
    if 0 < nr < kc + 1:
        chk_stop("c.covar_perioden", fn, nr, kc, kc + 1)
    if nr > 0 and nr * min(q, 1 - q) < 5:
        _sw.warn(chk_msg("c.covar_rand", fn, nr, chk_fmt(q)), UserWarning, stacklevel=2)
    # seit 1.7.0 im Kern (abh_tail_covar): je Anlage die drei Quantilsregressionen, CoVaR und Delta-CoVaR je
    # Periode und die Zusammenfassung; meldet der Kern eine Regression, liefert quantile_regression die Meldung
    m = 0 if M is None else M.shape[1]
    L = 8 + 3 * nr
    XA = [100 * rd[a].to_numpy(dtype=np.float64) for a in assets]
    xin = np.concatenate([ys] + XA + ([np.asarray(M, dtype=np.float64).ravel(order="F")] if m else []))
    ko = np.empty(int(len(assets) * L))
    _ext.abh_tail_covar(np.ascontiguousarray(np.asarray(xin, dtype=np.float64).ravel()), float(nr), float(len(assets)),
                        float(m), float(q), 0.0, ko)
    for k, a in enumerate(assets):
        o = ko[k * L:(k + 1) * L]
        xi = XA[k]
        if o[5] != 0:
            quantile_regression(xi, X=Mdf, tau=q)
        if o[6] != 0:
            quantile_regression(xi, X=Mdf, tau=0.5)
        if o[7] != 0:
            Xs = pd.DataFrame({"xi": xi}) if M is None else pd.concat([pd.DataFrame({"xi": xi}), Mdf], axis=1)
            quantile_regression(ys, X=Xs, tau=q)
        if (o[5:8] == 2).any():
            raise ValueError("interner Fehler: tail_covar")
        var_q = o[8:8 + nr].copy()
        covar = o[8 + nr:8 + 2 * nr].copy()
        dcv = o[8 + 2 * nr:8 + 3 * nr].copy()
        summ.append({"asset": a, "beta": float(o[0]), "var": float(o[1]), "covar": float(o[2]),
                     "delta_covar": float(o[3]), "delta_covar_min": float(o[4])})
        series.append(pd.DataFrame({"date": rd["date"].to_numpy(), "asset": a, "var": var_q, "covar": covar,
                                    "delta_covar": dcv}))
    out = SimLevCoVaR()
    out["summary"] = pd.DataFrame(summ, columns=["asset", "beta", "var", "covar", "delta_covar", "delta_covar_min"])
    out["series"] = pd.concat(series, ignore_index=True) if series else None
    out["system"] = system
    out["state"] = state
    out["q"] = q
    out["frequency"] = frequency
    out["n"] = nr
    if B > 0:
        # seit 1.7.0 Bootstrap der Unsicherheit im Kern (covar_boot in core/slk_abh_research.h): je Wiederholung eine
        # stationäre Ziehung der Perioden und dieselbe Rechnung; sd und 5-/95-%-Quantile von beta und delta_covar
        if block is None:
            out_blk = np.empty(1)
            _ext.abh_tail_block(np.ascontiguousarray(np.asarray(ys, dtype=np.float64).ravel()), out_blk)
            block = float(out_blk[0])                                   # Blocklänge wie tail_regression (abh_tail_block)
        S = _sl_gzu().main_stream(seed, fn)                                # Hauptstrom
        bo = _core.tail_covar_boot(ys, np.column_stack(XA), M, float(q), float(block), int(B), S)
        sm = out["summary"]
        for c, nm_ in enumerate(("beta_se", "beta_lower", "beta_upper", "delta_covar_se", "delta_covar_lower",
                                 "delta_covar_upper")):
            sm[nm_] = bo[c, :].astype(np.float64)
        sm["B_failed"] = bo[6, :].astype(np.int64)
        for k_, a in enumerate(assets):
            nf_ = int(sm["B_failed"].iloc[k_])
            if nf_ > 0:
                _sw.warn(chk_msg("c.covar_boot", fn, nf_, int(B), a, int(B) - nf_))
        out["summary"] = sm
        out["B"] = int(B)
        out["block"] = block
    return out


# ═════════════════════════════════════════════════════════════════════════════
# Bootstrap-Validierung und Stress-Regime
# ═════════════════════════════════════════════════════════════════════════════

def dependence_validate(boot, data, *, agg=5, q=0.10, max_paths=200):
    """Abhängigkeitsstruktur von Bootstrap-Pfaden prüfen.

    Vergleicht Kendalls Tau, Pearson-Korrelation, empirische Tail-Abhängigkeit und die untere
    Exceedance-Korrelation der Indizes in der Historie mit ihrer Verteilung über die Bootstrap-Pfade. Liegt der
    historische Wert am Rand der Pfadverteilung, gibt das Verfahren die Abhängigkeit nicht wieder (z. B.
    Tail-Abhängigkeit beim IID-Bootstrap zwar erhalten, Volatilitäts-Clustering aber nicht).

    Args:
        boot: Objekt der Klasse ``bootstrap_result`` aus ``bootstrap()`` mit mindestens zwei Indizes in der
            Konfiguration.
        data: Historische Daten wie für ``bootstrap()`` (DataFrame oder Matrix mit den Spalten der Konfiguration).
        agg: Zeilen je Periode für die Aggregation (ganze Zahl, Standard 5; z. B. 5 Handelstage oder 7
            Kalendertage ergibt Wochen; 1 = keine Aggregation).
            Seit 1.6.4 eine ganze Zahl ≥ 1, höchstens 10^8.
            Hinweis: ``agg`` zählt Zeilen der Daten, bei Kalendertagsdaten also Kalendertage.
        q: Tail-Wahrscheinlichkeit als Anteil für die Tail-Kennzahlen (Standard 0.10, siehe
            ``tail_dependence()``).
        max_paths: Höchstens so viele Pfade auswerten (Standard 200): seit 1.7.0 gleichmäßig über alle N Pfade
            verteilt, mit m = min(max_paths, N) die Pfade floor(i N / m) + 1 für i = 0, ..., m - 1; bis 1.6.6 die
            ersten ``max_paths`` (bei ``ess = True`` nach Kombination geordnet, also nur kurze Blöcke).
            Seit 1.6.4 eine ganze Zahl ≥ 1 oder Inf (alle Pfade).

    Returns:
        DataFrame mit einer Zeile je Indexpaar und Kennzahl: ``pair``, ``metric`` (``"kendall"``, ``"pearson"``,
        ``"lambda_lower"``, ``"lambda_upper"``, ``"exceed_lower"``), ``historical`` (Wert der Historie),
        ``median``, ``p05``, ``p95`` (Median und 5-/95-%-Quantil über die Pfade) und ``percentile`` (Anteil der
        Pfade mit Wert <= Historie, 0 bis 1). Lesart: geben die Pfade die Kennzahl wieder und ist ihr
        Modell nicht an derselben Historie geschätzt, ist ``percentile`` etwa gleichverteilt; Werte unter 0,025 oder
        über 0,975 sind dann zweiseitig auf dem 5-%-Niveau auffällig. Bei
        fünf Kennzahlen je Paar ist ein auffälliger Wert auch zufällig häufig (bei unabhängigen Kennzahlen
        1 - 0,95^5, rund 23 %); erst mehrere auffällige Werte je Paar oder Werte nahe 0 oder 1 deuten auf eine
        Abweichung.

    Details:
        Alle Kennzahlen werden auf Log-Renditen berechnet, die über nicht überlappende Blöcke von ``agg`` Zeilen
        summiert werden (ein unvollständiger Rest am Ende entfällt; mindestens 20 Blöcke nötig). Historie:
        Renditen der Indizes aus ``data`` gemäß ``boot["config"]`` (Brutto-Renditen bzw. Kurse bei ``input =
        "prices"``); Pfade: Log-Differenzen der Indexspalten der Pfade. Hebelprodukte und Zusatzreihen gehen nicht
        ein.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(2)
        d = pd.DataFrame({"us": 1 + rng.normal(3e-4, 0.01, 1500)})
        d["eu"] = d["us"] * (1 + rng.normal(0, 0.004, 1500))
        cfg = simlev.bootstrap_config({"us": "us", "eu": "eu"})
        b = simlev.bootstrap(d, cfg, method="stationary", n=20, params={"L": 20}, seed=1, progress=False)
        print(simlev.dependence_validate(b, d, agg=5, q=0.10))
    """
    rc = getattr(boot, "r_class", ())
    if "bootstrap_result" not in tuple(rc):
        chk_stop("c.m_dependence_validate")
    fn = "dependence_validate"                                 # seit 1.6.4
    agg = _e4_count(agg, fn, "agg")
    q = chk_num1(q, fn, "q", lo=0, hi=1, lo_open=True, hi_open=True)
    max_paths = chk_scalar(max_paths)
    if not (_e4_numscalar(max_paths) and (float(max_paths) == math.inf or (math.isfinite(float(max_paths)) and
                                          float(max_paths) == math.trunc(float(max_paths)) and float(max_paths) >= 1))):
        chk_stop("e1.ganz_inf", fn, "max_paths", chk_fmt(1))
    cfg = boot["config"]
    idx_names = _as_names(cfg["index_names"])
    if len(idx_names) < 2:
        raise ValueError(chk_msg("m.dependence_validate"))
    _boot_gnu()._boot_numcols(data, cfg, fn)                      # seit 1.6.5 wie bootstrap()
    ret = _boot_gnu()._extract_returns(data, cfg, who=fn)["ret"]
    ret = np.asarray(ret, dtype=np.float64)                  # log() und diff(log()) seit 1.7.0 im Kern (abh_log_diff)
    hist = np.empty(int(ret.size))
    x_log_diff = np.ascontiguousarray(np.asarray(ret.ravel(order="F"), dtype=np.float64).ravel())
    _ext.abh_log_diff(x_log_diff, float(ret.shape[0]), float(ret.shape[1]), 0.0, hist)
    hist = hist.reshape(ret.shape, order="F")
    agg = int(agg)
    # seit 1.7.0 im Kern (core/slc_abh_dep.cpp): je Matrix Blocksummen und Kennzahlen je Paar, Auswahl der Pfade,
    # Auswertung über die Pfade; Meldungen hier
    td_slow = getattr(_tail_dep_fun(q), "__name__", "") != "fast"
    qf = float(q) if not td_slow else 0.5

    def stats_of(L):
        L = np.asarray(L, dtype=np.float64)
        n, d = L.shape
        npr = d * (d - 1) // 2
        out = np.empty(5 * npr)
        wr = np.empty(npr, dtype=np.int32)
        code, wo = _ext.slc_dep_pair_stats(np.ascontiguousarray(L.ravel(order="F")), n, d, agg, qf, 1, out, wr)
        if code == 1:
            chk_stop("c.m_aggr")
        if td_slow:
            _tail_dep_fun(q)(np.zeros(1), np.zeros(1))         # q nicht als eine Zahl: Meldung wie bisher
        for j in range(wo - 1 if code == 2 else npr):
            if wr[j] & 1:
                _st_warn("the standard deviation is zero")
            if wr[j] & 2:
                _st_warn("the standard deviation is zero")
        if code == 2:
            chk_stop("c.m_tail_dependence_2")
        return out
    h = stats_of(hist)
    paths = list(boot["paths"])
    mp = math.inf if float(max_paths) == math.inf else float(max_paths)
    # seit 1.7.0 gleichmäßig über alle Pfade (Regel 1; bis 1.6.6 die ersten max_paths)
    m = _ext.slc_dep_path_pick(len(paths), mp, 1, None)
    ix = np.empty(m, dtype=np.int32)
    _ext.slc_dep_path_pick(len(paths), mp, 1, ix)
    paths = [paths[int(i) - 1] for i in ix]
    cols = []
    for pth in paths:
        if isinstance(pth, pd.DataFrame):
            Pm = pth[idx_names].to_numpy(dtype=np.float64)
        else:
            Pm = np.asarray(pth, dtype=np.float64)
        nl = max(Pm.shape[0] - 1, 0)
        lo_d = np.empty(int(nl * Pm.shape[1]))
        x_log_diff = np.ascontiguousarray(np.asarray(Pm.ravel(order="F"), dtype=np.float64).ravel())
        _ext.abh_log_diff(x_log_diff, float(Pm.shape[0]), float(Pm.shape[1]), 1.0, lo_d)
        cols.append(stats_of(lo_d.reshape((nl, Pm.shape[1]), order="F")))
    P = np.column_stack(cols) if cols else np.zeros((h.size, 0))
    sm = np.empty(4 * h.size)
    _ext.slc_dep_paths_sum(np.ascontiguousarray(P.ravel(order="F")), h.size, P.shape[1], np.ascontiguousarray(h), sm)
    sm = sm.reshape((h.size, 4), order="F")
    pr = ["%s ~ %s" % (idx_names[i], idx_names[j]) for i, j in _combn2(len(idx_names))]
    metrics = ["kendall", "pearson", "lambda_lower", "lambda_upper", "exceed_lower"]
    return pd.DataFrame({"pair": [p for p in pr for _ in range(5)], "metric": metrics * len(pr), "historical": h,
                         "median": sm[:, 0], "p05": sm[:, 1], "p95": sm[:, 2], "percentile": sm[:, 3]})


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._iau_svg import _grid_bars, _grid_lines, _grid_scatter, _grid_svg, _plot_method  # noqa: E402

SimLevDependence.plot = _plot_method(_plot_dependence, "SimLevDependence")
SimLevTailRegression.plot = _plot_method(_plot_tail_regression, "SimLevTailRegression")
SimLevCoVaR.plot = _plot_method(_plot_covar, "SimLevCoVaR")

from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), [
    "copula_fit", "tail_dependence", "dependence_dcc", "dependence_analysis", "quantile_regression",
    "tail_regression", "tail_covar", "dependence_validate", "SimLevDependence", "SimLevTailRegression", "SimLevCoVaR",
    "_dep_regimes", "_dep_returns", "_kendall", "_pobs"
])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_dependence import _NAN, _days, _date_str  # noqa: E402
from ._kon_dependence import _e4_numscalar, _e4_numcol  # noqa: E402
from ._por_dependence import _dep_inputs  # noqa: E402
from ._kon_dependence import _e4_count, _e4_vec  # noqa: E402
