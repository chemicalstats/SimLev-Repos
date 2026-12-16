"""Vertiefte Auswertung gespeicherter Ergebnisse (Gegenstück zu ``r/R/aus_deep_analysis.R``).

:func:`result_analysis` analysiert ein oder mehrere Ergebnisse von

Die internen Helfer ``_da_series`` und ``_da_deflate`` werden auch von
:mod:`simlev._ind_analysis_tests` genutzt.

Diese Datei enthält: _NA, _MONTH_ABB, _fmt_date1(), _is_result(), _rget(), _col_is_numeric(),
  _as_numeric_col(), _da_nan_warn(), _da_rf(), _da_periods(), _da_period_values(), _da_mwrr(), _da_drawdowns(),
  _vals_any(), _DA_KZ, _da_metrics(), _BM_ROWS, _da_cor_warn(), _da_benchmark(), _da_monthly_table(), _ROLL_COLS,
  _da_rolling(), _is_list_like(), _PCT, _LABELS, _SHOW, _BAR, _da_fmt(), _fmtc_w(), _rows_text(),
  _nchar(), SimLevAnalysis(), _COLS, _plot_analysis().
Hüllen im Modul simlev._ext: src/_ext_aus.cpp (slc_da_benchmark, slc_da_cor, slc_da_drawdowns, slc_da_metrics,
  slc_da_periods, slc_da_reihe, slc_da_rf, slc_da_rolling; aus_da_deflate, aus_da_mwrr, aus_da_trades,
  aus_season_means, aus_dd_line); Rechnung in slc_aus_da.cpp, slc_aus_da.h, slc_gkx_ctx.cpp, slk_aus_research.h
  (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
import sys
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from collections.abc import Mapping

import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from ._r.fmt import NA_REAL
from ._r.rlist import RList
# Grafik: Bausteine des Stils Analysegrafiken und Zahlen wie in Julia aus _iau_svg.py
from ._iau_svg import (_MONATE_KURZ, _AnaSvg, _ana_hline, _ana_legend, _ana_lines, _ana_panel, _ana_ramp, _ana_rect,
                  _ana_svg_done, _ana_text, _ana_year_ticks, _jl_max, _jl_maximum, _jl_min, _jl_minimum)
from ._gnu_util import _dates
from ._gnu_util import _days
from ._ipr_pruefen import _match_arg
from . import _ext as _cext
from ._gnu_util import _ext
from ._kon_util import _kal_ppy
from ._ind_util import _is_num_scalar
from ._aus_util import _fp_quiet
from ._idx_backcast import _fill_na
from ._ipr_pruefen import SL_MAX_JAHRE, chk_fmt, chk_is_factor, chk_max, chk_msg, chk_num1, chk_scalar, chk_stop

__all__ = ["result_analysis", "SimLevAnalysis"]


_NA = NA_REAL         # R-NA_real_
_MONTH_ABB = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]


def _fmt_date1(day):
    """``format(<Date>)`` eines Tages (NA → "NA")."""
    if day is None or (isinstance(day, float) and math.isnan(day)):
        return "NA"
    return str(_fmt.format_date(_dates([day]))[0])


def _is_result(x):
    from ._sim_result import SimLevResult
    return isinstance(x, SimLevResult)


def _rget(x, name, default=None):
    """Element eines Ergebnisobjekts (Attribut oder Schlüssel)."""
    if isinstance(x, Mapping):
        return x.get(name, default)
    return getattr(x, name, default)


def _col_is_numeric(v):
    """``is.numeric()`` einer data.frame-Spalte."""
    dt = v.dtype
    if isinstance(dt, pd.CategoricalDtype) or pd.api.types.is_bool_dtype(dt):
        return False
    if dt == object:
        vals = [e for e in v.tolist() if e is not None and not (isinstance(e, float) and math.isnan(e))]
        return bool(vals) and all(_is_num_scalar(e) for e in vals)
    return bool(pd.api.types.is_numeric_dtype(dt)) and dt.kind != "c"


def _as_numeric_col(v):
    if isinstance(v.dtype, pd.CategoricalDtype):
        return v.cat.codes.to_numpy().astype(np.float64) + 1.0
    if v.dtype.kind == "f":
        return v.to_numpy(dtype=np.float64, copy=True)          # NA/NaN-Bitmuster erhalten
    return pd.to_numeric(v, errors="coerce").to_numpy(dtype=np.float64, na_value=NA_REAL)


# ═══════════════════════════════════════════════════════════════════════════
# Reihen aufbereiten
# ═══════════════════════════════════════════════════════════════════════════

def _da_series(x, name):
    """Eine Reihe für die Analyse aufbereiten (``.da_series``).

    Liefert ein dict mit ``name``, ``date`` (Tage seit 1970, float64), ``value``,
    ``filled`` (bool), ``worth``, ``flows``, ``result`` und ggf. ``start_gross``.
    """
    if _is_result(x):
        ix = _ext("_aus_withdrawal", "result_index")(x)
        value = np.asarray(ix["value"], dtype=np.float64)
        n = len(value)
        fl0 = _rget(x, "filled")
        if fl0 is None:
            fl = np.zeros(n, dtype=bool)
        else:
            fa = np.asarray(fl0, dtype=object).ravel()
            if len(fa) != n:
                fl = np.zeros(n, dtype=bool)
            else:
                fl = np.array([bool(e) if e is not None and not (isinstance(e, float) and math.isnan(e)) else False
                               for e in fa], dtype=bool)
        inv = _rget(x, "invested")
        inv = None if inv is None else np.asarray(inv, dtype=np.float64).ravel()
        return {"name": name, "date": _to_date_days(ix["date"], "'%s'" % name), "value": value, "filled": fl,
                "worth": np.asarray(ix["worth"], dtype=np.float64), "flows": np.asarray(ix["flows"], dtype=np.float64),
                "result": x, "start_gross": float(inv[0]) if inv is not None and inv.size else None}
    if isinstance(x, pd.DataFrame):
        names = [str(c) for c in x.columns]
        if "date" not in names:
            chk_stop("c.m_da_series", name, ", ".join(names), "; nur eine Spalte: Trennzeichen prüfen (Semikolon-Dateien mit Semikolon als Trennzeichen und "
                "Dezimalkomma einlesen)"   # seit 1.6.5 sprachneutral
                if len(names) == 1 else "")
        if "value" in names:
            vc = "value"
        else:
            txt = _ext("_kon_data_prep", "_num_text_cols")(x, "date")
            if len(txt):
                _ext("_kon_data_prep", "_num_text_stop")(x, txt, name)
            num = [k for k in names if _col_is_numeric(x[k]) and k != "date"]
            if not num:
                chk_stop("c.m_da_series_2", name)
            if len(num) > 1:
                _message("Hinweis: '%s': Wertspalte '%s' verwendet (weitere numerische Spalten: %s)." % (
                    name, num[0], ", ".join(num[1:])))
            vc = num[0]
        col = x[vc]
        if isinstance(getattr(col, "dtype", None), pd.CategoricalDtype):
            chk_stop("spalte_faktor", "result_analysis", vc)
        if not _col_is_numeric(col):
            if len(_ext("_kon_data_prep", "_num_text_cols")(x[[vc]])):
                _ext("_kon_data_prep", "_num_text_stop")(x, vc, name)
            chk_stop("c.m_da_series_3", name, vc)   # seit 1.6.4 ohne Klasse
        v = _as_numeric_col(col)
        if chk_is_factor(x["date"]):   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
            chk_stop("spalte_faktor", "result_analysis", "date")
        d = _to_date_days(x["date"], "'%s': Spalte 'date'" % name)
        fm = x.attrs.get("filled") if hasattr(x, "attrs") else None
        fl = np.zeros(len(v), dtype=bool)
        if fm is not None:
            if isinstance(fm, pd.DataFrame):
                fmat, fcols = fm.to_numpy(dtype=object), [str(c) for c in fm.columns]
            else:
                fmat = np.asarray(fm, dtype=object)
                fcols = None
                if fmat.ndim == 1:
                    fmat = None
            if fmat is not None and fmat.ndim == 2 and fmat.shape[0] == len(v):
                j = None
                if fcols is not None and vc in fcols:
                    j = fcols.index(vc)
                elif fmat.shape[1] == 1:
                    j = 0
                if j is not None:
                    fl = np.array([e is True or (isinstance(e, (bool, np.bool_)) and bool(e)) for e in fmat[:, j]],
                                  dtype=bool)
        # seit 1.7.0 Zeilenauswahl im Kern (sl_da_reihe): Zeilen ohne Datum weg, stabil nach Datum sortiert, je Datum der
        # letzte vorhandene Wert (seit 1.6.5), führende und nachlaufende NA weg
        d = np.ascontiguousarray(d, dtype=np.float64)
        v = np.ascontiguousarray(v, dtype=np.float64)
        rows = np.empty(d.size, dtype=np.int64)
        m, n_ohne, n_dopp, code = _cext.slc_da_reihe(d, v, rows)
        if n_ohne > 0:                         # seit 1.6.5: Hinweis auf Zeilen ohne Datum
            _message(chk_msg("c.da_ohne_datum", name, int(n_ohne)))
        if n_dopp > 0:
            _message("Hinweis: '%s' hat %d doppelte Daten; der letzte Wert je Datum wird verwendet." % (name, int(n_dopp)))
        if code == 1:
            chk_stop("c.m_da_series_4", name, vc)
        rows = rows[:m] - 1
        d, v, fl = d[rows], v[rows], fl[rows]
        # innere Lücken: als aufgefüllt markiert (seit 1.7.0 über die Kernstelle der Handelstage: Zeilen mit Wert, ohne
        # aufgefüllte Tage), LOCF
        from ._ind_indicators import _mask as _ind_mask
        from ._gnu_indicators import _MASK, _HANDEL
        fl = _ind_mask(v, fl, None, _MASK["filled"], _HANDEL["wert"])[0] == 0
        if np.isnan(v).any():
            v = _fill_na(v, "locf")
        bad = np.flatnonzero(~np.isfinite(v) | (v <= 0))
        if bad.size:
            raise ValueError(chk_msg("m.da_series", name, vc, bad.size, _fmt_date1(d[bad[0]])))   # seit 1.6.4 ohne den Wert
        if len(v) < 2:
            chk_stop("c.m_da_series_5", name)
        return {"name": name, "date": d, "value": v, "filled": fl, "worth": None, "flows": None, "result": None}
    chk_stop("c.m_da_series_6", name)


def _da_nan_warn(nn):
    """Warnungen „NaNs produced“ von log1p(rate / 100) und log(defl) aus den Zählern des Kerns (seit 1.7.0)."""
    if nn[0] > 0:
        _sw.warn("NaNs produced", UserWarning, stacklevel=3)
    if nn[1] > 0:
        _sw.warn("NaNs produced", UserWarning, stacklevel=3)


def _da_rf(date, rate, kk, defl=None):
    """Risikoloser Zins je ausgewerteter Rendite (``.da_rf``); ``kk`` 0-basiert. Seit 1.7.0 im Kern (``sl_da_rf``).

    Liefert dict ``r`` (Zins je Rendite zwischen den Zeilen ``kk``), ``ann``
    (p. a., geometrisch) und ``cum`` (kumulierter Log-Zins je Zeile).
    """
    date = np.ascontiguousarray(_days(date), dtype=np.float64)
    n = len(date)
    kk = np.ascontiguousarray(np.asarray(kk, dtype=np.int64) + 1, dtype=np.int32)
    r = np.empty(max(len(kk) - 1, 0))
    cum = np.empty(n)
    nn = np.zeros(2, dtype=np.int64)
    ann = _cext.slc_da_rf(date, np.ascontiguousarray(rate, dtype=np.float64), kk,
                          None if defl is None else np.ascontiguousarray(defl, dtype=np.float64), r, cum, nn)
    _da_nan_warn(nn)
    return {"r": r, "ann": float(ann), "cum": cum}


def _da_deflate(s, inflation):
    """Reihe deflationieren (Kaufkraft des Startdatums), ``.da_deflate``."""
    d = s["date"]
    scalar = _is_num_scalar(inflation)
    if not scalar and isinstance(inflation, (np.ndarray, list, tuple, pd.Series)) and not isinstance(inflation, pd.DataFrame):
        a = np.asarray(inflation.to_numpy() if isinstance(inflation, pd.Series) else inflation)
        # seit 1.6.5: eine Series ist ein benannter Vektor (Preisindex), auch mit Länge 1
        if a.size == 1 and a.dtype.kind in "iuf" and not isinstance(inflation, pd.Series):
            inflation = float(a.ravel()[0])
            scalar = True
    if scalar:
        cpi = np.zeros(0)
    else:
        cpi = np.asarray(_ext("_kon_data_prep", "_cpi_level")(inflation, pd.DataFrame({"date": _dates(d)}), _dates(d),
                                                         "inflation"), dtype=np.float64)
    # seit 1.7.0 im Kern (aus_da_deflate): Faktor (1 + inflation / 100)^(Tage / 365.25) bzw. Preisindex /
    # erster Stand, Wert, Depotwert und Zahlungen in Kaufkraft des Startdatums; NA im Preisindex mit erster Zeile mit Wert
    w, fl = s.get("worth"), s.get("flows")
    w = np.zeros(0) if w is None else np.asarray(w, dtype=np.float64)
    fl = np.zeros(0) if fl is None else np.asarray(fl, dtype=np.float64)
    n, nw, nf = len(d), len(w), len(fl)
    z = np.empty(2 + 2 * n + nw + nf)
    _cext.aus_da_deflate(np.ascontiguousarray(np.concatenate([np.asarray(d, dtype=np.float64), cpi,
                                                             np.asarray(s["value"], dtype=np.float64), w, fl]),
                                              dtype=np.float64),
                         float(n), float(len(cpi)), float(nw), float(nf), float(inflation) if scalar else 0.0, z)
    if z[0] == 1:
        k = int(z[1])
        raise ValueError(chk_msg("m.da_deflate", _fmt_date1(d[k - 1]) if k else "NA", s["name"], _fmt_date1(d[0])))
    z = z[2:]
    s = dict(s)
    s["defl"] = z[:n].copy()
    s["value"] = z[n:2 * n].copy()
    if s.get("worth") is not None:
        s["worth"] = z[2 * n:2 * n + nw].copy()
    if s.get("flows") is not None:
        s["flows"] = z[2 * n + nw:].copy()
    return s


def _da_periods(date, value, unit):
    """Periodenenden (0-basiert) und Periodenrenditen im Kern (``sl_da_periods`` über ``sl_kal_period_last``)."""
    d = np.ascontiguousarray(_days(date), dtype=np.float64)
    idx = np.empty(len(d), dtype=np.int64)
    ret = np.empty(len(d))
    m = _cext.slc_da_periods(d, np.ascontiguousarray(value, dtype=np.float64), 1 if unit == "month" else 2, idx, ret)
    return idx[:m] - 1, ret[:m]


def _da_period_values(date, value, unit):
    """Wertreihe auf Perioden-Endwerte reduzieren (letzter verfügbarer Tag). Seit 1.7.0 Periodenenden im Kern
    (``sl_da_periods``); Text (``format_date`` wie bisher) nur für die Periodenenden."""
    last, _ = _da_periods(date, value, unit)
    dd = _dates(np.asarray(date)[last])
    key = [str(s) for s in _fmt.format_date(dd, "%Y-%m" if unit == "month" else "%Y")]
    return {"key": key, "date": np.asarray(date)[last], "value": np.asarray(value)[last],
            "start_value": float(value[0]), "start_date": float(date[0])}


def _da_mwrr(s):
    """Interne-Zinsfuß-Rendite (MWRR, p. a.) eines Ergebnisses (``.da_mwrr``)."""
    if s.get("worth") is None:
        return _NA
    w = np.asarray(s["worth"], dtype=np.float64)
    n = len(w)
    if n < 2:
        return _NA
    fl = np.asarray(s["flows"], dtype=np.float64) if s.get("flows") is not None else np.zeros(0)
    sg = s.get("start_gross")
    start = sg if sg is not None else float(w[0])   # Start brutto wie cagr der Engine
    # seit 1.7.0 im Kern (aus_da_mwrr): Jahre seit Beginn (Kalendertage / 365,25), Zahlungen nach dem
    # Starttag (NA wie 0); ohne sie _cagr_q(Endwert / start, horizon), wenn start > 0, horizon > 0 und Endwert >= 0 (seit
    # 1.6.5 Startbetrag brutto; eine fehlende Angabe: seit 1.7.0 Paketmeldung mwrr_na), sonst die Eingaben von _xirr_rate
    z = np.empty(5 + 2 * n)
    _cext.aus_da_mwrr(np.ascontiguousarray(np.concatenate([np.asarray(s["date"], dtype=np.float64), w, fl]), dtype=np.float64),
                      float(n), float(len(fl)), float(start), z)
    if z[0] == 3:
        chk_stop("mwrr_na")
    if z[0] < 2:
        return float(z[1])
    m = int(z[4])
    xirr = _ext("_sim_simulation", "_xirr_rate")
    return float(xirr(z[5:5 + m].copy(), z[5 + n:5 + n + m].copy(), float(z[3]), float(z[2])))


def _da_drawdowns(date, value, top=10):
    """Drawdown-Episoden (``.da_drawdowns``), nach Tiefe sortiert. Seit 1.7.0 im Kern (``sl_da_drawdowns``; Tiefe
    (Hoch - Wert) / Hoch wie simulation())."""
    date = np.ascontiguousarray(_days(date), dtype=np.float64)
    value = np.ascontiguousarray(value, dtype=np.float64)
    n = len(value)
    cap = (n + 1) // 2 + 1
    rows = np.empty(3 * cap, dtype=np.int32)
    depth = np.empty(cap)
    days = np.empty(3 * cap)
    nd = _cext.slc_da_drawdowns(date, value, rows, depth, days)
    if not nd:
        e = np.empty(0, dtype="datetime64[D]")
        return pd.DataFrame({"start": e, "trough": e, "end": e, "depth": np.zeros(0), "days_to_trough": np.zeros(0),
                             "days_to_recover": np.zeros(0), "days_total": np.zeros(0)})
    ro = rows[:3 * nd].reshape(3, nd).astype(np.int64)
    dy = days[:3 * nd].reshape(3, nd)
    end = np.where(ro[2] > 0, date[np.maximum(ro[2], 1) - 1], _NA)
    tab = pd.DataFrame({"start": date[ro[0] - 1], "trough": date[ro[1] - 1], "end": end, "depth": depth[:nd].copy(),
                        "days_to_trough": dy[0].copy(), "days_to_recover": dy[1].copy(), "days_total": dy[2].copy()})
    tab = tab.iloc[:max(0, int(min(top, len(tab))))].reset_index(drop=True)
    for c in ("start", "trough", "end"):
        tab[c] = _dates(tab[c].to_numpy(dtype=np.float64))
    return tab


def _vals_any(v):
    """Alle Zahlen eines Werts aus dem Ergebnis (Vektor, benannte Liste, Skalar; ``None`` leer) als ein Feld."""
    if v is None:
        return np.zeros(0)
    if isinstance(v, Mapping):
        return np.concatenate([np.zeros(0)] + [_vals_any(e) for e in v.values()])
    return np.asarray(v, dtype=np.float64).ravel()


_DA_KZ = ["start_value", "end_value", "years", "total_return", "cagr", "volatility", "sharpe", "sortino", "calmar",
          "max_drawdown", "avg_drawdown", "ulcer_index", "upi", "longest_drawdown_days", "recovery_factor",
          "required_to_recover", "skewness", "excess_kurtosis", "best_day", "worst_day", "best_month", "worst_month",
          "best_year", "worst_year", "positive_months", "avg_gain", "avg_loss", "gain_loss_ratio"]


def _da_metrics(s, rate, ppy, var_levels, dd_memo=None):
    """Kennzahlen einer Reihe (``.da_metrics``) als ``pandas.Series``. Seit 1.7.0 im Kern (``sl_da_metrics`` mit den
    Kennzahlformeln von simulation(), core/slc_gnu_num.h); ``dd_memo`` (bis 1.6.6 Merker der Drawdown-Tabelle) wird nicht
    mehr gefüllt."""
    val = np.ascontiguousarray(s["value"], dtype=np.float64)
    hd = np.ascontiguousarray(~np.asarray(s["filled"], dtype=bool), dtype=np.int32)
    hd[0] = 1
    # seit 1.6.5: bei einem Ergebnis von simulation() Bezug auf den Indexstand vor den
    # Kaufkosten des Starttags (Basis 100 von result_index(), wie ttwror bzw. cagr der Engine); bis dahin val[0]
    b0 = 100.0 if s.get("result") is not None else float(val[0])
    lev = np.ascontiguousarray(np.asarray(var_levels, dtype=np.float64).ravel())
    nl = lev.size
    o = np.empty(len(_DA_KZ) + 4 * nl)
    lgl = np.zeros(2, dtype=np.int32)
    rw = np.zeros(5, dtype=np.int64)
    defl = s.get("defl")
    _cext.slc_da_metrics(np.ascontiguousarray(_days(s["date"]), dtype=np.float64), val, hd,
                         np.ascontiguousarray(rate, dtype=np.float64),
                         None if defl is None else np.ascontiguousarray(defl, dtype=np.float64), b0, float(ppy), lev, o,
                         lgl, rw)
    _da_nan_warn(rw[3:5])
    out = {k: float(v) for k, v in zip(_DA_KZ[:5], o[:5])}
    out["mwrr"] = _da_mwrr(s)
    out.update({k: float(v) for k, v in zip(_DA_KZ[5:], o[5:len(_DA_KZ)])})
    lab = [_fmt.sprintf("%g", 100 * a) for a in var_levels]
    lab = [str(x if isinstance(x, str) else np.asarray(x).ravel()[0]) for x in lab]
    v = o[len(_DA_KZ):]
    for j, pre in enumerate(("var_daily_", "cvar_daily_", "var_monthly_", "cvar_monthly_")):
        for lb, x in zip(lab, v[j * nl:(j + 1) * nl]):
            out[pre + lb] = float(x)
    res = s.get("result")
    if res is not None:
        tr = _rget(res, "tax_report")
        tx = _rget(tr, "total_taxes_paid") if tr is not None else None
        out["taxes"] = float(tx) if tx is not None else 0.0
        b, se = _vals_any(_rget(res, "buys")), _vals_any(_rget(res, "sells"))
        tz = np.empty(1)
        _cext.aus_da_trades(np.ascontiguousarray(np.concatenate([b, se]), dtype=np.float64), float(b.size), tz)
        out["trades_per_year"] = float(tz[0])   # seit 1.7.0 im Kern
    else:
        out["taxes"] = _NA
        out["trades_per_year"] = _NA
    return pd.Series({k: float(v) for k, v in out.items()}, dtype=np.float64)


_BM_ROWS = ["alpha", "beta", "correlation", "r_squared", "correlation_up", "correlation_down",
            "up_capture", "down_capture", "capture_spread", "active_return", "tracking_error",
            "information_ratio", "m2", "treynor"]


def _da_cor_warn(n):
    """Warnungen „the standard deviation is zero“ der Korrelationen aus den Merkern des Kerns (seit 1.7.0; wie cor())."""
    for _ in range(int(n)):
        _sw.warn("the standard deviation is zero", UserWarning, stacklevel=3)


def _da_benchmark(s, b, rate, ppy, cagr_s, cagr_b):
    """Benchmark-Kennzahlen auf gemeinsamen Tagen (``.da_benchmark``). Seit 1.7.0 im Kern (``sl_da_benchmark``):
    Renditen von echtem zu echtem gemeinsamen Tag, Zins je Rendite, Beta, Alpha, Tracking Error, Capture auf
    Monatsbasis, Korrelationen, Information Ratio, M², Treynor (seit 1.6.4 wie R: Benchmark ohne Schwankung ergibt Beta
    NaN, Alpha NaN und Treynor NA)."""
    def f64(x):
        return np.ascontiguousarray(x, dtype=np.float64)
    out = np.empty(14)
    sd0 = np.zeros(3, dtype=np.int32)
    nn = np.zeros(2, dtype=np.int64)
    nk, code = _cext.slc_da_benchmark(f64(s["date"]), f64(s["value"]), (~np.asarray(s["filled"], dtype=bool)).astype(np.int32),
                                      f64(rate), None if s.get("defl") is None else f64(s["defl"]), f64(b["date"]),
                                      f64(b["value"]), (~np.asarray(b["filled"], dtype=bool)).astype(np.int32), float(ppy),
                                      float(cagr_s), float(cagr_b), out, sd0, nn)
    if code == 1:
        raise ValueError(chk_msg("m.da_benchmark", b["name"], s["name"], int(nk)))
    _da_nan_warn(nn)
    _da_cor_warn(int(sd0.sum()))
    return out


def _da_monthly_table(s):
    """Monatsrenditen-Tabelle (Jahr x Monat, plus Jahr) als ``DataFrame``; Renditen seit 1.7.0 im Kern."""
    m = _da_period_values(s["date"], s["value"], "month")
    _, mr = _da_periods(s["date"], s["value"], "month")
    # Schlüssel "JJJJ-MM": Jahr = alles vor "-MM" (seit 1.6.4, RP; bis 1.6.3 fest die ersten vier Zeichen, damit
    # Abbruch vor dem Jahr 1000 und falsche Jahre ab 10000)
    yy = [int(k[:-3]) for k in m["key"]]
    mm = [int(k[-2:]) for k in m["key"]]
    years = sorted(set(yy))
    pos = {y: i for i, y in enumerate(years)}
    M = np.full((len(years), 12), _NA)
    for y, mo, v in zip(yy, mm, mr):
        M[pos[y], mo - 1] = v
    yv = _da_period_values(s["date"], s["value"], "year")
    _, yr = _da_periods(s["date"], s["value"], "year")
    ykey = {}
    for i, k in enumerate(yv["key"]):
        ykey.setdefault(int(k), i)
    yc = np.array([yr[ykey[y]] if y in ykey else _NA for y in years], dtype=np.float64)
    df = pd.DataFrame(M, index=[str(y) for y in years], columns=_MONTH_ABB)
    df["Year"] = yc
    return df


_ROLL_COLS = ["cagr", "volatility", "sharpe", "max_drawdown", "beta", "excess_cagr"]


def _da_rolling(s, b, window_m, rf_cum):
    """Rollierende Kennzahlen auf Monatsbasis (``.da_rolling``); ``None`` bei zu kurzer Reihe. Seit 1.7.0 im Kern
    (``sl_da_rolling``: as-of des Benchmarks, Drawdown wie simulation())."""
    d = np.ascontiguousarray(_days(s["date"]), dtype=np.float64)
    n = len(d)
    row = np.empty(n + 1, dtype=np.int32)
    out = np.empty(6 * (n + 1))
    db = vb = None
    if b is not None:
        db = np.ascontiguousarray(_days(b["date"]), dtype=np.float64)
        vb = np.ascontiguousarray(b["value"], dtype=np.float64)
    m, ne = _cext.slc_da_rolling(d, np.ascontiguousarray(s["value"], dtype=np.float64),
                                 np.ascontiguousarray(rf_cum, dtype=np.float64), db, vb, int(window_m), row, out)
    if m == 0:
        return None
    # seit 1.7.0: nach dem letzten Benchmarktag kein Benchmarkwert (bis 1.6.6 fortgeschrieben), mit Hinweis
    if b is not None and ne > 0:
        _message(chk_msg("kal.bm_ende", s["name"], b["name"], str(np.datetime64(int(db[-1]), "D")), int(ne)))
    o = out[:6 * m].reshape(6, m)
    df = pd.DataFrame({"date": _dates(d[row[:m].astype(np.int64) - 1])})
    for j, c in enumerate(_ROLL_COLS):
        df[c] = o[j].copy()
    return df


# ═══════════════════════════════════════════════════════════════════════════
# result_analysis
# ═══════════════════════════════════════════════════════════════════════════

def _is_list_like(x):
    return isinstance(x, (list, tuple, Mapping)) and not isinstance(x, pd.DataFrame) and not _is_result(x)


def result_analysis(x, *, benchmark=None, risk_free=0, rolling_years=3, var_levels=(0.01, 0.05, 0.10), top_drawdowns=10,
                  inflation=None):
    """Vertiefte Analyse von Simulationsergebnissen.

    Wertet ein oder mehrere gespeicherte Ergebnisse von ``simulation()`` (oder Kursreihen) aus, im Umfang gängiger
    Portfolio-Backtester wie testfol.io. Bei ``SimLevResult`` ist Grundlage der zeitgewichtete Wertindex
    (``result_index()``); Sparpläne und Entnahmen verzerren die Renditen daher nicht. Tage, die ``simulation()``
    per LOCF aufgefüllt hat, werden aus den Tagesrenditen für Volatilität, Sharpe, VaR usw. ausgeschlossen.

    Args:
        x: Ein ``SimLevResult``, ein ``data.frame(date, value)`` oder eine (benannte) Liste davon, z. B. mehrere
            gespeicherte Läufe (siehe Details).
        benchmark: Benchmark für die Benchmark-Kennzahlen: ``None`` (Standard; keine), ein Name aus ``x``
            (Zeichenkette) oder ein eigenes ``SimLevResult`` bzw. ``data.frame(date, value)``; dieses wird unter
            dem Namen ``"Benchmark"`` als weitere Reihe aufgenommen. Verglichen wird auf den gemeinsamen Daten
            (mindestens 3 gemeinsame Renditen). Enthält ``x`` schon eine Reihe ``"Benchmark"``, ist ein eigenes
            Objekt hier ein Fehler.
        risk_free: Risikoloser Zins in Prozent p. a. (1 = 1 %): Skalar (Standard 0), ``data.frame(date, rate)``
            oder benannter Vektor mit Datumsnamen (jeweils Stufenfunktion: Wert gilt ab seinem Datum). Je
            ausgewerteter Rendite gilt der Zins über den Kalenderabstand zur vorigen ausgewerteten Zeile, (1 +
            Zins/100)^Tage/365.25 - 1 (Handels- und Kalendertagsdaten ergeben so dieselbe Überschussrendite;
            in 0.5.0 (Vorfassung vor den Korrekturen) je Zeile Zins / 100 / 365.25, bei Handelstagen also nur rund 69 % des
            Zinses). Mit ``inflation`` wird auch der Zins deflationiert (real). ``upi``, rollierende Sharpe und M²
            verwenden den daraus aufgezinsten Zins p. a. ``upi`` = (CAGR - dieser Zins) / Ulcer Index;
            ``martin_ratio`` in ``simulation()`` zieht dagegen das Mittel der Jahreszinsen der ausgewerteten
            Renditen ab (bei festem Zins derselbe Wert). ``simulation()`` zieht außerdem je Rendite
            (1 + Zins/100)^(1/P) - 1 ab, mit P = Zahl der ausgewerteten Renditen je Jahr, statt über den
            Kalenderabstand aufzuzinsen.
            Seit 1.7.0 gilt eine Tabelle bzw. ein benannter Vektor erst ab dem ersten Datum (kein
            Rückwärtsfüllen, Hinweis); für eine Reihe, die vorher beginnt, sind die Kennzahlen mit Zins NA
            (bis 1.6.6 galt davor der erste Wert).
        rolling_years: Fensterlänge der rollierenden Kennzahlen in Jahren (auf ganze Monate gerundet, mindestens 2
            Monate; Standard 3).
        var_levels: Wahrscheinlichkeiten für VaR und CVaR als Anteile (Standard ``[0.01, 0.05, 0.10]``);
            historisch aus Tages- und Monatsrenditen.
        top_drawdowns: Anzahl Einträge der Drawdown-Tabelle je Reihe (Standard 10, nach Tiefe sortiert); eine ganze
            Zahl ``>= 0`` oder ``inf`` (alle). Seit 1.6.4 geprüft: ``rolling_years`` endlich, ``var_levels`` ohne
            doppelte Werte, ``risk_free`` und ``inflation`` als einzelne Zahl endlich (``inflation > -100``), keine
            Kategorie-Spalten.
        inflation: Optional: Inflation in Prozent p. a. (Skalar, 2 = 2 %) oder ein Preisindex-Niveau als
            ``data.frame(date, value)`` bzw. benannter Vektor mit Datumsnamen (z. B. mit ``series_align_macro()``
            vorbereitet). Dann werden alle Kennzahlen real (in Kaufkraft des Startdatums) berechnet, auch die MWRR
            und der risikolose Zins. Ein Preisindex muss am Start jeder Reihe bekannt sein. Standard ``None`` =
            nominal.

    Returns:
        Objekt der Klasse ``SimLevAnalysis``, eine Liste mit

        - metrics: Matrix Kennzahl x Reihe. Renditen, Volatilität, Drawdowns, VaR/CVaR (``var_daily_5``,
          ``cvar_monthly_5`` usw.) als Anteile (0.07 = 7 %), Drawdowns positiv; ``years`` in Jahren,
          ``longest_drawdown_days`` in Kalendertagen; ``taxes`` in Währungseinheiten und ``trades_per_year`` nur
          bei ``SimLevResult``, sonst NA (ebenso ``mwrr``). ``required_to_recover`` = 1/(1 - d) - 1 mit dem
          Drawdown d am Datenende (0 ohne Drawdown).
        - benchmark_metrics: Matrix Kennzahl x Reihe (ohne Benchmark): ``alpha``, ``beta``, ``correlation``,
          ``r_squared``, ``correlation_up``, ``correlation_down``, ``up_capture``, ``down_capture``,
          ``capture_spread``, ``active_return``, ``tracking_error``, ``information_ratio``, ``m2``, ``treynor``;
          ``None`` ohne Benchmark.
          ``correlation_up`` und ``correlation_down``: Korrelation auf den Renditen mit Benchmarkrendite > 0 bzw.
          < 0, nur bei mindestens 3 solchen Renditen (sonst NA). ``m2`` = annualisierte Sharpe Ratio der
          Überschussrenditen mal annualisierte Volatilität des Benchmarks plus Zins p. a.
          Seit 1.6.4 rechnet die Funktion auch mit einem Benchmark ohne Schwankung (Überschussrendite konstant):
          ``alpha`` und ``beta`` sind dann NaN, ``treynor`` NA (bis 1.6.3 Abbruch in R und Python).
        - benchmark: Name der Benchmark-Reihe oder ``None``.
        - annual: Matrix Jahr x Reihe der Jahresrenditen (Anteile); Zeilen = alle Jahre aller Reihen, NA, wo eine
          Reihe kein Jahr hat.
        - monthly: Liste je Reihe: Matrix Jahr x Monat (``Jan`` bis ``Dec``) plus Spalte ``Year`` (Anteile).
        - seasonality: Matrix Monat x Reihe: mittlere Monatsrendite (arithmetisches Mittel über die Jahre ohne
          fehlende Werte).
        - drawdowns: Liste je Reihe: DataFrame mit ``start``, ``trough``, ``end`` (NA, solange nicht erholt),
          ``depth`` (negativer Anteil), ``days_to_trough``, ``days_to_recover``, ``days_total`` (Kalendertage).
        - rolling: Liste je Reihe: DataFrame (Monatsende) mit ``cagr``, ``volatility``, ``sharpe``,
          ``max_drawdown``, ``beta``, ``excess_cagr`` über ``rolling_years`` (``sharpe`` = (CAGR - risikoloser
          Zins im Fenster p. a.) / Volatilität); ``None``, wenn die Reihe zu kurz ist.
        - rolling_years, risk_free, var_levels: die Eingaben.
        - correlation: Liste ``daily`` und ``monthly``: Korrelationsmatrizen der Renditen auf gemeinsamen Daten
          (bei mindestens zwei Reihen und mehr als 30 gemeinsamen Tagen, sonst ``None``).
        - series: Liste je Reihe: ``data.frame(date, value)`` der ausgewerteten (ggf. realen) Wertreihe.
        - real: ``True``, wenn ``inflation`` gesetzt war.

        Ausgabe mit ``print()``, ``summary()`` und ``plot()``, siehe SimLevAnalysis-methods.

    Details:
        Akzeptierte Eingaben (je Reihe):

        - ein ``SimLevResult`` aus ``simulation()``, ``tactical_simulation()`` usw.; nur hier gibt es MWRR,
          Steuern und Transaktionen (ältere Ergebnisse ohne Element ``filled`` gelten als ungefüllt);
        - ein ``data.frame`` mit Spalte ``date`` (Date, POSIXct mit dem Kalendertag in seiner Zeitzone oder
          ``"JJJJ-MM-TT"``) und einer Wertspalte (positive Niveaus, keine Renditen): ``value``, sonst die erste
          numerische Spalte außer ``date`` (bei mehreren mit Hinweis auf die gewählte); weitere Spalten werden
          ignoriert. Zahlen als Text oder Faktor (etwa mit Dezimalkomma eingelesen) sind ein Fehler. Die Zeilen
          werden nach Datum sortiert, bei doppeltem Datum gilt der letzte Wert (mit Hinweis). Führende und
          nachlaufende NA werden abgeschnitten, innere NA per LOCF gefüllt und wie gefüllte Tage behandelt. Trägt
          der DataFrame das Attribut ``filled`` aus ``series_align()`` (Spalte der Wertspalte bzw. einzige
          Spalte), werden diese Tage aus den Tagesrenditen ausgeschlossen. Handelstagsdaten ohne Wochenenden sind
          zulässig; z. B. eine eigene Kursreihe, ein Ergebnis von ``series_splice()`` oder ``result_index()``;
        - eine Liste solcher Objekte (auch gemischt); Namen werden zu Spaltennamen; ist die Liste nicht
          vollständig benannt, heißen alle Reihen ``S1``, ``S2``, ... Ein einzelnes Objekt heißt ``Strategie``.

        Numerische Vektoren werden nicht akzeptiert (vorher als ``data.frame(date, value)`` aufbereiten).

        Die Annualisierung (``ppy``) wird je Reihe aus den Daten ermittelt: Anzahl nicht aufgefüllter
        Tagesrenditen je Jahr (rund 365 bei Kalendertagen, rund 252 bei Handelstagen). Tagesrenditen laufen von
        einem echten (nicht gefüllten) Wert zum nächsten. Monats- und Jahreswerte sind die letzten vorhandenen
        Werte je Kalendermonat bzw. -jahr; das erste Jahr und der erste Monat können daher unvollständig sein.

        Kennzahlen je Reihe: Gesamtrendite, CAGR, geldgewichtete Rendite (MWRR, interner Zinsfuß der Ein- und
        Auszahlungen), Volatilität, Sharpe, Sortino, Calmar, maximaler und mittlerer Drawdown, Ulcer Index, UPI,
        längste Drawdown-Dauer, Recovery Factor, nötige Rendite zur Erholung, Schiefe, Kurtosis, beste und
        schlechteste Tage, Monate und Jahre, Anteil positiver Monate, Gewinn/Verlust-Verhältnis, historischer VaR
        und CVaR (täglich und monatlich), bei SimLev-Ergebnissen auch Steuern und Transaktionen.

        Bei einem ``SimLevResult`` zählen die Kaufkosten am Starttag (Spread, Ordergebühr) in Gesamtrendite, CAGR,
        MWRR, Calmar, UPI und Recovery Factor mit, wie in :func:`simulation` (seit 1.6.5): Bezug ist der Startbetrag
        brutto (``invested[0]``) bzw. der Indexstand 100 vor den Kosten, nicht der Depotwert am Starttag
        (``start_value`` der Kennzahlen). Ohne Einzahlungen ist ``mwrr`` dann gleich ``simulation()["cagr"]``
        (nur ohne ``inflation``; ``simulation()`` rechnet nominal), die CAGR gleich ``ttwror``.

        Gegen einen Benchmark: Alpha (annualisiert, CAPM auf Überschussrenditen), Beta, Korrelation gesamt sowie
        in Auf- und Abwärtsphasen, R², Up-/Down-Capture (Monatsbasis), Capture Spread, aktive Rendite, Tracking
        Error, Information Ratio, M² (Modigliani) und Treynor.

        VaR und CVaR (historisch, je Tag und je Monat, Verluste positiv): VaR_α = -q_α mit dem Quantil q_α der
        Renditen nach Typ 7 (lineare Interpolation, Standard von R ``quantile()``) und CVaR_α = minus dem Mittel aller
        Renditen <= q_α. So rechnen auch PerformanceAnalytics (``ES(method = "historical")``) und empyrical; die Werte
        sind mit diesen Paketen vergleichbar. ``scenario_risk()`` rechnet dagegen nach Rockafellar & Uryasev (2002): VaR
        als Quantil Typ 1, CVaR als Mittel über genau die Wahrscheinlichkeitsmasse α der schlechtesten Szenarien, das
        Grenzszenario anteilig. Dieser Weg ist kohärent, fällt monoton in α und passt zu ungleich gewichteten Szenarien
        (etwa nach ``scenario_entropy_pooling()``). Auf denselben Renditen unterscheiden sich beide meist erst in der
        vierten Stelle.

        Formeln der Benchmark-Kennzahlen (Renditen r_t der Reihe und b_t des Benchmarks auf den gemeinsamen echten
        Tagen, r_f risikoloser Zins je Periode, ppy Perioden je Jahr, Mittelwerte mean() arithmetisch, sd() mit Teiler
        n - 1):

        - Tracking Error TE = sd(r - b) √ppy, Information Ratio IR = mean(r - b) ppy / TE (Grinold & Kahn);
        - Beta β = cov(r - r_f, b - r_f) / var(b - r_f), Treynor = mean(r - r_f) ppy / β;
        - Up-Capture (Down-Capture): geometrisches Mittel der Monatsrenditen der Reihe in den Monaten mit
          Benchmarkrendite > 0 (< 0), (∏(1 + r_m))^(1/n) - 1, geteilt durch dasselbe Mittel des Benchmarks in diesen
          Monaten (Art von Morningstar); Capture Spread = Up- minus Down-Capture;
        - Sharpe = mean(r - r_f) ppy / (sd(r - r_f) √ppy) (arithmetisch nach Sharpe 1994, wie quantstats und empyrical).

        Schiefe und Kurtosis (Exzess) sind die stichprobenbereinigten Größen G1 und G2. PerformanceAnalytics rechnet
        Information Ratio, Treynor und standardmäßig auch Sharpe geometrisch und die Capture-Kennzahlen auf anderer
        Grundlage; die Werte weichen daher ab.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 3000
        d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
        d["A"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.010, n))
        d["B"] = 100 * np.cumprod(1 + rng.normal(2e-4, 0.006, n))
        a = simlev.simulation(d, simlev.create_strategy(A=simlev.asset_config(asset_class="etf")))
        b = simlev.simulation(d, simlev.create_strategy(A=simlev.asset_config(asset_class="etf", share=0.6),
                                                        B=simlev.asset_config(asset_class="etf", share=0.4)),
                              rebalance=simlev.rebalance_plan(span=1, unit="year"))
        da = simlev.result_analysis({"Aktien": a, "Mischung": b}, benchmark="Aktien", risk_free=1)
        print(da["metrics"].head())
    """
    if _is_result(x) or isinstance(x, pd.DataFrame):
        x = {"Strategie": x}
    if not _is_list_like(x) or not len(x):
        chk_stop("c.m_result_analysis")
    if isinstance(x, Mapping):
        keys = [str(k) for k in x.keys()]
        vals = list(x.values())
        if any(k == "" for k in keys):
            keys = ["S%d" % (i + 1) for i in range(len(vals))]
    else:
        vals = list(x)
        keys = ["S%d" % (i + 1) for i in range(len(vals))]
    fn = "result_analysis"
    ry = rolling_years
    ry_arr = np.atleast_1d(np.asarray(ry.to_numpy() if isinstance(ry, pd.Series) else ry, dtype=object))
    ry_num = all(_is_num_scalar(e) for e in ry_arr)
    if not ry_num or ry_arr.size != 1 or math.isnan(float(ry_arr[0])) or _fmt.r_round(12 * float(ry_arr[0])) < 2:
        chk_stop("c.m_result_analysis_2")   # seit 1.6.4 ohne Eingabewert
    rolling_years = float(ry_arr[0]) if not isinstance(ry_arr[0], (int, np.integer)) else ry_arr[0]
    chk_num1(rolling_years, fn, "rolling_years")   # seit 1.6.4 endlich
    chk_max(rolling_years, SL_MAX_JAHRE, fn, "rolling_years")
    vl = np.atleast_1d(np.asarray(var_levels, dtype=object))
    if (not vl.size or not all(_is_num_scalar(e) for e in vl)
            or any(math.isnan(float(e)) for e in vl) or any(float(e) <= 0 or float(e) >= 1 for e in vl)):
        chk_stop("c.m_result_analysis_3")
    var_levels = np.asarray(vl, dtype=np.float64)
    # seit 1.6.4: var_levels ohne doppelte Werte, top_drawdowns eine ganze Zahl >= 0 oder Inf,
    # risk_free und inflation als einzelne Zahl endlich (inflation > -100)
    if len(set(var_levels.tolist())) != var_levels.size:
        chk_stop("e1.doppelt", fn, "var_levels")
    td = chk_scalar(top_drawdowns)
    if not (_is_num_scalar(td) and not math.isnan(float(td))
            and (float(td) == math.inf or (math.isfinite(float(td)) and float(td) == math.trunc(float(td))
                                           and float(td) >= 0))):
        chk_stop("e1.ganz_inf", fn, "top_drawdowns", chk_fmt(0))
    top_drawdowns = td
    from ._idx_bonds import _no_factor
    _no_factor(risk_free, fn, "risk_free")
    _no_factor(inflation, fn, "inflation")
    rf1 = chk_scalar(risk_free) if isinstance(risk_free, (list, tuple, np.ndarray)) else risk_free
    if _is_num_scalar(rf1) or rf1 is pd.NA:
        chk_num1(rf1, fn, "risk_free")
    if1 = chk_scalar(inflation) if isinstance(inflation, (list, tuple, np.ndarray)) else inflation
    if _is_num_scalar(if1) or if1 is pd.NA:
        chk_num1(if1, fn, "inflation", lo=-100, lo_open=True)
    ser = {}
    order = []
    for k, v in zip(keys, vals):
        s = _da_series(v, k)
        if k not in ser:
            order.append(k)
        ser[k] = s
    bname = None
    bser = None
    if benchmark is not None:
        if isinstance(benchmark, str) or (isinstance(benchmark, (list, tuple, np.ndarray))
                                          and len(benchmark) and all(isinstance(e, str) for e in benchmark)):
            bl = [benchmark] if isinstance(benchmark, str) else list(benchmark)
            if len(bl) != 1 or bl[0] not in ser:
                raise ValueError(chk_msg("c.m_result_analysis_4", ", ".join(order)))
            bname = bl[0]
            bser = ser[bname]
        else:
            bname = "Benchmark"
            if bname in ser:
                chk_stop("c.m_result_analysis_5")
            bser = _da_series(benchmark, bname)
            ser[bname] = bser
            order.append(bname)
    for k in order:
        s = ser[k]
        nn = int((~s["filled"][1:]).sum())
        if nn < 2:
            raise ValueError(chk_msg("m.result_analysis", s["name"], nn))
    if inflation is not None:
        ser = {k: _da_deflate(ser[k], inflation) for k in order}
        if bname is not None:
            bser = ser[bname]
    resolve = _ext("_idx_backcast", "_resolve_series")
    # seit 1.7.0 ohne Rückwärtsfüllen: risk_free gilt erst ab seinem ersten Datum (davor kein Wert, Kennzahlen mit Zins
    # dann NA; Hinweis einmal gegen das erste Datum aller Reihen; bis 1.6.6 galt davor still der erste Wert)
    from ._idx_bonds import _step_start_warn
    _step_start_warn(risk_free, pd.DataFrame({"date": _dates([min(float(np.asarray(ser[k]["date"], dtype=np.float64)[0])
                                                               for k in order)])}), fn, "risk_free", vorher=False)

    rf_memo = []

    def rf_of(s):
        # seit 1.6.4 je Reihe einmal, wenn ohne Gleitkomma-Meldung gerechnet (sonst je Aufruf wie bisher)
        for e in rf_memo:
            if e[0] is s:
                return e[1]

        def calc():
            return np.asarray(resolve(risk_free, pd.DataFrame({"date": _dates(s["date"])}), "risk_free", vorher=False),
                              dtype=np.float64)
        v, q = _fp_quiet(calc)
        if not q:
            return calc()
        rf_memo.append((s, v))
        return v

    def ppy_of(s):                             # echte Renditen je Jahr der Spanne (seit 1.7.0 sl_kal_ppy, Regel 1)
        z = np.concatenate([[0], (~np.asarray(s["filled"], dtype=bool)[1:]).astype(np.int32)]).astype(np.int32)
        return float(_kal_ppy(s["date"], z, 1))

    mets = {k: _da_metrics(ser[k], rf_of(ser[k]), ppy_of(ser[k]), var_levels) for k in order}
    for k in order:                            # seit 1.6.5: Hinweis bei Sharpe ohne Schwankung
        # seit 1.7.0 nicht, wenn risk_free für die Reihe fehlt (dann ist die Überrendite unbestimmt)
        if np.isnan(mets[k]["sharpe"]) and not np.isnan(mets[k]["volatility"]) and not np.isnan(rf_of(ser[k])).any():
            _message(chk_msg("c.da_sharpe", k))
    met = pd.DataFrame({k: mets[k].to_numpy() for k in order}, index=list(mets[order[0]].index))
    bm = None
    if bser is not None:
        others = [k for k in order if k != bname]
        cols = {}
        for nm in others:
            cols[nm] = _da_benchmark(ser[nm], bser, rf_of(ser[nm]), ppy_of(ser[nm]),
                                     float(met.loc["cagr", nm]), float(met.loc["cagr", bname]))
        bm = pd.DataFrame(cols, index=_BM_ROWS, columns=others, dtype=np.float64)
    monthly = {k: _da_monthly_table(ser[k]) for k in order}
    yrs_all = sorted(set(y for k in order for y in monthly[k].index))
    def _year_col(M):                     # M[, "Year"][match(yrs_all, rownames(M))] (fehlend = NA)
        pos = {y: i for i, y in enumerate(M.index)}
        yv = M["Year"].to_numpy(dtype=np.float64)
        return np.array([yv[pos[y]] if y in pos else _NA for y in yrs_all], dtype=np.float64)

    annual = pd.DataFrame({k: _year_col(monthly[k]) for k in order}, index=yrs_all, columns=order)
    # colMeans(M[, 1:12], na.rm = TRUE) seit 1.7.0 im Kern (aus_season_means)
    def _season(M):
        o = np.empty(12)
        _cext.aus_season_means(np.ascontiguousarray(M.iloc[:, :12].to_numpy(dtype=np.float64).ravel(order="F")),
                               float(len(M)), o)
        return o

    seasonality = pd.DataFrame({k: _season(monthly[k]) for k in order}, index=_MONTH_ABB, columns=order)
    dds = {k: _da_drawdowns(ser[k]["date"], ser[k]["value"], top_drawdowns) for k in order}
    w = int(_fmt.r_round(12 * float(rolling_years)))
    rolling = {}
    for k in order:
        s = ser[k]
        rolling[k] = _da_rolling(s, bser if (bser is not None and s is not bser) else None, w,
                                 _da_rf(s["date"], rf_of(s), [0], s.get("defl"))["cum"])
    # Korrelationen der Tages- und Monatsrenditen auf den gemeinsamen Tagen aller Reihen (bei mehr als einer Reihe und
    # mehr als 30 gemeinsamen Tagen; seit 1.7.0 im Kern, sl_da_cor); Warnungen und Fehler wie cor() in R
    kz = len(order)
    cd = np.empty(kz * kz)
    cmx = np.empty(kz * kz)
    sd0 = np.zeros(2, dtype=np.int32)
    code = _cext.slc_da_cor(np.array([len(ser[k]["date"]) for k in order], dtype=np.int64),
                            np.ascontiguousarray(np.concatenate([np.asarray(ser[k]["date"], dtype=np.float64) for k in order])),
                            np.ascontiguousarray(np.concatenate([np.asarray(ser[k]["value"], dtype=np.float64) for k in order])),
                            cd, cmx, sd0,
                            # seit 1.7.0: Tagesrenditen nur von echtem zu echtem gemeinsamen Tag
                            np.ascontiguousarray(np.concatenate([~np.asarray(ser[k]["filled"], dtype=bool) for k in order]),
                                                 dtype=np.int32))
    cor_d = cor_m = None
    if code != 1:
        _da_cor_warn(sd0[0])
        cor_d = pd.DataFrame(cd.reshape((kz, kz), order="F"), index=list(order), columns=list(order))
        if code == 2:                          # vapply() liefert dann einen Vektor: cor() wie R mit Fehler (seit 1.5.1)
            raise ValueError("supply both 'x' and 'y' or a matrix-like 'x'")
        _da_cor_warn(sd0[1])
        cor_m = pd.DataFrame(cmx.reshape((kz, kz), order="F"), index=list(order), columns=list(order))
    series = {k: pd.DataFrame({"date": _dates(ser[k]["date"]), "value": ser[k]["value"]}) for k in order}
    return SimLevAnalysis([
        ("metrics", met), ("benchmark_metrics", bm), ("benchmark", bname), ("annual", annual),
        ("monthly", monthly), ("seasonality", seasonality), ("drawdowns", dds), ("rolling", rolling),
        ("rolling_years", rolling_years), ("correlation", {"daily": cor_d, "monthly": cor_m}),
        ("series", series), ("risk_free", risk_free), ("var_levels", var_levels), ("real", inflation is not None)])


# ═══════════════════════════════════════════════════════════════════════════
# Ausgabe
# ═══════════════════════════════════════════════════════════════════════════

_PCT = {"total_return", "cagr", "mwrr", "volatility", "max_drawdown", "avg_drawdown", "ulcer_index",
        "required_to_recover", "best_day", "worst_day", "best_month", "worst_month", "best_year", "worst_year",
        "positive_months", "avg_gain", "avg_loss", "alpha", "active_return", "tracking_error", "m2", "treynor"}

_LABELS = {
    "total_return": "Gesamtrendite", "cagr": "CAGR (TWR)", "mwrr": "MWRR (geldgewichtet)",
    "volatility": "Volatilität p. a.", "sharpe": "Sharpe", "sortino": "Sortino", "calmar": "Calmar",
    "max_drawdown": "Max. Drawdown", "avg_drawdown": "Mittl. Drawdown je Phase", "ulcer_index": "Ulcer Index",
    "upi": "Ulcer Performance Index", "longest_drawdown_days": "Längster DD, Hoch bis Hoch",
    "recovery_factor": "Recovery Factor", "best_year": "Bestes Jahr", "worst_year": "Schlechtestes Jahr",
    "worst_month": "Schlechtester Monat", "positive_months": "Positive Monate", "var_daily_5": "VaR 5 % (Tag)",
    "cvar_daily_5": "CVaR 5 % (Tag)", "var_monthly_5": "VaR 5 % (Monat)", "cvar_monthly_5": "CVaR 5 % (Monat)",
    "taxes": "Steuern", "alpha": "Alpha p. a.", "beta": "Beta", "correlation": "Korrelation",
    "r_squared": "R²", "up_capture": "Up-Capture", "down_capture": "Down-Capture",
    "capture_spread": "Capture Spread", "active_return": "CAGR-Differenz p. a.",
    "tracking_error": "Tracking Error", "information_ratio": "Information Ratio",
    "m2": "M² (Modigliani)", "treynor": "Treynor"}

_SHOW = ["total_return", "cagr", "mwrr", "volatility", "sharpe", "sortino", "calmar", "max_drawdown",
         "avg_drawdown", "ulcer_index", "upi", "longest_drawdown_days", "best_year", "worst_year",
         "worst_month", "positive_months", "var_daily_5", "cvar_daily_5", "var_monthly_5",
         "cvar_monthly_5", "taxes"]

_BAR = "═" * 62


def _da_fmt(k, v):
    if v is None or math.isnan(v):
        return "–"
    if k in _PCT or k.startswith("var_") or k.startswith("cvar_"):
        return _sp("%.2f %%", 100 * v)
    if k in ("start_value", "end_value", "taxes"):
        return _s(_fmt.formatC(float(v), format="f", digits=0, big_mark=" "))
    if k == "longest_drawdown_days":
        return _sp("%.0f T.", v)
    return _sp("%.3f", v)


def _fmtc_w(strs, w):
    """``paste(formatC(strs, width = w), collapse = "")`` (gemeinsame Breite wie R)."""
    if not len(strs):
        return ""
    return "".join(str(t) for t in np.atleast_1d(_fmt.formatC(np.array([str(t) for t in strs], dtype=object), width=w)))


def _rows_text(M, keys, w):
    out = []
    for k in keys:
        cells = [_da_fmt(k, float(v)) for v in M.loc[k].to_numpy(dtype=np.float64)]
        out.append("  %s%s\n" % (_s(_fmt.format(_LABELS[k], width=26)), _fmtc_w(cells, w)))
    return out


def _nchar(s):
    return int(np.asarray(_fmt.nchar(s)).ravel()[0])


class SimLevAnalysis(RList):
    """Ergebnis von :func:`result_analysis` (R-Klasse ``SimLevAnalysis``).

    ``print(x)`` zeigt die wichtigsten Kennzahlen, :meth:`summary` zusätzlich
    Jahresrenditen und die größten Drawdowns, ``plot`` Grafiken (SVG, :class:`simlev.SimLevPlot`).
    """

    r_class = ("SimLevAnalysis",)

    def format(self):
        M = self["metrics"]
        rn = list(M.index)
        show = [k for k in _SHOW if k in rn]
        cn = [str(c) for c in M.columns]
        w = max(12, max(_nchar(c) for c in cn) + 1)
        out = ["\n" + _BAR + "\n", "                    SimLev Detailanalyse                       \n", _BAR + "\n"]
        # seit 1.7.0: bei verschiedenen Zeiträumen eine Zeile je Reihe (bis 1.6.6 nur der Zeitraum der ersten Reihe)
        real = ", real (Kaufkraft zu Beginn)" if self.get("real") is True else ""
        ser = list(self["series"].values())
        spanne = ["%s bis %s" % (_fmt_date1(float(np.min(_days(s["date"].to_numpy())))),
                                 _fmt_date1(float(np.max(_days(s["date"].to_numpy()))))) for s in ser]
        iy = rn.index("years")
        if len(set(spanne)) <= 1:
            out.append("  Zeitraum: %s (%s Jahre)%s\n\n" % (spanne[0], _sp("%.1f", float(M.iloc[iy, 0])), real))
        else:
            out.append("  Zeiträume je Reihe%s:\n" % real)
            for j, t in enumerate(spanne):
                out.append("    %s: %s (%s Jahre)\n" % (cn[j], t, _sp("%.1f", float(M.iloc[iy, j]))))
            out.append("\n")
        out.append(_sp("  %-26s%s\n", "", _fmtc_w(cn, w)))
        out += _rows_text(M, show, w)
        B = self.get("benchmark_metrics")
        if B is not None:
            out.append("\n  Gegen Benchmark '%s'\n" % self["benchmark"])
            out.append(_sp("  %-26s%s\n", "", _fmtc_w([str(c) for c in B.columns], w)))
            out += _rows_text(B, ["alpha", "beta", "correlation", "r_squared", "up_capture", "down_capture",
                                  "capture_spread", "active_return", "tracking_error", "information_ratio", "m2"], w)
        out.append(_BAR + "\n")
        txt = "".join(out)
        return txt[:-1] if txt.endswith("\n") else txt

    def summary(self):
        """Druckt Kennzahlen, Jahresrenditen (%) und je Reihe die fünf größten Drawdowns.

        Returns:
            dict mit ``metrics``, ``benchmark``, ``annual`` und ``drawdowns``.
        """
        sys.stdout.write(self.format() + "\n")
        sys.stdout.write("\n  Jahresrenditen (%)\n")
        A = self["annual"]
        Ar = pd.DataFrame(_fmt.r_round(100 * A.to_numpy(dtype=np.float64), 2), index=A.index, columns=A.columns)
        sys.stdout.write(_fmt.print_matrix(Ar) + "\n")
        for nm, d in self["drawdowns"].items():
            sys.stdout.write("\n  Größte Drawdowns: %s\n" % nm)
            if len(d) == 0:                    # seit 1.6.5 statt der leeren Tabelle
                sys.stdout.write("  (keine Drawdowns)\n")
                continue
            d = d.copy()
            d["depth"] = np.array([_sp("%.2f %%", 100 * v) for v in d["depth"].to_numpy(dtype=np.float64)], dtype=object)
            sys.stdout.write(_fmt.print_data_frame(d.iloc[:5], row_names=False) + "\n")
        return {"metrics": self["metrics"], "benchmark": self.get("benchmark_metrics"), "annual": self["annual"],
                "drawdowns": self["drawdowns"]}


# ═══════════════════════════════════════════════════════════════════════════
# Grafik (SVG wie julia/src/aus_deep_analysis.jl; Bausteine `_ana_*` in _iau_svg.py)
# ═══════════════════════════════════════════════════════════════════════════

_COLS = ["#2C6E9B", "#B5562B", "#3E8E5A", "#8A5BA8", "#C49A2C", "#4A4A4A"]


def _plot_analysis(x, type=("overview", "growth", "drawdown", "rolling", "annual", "monthly"), series=1,  # noqa: A002
                   metric="cagr"):
    """Grafiken (SVG): Wertentwicklung, Drawdowns, rollierend, Jahresrenditen oder Monats-Heatmap.

    Args:
        type: ``"overview"`` (2 x 2: Wertentwicklung, Drawdowns, rollierend, Jahresrenditen),
            ``"growth"``, ``"drawdown"``, ``"rolling"``, ``"annual"`` oder ``"monthly"``. Bei ``"annual"``
            erscheint ein Jahr ohne Rendite einer Reihe als Balken der Höhe 0 (in ``x["annual"]`` NA).
        series: Reihe (Name oder Nummer) für ``type = "monthly"``.
        metric: rollierende Kennzahl (``"cagr"``, ``"volatility"``, ``"sharpe"``, ``"max_drawdown"``,
            ``"beta"``, ``"excess_cagr"``).
        file: Dateiname auf ``.svg`` (sonst wird nichts geschrieben).

    Returns:
        :class:`simlev.SimLevPlot`; ``data`` je gezeichnetem Panel: ``growth`` (``series``, ``date``,
        ``growth`` = Wert / Startwert), ``drawdown`` (``series``, ``date``, ``drawdown`` als Anteil),
        ``rolling`` (``series``, ``date``, ``<metric>``), ``annual`` (``year`` und je Reihe eine Spalte,
        Anteile) bzw. ``monthly`` (``year``, ``month``, ``return``; gezeichnete Zellen).
    """
    type = _match_arg(type, ("overview", "growth", "drawdown", "rolling", "annual", "monthly"), "type", fn="plot.SimLevAnalysis")  # noqa: A001
    nms = list(x["monthly"].keys())
    if type == "monthly":
        # seit 1.6.5: genau ein Name oder eine ganze Zahl 1..k (R plot.SimLevAnalysis)
        sv = series
        if isinstance(sv, (list, tuple, np.ndarray)):
            sv = list(np.ravel(np.asarray(sv, dtype=object)))
            sv = sv[0] if len(sv) == 1 else None
        if isinstance(sv, str):
            bad = sv not in nms
        elif _is_num_scalar(sv) and not isinstance(sv, (bool, np.bool_)):
            fv = float(sv)
            bad = not (math.isfinite(fv) and fv == math.floor(fv) and 1 <= fv <= len(nms))
        else:
            bad = True
        if bad:
            raise ValueError(chk_msg("c.m_plot_simlevanalysis", ", ".join(nms)))
    if type in ("overview", "rolling") and metric not in _ROLL_COLS:
        chk_stop("c.m_plot_simlevanalysis_2")
    sers = x["series"]
    snames = list(sers.keys())
    cols = [_COLS[i % 6] for i in range(len(snames))]
    pct = metric not in ("beta", "sharpe")
    data = {}

    def p_growth(s, x0, y0, w, h):
        vs = [sers[k]["value"].to_numpy(dtype=np.float64) for k in snames]
        ys = [v / v[0] for v in vs]
        ds = [_days(sers[k]["date"].to_numpy()) for k in snames]
        allv = np.concatenate(ys)
        allv = allv[np.isfinite(allv)]
        alld = np.concatenate(ds)
        yt = _ana_year_ticks(alld)
        p = _ana_panel(s, x0, y0, w, h, (_jl_minimum(alld), _jl_maximum(alld)), (_jl_minimum(allv), _jl_maximum(allv)),
                       logy=True, title="Wertentwicklung (TWR, Start = 1)", ylab="Wachstum (log)", xticks=yt[0],
                       xlabels=yt[1])
        for i in range(len(snames)):
            _ana_lines(s, p, ds[i], ys[i], col=cols[i], lwd=1.3)
        _ana_legend(s, p, snames, cols)
        data["growth"] = pd.DataFrame({
            "series": np.array([k for k, v in zip(snames, ys) for _ in range(len(v))], dtype=object),
            "date": np.concatenate([sers[k]["date"].to_numpy() for k in snames]),
            "growth": np.concatenate(ys)})

    def p_dd(s, x0, y0, w, h):
        dd = []
        for k in snames:
            v = sers[k]["value"].to_numpy(dtype=np.float64)
            o = np.empty(len(v))
            _cext.aus_dd_line(np.ascontiguousarray(v, dtype=np.float64), o)   # v / cummax(v) - 1 im Kern (aus_dd_line)
            dd.append(o)
        ys = [100 * d for d in dd]
        ds = [_days(sers[k]["date"].to_numpy()) for k in snames]
        alld = np.concatenate(ds)
        yt = _ana_year_ticks(alld)
        p = _ana_panel(s, x0, y0, w, h, (_jl_minimum(alld), _jl_maximum(alld)), (_jl_minimum(np.concatenate(ys)), 0.0),
                       title="Drawdowns", ylab="Drawdown (%)", xticks=yt[0], xlabels=yt[1])
        for i in range(len(snames)):
            _ana_lines(s, p, ds[i], ys[i], col=cols[i], lwd=1)
        data["drawdown"] = pd.DataFrame({
            "series": np.array([k for k, v in zip(snames, dd) for _ in range(len(v))], dtype=object),
            "date": np.concatenate([sers[k]["date"].to_numpy() for k in snames]),
            "drawdown": np.concatenate(dd)})

    def p_roll(s, x0, y0, w, h):
        rl = [(k, r) for k, r in x["rolling"].items() if r is not None]
        if not rl:
            _ana_panel(s, x0, y0, w, h, (0, 1), (0, 1), title="Rollierend: Zeitraum zu kurz", box=False, xticks=[],
                       yticks=[])
            data["rolling"] = pd.DataFrame({"series": np.array([], dtype=object),
                                            "date": np.array([], dtype="datetime64[s]"),
                                            metric: np.array([], dtype=np.float64)})
            return
        f = 100 if pct else 1
        raw = [r[metric].to_numpy(dtype=np.float64) for _, r in rl]
        ys = [f * v for v in raw]
        ds = [_days(r["date"].to_numpy()) for _, r in rl]
        allv = np.concatenate(ys)
        allv = allv[np.isfinite(allv)]
        alld = np.concatenate(ds)
        yt = _ana_year_ticks(alld)
        p = _ana_panel(s, x0, y0, w, h, (_jl_minimum(alld), _jl_maximum(alld)),
                       (0.0, 1.0) if allv.size == 0 else (_jl_minimum(allv), _jl_maximum(allv)),
                       title=_sp("Rollierend %g J.: %s", float(np.ravel(x["rolling_years"])[0]), metric),
                       ylab=metric + " (%)" if pct else metric, xticks=yt[0], xlabels=yt[1])
        for i, (k, _) in enumerate(rl):
            _ana_lines(s, p, ds[i], ys[i], col=cols[snames.index(k)], lwd=1.2)
        _ana_hline(s, p, 0.0)
        data["rolling"] = pd.DataFrame({
            "series": np.array([k for (k, _), v in zip(rl, raw) for _ in range(len(v))], dtype=object),
            "date": np.concatenate([r["date"].to_numpy() for _, r in rl]),
            metric: np.concatenate(raw)})

    def p_annual(s, x0, y0, w, h):
        An = x["annual"]
        raw = An.to_numpy(dtype=np.float64)
        A = 100 * raw
        A[np.isnan(A)] = 0
        ny, k = A.shape
        p = _ana_panel(s, x0, y0, w, h, (0.5, ny + 0.5), (_jl_min(0.0, _jl_minimum(A)), _jl_max(0.0, _jl_maximum(A))),
                       title="Jahresrenditen", ylab="Rendite (%)", xticks=list(range(1, ny + 1)),
                       xlabels=[str(r) for r in An.index])
        bw = 0.8 / k
        for i in range(1, ny + 1):
            for j in range(1, k + 1):
                xl = i - 0.4 + (j - 1) * bw
                _ana_rect(s, p, xl, 0.0, xl + bw, A[i - 1, j - 1], fill=cols[j - 1])
        _ana_hline(s, p, 0.0, col="grey", dash="")
        d = {"year": np.array([int(r) for r in An.index], dtype=np.int64)}
        for j, c in enumerate(An.columns):
            d[str(c)] = raw[:, j].copy()
        data["annual"] = pd.DataFrame(d)

    def p_monthly(s, x0, y0, w, h):
        sv = list(np.ravel(np.asarray(series, dtype=object)))[0] if isinstance(series, (list, tuple, np.ndarray)) else series
        nm = sv if isinstance(sv, str) else nms[int(float(sv)) - 1]
        Mf = x["monthly"][nm]
        raw = Mf.to_numpy(dtype=np.float64)[:, :12]
        M = 100 * raw
        fin = M[np.isfinite(M)]
        lim = 1.0 if fin.size == 0 else _jl_maximum(np.abs(fin))
        if lim == 0:                           # seit 1.6.5: ohne Monatsänderung wie ohne Werte
            lim = 1.0
        pal = _ana_ramp(["#B5562B", "#F7F3EE", "#2C6E9B"], 41)
        ny = M.shape[0]
        p = _ana_panel(s, x0, y0, w, h, (0.5, 12.5), (0.5, ny + 0.5), title="Monatsrenditen: %s" % nm,
                       xticks=list(range(1, 13)), xlabels=_MONATE_KURZ, yticks=list(range(1, ny + 1)),
                       ylabels=[str(r) for r in Mf.index])
        yy, mm, vv = [], [], []
        for i in range(1, ny + 1):
            for j in range(1, 13):
                v = float(M[i - 1, j - 1])
                if not math.isfinite(v):
                    continue
                c = pal[min(max(int(round((v + lim) / (2 * lim) * 40)) + 1, 1), 41) - 1]
                _ana_rect(s, p, j - 0.5, i - 0.5, j + 0.5, i + 0.5, fill=c)
                if ny <= 30:
                    _ana_text(s, p, j, i, _sp("%.1f", v), size=7)
                yy.append(int(Mf.index[i - 1]))
                mm.append(j)
                vv.append(float(raw[i - 1, j - 1]))
        data["monthly"] = pd.DataFrame({"year": np.array(yy, dtype=np.int64), "month": np.array(mm, dtype=np.int64),
                                        "return": np.array(vv, dtype=np.float64)})

    s = _AnaSvg(1100 if type == "overview" else 900, 760 if type == "overview" else 520)
    if type == "overview":
        p_growth(s, 0, 0, 550, 380)
        p_dd(s, 550, 0, 550, 380)
        p_roll(s, 0, 380, 550, 380)
        p_annual(s, 550, 380, 550, 380)
    else:
        {"growth": p_growth, "drawdown": p_dd, "rolling": p_roll, "annual": p_annual,
         "monthly": p_monthly}[type](s, 0, 0, 900, 520)
    return _ana_svg_done(s), data


from ._iau_svg import _plot_method  # noqa: E402

SimLevAnalysis.plot = _plot_method(_plot_analysis, "SimLevAnalysis")


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["result_analysis", "SimLevAnalysis", "_da_drawdowns", "_da_rf"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_deep_analysis import _to_date_days  # noqa: E402
from ._ind_deep_analysis import _message, _s, _sp  # noqa: E402
