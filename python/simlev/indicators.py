"""Indikatorbibliothek (seit 1.6.6: Gerüst und Durchstich: Bausteine und Glättung,
``indicator_quantile``, ``indicator_correlation``, ``indicator_regression``: Momentum, Volatilität, Bänder,
Stopps, ``indicator_distance`` … ``indicator_stop``: Trend, Regime, Drawdown, ``indicator_sar``,
``_ichimoku``, ``_aroon``, ``_adx``, ``_efficiency``, ``_drawdown``, ``_sharpe``; Gegenstück zu ``r/R/indicators.R``).

Familie ``indicator_*``: Indikatoren auf Schlusskursen nach dem Erfinder, gerechnet auf
Handelstagen im gemeinsamen Kern ``core/indicator_core_impl.h`` (``_ext.ind_mask``, ``_ext.ind_run``).
Dieses Modul rechnet nichts: ``_ind_call`` prüft die Argumente gegen die Spezifikation ``IND_SPEC``
(``_indicators_spec.py``, erzeugt aus ``core/indikatoren.tsv``) in fester Reihenfolge (gleiche erste Meldung wie R
und Julia), setzt ``None`` als NaN-Platz, erkennt die Eingabeform (Vektor bzw. ``data`` + ``columns``), gibt die
Hinweise aus und baut die Ausgabe (``numpy``-Vektor bzw. ``DataFrame`` mit Spalten ``<spalte>`` oder
``<spalte>.<ausgabe>`` und ``attrs["filled"]``).
"""
from __future__ import annotations

import math
from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _ext
from ._indicators_spec import IND_SPEC
from ._pruefen import (chk_bool1, chk_choice, chk_cols, chk_df, chk_fmt, chk_int1, chk_msg, chk_name1, chk_num1,
                       chk_scalar, chk_stop)
from ._util import _message
from .data_prep import _as_numeric, _days, _e5_data_dates, _e5_names, _e5_numcols
from .signals import _isna1, _sig_win, _sig_x

__all__ = ["indicator_adx", "indicator_aroon", "indicator_atr", "indicator_bands", "indicator_cci",
           "indicator_connors_rsi", "indicator_correlation", "indicator_distance", "indicator_drawdown",
           "indicator_efficiency", "indicator_ichimoku", "indicator_ma", "indicator_macd", "indicator_quantile",
           "indicator_regression", "indicator_roc", "indicator_rolling", "indicator_rsi", "indicator_sar",
           "indicator_schaff", "indicator_sharpe", "indicator_stochastic", "indicator_stop", "indicator_trix",
           "indicator_tsi", "indicator_volatility", "series_trading_days"]

_MASK = {"vektor": 0, "auto": 1, "filled": 2, "all": 3}
_TD = ("auto", "filled", "all")


class _Ergaenzt(np.ndarray):
    """Ergänztes ``filled`` einer Spalte ohne Eintrag (R: Attribut ``ergaenzt``)."""


def _filled(data, col, day=None):
    """Attribut ``filled`` der Tabelle für eine Spalte (bool, eine Zeile je Zeile) oder ``None``. Mit ``day``
    (Tagesnummern der Zeilen; nur für den Modus "auto") seit 1.6.6 auch für eine Spalte ohne Eintrag in einem
    vorhandenen ``filled`` (z. B. aus ``series_align_macro()``): alle Werktage zählen, Samstage und Sonntage nicht (nur
    bei Kalendertagsdaten mit Sonntagszeilen, sonst alle Zeilen); Ergebnis dann vom Typ ``_Ergaenzt`` (R ``.ind_filled``)."""
    f = data.attrs.get("filled") if isinstance(data, pd.DataFrame) else None
    if not isinstance(f, pd.DataFrame) or len(f) != len(data):
        return None
    if col not in [str(c) for c in f.columns]:
        if day is None or len(day) != len(data) or not len(data):
            return None
        dv = np.asarray(day, dtype=np.float64)
        with np.errstate(invalid="ignore"):
            w = np.mod(np.floor(dv) + 4, 7)                  # 0 Sonntag … 6 Samstag
        ok = ~np.isnan(w)
        v = (ok & ((w == 0) | (w == 6))) if bool(np.any(w[ok] == 0)) else np.zeros(len(dv), dtype=bool)
        return v.view(_Ergaenzt)
    v = f[col]
    if v.dtype != bool:
        return None
    return v.to_numpy(dtype=bool)


def _spalte_maske(fn, col, xv, data, day, trading_days):
    """Handelstage einer Spalte einer Tabelle mit den Hinweisen der Stufen (R ``.ind_spalte_maske``): Rückgabe
    (Maske, Zähler, ppy)."""
    f = _filled(data, col, day if trading_days == "auto" else None)
    if trading_days == "filled" and f is None:
        chk_stop("i1a.filled_fehlt", fn, col)
    mask, cn, ppy = _mask(xv, None if trading_days == "all" else f, day, _MASK[trading_days])
    if cn[0] > 0:
        _message(chk_msg("bs.hinweis_filled_spalte" if isinstance(f, _Ergaenzt) else "i1a.hinweis_filled", fn, col,
                         cn[0]))
    if cn[1] > 0:
        _message(chk_msg("i1a.hinweis_wochenende", fn, col, cn[1]))
    if cn[2] > 0:
        _hinweis_werktage(fn, col, cn[2], day)
    return mask, cn, ppy


def _hinweis_werktage(fn, col, k, day):
    """Hinweis zu Werktagen mit unverändertem Kurs (Stufe 3; R ``.ind_hinweis_werktage``): seit 1.6.6 bei mehr als 5 %
    der Werktage ein eigener Hinweis auf eine ruhige Reihe."""
    w = np.mod(np.floor(np.asarray(day, dtype=np.float64)) + 4, 7)
    nw = int(np.count_nonzero((w >= 1) & (w <= 5)))
    if 20 * k > nw:
        _message(chk_msg("bs.hinweis_ruhig", fn, col, k, nw))
    else:
        _message(chk_msg("i1a.hinweis_wiederholt", fn, col, k))


def _mask(x, filled, day, mode):
    """Handelstage aus dem Kern: (Maske int32 bzw. ``None`` bei mode 0 = Vektor, Zähler, ppy)."""
    m = x.size
    mask = None if mode == _MASK["vektor"] else np.empty(m, dtype=np.int32)
    cnt = np.empty(5)
    ppy = np.empty(1)
    _ext.ind_mask(np.ascontiguousarray(x, dtype=np.float64),
                  None if filled is None else np.ascontiguousarray(filled, dtype=np.int32),
                  None if day is None else np.ascontiguousarray(day, dtype=np.float64), mode, mask, cnt, ppy)
    return mask, [int(c) for c in cnt], float(ppy[0])


def _run(fam, mid, x, mask, day, par, nout, k=1):
    """Kernaufruf; Ergebnis (m x nout als Sicht auf einen Puffer, info). Seit 1.6.6 nehmen die Aufrufer
    eine Ausgabe als Sicht ``out[:, 0]`` ohne Kopie und eine Reihe ohne ``np.concatenate``."""
    m = x.size // k
    out = np.empty(m * nout)
    info = np.empty(4)
    with np.errstate(invalid="ignore"):
        _ext.ind_run(fam, mid, np.ascontiguousarray(x, dtype=np.float64), k,
                     None if mask is None else np.ascontiguousarray(mask, dtype=np.int32),
                     None if day is None else np.ascontiguousarray(day, dtype=np.float64),
                     np.asarray(par, dtype=np.float64), nout, out, info)
    return out.reshape((nout, m)).T, info


def _arg(v, A, j, fn, a):
    """Wert eines Arguments als Zahl im Parameterfeld (Prüfung mit den Meldungen der Tabelle eingabe)."""
    lo, hi = A["lo"][j], A["hi"][j]
    t = A["typ"]
    if t == "ganz":
        # seit 1.6.6: mit oberer Grenze (poles) gleich die Meldung "ganze Zahl von lo bis hi"
        v = chk_int1(v, fn, a, lo=lo, hi=hi) if math.isfinite(hi) else _sig_win(v, fn, a, lo=lo)
        return float(v)
    if t == "zahl":
        v = chk_num1(v, fn, a, lo=lo if math.isfinite(lo) else None, hi=hi if math.isfinite(hi) else None,
                     lo_open=A["lo_offen"][j], hi_open=A["hi_offen"][j])
        return float(v)
    if t == "wahr":
        return 1.0 if chk_bool1(v, fn, a) else 0.0
    if t == "auswahl":
        v = chk_choice(v, fn, a, A["werte"])
        return float(A["werte"].index(v) + 1)
    raise RuntimeError("interner Fehler: %s: Typ %s von %s" % (fn, t, a))


def _reihe(v, fn, a, data, m):
    """Zweite Reihe (Argument vom Typ reihe, z. B. ``y``; seit 1.6.6): bei einer Tabelle der Name einer Kursspalte von
    ``data``, bei einem Vektor Zahlen gleicher Länge wie ``x`` (Prüfung wie ``_sig_x``); Rückgabe Name bzw. Zahlen."""
    if data is not None:
        v = chk_name1(v, fn, a)
        chk_cols(data, [v], fn)
        _e5_numcols(data, [v], fn)
        return v
    bad = isinstance(v, (pd.DataFrame, Mapping, str, bytes)) or (isinstance(v, np.ndarray) and v.ndim > 1)
    if not bad:
        vals = None
        if isinstance(v, pd.Series):
            if isinstance(v.dtype, pd.CategoricalDtype):
                chk_stop("faktor", fn, a)
            elif v.dtype.kind not in "fiu":
                vals = list(v.to_numpy(dtype=object))
        elif isinstance(v, np.ndarray):
            if v.dtype.kind not in "fiu":
                vals = list(v.ravel())
        elif isinstance(v, (list, tuple)):
            vals = list(v)
        else:
            vals = [v]
        if vals is not None:
            bad = not all(_isna1(e) or (isinstance(e, (int, float, np.integer, np.floating))
                                        and not isinstance(e, (bool, np.bool_))) for e in vals)
    if bad:
        chk_stop("zahlen", fn, a)
    yv = _as_numeric(v)
    if yv.size != m:
        chk_stop("laenge", fn, a, m)
    return yv


def _positiv(v, fn, was, spalte=False):
    """Kurse > 0 an den endlichen Werten (Logarithmus; seit 1.6.6, Sonderfallliste A7, 4.8)."""
    f = v[np.isfinite(v)]
    if (f <= 0).any():
        chk_stop("i1b.kurs_positiv_spalte" if spalte else "i1b.kurs_positiv", fn, was)


def _wert(sp, par, a, j):
    """Seit 1.6.6: Wert eines Arguments aus dem Parameterfeld (gesetzt) oder Standard der Methode j; ``None`` ohne beides
    (R ``.ind_wert``)."""
    A = sp["args"].get(a)
    if A is None or not A["gilt"][j]:
        return None
    v = par[A["platz"] - 1]
    if not math.isnan(v):
        return A["werte"][int(v) - 1] if A["typ"] == "auswahl" else v
    s = A["std"][j]
    if s is None:
        return None
    return float(s) if A["typ"] in ("ganz", "zahl") else s


def _gesetzt(sp, par, a):
    A = sp["args"].get(a)
    return A is not None and not math.isnan(par[A["platz"] - 1])


def _regeln_i2(fn, sp, j, wahl, par, tab):
    """Seit 1.6.6: Regeln zwischen Argumenten (Reihenfolge wie R ``.ind_regeln_i2``)."""
    def w(a):
        return _wert(sp, par, a, j)
    if fn in ("indicator_macd", "indicator_schaff") and not (w("fast") < w("slow")):
        chk_stop("i2.fast_slow", fn)
    if fn == "indicator_roc":
        if _gesetzt(sp, par, "skip") and not (w("skip") < w("n")):
            chk_stop("i2.skip_n", fn)
        u = w("unit")
        if not tab and u == "months":                 # "days" zählt Handelstage
            chk_stop("i2.roc_unit_vektor", fn, u)
    if fn == "indicator_stochastic" and wahl == "williams" and w("smooth_k") != 1:
        chk_stop("i2.williams_glatt", fn)
    if fn in ("indicator_distance", "indicator_bands") and sp["args"]["ma"]["gilt"][j]:
        ma = w("ma")
        if _gesetzt(sp, par, "v") and ma not in ("tillson_gd", "tillson"):
            chk_stop("i2.v_ma", fn, ma)
        S = IND_SPEC["indicator_ma"]
        lo = S["args"]["n"]["lo"][S["methoden"].index(ma)]
        n = w("n")
        if n is not None and n < lo:
            chk_stop("i2.ma_n", fn, ma, chk_fmt(lo))


def _pos_i2(fn, wahl):
    """Seit 1.6.6: Methoden, die mit Verhältnissen oder Logarithmen der Kurse rechnen (Sonderfallliste A7)."""
    return {"indicator_distance": wahl in ("return", "ratio"), "indicator_macd": wahl == "percent",
            "indicator_trix": True, "indicator_roc": wahl in ("return", "log", "sign"),
            "indicator_connors_rsi": True, "indicator_volatility": wahl in ("close", "ewma"),
            "indicator_atr": wahl == "natr", "indicator_bands": wahl == "envelope"}.get(fn, False)


def _positiv_i2(v, fn, was, spalte=False):
    f = v[np.isfinite(v)]
    if (f <= 0).any():
        chk_stop("i2.kurs_positiv_spalte" if spalte else "i2.kurs_positiv", fn, was)


def _choice_std(x, choices):
    """R-Standard ``c(...)`` bzw. Tupel aller Werte = erster Wert."""
    if isinstance(x, (list, tuple)) and len(x) == len(choices) and all(isinstance(v, str) for v in x) and \
            tuple(x) == tuple(choices):
        return choices[0]
    return x


def _logical(t, m):
    """``trading``: Wahrheitswerte ohne NA, Länge m (R: logischer Vektor; ein einzelner Wert wie ein Vektor der Länge 1,
    wie R ``c(x)``)."""
    if isinstance(t, (bool, np.bool_)):
        t = np.array([t], dtype=bool)
    if isinstance(t, np.ndarray) and t.ndim == 0:
        t = t.reshape(1)
    if isinstance(t, pd.Series):
        if t.dtype != bool:
            return None
        t = t.to_numpy()
    if isinstance(t, (list, tuple)):
        if not all(isinstance(v, (bool, np.bool_)) for v in t):
            return None
        t = np.array(t, dtype=bool)
    if not isinstance(t, np.ndarray) or t.dtype != bool or t.ndim != 1 or t.size != m:
        return None
    return t


def _ind_call(fn, x, wahl, vals, trading=None, data=None, columns=None, trading_days=_TD):
    sp = IND_SPEC[fn]
    # 1. Eingabeform: Tabelle (erstes Argument oder data) mit columns, sonst Vektor x
    if isinstance(x, pd.DataFrame):
        if data is not None:
            chk_stop("i1a.x_data", fn)
        data, x = x, None
    tab = data is not None
    if tab:
        if x is not None:
            chk_stop("i1a.x_data", fn)
        chk_df(data, fn, "data")
        if columns is None:
            chk_stop("i1a.columns", fn)
        columns = _e5_names(columns, fn, "columns")
        if len(set(columns)) != len(columns):
            chk_stop("e1.doppelt", fn, "columns")
        chk_cols(data, ["date"] + columns, fn)
        _e5_numcols(data, columns, fn)
        if trading is not None:
            chk_stop("i1a.trading_tabelle", fn)
    else:
        if x is None:
            chk_stop("fehlt", fn, "x")
        _sig_x(x, fn)
        if columns is not None:
            chk_stop("i1a.columns_vektor", fn)
    # 2. Auswahl (nur umgesetzte Methoden)
    ms = [m for m, u in zip(sp["methoden"], sp["umgesetzt"]) if u]
    if sp["auswahl"] is None:
        wahl = sp["methoden"][0]
    else:
        if wahl is None:
            if sp["auswahl_std"] is None:
                chk_stop("fehlt", fn, sp["auswahl"])
            wahl = sp["auswahl_std"]
        else:
            wahl = _choice_std(wahl, ms)
        wahl = chk_choice(wahl, fn, sp["auswahl"], ms)
    j = sp["methoden"].index(wahl)
    # 3. Argumente in der Reihenfolge der Plätze
    ema_lambda = fn == "indicator_ma" and wahl == "ema" and vals.get("lambda") is not None
    par = [math.nan] * len(sp["args"])
    reihen = {}
    for a, A in sp["args"].items():
        v = vals.get(a)
        if v is None:
            if A["pflicht"][j]:
                chk_stop("fehlt", fn, a)
            continue
        if not A["gilt"][j]:
            chk_stop("i1a.arg_methode", fn, a, sp["auswahl"], wahl)
        if A["typ"] == "reihe":
            reihen[a] = _reihe(v, fn, a, data, None if tab else _as_numeric(x).size)
            par[A["platz"] - 1] = 1.0
            continue
        par[A["platz"] - 1] = _arg(v, A, j, fn, a)
    if ema_lambda:
        st = "sma" if vals.get("start") is None else chk_scalar(vals["start"])
        if st == "first" and vals.get("n") is not None:
            chk_stop("i1a.lambda_first", fn)
    if fn == "indicator_ma" and wahl == "zlema" and vals.get("zlema_form") is not None and \
            chk_scalar(vals["zlema_form"]) == "fractional_lag" and vals.get("start") is not None and \
            chk_scalar(vals["start"]) == "first":
        chk_stop("i1b.zlema_first", fn)
    if fn == "indicator_sar" and _wert(sp, par, "af_start", j) > _wert(sp, par, "af_max", j):
        chk_stop("i3a.af_max", fn)
    _regeln_i2(fn, sp, j, wahl, par, tab)
    from .indicators_ehlers import _regeln_i3b   # seit 1.6.6 (Regeln mit den Meldungen i3b.*)
    _regeln_i3b(fn, sp, j, wahl, par)
    from . import indicators_persistence as _i3c        # seit 1.6.6 (Regeln, mehrere Spalten)
    _i3c._regeln_i3c(fn, sp, j, wahl, par, tab, columns)
    mit_pos = _pos_i2(fn, wahl)
    mit_ppy = "ppy" in sp["args"] and sp["args"]["ppy"]["gilt"][j] and vals.get("ppy") is None
    mit_log = fn == "indicator_regression" and (wahl == "clenow" or (vals.get("log") is not None and
                                                                      bool(chk_scalar(vals["log"]))))
    kurs = _KURSART.get(fn)
    # 4. Handelstage
    trading_days = chk_choice(_choice_std(trading_days, _TD), fn, "trading_days", _TD)
    fam, mid, aus = sp["fam"], sp["ids"][j], sp["ausgaben"][j]
    k = 1 + len(reihen)
    if not tab:
        if trading_days == "filled":
            chk_stop("i1a.filled_vektor", fn)
        xv = _as_numeric(x)
        mask = None
        if trading is not None:
            mask = _logical(trading, xv.size)
            if mask is None:
                chk_stop("i1a.trading", fn)
        if mit_ppy:
            chk_stop("i1a.ppy_fehlt", fn)
        if mit_log:
            _positiv(xv, fn, "x")
            for a, yv in reihen.items():
                _positiv(yv, fn, a)
        if kurs is not None:
            _kurs(xv, fn, kurs)
        if mit_pos:
            _positiv_i2(xv, fn, "x")
        if trading is None and trading_days == "auto":
            _, cn, _ = _mask(xv, None, None, _MASK["vektor"])
            w = cn[4]
            if w >= 4 and 5 * cn[3] >= 4 * w:
                _message(chk_msg("i1a.hinweis_muster", fn, cn[3], w))
        if mask is not None and k > 1:
            mask = np.tile(mask, k)
        out, info = _run(fam, mid, np.concatenate([xv] + list(reihen.values())) if reihen else xv, mask, None, par,
                         len(aus), k)
        if xv.size and info[1] < info[0] and np.isnan(out).all():      # billiger Vergleich zuerst (seit 1.6.6)
            _message(chk_msg("i1a.hinweis_na", fn, int(info[0]), int(info[1])))
        if info[3] > 0:
            _message(chk_msg(_flach_msg(fn, wahl, False), fn, int(info[3])))
        if len(aus) == 1:
            return out[:, 0]
        return pd.DataFrame({k: out[:, i] for i, k in enumerate(aus)})
    # Tabelle: je Spalte Maske (Stufen mit Hinweisen), Rechnung, Ausgabe mit attrs["filled"]
    if sp["eingabe"] == "multi":                         # seit 1.6.6
        return _i3c._multi(fn, sp, j, par, data, columns, trading_days)
    nr = len(data)
    day = _days(_e5_data_dates(data, fn, fn + ": data$date")) if nr else np.empty(0)
    res = {"date": data["date"].to_numpy()}
    fl = {}

    def maske(col):
        xv = _as_numeric(data[col])
        mask, _, ppy = _spalte_maske(fn, col, xv, data, day, trading_days)
        return xv, mask, ppy

    # zweite Reihe (y): Spalte von data, Maske und Hinweise einmal vor den Kursspalten; Handelstage = Schnitt (A4)
    ry = []
    for cy in reihen.values():
        yv, ym, _ = maske(cy)
        if mit_log:
            _positiv(yv, fn, cy, spalte=True)
        ry.append((yv, ym))
    for col in columns:
        xv, mask, ppy = maske(col)
        if mit_log:
            _positiv(xv, fn, col, spalte=True)
        if kurs is not None:
            _kurs(xv, fn, kurs, col)
        if mit_pos:
            _positiv_i2(xv, fn, col, spalte=True)
        if mit_ppy and math.isnan(ppy):
            chk_stop("i1a.ppy_unbestimmt", fn, col)
        hd = mask != 0
        for _, ym in ry:
            hd = hd & (ym != 0)
        if ry:
            out, info = _run(fam, mid, np.concatenate([xv] + [yv for yv, _ in ry]),
                             np.concatenate([mask] + [ym for _, ym in ry]), day, par, len(aus), k)
        else:
            out, info = _run(fam, mid, xv, mask, day, par, len(aus), k)
        if nr and info[1] < info[0] and np.isnan(out).all():
            _message(chk_msg("i1a.hinweis_na_spalte", fn, col, int(info[0]), int(info[1])))
        if info[3] > 0:
            _message(chk_msg(_flach_msg(fn, wahl, True), fn, col, int(info[3])))
        nm = [col] if len(aus) == 1 else ["%s.%s" % (col, a) for a in aus]
        for i, kk in enumerate(nm):
            res[kk] = out[:, i] if len(aus) == 1 else out[:, i].copy()
            fl[kk] = ~hd
    df = pd.DataFrame(res)
    df.attrs["filled"] = pd.DataFrame(fl)
    return df


def indicator_ma(x=None, *, n=None,
                 method=("sma", "wma", "alma", "ema", "wilder", "dema", "tema", "tillson_gd", "tillson", "hma", "zlema",
                         "median"),
                 lambda_=None, start=None, v=None, offset=None, sigma=None, zlema_form=None, trading=None, data=None,
                 columns=None, trading_days=("auto", "filled", "all"), **kwargs):
    """Gleitende Mittel (Indikatorbibliothek; R ``indicator_ma``).

    ``method``: ``"sma"`` (einfaches Mittel, Standard), ``"wma"`` (linear gewichtet), ``"alma"`` (Legoux und
    Kouzis-Loukas: Gauß-Gewichte mit ``offset`` und ``sigma``), ``"ema"`` (exponentiell, Gewicht ``2/(n+1)`` bzw.
    ``1 - lambda``), ``"wilder"`` (Gewicht ``1/n``, gerechnet als ``lambda = 1 - 1/n``; damit gleich
    ``method="ema", lambda_=1 - 1/n`` Bit für Bit), ``"dema"`` (``2 E1 - E2``), ``"tema"`` (``3 E1 - 3 E2 + E3``,
    Mulloy), ``"tillson_gd"`` (``(1 + v) E1 - v E2``; mit ``v = 1`` Bit für Bit ``"dema"``), ``"tillson"`` (T3,
    Tillsons Koeffizientenform mit sechs EMAs), ``"hma"`` (Hull: ``WMA(2 WMA(x, n // 2) - WMA(x, n),
    floor(sqrt(n)))``), ``"zlema"`` (``zlema_form="integer_lag"``: ``EMA(2 x_t - x_{t-L})`` mit
    ``L = (n - 1) // 2``; ``"fractional_lag"``: Verzögerung ``(n + 1) / 2`` linear interpoliert, Start mit dem
    Mittel der ersten ``n`` Kurse, wie TTR) oder ``"median"`` (wie :func:`indicator_quantile` mit
    ``stat="median"``). Hier ``E1 = EMA(x)``, ``E2 = EMA(E1)`` usw. ``n`` Fenster in Handelstagen; ``lambda``
    (nur ``"ema"``, als ``lambda_`` oder ``**{"lambda": …}``) Gewicht des Vorwerts ``0 < lambda < 1``; ``start``
    (Methoden mit EMA): ``"sma"`` (jede EMA startet mit dem Mittel der ersten ``n`` gültigen Werte ihrer Eingabe)
    oder ``"first"`` (mit ihrem ersten Wert); mit ``lambda`` und ``start="first"`` entfällt ``n`` (auch sein
    Standard); ``"fractional_lag"`` startet nur mit ``"sma"``. ``v`` Volumenfaktor (``"tillson_gd"``,
    ``"tillson"``), ``offset`` in ``[0, 1]`` und ``sigma > 0`` (``"alma"``). Bei ``n = 1`` liefern
    ``"tillson_gd"`` und ``"tillson"`` ``x`` unverändert.

    Eingabe: Vektor ``x`` (Liste, ``numpy``-Feld, ``Series``) mit optionaler Maske ``trading`` (Wahrheitswerte,
    ``True`` = Handelstag, z. B. aus :func:`series_trading_days`), oder eine Tabelle (``x`` oder ``data``,
    ``DataFrame`` mit ``date``) mit ``columns`` (Pflicht) und ``trading_days`` (``"auto"``: Attribut ``filled``,
    sonst bei Kalendertagsdaten, d. h. mit Sonntagszeilen, Wochenend- und Werktage mit unverändertem Kurs; ohne
    Sonntagszeilen, auch mit Samstagen, alle Zeilen; ``"filled"``; ``"all"``).
    Rechnung nur auf Handelstagen, an den übrigen Zeilen der Vorwert; jeder nicht endliche Wert beendet einen
    Abschnitt (NA), danach läuft die Rechnung neu an. Ergebnis: ``numpy``-Vektor bzw. ``DataFrame`` mit ``date``
    und einer Spalte je Kursspalte, ``attrs["filled"]`` = keine Handelstage. Hinweise kommen bei einem Vektor ohne
    ``trading``, der nach Kalendertagsdaten aussieht (mindestens 4 Wochen, in
    mindestens 80 % davon zwei unveränderte Kurse im Wochenrhythmus); bei einer Tabelle je Stufe mit der Zahl der
    Zeilen,
    bei Werktagen mit unverändertem Kurs über 5 % der Werktage als Hinweis auf eine ruhige Reihe (Zins, Geldmarkt,
    gerundeter Kurs).

    Standards je Methode (Wert des Erfinders, sonst TTR, sonst TA-Lib;
    ohne alle drei Pflicht):

    .. indikatoren.tsv: Beginn indicator_ma
    method        n                       lambda  start                      v               offset           sigma         zlema_form                         Quelle
    ------------  ----------------------  ------  -------------------------  --------------  ---------------  ------------  ---------------------------------  ------------------------------------------------------
    "sma"         10 (TTR)                –       –                          –               –                –             –                                  Katalog §5.A; Bestand roll_mean_core
    "wma"         10 (TTR)                –       –                          –               –                –             –                                  Katalog §5.A
    "alma"        9 (Erfinder)            –       –                          –               0.85 (Erfinder)  6 (Erfinder)  –                                  Legoux & Kouzis-Loukas 2009
    "ema"         10 (TTR)                None    "sma" (eigene Festlegung)  –               –                –             –                                  Katalog §5.A (Rechenfolge wie signal_ema)
    "wilder"      10 (TTR)                –       "sma" (eigene Festlegung)  –               –                –             –                                  Wilder 1978 (Katalog §5.A); = ema mit lambda = 1 − 1/n
    "dema"        10 (TTR)                –       "sma" (eigene Festlegung)  –               –                –             –                                  Mulloy 1994
    "tema"        30 (TA-Lib)             –       "sma" (eigene Festlegung)  –               –                –             –                                  Mulloy 1994
    "tillson_gd"  10 (TTR)                –       "sma" (eigene Festlegung)  1 (TTR)         –                –             –                                  Tillson 1998
    "tillson"     5 (Erfinder)            –       "sma" (eigene Festlegung)  0.7 (Erfinder)  –                –             –                                  Tillson 1998 (Koeffizientenform, Formelblatt §1.25)
    "hma"         20 (TTR)                –       –                          –               –                –             –                                  Hull 2005
    "zlema"       10 (eigene Festlegung)  –       "sma" (eigene Festlegung)  –               –                –             "integer_lag" (eigene Festlegung)  Formelblatt §1.26
    "median"      10 (TTR)                –       –                          –               –                –             –                                  Skizze §1 #5 (Kernweg von indicator_quantile)

    Bereiche: n: ganze Zahl ≥ 1 (sma, wma, alma, ema, wilder, dema, tema, tillson_gd, tillson, zlema, median); ganze Zahl ≥ 2 (hma); lambda: Zahl > 0 und < 1; start: einer von "sma", "first"; v: Zahl; offset: Zahl ≥ 0 und ≤ 1; sigma: Zahl > 0; zlema_form: einer von "integer_lag", "fractional_lag".
    .. indikatoren.tsv: Ende indicator_ma

    Laufzeit: Die meisten Kerne rechnen je Zeile in fester Zeit (gleitende Summe und Mittel, EMA-Arten, Minimum
    und Maximum über eine monotone Schlange, Quantile in O(log n)). Einige Kennzahlen rechnen jedes Fenster neu, ihr
    Aufwand wächst mit Zeilen mal Fenster: ``indicator_ma`` mit ``"wma"``, ``"hma"`` und ``"alma"``,
    ``indicator_rolling`` mit
    ``"var"``, ``"sd"`` und ``"zscore"``, ``indicator_sharpe``, ``indicator_variance_ratio``, ``indicator_drawdown`` mit
    ``"max"`` und ``"ulcer"``, ``indicator_regression``, ``indicator_cci`` und ``indicator_cog``. Das ist gewollt: So
    summieren sich keine Rundungsfehler über die Reihe auf, und ein konstantes Fenster ergibt z. B. genau die Streuung 0
    (zwei Durchgänge je Fenster). Zehn Jahre Tagesdaten (2 520 Zeilen) mit ``n = 252`` kosten 1 bis 5 ms je Reihe; bei
    100 000 Zeilen und ``n = 2500`` sind es bis rund 2 s (z. B. ``indicator_sharpe`` 1,9 s,
    ``indicator_rolling(stat = "sd")`` 0,4 s; gemessen auf einem Rechner mit zwei Kernen).

    Verhältnis zu ``signal_sma``/``signal_ema``: die Signale rechnen ihre Mittel mit demselben Kern auf denselben
    Handelstagen, mit einer Tabelle (``data``, ``column``) wie hier, mit einem Vektor auf allen Zeilen bzw. den
    Handelstagen aus ``trading``. ``signal_sma(data=d, column="x", n=200)`` vergleicht den Kurs also mit
    ``indicator_ma(d, n=200, columns="x")``.
    """
    if "lambda" in kwargs:
        lambda_ = kwargs.pop("lambda")
    if kwargs:
        raise TypeError("indicator_ma() got an unexpected keyword argument '%s'" % next(iter(kwargs)))
    return _ind_call("indicator_ma", x, method, {"n": n, "lambda": lambda_, "start": start, "v": v, "offset": offset,
                                                 "sigma": sigma, "zlema_form": zlema_form},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)


def indicator_rolling(x=None, *, n=None, stat=None, sample=None, cumulative=None, trading=None, data=None,
                      columns=None, trading_days=("auto", "filled", "all")):
    """Rollierende Fensterstatistik (Indikatorbibliothek; R ``indicator_rolling``).

    ``stat`` (Pflicht): ``"sum"``, ``"mean"`` (kompensierte Summe, Neumaier; ``"mean"`` = ``"sum"`` / ``n`` Bit für
    Bit), ``"min"``, ``"max"`` (monotone Schlange, Gleichstand wie R ``min``/``max``), ``"range"`` (``max - min``),
    ``"var"`` (zwei Durchgänge je Fenster), ``"sd"`` (Wurzel aus ``"var"``), ``"zscore"`` (``(x - mean) / sd`` mit
    ``mean`` und ``sd`` der Statistiken; ``sd = 0`` ergibt 0) oder ``"wilder_sum"`` (Wilder: Summe der ersten ``n``
    Werte, danach ``(s - s / n) + x``). ``sample`` (``"var"``, ``"sd"``, Standard ``True``; ``"zscore"``
    Pflicht): ``True`` Teiler ``n - 1``, ``False`` Teiler ``n``. ``n`` Fenster in Handelstagen; davor NA.
    ``cumulative=True`` (nur ``"sum"``, ``"mean"``, ``"min"``, ``"max"``): laufend über alle bisherigen
    Handelstage mit endlichem Wert (ein fehlender Wert macht nur seine Zeile NA), Ergebnis ab dem ``n``-ten Wert.
    Eingabeform, Handelstage, fehlende Werte und Hinweise wie bei :func:`indicator_ma`. Bei ``"var"``, ``"sd"`` und
    ``"zscore"`` wächst der Aufwand mit Zeilen mal Fenster (Laufzeit bei :func:`indicator_ma`).

    Standards je Statistik (Wert des Erfinders, sonst TTR, sonst TA-Lib;
    ohne alle drei Pflicht):

    .. indikatoren.tsv: Beginn indicator_rolling
    stat          n         sample      cumulative  Quelle
    ------------  --------  ----------  ----------  --------------------------------------------------------------------
    "sum"         10 (TTR)  –           None        Katalog G1.1
    "mean"        10 (TTR)  –           None        Katalog G1.1; Bestand roll_mean_core (Neumaier, Neuaufbau alle 4096)
    "min"         10 (TTR)  –           None        Katalog G1.1
    "max"         10 (TTR)  –           None        Katalog G1.1; Bestand roll_max_core (monotone Schlange, zero = 0)
    "range"       10 (TTR)  –           –           Katalog G1.1
    "var"         10 (TTR)  True (TTR)  –           Katalog G1.2; Bestand roll_cov_core (zwei Durchgänge)
    "sd"          10 (TTR)  True (TTR)  –           Katalog G1.2
    "zscore"      Pflicht   Pflicht     –           Katalog G3
    "wilder_sum"  10 (TTR)  –           –           Katalog G1.5, T-1

    Bereiche: n: ganze Zahl ≥ 1 (sum, mean, min, max, range, wilder_sum); ganze Zahl ≥ 2 (var, sd, zscore); sample: True oder False; cumulative: True oder False.
    .. indikatoren.tsv: Ende indicator_rolling
    """
    return _ind_call("indicator_rolling", x, stat, {"n": n, "sample": sample, "cumulative": cumulative},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)


def indicator_quantile(x=None, *, n=None, stat=None, prob=None, constant=None, ties=None, current=None, trading=None,
                       data=None, columns=None, trading_days=("auto", "filled", "all")):
    """Rollierende Ordnungsstatistik (Indikatorbibliothek; R ``indicator_quantile``).

    ``stat`` (Pflicht): ``"median"`` (wie R ``median``), ``"quantile"`` (nur Art 7 wie R ``quantile``, ``prob`` in
    ``[0, 1]``; die Standards ``n = 100`` und ``prob = 0.5`` stammen aus TA-Lib, die Rechenart nicht: TA-Lib
    ``PERCENTILE`` nimmt den nächsten Rang, die Werte stimmen daher nicht mit TA-Lib überein), ``"mad"`` (``constant``
    mal Median der Abstände zum Median, wie R ``mad``) oder ``"percent_rank"``
    (0 bis 100: ``100 (k + h g) / n`` mit ``k`` echt kleineren und ``g`` gleichen Werten; ``ties="half"``
    ``h = 0.5``, ``"below"`` ``h = 0``; ``current="include"`` Fenster mit dem aktuellen Wert, ``"exclude"`` die
    ``n`` Werte davor, wie Connors). Ordnungsstruktur (Fenwick-Baum über die Ränge), je Schritt O(log m); ``-0`` und
    ``+0`` gelten als gleich. Eingabeform, Handelstage, fehlende Werte und Hinweise wie bei :func:`indicator_ma`.

    Standards je Statistik (Wert des Erfinders, sonst TTR, sonst TA-Lib;
    ohne alle drei Pflicht):

    .. indikatoren.tsv: Beginn indicator_quantile
    stat            n             prob          constant      ties               current               Quelle
    --------------  ------------  ------------  ------------  -----------------  --------------------  -----------------
    "median"        10 (TTR)      –             –             –                  –                     Katalog G1.4
    "quantile"      100 (TA-Lib)  0.5 (TA-Lib)  –             –                  –                     Katalog G5; Art 7
    "mad"           10 (TTR)      –             1.4826 (TTR)  –                  –                     Katalog G1.4
    "percent_rank"  260 (TTR)     –             –             "half" (Lehrbuch)  "include" (Lehrbuch)  Katalog G4

    Bereiche: n: ganze Zahl ≥ 1; prob: Zahl ≥ 0 und ≤ 1; constant: Zahl > 0; ties: einer von "half", "below"; current: einer von "include", "exclude".
    .. indikatoren.tsv: Ende indicator_quantile
    """
    return _ind_call("indicator_quantile", x, stat, {"n": n, "prob": prob, "constant": constant, "ties": ties,
                                                     "current": current},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)


def indicator_correlation(x=None, *, y=None, output=("cor", "cov"), n=None, trading=None, data=None, columns=None,
                          trading_days=("auto", "filled", "all")):
    """Rollierende Korrelation und Kovarianz (Indikatorbibliothek; R ``indicator_correlation``).

    ``y`` (Pflicht): Vergleichsreihe, bei einem Vektor ``x`` Zahlen gleicher Länge, bei einer Tabelle der Name einer
    Kursspalte von ``data``. ``output``: ``"cor"`` (Pearson, Standard; auf ``[-1, 1]`` begrenzt; eine im Fenster
    konstante Reihe ergibt NA) oder ``"cov"`` (Stichprobe, Teiler ``n - 1``, wie R ``cov``). Zwei Durchgänge je
    Fenster wie die Varianz von :func:`indicator_rolling`. Handelstage: Schnitt der Handelstage beider Reihen; ein
    ``trading`` gilt für beide. Eingabeform, fehlende Werte und Hinweise wie bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_correlation
    output  y        n         Quelle
    ------  -------  --------  ------------
    "cor"   Pflicht  10 (TTR)  Katalog G1.3
    "cov"   Pflicht  10 (TTR)  Katalog G1.3

    Bereiche: y: Zahlenreihe; n: ganze Zahl ≥ 2.
    .. indikatoren.tsv: Ende indicator_correlation
    """
    return _ind_call("indicator_correlation", x, output, {"y": y, "n": n}, trading=trading, data=data,
                     columns=columns, trading_days=trading_days)


def indicator_regression(x=None, *, n=None, output=None, y=None, log=None, ppy=None, trading=None, data=None,
                         columns=None, trading_days=("auto", "filled", "all")):
    """Rollierende lineare Regression (Indikatorbibliothek; R ``indicator_regression``).

    ``output`` (Pflicht): ``"value"`` (``a + b (n - 1)``), ``"forecast"`` (``a + b n``), ``"angle"`` (``atan(b)``
    in Grad), ``"t"`` (t-Wert der Steigung, ``n >= 3``), ``"slope"``, ``"intercept"`` (Wert an der ältesten Zeile),
    ``"r2"`` (Quadrat der Korrelation), ``"cor"`` (gegen die Zeit: Ehlers' CTI, im flachen Fenster der Vorwert, im
    ersten Fenster eines Abschnitts 0) oder ``"clenow"`` (``expm1(ppy b) r2`` auf ``log x``; ``ppy`` Handelstage je
    Jahr, ``None`` = aus den Daten, bei einem Vektor Pflicht). ``y`` (``None`` = gegen die Zeit ``0 … n - 1``):
    Vergleichsreihe wie bei :func:`indicator_correlation`, dann nur ``"t"``, ``"slope"`` (Beta), ``"intercept"``
    (Alpha), ``"r2"`` und ``"cor"``. ``log=True``: Regression der Logarithmen (Kurse > 0). Grenzfälle: flaches
    Fenster: Steigung 0, ``"r2"``/``"t"`` NA, ``"clenow"`` 0; konstantes ``y``: NA. Eingabeform, Handelstage,
    fehlende Werte und Hinweise wie bei :func:`indicator_ma`. Der Aufwand wächst mit Zeilen mal Fenster (Laufzeit bei
    :func:`indicator_ma`).

    Standards je Ausgabe (Wert des Erfinders, sonst TTR, sonst TA-Lib, 213 und 216;
    ohne alle drei Pflicht):

    .. indikatoren.tsv: Beginn indicator_regression
    output       n                       y     log   ppy   Quelle
    -----------  ----------------------  ----  ----  ----  ---------------------------------------------------
    "value"      14 (TA-Lib)             –     None  –     Katalog §5.G (LINEARREG)
    "forecast"   14 (TA-Lib)             –     None  –     Katalog §5.G (TSF)
    "angle"      14 (TA-Lib)             –     None  –     Katalog §5.G (Grad)
    "t"          Pflicht                 None  None  –     Skizze §1.1
    "slope"      14 (TA-Lib)             None  None  –     Skizze §1.1
    "intercept"  14 (TA-Lib)             None  None  –     Skizze §1.1
    "r2"         Pflicht                 None  None  –     Skizze §1.1 (Quadrat der Korrelation)
    "cor"        20 (TTR)                None  None  –     Ehlers 2020 (CTI, Vorwert bei flachem Fenster, 212)
    "clenow"     90 (eigene Festlegung)  –     –     None  Formelblatt §1.24

    Bereiche: n: ganze Zahl ≥ 2 (value, forecast, angle, slope, intercept, r2, cor, clenow); ganze Zahl ≥ 3 (t); y: Zahlenreihe; log: True oder False; ppy: Zahl > 0.
    .. indikatoren.tsv: Ende indicator_regression
    """
    return _ind_call("indicator_regression", x, output, {"n": n, "y": y, "log": log, "ppy": ppy}, trading=trading,
                     data=data, columns=columns, trading_days=trading_days)


# --- Seit 1.6.6: Momentum, Volatilität, Bänder, Stopps ---

def indicator_distance(x=None, *, n=None, unit=None, ma=None, vol_n=None, v=None, trading=None, data=None,
                       columns=None, trading_days=("auto", "filled", "all")):
    """Abstand zum gleitenden Mittel (Indikatorbibliothek; R ``indicator_distance``).

    Abstand des Kurses zu einem gleitenden Mittel (Disparity, BIAS) als Anteil, als Verhältnis oder in
    Schwankungseinheiten, auf Handelstagen. ``n``: Pflicht: Fenster des Mittels in Handelstagen (ganze Zahl ≥ 1; bei
    ``ma = "hma"`` ≥ 2). ``unit``: Pflicht: ``"return"`` (x / MA − 1, Anteil), ``"ratio"`` (x / MA) oder ``"vol"``
    ((x − MA) / σ). ``ma``: Pflicht: Art des Mittels, ein Wert von ``method`` in :func:`indicator_ma`; die übrigen
    Argumente von :func:`indicator_ma` gelten mit ihren Standards. ``vol_n``: Nur ``"vol"``: Fenster der Schwankung
    σ; ``NULL`` (Standard) = ``n``. ``v``: Nur mit ``ma = "tillson_gd"`` oder ``"tillson"``: Volumenfaktor wie in
    :func:`indicator_ma`. ``"return"``: D_t = x_t / MA_t − 1; ``"ratio"``: x_t / MA_t (Kurse > 0, sonst Fehler; ein
    Mittel ≤ 0, möglich bei überschießenden Mitteln wie HMA oder DEMA, ergibt ``NA``). ``"vol"``: (x_t − MA_t) / σ_t
    mit σ_t = EMA der absoluten Kursänderungen |x_t − x_{t−1}| über ``vol_n`` Handelstage (Gewicht 2 / (vol_n + 1),
    Start mit dem Mittel der ersten ``vol_n`` Änderungen; Trendsignal nach Lempérière u. a. 2014, die den Wert von t
    − 1 handeln: dafür im Signal ``lag = 1``); σ = 0 (keine Bewegung) ergibt 0. Werte ≤ 0 sind bei ``"vol"`` erlaubt.
    Ohne Erfinderwert sind ``n``, ``unit`` und ``ma`` Pflicht. Fehlende Werte, Anlauf und Hinweise
    wie bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_distance
    unit      n        ma       vol_n  v     Quelle
    --------  -------  -------  -----  ----  ------------------------------------
    "return"  Pflicht  Pflicht  –      None  Katalog §5.B (Abstand als Anteil)
    "ratio"   Pflicht  Pflicht  –      None  Katalog §5.B
    "vol"     Pflicht  Pflicht  None   None  Lempérière u. a. 2014 (Katalog §5.B)

    Bereiche: n: ganze Zahl ≥ 1; ma: einer von "sma", "wma", "alma", "ema", "wilder", "dema", "tema", "tillson_gd", "tillson", "hma", "zlema", "median"; vol_n: ganze Zahl ≥ 1; v: Zahl.
    .. indikatoren.tsv: Ende indicator_distance
    """
    return _ind_call("indicator_distance", x, unit, {"n": n, "ma": ma, "vol_n": vol_n, "v": v},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_macd(x=None, *, fast=None, scale=("price", "percent"), slow=None, signal=None, ma=None, trading=None,
                   data=None, columns=None, trading_days=("auto", "filled", "all")):
    """MACD, APO und PPO (Indikatorbibliothek; R ``indicator_macd``).

    Moving Average Convergence/Divergence nach Appel: Differenz zweier gleitender Mittel (APO) bzw. ihr Verhältnis in
    Prozent (PPO), mit Signallinie und Histogramm. ``fast, slow``: Fenster des schnellen und des langsamen Mittels
    (Standard 12 und 26, TTR); ``fast < slow``. ``scale``: ``"price"`` (Standard; M = MA_fast − MA_slow in
    Kurseinheiten, APO) oder ``"percent"`` (PPO: M = 100 (MA_fast / MA_slow − 1), Kurse > 0). ``signal``: Fenster der
    Signallinie (Standard 9, TTR). ``ma``: Art der Mittel: ``"ema"`` (Standard, Appel), ``"sma"`` oder ``"wilder"``;
    gilt für alle drei Mittel. Signallinie = Mittel der Art ``ma`` über die MACD-Werte (Start mit dem Mittel der
    ersten ``signal`` gültigen Werte), Histogramm ``hist = macd − signal``. Jedes exponentielle Mittel startet mit
    dem Mittel seiner ersten Werte; ``macd`` beginnt in Zeile ``slow`` eines Abschnitts, ``signal`` und ``hist`` in
    Zeile ``slow + signal − 1``. Abweichung zu TTR: ``TTR::MACD`` liefert standardmäßig den PPO (``percent = TRUE``);
    hier ist ``scale = "price"`` der Standard. Fehlende Werte, Anlauf und Hinweise wie bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_macd
    scale      fast      slow      signal   ma                Quelle
    ---------  --------  --------  -------  ----------------  -------------------------
    "price"    12 (TTR)  26 (TTR)  9 (TTR)  "ema" (Erfinder)  Appel 1979 (Katalog §5.B)
    "percent"  12 (TTR)  26 (TTR)  9 (TTR)  "ema" (Erfinder)  Katalog §5.B (PPO)

    Bereiche: fast: ganze Zahl ≥ 1; slow: ganze Zahl ≥ 1; signal: ganze Zahl ≥ 1; ma: einer von "ema", "sma", "wilder".
    .. indikatoren.tsv: Ende indicator_macd
    """
    return _ind_call("indicator_macd", x, scale, {"fast": fast, "slow": slow, "signal": signal, "ma": ma},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_trix(x=None, *, n=None, signal=None, trading=None, data=None, columns=None, trading_days=("auto",
                   "filled", "all")):
    """TRIX (Indikatorbibliothek; R ``indicator_trix``).

    Änderungsrate einer dreifach exponentiell geglätteten Reihe (Hutson 1983) mit Signallinie. ``n``: Fenster der
    drei exponentiellen Mittel (Standard 20, TTR). ``signal``: Fenster der Signallinie (exponentielles Mittel der
    TRIX-Werte; Standard 9, TTR). E3 = EMA(EMA(EMA(x))) mit Gewicht 2 / (n + 1), jede Stufe mit dem Mittel ihrer
    ersten ``n`` Werte gestartet; TRIX_t = E3_t / E3_{t−1} − 1 als Anteil (TTR und TA-Lib rechnen
    in Prozent, also mal 100). Kurse > 0. Erster Wert in Zeile 3 (n − 1) + 2 eines Abschnitts. Fehlende Werte, Anlauf
    und Hinweise wie bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_trix
    Methode  n         signal   Quelle
    -------  --------  -------  --------------------------
    "trix"   20 (TTR)  9 (TTR)  Hutson 1983 (Katalog §5.B)

    Bereiche: n: ganze Zahl ≥ 1; signal: ganze Zahl ≥ 1.
    .. indikatoren.tsv: Ende indicator_trix
    """
    return _ind_call("indicator_trix", x, None, {"n": n, "signal": signal},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_roc(x=None, *, n=None, type=("return", "log", "diff", "sign"), skip=None, unit=None, trading=None,
                  data=None, columns=None, trading_days=("auto", "filled", "all")):
    """Änderungsrate (Momentum) (Indikatorbibliothek; R ``indicator_roc``).

    Änderungsrate über einen Rückblick in Handelstagen oder Kalendermonaten: Rendite, Log-Rendite, Differenz oder ihr
    Vorzeichen (Zeitreihen-Momentum). ``n``: Rückblick (Standard 1, TTR), in der Einheit ``unit``. ``type``:
    ``"return"`` (Standard; a / b − 1 als Anteil), ``"log"`` (log(a / b)), ``"diff"`` (a − b) oder ``"sign"``
    (Vorzeichen der Rendite: 1, 0, −1; Moskowitz, Ooi und Pedersen 2012). ``skip``: Ausgelassene jüngste Zeit (0 ≤
    ``skip`` < ``n``; ``NULL`` = 0): a ist der Kurs ``skip`` Einheiten zurück (z. B. 12-1-Momentum nach Jegadeesh und
    Titman: ``n = 12, skip = 1, unit = "months"``). ``unit``: ``"rows"`` (Standard; Handelstage), ``"days"`` (ebenfalls
    Handelstage, wie :func:`momentum_score`) oder ``"months"`` (Kalendermonate; nur mit Tabelle,
    Datum). Mit ``unit = "rows"`` und ``"days"`` ist b = x_{t−n} und a = x_{t−skip}, gezählt in Handelstagen (Tabelle:
    Attribut ``filled``, sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag; Vektor: alle Zeilen bzw. Maske ``trading``); beide Einheiten
    rechnen gleich. Mit ``"months"`` ist b der Kurs des letzten Handelstags mit Datum am oder vor dem
    Tag n Monate zuvor (wie :func:`momentum_score`: gleicher Tag, auf das Monatsende begrenzt, 31.03. minus 1 Monat =
    29.02.), ebenso a mit ``skip``. Liegt dieser Tag vor dem Beginn der Daten oder vor einer Lücke aus fehlenden Werten,
    steht ``NA``. ``indicator_roc(data = d, columns = "a", n = 1, unit = "months")`` ist auf Handelstagsdaten Bit für
    Bit gleich ``momentum_score(d, "a", lookbacks = 1)``. ``"return"``, ``"log"`` und ``"sign"`` brauchen Kurse > 0;
    ``"diff"`` gilt für jede Reihe. Abweichung zu TTR: ``TTR::ROC`` rechnet standardmäßig stetig (``type =
    "continuous"``, hier ``"log"``). Fehlende Werte, Anlauf und Hinweise wie bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_roc
    type      n        skip  unit             Quelle
    --------  -------  ----  ---------------  -----------------------------
    "return"  1 (TTR)  None  "rows" (Skizze)  Katalog §5.C
    "log"     1 (TTR)  None  "rows" (Skizze)  Katalog §5.C
    "diff"    1 (TTR)  None  "rows" (Skizze)  Katalog §5.C
    "sign"    1 (TTR)  None  "rows" (Skizze)  Moskowitz, Ooi, Pedersen 2012

    Bereiche: n: ganze Zahl ≥ 1; skip: ganze Zahl ≥ 0; unit: einer von "rows", "days", "months".
    .. indikatoren.tsv: Ende indicator_roc
    """
    return _ind_call("indicator_roc", x, type, {"n": n, "skip": skip, "unit": unit},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_rsi(x=None, *, n=None, method=("wilder", "cutler", "chande", "ehlers"), gamma=None, trading=None,
                  data=None, columns=None, trading_days=("auto", "filled", "all")):
    """Relative Strength Index und Verwandte (Indikatorbibliothek; R ``indicator_rsi``).

    Relative Strength Index nach Wilder, Cutler, Chande (CMO) und Ehlers (Laguerre-RSI), auf Handelstagen. ``n``:
    Fenster in Änderungen (Standard 14, Wilder und Chande); nicht für ``"ehlers"``. ``method``: ``"wilder"``
    (Standard), ``"cutler"`` (einfache Summen), ``"chande"`` (Chande Momentum Oscillator, −100 bis 100) oder
    ``"ehlers"`` (Laguerre-RSI). ``gamma``: Nur ``"ehlers"``: Dämpfung 0 ≤ γ < 1 (Standard 0,5, Ehlers 2004). U_t =
    max(Δ_t, 0), D_t = max(−Δ_t, 0) mit Δ_t = x_t − x_{t−1}. ``"wilder"``: Ū, D̄ nach Wilder geglättet (wie
    :func:`indicator_ma` mit ``method = "wilder"``, Start mit dem Mittel der ersten ``n`` Änderungen), RSI = 100 Ū /
    (Ū + D̄), erster Wert in Zeile n + 1. ``"cutler"``: dieselbe Formel mit den Summen der letzten ``n`` Änderungen.
    ``"chande"``: CMO = 100 (ΣU − ΣD) / (ΣU + ΣD); algebraisch gilt CMO = 2 RSI_Cutler − 100 (in Gleitkomma bis auf
    Rundung). Ohne jede Änderung im Fenster: RSI 50, CMO 0 (wie TA-Lib; TTR liefert ``NaN``). ``"ehlers"``: vier
    Laguerre-Stufen L0 … L3 mit γ (Ehlers, Time Warp, Abb. 9), CU und CD aus den Differenzen benachbarter Stufen, RSI
    = 100 CU / (CU + CD). Die Stufen starten im Gleichgewicht mit dem ersten Kurs des Abschnitts (eigene Festlegung;
    Ehlers startet mit 0). Bei CU + CD = 0 bleibt der Vorwert stehen (Ehlers), ohne Vorwert ``NA``.
    Fehlende Werte, Anlauf und Hinweise wie bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_rsi
    method    n              gamma           Quelle
    --------  -------------  --------------  ---------------------------------------------
    "wilder"  14 (Erfinder)  –               Wilder 1978
    "cutler"  14 (Erfinder)  –               Cutler (Katalog §5.C)
    "chande"  14 (Erfinder)  –               Chande & Kroll 1994 (CMO)
    "ehlers"  –              0.5 (Erfinder)  Ehlers 2004 (Laguerre-RSI, Formelblatt §1.14)

    Bereiche: n: ganze Zahl ≥ 1; gamma: Zahl ≥ 0 und < 1.
    .. indikatoren.tsv: Ende indicator_rsi
    """
    return _ind_call("indicator_rsi", x, method, {"n": n, "gamma": gamma},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_stochastic(x=None, *, n=None, scale=("percent", "williams"), smooth_k=None, smooth_d=None, source=None,
                         rsi_n=None, trading=None, data=None, columns=None, trading_days=("auto", "filled", "all")):
    """Stochastik und Williams %R (Indikatorbibliothek; R ``indicator_stochastic``).

    Stochastik nach Lane (%K, %D) und Williams %R auf Schlusskursen, auch auf dem RSI (StochRSI). ``n``: Fenster für
    Hoch und Tief in Handelstagen (ganze Zahl ≥ 2; Standard 14, TTR). ``scale``: ``"percent"`` (Standard; Ausgabe
    ``k``, ``d`` von 0 bis 100) oder ``"williams"`` (%R von −100 bis 0, ungeglättet, Vektor). ``smooth_k``: Glättung
    von %K (einfaches Mittel; Standard 3, TTR); bei ``"williams"`` nur 1. ``smooth_d``: Nur ``"percent"``: Glättung
    von %D (Standard 3, TTR). ``source``: ``"price"`` (Standard) oder ``"rsi"`` (Stochastik des Wilder-RSI, Chande
    und Kroll). ``rsi_n``: Nur mit ``source = "rsi"``: Fenster des RSI; ``NULL`` (Standard) = ``n``. K_t = 100 (s_t −
    min_n s) / (max_n s − min_n s) über die letzten ``n`` Werte von s (Kurs bzw. RSI); ``k`` = einfaches Mittel von K
    über ``smooth_k``, ``d`` = einfaches Mittel von ``k`` über ``smooth_d`` (mit 14/3/3 die langsame Stochastik:
    ``k`` entspricht ``slowK``/``fastD``, ``d`` ``slowD`` von TTR). Spanne 0: K = 50 (TTR bricht
    ab, TA-Lib liefert 0). ``"williams"``: %R = K − 100 (Definition; die übliche Formel −100 (max − x) / (max − min)
    ist algebraisch gleich), Spanne 0: −50. Skala 0 bis 100 (TTR: 0 bis 1). Mit ``source = "rsi"`` gleich der
    Verkettung ``indicator_stochastic(indicator_rsi(x, n = rsi_n), …)``. Fehlende Werte, Anlauf und Hinweise wie bei
    :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_stochastic
    scale       n         smooth_k  smooth_d  source            rsi_n  Quelle
    ----------  --------  --------  --------  ----------------  -----  -----------------------
    "percent"   14 (TTR)  3 (TTR)   3 (TTR)   "price" (Skizze)  None   Lane (Katalog §5.C)
    "williams"  14 (TTR)  1 (TTR)   –         "price" (Skizze)  None   Williams (Katalog §5.C)

    Bereiche: n: ganze Zahl ≥ 2; smooth_k: ganze Zahl ≥ 1; smooth_d: ganze Zahl ≥ 1; source: einer von "price", "rsi"; rsi_n: ganze Zahl ≥ 1.
    .. indikatoren.tsv: Ende indicator_stochastic
    """
    return _ind_call("indicator_stochastic", x, scale, {"n": n, "smooth_k": smooth_k, "smooth_d": smooth_d, "source": source, "rsi_n": rsi_n},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_connors_rsi(x=None, *, n_rsi=None, n_streak=None, n_rank=None, trading=None, data=None, columns=None,
                          trading_days=("auto", "filled", "all")):
    """ConnorsRSI (Indikatorbibliothek; R ``indicator_connors_rsi``).

    ConnorsRSI (Connors Research 2012): Mittel aus kurzem RSI, RSI der Serienlänge und Perzentilrang der
    Tagesrendite. ``n_rsi``: Fenster des RSI der Kurse (Standard 3, Connors). ``n_streak``: Fenster des RSI der
    Serienlänge (Standard 2, Connors). ``n_rank``: Zahl der vorherigen Renditen für den Perzentilrang (Standard 100,
    Connors). CRSI = (RSI(x, n_rsi) + RSI(Serie, n_streak) + PR) / 3 mit Wilder-RSI wie :func:`indicator_rsi`. Serie:
    Zahl der Handelstage in Folge mit steigendem (+1, +2, …) bzw. fallendem Kurs (−1, −2, …), unverändert 0, Start
    eines Abschnitts 0. PR: Anteil der ``n_rank`` vorherigen Ein-Tages-Renditen, die echt kleiner als die heutige
    sind, in Prozent (wie :func:`indicator_quantile` mit ``ties = "below"``, ``current = "exclude"``). Kurse > 0.
    Erster Wert in Zeile ``n_rank`` + 2; konstanter Kurs: (50 + 50 + 0) / 3. Fehlende Werte, Anlauf und Hinweise wie
    bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_connors_rsi
    Methode    n_rsi         n_streak      n_rank          Quelle
    ---------  ------------  ------------  --------------  ---------------------
    "connors"  3 (Erfinder)  2 (Erfinder)  100 (Erfinder)  Connors Research 2012

    Bereiche: n_rsi: ganze Zahl ≥ 1; n_streak: ganze Zahl ≥ 1; n_rank: ganze Zahl ≥ 1.
    .. indikatoren.tsv: Ende indicator_connors_rsi
    """
    return _ind_call("indicator_connors_rsi", x, None, {"n_rsi": n_rsi, "n_streak": n_streak, "n_rank": n_rank},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_tsi(x=None, *, long=None, short=None, signal=None, trading=None, data=None, columns=None,
                  trading_days=("auto", "filled", "all")):
    """True Strength Index (Indikatorbibliothek; R ``indicator_tsi``).

    True Strength Index nach Blau (1991): doppelt geglättete Kursänderung relativ zur doppelt geglätteten absoluten
    Änderung, mit Signallinie. ``long``: Fenster der ersten Glättung (Standard 25, Blau). ``short``: Fenster der
    zweiten Glättung (Standard 13, Blau). ``signal``: Pflicht: Fenster der Signallinie (exponentielles Mittel der
    TSI-Werte; ohne Erfinderwert). TSI = 100 EMA_short(EMA_long(Δ)) / EMA_short(EMA_long(|Δ|)) mit Gewicht 2 / (n +
    1) und Start jeder Stufe mit dem Mittel ihrer ersten Werte; −100 bis 100. Nenner 0 (keine Bewegung): 0. Erster
    Wert in Zeile ``long + short`` eines Abschnitts (38 bei 25/13). Fehlende Werte, Anlauf und Hinweise wie bei
    :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_tsi
    Methode  long           short          signal   Quelle
    -------  -------------  -------------  -------  ---------
    "blau"   25 (Erfinder)  13 (Erfinder)  Pflicht  Blau 1991

    Bereiche: long: ganze Zahl ≥ 1; short: ganze Zahl ≥ 1; signal: ganze Zahl ≥ 1.
    .. indikatoren.tsv: Ende indicator_tsi
    """
    return _ind_call("indicator_tsi", x, None, {"long": long, "short": short, "signal": signal},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_cci(x=None, *, n=None, c=None, trading=None, data=None, columns=None, trading_days=("auto", "filled",
                  "all")):
    """Commodity Channel Index (Indikatorbibliothek; R ``indicator_cci``).

    Commodity Channel Index nach Lambert (1980) auf Schlusskursen. ``n``: Fenster in Handelstagen (ganze Zahl ≥ 2;
    Standard 20, TTR). ``c``: Skalenfaktor > 0 (Standard 0,015, Lambert). CCI_t = (x_t − SMA_t) / (c MD_t) mit MD_t =
    mittlere absolute Abweichung der ``n`` Werte des Fensters vom SMA. Der typische Preis (H + L + C) / 3 ist auf
    Schlusskursen der Kurs (wie TTR mit einer Spalte). Konstantes Fenster: 0 (wie TA-Lib; TTR liefert ``NaN``).
    Fehlende Werte, Anlauf und Hinweise wie bei :func:`indicator_ma`. Der Aufwand wächst mit Zeilen mal Fenster
    (Laufzeit bei :func:`indicator_ma`).

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_cci
    Methode    n         c                 Quelle
    ---------  --------  ----------------  ------------
    "lambert"  20 (TTR)  0.015 (Erfinder)  Lambert 1980

    Bereiche: n: ganze Zahl ≥ 2; c: Zahl > 0.
    .. indikatoren.tsv: Ende indicator_cci
    """
    return _ind_call("indicator_cci", x, None, {"n": n, "c": c},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_schaff(x=None, *, fast=None, slow=None, cycle=None, factor=None, trading=None, data=None, columns=None,
                     trading_days=("auto", "filled", "all")):
    """Schaff Trend Cycle (Indikatorbibliothek; R ``indicator_schaff``).

    Schaff Trend Cycle (Schaff 2008): doppelte Stochastik des MACD mit Glättung, 0 bis 100. ``fast, slow``: Fenster
    der exponentiellen Mittel des MACD (Standard 23 und 50, Schaff); ``fast < slow``. ``cycle``: Fenster der beiden
    Stochastik-Stufen (Standard 10, Schaff). ``factor``: Glättungsfaktor 0 < f ≤ 1 (Standard 0,5, Schaff). MACD =
    EMA_fast − EMA_slow; Frac1 = 100 (MACD − min) / (max − min) über ``cycle`` Werte, bei Spanne 0 der Vorwert (Start
    0; Schaff); PF = PF + f (Frac1 − PF), Start mit dem ersten Frac1; dieselbe Stufe auf PF ergibt den STC
    (Formelblatt §1.15). Die exponentiellen Mittel starten wie alle der Bibliothek mit dem Mittel der ersten Werte
    (wie TA-Lib; Schaffs EasyLanguage-Code startet mit dem ersten Kurs); der Unterschied klingt ab. Erster Wert in
    Zeile ``slow + 2 (cycle − 1)`` eines Abschnitts. Fehlende Werte, Anlauf und Hinweise wie bei
    :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_schaff
    Methode   fast           slow           cycle          factor          Quelle
    --------  -------------  -------------  -------------  --------------  -------------------------------
    "schaff"  23 (Erfinder)  50 (Erfinder)  10 (Erfinder)  0.5 (Erfinder)  Schaff 2008 (Formelblatt §1.15)

    Bereiche: fast: ganze Zahl ≥ 1; slow: ganze Zahl ≥ 1; cycle: ganze Zahl ≥ 1; factor: Zahl > 0 und ≤ 1.
    .. indikatoren.tsv: Ende indicator_schaff
    """
    return _ind_call("indicator_schaff", x, None, {"fast": fast, "slow": slow, "cycle": cycle, "factor": factor},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_volatility(x=None, *, n=None, method=("close", "ewma", "chaikin"), lambda_=None, roc_n=None, output=None,
                         regime_n=None, ppy=None, trading=None, data=None, columns=None, trading_days=("auto", "filled", "all"), **kwargs):
    """Volatilität (Indikatorbibliothek; R ``indicator_volatility``).

    Volatilität auf Schlusskursen: gleitende Standardabweichung der Log-Renditen, EWMA nach RiskMetrics und Chaikins
    Volatilität (Abwandlung auf Schlusskursen), wahlweise als Perzentilrang. ``n``: ``"close"``: Zahl der Renditen im
    Fenster (ganze Zahl ≥ 2; Standard 10, TTR); ``"chaikin"``: Fenster der Glättung (Standard 10, TTR). ``method``:
    ``"close"`` (Standard), ``"ewma"`` oder ``"chaikin"``. ``lambda``: Nur ``"ewma"``: Gewicht des Vorwerts 0 < λ < 1
    (Standard 0,94, RiskMetrics Tagesdaten). ``roc_n``: Nur ``"chaikin"``: Rückblick der Änderungsrate (Standard 10,
    TTR). ``output``: ``"vol"`` (Standard) oder ``"percentile"`` (Perzentilrang 0 bis 100 der Volatilität).
    ``regime_n``: Nur mit ``"percentile"``: Fenster des Rangs in Handelstagen; ``NULL`` (Standard) = alle bisherigen
    Werte (expandierend, wie :func:`tactical_conditional_volatility`). ``ppy``: Nur ``"close"`` und ``"ewma"``:
    Handelstage je Jahr zur Annualisierung; ``NULL`` (Standard) = aus den Daten (Tabelle), bei einem Vektor Pflicht.
    r_t = log(x_t / x_{t−1}) (Kurse > 0). ``"close"``: √ppy · SD der letzten ``n`` Renditen (Stichprobe, zwei
    Durchgänge wie :func:`indicator_rolling` mit ``stat = "sd"``), erster Wert in Zeile n + 1. ``"ewma"``: σ²_t = (1
    − λ) r²_t + λ σ²_{t−1} mit σ²_1 = r²_1 (RiskMetrics 1996, Tab. 5.3; Mittel 0), Ausgabe √ppy · σ_t ab der ersten
    Rendite; RiskMetrics nennt bei λ = 0,94 etwa 75 wirksame Tage. ``"chaikin"``: E_t / E_{t−roc_n} − 1 mit E =
    EMA_n(|Δ|) (Start Mittel der ersten n Änderungen; eigene Abwandlung: Chaikin nutzt die Spanne H − L, Formelblatt
    §1.17), Anteil; E_{t−roc_n} = 0 ergibt ``NA``; Werte ≤ 0 erlaubt. ``output = "percentile"``: Perzentilrang mit
    halbem Gleichstand und aktuellem Wert wie :func:`indicator_quantile` mit ``stat = "percent_rank"``; konstante
    Volatilität 50. Ergebnisse als Anteil p. a. (0,2 = 20 %). Abweichung zu TTR: ``TTR::volatility`` nimmt N = 260
    und n − 1 Renditen. Fehlende Werte, Anlauf und Hinweise wie bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_volatility
    method     n         lambda           roc_n     output          regime_n  ppy   Quelle
    ---------  --------  ---------------  --------  --------------  --------  ----  ----------------------------------------------
    "close"    10 (TTR)  –                –         "vol" (Skizze)  None      None  Katalog §5.D
    "ewma"     –         0.94 (Erfinder)  –         "vol" (Skizze)  None      None  RiskMetrics 1996
    "chaikin"  10 (TTR)  –                10 (TTR)  "vol" (Skizze)  None      –     Chaikin (eigene Abwandlung, Formelblatt §1.17)

    Bereiche: n: ganze Zahl ≥ 2 (close); ganze Zahl ≥ 1 (chaikin); lambda: Zahl > 0 und < 1; roc_n: ganze Zahl ≥ 1; output: einer von "vol", "percentile"; regime_n: ganze Zahl ≥ 1; ppy: Zahl > 0.
    .. indikatoren.tsv: Ende indicator_volatility
    """
    if "lambda" in kwargs:
        lambda_ = kwargs.pop("lambda")
    if kwargs:
        raise TypeError("indicator_volatility() got an unexpected keyword argument '%s'" % next(iter(kwargs)))
    return _ind_call("indicator_volatility", x, method, {"n": n, "lambda": lambda_, "roc_n": roc_n, "output": output, "regime_n": regime_n, "ppy": ppy},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_atr(x=None, *, n=None, output=("atr", "tr", "natr"), trading=None, data=None, columns=None,
                  trading_days=("auto", "filled", "all")):
    """Average True Range auf Schlusskursen (Indikatorbibliothek; R ``indicator_atr``).

    True Range und Average True Range nach Wilder auf Schlusskursen. ``n``: Nur ``"atr"`` und ``"natr"``: Fenster der
    Wilder-Glättung (Standard 14, Wilder). ``output``: ``"atr"`` (Standard), ``"tr"`` (True Range) oder ``"natr"``
    (ATR relativ zum Kurs, Anteil). Auf Schlusskursen ist die True Range TR_t = |x_t − x_{t−1}| (eine untere Schranke
    der echten True Range; die ATR ist etwa halb so groß wie mit Hoch und Tief, Katalog §3.1). ATR = Wilder-Glättung
    der TR (wie :func:`indicator_ma` mit ``method = "wilder"``, Start mit dem Mittel der ersten ``n`` Werte), erster
    Wert in Zeile n + 1. ``"natr"`` = ATR / x als Anteil (TA-Lib ``NATR`` in Prozent), Kurse > 0. Konstanter Kurs: 0.
    Fehlende Werte, Anlauf und Hinweise wie bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_atr
    output  n              Quelle
    ------  -------------  ---------------------
    "atr"   14 (Erfinder)  Wilder 1978
    "tr"    –              Wilder 1978
    "natr"  14 (Erfinder)  Katalog §5.D (TA-Lib)

    Bereiche: n: ganze Zahl ≥ 1.
    .. indikatoren.tsv: Ende indicator_atr
    """
    return _ind_call("indicator_atr", x, output, {"n": n},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_bands(x=None, *, n=None, type=None, k=None, atr_n=None, ma=None, lag=None, trading=None, data=None,
                    columns=None, trading_days=("auto", "filled", "all")):
    """Bänder und Kanäle (Indikatorbibliothek; R ``indicator_bands``).

    Bollinger-Bänder, Keltner- und Donchian-Kanal und Hüllkurven mit %B und Bandbreite. ``n``: Fenster in
    Handelstagen; Standard je Typ siehe Tabelle (Bollinger ≥ 2). ``type``: Pflicht: ``"bollinger"``, ``"keltner"``,
    ``"donchian"`` oder ``"envelope"``. ``k``: Breite: Bollinger in Standardabweichungen (Standard 2), Keltner in ATR
    (Standard 2, TTR), Hüllkurve als Anteil der Mitte (Pflicht, z. B. 0,05); k ≥ 0; nicht für Donchian. ``atr_n``:
    Nur Keltner: Fenster der ATR; ``NULL`` (Standard) = ``n``. ``ma``: Art der Mitte wie ``method`` in
    :func:`indicator_ma`: Bollinger ``"sma"`` (Standard), Keltner ``"ema"`` (Standard), Hüllkurve Pflicht; nicht für
    Donchian. ``lag``: Band aus den Zeilen bis t − ``lag`` (Handelstage, Standard 0); mit ``lag = 1`` kann der Kurs
    das Band (z. B. das Donchian-Hoch) überschreiten. Bollinger (2001): Mitte MA_n, Band ± k SD_n (Standardabweichung
    der Population wie TTR). Keltner (moderne Form): Mitte MA_n, Band ± k ATR (ATR auf Schlusskursen wie
    :func:`indicator_atr`, etwa halb so groß wie mit Hoch und Tief; für eine vergleichbare Breite k etwa verdoppeln).
    Donchian: oben max_n x, unten min_n x, Mitte (oben + unten) / 2. Hüllkurve: Mitte (1 ± k), Kurse > 0. ``pctb`` =
    (x_t − unten) / (oben − unten) (Breite 0: 0,5), ``width`` = (oben − unten) / Mitte (Mitte ≤ 0: ``NA``), beide mit
    dem Kurs der Zeile t und dem Band aus Zeile t − ``lag``. Die Mitte nutzt die Standards von :func:`indicator_ma`
    für die übrigen Argumente. Fehlende Werte, Anlauf und Hinweise wie bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_bands
    type         n              k             atr_n  ma                lag         Quelle
    -----------  -------------  ------------  -----  ----------------  ----------  ---------------------------
    "bollinger"  20 (Erfinder)  2 (Erfinder)  –      "sma" (Erfinder)  0 (Skizze)  Bollinger 2001
    "keltner"    20 (TTR)       2 (TTR)       None   "ema" (TTR)       0 (Skizze)  Keltner 1960 (moderne Form)
    "donchian"   10 (TTR)       –             –      –                 0 (Skizze)  Katalog §5.D
    "envelope"   Pflicht        Pflicht       –      Pflicht           0 (Skizze)  Katalog §5.B

    Bereiche: n: ganze Zahl ≥ 2 (bollinger); ganze Zahl ≥ 1 (keltner, donchian, envelope); k: Zahl ≥ 0; atr_n: ganze Zahl ≥ 1; ma: einer von "sma", "wma", "alma", "ema", "wilder", "dema", "tema", "tillson_gd", "tillson", "hma", "zlema", "median"; lag: ganze Zahl ≥ 0.
    .. indikatoren.tsv: Ende indicator_bands
    """
    return _ind_call("indicator_bands", x, type, {"n": n, "k": k, "atr_n": atr_n, "ma": ma, "lag": lag},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def indicator_stop(x=None, *, n=None, type=None, k=None, trading=None, data=None, columns=None, trading_days=("auto",
                   "filled", "all")):
    """Stopps: Chandelier Exit und Supertrend (Indikatorbibliothek; R ``indicator_stop``).

    Nachlaufende Stopps auf Schlusskursen: Chandelier Exit (LeBeau) und Supertrend (Seban). ``n``: Fenster der ATR
    (und des Hochs beim Chandelier); Standard 22 (Chandelier) bzw. 10 (Supertrend). ``type``:
    Pflicht: ``"chandelier"`` oder ``"supertrend"``. ``k``: Vielfaches der ATR, k > 0 (Standard 3). ATR auf
    Schlusskursen wie :func:`indicator_atr` (etwa halb so groß wie mit Hoch und Tief; k bleibt beim Erfinderwert 3, für
    eine vergleichbare Weite etwa verdoppeln). Chandelier: Stopp der langen Seite max_n x − k ATR_n in jeder Zeile
    (rollierend; LeBeau verankert das Hoch beim Einstieg). Supertrend: BU = x + k ATR, BL = x − k ATR; oberes Band U_t =
    BU_t, wenn BU_t < U_{t−1} oder x_{t−1} > U_{t−1}, sonst U_{t−1}; unteres Band L_t = BL_t, wenn BL_t > L_{t−1} oder
    x_{t−1} < L_{t−1}, sonst L_{t−1}. Aufwärts (``direction`` 1) ist der Stopp L_t, Umkehr bei x_t < L_t; abwärts (−1)
    U_t, Umkehr bei x_t > U_t. Bei Gleichheit von Kurs und Stopp kehrt der Supertrend nur um, wenn ATR_t > 0 ist
    (ändert 212 für den Supertrend). Start in Zeile n + 1 mit ungeklemmten Bändern, Richtung aus der
    ersten Kursänderung ungleich 0 im Abschnitt (ohne Änderung aufwärts). Auf einem konstanten Abschnitt (ATR 0) liegt
    der Stopp auf dem Kurs, und die Richtung bleibt (wie TA-Lib). Fehlende Werte, Anlauf und Hinweise wie bei
    :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_stop
    type          n                       k                      Quelle
    ------------  ----------------------  ---------------------  --------------------------
    "chandelier"  22 (eigene Festlegung)  3 (eigene Festlegung)  LeBeau (Formelblatt §1.18)
    "supertrend"  10 (eigene Festlegung)  3 (eigene Festlegung)  Seban (Formelblatt §1.11)

    Bereiche: n: ganze Zahl ≥ 1; k: Zahl > 0.
    .. indikatoren.tsv: Ende indicator_stop
    """
    return _ind_call("indicator_stop", x, type, {"n": n, "k": k},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)



def series_trading_days(data, column, *, trading_days=("auto", "filled", "all")):
    """Handelstage einer Kursspalte (R ``series_trading_days``): Wahrheitswerte je Zeile (``True`` = Handelstag),
    dieselbe Maske wie die Indikatoren für diese Spalte (Stufen und Hinweise wie bei :func:`indicator_ma`), zum
    Weitergeben an Indikatoren auf Vektoren (``trading=``). Für abgeleitete Reihen dieselbe Maske übergeben."""
    fn = "series_trading_days"
    chk_df(data, fn, "data")
    column = chk_name1(column, fn, "column")
    chk_cols(data, ["date", column], fn)
    _e5_numcols(data, [column], fn)
    trading_days = chk_choice(_choice_std(trading_days, _TD), fn, "trading_days", _TD)
    nr = len(data)
    if not nr:
        return np.zeros(0, dtype=bool)
    day = _days(_e5_data_dates(data, fn, fn + ": data$date"))
    xv = _as_numeric(data[column])
    mask, _, _ = _spalte_maske(fn, column, xv, data, day, trading_days)
    return mask != 0


def _ind_mask(x, filled=None, day=None, mode="auto"):
    """Nur für Proben und Gleichlauf: Handelstage, Zähler und ppy einer Spalte direkt aus dem Kern (R ``.ind_mask``)."""
    mask, cn, ppy = _mask(_as_numeric(x), None if filled is None else np.asarray(filled, dtype=bool),
                          None if day is None else np.asarray(day, dtype=np.float64), _MASK[mode])
    return {"mask": None if mask is None else mask != 0, "counts": np.array(cn, dtype=np.float64), "ppy": ppy}


# ---------------------------------------------------------------------------------------------------------------------
# Trend, Regime, Drawdown (indicator_sar, indicator_ichimoku, indicator_aroon, indicator_adx,
# indicator_efficiency, indicator_drawdown, indicator_sharpe; Kern core/indicator_trend.h, core/indicator_state.h)
# ---------------------------------------------------------------------------------------------------------------------

# Prüfung der Kurse je Funktion (Sonderfallliste A7, 32.4, 33.4): "positiv" (> 0), "nichtneg" (>= 0)
_KURSART = {"indicator_sharpe": "positiv", "indicator_drawdown": "nichtneg",
            "indicator_persistence": "positiv", "indicator_variance_ratio": "positiv",
            "indicator_turbulence": "positiv"}          # seit 1.6.6: Log-Renditen


def _kurs(v, fn, art, spalte=None):
    f = v[np.isfinite(v)]
    bad = (f <= 0).any() if art == "positiv" else (f < 0).any()
    if not bad:
        return
    key = "i3a.kurs_positiv" if art == "positiv" else "i3a.kurs_negativ"
    if spalte is None:
        chk_stop(key, fn)
    chk_stop(key + "_spalte", fn, spalte)


_FLACH_I3C = {"indicator_variance_ratio": "i3c.hinweis_vr", "indicator_turbulence": "i3c.hinweis_turbulenz"}


def _flach_msg(fn, wahl, spalte):
    """Hinweis zu Zeilen ohne Schwankung (indicator_sharpe; Sonderfallliste 33.1, 33.2; Text je
    Funktion: indicator_persistence je Methode, indicator_variance_ratio, indicator_turbulence; Zahl aus dem Kern)."""
    if fn == "indicator_persistence":
        key = "i3c.hinweis_peng" if wahl == "peng" else "i3c.hinweis_hurst"
    elif fn in _FLACH_I3C:
        key = _FLACH_I3C[fn]
    else:
        key = "i3a.hinweis_abwaerts" if wahl == "sortino" else "i3a.hinweis_flach"
    return key + "_spalte" if spalte else key


def indicator_sar(x=None, *, af_start=None, af_step=None, af_max=None, trading=None, data=None, columns=None,
                  trading_days=("auto", "filled", "all")):
    """Parabolic SAR auf Schlusskursen (Indikatorbibliothek; R ``indicator_sar``).

    Wilder (1978) mit Hoch = Tief = Schluss. Start nach TA-Lib/MetaStock (Formelblatt §1.10): Richtung aus der ersten
    Änderung (Rückgang: kurz, sonst lang), SAR der zweiten Zeile = erster Kurs, Extrem = zweiter Kurs; die erste Zeile
    eines Abschnitts ist NA. Danach ``SAR + AF (EP - SAR)``, im Langhandel höchstens der kleinere Kurs von ``t - 1``
    und ``t``, im Kurzhandel mindestens der größere; erreicht der Kurs den SAR (auch bei Gleichheit, wie TTR und
    TA-Lib), kehrt die Richtung (SAR = altes Extrem, Faktor ``af_start``). Bleibt der Kurs gleich, liegt er nach jeder
    Umkehr wieder genau auf dem SAR; ``direction`` wechselt dann in jeder Zeile, der SAR bleibt beim Kurs (wie TTR).
    Der Supertrend in :func:`indicator_stop` hält auf solchen Abschnitten seine Richtung, weil er bei Gleichheit nur
    mit ATR > 0 umkehrt. Wer aus ``direction`` ein Signal bildet, weist aufgefüllte Tage am besten als
    Nicht-Handelstage aus (``filled`` bzw. ``trading``); dort gilt der Wert des letzten Handelstags. Faktor
    ``min(af_start + k af_step, af_max)``
    nach ``k`` neuen Extremen, korrekt gerundet (mit den Standards nach neun Stufen genau 0.2). Bedingung
    ``af_start <= af_max``. TA-Lib ``SAR`` rechnet mit ``fma``; TTR ``SAR`` startet immer lang.

    Ergebnis: ``DataFrame`` mit ``sar`` und ``direction`` (1 lang, -1 kurz) bzw. bei einer Tabelle Spalten
    ``<spalte>.sar``, ``<spalte>.direction``. Eingabeform, Handelstage, fehlende Werte (SAR startet neu) und
    Hinweise wie bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_sar
    Methode   af_start         af_step          af_max          Quelle
    --------  ---------------  ---------------  --------------  ---------------------------
    "wilder"  0.02 (Erfinder)  0.02 (Erfinder)  0.2 (Erfinder)  Wilder 1978 (Start nach D7)

    Bereiche: af_start: Zahl > 0 und ≤ 1; af_step: Zahl ≥ 0 und ≤ 1; af_max: Zahl > 0 und ≤ 1.
    .. indikatoren.tsv: Ende indicator_sar
    """
    return _ind_call("indicator_sar", x, None, {"af_start": af_start, "af_step": af_step, "af_max": af_max},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)


def indicator_ichimoku(x=None, *, tenkan=None, kijun=None, senkou=None, trading=None, data=None, columns=None,
                       trading_days=("auto", "filled", "all")):
    """Ichimoku auf Schlusskursen, kausal (Indikatorbibliothek; R ``indicator_ichimoku``).

    Mittelpunkt ``MID_k = (max_k C + min_k C) / 2`` über die letzten ``k`` Handelstage: ``tenkan``, ``kijun``,
    ``senkou_a = (tenkan + kijun) / 2``, ``senkou_b`` (Hosoda; Formelblatt §1.12), ohne Vorverschiebung und ohne
    Chikou (die übliche Verschiebung um 26 Tage ist Anzeige; für die verschobene Wolke ``senkou_a``/``senkou_b`` der
    Zeile ``t - 26`` mit dem Kurs der Zeile ``t`` vergleichen). NA vorn ``k - 1`` je Linie. Ergebnis: ``DataFrame``
    mit ``tenkan``, ``kijun``, ``senkou_a``, ``senkou_b`` bzw. ``<spalte>.<linie>``. Eingabeform, Handelstage,
    fehlende Werte und Hinweise wie bei :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_ichimoku
    Methode   tenkan                 kijun                   senkou                  Quelle
    --------  ---------------------  ----------------------  ----------------------  --------------------------
    "hosoda"  9 (eigene Festlegung)  26 (eigene Festlegung)  52 (eigene Festlegung)  Hosoda (Formelblatt §1.12)

    Bereiche: tenkan: ganze Zahl ≥ 1; kijun: ganze Zahl ≥ 1; senkou: ganze Zahl ≥ 1.
    .. indikatoren.tsv: Ende indicator_ichimoku
    """
    return _ind_call("indicator_ichimoku", x, None, {"tenkan": tenkan, "kijun": kijun, "senkou": senkou},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)


def indicator_aroon(x=None, *, n=None, trading=None, data=None, columns=None, trading_days=("auto", "filled", "all")):
    """Aroon auf Schlusskursen (Indikatorbibliothek; R ``indicator_aroon``).

    ``up = 100 (n - d_H) / n``, ``down = 100 (n - d_L) / n`` mit ``d`` = Handelstage seit dem höchsten bzw. tiefsten
    Kurs der letzten ``n + 1`` Zeilen (Chande 1995, Katalog §5.B), ``oscillator = up - down``; bei Gleichstand zählt
    die jüngste Zeile (wie TTR und TA-Lib). NA vorn ``n``. Ergebnis: ``DataFrame`` mit ``up``, ``down``,
    ``oscillator`` bzw. ``<spalte>.<ausgabe>``. Eingabeform, Handelstage, fehlende Werte und Hinweise wie bei
    :func:`indicator_ma`. Standard ``n = 20`` wie TTR. Als Wert von Chande wird verbreitet 25 genannt (etwa bei
    StockCharts; der Originalartikel war nicht einzusehen), TA-Lib nimmt 14; wer dem folgen will, gibt ``n`` an.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_aroon
    Methode   n         Quelle
    --------  --------  -----------
    "chande"  20 (TTR)  Chande 1995

    Bereiche: n: ganze Zahl ≥ 1.
    .. indikatoren.tsv: Ende indicator_aroon
    """
    return _ind_call("indicator_aroon", x, None, {"n": n}, trading=trading, data=data, columns=columns,
                     trading_days=trading_days)


def indicator_adx(x=None, *, n=None, trading=None, data=None, columns=None, trading_days=("auto", "filled", "all")):
    """Directional Movement und ADX auf Schlusskursen (Indikatorbibliothek; R ``indicator_adx``).

    Wilder (1978) mit Hoch = Tief = Schluss: ``+DM = max(Delta, 0)``, ``-DM = max(-Delta, 0)``, ``TR = |Delta|``;
    Wilder-Summen ``W`` (Summe der ersten ``n``, danach ``W - W/n + x``); ``plus_di = 100 W(+DM) / W(TR)``,
    ``minus_di = 100 W(-DM) / W(TR)``, ``dx = 100 |W(+DM) - W(-DM)| / (W(+DM) + W(-DM))``, ``adx``: Mittel der ersten
    ``n`` DX, danach ``(ADX (n - 1) + DX) / n``. NA vorn ``n`` bzw. ``2 n - 1``; ohne jede Bewegung ``plus_di =
    minus_di = 50``, ``dx = 0`` (Sonderfallliste 27.1). Auf Schlusskursen ist ``plus_di`` der RSI nach Wilder und
    ``adx`` nur eine zweite Glättung von ``|2 RSI - 100|``. Ergebnis: ``DataFrame`` mit ``plus_di``, ``minus_di``,
    ``dx``, ``adx`` bzw. ``<spalte>.<ausgabe>``. Eingabeform, Handelstage, fehlende Werte und Hinweise wie bei
    :func:`indicator_ma`.

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_adx
    Methode   n              Quelle
    --------  -------------  -----------
    "wilder"  14 (Erfinder)  Wilder 1978

    Bereiche: n: ganze Zahl ≥ 1.
    .. indikatoren.tsv: Ende indicator_adx
    """
    return _ind_call("indicator_adx", x, None, {"n": n}, trading=trading, data=data, columns=columns,
                     trading_days=trading_days)


def indicator_efficiency(x=None, *, n=None, type=None, trading=None, data=None, columns=None,
                         trading_days=("auto", "filled", "all")):
    """Choppiness Index, Efficiency Ratio, Vertical Horizontal Filter (Indikatorbibliothek; R ``indicator_efficiency``).

    Über die ``n + 1`` Kurse ``C_{t-n} … C_t``: ``S`` = Summe der ``n`` Beträge der Änderungen, ``R`` = größter minus
    kleinster Kurs, ``D = |C_t - C_{t-n}|``. ``type`` (Pflicht): ``"kaufman"`` ``ER = D / S``; ``"white"``
    ``VHF = R / S`` (Fenster ``n + 1`` Kurse; TTR und TA-Lib nehmen Hoch und Tief über ``n``
    Kurse); ``"dreiss"`` ``CHOP = 100 log10(S / R) / log10(n)`` (``n >= 2``; auf Schlusskursen genau
    ``-100 log10(VHF) / log10(n)``). Es gilt ``ER <= VHF <= 1`` und ``0 <= CHOP <= 100`` (gegen Rundungsreste
    begrenzt); flaches Fenster NA. NA vorn ``n``. Eingabeform, Handelstage, fehlende Werte und
    Hinweise wie bei :func:`indicator_ma`.

    Standards je Typ (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_efficiency
    type       n              Quelle
    ---------  -------------  -------------------------
    "dreiss"   14 (TA-Lib)    Dreiss (Burke 1993, sek.)
    "kaufman"  10 (Erfinder)  Kaufman 1995
    "white"    28 (TTR)       White 1991 (n + 1 Kurse)

    Bereiche: n: ganze Zahl ≥ 2 (dreiss); ganze Zahl ≥ 1 (kaufman, white).
    .. indikatoren.tsv: Ende indicator_efficiency
    """
    return _ind_call("indicator_efficiency", x, type, {"n": n}, trading=trading, data=data, columns=columns,
                     trading_days=trading_days)


def indicator_drawdown(x=None, *, window=None, output=("depth", "duration", "max", "ulcer", "vix_fix"), n=None,
                       trading=None, data=None, columns=None, trading_days=("auto", "filled", "all")):
    """Drawdown-Kennzahlen (Indikatorbibliothek; R ``indicator_drawdown``).

    Hoch ``M``: ``window=None`` bei ``"depth"``/``"duration"`` das laufende Hoch, bei ``"max"``/``"ulcer"`` das Hoch ab
    Beginn des Kennzahlfensters, bei ``"vix_fix"`` 22 Tage (Williams); eine Zahl ``window`` = Hoch der letzten
    ``window`` Handelstage je Punkt. ``output``: ``"depth"`` (Standard) ``C / M - 1`` (negativ als Anteil);
    ``"duration"`` Handelstage seit dem letzten Hoch (Gleichstand = neues Hoch, im Fenster die jüngste Zeile);
    ``"max"`` größter Drawdown der letzten ``n`` Tage (negativ, ``n`` Standard 756; ohne ``window``
    ``min_j (C_j / max(C_{t-n+1} … C_j) - 1)``, Formelblatt §1.23); ``"ulcer"`` ``sqrt(mean(R_j^2))`` über ``n`` Tage
    (Pflicht; Anteil wie :func:`result_analysis`, Martin ab Fensterbeginn bzw. mit ``window`` je Punkt);
    ``"vix_fix"`` ``100 (1 - C / M)`` positiv in Prozent (= ``-100 depth`` Bit für Bit, am Hoch +0). Ohne ``window`` sind
    ``"depth"`` und ``"duration"`` laufend (ein fehlender Wert macht nur seine Zeile NA, das Hoch läuft weiter, die
    Zeit zählt den Tag mit); sonst laufen die Fenster nach einem nicht endlichen Wert neu an.
    Kurs 0 erlaubt (``depth = -1``), Hoch 0 NA, Kurse < 0 Fehler. Eingabeform, Handelstage und Hinweise wie
    bei :func:`indicator_ma`. Bei ``"max"`` und ``"ulcer"`` wächst der Aufwand mit Zeilen mal Fenster (Laufzeit bei
    :func:`indicator_ma`).

    Standards je Ausgabe (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_drawdown
    output      window         n                        Quelle
    ----------  -------------  -----------------------  --------------------
    "depth"     None           –                        Katalog §5.F
    "duration"  None           –                        Katalog §5.F
    "max"       None           756 (eigene Festlegung)  Formelblatt §1.23
    "ulcer"     None           Pflicht                  Martin & McCann 1989
    "vix_fix"   22 (Erfinder)  –                        Larry Williams 2007

    Bereiche: window: ganze Zahl ≥ 1; n: ganze Zahl ≥ 1.
    .. indikatoren.tsv: Ende indicator_drawdown
    """
    return _ind_call("indicator_drawdown", x, output, {"window": window, "n": n}, trading=trading, data=data,
                     columns=columns, trading_days=trading_days)


def indicator_sharpe(x=None, *, n=None, method=("sharpe", "sortino"), rf=None, ppy=None, trading=None, data=None,
                     columns=None, trading_days=("auto", "filled", "all")):
    """Rollierende Sharpe- und Sortino-Quote (Indikatorbibliothek; R ``indicator_sharpe``).

    Über die letzten ``n`` Renditen ``r = C_t / C_{t-1} - 1`` (Pflicht, ``n >= 2``; Kurse > 0), Überschuss
    ``e = r - rf_p`` mit ``rf_p = (1 + rf)^(1/ppy) - 1`` (``rf`` Pflicht, p. a. als Anteil, > -1). Formeln wie
    :func:`result_analysis`: ``"sharpe"`` ``mean(e) ppy / (sd(e) sqrt(ppy))`` (Stichprobe), ``"sortino"``
    ``mean(e) ppy / (sqrt(mean(min(e, 0)^2)) sqrt(ppy))``. Ohne Schwankung (``sd <= 16 sqrt(n) eps (1 + max|e|)``)
    bzw. ohne negative Überschussrendite NA mit Hinweis und Zahl der Zeilen. ``ppy``: bei
    einer Tabelle ohne Angabe die Handelstage je Jahr aus den Daten, bei einem Vektor Pflicht. NA vorn ``n``.
    Eingabeform, Handelstage, fehlende Werte und Hinweise wie bei :func:`indicator_ma`. Der Aufwand wächst mit Zeilen
    mal Fenster (Laufzeit bei :func:`indicator_ma`).

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_sharpe
    method     n        rf       ppy   Quelle
    ---------  -------  -------  ----  ----------------------
    "sharpe"   Pflicht  Pflicht  None  Sharpe 1966
    "sortino"  Pflicht  Pflicht  None  Sortino (Katalog §5.F)

    Bereiche: n: ganze Zahl ≥ 2; rf: Zahl > -1; ppy: Zahl > 0.
    .. indikatoren.tsv: Ende indicator_sharpe
    """
    return _ind_call("indicator_sharpe", x, method, {"n": n, "rf": rf, "ppy": ppy}, trading=trading, data=data,
                     columns=columns, trading_days=trading_days)
