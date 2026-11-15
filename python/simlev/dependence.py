"""Abhängigkeiten, Tail-Risiko und Drittvariablen (Gegenstück zu ``r/R/dependence.R``).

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
- :func:`regime_subset`        Zeilen eines Regimes für Stress-Bootstraps

Drittvariablen gehen immer verzögert ein: Die Rendite der Periode t wird dem
Zustand zugeordnet, der am Ende der Periode t - 1 bekannt war.
"""
from __future__ import annotations

import math
import warnings
from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _dependence_core as _core
from . import _ext
from ._r import fmt as _fmt
from ._r.base import env_from_caller
from ._r import libm as _libm
from ._r.rlist import RList
from ._r.stats_sort import _bincode as _st_bincode   # C-Kern sl_r_bincode (seit 1.6.0)
from ._r.rnum import r_mean, r_pow, r_pow_vec, r_sd, r_sum
from ._util import _match_arg
from ._util import _log1mr2
from .data_prep import _to_date
from ._util import _stats
from ._util import _fmt1, _message as message
from ._util import _colmeans
from .backcast import _fill_na
from .signals import _roll_cov, _roll_mean, _roll_var  # noqa: F401 (_roll_mean für regimes über _dep)

__all__ = ["copula_fit", "tail_dependence", "dependence_dcc", "dependence_analysis", "quantile_regression",
           "tail_regression", "tail_covar", "dependence_validate", "regime_subset",
           "SimLevDependence", "SimLevTailRegression", "SimLevCoVaR"]

_NAN = _fmt.NA_REAL      # R's NA_real_ (Standard hier; arithmetisches NaN: _RNAN)
_RNAN = float("nan")     # R's NaN



# ═════════════════════════════════════════════════════════════════════════════
# Zugriff auf gemeinsame Bausteine (andere Bearbeiter; erst beim Aufruf laden)
# ═════════════════════════════════════════════════════════════════════════════

def _boot():
    from . import bootstrap
    return bootstrap


def _sl():
    """Zufall der C-Bibliothek slc: ``simlev._lib``."""
    from . import _lib
    return _lib


def _boot_idx_stationary(n_src, n_out, L, stream):
    from ._lib_models import boot_idx_stationary
    return boot_idx_stationary(n_src, n_out, L, stream=stream)


# ═════════════════════════════════════════════════════════════════════════════
# Eingabeprüfung Abhängigkeit, Regime, Optimierung, Backcast, Szenarien (seit 1.6.4; Hilfen in
# _pruefen.py, Bausteine e4.* der Tabelle eingabe). Gegenstücke in dependence.R und dependence.jl.
# ═════════════════════════════════════════════════════════════════════════════

from ._pruefen import (chk_bool1, chk_choice, chk_cols, chk_col_nofactor, chk_df, chk_fmt, chk_int1,  # noqa: E402
                       chk_is_factor, chk_max, chk_msg, chk_name1, chk_nofactor, chk_num1, chk_scalar, chk_stop,
                       SL_MAX_N)

def _e4_isna(v):
    from ._sim_base import _isna
    return _isna(v)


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


def _e4_numscalar(v):
    return isinstance(v, (int, float, np.integer, np.floating)) and not isinstance(v, (bool, np.bool_))


def _e4_vec(x, fn, arg):
    """Numerischer Vektor (keine Matrix, Tabelle, Liste aus Feldern, kein Text, keine Wahrheitswerte, keine Kategorie);
    NA erlaubt; eine einzelne Zahl zählt als Vektor der Länge 1 (R ``.e4_vec``)."""
    chk_nofactor(x, fn, arg)
    ok = False
    if _e4_numscalar(x):
        ok = True
    elif isinstance(x, pd.Series):
        ok = len(x) >= 1 and pd.api.types.is_numeric_dtype(x.dtype) and not pd.api.types.is_bool_dtype(x.dtype)
    elif isinstance(x, np.ndarray):
        if x.ndim == 1 and x.size >= 1:
            ok = x.dtype.kind in "fiu" or (x.dtype == object and all(_e4_numscalar(v) or _e4_isna(v) for v in x)
                                           and any(_e4_numscalar(v) for v in x))
    elif isinstance(x, (list, tuple)):
        ok = len(x) >= 1 and all(_e4_numscalar(v) or _e4_isna(v) for v in x) and any(_e4_numscalar(v) for v in x)
    if not ok:
        chk_stop("zahlen", fn, arg)
    return x


def _e4_numcol(data, col, fn):
    """Zahlenspalte (keine Kategorie, kein Text, keine Wahrheitswerte); eine Spalte nur aus NA gilt als
    Zahlenspalte (R ``.e4_numcol``)."""
    from ._sim_base import _column
    k, a = _column(data[col])
    if k == "factor":
        chk_stop("spalte_faktor", fn, col)
    if not (k == "numeric" or all(_e4_isna(v) for v in a)):
        chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    return data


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


def _e4_count(x, fn, arg, lo=1, hi=None, null_ok=False):
    """Anzahl: ganze Zahl >= lo, höchstens hi (R ``.e4_count``). Ergebnis: Einzelwert."""
    x = chk_scalar(x)
    if x is None and null_ok:
        return x
    chk_int1(x, fn, arg, lo=lo)
    chk_max(x, SL_MAX_N if hi is None else hi, fn, arg)
    return x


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


_E4_TRUE = ("T", "TRUE", "true", "True")
_E4_FALSE = ("F", "FALSE", "false", "False")


def _e4_cond(cond, fn):
    """Bedingung als Wahrheitswerte wie R ``as.logical`` (Text ``"TRUE"``/``"FALSE"`` usw., Zahlen ungleich 0 = wahr,
    anderer Text NA), NA = False (mildere Regel); Kategorie, Datum, Matrix
    und andere Objekte sind ein Fehler (R ``.e4_cond``). Ergebnis: bool-Feld."""
    if chk_is_factor(cond):
        chk_stop("e4.bedingung", fn)
    if isinstance(cond, (pd.Series, pd.Index)):
        if isinstance(cond.dtype, pd.CategoricalDtype) or pd.api.types.is_datetime64_any_dtype(cond.dtype):
            chk_stop("e4.bedingung", fn)
        if isinstance(cond.dtype, np.dtype) and cond.dtype.kind in "biuf":
            cond = cond.to_numpy()                             # seit 1.6.4 ohne object, Regel wie unten
        else:
            cond = cond.to_numpy(dtype=object)
    if isinstance(cond, (bool, np.bool_)) or _e4_numscalar(cond) or cond is None or cond is pd.NA:
        cond = [cond]
    if isinstance(cond, np.ndarray) and cond.ndim == 1 and cond.dtype.kind in "biuf":
        # seit 1.6.4 für Wahrheitswert- und Zahlenfelder ohne Umweg über object: dieselbe Regel wie unten
        # (NA/NaN = False, Zahl ungleich 0 = True)
        if cond.dtype.kind == "b":
            return cond.astype(bool, copy=True)
        if cond.dtype.kind == "f":
            return ~np.isnan(cond) & (cond != 0)
        return cond != 0
    try:
        ca = np.asarray(cond, dtype=object)
    except (TypeError, ValueError):
        chk_stop("e4.bedingung", fn)
    if ca.ndim != 1:
        chk_stop("e4.bedingung", fn)
    out = np.zeros(ca.size, dtype=bool)
    for i, v in enumerate(ca):
        if _e4_isna(v):
            continue
        if isinstance(v, (bool, np.bool_)):
            out[i] = bool(v)
        elif _e4_numscalar(v):
            out[i] = float(v) != 0.0
        elif isinstance(v, str):
            if v not in _E4_TRUE and v not in _E4_FALSE:
                chk_stop("e4.bedingung_text", fn)              # nicht lesbarer Text ist ein Fehler
            out[i] = v in _E4_TRUE
        else:
            chk_stop("e4.bedingung", fn)
    return out


# ═════════════════════════════════════════════════════════════════════════════
# Kleine R-Hilfen (base-Semantik)
# ═════════════════════════════════════════════════════════════════════════════

def _rnan_of(vals):
    """NaN-Ergebnis von R's ``min()``/``max()``: ein NA hat Vorrang, sonst das letzte NaN; ``None`` ohne NaN.

    ``vals``: float64-Feld (seit 1.5.2 ohne Python-Schleife; vorher Liste von Zahlen)."""
    nan = vals != vals
    if not nan.any():
        return None
    na = nan & ((vals.view(np.uint64) & 0xFFFFFFFF) == 1954)
    return float(vals[int(np.argmax(na))] if na.any() else vals[np.flatnonzero(nan)[-1]])


def _rvals(xs):
    """Alle Argumente als ein float64-Feld (R ``c(...)`` für ``min``/``max``)."""
    return np.concatenate([np.asarray(x, dtype=np.float64).ravel() for x in xs]) if xs else np.empty(0)


def _rmin(*xs):
    """R ``min()``: NA/NaN pflanzt sich fort (NA vor NaN); sonst das erste kleinste Element."""
    vals = _rvals(xs)
    r = _rnan_of(vals)
    if r is not None:
        return r
    return float(vals[int(np.argmin(vals))]) if vals.size else math.inf


def _rmax(*xs):
    """R ``max()``: NA/NaN pflanzt sich fort (NA vor NaN); sonst das erste größte Element."""
    vals = _rvals(xs)
    r = _rnan_of(vals)
    if r is not None:
        return r
    return float(vals[int(np.argmax(vals))]) if vals.size else -math.inf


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


def _rank_avg(x):
    """``rank(x, ties.method = "average")`` für endliche Werte (C-Kern ``sl_r_rank``, seit 1.5.2)."""
    x = np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())
    out = np.empty(x.size)
    _ext.slc_r_rank(x, 0, out)
    return out


def _pobs(x):
    """Pseudo-Beobachtungen (Ränge / (n + 1))."""
    x = np.asarray(x, dtype=np.float64).ravel()
    return _rank_avg(x) / (x.size + 1)


def _combn2(k):
    """``combn(k, 2)`` als Liste von (i, j) (0-basiert) in R-Reihenfolge."""
    return [(i, j) for i in range(k) for j in range(i + 1, k)]


def _scale1(x):
    """``scale(x)[, 1]`` für einen Vektor."""
    x = np.asarray(x, dtype=np.float64)
    xc = x - _colmeans(x.reshape(-1, 1))[0]
    v = xc[~np.isnan(xc)]
    s = math.sqrt(r_sum(v * v) / max(1, v.size - 1))
    return xc / s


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


def _date_str(d):
    s = _fmt.format_date(np.asarray([d], dtype="datetime64[D]"))
    return str(np.asarray(s, dtype=object).ravel()[0])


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


def _dates_arr(x):
    return np.asarray(x, dtype="datetime64[D]")


def _days(d):
    d = _dates_arr(d)
    out = (d - np.datetime64("1970-01-01", "D")).astype(np.int64).astype(np.float64)
    out[np.isnat(d)] = _NAN
    return out


def _seq_len_out(a, b, n):
    """``seq(a, b, length.out = n)`` (seq.default)."""
    if n == 1:
        return np.array([a], dtype=np.float64)
    if n == 2:
        return np.array([a, b], dtype=np.float64)
    if a == b:
        return np.full(n, a, dtype=np.float64)
    n1 = n - 1
    by = (b - a) / n1
    mid = [a + i * by for i in range(1, n1)]
    return np.array([a] + mid + [b], dtype=np.float64)


def _bincode(x, breaks, right=True, include_lowest=False):
    """``.bincode`` (Intervallnummern 1..; 0 = NA; seit 1.6.0 C-Kern ``sl_r_bincode``)."""
    code = _st_bincode(np.asarray(x, dtype=np.float64).ravel(), breaks, right, include_lowest)
    return np.where(np.isnan(code), 0, code).astype(np.int64)


def _seq_len_core(a, b, n):
    """``seq.int(a, b, length.out = n)`` wie R (seit 1.6.5 Kern ``sl_r_seq_len`` über ``stats.seq_len_out``; bis
    1.6.4 eigene Fassung mit ``b - (n - 1 - i) by`` ab der Mitte, 1 ulp anders)."""
    return np.array(np.atleast_1d(_stats().seq_len_out(float(a), float(b), int(n))), dtype=np.float64)


def _cut_n(x, k):
    """``cut(x, k, labels = FALSE)`` mit einer Intervallanzahl ``k``."""
    x = np.asarray(x, dtype=np.float64)
    nb = int(k + 1)
    fin = x[~np.isnan(x)]
    rx = (float(np.min(fin)), float(np.max(fin)))
    dx = rx[1] - rx[0]
    if dx == 0:
        dx = abs(rx[0]) if rx[0] != 0 else 1.0
        br = _seq_len_core(rx[0] - dx / 1000, rx[1] + dx / 1000, nb)
    else:
        br = _seq_len_core(rx[0], rx[1], nb)
        br[0] = rx[0] - dx / 1000
        br[nb - 1] = rx[1] + dx / 1000
    return _bincode(x, br, right=True)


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


# ── Statistik-Bausteine (über simlev._r.stats/linalg und die C-Bibliothek simlev._lib) ──

def _quantile(x, probs, na_rm=False):
    return _stats().quantile(np.asarray(x, dtype=np.float64), probs, na_rm=na_rm, names=False)


def _q1(x, p, na_rm=False):
    r = np.atleast_1d(np.asarray(_quantile(x, [p], na_rm=na_rm), dtype=np.float64))
    return float(r[0])


def _cor(x, y=None, method="pearson"):
    return _stats().cor(x, y, method=method)


def _cor1(x, y, method="pearson"):
    r = _cor(np.asarray(x, dtype=np.float64), np.asarray(y, dtype=np.float64), method=method)
    return float(np.asarray(r, dtype=np.float64).ravel()[0])


def _cormat(X, method="pearson"):
    r = _cor(np.asarray(X, dtype=np.float64), None, method=method)
    if isinstance(r, pd.DataFrame):
        r = r.to_numpy(dtype=np.float64)
    return np.asarray(r, dtype=np.float64)


def _median(x, na_rm=False):
    return float(_stats().median(np.asarray(x, dtype=np.float64), na_rm=na_rm))


def _optimize(f, lower, upper):
    o = _stats().optimize(f, (lower, upper))
    return float(o["minimum"]), float(o["objective"])


# Verteilungen der C-Bibliothek slc, wie .sl_qnorm usw. in R
def _qnorm(p):
    return _sl().qnorm(p)


def _qt(p, df):
    return _sl().qt(p, df)


def _pt(q, df):
    return _sl().pt(q, df)


def _lgamma(x):
    return float(_sl().lgamma(x))


# ═════════════════════════════════════════════════════════════════════════════
# Renditen und Pseudo-Beobachtungen
# ═════════════════════════════════════════════════════════════════════════════

def _dep_sort_dates(data, what="data"):
    """Zeilen nach Datum ordnen (R: ``.dep_sort_dates``).

    Fehlende oder doppelte Daten sind ein Fehler, unsortierte Zeilen werden
    mit Hinweis aufsteigend sortiert; ``date`` wird per ``_to_date`` in
    ``datetime64[D]`` gewandelt.
    """
    data = data.copy()
    d = _to_date(data["date"], "%s: Spalte 'date'" % what)
    data["date"] = d
    na = np.isnat(d)
    if na.any():
        idx = (np.nonzero(na)[0][:5] + 1).tolist()
        chk_stop("c.m_dep_sort_dates", what, ", ".join(str(i) for i in idx))
    days = _days(d)
    _, first = np.unique(days, return_index=True)
    if first.size < days.size:
        seen = set()
        dup = []
        dset = set()
        for v in days.tolist():
            if v in seen and v not in dset:
                dup.append(v)
                dset.add(v)
            seen.add(v)
        txt = ", ".join(_date_str(np.datetime64("1970-01-01", "D") + np.timedelta64(int(v), "D")) for v in dup[:5])
        more = " und %d weitere" % (len(dup) - 5) if len(dup) > 5 else ""
        chk_stop("c.m_dep_sort_dates_2", what, txt, more)
    if np.any(days[1:] < days[:-1]):
        message(chk_msg("bs.sortiert", what))
        o = np.argsort(days, kind="stable")
        f = data.attrs.get("filled")
        data = data.iloc[o]
        # seit 1.6.6 mit dem Attribut filled in derselben Ordnung (bis dahin ließ Python es weg, R las es falsch)
        if isinstance(f, pd.DataFrame) and len(f) == len(o):
            data.attrs["filled"] = f.iloc[o].reset_index(drop=True)
    return data


def _dep_check_prices(v, a, d):
    """Kursspalte prüfen: vorhandene Werte müssen positiv und endlich sein."""
    v = np.asarray(v, dtype=np.float64)
    bad = np.nonzero(~np.isnan(v) & (~np.isfinite(v) | (v <= 0)))[0]
    if bad.size:
        more = " und %d weitere Werte" % (bad.size - 1) if bad.size > 1 else ""
        # seit 1.6.4 ohne den Wert, mit dem Datum als Ort in data
        chk_stop("c.m_dep_check_prices", a, _date_str(_dates_arr(d)[bad[0]]), more)
    return v


def _period_keys(d, frequency):
    """``format(d, "%G-%V")`` bzw. ``"%Y-%m"`` als vergleichbare Schlüssel."""
    s = _fmt.format_date(_dates_arr(d), "%G-%V" if frequency == "week" else "%Y-%m")
    return [str(v) for v in np.asarray(s, dtype=object).ravel()]


def _period_codes(d, frequency):
    """Ganzzahlige Periodenschlüssel mit derselben Gleichheit wie :func:`_period_keys` (seit 1.6.4; wie R
    ``.date_key``): Tag des Montags der ISO-Woche bzw. Monatsindex (``datetime64[M]``); ``None`` bei fehlenden Daten
    (dann Text wie bisher)."""
    da = _dates_arr(d)
    if np.isnat(da).any():
        return None
    if frequency == "week":
        z = (da - np.datetime64("1970-01-01", "D")).astype(np.int64)
        return z - (z + 3) % 7
    return da.astype("datetime64[M]").astype(np.int64)


def _period_breaks(d, frequency):
    """``key[i + 1] != key[i]`` für i = 0..n-2 (Periodenwechsel nach Zeile i) als bool-Feld."""
    c = _period_codes(d, frequency)
    if c is None:
        key = _period_keys(d, frequency)
        return np.array([key[i + 1] != key[i] for i in range(len(key) - 1)], dtype=bool)
    return c[1:] != c[:-1]


def _dep_trading(data, assets, day):
    """Gemeinsame Handelstage mehrerer Kursspalten (R ``.dep_trading``; seit 1.6.6): Zeile zählt, wenn sie für jede
    Anlage ein Handelstag ist (Kern ``trading_mask``, Modus "auto") und jede Anlage einen Kurs hat.
    ``_dep_sort_dates`` sortiert ``filled`` mit den Zeilen."""
    from . import indicators as _ind
    K = np.ones(len(day), dtype=bool)
    dd = np.asarray(day, dtype=np.float64)
    for a in assets:
        x = np.ascontiguousarray(_num(data[a]), dtype=np.float64)
        mask, _, _ = _ind._mask(x, _ind._filled(data, a, dd), dd, _ind._MASK["auto"])
        K &= (mask != 0) & ~np.isnan(x)
    return K


def _dep_returns(data, assets, conditions=None, frequency="week", drop_flat=True):
    """Periodenrenditen und verzögerte Zustandsvariablen (R: ``.dep_returns``)."""
    if not isinstance(data, pd.DataFrame) or "date" not in data.columns:
        chk_stop("c.m_dep_returns")
    assets = _as_names(assets)
    conditions = _as_names(conditions)
    miss = [c for c in dict.fromkeys(assets + conditions) if c not in data.columns]
    if miss:
        raise ValueError(chk_msg("m.dep_returns", ", ".join(miss)))
    data = _dep_sort_dates(data)
    d = _dates_arr(data["date"].to_numpy())
    nr = d.size
    if frequency == "day":
        # seit 1.6.6: nur gemeinsame Handelstage (bis 1.6.5 jede Zeile)
        end = np.flatnonzero(_dep_trading(data, assets, _days(d)))
    else:
        # letzte Zeile je Periode; seit 1.6.4 über ganzzahlige Schlüssel, gleiche Enden
        end = np.flatnonzero(np.r_[_period_breaks(d, frequency), True]) if nr else np.zeros(0, dtype=np.int64)
    V = np.empty((nr, len(assets)))
    for j, a in enumerate(assets):
        V[:, j] = _fill_na(_dep_check_prices(_num(data[a]), a, d), "locf", keep_leading=True)
    V = V[end, :]
    if V.shape[0] >= 1:
        lv = _libm.log(V) if V.size else V
        R = lv[1:, :] - lv[:-1, :]
    else:
        R = np.zeros((0, len(assets)))
    out = pd.DataFrame({"date": d[end][1:]})
    for j, a in enumerate(assets):
        out[a] = R[:, j]
    for cn in conditions:
        cv = _fill_na(_num(data[cn]), "locf", keep_leading=True)[end]
        out[cn] = cv[:-1] if cv.size else cv
    ok = ~np.isnan(R).any(axis=1) if R.size else np.ones(R.shape[0], dtype=bool)
    if drop_flat and frequency == "day":
        ok &= (np.abs(R) > 0).sum(axis=1) > 0
    out = out.loc[ok].reset_index(drop=True)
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


# ═════════════════════════════════════════════════════════════════════════════
# Copulas
# ═════════════════════════════════════════════════════════════════════════════

def _fam_parts(family):
    import re
    rot = re.sub(r"^[a-z]+_?", "", family, count=1)
    base = re.sub(r"_.*$", "", family, count=1)
    return base, rot


def _cop_ll(family, par, u, v):
    """Log-Dichte einer Copula (Summe), Familien inkl. Rotationen (``.cop_ll``)."""
    base, rot = _fam_parts(family)
    u = np.asarray(u, dtype=np.float64)
    v = np.asarray(v, dtype=np.float64)
    par = [float(p) for p in np.atleast_1d(np.asarray(par, dtype=np.float64))]
    if rot == "180":
        u = 1 - u
        v = 1 - v
    elif rot == "90":
        u = 1 - u
    elif rot == "270":
        v = 1 - v
    lg = _libm.log
    l1p = _libm.log1p
    with np.errstate(all="ignore"):
        if base == "gaussian":
            r = par[0]
            x = np.asarray(_qnorm(u), dtype=np.float64)
            y = np.asarray(_qnorm(v), dtype=np.float64)
            ll = _cop_g_ll(r, x, y, x * x, y * y)
        elif base == "t":                     # Hilfen _cop_t_c0, _cop_t_ll
            r, nu = par[0], par[1]
            x = np.asarray(_qt(u, nu), dtype=np.float64)
            y = np.asarray(_qt(v, nu), dtype=np.float64)
            ll = _cop_t_ll(r, nu, _cop_t_c0(nu), x, y, x * x, y * y,
                           (nu + 1) / 2 * (l1p(x * x / nu) + l1p(y * y / nu)))
        elif base == "clayton":
            th = par[0]
            ll = _cop_ll_log((_libm.log1p(th) - (1 + th) * (lg(u) + lg(v))
                              - (2 + 1 / th) * lg(r_pow_vec(u, -th) + r_pow_vec(v, -th) - 1)), "clayton", th, u, v)
        elif base == "gumbel":
            th = par[0]
            a = -lg(u)
            b = -lg(v)
            A = r_pow_vec(a, th) + r_pow_vec(b, th)
            A1 = r_pow_vec(A, 1 / th)
            ll = _cop_ll_log((-A1 + a + b + (th - 1) * (lg(a) + lg(b)) + (2 / th - 2) * lg(A)
                              + l1p((th - 1) / A1)), "gumbel", th, u, v)
        elif base == "frank":
            th = par[0]
            if abs(th) < 1e-8:
                return 0.0
            e1 = -_libm.expm1(-th)
            # seit 1.6.5: Nenner ohne Auslöschung (R .cop_ll)
            D = (_libm.exp(-th * u) * (-_libm.expm1(-th * v))
                 + _libm.exp(-th * v) * (-_libm.expm1(-th * (1 - v))))
            ll = lg(th * e1) - th * (u + v) - 2 * lg(np.abs(D))
        else:
            raise ValueError(chk_msg("m.cop_ll", family))
    s = r_sum(ll)
    return -1e10 if not math.isfinite(s) else s


def _cop_ll_log(ll, base, th, u, v):
    """Seit 1.6.6: nicht endliche Terme der Log-Dichte von Clayton/Gumbel ganz im Logarithmus aus
    dem Kern (wie R ``.cop_ll_log``); bitgleich, wo die Formel endlich ist."""
    if np.isfinite(ll).all():
        return ll
    ll = np.array(ll, dtype=np.float64, ndmin=1)
    b = ~np.isfinite(ll)
    ll[b] = _cop_eval(base, [th], np.atleast_1d(u)[b], np.atleast_1d(v)[b], 0)
    return ll


# Teile der Log-Dichten der Gauss- und t-Copula je Beobachtung (wie .cop_g_ll, .cop_t_ll in R), auch für die
# Profil-Likelihood in _cop_fit_t; x2 = x^2, y2 = y^2, B = (nu + 1)/2 (log1p(x^2/nu) + log1p(y^2/nu)).
def _cop_g_ll(r, x, y, x2, y2):
    r2 = r * r
    with np.errstate(all="ignore"):
        return -0.5 * _log1mr2(r) - (r2 * (x2 + y2) - 2 * r * x * y) / (2 * ((1 - r) * (1 + r)))


def _cop_t_ll(r, nu, c0, x, y, x2, y2, B):
    with np.errstate(all="ignore"):
        c = c0 - 0.5 * _log1mr2(r)
        return c - (nu + 2) / 2 * _libm.log1p((x2 - 2 * r * x * y + y2) / (nu * ((1 - r) * (1 + r)))) + B


def _cop_t_c0(nu):
    """c0(nu) = lgamma((nu+2)/2) + lgamma(nu/2) - 2 lgamma((nu+1)/2); für nu > 64 asymptotisch (``.cop_t_c0``)."""
    if nu <= 64:
        return _lgamma((nu + 2) / 2) + _lgamma(nu / 2) - 2 * _lgamma((nu + 1) / 2)
    a = nu / 2
    ia2 = 1 / (a * a)
    return ((((31 / 9216 * ia2 - 17 / 7168) * ia2 + 1 / 320) * ia2 - 1 / 96) * ia2 + 1 / 4) / a


def _cop_fit_t(u, v):
    """t-Copula per Profil-Likelihood in nu (``.cop_fit_t``); Ergebnis [atanh rho, nu, -loglik].

    Seit 1.6.0 ganz im Kern (``sl_tcop_fit``, qt auf mehreren Threads); nur bei einer nicht endlichen Auswertung oder
    einer Warnung von qt wie bisher hier (gleiche Meldungen)."""
    uu = np.ascontiguousarray(u, dtype=np.float64)
    vv = np.ascontiguousarray(v, dtype=np.float64)
    r = _ext.slc_tcop_fit(uu, vv, _sl().nthreads()) if uu.ndim == 1 and uu.shape == vv.shape else None
    if r is not None:
        return [r[0], r[1], r[2]]
    best = [0.0, math.inf, math.inf]

    def prof(nu):
        if math.isinf(nu):
            x = np.asarray(_qnorm(u), dtype=np.float64)
            y = np.asarray(_qnorm(v), dtype=np.float64)
            x2, y2 = x * x, y * y

            def g(th):
                s = r_sum(_cop_g_ll(math.tanh(th), x, y, x2, y2))
                return 1e10 if not math.isfinite(s) else -s
        else:
            x = np.asarray(_qt(u, nu), dtype=np.float64)
            y = np.asarray(_qt(v, nu), dtype=np.float64)
            x2, y2 = x * x, y * y
            B = (nu + 1) / 2 * (_libm.log1p(x2 / nu) + _libm.log1p(y2 / nu))
            c0 = _cop_t_c0(nu)

            def g(th):
                s = r_sum(_cop_t_ll(math.tanh(th), nu, c0, x, y, x2, y2, B))
                return 1e10 if not math.isfinite(s) else -s
        o = _stats().optimize(g, (-20.0, 20.0), tol=1e-10)
        mn, ob = float(o["minimum"]), float(o["objective"])
        if ob < best[2]:
            best[0], best[1], best[2] = mn, nu, ob
        return ob

    nus = [2 + 2.0 ** k for k in range(-4, 13)] + [math.inf]
    K = len(nus)
    f = [prof(nu) for nu in nus]
    k = int(np.argmin(f)) + 1                       # 1-basiert wie which.min
    if k >= K - 1:
        _stats().optimize(lambda s: prof(math.inf if s == 0 else 1 / s), (0.0, 1 / nus[K - 3]), tol=1e-9)
    else:
        lo = _libm.log(nus[0] - 2) - 30 if k == 1 else _libm.log(nus[k - 2] - 2)
        _stats().optimize(lambda t2: prof(2 + _libm.exp(t2)), (lo, _libm.log(nus[k] - 2)), tol=1e-6)
    return best


def _cop_lambda(family, par):
    """Tail-Koeffizienten einer Copula (unten, oben) als Series."""
    base, rot = _fam_parts(family)
    par = [float(p) for p in np.atleast_1d(np.asarray(par, dtype=np.float64))]
    if base in ("gaussian", "frank"):
        lam = [0.0, 0.0]
    elif base == "t":
        rho, nu = par[0], par[1]
        v = 2 * float(_pt(-math.sqrt((nu + 1) * (1 - rho) / (1 + rho)), nu + 1))
        lam = [v, v]
    elif base == "clayton":
        lam = [r_pow(2.0, -1 / par[0]), 0.0]
    elif base == "gumbel":
        lam = [0.0, 2 - r_pow(2.0, 1 / par[0])]
    else:
        lam = []
    if rot == "180":
        lam = lam[::-1]
    if rot in ("90", "270"):
        lam = [0.0, 0.0]
    return pd.Series(lam, index=["lower", "upper"], dtype=np.float64)


# ── Familien im Kern (seit 1.6.6; core/slc_cop.h), wie in R/dependence.R ──
_COP_FAM = {"independence": 0, "gaussian": 1, "t": 2, "clayton": 3, "gumbel": 4, "frank": 5, "joe": 6,
            "galambos": 7, "tawn1": 8, "tawn2": 9}
_COP_NEU = ("joe", "galambos", "tawn1", "tawn2")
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
    """Standardliste nach dem Vorzeichen von tau (seit 1.6.6 mit Joe, Galambos, tawn1, tawn2)."""
    if tau >= 0:
        return ["gaussian", "t", "clayton", "gumbel", "frank", "joe", "galambos", "tawn1", "tawn2",
                "clayton_180", "gumbel_180", "joe_180", "galambos_180", "tawn1_180", "tawn2_180"]
    return ["gaussian", "t", "frank", "clayton_90", "clayton_270", "gumbel_90", "gumbel_270", "joe_90", "joe_270",
            "galambos_90", "galambos_270", "tawn1_90", "tawn1_270", "tawn2_90", "tawn2_270"]


def _cop_criterion(criterion, fn):
    """Auswahlkriterium "aic" (Standard) oder "bic"."""
    if isinstance(criterion, (tuple, list)) and list(criterion) == ["aic", "bic"]:
        return "aic"
    return chk_choice(criterion, fn, "criterion", ["aic", "bic"])


def _cop_par2(par):
    p = [float(x) for x in np.atleast_1d(np.asarray(par, dtype=np.float64))][:2] + [0.0, 0.0]
    return np.array([0.0 if math.isnan(z) else z for z in p[:2]], dtype=np.float64)


def _cop_eval(family, par, u, v, what):
    """Kern-Auswertung (what: 0 Log-Dichte, 1 h1(u | v), 2 h2(v | u), 3 h1^-1, 4 h2^-1, 5 Verteilung) wie .cop_eval."""
    f, r = _cop_code(family)
    uu = np.ascontiguousarray(u, dtype=np.float64)
    vv = np.ascontiguousarray(v, dtype=np.float64)
    out = np.empty(uu.shape[0], dtype=np.float64)
    _ext.slc_cop_eval(f, r, _cop_par2(par), uu, vv, int(what), _sl().nthreads(), out)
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


def _cop_fit_core(family, u, v):
    """Anpassung im Kern: SL_COP_R_LEN Felder (par1, par2, nll, k, aic, bic, edge, flag) und Tail unten, oben."""
    f, r = _cop_code(family)
    res = np.zeros(_COP_R_LEN + 2, dtype=np.float64)
    _ext.slc_cop_fit(f, r, np.ascontiguousarray(u, dtype=np.float64), np.ascontiguousarray(v, dtype=np.float64),
                     _sl().nthreads(), res)
    return res


def _cop_indep_test(n, tau):
    return list(_ext.slc_cop_indep_test(int(n), float(tau)))


def _cop_select(families, u, v, criterion="aic"):
    """Auswahl im Kern (sl_cop_select): [Matrix je Kandidat (par1, par2, nll, k, aic, bic, edge, flag), best 1-basiert]."""
    cd = [_cop_code(f) for f in families]
    fam = np.array([c[0] for c in cd], dtype=np.int32)
    rot = np.array([c[1] for c in cd], dtype=np.int32)
    res = np.zeros(len(cd) * _COP_R_LEN, dtype=np.float64)
    best = _ext.slc_cop_select(fam, rot, ["aic", "bic"].index(criterion), np.ascontiguousarray(u, dtype=np.float64),
                               np.ascontiguousarray(v, dtype=np.float64), _sl().nthreads(), res)
    return [res.reshape(len(cd), _COP_R_LEN), best + 1]


def _finite_pairs(x, y):
    x = _num(x)
    y = _num(y)
    ok = np.isfinite(x) & np.isfinite(y)
    return x[ok], y[ok]


def copula_fit(x, y, *, families=None, criterion=("aic", "bic")):
    """Copulas an zwei Reihen anpassen (Pseudo-ML auf Rängen, Auswahl per AIC oder BIC).

    Passt mehrere bivariate Copula-Familien an zwei Reihen (z. B. Periodenrenditen zweier Anlagen) an und
    vergleicht sie per AIC. Pseudo-Maximum-Likelihood auf Rängen (Genest, Ghoudi & Rivest 1995): Die Reihen werden
    in Pseudo-Beobachtungen Rang / (n + 1) umgerechnet, die Ränder gehen also nicht ein. Familien: Gauß-, t-,
    Clayton-, Gumbel- und Frank-Copula, seit 1.6.6 auch Joe-, Galambos- und Tawn-Copula. Clayton, Gumbel, Joe,
    Galambos und Tawn erfassen asymmetrische Tails: Clayton die gemeinsamen Abstürze (unterer Tail), die übrigen
    gemeinsame Anstiege; die um 180 Grad rotierten Varianten jeweils umgekehrt.
    Bei negativer Abhängigkeit (z. B. Aktien und Anleihen in Deflationsphasen) werden die um 90/270 Grad rotierten
    Varianten verwendet. Kendalls Tau wird intern in O(n log n) berechnet (gleiches Ergebnis wie
    ``stats::cor(method = "kendall")``).

    Args:
        x, y: Numerische Vektoren gleicher Länge (z. B. Renditen; nur die Ränge zählen). Paare mit nicht endlichen
            Werten werden entfernt; mindestens 20 Paare nötig.
            Seit 1.6.4 nur Zahlenvektoren (keine Matrix, Liste, Wahrheitswerte, Faktor oder Text).
        families: Zeichenvektor der Familien: ``"gaussian"``, ``"t"``, ``"frank"`` sowie ``"clayton"``,
            ``"gumbel"``, ``"joe"``, ``"galambos"``, ``"tawn1"``, ``"tawn2"`` (die letzten vier seit 1.6.6),
            diese jeweils optional mit Rotation ``"_90"``, ``"_180"`` oder ``"_270"`` (z. B. ``"clayton_180"``).
            Namen gelten wörtlich (``"joe"`` ist nur die ungedrehte Joe-Copula). ``None`` (Standard) = Auswahl
            nach dem Vorzeichen von Kendalls Tau: bei Tau >= 0 ``gaussian``, ``t``, ``clayton``, ``gumbel``,
            ``frank``, ``joe``, ``galambos``, ``tawn1``, ``tawn2``, ``clayton_180``, ``gumbel_180``,
            ``joe_180``, ``galambos_180``, ``tawn1_180``, ``tawn2_180``; sonst ``gaussian``, ``t``, ``frank``
            und ``clayton``, ``gumbel``, ``joe``, ``galambos``, ``tawn1``, ``tawn2`` je mit ``_90`` und
            ``_270``. ``"all"`` (allein) ist dieselbe Liste. Bis 1.6.5 enthielt die Standardliste nur die ersten
            sieben Namen (ohne Joe, Galambos, Tawn); deren Zeilen sind unverändert. Rotationen gibt es nicht für
            die radialsymmetrischen Gauß-, t- und Frank-Copulas; andere Namen sind ein Fehler, ebenso eine
            konstante Reihe.
            Seit 1.6.4 nicht leer.
        criterion: Sortierung der Tabelle (seit 1.6.6): ``"aic"`` (Standard, wie bisher) oder ``"bic"``. Die Spalten
            ``aic`` und ``bic`` stehen immer beide in der Tabelle.

    Returns:
        DataFrame mit einer Zeile je Familie, aufsteigend nach ``criterion`` sortiert (erste Zeile = beste Familie;
        Gleichstand: die Reihenfolge von ``families``): ``family``, ``par1`` (Korrelation bei Gauß/t, sonst θ bzw. δ
        bei Galambos), ``par2`` (Freiheitsgrade der t-Copula, höchstens 500; ψ bei ``tawn1``/``tawn2``; sonst
        ``NA``), ``loglik``, ``aic``, ``bic``, ``lambda_lower``, ``lambda_upper`` (implizite
        Tail-Koeffizienten der Copula, Anteile 0 bis 1; für die um 90/270 Grad rotierten Familien 0). Attribute
        ``tau`` (Kendalls Tau) und ``n`` (Anzahl Paare).

    Details:
        Die t-Copula wird über die Profil-Likelihood in den Freiheitsgraden ν geschätzt, weil die Likelihood in ν
        sehr flach ist: für jedes ν eines Rasters (ν = 2 + 2^k, k = -4, …, 12, und ν = ∞, der Grenzfall
        Gauß-Copula) das Maximum in der Korrelation, danach eine eindimensionale Suche um den besten Rasterpunkt.
        Liegt das Maximum bei ν > 500 (auch ν = ∞), steht in ``par2`` 500; seit 1.6.6 gelten ``loglik``, ``aic`` und
        ``bic`` dann für die gezeigten Parameter (ρ, 500) (bis 1.6.5 für das gefundene ν).
        Die Gauß-Copula wird seit 1.6.5 wie die t-Copula über atanh ρ geschätzt (ohne die frühere Schranke |ρ| ≤ 0.995).
        Die Log-Dichte der Frank-Copula rechnet seit 1.6.5 ohne Auslöschung (bis 1.6.4 blieb die Schätzung bei starker
        positiver Abhängigkeit bei θ ≈ 37 stehen). Liegt der Parameter von Clayton, Gumbel oder Frank am Rand starker
        Abhängigkeit des Suchbereichs (θ bis 60 bzw. ±60), gibt die Funktion einen Hinweis; Schätzung, Log-Likelihood und
        AIC dieser Familie sind dann unzuverlässig. Andere Programme begrenzen die Parameter früher (VineCopula: Clayton
        28, Gumbel 17, Frank ±35, Joe 30), weil ihre Formeln darüber überlaufen; SimLev rechnet Dichten und
        h-Funktionen im
        Logarithmus und bleibt bis 60 stabil. Bei so starker Abhängigkeit sind die Reihen fast gleich (Clayton θ = 28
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
        ``tawn1``/``tawn2`` entsprechen den Tawn-Typen 1/2 des R-Pakets VineCopula (Zuordnung nicht am Paket
        geprüft); rvinecopulib und pyvinecopulib schätzen eine Tawn-Copula mit drei Parametern.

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
    # Liste nach dem Vorzeichen von tau (wie None); criterion sortiert die Tabelle
    crit = _cop_criterion(criterion, "copula_fit")
    if families is not None:
        families = _as_names(families)
    alle = families is not None and list(families) == ["all"]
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
    # Startwert rho0 entfällt (t-Copula per Profil-Likelihood, _cop_fit_t)
    rows = []
    for fam in families:
        base = fam.split("_", 1)[0]
        if base in _COP_NEU:                  # seit 1.6.6 im Kern (core/slc_cop.cpp)
            r = _cop_fit_core(fam, u, v)
            par = [float(r[0]), float(r[1]) if base in ("tawn1", "tawn2") else _NAN]
            nll, k = float(r[2]), float(r[3])
            if r[6] != 0:
                message(chk_msg("c.cop_rand", "copula_fit", fam, _fmt.format(par[0], digits=6)))
            rows.append({"family": fam, "par1": par[0], "par2": par[1], "loglik": -nll,
                         "aic": 2 * k + 2 * nll, "bic": math.log(n) * k + 2 * nll,
                         "lambda_lower": float(r[8]), "lambda_upper": float(r[9])})
            continue

        def f(p, fam=fam):
            return -_cop_ll(fam, p, u, v)
        edge = False
        if base == "gaussian":                # seit 1.6.5 über atanh rho in [-20, 20]
            o = _stats().optimize(lambda th: f([math.tanh(th)]), (-20, 20), tol=1e-10)
            mn, ob = float(o["minimum"]), float(o["objective"])
            par, nll, k = [math.tanh(mn), _NAN], ob, 1
            edge = 1 - abs(par[0]) <= 1e-12     # seit 1.6.5: |rho| bis auf 1e-12 an 1
        elif base == "t":                     # Profil-Likelihood in nu
            o = _cop_fit_t(u, v)
            par, nll, k = [math.tanh(o[0]), min(o[1], 500)], o[2], 2
            if o[1] > 500:                    # seit 1.6.6: Zeile an (rho, 500) neu bewertet
                nll = f([par[0], 500.0])
            edge = 1 - abs(par[0]) <= 1e-12
        elif base == "clayton":
            mn, ob = _optimize(lambda lt: f([_libm.exp(lt)]), math.log(1e-4), math.log(60))
            par, nll, k = [_libm.exp(mn), _NAN], ob, 1
            edge = mn > math.log(60) - 1e-3 * (math.log(60) - math.log(1e-4))
        elif base == "gumbel":
            mn, ob = _optimize(lambda lt: f([1 + _libm.exp(lt)]), math.log(1e-5), math.log(60))
            par, nll, k = [1 + _libm.exp(mn), _NAN], ob, 1
            edge = mn > math.log(60) - 1e-3 * (math.log(60) - math.log(1e-5))
        else:
            mn, ob = _optimize(lambda th: f([th]), -60, 60)
            par, nll, k = [mn, _NAN], ob, 1
            edge = abs(mn) > 60 - 1e-3 * 120
        if edge:                              # seit 1.6.5: Parameter am Suchrand
            message(chk_msg("c.cop_rand", "copula_fit", fam, _fmt.format(par[0], digits=6)))
        lam = _cop_lambda(fam, par)
        rows.append({"family": fam, "par1": par[0], "par2": par[1], "loglik": -nll,
                     "aic": 2 * k + 2 * nll, "bic": math.log(n) * k + 2 * nll,
                     "lambda_lower": float(lam.iloc[0]), "lambda_upper": float(lam.iloc[1])})
    out = pd.DataFrame(rows, columns=["family", "par1", "par2", "loglik", "aic", "bic", "lambda_lower", "lambda_upper"])
    o = np.argsort(out[crit].to_numpy(), kind="stable")
    out = out.iloc[o].reset_index(drop=True)
    out.attrs["tau"] = tau
    out.attrs["n"] = n
    return out


def tail_dependence(x, y, *, q=(0.01, 0.025, 0.05, 0.10, 0.20)):
    """Empirische Tail-Abhängigkeit und Exceedance-Korrelationen.

    Misst für zwei Reihen (z. B. Periodenrenditen), wie oft extreme Werte gemeinsam auftreten, ohne ein
    Copula-Modell anzunehmen: λ_L(q) = #{R_i ≤ q (n + 1), S_i ≤ q (n + 1)} / (n q) und λ_U(q) = #{n + 1 - R_i ≤
    q (n + 1), n + 1 - S_i ≤ q (n + 1)} / (n q) mit den Rängen R_i, S_i (Mittel bei Bindungen; seit 1.6.5 beide
    Ränder spiegelbildlich, bis 1.6.4 oben u_i > 1 - q mit u_i = R_i / (n + 1)). Unter Unabhängigkeit ist λ(q) ≈ q, bei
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
    qa = qa.astype(np.float64)
    x, y = _finite_pairs(x, y)
    n = x.size
    if n < 2:
        chk_stop("c.m_tail_dependence_2")
    u = _rank_avg(x)                                          # seit 1.6.5 Ränge
    v = _rank_avg(y)
    rows = []
    for p in qa.tolist():
        r = _tail_dep_core(x, y, u, v, n, p)
        rows.append({"q": p, "lower": r[0], "upper": r[1], "exceed_lower": r[2], "exceed_upper": r[3],
                     "n_lower": r[4], "n_upper": r[5]})
    return pd.DataFrame(rows, columns=["q", "lower", "upper", "exceed_lower", "exceed_upper", "n_lower", "n_upper"])


def _tail_dep_core(x, y, u, v, n, p):
    """Kern von ``tail_dependence`` für ein p auf endlichen Paaren (seit 1.6.4; R ``.tail_dep_core``): je Reihe
    ein Quantilaufruf für p und 1 - p (dieselben Ordnungsstatistiken; die Quantile gehen nur in Vergleiche ein).
    Ergebnis (lower, upper, exceed_lower, exceed_upper, n_lower, n_upper)."""
    def ec(s):
        if s.sum() >= 8 and r_sd(x[s]) > 0 and r_sd(y[s]) > 0:
            return _cor1(x[s], y[s])
        return _NAN
    # seit 1.6.5: u, v Ränge, beide Ränder spiegelbildlich (R .tail_dep_core)
    cq = p * (n + 1) + 1e-7
    lo = (u <= cq) & (v <= cq)
    hi = ((n + 1 - u) <= cq) & ((n + 1 - v) <= cq)
    qx = np.atleast_1d(np.asarray(_quantile(x, [p, 1 - p]), dtype=np.float64))
    qy = np.atleast_1d(np.asarray(_quantile(y, [p, 1 - p]), dtype=np.float64))
    el = (x <= float(qx[0])) & (y <= float(qy[0]))
    eh = (x >= float(qx[1])) & (y >= float(qy[1]))
    nl = int(lo.sum())
    nh = int(hi.sum())
    return nl / (n * p), nh / (n * p), ec(el), ec(eh), nl, nh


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

    def fast(x, y):
        x, y = _finite_pairs(x, y)
        n = x.size
        if n < 2:
            chk_stop("c.m_tail_dependence_2")
        r = _tail_dep_core(x, y, _rank_avg(x), _rank_avg(y), n, p)
        return float(r[0]), float(r[1]), float(r[2])
    return fast


# ═════════════════════════════════════════════════════════════════════════════
# DCC
# ═════════════════════════════════════════════════════════════════════════════

def dependence_dcc(R):
    """DCC(1,1)-Modell (Engle 2002).

    Schätzt zeitvariable Korrelationen zwischen mehreren Renditereihen. Zweistufige Schätzung: univariate
    GARCH(1,1) mit Konstante je Reihe (wie im Bootstrap: Maximum Likelihood unter Normalverteilung mit der
    C-Bibliothek von SimLev, notfalls Momentschätzer), danach die Korrelationsdynamik der standardisierten
    Residuen z_t: Q_t = (1 - a - b) Q̄ + a z_(t-1) z_(t-1)' + b Q_(t-1) mit Q_1 = Q̄ (Stichproben-Korrelation der
    z_t) und a, b > 0, a + b < 0.999, per Quasi-Maximum-Likelihood (BFGS mit analytischem Gradienten, ganz in der
    C-Bibliothek von SimLev). Die bedingte Korrelation ist R_t = diag(Q_t)^(-1/2) Q_t diag(Q_t)^(-1/2). Die Schätzung
    ist deterministisch: Den früheren zufälligen Rückfall der GARCH-Stufe (gosolnp mit Startwert aus der Uhrzeit)
    gibt es nicht mehr; die GARCH-Stufe meldet ``method = "ml"`` statt ``"rugarch"``/``"optim"`` (seit 1.0.0).

    Args:
        R: Numerische Renditematrix oder DataFrame (Zeilen = Zeit, Spalten = Reihen; mindestens zwei Spalten und
            100 Zeilen, keine fehlenden Werte). Die Einheit ist frei (z. B. Log-Renditen als Anteil); die
            Korrelationen hängen nicht davon ab. Spaltennamen werden übernommen (sonst ``V1``, ``V2``, ...).
            Konstante oder (nahezu) perfekt korrelierte Reihen (singuläre Korrelationsmatrix der standardisierten
            Residuen, kleinster Eigenwert unter 1e-8) sind ein Fehler. Grenze der Einheit: eine Reihe mit Varianz unter
            1e-16 (Streuung unter 1e-8, z. B. Renditen mal 1e-8) gilt als konstant; die geschätzten DCC-Parameter
            hängen in den letzten Stellen (etwa ab der 7.) von der Einheit ab.
            Seit 1.6.4 geprüft: nur Zahlen, alle endlich.

    Returns:
        Liste mit ``a``, ``b`` (DCC-Parameter), ``loglik`` (Korrelationsteil der Quasi-Log-Likelihood),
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
    fg = _boot()._fit_garch11
    g = [fg(Rm[:, j], quiet=True) for j in range(Rm.shape[1])]
    Z = np.column_stack([np.asarray(gi["z"], dtype=np.float64) for gi in g])
    flat = [nm[j] for j in range(Z.shape[1]) if r_sd(Z[:, j]) == 0]
    if flat:
        raise ValueError(chk_msg("c.m_dependence_dcc_2", ", ".join("'%s'" % f for f in flat)))
    Qb = _cormat(Z)
    ev = np.asarray(_sl().eigen_sym(Qb, only_values=True)["values"], dtype=np.float64)
    if _rmin(ev) < 1e-8:
        C0 = Qb.copy()
        np.fill_diagonal(C0, 0.0)
        ab = np.abs(C0)
        mx = np.max(ab)
        hits = np.argwhere((ab == mx).T)        # spaltenweise wie which(arr.ind = TRUE)
        j0, i0 = int(hits[0][0]), int(hits[0][1])
        chk_stop("c.m_dependence_dcc_4", nm[i0], nm[j0], _sprintf("%.6f", float(Qb[i0, j0])))

    # Stufe 2 ganz in C (wie .sl_dcc_fit in R): deterministisch
    o = _sl().dcc_fit(Z, Qb)
    a, b, oval = float(o["a"]), float(o["b"]), float(o["nll"])
    fl = _sl().dcc_filter(Z, a, b, Qb, True)
    if not fl["ok"]:
        chk_stop("c.m_dependence_dcc_3")
    pn = ["%s ~ %s" % (nm[i], nm[j]) for i, j in _combn2(len(nm))]
    C = pd.DataFrame(fl["R"], columns=pn)
    garch = pd.DataFrame({"series": nm, "alpha": [float(gi["alpha"]) for gi in g],
                          "beta": [float(gi["beta"]) for gi in g], "method": [str(gi["method"]) for gi in g]})
    return {"a": a, "b": b, "loglik": -oval, "correlation": C, "pairs": pn, "garch": garch, "z": Z, "Qbar": Qb}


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
        qs = np.asarray(_quantile(cv, _seq_len_out(0.0, 1.0, int(n_regimes) + 1), na_rm=True), dtype=np.float64)
        inner = qs[1:-1]
        u = np.unique(cv[np.isfinite(cv)])
        if u.size < 2 or not inner.size:
            br = []
        else:
            u1 = u[1:]
            b = []
            for q in inner.tolist():
                w = np.nonzero(u1 >= q)[0]
                b.append(float(u1[w[0]]) if w.size else _NAN)
            vals = [inner[i] if inner[i] > u[0] else b[i] for i in range(inner.size)]
            seen = []
            br = []
            for i, bi in enumerate(b):
                key = "NA" if math.isnan(bi) else bi
                if key in seen:
                    continue
                seen.append(key)
                br.append(float(vals[i]))
        breaks = np.array([-math.inf] + list(br) + [math.inf], dtype=np.float64)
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
    br_s = np.sort(breaks)
    code = _bincode(cv, br_s, right=False)
    return code, lab, breaks


def _dep_reg_cor(X, reg, nlev, pairs, rank=False):
    """Korrelationen je Regime für alle Paare -> Matrix Paare x Regime."""
    out = np.full((len(pairs), nlev), _NAN)
    for li in range(nlev):
        s = np.nonzero(reg == li + 1)[0]
        if s.size < 10:
            continue
        Y = X[s, :]
        if rank:
            Y = np.column_stack([_rank_avg(Y[:, j]) for j in range(Y.shape[1])])
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            C = _cormat(Y)
        out[:, li] = [C[i, j] for i, j in pairs]
    return out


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
        copulas: Logisch: Copula-Fits mit ``copula_fit()`` je Paar (und je Regime ab 40 Perioden).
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
            liefern dann verschiedene Ergebnisse. ``set.seed()`` wirkt nicht.

    Returns:
        Objekt der Klasse ``SimLevDependence``, eine Liste mit

        - returns: DataFrame mit ``date`` (Periodenende), den Log-Renditen der Anlagen (Anteile je Periode) und
          den verzögerten Zustandsvariablen.
        - correlation: Liste der Matrizen ``pearson``, ``spearman``, ``kendall``.
        - pairs: DataFrame je Paar: ``pair``, ``pearson``, ``spearman``, ``kendall``, je Wert von ``quantiles``
          ``lambda_lower_``q und ``lambda_upper_``q (z. B. ``lambda_lower_0.05``); mit ``copulas = True``
          zusätzlich ``copula`` (beste Familie nach AIC), ``copula_lambda_lower``, ``copula_lambda_upper``,
          ``t_rho``, ``t_nu`` (Parameter der t-Copula).
        - tail: Ergebnis von ``tail_dependence()`` je Paar (Spalte ``pair``) und Quantil.
        - copulas: Benannte Liste der ``copula_fit()``-Tabellen je Paar oder ``None``.
        - rolling: DataFrame mit ``date`` und der rollierenden Korrelation je Paar (``None``, wenn die Historie
          nicht länger als ``window`` ist).
        - dcc: Ergebnis von ``dependence_dcc()`` oder ``None``.
        - conditional: Liste je Zustandsvariable: DataFrame je Paar und Regime mit ``n``, ``vol_1``, ``vol_2``
          (annualisierte Volatilität der Log-Renditen als Anteil), ``pearson``, ``spearman``, ``kendall``,
          ``lambda_lower``, ``lambda_upper``, ``exceed_lower`` (bei ``tail_q``), ``t_rho``, ``t_nu``, ``copula``,
          ``copula_lambda_lower`` und mit Bootstrap ``pearson_lo``, ``pearson_hi`` (90-%-Intervall).
        - regimes: Liste je Zustandsvariable: ``regime``, ``n``, ``mean_state`` (mittlerer Zustand im Regime).
        - differences: DataFrame (oder ``None``): oberstes minus unterstes Regime je Paar und Zustandsvariable,
          ``diff_pearson``, ``diff_spearman`` mit 95-%-Bootstrap-Intervall (``lo_``, ``hi_``) und zweiseitigem
          p-Wert (``p_``).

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
    frequency = _match_arg(frequency, ("week", "day", "month"))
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
    rd = _dep_returns(data, assets, conditions, frequency)
    X = rd[assets].to_numpy(dtype=np.float64)
    n = X.shape[0]
    if n < 30:
        raise ValueError(chk_msg("m.dependence_analysis_3", n))
    dd = _days(rd["date"].to_numpy())
    ppy = (n - 1) / ((dd[n - 1] - dd[0]) / 365.25)
    if window is None:
        window = max(10, float(_fmt.r_round(ppy)))
    quantiles = np.atleast_1d(np.asarray(quantiles, dtype=np.float64))
    pear = _cormat(X)
    spear = _cormat(X, "spearman")
    kend = np.asarray(_kendall(X), dtype=np.float64)
    cors = {"pearson": pd.DataFrame(pear, index=assets, columns=assets),
            "spearman": pd.DataFrame(spear, index=assets, columns=assets),
            "kendall": pd.DataFrame(kend, index=assets, columns=assets)}
    pidx = _combn2(len(assets))
    pn = ["%s ~ %s" % (assets[i], assets[j]) for i, j in pidx]
    tails = []
    for k, (i, j) in enumerate(pidx):
        td = tail_dependence(X[:, i], X[:, j], q=quantiles)
        td.insert(0, "pair", pn[k])
        tails.append(td)
    cops = None
    if copulas:
        cops = {pn[k]: copula_fit(X[:, i], X[:, j]) for k, (i, j) in enumerate(pidx)}
    ptab = pd.DataFrame({"pair": pn, "pearson": [pear[i, j] for i, j in pidx],
                         "spearman": [spear[i, j] for i, j in pidx], "kendall": [kend[i, j] for i, j in pidx]})
    for q in quantiles.tolist():
        qn = _sprintf("%g", q)
        ptab["lambda_lower_" + qn] = [float(t["lower"].to_numpy()[t["q"].to_numpy() == q][0]) for t in tails]
        ptab["lambda_upper_" + qn] = [float(t["upper"].to_numpy()[t["q"].to_numpy() == q][0]) for t in tails]
    if cops is not None:
        cl = list(cops.values())
        ptab["copula"] = [c["family"].iloc[0] for c in cl]
        ptab["copula_lambda_lower"] = [float(c["lambda_lower"].iloc[0]) for c in cl]
        ptab["copula_lambda_upper"] = [float(c["lambda_upper"].iloc[0]) for c in cl]
        tf = [c[c["family"] == "t"] for c in cl]
        ptab["t_rho"] = [float(t["par1"].iloc[0]) for t in tf]
        ptab["t_nu"] = [float(t["par2"].iloc[0]) for t in tf]
    roll = None
    if n > window:
        roll = pd.DataFrame({"date": rd["date"].to_numpy()})
        w = int(window)
        for k, (i, j) in enumerate(pidx):
            x = X[:, i]
            y = X[:, j]
            cv = _roll_cov(x, y, w)
            vx = _roll_var(x, w)
            vy = _roll_var(y, w)
            with np.errstate(invalid="ignore"):
                roll[pn[k]] = cv / np.sqrt(np.maximum(vx * vy, 1e-300))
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
            # seit 1.6.5: Anlage ohne Schwankung -> klare Meldung (R dependence_analysis)
            flat = [assets[j] for j in range(len(assets)) if not (r_sd(X[:, j]) > 0)]
            if flat:
                chk_stop("c.dep_konstant", fn, ", ".join("'%s'" % a for a in flat))
            bl = []
            for i, j in pidx:
                x = _scale1(X[:, i])
                y = _scale1(X[:, j])
                bl.append(float(_boot()._pw_block(x * y)["stationary"]))
            block = _rmin(_rmax(2, _rmax(bl)), n / 10)
        cond, diffs, regimes = {}, [], {}
        for cn in conditions:
            cv = rd[cn].to_numpy(dtype=np.float64)
            keep = np.nonzero(np.isfinite(cv))[0]
            if keep.size < 30:
                warnings.warn(chk_msg("c.m_dependence_analysis", cn))
                continue
            bcn = None
            if breaks is not None:
                bcn = breaks.get(cn) if isinstance(breaks, Mapping) else None
            code, lv, _br = _dep_regimes(cv[keep], bcn, n_regimes)
            Xk = X[keep, :]
            cvk = cv[keep]
            nlv = len(lv)
            ms = []
            for li in range(nlv):
                sel = code == li + 1
                vals = cvk[sel]
                if (code == 0).any():
                    vals = np.concatenate([vals, np.full(int((code == 0).sum()), _NAN)])
                ms.append(r_mean(vals))
            regimes[cn] = pd.DataFrame({"regime": lv, "n": [int((code == li + 1).sum()) for li in range(nlv)],
                                        "mean_state": ms}, index=lv)
            rows = []
            for k, (i, j) in enumerate(pidx):
                for li, l in enumerate(lv):
                    s = np.nonzero(code == li + 1)[0]
                    x = Xk[s, i]
                    y = Xk[s, j]
                    td = td_fun(x, y) if s.size >= 20 else None   # seit 1.6.4 ohne DataFrame
                    kt = _kendall(x, y) if s.size >= 2 else _NAN
                    fams = (["t", "gaussian", "clayton_90", "clayton_270"] if s.size >= 2 and kt < 0
                            else ["t", "gaussian", "clayton", "gumbel"])
                    tc = None
                    if copulas and s.size >= 40:
                        try:
                            tc = copula_fit(x, y, families=fams)
                        except Exception:  # noqa: BLE001 - tryCatch(error = NULL)
                            tc = None
                    tt = tc[tc["family"] == "t"] if tc is not None else None
                    rows.append({
                        "pair": pn[k], "regime": l, "n": int(s.size),
                        "vol_1": r_sd(x) * math.sqrt(ppy), "vol_2": r_sd(y) * math.sqrt(ppy),
                        "pearson": _cor1(x, y) if s.size >= 10 else _NAN,
                        "spearman": _cor1(x, y, "spearman") if s.size >= 10 else _NAN,
                        "kendall": _kendall(x, y) if s.size >= 10 else _NAN,
                        "lambda_lower": td[0] if td is not None else _NAN,
                        "lambda_upper": td[1] if td is not None else _NAN,
                        "exceed_lower": td[2] if td is not None else _NAN,
                        "t_rho": float(tt["par1"].iloc[0]) if tt is not None and len(tt) else _NAN,
                        "t_nu": float(tt["par2"].iloc[0]) if tt is not None and len(tt) else _NAN,
                        "copula": tc["family"].iloc[0] if tc is not None else None,
                        "copula_lambda_lower": float(tc["lambda_lower"].iloc[0]) if tc is not None else _NAN})
            ct = pd.DataFrame(rows)
            if B > 0 and nlv >= 2:
                nk = Xk.shape[0]
                # seed=None -> einmal k aus G (beim ersten Bootstrap), dann je Zustand wie seed=k
                if seed is None:
                    seed = _sl().next_seed()
                S = _sl().main_stream(seed, "dependence_analysis")
                boot = []
                for _b in range(int(B)):
                    idx = np.asarray(_boot_idx_stationary(nk, nk, block, S), dtype=np.int64) - 1
                    Xb = Xk[idx, :]
                    rb = code[idx]
                    boot.append((_dep_reg_cor(Xb, rb, nlv, pidx), _dep_reg_cor(Xb, rb, nlv, pidx, rank=True)))
                bp = np.stack([b[0] for b in boot], axis=2)
                bs = np.stack([b[1] for b in boot], axis=2)
                hi_ = np.full(len(ct), _NAN)
                lo_ = np.full(len(ct), _NAN)
                for r in range(len(ct)):
                    i = pn.index(ct["pair"].iloc[r])
                    j = lv.index(ct["regime"].iloc[r])
                    qv = np.asarray(_quantile(bp[i, j, :], [0.05, 0.95], na_rm=True), dtype=np.float64)
                    lo_[r] = qv[0]
                    hi_[r] = qv[1]
                ct["pearson_hi"] = hi_
                ct["pearson_lo"] = lo_
                dl = []
                last = lv[-1]
                first = lv[0]
                for i in range(len(pn)):
                    m_p = ct["pair"].to_numpy() == pn[i]
                    est_p = _sub1(ct["pearson"].to_numpy()[m_p & (ct["regime"].to_numpy() == last)]) - \
                        _sub1(ct["pearson"].to_numpy()[m_p & (ct["regime"].to_numpy() == first)])
                    est_s = _sub1(ct["spearman"].to_numpy()[m_p & (ct["regime"].to_numpy() == last)]) - \
                        _sub1(ct["spearman"].to_numpy()[m_p & (ct["regime"].to_numpy() == first)])
                    dp = bp[i, nlv - 1, :] - bp[i, 0, :]
                    ds = bs[i, nlv - 1, :] - bs[i, 0, :]
                    dl.append({"pair": pn[i], "condition": cn, "from": first, "to": last,
                               "diff_pearson": est_p, "lo_pearson": _q1(dp, 0.025, na_rm=True),
                               "hi_pearson": _q1(dp, 0.975, na_rm=True), "p_pearson": _pval(dp),
                               "diff_spearman": est_s, "lo_spearman": _q1(ds, 0.025, na_rm=True),
                               "hi_spearman": _q1(ds, 0.975, na_rm=True), "p_spearman": _pval(ds)})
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


def _sub1(a):
    """R-Arithmetik mit möglicherweise leerem Vektor: leer -> NaN-Marker."""
    a = np.asarray(a, dtype=np.float64)
    return float(a[0]) if a.size else _NAN


def _pval(dd):
    dd = np.asarray(dd, dtype=np.float64)
    dd = dd[np.isfinite(dd)]
    if dd.size == 0:
        return _RNAN
    a = r_mean((dd <= 0).astype(np.float64))
    b = r_mean((dd >= 0).astype(np.float64))
    return min(1.0, 2 * min(a, b))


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
# Grafiken (SVG wie julia/src/dependence.jl; Bausteine `_grid_*` in svg.py)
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
    from .svg import _jl_log10
    type = _match_arg(type, ("overview", "rolling", "tail", "conditional", "scatter"), "type")  # noqa: A001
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
    return _sl().lsfit(X, y)


def quantile_regression(y, *, X=None, tau=0.5, intercept=True, tol=1e-10, maxit=2000):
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
            Konstante, d. h. das empirische τ-Quantil von ``y``. Zeilen mit nicht endlichen Werten in ``y`` oder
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
    sc = _rmax(r_sd(y), 1e-12)
    g, opt = _core.quantile_reg_core(y, Z, tau, beta, sc, tol, int(maxit))
    if not opt:
        warnings.warn(chk_msg("c.m_quantile_regression_7"))
    return pd.Series(_qr_unscale(np.asarray(g, dtype=np.float64), sx, intercept), index=nm)


def _qr_scale(X, intercept):
    """``.qr_scale`` (seit 1.6.5): (Z, m, s) mit Z = (X - m) / s je Spalte außer der Konstanten."""
    X = np.asarray(X, dtype=np.float64)
    p = X.shape[1]
    m = np.zeros(p)
    s = np.ones(p)
    Z = X.copy()
    for j in range(p):
        if intercept and j == 0:
            continue
        v = X[:, j]
        if intercept:
            m[j] = r_mean(v)
        sj = r_sd(v)
        s[j] = sj if (math.isfinite(sj) and sj > 0) else float(np.max(np.abs(v)))
        Z[:, j] = (v - m[j]) / s[j]
    return Z, m, s


def _qr_unscale(g, sx, intercept):
    """``.qr_unscale``: Steigung g_j / s_j, Konstante g_0 - sum(g_j m_j / s_j)."""
    b = np.asarray(g, dtype=np.float64) / sx[2]
    if intercept and b.size > 1:
        b[0] = g[0] - r_sum(b[1:] * sx[1][1:])
    return b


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
    return np.asarray(_sl().lsfit(X1, y)["coefficients"], dtype=np.float64)


def tail_regression(data, asset, drivers, *, quantiles=(0.05, 0.25, 0.5, 0.75, 0.95),
                    frequency=("week", "day", "month"), B=199, block=None, seed=None):
    """Renditequantile in Abhängigkeit von Drittvariablen (Quantilsregression).

    Schätzt für mehrere Quantile, wie sich die Verteilung der Periodenrendite einer Anlage mit dem (verzögerten)
    Zustand von Drittvariablen verschiebt (lineare Quantilsregression mit ``quantile_regression()``, zum Vergleich
    OLS für den Mittelwert). Ein negativer Koeffizient der Inflation im 5-%-Quantil heißt z. B.: Bei höherer
    Inflation fallen die schlechten Perioden schlechter aus, auch wenn sich der Median kaum bewegt. Standardfehler
    per stationärem Block-Bootstrap der Perioden.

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
            liefern dann verschiedene Ergebnisse. ``set.seed()`` wirkt nicht.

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
    frequency = _match_arg(frequency, ("week", "day", "month"))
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
    # seit 1.6.5: Bootstrap auf denselben zentrierten/skalierten Treibern (R tail_regression)
    sx = _qr_scale(X1, True)
    Z1 = sx[0]
    g0 = est.copy()
    if est.shape[0] > 1:
        for k in range(est.shape[1]):
            g0[1:, k] = est[1:, k] * sx[2][1:]
            g0[0, k] = est[0, k] + r_sum(est[1:, k] * sx[1][1:])
    terms = ["(Intercept)"] + drivers
    nq = quantiles.size
    se = np.full((p, nq), _NAN)
    lo = se.copy()
    hi = se.copy()
    n_failed = 0
    if B > 0:
        if block is None:
            block = _rmin(_rmax(2, float(_boot()._pw_block(np.abs(y - r_mean(y)))["stationary"])), n / 10)

        S = _sl().main_stream(seed, "tail_regression")                     # Hauptstrom
        bs = []
        for _b in range(int(B)):
            idx = np.asarray(_boot_idx_stationary(n, n, block, S), dtype=np.int64) - 1
            yb = y[idx]
            Xb = Z1[idx, :]
            try:
                cols = []
                for k in range(nq):
                    bk, _o = _core.quantile_reg_core(yb, Xb, quantiles[k], g0[:, k], _rmax(r_sd(yb), 1e-12), 1e-10, 2000)
                    cols.append(_qr_unscale(np.asarray(bk, dtype=np.float64), sx, True))
                bs.append(np.column_stack(cols))
            except _core.QuantileRegError:
                bs.append(np.full((p, nq), _NAN))
        n_failed = int(sum(bool(np.isnan(a).any()) for a in bs))
        if n_failed == B:
            warnings.warn(chk_msg("m.qfit", B))
        elif n_failed > 0:
            warnings.warn(chk_msg("m.qfit_2", n_failed, B, B - n_failed))
        A = np.stack(bs, axis=2)
        for i in range(p):
            for j in range(nq):
                v = A[i, j, :]
                se[i, j] = r_sd(v, na_rm=True)
                lo[i, j] = _q1(v, 0.05, na_rm=True)
                hi[i, j] = _q1(v, 0.95, na_rm=True)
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
        lines.append(_fmt.print_data_frame(y, row_names=False))
        return "\n".join(lines)


def _matvec(M, b):
    """``drop(M %m% b)`` (slc-Matrixprodukt)."""
    return np.asarray(_sl().matmul(np.asarray(M, dtype=np.float64), np.asarray(b, dtype=np.float64).reshape(-1, 1)),
                      dtype=np.float64).ravel()


def tail_covar(data, system, assets, *, state=None, q=0.05, frequency=("week", "day", "month")):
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

    Returns:
        Objekt der Klasse ``SimLevCoVaR`` mit

        - summary: DataFrame je Anlage: ``asset``, ``beta`` (Steigung der Systemrendite auf die Anlagerendite im
          q-Quantil, ohne Einheit), ``var``, ``covar``, ``delta_covar`` (Mittel über die Zeit) und
          ``delta_covar_min`` (kleinster Wert), alle außer ``beta`` in Prozent je Periode (Renditen mit
          Vorzeichen, Verluste negativ).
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
    frequency = _match_arg(frequency, ("week", "day", "month"))
    fn = "tail_covar"                                          # seit 1.6.4 vor der Rechnung
    system = chk_name1(system, fn, "system")
    if system == "date":
        chk_stop("e4.date", fn, "system")
    assets = _e4_names(assets, fn, "assets")
    state = _e4_names(state, fn, "state", null_ok=True)
    _e4_disjoint([system] + assets, state, fn, "system/assets", "state")
    _e4_data(data, list(dict.fromkeys([system] + assets + (state or []))), fn)
    q = chk_num1(q, fn, "q", lo=0, hi=1, lo_open=True, hi_open=True)
    cols = list(dict.fromkeys([system] + assets))
    rd = _dep_returns(data, cols, state, frequency)
    ok = _complete_rows(*[rd[c].to_numpy() for c in rd.columns])
    rd = rd.loc[ok].reset_index(drop=True)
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
        warnings.warn(chk_msg("c.covar_rand", fn, nr, chk_fmt(q)), UserWarning, stacklevel=2)
    for a in assets:
        xi = 100 * rd[a].to_numpy(dtype=np.float64)
        bq = quantile_regression(xi, X=Mdf, tau=q).to_numpy()
        bm = quantile_regression(xi, X=Mdf, tau=0.5).to_numpy()
        Mi = np.ones((nr, 1)) if M is None else np.column_stack([np.ones(nr), M])
        var_q = _matvec(Mi, bq)
        var_m = _matvec(Mi, bm)
        Xs = pd.DataFrame({"xi": xi}) if M is None else pd.concat([pd.DataFrame({"xi": xi}), Mdf], axis=1)
        bs = quantile_regression(ys, X=Xs, tau=q).to_numpy()
        covar = bs[0] + bs[1] * var_q + (_matvec(M, bs[2:]) if M is not None else 0)
        dcv = bs[1] * (var_q - var_m)
        summ.append({"asset": a, "beta": float(bs[1]), "var": r_mean(var_q), "covar": r_mean(covar),
                     "delta_covar": r_mean(dcv), "delta_covar_min": _rmin(dcv)})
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
    return out


# ═════════════════════════════════════════════════════════════════════════════
# Bootstrap-Validierung und Stress-Regime
# ═════════════════════════════════════════════════════════════════════════════

def _rowsum_blocks(L, agg, k):
    """``rowsum(L[1:(k*agg), ], rep(1:k, each = agg))`` (double-Akkumulation)."""
    L = np.asarray(L, dtype=np.float64)[: k * agg, :]
    out = np.zeros((k, L.shape[1]))
    for r in range(agg):
        out = out + L[r::agg, :][:k, :]
    return out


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
        max_paths: Höchstens so viele Pfade auswerten (die ersten ``max_paths`` Pfade; Standard 200).
            Seit 1.6.4 eine ganze Zahl ≥ 1 oder Inf (alle Pfade).

    Returns:
        DataFrame mit einer Zeile je Indexpaar und Kennzahl: ``pair``, ``metric`` (``"kendall"``, ``"pearson"``,
        ``"lambda_lower"``, ``"lambda_upper"``, ``"exceed_lower"``), ``historical`` (Wert der Historie),
        ``median``, ``p05``, ``p95`` (Median und 5-/95-%-Quantil über die Pfade) und ``percentile`` (Anteil der
        Pfade mit Wert <= Historie, 0 bis 1; Werte nahe 0 oder 1 zeigen, dass die Pfade die Kennzahl nicht
        wiedergeben).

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
    _boot()._boot_numcols(data, cfg, fn)                      # seit 1.6.5 wie bootstrap()
    ret = _boot()._extract_returns(data, cfg, who=fn)["ret"]
    hist = _libm.log(np.asarray(ret, dtype=np.float64))
    agg = int(agg)

    def aggr(L):
        k = L.shape[0] // agg
        if k < 20:
            chk_stop("c.m_aggr")
        return _rowsum_blocks(L, agg, k)

    td_fun = _tail_dep_fun(q)

    def stats_of(L):
        A = aggr(L)
        out = []
        for i, j in _combn2(A.shape[1]):
            x = A[:, i]
            y = A[:, j]
            td = td_fun(x, y)                                  # seit 1.6.4 ohne DataFrame
            out += [_kendall(x, y), _cor1(x, y), td[0], td[1], td[2]]
        return np.array(out, dtype=np.float64)
    h = stats_of(hist)
    paths = list(boot["paths"])
    if float(max_paths) != math.inf:                           # Inf = alle Pfade
        paths = paths[: int(max_paths)]
    cols = []
    for pth in paths:
        if isinstance(pth, pd.DataFrame):
            Pm = pth[idx_names].to_numpy(dtype=np.float64)
        else:
            Pm = np.asarray(pth, dtype=np.float64)
        lg = _libm.log(Pm)
        cols.append(stats_of(lg[1:, :] - lg[:-1, :]))
    P = np.column_stack(cols) if cols else np.zeros((h.size, 0))
    pr = ["%s ~ %s" % (idx_names[i], idx_names[j]) for i, j in _combn2(len(idx_names))]
    metrics = ["kendall", "pearson", "lambda_lower", "lambda_upper", "exceed_lower"]
    pct = []
    for i in range(h.size):
        cmp_ = P[i, :] <= h[i]
        valid = ~(np.isnan(P[i, :]) | np.isnan(h[i]))
        pct.append(r_mean(cmp_[valid].astype(np.float64)))
    return pd.DataFrame({"pair": [p for p in pr for _ in range(5)], "metric": metrics * len(pr), "historical": h,
                         "median": [_median(P[i, :], na_rm=True) for i in range(h.size)],
                         "p05": [_q1(P[i, :], 0.05, na_rm=True) for i in range(h.size)],
                         "p95": [_q1(P[i, :], 0.95, na_rm=True) for i in range(h.size)],
                         "percentile": pct})


def _eval_condition(expr, data, env=None):
    """Bedingung als Text über den Spalten von ``data`` auswerten.

    Wie ``eval(parse(text = expr), data, env)`` in R mit dem gemeinsamen
    Auswerter :mod:`simlev._r.rexpr` (R-Syntax, Vorrang und NA-Logik wie in R);
    freie Variablen aus ``env``. Eine Python-Funktion ``f`` wird als ``f(data)``
    aufgerufen.
    """
    if callable(expr):
        return expr(data)
    from ._r import rexpr as _rexpr
    df = data if isinstance(data, pd.DataFrame) else pd.DataFrame(data)
    return _rexpr.eval_r(expr, df, env={} if env is None else env, kurz=True)


@env_from_caller
def regime_subset(data, condition, *, min_run=1, env=None):
    """Zeilen eines Regimes für Stress-Bootstraps.

    Wählt die Zeilen aus, in denen ``condition`` gilt (z. B. hohe Inflation), und verwirft zu kurze Episoden. Mit
    Rendite-Eingabe (``bootstrap_config(input = "returns")``) lässt sich das Ergebnis direkt an ``bootstrap()``
    oder ``bootstrap_study()`` übergeben: Die Pfade bestehen dann nur aus Blöcken dieses Regimes (inklusive der
    mitgezogenen Zusatzreihen wie Zinsen). Die Episoden werden ohne Trennung aneinandergehängt; Bootstrap-Blöcke
    können daher über Episodengrenzen hinwegreichen.

    Args:
        data: DataFrame, eine Zeile je Beobachtung (für ``bootstrap()`` typischerweise Tage mit Brutto-Renditen
            wie 1.002 und Zusatzreihen). Eine Spalte ``date`` ist optional.
        condition: Logischer Vektor der Länge ``nrow(data)`` (NA = False) oder Ausdruck als Zeichenkette, der in
            ``data`` ausgewertet wird, z. B. ``"inflation >= 4"``.
            Seit 1.6.4 in allen Sprachen wie R as.logical gelesen (NA = FALSE); nicht lesbarer Text, Faktor, Datum, Liste oder Matrix sind ein Fehler; auch das Ergebnis des Ausdrucks.
            Seit 1.6.4 gelten Texte in R, Python und Julia gleich im gemeinsamen Umfang der Regeltexte von
            ``tactical_rules()`` (bis 1.6.3 in R jeder R-Ausdruck); ``condition`` kann auch eine Funktion von ``data``
            sein (Ergebnis wie oben).
        min_run: Mindestlänge einer Episode in Zeilen (ganze Zahl, Standard 1); kürzere zusammenhängende
            Abschnitte werden verworfen.
            Hinweis: ``min_run`` zählt Zeilen der Daten, bei Kalendertagsdaten also Kalendertage.
        env: Mapping für freie Variablen und Funktionen in ``condition`` (Voreinstellung: Namensraum des
            Aufrufers).

    Returns:
        Teilmenge von ``data`` (Zeilen der behaltenen Episoden in ursprünglicher Reihenfolge) mit Attribut
        ``episodes``: DataFrame mit ``start``, ``end`` (Zeilennummern in ``data``), ``length`` (Zeilen) und, falls
        ``data`` eine Spalte ``date`` hat, ``start_date``, ``end_date``. Fehler, wenn keine Episode die Bedingung
        erfüllt.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        d = pd.DataFrame({"r": 1 + rng.normal(0, 0.01, 100), "infl": [1] * 40 + [5] * 30 + [1] * 30})
        s = simlev.regime_subset(d, "infl >= 4", min_run=10)
        print(len(s))
    """
    fn = "regime_subset"                                       # seit 1.6.4
    chk_df(data, fn, "data")
    # seit 1.6.5: Textvektor auch mit fehlenden Werten (alle übrigen Elemente Text) wie in R
    cl = (condition.tolist() if hasattr(condition, "tolist") else list(condition)) \
        if isinstance(condition, (list, tuple, np.ndarray, pd.Series)) else []
    if cl and any(isinstance(v, str) for v in cl) and all(isinstance(v, str) or _e4_isna(v) for v in cl):
        if len(condition) != 1:
            chk_stop("e4.bedingung", fn)
        condition = chk_scalar(condition)
    min_run = _e4_count(min_run, fn, "min_run")
    if isinstance(condition, str) and not condition.strip():
        chk_stop("e4.bedingung", fn)                           # leerer Ausdruck: in R Ergebnis NULL
    if isinstance(condition, str) or callable(condition):
        cond = _eval_condition(condition, data, env)
    else:
        cond = condition
    if hasattr(cond, "values") and not isinstance(cond, (pd.Series, pd.Index, np.ndarray, dict)):
        cond = getattr(cond, "values")                          # RVector des Auswerters
    c = _e4_cond(cond, fn)
    if c.size != len(data):
        chk_stop("c.m_regime_subset")
    # rle (seit 1.6.4 vektorisiert; bis 1.6.3 Listenschleife je Element, gleiche Läufe)
    if c.size:
        st = np.flatnonzero(np.r_[True, c[1:] != c[:-1]])
        lens = np.diff(np.r_[st, c.size]).astype(np.int64)
        vals = c[st]
    else:
        lens = np.zeros(0, dtype=np.int64)
        vals = np.zeros(0, dtype=bool)
    ends = np.cumsum(lens)
    starts = ends - lens + 1
    keep = np.array(vals, dtype=bool) & (lens >= min_run)
    if not keep.any():
        chk_stop("c.m_regime_subset_2")
    rows = np.concatenate([np.arange(s - 1, e) for s, e in zip(starts[keep], ends[keep])])
    out = data.iloc[rows].copy()
    ep = pd.DataFrame({"start": starts[keep], "end": ends[keep], "length": lens[keep]})
    if "date" in data.columns:
        d = _to_date(data["date"], "regime_subset: data$date")
        ep["start_date"] = d[ep["start"].to_numpy() - 1]
        ep["end_date"] = d[ep["end"].to_numpy() - 1]
    out.attrs["episodes"] = ep
    return out


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from .svg import _grid_bars, _grid_lines, _grid_scatter, _grid_svg, _plot_method  # noqa: E402

SimLevDependence.plot = _plot_method(_plot_dependence, "SimLevDependence")
SimLevTailRegression.plot = _plot_method(_plot_tail_regression, "SimLevTailRegression")
SimLevCoVaR.plot = _plot_method(_plot_covar, "SimLevCoVaR")

from ._r.base import quiet_fp  # noqa: E402

quiet_fp(globals(), list(__all__) + ["_cop_lambda", "_cop_ll", "_dep_check_prices", "_dep_reg_cor", "_dep_regimes", "_dep_returns", "_dep_sort_dates", "_kendall", "_pobs", "_roll_mean"])  # regime_subset: env aus dem Aufrufer (env_from_caller)
