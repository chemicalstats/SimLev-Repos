"""Schutz vor Überanpassung bei Parametersuchen (R: ``ueb_overfitting.R``).

- :func:`overfit_pbo`                   Probability of Backtest Overfitting mit
                                Combinatorially Symmetric Cross-Validation
                                (Bailey, Borwein, López de Prado & Zhu 2017)
- :func:`sharpe_deflated`       Deflated Sharpe Ratio (Bailey & López de Prado
                                2014) inkl. effektiver Versuchsanzahl
- :func:`sharpe_probabilistic`  Probabilistic Sharpe Ratio (Bailey & López de
                                Prado 2012)
- :func:`overfit_walk_forward`          rollierende Auswahl In-Sample, Bewertung
                                Out-of-Sample
- :func:`param_bootstrap`       beste Punkte einer Suche auf Bootstrap-Pfaden
- :func:`sharpe_haircut`        Sharpe-Ratio-Abschlag für Mehrfachtests

Alle Verfahren arbeiten auf den täglichen TWR-Renditen, die
:func:`simlev._ueb_param_search` je Punkt speichert.
"""
from __future__ import annotations

import importlib
import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)

import numpy as np
import pandas as pd

from . import _gla_lib_linalg
from ._r import fmt as _fmt
from ._r.rlist import RList, _PrintFormat
from . import _ueb_dependence_core as _dcore
# Grafik: Bausteine des Stils Ergebnisgrafiken und Zahlen wie in Julia aus _iau_svg.py
from ._iau_svg import (_res_abline, _res_fig, _res_finish, _res_hline, _res_legend, _res_line, _res_panel,
                  _res_points, _res_range, _res_rect, _res_vline)
from ._gnu_util import _ext
from ._ueb_util import _kal_period_last
from ._kon_util import _kal_ppy
from ._ueb_util import _fmt_vec
from collections.abc import Mapping
from ._ipr_pruefen import (_experimentell, chk_bool1, chk_dots, chk_fmt, chk_int1, chk_max, chk_msg, chk_nofactor,
                       chk_num1, chk_scalar, chk_stop)
from . import _ext as _cext


def _of_order(v, decreasing=False, na_last=True):
    """``order(v, decreasing, na.last)`` im Kern (ueb_order, ``sl_r_order``; stabil, NA/NaN fehlend, -0 == 0);
    0-basiert. ``na_last``: True = NA ans Ende, False = an den Anfang, None = NA entfernen."""
    a = np.asarray(v, dtype=np.float64).ravel()
    o = np.empty(int(a.size + 2))
    _cext.ueb_order(np.ascontiguousarray(np.asarray(a, dtype=np.float64).ravel()), 1.0 if decreasing else 0.0,
                    -1.0 if na_last is None else (1.0 if na_last else 0.0), o)
    idx = o[2:][:int(o[0])].astype(np.int64)
    return idx - 1
from ._r.stats_sort import combn as _combn_k

__all__ = ["overfit_pbo", "sharpe_probabilistic", "sharpe_deflated", "overfit_walk_forward", "param_bootstrap",
           "sharpe_haircut", "SimLevPBO", "SimLevDSR", "SimLevWalkForward"]

_NAN = float("nan")      # R's NaN
_NA = _fmt.NA_REAL       # R's NA_real_
_EPOCH = np.datetime64("1970-01-01", "D")


# ─────────────────────────────────────────────────────────────────────────────
# Fremdfunktionen (andere Bearbeiter) und R-Interna
# ─────────────────────────────────────────────────────────────────────────────

def _as_dates(x):
    """Datumswerte (``datetime64[D]`` aus ``_gnu_data_prep._to_date``/``_add_months``) → flaches ``datetime64[D]``-Array."""
    return np.asarray(x).astype("datetime64[D]").ravel()


def _to_date(x, what):
    return _as_dates(_ext("_gnu_data_prep", "_to_date")(x, what))


def _days(d):
    """Datum → Tage seit 1970 (float64)."""
    return (d.astype("datetime64[D]") - _EPOCH).astype(np.int64).astype(np.float64)


def _stats(name):
    st = importlib.import_module("simlev._r.stats")
    return getattr(st, name)


def _lm_coef(x, y):
    """Koeffizienten (Achsenabschnitt, Steigung) wie ``.sl_lsfit(cbind(1, x), y)``."""
    f = _gla_lib_linalg.lsfit
    x = np.asarray(x, float)
    y = np.asarray(y, float)
    ok = ~(np.isnan(x) | np.isnan(y))                 # na.action = na.omit
    # cbind(1, numeric(0)) ist 1 x 1: ohne Paar wie R "Längen von x und y passen nicht" (seit 1.5.1)
    X = np.column_stack([np.ones(int(ok.sum())), x[ok]]) if ok.any() else np.ones((1, 1))
    fit = f(X, y[ok])
    cf = fit["coefficients"] if isinstance(fit, dict) or hasattr(fit, "keys") else fit
    cf = np.asarray(cf, dtype=np.float64).ravel()
    return float(cf[0]), float(cf[1])


def _cor(M):
    return np.asarray(_stats("cor")(M), dtype=np.float64)


def _sprintf(f, *a):
    return _fmt.sprintf(f, *a)


# ─────────────────────────────────────────────────────────────────────────────
# Renditematrix
# ─────────────────────────────────────────────────────────────────────────────

def _is_param_search(x):
    from ._ueb_param_search import SimLevParamSearch
    return isinstance(x, SimLevParamSearch)


def _as_return_matrix(x, fn="overfit_reality_check"):
    """``as.matrix(x)`` einer numerischen Eingabe → (Matrix, Spaltennamen oder None, Zeilennamen)."""
    rn = None
    if isinstance(x, pd.DataFrame):
        ok = all(pd.api.types.is_numeric_dtype(x[c]) and not pd.api.types.is_bool_dtype(x[c]) for c in x.columns)
        if not ok:
            chk_stop("ut2.of_x", fn)
        cn = None if isinstance(x.columns, pd.RangeIndex) else [str(c) for c in x.columns]
        if not isinstance(x.index, pd.RangeIndex):
            rn = [str(i) for i in x.index]
        return x.to_numpy(dtype=np.float64, na_value=_NA), cn, rn
    if isinstance(x, pd.Series):
        a = x.to_numpy()
        if a.dtype.kind not in "iuf":
            chk_stop("ut2.of_x", fn)
        rn = None if isinstance(x.index, pd.RangeIndex) else [str(i) for i in x.index]
        return a.astype(np.float64).reshape(-1, 1), None, rn
    from ._ipr_pruefen import chk_is_factor
    if chk_is_factor(x):
        chk_stop("ut2.of_x", fn)
    a = np.asarray(x)
    if a.dtype.kind not in "iuf":
        chk_stop("ut2.of_x", fn)
    a = a.astype(np.float64)
    if a.ndim <= 1:   # seit 1.6.4 auch eine Zahl wie R as.matrix (1 x 1)
        a = a.reshape(-1, 1)
    return a, None, None


def _returns_frame(R, cols, rn=None):
    df = pd.DataFrame(R, columns=list(cols))
    if rn is not None:
        df.index = list(rn)
    return df


def _combn(S, k):
    """``utils::combn(S, k)`` als Matrix C x k (int32, 1-basiert); seit 1.7.0 über den Kern ``sl_r_combn``
    (``_r.stats_sort.combn``: jenseits von ``.Machine$integer.max`` Warnung und Fehler wie R)."""
    return _combn_k(S, k)


def _ana_period_returns(R, last):
    """Periodenrenditen (``sl_ana_period_returns``): Zeilenläufe bis ``last`` (1-basiert), expm1(Summe log1p)."""
    from . import _ext
    R = np.asarray(R, dtype=np.float64)
    last = np.ascontiguousarray(last, dtype=np.int64)
    out = np.empty((R.shape[1], last.size), dtype=np.float64)
    _ext.slc_ana_period_returns(np.ascontiguousarray(R.T), R.shape[0], last, out)
    return out.T


def _of_returns_np(x, frequency, dates=None, risk_free=0, fn="overfit_reality_check"):
    """Wie ``.of_returns``; liefert ``(R, Spaltennamen, Zeilennamen, dates, ppy, cols)`` mit numpy. ``fn``:
    Funktionsname für die Meldungen (seit 1.6.4; Standard für den Aufrufer ``overfit_reality_check``)."""
    if _is_param_search(x):
        if x.get("returns") is None:
            chk_stop("rs.ps_ohne_renditen", fn)
        ret = x["returns"]
        if isinstance(ret, pd.DataFrame):
            R = ret.to_numpy(dtype=np.float64, na_value=_NA)
            cn = [str(c) for c in ret.columns]
        else:
            R = np.asarray(ret, dtype=np.float64)
            if R.ndim == 1:
                R = R.reshape(-1, 1)
            cn = ["p%d" % (j + 1) for j in range(R.shape[1])]
        rn = None
        dates = x.get("dates")
    else:
        R, cn, rn = _as_return_matrix(x, fn)
        if cn is None:
            cn = ["p%d" % (j + 1) for j in range(R.shape[1])]
        if dates is not None:                     # seit 1.6.4: Länge, keine Kategorie, aufsteigend ohne NA
            chk_nofactor(dates, fn, "dates")
            dl = 1 if isinstance(dates, (str, _dt_types())) else len(dates)
            if dl != R.shape[0]:
                chk_stop("laenge", fn, "dates", chk_fmt(R.shape[0]))
    # seit 1.7.0 im Kern (ueb_finite_cols): Spalten mit mindestens einem endlichen Wert (1-basiert)
    x_fc = np.ascontiguousarray(np.asarray(R.ravel(order="F"), dtype=np.float64).ravel())
    kc = np.empty(int(R.shape[1] + 1))
    _cext.ueb_finite_cols(x_fc, float(R.shape[0]), float(R.shape[1]), kc)
    cols = kc[1:][:int(kc[0])].astype(np.int64)
    R = R[:, cols - 1]
    cn = [cn[j - 1] for j in cols]
    # seit 1.6.5: Renditen unter -1 vor der Aggregation ablehnen
    with np.errstate(invalid="ignore"):
        if (R < -1).any():
            chk_stop("b2.rendite_unter", fn)
    if dates is not None:
        dates = _to_date(dates, "dates")
        dd = np.asarray(_days(dates), dtype=np.float64)
        if np.isnan(dd).any() or (dd.size > 1 and (np.diff(dd) < 0).any()):
            chk_stop("e5.datum_vektor", fn, "dates")
    if dates is not None and frequency != "day":
        # Daten aufsteigend: jede Periode ein Lauf. Seit 1.7.0 im Kern: Periodenenden sl_kal_period_last, expm1(Summe log1p) je Periode in double in
        # Zeilenfolge (wie rowsum; sl_ana_period_returns); Zeilennamen = Schlüssel der Periode
        fmt = "%G-%V" if frequency == "week" else "%Y-%m"
        if len(dates) != R.shape[0]:
            raise ValueError("incorrect length for 'group'")
        e = _kal_period_last(_days(dates), "week" if frequency == "week" else "month") - 1
        rn = [str(k) for k in _fmt.format_date(dates[e], fmt)]
        R = _ana_period_returns(R, e + 1)
        dates = dates[e]
    ok = ~np.isnan(R).any(axis=1)
    R = R[ok]
    if rn is not None:
        rn = [r for r, k in zip(rn, ok) if k]
    if dates is not None:
        dates = dates[ok]
    if np.isinf(R).any():
        chk_stop("e5.renditen_inf", fn)   # seit 1.6.4
    if R.shape[0] < 2:
        chk_stop("e5.perioden", fn)       # seit 1.6.4 Mindestlänge
    if dates is not None and _days(dates[-1:])[0] == _days(dates[:1])[0]:
        chk_stop("b2.datum_spanne", fn)   # seit 1.6.5: mindestens zwei verschiedene Tage
    if dates is not None and len(dates) > 1:
        ppy = _kal_ppy(_days(dates))           # seit 1.7.0 im Kern (sl_kal_ppy, Regel 0)
    else:
        ppy = {"day": 252.0, "week": 52.0, "month": 12.0}[frequency]
    # R - risk_free / 100 / ppy (seit 1.7.0 im Kern, ueb_excess)
    x_ex = np.ascontiguousarray(np.asarray(R.ravel(order="F"), dtype=np.float64).ravel())
    o_ex = np.empty(int(R.size))
    _cext.ueb_excess(x_ex, float(risk_free), float(ppy), o_ex)
    R = o_ex.reshape(R.shape, order="F")
    return R, cn, rn, dates, ppy, cols


def _dt_types():
    import datetime as _dt
    return (_dt.date, np.datetime64, pd.Timestamp)


def _of_returns(x, frequency, dates=None, risk_free=0):
    """Renditematrix und Datum aus Suche oder Matrix holen, ggf. aggregieren (``.of_returns``).

    Liefert ein dict mit ``R`` (``pandas.DataFrame``, Spalten = Punkte, bei
    Aggregation Zeilennamen = Wochen-/Monatsschlüssel), ``dates``
    (``datetime64[D]``-Array oder ``None``), ``ppy`` (Perioden je Jahr) und
    ``cols`` (1-basierte Spaltennummern der ursprünglichen Matrix, int64).
    """
    R, cn, rn, dates, ppy, cols = _of_returns_np(x, frequency, dates, risk_free)
    return {"R": _returns_frame(R, cn, rn), "dates": dates, "ppy": ppy, "cols": cols}


class _RR:
    """Interne Renditequelle (numpy) wie die Liste ``rr`` in R."""

    def __init__(self, R, cn, rn, dates, ppy, cols):
        self.R, self.cn, self.rn, self.dates, self.ppy, self.cols = R, list(cn), rn, dates, ppy, cols


def _rr(x, frequency, dates=None, risk_free=0, fn="overfit_reality_check"):
    return _RR(*_of_returns_np(x, frequency, dates, risk_free, fn))


def _e5_choice(x, choices, fn, arg):
    return _ext("_ipr_pruefen", "_e5_choice")(x, choices, fn, arg)


def _f64(v):
    return np.ascontiguousarray(np.atleast_1d(np.asarray(v, dtype=np.float64)).ravel())


def _of_col_metric(R, metric):
    """Kennzahl je Spalte einer Renditematrix (``.of_col_metric``)."""
    if isinstance(R, pd.DataFrame):
        names = [str(c) for c in R.columns]
        out = _of_col_metric(R.to_numpy(dtype=np.float64), metric)
        return pd.Series(out, index=names)
    R = np.asarray(R, dtype=np.float64)
    if R.ndim == 1:
        R = R.reshape(-1, 1)
    code = {"sharpe": 0, "sortino": 1, "geometric": 2, "mean": 3}.get(metric)
    if code is None:
        chk_stop("b2b.m_flat_na")
    n, N = R.shape                                      # seit 1.7.0 im Kern (ueb_col_metric, ueb_of_metric)
    x_cm = np.ascontiguousarray(np.asarray(R.ravel(order="F"), dtype=np.float64).ravel())
    o = np.empty(int(N + 2))
    _cext.ueb_col_metric(x_cm, float(n), float(N), float(code), o)
    if o[N] > 0:
        _sw.warn("NaNs produced", UserWarning, stacklevel=2)   # wie log1p(R) bis 1.6.6
    return o[:N].copy()


def _of_drop_flat(rr, what):
    """Spalten ohne Schwankung (Sharpe Ratio nicht definiert) ausschließen."""
    R = rr.R
    N = R.shape[1]                                      # seit 1.7.0 sd und Schwelle im Kern (ueb_col_sd)
    x_sd = np.ascontiguousarray(np.asarray(R.ravel(order="F"), dtype=np.float64).ravel())
    o_sd = np.empty(int(2 * N))
    _cext.ueb_col_sd(x_sd, float(R.shape[0]), float(N), o_sd)
    flat = np.nonzero(o_sd[N:] == 1)[0]
    if not flat.size:
        return rr
    if flat.size == R.shape[1]:
        chk_stop("b2b.m_of_drop_flat", what)
    _sw.warn(chk_msg("m.of_drop_flat", what, flat.size, ", ".join(str(int(rr.cols[j])) for j in flat)), UserWarning, stacklevel=3)
    keep = np.ones(R.shape[1], dtype=bool)
    keep[flat] = False
    rr.R = R[:, keep]
    rr.cn = [c for c, k in zip(rr.cn, keep) if k]
    rr.cols = rr.cols[keep]
    return rr


# Grafik: Bausteine `_res_*` (Stil Ergebnisgrafiken, auch für param_search, sensitivity) in _iau_svg.py

def _frame_data(**cols):
    return pd.DataFrame(cols)


# ─────────────────────────────────────────────────────────────────────────────
# PBO
# ─────────────────────────────────────────────────────────────────────────────

class SimLevPBO(RList, _PrintFormat):
    """Ergebnis von :func:`overfit_pbo` (R-Klasse ``SimLevPBO``)."""

    r_class = ("SimLevPBO",)

    def format(self):
        x = self
        out = ["Probability of Backtest Overfitting (PBO, CSCV)\n"]
        out.append(_sprintf("  %d Punkte, %d Beobachtungen (%s), S = %d Blöcke, %d Aufteilungen, Kennzahl %s\n",
                            x["n_points"], x["n_obs"], x["frequency"], x["S"], x["n_combos"], x["metric"]))
        # seit 1.7.0 im Kern (ueb_pbo_print): Standardfehler, Median der Logits, Anteil OOS vor Median
        lam = np.asarray(x["lambda"], float).ravel()
        ob = np.asarray(x["oos_best"], float).ravel()
        om = np.asarray(x["oos_median"], float).ravel()
        x_pp = np.ascontiguousarray(np.asarray(np.concatenate([lam, ob, om]), dtype=np.float64).ravel())
        pz = np.empty(3)
        _cext.ueb_pbo_print(x_pp, float(lam.size), float(ob.size), float(x["pbo"]), float(x["n_combos"]), pz)
        if x.get("n_combos_all") is not None:
            out.append(_sprintf("  Zufallsauswahl: %d von %d Aufteilungen (Standardfehler der PBO etwa %.3f)\n",
                                x["n_combos"], x["n_combos_all"], pz[0]))
        out.append(_sprintf("  PBO:                              %.1f %%\n", 100 * x["pbo"]))
        out.append(_sprintf("  Median-Logit lambda:              %.2f\n", pz[1]))
        out.append(_sprintf("  Leistungsabfall (Steigung OOS~IS): %.2f\n", x["slope"]))
        out.append(_sprintf("  OOS-Verlustwahrscheinlichkeit:    %.1f %%\n", 100 * x["prob_loss"]))
        out.append(_sprintf("  Gewählter Punkt OOS vor Median:   %.1f %%\n", 100 * pz[2]))
        N = int(x["n_points"])
        out.append(_sprintf("  Lesart: PBO nahe 0 = Auswahl trägt, um %.0f %% = Zufall%s, darüber = Auswahl schadet.\n",
                            100 * (N + N % 2) / (2 * N), " (ungerade Punktezahl: (N + 1) / (2N))" if N % 2 else ""))
        return "".join(out)[:-1]

    # ``plot`` (SVG, ``SimLevPlot``) wird am Modulende über ``_plot_method`` gesetzt.


def overfit_pbo(x, *, S=16, metric=("sharpe", "sortino", "geometric", "mean"),
        frequency=("week", "day", "month"), dates=None, risk_free=0, n_splits=None, seed=None):
    """Probability of Backtest Overfitting (CSCV).

    Teilt die Renditehistorie aller Punkte einer Parametersuche in ``S`` gleich lange Blöcke und bildet alle
    binom(S, S/2) Aufteilungen in In-Sample- und Out-of-Sample-Hälften. Je Aufteilung wird der In-Sample- beste
    Punkt bestimmt und sein Rang Out-of-Sample gemessen (Logit λ). Die PBO ist der Anteil der Aufteilungen, in
    denen der gewählte Punkt Out-of-Sample nicht über dem Median landet (λ ≤ 0, Schätzer ∫_-∞^0 f(λ)dλ nach Bailey
    et al.; λ = 0, also genau der Median-Rang, zählt mit). Werte nahe 0 sprechen für echte Ueberlegenheit
    des gewählten Punkts gegenüber den anderen Punkten (die PBO misst nur Ränge, nicht ob der Punkt Gewinn bringt),
    Werte um 0.5 und darüber für eine Auswahl nach Zufall. Bei reinem Zufall und ungerader Punktezahl N landet der
    gewählte Punkt mit Wahrscheinlichkeit 1/N genau auf dem Median; der Erwartungswert der PBO ist dann (N + 1) /
    (2N) statt 0.5 (z. B. 0.67 bei N = 3, 0.6 bei N = 5). Gleichstände (z. B. identische Spalten) erhalten
    mittlere Ränge und können ebenfalls λ = 0 ergeben.

    Args:
        x: Renditequelle:
            Seit 1.6.4 keine logischen Spalten und keine unendlichen Renditen; nach dem Entfernen der Zeilen mit fehlenden Werten mindestens zwei Perioden.

            - ``SimLevParamSearch`` aus ``param_search()`` mit gespeicherten Renditen (``keep_returns = "day"``);
              verwendet werden ``x["returns"]`` (tägliche Renditen je Punkt) und ``x["dates"]``;
            - numerische Matrix oder DataFrame nur aus numerischen Spalten (ohne Datumsspalte): Zeilen = Perioden,
              Spalten = Punkte bzw. Strategien, einfache Renditen als Anteil (0.01 = 1 %); ohne Spaltennamen
              heißen die Spalten ``p1``, ``p2``, ...

            Spalten ohne endlichen Wert werden verworfen, danach alle Zeilen mit einem fehlenden Wert; bei
            ``metric = "sharpe"`` außerdem Spalten ohne Schwankung (Standardabweichung <= 1e-10 je Periode, mit
            Warnung), deren Sharpe Ratio nicht definiert ist. Mindestens zwei Spalten nötig. Bei
            ``print()``/``plot()``: Objekt der Klasse ``SimLevPBO``.
        S: Anzahl Blöcke (gerade ganze Zahl von 2 bis 24, Standard 16 ergibt binom(16, 8) = 12870 Aufteilungen;
            seit 1.6.4 höchstens 24: binom(24, 12) = 2704156 Aufteilungen, rund 0,5 GB Speicher, in Julia 0,8 GB).
            Seit 1.6.4 ohne Abschneiden: eine gebrochene Zahl ist ein Fehler.
        metric: Kennzahl je Periode (nach Abzug von ``risk_free``, nicht annualisiert): ``"sharpe"`` (Standard;
            Mittelwert / Standardabweichung), ``"sortino"`` (Mittelwert / Wurzel des mittleren quadrierten
            negativen Teils), ``"geometric"`` (geometrische Periodenrendite exp(log(1 + r)) - 1, Anteil) oder
            ``"mean"`` (arithmetisches Mittel, Anteil). Höher = besser.
        frequency: Periodenlänge der Auswertung: ``"week"`` (Standard), ``"day"`` oder ``"month"``. Mit Datum (bei
            ``SimLevParamSearch`` immer, bei Matrizen über ``dates``) werden die Tagesrenditen geometrisch zu
            ISO-Wochen bzw. Kalendermonaten verkettet. Ohne Datum wird nicht aggregiert; die Zeilen gelten dann
            als Perioden dieser Frequenz (wichtig für ``ppy``). Achtung: Eine Matrix von Tagesrenditen ohne
            ``dates`` braucht ``frequency = "day"``; mit dem Standard ``"week"`` wird mit 52 statt 252 Perioden je
            Jahr annualisiert (betrifft annualisierte Sharpe Ratios und ``risk_free``).
        dates: Datum je Zeile von ``x`` (Date oder umwandelbar), nur bei Matrix-Eingabe; ``None`` (Standard) =
            keine Aggregation. Bei ``SimLevParamSearch`` wird ``x["dates"]`` verwendet.
            Seit 1.6.4 genau ein Datum je Zeile, aufsteigend, ohne NA und kein Faktor.
        risk_free: Risikoloser Zins in Prozent p. a. (2 = 2 %, Standard 0); wird als ``risk_free / 100 / ppy`` von
            jeder Periodenrendite abgezogen. ``ppy`` (Perioden je Jahr) wird aus dem Datum geschätzt: (Anzahl
            Perioden - 1) / (Zeitspanne in Tagen / 365.25); ohne Datum 252 (``"day"``), 52 (``"week"``) bzw. 12
            (``"month"``).

        n_splits: Seit 1.6.5: Anzahl zufällig gewählter Aufteilungen; ``None``
            (Standard) = alle. Ziehen ohne Zurücklegen aus dem SimLev-Zufallsstrom; Näherung ohne Literaturquelle,
            Standardfehler etwa sqrt(p (1 - p) / n_splits).
        seed: Startwert der Zufallsauswahl (nur mit ``n_splits``).
    Returns:
        Objekt der Klasse ``SimLevPBO``, eine Liste mit ``pbo`` (Anteil der Aufteilungen mit λ ≤ 0), ``lambda``
        (Logit je Aufteilung), ``is_best`` (In-Sample-Kennzahl des gewählten Punkts je Aufteilung), ``oos_best``
        (seine Out-of-Sample-Kennzahl), ``oos_median`` (Median der Out-of-Sample-Kennzahl aller Punkte),
        ``slope``, ``intercept`` (Regression ``oos_best ~ is_best``; negative Steigung = Leistungsabfall),
        ``prob_loss`` (Anteil der Aufteilungen mit ``oos_best < 0``), ``S``, ``n_combos`` (Anzahl Aufteilungen),
        ``n_points`` (Anzahl Spalten), ``n_obs`` (verwendete Perioden), ``metric``, ``frequency`` und ``ppy``. Die
        Kennzahlen sind je Periode angegeben, nicht annualisiert.

    Details:
        Verwendet werden die letzten S ⌊ T/S ⌋ Perioden; jeder Block braucht mindestens 4 Perioden. Eingabe ist
        eine Parametersuche oder eine Renditematrix (eine Spalte je Variante). Mehrere fertige Simulationen (Liste
        von ``SimLevResult``) werden vorher zu einer Matrix zusammengefasst, siehe Beispiel bei
        ``overfit_reality_check()``.

        Streuung (Studie nur mit simulierten Renditen, echte Märkte sind nicht geprüft): Ohne Können lag die PBO im
        Mittel bei 0,49 bis 0,52, die eines einzelnen Datensatzes aber zwischen 0,12 und 0,90 (5- bis 95-%-Bereich);
        ein einzelner Wert sagt also wenig. Bei einem echten Vorteil, den ein Test mit bekannter Verteilung ohne
        Vorteil in 80 % der Fälle findet, fiel die PBO nur in 9,5 bis 78 % der Datensätze unter 0,05.

    Literatur:
        Bailey, D. H., Borwein, J., Lopez de Prado, M. & Zhu, Q. J. (2017). The probability of backtest
        overfitting. Journal of Computational Finance 20(4), 39-69.

    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(1)
        R = rng.normal(2e-4, 0.01, (2000, 30))     # 30 Zufallsstrategien
        print(simlev.overfit_pbo(R, S=10, frequency="day")["pbo"])   # etwa 0.5
    """
    fn = "overfit_pbo"
    metric = _e5_choice(metric, ("sharpe", "sortino", "geometric", "mean"), fn, "metric")
    frequency = _e5_choice(frequency, ("week", "day", "month"), fn, "frequency")
    S = chk_int1(S, fn, "S", lo=2)        # seit 1.6.4 ganze Zahl (bis 1.6.3 abgeschnitten)
    if S > 24:                            # seit 1.6.4 S <= 24 (Speicher; vorher 28 nach 56)
        chk_stop("e5.pbo_S", fn)
    S = int(S)
    if S < 2 or S % 2:
        chk_stop("ut2.pbo_S", fn)
    risk_free = chk_num1(risk_free, fn, "risk_free")
    n_splits = chk_int1(n_splits, fn, "n_splits", lo=1, null_ok=True)   # seit 1.6.5
    if seed is not None:
        from ._gzu_lib import check_seed
        check_seed(seed, fn)
    rr = _rr(x, frequency, dates, risk_free, fn)
    if metric == "sharpe":
        rr = _of_drop_flat(rr, "overfit_pbo")
    R = rr.R
    N = R.shape[1]
    Tn = R.shape[0]
    if N < 2:
        chk_stop("rs.zwei_punkte", fn)
    bl = Tn // S
    if bl < 4:
        chk_stop("rs.pbo_beob", fn, int(Tn), int(S))
    R = R[Tn - bl * S:Tn]
    # Blocksummen und ihre Spaltensummen (seit 1.7.0 im Kern, ueb_pbo_blocks; double in Zeilenfolge wie rowsum);
    # seit 1.6.5: Totalverluste (<= -1) je Block gezählt, log1p ohne sie; bei "geometric" Zähler im 5. Block
    mc = float(("sharpe", "sortino", "geometric", "mean").index(metric))
    x_bt = np.ascontiguousarray(np.asarray(np.ravel(R, order="F"), dtype=np.float64).ravel())
    BT = np.empty(int(5 * S * N + 5 * N))
    _cext.ueb_pbo_blocks(x_bt, float(bl * S), float(N), float(S), mc, BT)
    Bs = [BT[b * S * N:(b + 1) * S * N].reshape(N, S).T for b in range(5)]
    Ts = [BT[5 * S * N + b * N:5 * S * N + (b + 1) * N] for b in range(5)]
    combos = _combn(S, S // 2)                                                          # C x S/2, 1-basiert
    C_all = combos.shape[0]
    # seit 1.6.5: Zufallsauswahl von n_splits Aufteilungen ohne Zurücklegen
    if n_splits is not None and n_splits < C_all:
        from ._gzu_lib import main_stream
        from ._gzu_lib import sample
        st = main_stream(seed, fn)
        x_so = np.asarray(sample(C_all, int(n_splits), stream=st), dtype=np.float64)
        idx = np.empty(int(n_splits))
        _cext.ueb_sort(np.ascontiguousarray(np.asarray(x_so, dtype=np.float64).ravel()), idx)
        idx = idx.astype(np.int64)                                                       # sort() im Kern (ueb_sort)
        combos = np.ascontiguousarray(combos[idx - 1])
    C = combos.shape[0]
    half = bl * S / 2
    # je Aufteilung im Kern (core/slk_por_research.h, pbo_cscv; bis 1.4.3 hier in Python)
    lam, isb, oosb, oosm = _dcore.pbo_cscv(Bs, Ts, combos, half, metric, S, N)
    # seit 1.7.0 im Kern (ueb_pbo_stats): Paare ohne NA, Aufteilungen ohne Kennzahl, PBO und Verlustanteil
    x_ps = np.concatenate([np.asarray(lam, float), np.asarray(isb, float), np.asarray(oosb, float)])
    pz = np.empty(4)
    _cext.ueb_pbo_stats(np.ascontiguousarray(x_ps.ravel()), float(np.asarray(lam).size), pz)
    # seit 1.6.5: ohne zwei gültige Paare keine Regression
    intercept, slope = _lm_coef(isb, oosb) if pz[0] == 1 else (_NA, _NA)
    # seit 1.6.5: PBO und Verlustanteil über die Aufteilungen mit Kennzahl, Warnung mit deren Zahl
    if pz[1] > 0:
        _sw.warn(chk_msg("b2.pbo_ohne", fn, int(pz[1]), int(C)), UserWarning, stacklevel=2)
    return SimLevPBO(pbo=float(pz[2]), **{"lambda": lam}, is_best=isb,
                     oos_best=oosb, oos_median=oosm, slope=slope, intercept=intercept,
                     prob_loss=float(pz[3]), S=S, n_combos=C, n_points=N,
                     n_obs=bl * S,
                     metric=metric, frequency=frequency, ppy=rr.ppy,
                     **({"n_combos_all": C_all} if C < C_all else {}))


def _plot_pbo(x):
    """``plot.SimLevPBO`` (SVG): Histogramm der Logits und Leistungsabfall In-/Out-of-Sample.

    Liefert ``(svg, data)``: ``logits`` (``lambda``, endliche Logits) und ``degradation``
    (``is_best``, ``oos_best``).
    """
    f = _res_fig(900, 400)
    lam = [float(v) for v in np.asarray(x["lambda"], dtype=np.float64).ravel() if math.isfinite(v)]
    # Klassen und Anzahlen im Kern (seit 1.7.0, ueb_logit_hist): 40 gleich breite Klassen über min … max
    nb = 40
    hz = np.empty(int(4 + nb))
    _cext.ueb_logit_hist(np.ascontiguousarray(np.asarray(lam, dtype=np.float64).ravel()), float(nb), hz)
    lo, hi, bw, ymax = float(hz[0]), float(hz[1]), float(hz[2]), int(hz[3])
    cnt = [int(c) for c in hz[4:]]
    p = _res_panel(f, 60, 40, 360, 300, (lo, hi), (0.0, ymax * 1.05),
                   title="Logits (PBO " + _sprintf("%.0f", 100 * x["pbo"]) + " %)", xlab="λ", ylab="Häufigkeit")
    for i in range(nb):
        if cnt[i] > 0:
            _res_rect(f, p, lo + i * bw, 0.0, lo + (i + 1) * bw, cnt[i], fill="#2C6E9B", stroke="white")
    _res_vline(f, p, 0.0)
    xb = np.asarray(x["is_best"], dtype=np.float64).ravel()
    yb = np.asarray(x["oos_best"], dtype=np.float64).ravel()
    q = _res_panel(f, 520, 40, 360, 300, _res_range(xb), _res_range(yb), title="Leistungsabfall",
                   xlab="%s In-Sample (bester Punkt)" % x["metric"], ylab="Out-of-Sample")
    _res_points(f, q, xb, yb, r=2, opacity=0.4)
    _res_abline(f, q, float(x["intercept"]), float(x["slope"]))
    _res_hline(f, q, 0.0)
    data = {"logits": _frame_data(**{"lambda": np.array(lam, dtype=np.float64)}),
            "degradation": _frame_data(is_best=xb, oos_best=yb)}
    return _res_finish(f), data


# ─────────────────────────────────────────────────────────────────────────────
# PSR / DSR
# ─────────────────────────────────────────────────────────────────────────────

def sharpe_probabilistic(r, *, benchmark=0, ppy=52):
    """Probabilistic Sharpe Ratio.

    Wahrscheinlichkeit, dass die wahre Sharpe Ratio über ``benchmark`` liegt, unter Berücksichtigung von
    Stichprobenlänge, Schiefe und Wölbung: PSR = Φ(((SR - SR^*)√(T-1))/(√(1 - γ_3 SR + (γ_4 - 1)/(4)SR^2))) Dabei
    sind SR (Mittelwert / Standardabweichung) und SR^* Sharpe Ratios je Periode, T die Anzahl Renditen, γ_3 die
    Schiefe und γ_4 die Wölbung (nicht Exzess), geschätzt als Mittel von z^3 bzw. z^4 mit z = (r - Mittelwert)/s
    und der Standardabweichung s mit Teiler T - 1 (weder Populations- noch bereinigte Momente; der Unterschied zu
    den Populationsmomenten ist gering). Eingabe ist ein Renditevektor; für ein Ergebnis von
    ``simulation()`` z. B. ``v <- result_index(res)$value; r <- v[-1] / v[-length(v)] - 1``.

    Reihen ohne Schwankung (seit 1.7.0):
        Eine Reihe mit Standardabweichung höchstens 1e-10 je Periode gilt wie bei den übrigen Sharpe-Funktionen als
        ohne Schwankung (Abbruch; bis 1.6.6 nur bei lauter gleichen Werten).

    Args:
        r: Numerischer Vektor einfacher Periodenrenditen als Anteil (0.01 = 1 %); nicht endliche Werte werden
            entfernt. Ein risikoloser Zins wird nicht abgezogen.
            Seit 1.6.4 mindestens zwei endliche Werte, die nicht alle gleich sind (sonst Fehler).
        benchmark: Vergleichs-Sharpe-Ratio SR^* p. a. (Standard 0); intern durch √(ppy) geteilt.
        ppy: Perioden je Jahr der Renditen in ``r`` (Standard 52 = Wochenrenditen; z. B. 252 für Handelstage, 12
            für Monate). Wird nicht geschätzt und dient nur der Umrechnung von ``benchmark``.

    Returns:
        Eine Zahl: Wahrscheinlichkeit als Anteil (0 bis 1).

    Literatur:
        Bailey, D. H. & Lopez de Prado, M. (2012). The Sharpe ratio efficient frontier. Journal of Risk 15(2),
        3-44.

    Beispiel::

        import numpy as np, simlev
        r = np.random.default_rng(1).normal(0.002, 0.02, 520)   # 10 Jahre Wochenrenditen
        print(simlev.sharpe_probabilistic(r, benchmark=0, ppy=52))

    Annahme unabhängiger Renditen (seit 1.7.1):
        Die Formel unterstellt unabhängige Renditen: Schiefe und Wölbung gehen ein, Autokorrelation und
        Volatilitätscluster nicht. In einer Studie mit simulierten Renditen (echte Märkte nicht geprüft; 120 bis 1250
        Perioden, ``benchmark`` = wahre Sharpe Ratio, Soll 5 Prozent der Reihen mit PSR über 0,95) lag der Anteil bei
        unabhängigen normal- oder t-verteilten Renditen bei 4,4 bis 5,9 Prozent, bei schiefen Renditen bis 8,7 Prozent
        (120 und 250 Perioden), bei Autokorrelation 0,2 (AR(1)) bei 8,6 bis 10,4 Prozent und bei GARCH-Renditen (alpha
        + beta = 0,975) mit Sharpe Ratio 0,3 je Periode bei 11 bis 19 Prozent. Bei positiver Autokorrelation und
        bei Volatilitätsclustern ist die PSR also zu zuversichtlich.
    """
    fn = "sharpe_probabilistic"
    chk_nofactor(r, fn, "r")
    r = _ext("_gnu_data_prep", "_e5_numvec")(r, fn, "r")
    if isinstance(r, pd.DataFrame) or np.ndim(r) > 1:   # seit 1.6.5: Matrix wie in Julia abgelehnt
        chk_stop("zahlen", fn, "r")
    benchmark = chk_num1(benchmark, fn, "benchmark")
    ppy = chk_num1(ppy, fn, "ppy", lo=0, lo_open=True)
    # seit 1.6.4 mindestens zwei endliche Werte mit Schwankung; seit 1.7.0 Prüfung und PSR im Kern (ueb_sharpe_psr)
    o = np.empty(2)
    _cext.ueb_sharpe_psr(_f64(r), float(benchmark), float(ppy), 1.0, o)   # seit 1.7.0 Schwelle 1e-10 (regel 1)
    if o[1] == 1:
        chk_stop("e5.renditen_kurz", fn, "r")
    return float(o[0])


class SimLevDSR(RList, _PrintFormat):
    """Ergebnis von :func:`sharpe_deflated` (R-Klasse ``SimLevDSR``)."""

    r_class = ("SimLevDSR",)

    def format(self):
        x = self
        out = ["Deflated Sharpe Ratio\n"]
        out.append(_sprintf("  Punkt #%d, %d Beobachtungen (%s)\n", x["id"], x["n_obs"], x["frequency"]))
        out.append(_sprintf("  Sharpe Ratio (p. a.):                 %.3f\n", x["sharpe"]))
        out.append(_sprintf("  Versuche: %d nominal, %.1f effektiv (mittlere Korrelation %.2f), verwendet %.1f\n",
                            x["n_points"], x["n_eff"], x["rho"], float(x["n_trials"])))
        out.append(_sprintf("  Erwartetes Maximum ohne Können (p. a.):  %.3f\n", x["sr0"]))
        out.append(_sprintf("  PSR (SR > 0):                         %.1f %%\n", 100 * x["psr"]))
        out.append(_sprintf("  DSR (SR > erwartetes Maximum):        %.1f %%\n", 100 * x["dsr"]))
        out.append("  Lesart: DSR über 95 % = Ergebnis hält der Mehrfachtest-Korrektur stand.\n")
        return "".join(out)[:-1]


def sharpe_deflated(x, *, id=None, n_trials=None, effective=False,  # noqa: A002 - R-Argumentname
                    frequency=("week", "day", "month"), dates=None, risk_free=0, rho_method=("cor", "linear"),
                    expected_max=("exact", "bailey"), var_sr=None):
    """Deflated Sharpe Ratio.

    Korrigiert die Sharpe Ratio des besten Punkts einer Suche um die Zahl der Versuche: Die Nullhypothese ist
    nicht SR = 0, sondern die Sharpe Ratio, die man als Maximum aus N wertlosen Versuchen erwarten würde, SR_0 =
    √(V[SR_n]) E[max(Z_1, ..., Z_N)] mit N unabhängigen Standardnormalverteilten Z_i. Standard
    (``expected_max = "exact"``) ist der exakte Erwartungswert; mit ``expected_max = "bailey"`` steht dort die
    Näherung von Bailey & López de Prado (2014), (1-γ)Φ^-1(1 - 1/N) + γ Φ^-1(1 - 1/(N e)) (γ Euler-Mascheroni).
    Ausgewiesen wird ``sr0`` wie ``sharpe`` annualisiert. Standard ist seit 1.7.1 die Zahl N der gültigen Spalten
    (``effective = False``); mit ``effective = True`` gilt wie bis 1.7.0 die effektive Versuchsanzahl N_eff = barρ +
    (1 - barρ) N aus der mittleren paarweisen Korrelation (mindestens 1; bei negativer mittlerer Korrelation N),
    experimentell (Abschnitt „Experimentell“). V[SR_n] ist
    die Varianz der Sharpe Ratios je Periode über alle Punkte. PSR und DSR werden mit ``sharpe_probabilistic()``
    berechnet. Spalten ohne Schwankung (Standardabweichung <= 1e-10 je Periode, z. B. ein Punkt, der nur Geldmarkt
    mit festem Zins hält) haben keine definierte Sharpe Ratio und werden mit Warnung ausgeschlossen.

    Experimentell: ``effective = True`` (N_eff) ist experimentell: In einer Studie nur mit simulierten Renditen (echte
    Märkte sind nicht geprüft; 10 bis 200 Strategien ohne Können, 120 bis 1250 Perioden, normalverteilt und GARCH-t)
    lag ``sr0`` mit N_eff bei gleich stark korrelierten Strategien (Korrelation 0,5) beim 0,76- bis 0,92-Fachen des
    wahren erwarteten Maximums der Sharpe Ratios, mit N beim 0,955- bis 1,007-Fachen: Die Streuung der Sharpe Ratios
    über die Versuche enthält die Korrelation schon, N_eff zählt sie ein zweites Mal. Die DSR des Besten lag dadurch
    ohne Können öfter über 0,95 (in den ausgewerteten Zellen 2,4–4,3 % gegen 1,5–2,7 % mit N). In Gruppen stark
    korrelierter Strategien (fünf Gruppen, Korrelation 0,8 innerhalb) ist ``sr0`` mit beiden Zählweisen zu hoch (ab 50
    Strategien das 1,08- bis 1,20-Fache; N_eff senkt das nur um 2 bis 3 Prozentpunkte), die DSR dort also vorsichtig.
    Der erste Aufruf mit ``effective = True`` (ohne ``n_trials``) in einer Sitzung gibt einen Hinweis; die
    Umgebungsvariable ``SIMLEV_EXPERIMENTAL=0`` schaltet ihn ab.

    Args:
        x: Renditequelle wie bei ``overfit_pbo()``: ``SimLevParamSearch`` aus ``param_search()`` mit gespeicherten
            Renditen oder numerische Renditematrix bzw. DataFrame nur aus numerischen Spalten (Zeilen = Perioden,
            Spalten = Punkte, einfache Renditen als Anteil). Bei ``print()``: Objekt der Klasse ``SimLevDSR``.
        id: Zu prüfender Punkt: bei ``SimLevParamSearch`` die ``id`` aus ``x["results"]``, bei einer Matrix die
            Spaltennummer der ursprünglichen Matrix. ``None`` (Standard) = Punkt mit der höchsten Sharpe Ratio.
            Seit 1.6.4 eine ganze Zahl.
        n_trials: Versuchsanzahl N (positive Zahl, überschreibt die Schätzung), z. B. wenn vorher schon andere
            Suchen gelaufen sind. ``None`` (Standard) = aus ``x`` geschätzt (siehe ``effective``).
            Seit 1.6.4 eine einzelne endliche Zahl > 0.
        effective: Logisch. ``False`` (Standard seit 1.7.1) = Anzahl gültiger Spalten N; ``True`` = effektive
            Versuchsanzahl N_eff (bis 1.7.0 der Standard; experimentell, Abschnitt „Experimentell“). Ohne Wirkung mit
            ``n_trials``.
        frequency: Periodenlänge der Auswertung: ``"week"`` (Standard), ``"day"`` oder ``"month"``. Mit Datum (bei
            ``SimLevParamSearch`` immer, bei Matrizen über ``dates``) werden die Tagesrenditen geometrisch zu
            ISO-Wochen bzw. Kalendermonaten verkettet. Ohne Datum wird nicht aggregiert; die Zeilen gelten dann
            als Perioden dieser Frequenz (wichtig für ``ppy``). Achtung: Eine Matrix von Tagesrenditen ohne
            ``dates`` braucht ``frequency = "day"``; mit dem Standard ``"week"`` wird mit 52 statt 252 Perioden je
            Jahr annualisiert (betrifft annualisierte Sharpe Ratios und ``risk_free``).
        dates: Datum je Zeile von ``x`` (Date oder umwandelbar), nur bei Matrix-Eingabe; ``None`` (Standard) =
            keine Aggregation. Bei ``SimLevParamSearch`` wird ``x["dates"]`` verwendet.
        risk_free: Risikoloser Zins in Prozent p. a. (2 = 2 %, Standard 0); wird als ``risk_free / 100 / ppy`` von
            jeder Periodenrendite abgezogen. ``ppy`` (Perioden je Jahr) wird aus dem Datum geschätzt: (Anzahl
            Perioden - 1) / (Zeitspanne in Tagen / 365.25); ohne Datum 252 (``"day"``), 52 (``"week"``) bzw. 12
            (``"month"``).
        rho_method: Rechenweg der mittleren paarweisen Korrelation barρ: ``"cor"`` (Standard) = Mittel des oberen
            Dreiecks der vollen Korrelationsmatrix (Rechenzeit wie T N^2); ``"linear"`` = (‖Σ_j z_j‖^2 - N) / (N (N -
            1)) mit den zentrierten und auf Länge 1 skalierten Spalten z_j (Rechenzeit wie T N). Mathematisch
            gleich; ``rho``, ``n_eff``, ``n_trials``, ``sr0`` und ``dsr`` weichen in den letzten Stellen ab (in R,
            Python und Julia gleich). Mit nicht endlichen Renditen rechnet auch ``"linear"`` über die
            Korrelationsmatrix. Seit 1.6.4.

        expected_max: Seit 1.6.5: ``"exact"`` (Standard) = exaktes erwartetes Maximum von N
            Standardnormalen (Gauß-Quadratur im Kern, für N = 1 genau 0); ``"bailey"`` = Näherung nach Bailey &
            López de Prado (2014) wie bis 1.6.4. N_eff = barρ + (1 − barρ) N steht bei Bailey & López de Prado (2014,
            Anhang A.3, Gl. 9; gelesen in der Vorabfassung vom 31. Juli 2014) als Interpolation zwischen einem
            Versuch (mittlere Korrelation 1) und N Versuchen (mittlere Korrelation 0), ohne Herleitung.
        var_sr: Seit 1.7.0: Varianz der Sharpe Ratios der Versuche, annualisiert wie das Feld ``var_sr`` des
            Ergebnisses (Varianz je Periode mal ``ppy``; eine Zahl >= 0), z. B. aus einer früheren Suche mit allen
            Versuchen. ``None`` (Standard) = aus den Spalten von ``x`` geschätzt; bei nur einer Spalte und mehr als
            einem Versuch (``n_trials``) ist sie dort nicht schätzbar, dann gilt mit Warnung der Ersatzwert
            1/(T − 1) je Periode (T = Zahl der Perioden; Varianz der geschätzten Sharpe Ratio eines Versuchs ohne
            Können). Bis 1.6.6 war die Varianz dort 0, also ``sr0 = 0`` und DSR = PSR ohne Meldung. Die Schätzung aus den Spalten ist die Stichprobenvarianz der Sharpe Ratios je Periode mit dem Teiler (Zahl der Spalten - 1), mal ``ppy``.

    Returns:
        Objekt der Klasse ``SimLevDSR``, eine Liste mit ``id`` (geprüfter Punkt), ``sharpe`` (seine Sharpe Ratio
        p. a.), ``sr0`` (erwartetes Maximum ohne Können, p. a.), ``psr`` (Wahrscheinlichkeit SR > 0, Anteil),
        ``dsr`` (Wahrscheinlichkeit SR > ``sr0``, Anteil), ``n_trials`` (verwendete Versuchsanzahl), ``n_points``
        (Anzahl Spalten), ``n_eff``, ``rho`` (mittlere paarweise Korrelation), ``var_sr`` (Varianz der Sharpe
        Ratios, annualisiert: Varianz je Periode mal ``ppy``), ``n_obs`` (Anzahl Perioden) und ``frequency``.
        Annualisiert wird mit √(ppy); ``ppy`` wird wie unter ``risk_free`` beschrieben bestimmt.

    Literatur:
        Bailey, D. H. & Lopez de Prado, M. (2014). The deflated Sharpe ratio. Journal of Portfolio Management
        40(5), 94-107.

    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(1)
        R = rng.normal(2e-4, 0.01, (2000, 20))     # 20 Zufallsstrategien
        print(simlev.sharpe_deflated(R, frequency="day"))
    """
    fn = "sharpe_deflated"
    expected_max = _e5_choice(expected_max, ("exact", "bailey"), fn, "expected_max")   # seit 1.6.5
    frequency = _e5_choice(frequency, ("week", "day", "month"), fn, "frequency")
    rho_method = _e5_choice(rho_method, ("cor", "linear"), fn, "rho_method")   # seit 1.6.4
    id = chk_int1(id, fn, "id", lo=1, null_ok=True)   # noqa: A001 - seit 1.6.4
    n_trials = chk_num1(n_trials, fn, "n_trials", lo=0, lo_open=True, null_ok=True)
    effective = chk_bool1(effective, fn, "effective")
    var_sr = chk_num1(var_sr, fn, "var_sr", lo=0, null_ok=True)   # seit 1.7.0
    risk_free = chk_num1(risk_free, fn, "risk_free")
    rr = _of_drop_flat(_rr(x, frequency, dates, risk_free, fn), "sharpe_deflated")
    R = rr.R
    N = R.shape[1]
    jj = 0
    if id is not None:
        hits = np.nonzero(rr.cols == float(id))[0]
        if not hits.size:
            chk_stop("rs.id_punkt", fn)
        jj = int(hits[0]) + 1
    # seit 1.7.0 im Kern (ueb_sharpe_deflated): Sharpe je Spalte, rho, n_eff, Varianz, erwartetes Maximum (seit 1.6.5
    # exakt, mit expected_max = "bailey" die Näherung von Bailey & López de Prado 2014), sr0, PSR und DSR
    if effective and n_trials is None:
        _experimentell("sharpe_deflated(effective)")    # seit 1.7.1 (Standard False)
    x_dsr = np.ascontiguousarray(np.asarray(R, dtype=np.float64).ravel(order="F"))
    o = np.empty(11)
    _cext.ueb_sharpe_deflated(x_dsr, float(R.shape[0]), float(N), float(jj),
                              math.nan if n_trials is None else float(n_trials),
                              1.0 if effective else 0.0, 1.0 if rho_method == "linear" else 0.0,
                              1.0 if expected_max == "bailey" else 0.0, float(rr.ppy),
                              math.nan if var_sr is None else float(var_sr), 1.0, o)
    if o[9] == 1:
        _cor(R)                                          # Warnung von cor (Standardabweichung null) wie bisher
    # seit 1.7.0: eine Spalte, aber mehrere Versuche, ohne var_sr -> Ersatzvarianz 1 / (T - 1) im Kern, Warnung
    if o[10] != 0 and var_sr is None:
        _sw.warn(chk_msg("k.dsr_ersatz", chk_fmt(o[5]), int(o[10])), UserWarning, stacklevel=2)
    idx = int(o[0])
    j = idx - 1
    rho = float(o[7])
    n_eff = float(o[6])
    rz = np.empty(2)
    _cext.ueb_dsr_rho(float(rho), rz)                    # seit 1.7.0 im Kern (ueb_dsr_rho): rho fehlt, rho < 0
    if rz[0] == 1:
        raise ValueError("missing value where TRUE/FALSE needed")  # R: if (rho < 0) mit NaN
    if rz[1] == 1:
        n_eff = N
    Nt = n_trials if n_trials is not None else (n_eff if effective else N)
    return SimLevDSR(id=int(rr.cols[j]), sharpe=float(o[1]), sr0=float(o[2]),
                     psr=float(o[3]), dsr=float(o[4]),
                     n_trials=Nt, n_points=N, n_eff=n_eff, rho=rho, var_sr=float(o[8]), n_obs=R.shape[0],
                     frequency=frequency, expected_max=expected_max)


# ─────────────────────────────────────────────────────────────────────────────
# Walk-Forward
# ─────────────────────────────────────────────────────────────────────────────

class SimLevWalkForward(RList, _PrintFormat):
    """Ergebnis von :func:`overfit_walk_forward` (R-Klasse ``SimLevWalkForward``)."""

    r_class = ("SimLevWalkForward",)

    def format(self):
        x = self
        out = [_sprintf("Walk-Forward (%s, Training %g J., Test %g J., Auswahl %s nach %s)\n",
                        "verankert" if x["anchored"] else "rollierend", x["train"], x["test"], x["select"], x["metric"])]
        W = x["windows"]
        ts = np.asarray(W["test_start"]).astype("datetime64[D]")
        te = np.asarray(W["test_end"]).astype("datetime64[D]")
        test = ["%s bis %s" % (a, b) for a, b in zip(_fmt.format_date(ts, "%Y-%m"), _fmt.format_date(te, "%Y-%m"))]
        cols = {"Test": np.array(test, dtype=object), "Punkt": np.asarray(W["id"])}
        for p in x["params"]:
            cols[p] = W[p].to_numpy()
        cols["IS"] = _fmt_vec("%.3f", W["is_metric"])
        cols["OOS"] = _fmt_vec("%.3f", W["oos_metric"])
        cols["OOS-Rang"] = _fmt_vec("%.0f %%", 100 * W["oos_rank"].to_numpy(dtype=float))
        cols["Rendite"] = _fmt_vec("%.1f %%", 100 * W["oos_return"].to_numpy(dtype=float))
        cols["Mittel"] = _fmt_vec("%.1f %%", 100 * W["oos_average"].to_numpy(dtype=float))
        y = pd.DataFrame(cols)
        out.append(_fmt.print_data_frame(y, row_names=False) + "\n")
        s = x["summary"]
        out.append(_sprintf("\nCAGR Walk-Forward %.2f %%, Rückschau-Bester (#%d) %.2f %%, Durchschnitt aller Punkte %.2f %%\n",
                            100 * s["cagr_walk_forward"], x["hindsight_id"], 100 * s["cagr_hindsight"], 100 * s["cagr_average"]))
        out.append(_sprintf("Mittlerer OOS-Rang %.0f %% (50 %% = Zufall), Effizienz OOS/IS %.2f, %d Wechsel\n",
                            100 * s["mean_oos_rank"], s["efficiency"], s["switches"]))
        if x.get("correlation") is not None:   # seit 1.6.5
            out.append(_sprintf("Walk-Forward-Korrelation IS/OOS (%s) Mittel %.2f, Median %.2f\n", x["correlation"],
                                s["mean_wfc"], s["median_wfc"]))
        return "".join(out)[:-1]

    # ``plot`` (SVG, ``SimLevPlot``) wird am Modulende über ``_plot_method`` gesetzt.


def _plot_wf(x):
    """``plot.SimLevWalkForward`` (SVG): Wachstum Walk-Forward, Rückschau-Bester und Durchschnitt (log).

    Liefert ``(svg, data)``: ``growth`` (``date``, ``walk_forward``, ``hindsight``, ``average``).
    """
    s = x["series"]
    dates = np.asarray(s["date"]).astype("datetime64[D]")
    dd = _days(dates)
    ys = [np.asarray(s[k], dtype=np.float64) for k in ("walk_forward", "hindsight", "average")]
    allv = [float(v) for y in ys for v in y if math.isfinite(v) and v > 0]
    lo, hi = (0.5, 2.0) if not allv else (min(allv), max(allv))
    if lo == hi:
        lo /= 1.1
        hi *= 1.1
    f = _res_fig(760, 420)
    yrs = list(dict.fromkeys((dates.astype("datetime64[Y]").astype(np.int64) + 1970).tolist()))   # = _jl_unique für int
    jan1 = [float(np.datetime64(y - 1970, "Y").astype("datetime64[D]").astype(np.int64)) for y in yrs]
    xt = [z for z in jan1 if dd[0] <= z <= dd[-1]]
    p = _res_panel(f, 70, 40, 660, 320, (dd[0], dd[0] + 1 if dd[-1] == dd[0] else dd[-1]), (lo, hi), logy=True,
                   title="Walk-Forward Out-of-Sample", ylab="Wachstum (log)", xticks=xt,
                   xticklabels=[str(int(np.datetime64(int(t), "D").astype("datetime64[Y]").astype(np.int64)) + 1970)
                            for t in xt])
    cols = ["#2C6E9B", "#B5562B", "#737373"]
    for v, c, w in zip(ys, cols, (2, 1.3, 1.3)):
        _res_line(f, p, dd, v, color=c, width=w)
    _res_legend(f, 85, 60, ["Walk-Forward", "Rückschau-Bester", "Durchschnitt"], cols)
    data = {"growth": _frame_data(date=dates, walk_forward=ys[0], hindsight=ys[1], average=ys[2])}
    return _res_finish(f), data


def _r_round(x):
    from ._r.fmt import r_round
    return float(r_round(x))


def overfit_walk_forward(x, *, train=5, test=1, step=None, anchored=False,
                 metric=("sharpe", "sortino", "geometric", "mean"),
                 select=("best", "plateau"), risk_free=0, correlation=("spearman", "kendall", "pearson")):
    """Walk-Forward-Auswahl.

    Wählt in rollierenden Trainingsfenstern den besten Punkt einer Parametersuche (oder das beste Plateau) und
    verkettet dessen Renditen im jeweils folgenden Testfenster. So entsteht eine Out-of-Sample-Reihe, die nur
    Informationen nutzt, die zum Entscheidungszeitpunkt vorlagen. Verglichen wird mit dem nachträglich besten
    Punkt (Rückschau) und mit dem Durchschnitt aller Punkte (zufällige Wahl). Die Renditen je Punkt stammen aus
    dessen Lauf über die ganze Historie. Ein Wechsel des gewählten Punkts kostet nichts (kein Handel, kein Spread,
    keine Steuer); der Zustand des neuen Punkts (Bestände, Signale) wird aus dessen Lauf übernommen.

    Args:
        x: ``SimLevParamSearch`` aus ``param_search()`` mit gespeicherten Renditen (``keep_returns = "day"``).
            Renditematrizen oder Listen von Ergebnissen werden nicht angenommen, weil Parameterwerte (und bei
            ``select = "plateau"`` der Suchraum) gebraucht werden. Bei ``print()``/``plot()``: Objekt der Klasse
            ``SimLevWalkForward``.
        train, test, step: Länge des Trainingsfensters, Länge des Testfensters und Vorschub der Fenster, jeweils
            in Jahren (Standard 5, 1 und ``step = test``); intern in ganze Monate umgerechnet (``round(12 *
            Jahre)``; Fenstergrenzen = Startdatum plus Monate, auf das Monatsende begrenzt, z. B. 31.01. + 1 Monat
            = 29.02.). Mit ``step < test`` überlappen die Testfenster; in ``series`` und ``summary`` zählt jeder
            Tag dann nur einmal, für das jüngste Fenster, dessen Test schon begonnen hat (die Kennzahlen in
            ``windows`` beziehen sich auf das ganze Testfenster). Mit ``step > test`` entstehen Lücken zwischen
            den Testfenstern; sie fehlen in ``series`` und zählen nicht als Zeit.
            Seit 1.6.4 je eine Zahl, die gerundet mindestens einen Monat ergibt (12 * Jahre >= 1), höchstens 100 Jahre.
        anchored: Logisch. ``False`` (Standard) = rollierendes Trainingsfenster der Länge ``train``; ``True`` =
            Training beginnt immer am ersten Tag (expandierendes Fenster).
        metric: Auswahl- und Bewertungskennzahl, je Fenster aus den Tagesrenditen: ``"sharpe"`` (Standard),
            ``"sortino"``, ``"geometric"`` oder ``"mean"`` (Definitionen wie bei ``overfit_pbo()``, je Tag, nicht
            annualisiert; höher = besser).
        select: ``"best"`` (Standard): Punkt mit der höchsten Trainings-Kennzahl; ``"plateau"``: Punkt mit dem
            höchsten Mittel der Trainings-Kennzahl über seine Nachbarschaft (Nachbarn wie in ``param_plateau()``
            mit ``radius = 1`` bzw. ``k = 5``).
        risk_free: Risikoloser Zins in Prozent p. a. (2 = 2 %, Standard 0); wird als ``risk_free / 100 / ppy`` von
            jeder Tagesrendite abgezogen, ``ppy`` = (Anzahl Tage - 1) / (Zeitspanne in Tagen / 365.25). Wirkt auch
            auf ``series`` und die CAGR in ``summary`` (dann Ueberrenditen).

        correlation: Seit 1.6.5: Walk-Forward-Korrelation je Fenster zwischen IS- und OOS-Kennzahl aller
            Punkte: ``"spearman"`` (Standard), ``"kendall"`` oder ``"pearson"``; Spalten ``wfc``, ``oos_positive``,
            ``is_pos_oos_neg``, in ``summary`` ``mean_wfc`` und ``median_wfc``. Kennzahlen ohne Schwankung sind NA
            (Warnung); Gleichstände bis 1e-12 relativ zählen als Gleichstand.

    Returns:
        Objekt der Klasse ``SimLevWalkForward``, eine Liste mit

        - ``windows``: DataFrame je Testfenster: ``train_start``, ``test_start``, ``test_end`` (Date), ``id``
          (gewählter Punkt), eine Spalte je Parameter, ``is_metric`` und ``oos_metric`` (Kennzahl im Trainings-
          bzw. Testfenster), ``oos_rank`` (Rang des gewählten Punkts im Testfenster als Anteil, (Rang - 0.5) /
          Anzahl Punkte; nahe 1 = bester, 0.5 = Zufall), ``oos_return`` (Rendite des gewählten Punkts im
          Testfenster, Anteil) und ``oos_average`` (mittlere Rendite aller Punkte im Testfenster, Anteil).
        - ``series``: DataFrame mit ``date`` und den Wachstumsindizes (Startwert 1 vor dem ersten Testtag)
          ``walk_forward`` (verkettete gewählte Punkte), ``hindsight`` (Punkt mit dem höchsten Endwert über alle
          Testtage) und ``average`` (täglich gleichgewichteter Durchschnitt aller Punkte).
        - ``summary``: benannter Vektor ``cagr_walk_forward``, ``cagr_hindsight``, ``cagr_average`` (CAGR über die
          Testtage, Anteil p. a.; annualisiert über die von den Testtagen überdeckte Zeit, d. h. die Summe der
          Abstände jedes Testtags zum vorherigen Datentag ohne den ersten Testtag - bei lückenlosen Testfenstern
          die Spanne vom ersten bis zum letzten Testtag), ``mean_oos_rank``, ``efficiency`` (mittlere OOS- durch
          mittlere IS-Kennzahl) und ``switches`` (Anzahl Wechsel des gewählten Punkts).
        - ``hindsight_id``, ``metric``, ``select``, ``train``, ``test``, ``anchored``, ``params``: Rückschau-Punkt
          und Einstellungen.

    Details:
        Gerechnet wird auf den täglichen Renditen der Suche (keine Aggregation). Das erste Trainingsfenster
        beginnt am ersten Tag der gespeicherten Renditen; die Fenster rücken um ``step`` vor, bis das Testfenster
        am oder nach dem letzten Tag beginnen würde oder ein Fenster zu kurz ist (weniger als 20 Trainings- oder 5
        Testtage). Das letzte Testfenster kann kürzer als ``test`` sein.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 3000
        d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
        d["A"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.011, n))
        st = simlev.create_strategy(A=simlev.asset_config(asset_class="etf", trading="signal", signal_buy="buy",
                                                         signal_sell="sell"))
        ps = simlev.param_search(d, lambda p: {"strategy": st, "signal": lambda df: simlev.signal_sma(df["A"], n=p["n"], band=p["band"])},
                                 simlev.param_space(n=[50, 100, 200], band=[0, 2]), burn_in=250)
        wf = simlev.overfit_walk_forward(ps, train=3, test=1)
        print(wf["summary"])
    """
    if step is None:
        step = test
    fn = "overfit_walk_forward"
    metric = _e5_choice(metric, ("sharpe", "sortino", "geometric", "mean"), fn, "metric")
    select = _e5_choice(select, ("best", "plateau"), fn, "select")
    correlation = _e5_choice(correlation, ("spearman", "kendall", "pearson"), fn, "correlation")   # seit 1.6.5 (W1)
    if not _is_param_search(x) or x.get("returns") is None:
        chk_stop("ut2.ps_renditen", "overfit_walk_forward")
    # seit 1.6.4: Jahre, die gerundet mindestens einen Monat ergeben, höchstens 100 Jahre (step = 0 lief endlos)
    vals = {}
    for a, v in (("train", train), ("test", test), ("step", step)):
        chk_nofactor(v, fn, a)
        v = chk_scalar(v)
        if not (isinstance(v, (int, float, np.integer, np.floating)) and not isinstance(v, (bool, np.bool_)) and
                math.isfinite(float(v)) and _r_round(12 * float(v)) >= 1):
            chk_stop("e5.jahre_monat", fn, a)
        chk_max(v, 100, fn, a)
        vals[a] = v
    train, test, step = vals["train"], vals["test"], vals["step"]
    anchored = chk_bool1(anchored, fn, "anchored")
    risk_free = chk_num1(risk_free, fn, "risk_free")
    rr = _rr(x, "day", risk_free=risk_free, fn=fn)
    R = rr.R
    d = rr.dates
    dn = _days(d)
    nb_ptr = nb_idx = None
    if select == "plateau":                # Nachbarn je Zeile von x["results"] als CSR
        from ._ueb_param_search import _ps_neighbours
        nb = _ps_neighbours(x)
        nb_ptr = np.concatenate([[0.0], np.cumsum([float(len(v)) for v in nb])])
        nb_idx = np.concatenate([np.asarray(v, dtype=np.int64) for v in nb]) if nb else np.zeros(0)
    res = x["results"]
    # seit 1.7.0 im Kern (core/slk_por_research.h, wf_windows): Fenster, Kennzahlen, Plateau, Auswahl und Rang mit
    # Toleranz, Walk-Forward-Korrelation; Überrendite unter -1 bei "geometric" mit eigener Warnung (seit 1.6.5)
    par = [float(train), float(test), float(step), float(anchored), float(("sharpe", "sortino", "geometric", "mean").index(metric)),
           float(("pearson", "kendall", "spearman").index(correlation)), float(len(res)), 1e-12, 1.0, 0.0]   # Regel 1 seit 1.7.0
    rows, sel, V, n_flat, n_val, tl, code, wo = _dcore.wf_windows(R, dn, rr.cols, nb_ptr, nb_idx, par)
    # seit 1.7.0 auch ohne eindeutigen Höchstwert (lauter +Inf bzw. -Inf)
    if code == 1:
        chk_stop("b2.wf_keine_kennzahl", fn, str(d[wo - 1]))
    if len(sel) == 0:
        chk_stop("rs.wf_kurz", fn)
    if n_flat > 0:
        _sw.warn(chk_msg("b2.wf_flach", fn, n_flat, n_val), UserWarning, stacklevel=2)
    if tl.any():
        _sw.warn(chk_msg("b2.wf_totalverlust", fn, sorted(int(c) for c in rr.cols[tl == 1])), UserWarning, stacklevel=2)
    params = list(x["params"])
    ids = np.asarray(rr.cols, dtype=np.int64)[sel - 1]
    Wd = {"train_start": d[rows[:, 0] - 1].astype("datetime64[D]"), "test_start": d[rows[:, 1] - 1].astype("datetime64[D]"),
          "test_end": d[rows[:, 2] - 1].astype("datetime64[D]"), "id": ids}
    for p in params:
        Wd[p] = res[p].to_numpy()[ids - 1]
    for k, nm in enumerate(("is_metric", "oos_metric", "oos_rank", "oos_return", "oos_average", "wfc", "oos_positive",
                            "is_pos_oos_neg")):
        Wd[nm] = np.ascontiguousarray(V[:, k], dtype=np.float64)
    W = pd.DataFrame(Wd)
    # Testtage ohne Überlappung, Reihen, Rückschau-Punkt, Jahre über die Testtage und Zusammenfassung im Kern (wf_series)
    trow, S3, hind, cg, _yrs, sm = _dcore.wf_series(R, dn, rows, sel, V)
    hind -= 1
    series = pd.DataFrame({"date": d[trow - 1], "walk_forward": S3[:, 0].copy(), "hindsight": S3[:, 1].copy(),
                           "average": S3[:, 2].copy()})
    smry = pd.Series({"cagr_walk_forward": cg[0], "cagr_hindsight": cg[1], "cagr_average": cg[2], "mean_oos_rank": sm[0],
                      "efficiency": sm[1], "switches": sm[2], "mean_wfc": sm[3], "median_wfc": sm[4]}, dtype=np.float64)
    return SimLevWalkForward(windows=W, series=series, summary=smry, hindsight_id=int(rr.cols[hind]), metric=metric,
                             select=select, train=train, test=test, anchored=anchored, params=params,
                             correlation=correlation)


# ─────────────────────────────────────────────────────────────────────────────
# Bootstrap der besten Punkte
# ─────────────────────────────────────────────────────────────────────────────

def param_bootstrap(x, data, config, *, ids=None, top=5, by=("objective", "plateau"), map=None,  # noqa: A002
                    include=None, **kwargs):
    """Beste Punkte einer Parametersuche auf Bootstrap-Pfaden prüfen.

    Baut für die ``top`` besten Punkte (nach Zielgröße oder Plateau) die Strategie-Spezifikationen mit dem
    ``builder`` der Suche und wertet sie gemeinsam mit ``bootstrap_study()`` auf denselben Pfaden aus. Der
    ``builder`` muss mit den Spaltennamen der Pfade arbeiten (Indizes, Hebelprodukte, Zusatzreihen aus
    ``config``); abweichende Namen lassen sich über ``map`` in der Spezifikation abbilden.

    Reihen ohne Schwankung (seit 1.7.0):
        Hat ohne ids kein Suchpunkt eine Zielgröße (alle NA, z. B. auf einer Reihe ohne Schwankung), bricht die
        Funktion mit dieser Ursache ab (auch mit include).

    Args:
        x: ``SimLevParamSearch`` aus ``param_search()`` (verwendet werden ``results``, ``builder``, ``sim_args``
            und ``burn_in``; gespeicherte Renditen sind nicht nötig).
        data: Historie für die Pfaderzeugung: DataFrame oder Matrix mit den Spalten aus ``config``, Format wie bei
            ``bootstrap()``.
        config: Konfiguration aus ``bootstrap_config()``.
        ids: Ganzzahliger Vektor von ``id``-Werten aus ``x["results"]``; ``None`` (Standard) = die ``top`` besten
            Punkte nach ``by``.
            Seit 1.6.4 nur vorhandene id-Werte ohne Doppel.
        top: Anzahl bester Punkte (ganze Zahl, Standard 5); nur ohne ``ids``.
            Seit 1.6.4 ganze Zahl >= 1.
        by: Rangfolge für ``top``: ``"objective"`` (Standard, Zielgröße der Suche) oder ``"plateau"``
            (``plateau_mean`` aus ``param_plateau()``); Richtung nach ``x["maximize"]``, Punkte mit ``NA``
            entfallen.
        map: Benannter Zeichenvektor von Spalten-Aliasen, die jeder Spezifikation hinzugefügt werden, z. B.
            ``{"letf": "eu_l2"}``, wenn die Strategie in der Suche auf die Spalte ``letf`` zugreift und im Pfad
            das Hebelprodukt ``eu_l2`` heißt. ``None`` (Standard) = keine.
        include: Weitere Strategien als benannte Liste im Format von ``strategies`` in ``bootstrap_study()``, z.
            B. ein Buy-and-Hold (Standard: keine).
        **kwargs: Weitere Argumente für ``bootstrap_study()``, z. B. ``method``, ``n`` (Anzahl Pfade), ``params``,
            ``seed``, ``cores``, ``progress``, ``sim_args``, ``burn_in``.
            Seit 1.6.4 nur Argumente von bootstrap_study(); unbekannte oder doppelte Namen sind ein Fehler.

    Returns:
        Objekt der Klasse ``SimLevBootstrapStudy`` (siehe ``bootstrap_study()``); die Strategien heißen ``p<id>``
        (plus die Namen aus ``include``). Attribut ``param_ids``: benannter Vektor Strategiename -> ``id``.

    Details:
        Die Signalfunktion der Spezifikation wird je Pfad neu berechnet; ein ``data``-Element der Spezifikation
        (Funktion ``df -> df``, siehe ``param_search()``) wertet ``bootstrap_study()`` nicht aus. ``sim_args`` und
        ``burn_in`` werden aus der Suche übernommen, lassen sich aber über ``...`` überschreiben.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(2); n = 1500
        h = pd.DataFrame({"us": 1 + rng.normal(3e-4, 0.01, n)})
        d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n + 1), "us": 100 * np.cumprod(np.r_[1, h["us"]])})
        st = simlev.create_strategy(us=simlev.asset_config(asset_class="etf", trading="signal", signal_buy="buy", signal_sell="sell"))
        ps = simlev.param_search(d, lambda p: {"strategy": st, "signal": lambda df: simlev.signal_sma(df["us"], n=p["n"])},
                                 simlev.param_space(n=[20, 50, 100]), burn_in=100)
        bs = simlev.param_bootstrap(ps, h, simlev.bootstrap_config({"us": "us"}), top=2, method="stationary", n=3,
                                    params={"L": 50}, seed=1, progress=False)
        print(bs["results"][["strategy", "path", "cagr"]])
    """
    from ._ueb_param_search import _as_spec, _ps_plateau, _modify_list, _row_params
    fn = "param_bootstrap"
    by = _e5_choice(by, ("objective", "plateau"), fn, "by")
    if not _is_param_search(x):
        chk_stop("klasse", "param_bootstrap", "x", "param_search()")
    include = {} if include is None else include
    res = x["results"]
    # seit 1.6.4: ids ganze Zahlen aus x$results$id ohne Doppel, top ganze Zahl >= 1,
    # map benannter Zeichenvektor, include benannte Liste, kwargs nur Argumente von bootstrap_study()
    if ids is not None:
        chk_nofactor(ids, fn, "ids")
        iv = list(np.atleast_1d(np.asarray(ids.to_numpy() if isinstance(ids, pd.Series) else ids, dtype=object)).ravel())
        known = set(float(v) for v in res["id"].to_numpy())
        if not iv or not all(isinstance(v, (int, float, np.integer, np.floating)) and not isinstance(v, (bool, np.bool_))
                             and math.isfinite(float(v)) and float(v) in known for v in iv) or \
                len(set(float(v) for v in iv)) != len(iv):
            chk_stop("e5.ids", fn)
    top = chk_int1(top, fn, "top", lo=1)
    if map is not None:
        chk_nofactor(map, fn, "map")
        if isinstance(map, pd.Series):
            map = dict(zip(map.index, map.to_numpy()))
        if not (isinstance(map, Mapping) and len(map) and all(isinstance(k, str) and k != "" and isinstance(v, str)
                                                                and v != "" for k, v in map.items())):
            chk_stop("e5.map", fn)
    if not (isinstance(include, Mapping) and all(isinstance(k, str) and k != "" for k in include)):
        chk_stop("e2.benannt", fn, "include")
    chk_dots(list(kwargs), _pb_args(), fn, taken=("data", "config", "strategies"))
    if ids is None:
        if by == "plateau":
            # seit 1.7.0 Reihenfolge nach dem Plateau aus dem Kern (wie order(plateau, decreasing, na.last = NA))
            _, idx, nok = _ps_plateau(x)
            o = (idx - 1)[:nok]
        else:
            o = _of_order(res[x["objective"]].to_numpy(dtype=float), decreasing=x.get("maximize") is True, na_last=None)
        ids = res["id"].to_numpy()[o[:int(top)]]
        if len(ids) == 0:   # seit 1.7.0: kein Suchpunkt mit Zielgröße -> Abbruch mit Ursache
            chk_stop("k.pb_ohne", x["objective"], len(res))
    ids = [int(i) for i in np.atleast_1d(ids)]
    # seit 1.6.5: ein Name aus include, der für einen Suchpunkt vergeben ist, ist ein Fehler (bis
    # 1.6.4 ersetzte er den Suchpunkt still)
    dup = [k for k in ("p%d" % i for i in ids) if k in include]
    if dup:
        chk_stop("b2.pb_include", fn, dup[0])
    specs = {}
    for i in ids:
        sp = dict(_as_spec(x["builder"](_row_params(res, i - 1, x["params"]))))
        if map is not None:
            sp["map"] = {**dict(sp.get("map") or {}), **dict(map)}
        specs["p%d" % i] = sp
    # sim_args aus kwargs ergänzen die der Suche (oberste Ebene; Bausteine werden ersetzt, nicht gemischt)
    dots = dict(kwargs)
    sa = dict(x.get("sim_args") or {})
    if "sim_args" in dots:
        from ._ueb_sim_blocks import _sim_args_set
        sa = _sim_args_set(sa, dots.pop("sim_args"), "param_bootstrap")
    args = _modify_list({"data": data, "config": config, "strategies": {**specs, **dict(include)},
                         "burn_in": x["burn_in"]}, dots)
    args["sim_args"] = sa
    st = _ext("_stu_bootstrap", "bootstrap_study")(**args)
    pid = pd.Series(ids, index=list(specs.keys()), dtype=np.int64)
    # R-Attribut param_ids: bei Listenobjekten als Python-Attribut ``attrs`` (kein Listenelement)
    attrs = getattr(st, "attrs", None)
    if not isinstance(attrs, dict):
        attrs = {}
        object.__setattr__(st, "attrs", attrs)
    attrs["param_ids"] = pid
    return st


# ─────────────────────────────────────────────────────────────────────────────
# Haircut
# ─────────────────────────────────────────────────────────────────────────────

def _pb_args():
    """Argumente, die ``param_bootstrap()`` über kwargs an ``bootstrap_study()`` weitergibt (R ``.pb_args``)."""
    import inspect
    sig = inspect.signature(_ext("_stu_bootstrap", "bootstrap_study"))
    return tuple(k for k, p in sig.parameters.items() if p.kind not in (p.VAR_KEYWORD, p.VAR_POSITIONAL)
                 and k not in ("data", "config", "strategies"))


def sharpe_haircut(x, *, n_obs=None, n_tests=None, frequency=("week", "day", "month"), dates=None,
                   risk_free=0, ppy=52, distribution=("t", "normal")):
    """Sharpe-Ratio-Abschlag für Mehrfachtests (Harvey & Liu 2015).

    Wandelt die Sharpe Ratio jedes Punkts einer Suche (oder gegebene Sharpe Ratios) in einen t-Wert und p-Wert,
    korrigiert die p-Werte für die Zahl der Versuche (Bonferroni, Holm, Benjamini-Hochberg-Yekutieli) und rechnet
    sie in eine "abgeschlagene" Sharpe Ratio zurück: SR^adj = F⁻¹(1 - p^adj/2) / √(T) mit der t-Verteilung F mit
    T - 1 Freiheitsgraden (Harvey & Liu 2015, Gl. 3; mit ``distribution = "normal"`` die Normalverteilung). Der
    Abschlag 1 - SR^adj/SR zeigt, wie viel der gemessenen Sharpe Ratio die Suche selbst erklärt.

    Args:
        x: Eingabe: ``SimLevParamSearch`` aus ``param_search()`` mit gespeicherten Renditen, numerische
            Renditematrix bzw. DataFrame nur aus numerischen Spalten (Zeilen = Perioden, Spalten = Punkte,
            einfache Renditen als Anteil; wie bei ``overfit_pbo()``) oder numerischer Vektor annualisierter Sharpe
            Ratios (dann ``n_obs`` und ``ppy`` angeben).
        n_obs: Anzahl Perioden T, auf denen die Sharpe Ratios beruhen (Perioden der Länge, die ``ppy``
            beschreibt); nur und zwingend bei Vektor-Eingabe. Sonst die Zeilenzahl nach Aggregation.
            Seit 1.6.4 ganze Zahl >= 1; die Sharpe Ratios in x müssen endlich sein.
        n_tests: Gesamtzahl der Versuche M (ganze Zahl). ``None`` (Standard) = Anzahl Sharpe Ratios bzw. Punkte;
            bei früheren Suchen entsprechend höher ansetzen (fehlende Versuche gehen mit p = 1 in die Korrektur
            ein).
            Seit 1.6.4 ganze Zahl von 1 bis 10^8, mindestens die Anzahl Sharpe Ratios bzw. Punkte (sonst ein Fehler).
        frequency, dates, risk_free: Aggregation, Datum und risikoloser Zins (Prozent p. a.) wie bei
            ``overfit_pbo()``; nur bei Suche oder Matrix.
        ppy: Perioden je Jahr, nur bei Vektor-Eingabe (Standard 52 = Wochen). Bei Suche oder Matrix wird es wie
            bei ``overfit_pbo()`` bestimmt (aus dem Datum geschätzt, sonst 252/52/12 je ``frequency``).

        distribution: Seit 1.6.5: ``"t"`` (Standard, t-Verteilung mit T - 1 Freiheitsgraden,
            Harvey & Liu 2015, Gl. 3) oder ``"normal"`` (wie bis 1.6.4). Unterlaufende p-Werte im Log-Maßstab.

    Returns:
        DataFrame je Punkt, absteigend nach ``sharpe`` sortiert, mit ``id`` (Punkt bzw. Spaltennummer; bei
        Vektoren die Position), ``sharpe`` (p. a.), ``t``, ``p`` und für jedes Verfahren ``bonferroni``, ``holm``
        und ``bhy`` (Benjamini-Hochberg-Yekutieli) die Spalten ``p_<verfahren>`` (angepasster p-Wert),
        ``sharpe_<verfahren>`` (abgeschlagene Sharpe Ratio p. a.) und ``haircut_<verfahren>`` (Abschlag als
        Anteil; ``NA`` bei ``sharpe = 0``). Attribute ``n_tests`` und ``n_obs``.

    Details:
        Der t-Wert ist SR √(T) mit der Sharpe Ratio je Periode und T Perioden, der p-Wert zweiseitig
        aus derselben Verteilung (Standard t-Verteilung mit T - 1 Freiheitsgraden). Die abgeschlagene Sharpe Ratio je
        Periode wird mit √(ppy) annualisiert und erhält das
        Vorzeichen von SR. Bei Renditen werden Spalten ohne Schwankung (Standardabweichung <= 1e-10 je Periode)
        mit Warnung ausgeschlossen (Sharpe Ratio nicht definiert).

        Die abgeschlagene Sharpe Ratio ist eine Testgröße, kein Schätzer der wahren Sharpe Ratio. In einer Studie nur
        mit simulierten Renditen (echte Märkte sind nicht geprüft) hielten die Fehlerraten (mindestens ein Fehlalarm
        mit Bonferroni und Holm 1,6 bis 5,6 %, Anteil falscher Funde mit BHY 0,3 bis 2,4 %); der Abschlag des Besten
        betrug ohne Können 84 bis 97 % (wahr wären 100 %), bei einem echten Vorteil 26 bis 50 % (wahrer Abschlag -1
        bis 22 %).

    Literatur:
        Harvey, C. R. & Liu, Y. (2015), Backtesting, Journal of Portfolio Management 42(1), 13-28.

    Beispiel::

        import simlev
        print(simlev.sharpe_haircut([1, 0.5], n_obs=520, n_tests=50, ppy=52))
    """
    fn = "sharpe_haircut"
    frequency = _e5_choice(frequency, ("week", "day", "month"), fn, "frequency")
    distribution = _e5_choice(distribution, ("t", "normal"), fn, "distribution")   # seit 1.6.5
    # seit 1.6.4: n_tests ganze Zahl von 1 bis 10^8, Sharpe Ratios endlich, n_obs ganze Zahl
    if n_tests is not None:
        n_tests = chk_int1(n_tests, fn, "n_tests", lo=1)
        chk_max(n_tests, 1e8, fn, "n_tests")
    risk_free = chk_num1(risk_free, fn, "risk_free")
    names = None
    is_vec = False
    if isinstance(x, pd.Series) or (isinstance(x, (list, tuple)) and not any(isinstance(e, (list, tuple, np.ndarray)) for e in x)) \
            or (isinstance(x, np.ndarray) and x.ndim <= 1) or isinstance(x, (int, float)) and not isinstance(x, bool):
        a = x.to_numpy() if isinstance(x, pd.Series) else np.asarray(x)
        if a.dtype.kind in "iuf":
            is_vec = True
            if isinstance(x, pd.Series) and not isinstance(x.index, pd.RangeIndex):
                names = [str(i) for i in x.index]
    if is_vec:
        if not np.isfinite(np.asarray(a, dtype=np.float64)).all():
            chk_stop("e2.zahlen_endlich", fn, "x")
        if n_obs is None:
            chk_stop("fehlt", fn, "n_obs")
        n_obs = chk_int1(n_obs, fn, "n_obs", lo=1)
        ppy = chk_num1(ppy, fn, "ppy", lo=0, lo_open=True)
        sr = np.atleast_1d(np.asarray(a, dtype=np.float64))
        ann = 1.0
        Tn = n_obs
        ids = np.arange(1, sr.size + 1, dtype=np.int64)
    else:
        rr = _of_drop_flat(_rr(x, frequency, dates, risk_free, fn), "sharpe_haircut")
        sr = _of_col_metric(rr.R, "sharpe")
        names = rr.cn
        Tn = rr.R.shape[0]
        ppy = rr.ppy
        ids = rr.cols
        ann = 0.0
    # seit 1.6.4 mindestens so viele Tests wie Sharpe Ratios (bis dahin still durch deren Zahl ersetzt, das
    # Attribut n_tests nannte den angegebenen Wert)
    if n_tests is not None and n_tests < sr.size:
        chk_stop("ut2.n_tests", fn)
    M = n_tests if n_tests is not None else sr.size
    # seit 1.6.5: Standard t-Verteilung mit T - 1 Freiheitsgraden in beiden Richtungen
    if distribution == "t" and Tn < 2:
        chk_stop("b2.haircut_t", fn)
    # seit 1.6.5 t-Verteilung mit T - 1 Freiheitsgraden bzw. normal, wo p unterläuft (p < 1e-290) im Log-Maßstab;
    # seit 1.7.0 die ganze Rechnung samt Reihenfolge der Zeilen im Kern (ueb_sharpe_haircut)
    k = sr.size
    x_hc = np.ascontiguousarray(np.asarray(sr, dtype=np.float64).ravel())
    o = np.empty(int(13 * k))
    _cext.ueb_sharpe_haircut(x_hc, float(Tn), float(ppy), float(M), 1.0 if distribution == "normal" else 0.0,
                             float(ann), o)
    o = o.reshape(13, k)
    out = pd.DataFrame({"id": ids, "sharpe": o[0], "t": o[1], "p": o[2]})
    if names is not None:
        out.index = names
    for m, nm in enumerate(("bonferroni", "holm", "bhy")):
        out["p_" + nm] = o[3 * m + 3]
        out["sharpe_" + nm] = o[3 * m + 4]
        out["haircut_" + nm] = o[3 * m + 5]
    idx = o[12].astype(np.int64)                         # Reihenfolge der Zeilen aus dem Kern (1-basiert)
    res = out.iloc[idx - 1]
    if names is None:
        res.index = idx
    res.attrs["n_tests"] = M
    res.attrs["n_obs"] = Tn
    res.attrs["distribution"] = distribution
    return res


# plot-Methoden (SVG, ``SimLevPlot``) wie Julias ``_plot_method(_plot_pbo, "SimLevPBO")``
from ._iau_svg import _plot_method  # noqa: E402

SimLevPBO.plot = _plot_method(_plot_pbo, "SimLevPBO")
SimLevWalkForward.plot = _plot_method(_plot_wf, "SimLevWalkForward")

# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402

quiet_fp(globals(), list(__all__) + ["_of_col_metric", "_of_returns"])
