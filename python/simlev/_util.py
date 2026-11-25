"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Nur Standardbibliothek, numpy, pandas und :mod:`simlev._r` (keine Paketmodule: keine Importzyklen). Seit 1.6.1
eine Fassung von ``match.arg`` (``_match_arg``, Prüfungen und Meldungen wie R; bis 1.6.0 zwei Fassungen) und von
``which.max``/``which.min``.
"""
from __future__ import annotations

import importlib
import math
import sys
import warnings
from . import _warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.6.7)
from typing import Any, Iterable

import numpy as np
import pandas as pd

from . import _ext as _cext
from ._r import fmt as _fmt
from ._r.rnum import NA_REAL, r_colmeans


# Genauere Renditeformeln (seit 1.6.2; gleicher Ausdruck wie .cagr_q, .pow1m, .geo_ret, .geo_ann, .log1mr2
# in r/R/utils.R und im Kern): außerhalb der Bereiche, in denen die genaue Fassung dasselbe bedeutet, die bisherige Formel.
# Seit 1.6.7 rechnet der Kern (core/slc_num.h über research_vec op 39) alle; die geometrische TER der Rückrechnung
# elementweise in sl_backcast_prep.
def _num39(welche, a, b=(), extra=0.0, nout=1):
    x = np.ascontiguousarray(np.concatenate([np.atleast_1d(np.asarray(a, dtype=np.float64)).ravel(),
                                             np.atleast_1d(np.asarray(b, dtype=np.float64)).ravel()]))
    na = x.size - np.atleast_1d(np.asarray(b, dtype=np.float64)).size
    out = np.empty(nout)
    _cext.research_vec(39, x, np.array([float(welche), float(na), float(x.size - na), float(extra)]), out)
    return out


_P39_1 = np.array([1.0, 1.0, 1.0, 0.0])
_P39_2 = np.array([2.0, 1.0, 1.0, 0.0])


def _num39_1(par, a, b):
    """Einzelwert (dieselbe Rechnung wie _num39, weniger Aufwand je Aufruf)."""
    out = np.empty(1)
    _cext.research_vec(39, np.array([a, b], dtype=np.float64), par, out)
    return float(out[0])


def _cagr_q(q, yrs):
    """``q^(1/yrs) - 1`` als ``expm1(log(q) / yrs)`` (q >= 0, yrs endlich und != 0)."""
    return _num39_1(_P39_2, q, yrs)


def _pow1m1(x, e):
    return _num39_1(_P39_1, x, e)


def _pow1m(x, e):
    """``(1 + x)^e - 1`` als ``expm1(log1p(x) * e)`` (x >= -1, e endlich und != 0)."""
    return _pow1m1(x, e)


def _pow_rec(x, y):
    """``x ^ y`` elementweise mit Recycling wie R (Kern ``sl_r_pow_rec_libm``: je Element ``r_pow1`` mit der libm wie
    ``r_pow``, also dieselben Bits wie eine Schleife über ``r_pow``; seit 1.6.3). Eine Länge 0 ergibt ein leeres
    Feld."""
    x = np.ascontiguousarray(np.atleast_1d(np.asarray(x, dtype=np.float64)).ravel())
    y = np.ascontiguousarray(np.atleast_1d(np.asarray(y, dtype=np.float64)).ravel())
    if not (x.size and y.size):
        return np.empty(0)
    out = np.empty(max(x.size, y.size))
    _cext.slc_r_pow_rec(x, y, out)
    return out


def _geo_ret(x):
    """``prod(1 + x) - 1`` als ``expm1(sum(log1p(x)))`` (kein NA, alle x >= -1)."""
    return float(_num39(4, x)[0])


def _geo_ann(x, yrs):
    """``prod(1 + x)^(1/yrs) - 1`` als ``expm1(sum(log1p(x)) / yrs)`` (wie ``_geo_ret`` und ``_cagr_q``)."""
    return float(_num39(5, x, extra=yrs)[0])


def _log1mr2(r):
    """``log(1 - r^2)``: ``log1p(-r^2)`` für r^2 < 1/2, sonst ``log((1 - r)(1 + r))`` (höchstens 1,4 ulp)."""
    o = _num39(3, r, nout=2)
    if o[1] > 0:
        _sw.warn("NaNs produced", UserWarning, stacklevel=2)   # wie R's log
    return float(o[0])

def _cond_msg(e: BaseException) -> str:
    """``conditionMessage(e)`` (seit 1.6.4 eine Fassung für wrapper, param_search und sensitivity)."""
    if isinstance(e, KeyError) and e.args:
        return str(e.args[0])
    return str(e)


def _na(x: Any) -> bool:
    """NA einer Zahl in einem Ergebnis: ``None`` oder NaN (seit 1.6.4 eine Fassung für result, optimize und dashboard;
    anders als ``_sim_base._isna`` ohne ``pd.NA``/``NaT``)."""
    return x is None or (isinstance(x, (float, np.floating)) and math.isnan(x))


def _is_num_scalar(x) -> bool:
    """Zahl als Skalar (int, float, numpy), kein Wahrheitswert (seit 1.6.4 eine Fassung für deep_analysis und
    scenarios)."""
    return isinstance(x, (int, float, np.integer, np.floating)) and not isinstance(x, (bool, np.bool_))


def _ext(mod, name):
    """Funktion ``name`` aus ``simlev.<mod>`` (spät geladen; parallel portierte Module)."""
    return getattr(importlib.import_module("simlev." + mod), name)


def _stats():
    """Modul :mod:`simlev._r.stats` (spät geladen)."""
    from ._r import stats
    return stats


class _Missing:
    """Platzhalter für ein R-Argument ohne Standardwert (R prüft ``missing()``; seit 1.6.3 eine Klasse für
    ``_sim_blocks``, ``param_search`` und ``tactical``)."""

    __slots__ = ()

    def __repr__(self) -> str:
        return "<missing>"


_MISSING = _Missing()


#: gesammelte Hinweise der laufenden Einheit einer Studie (seit 1.6.6; ``None`` = sofort ausgeben) und der Strom
#: ``sys.stderr`` bei ihrem Beginn (ein umgeleiteter Strom, z. B. zum Unterdrücken, geht vor)
_HINWEISE = None
_HINWEISE_ZIEL = None


def _message(text) -> None:
    """R-``message()``: Text mit Zeilenumbruch auf ``sys.stderr`` (seit 1.6.3 eine Fassung für bootstrap,
    data_prep, dependence); in einer Einheit einer Studie gesammelt (:func:`_hinweise_sammeln`)."""
    if _HINWEISE is not None and sys.stderr is _HINWEISE_ZIEL:
        _HINWEISE.append(str(text))
        return
    sys.stderr.write(str(text) + "\n")
    sys.stderr.flush()


def _hinweise_sammeln(fn, *args, warnungen=False):
    """Hinweise einer Einheit einer Studie sammeln statt ausgeben (seit 1.6.6; R ``.hinweise_sammeln``): Ergebnis das
    der Einheit, ein ``dict`` mit dem Schlüssel ``hinweise`` (Texte in der Reihenfolge des Auftretens). Mit
    ``warnungen=True`` (seit 1.6.7, Studien über ``simulation()``) auch die Warnungen der Einheit (Klasse
    :class:`UserWarning` und Unterklassen, wie R's ``warning()``) unter ``warnungen``; andere Warnungen (etwa von
    numpy) verwirft die Einheit wie bisher."""
    global _HINWEISE, _HINWEISE_ZIEL
    alt, alt_ziel = _HINWEISE, _HINWEISE_ZIEL
    _HINWEISE, _HINWEISE_ZIEL = [], sys.stderr
    rec = None
    try:
        if warnungen:
            with warnings.catch_warnings(record=True) as rec:
                warnings.simplefilter("always")
                r = fn(*args)
        else:
            r = fn(*args)
    finally:
        h = _HINWEISE
        _HINWEISE, _HINWEISE_ZIEL = alt, alt_ziel
    if isinstance(r, dict):
        r["hinweise"] = h
        if warnungen:
            r["warnungen"] = [str(w.message) for w in rec if issubclass(w.category, UserWarning)]
    return r


def _lauf_sammeln(fn, *args):
    """Einheit einer Studie über ``simulation()`` mit gesammelten Hinweisen und Warnungen (seit 1.6.7; R
    ``.lauf_sammeln``): ``{"v": fn(*args), "hinweise": [...], "warnungen": [...]}``."""
    return _hinweise_sammeln(lambda: {"v": fn(*args)}, warnungen=True)


def _laeufe_ausgeben(out):
    """Hinweise und Warnungen der Einheiten nach der Studie ausgeben (R ``.laeufe_ausgeben``); Ergebnis die Tabelle für
    das Attribut ``warnings`` (Spalten ``warning``, ``count``) oder ``None``."""
    _hinweise_ausgeben([o.get("hinweise") for o in out])
    return _warnungen_ausgeben([o.get("warnungen") for o in out])


def _warnungen_ausgeben(ws):
    """Gesammelte Warnungen der Einheiten (seit 1.6.7; R ``.warnungen_ausgeben``): jeder Text einmal in der Reihenfolge
    des ersten Auftretens, bei mehr als einem Auftreten mit der Anzahl (:class:`simlev.SimLevWarning`); Ergebnis die
    Tabelle für das Attribut ``warnings`` (Spalten ``warning``, ``count``) oder ``None`` ohne Warnung."""
    from ._pruefen import chk_msg
    zahl = {}
    for w in ws:
        for t in w or ():
            zahl[t] = zahl.get(t, 0) + 1
    if not zahl:
        return None
    for t, k in zahl.items():
        _sw.warn(chk_msg("bs.mehrfach", t, k) if k > 1 else t, stacklevel=3)
    return pd.DataFrame({"warning": list(zahl.keys()), "count": np.array(list(zahl.values()), dtype=np.int64)})


def _hinweise_ausgeben(hs) -> None:
    """Gesammelte Hinweise der Einheiten ausgeben (R ``.hinweise_ausgeben``): jeder Text einmal in der Reihenfolge des
    ersten Auftretens, bei mehr als einem Auftreten mit der Anzahl."""
    from ._pruefen import chk_msg
    zahl = {}
    for h in hs:
        for t in h or ():
            zahl[t] = zahl.get(t, 0) + 1
    for t, k in zahl.items():
        _message(chk_msg("bs.mehrfach", t, k) if k > 1 else t)


def _fmt1(x, **kw) -> str:
    """R-``format(x)`` einer Zahl/Zeichenkette als Text, mehrere Werte als ``paste(…, collapse = ", ")``."""
    r = _fmt.format(x, **kw)
    if isinstance(r, str):
        return r
    return ", ".join(str(s) for s in np.asarray(r, dtype=object).ravel())


def _unique(seq) -> list:
    """``unique()`` einer Liste in Reihenfolge des ersten Auftretens (Vergleich über ``in``)."""
    out = []
    for s in seq:
        if s not in out:
            out.append(s)
    return out


def _fp_quiet(f):
    """``(f(), True)``, wenn ``f`` ohne Gleitkomma-Ausnahme läuft, die im aktuellen ``np.errstate`` gemeldet würde
    (diese werden für den Versuch zu Fehlern); sonst ``(None, False)`` ohne Meldung. Seit 1.6.4
    für die Wiederverwendung eines Zwischenergebnisses: ohne Ausnahme hätte auch eine zweite Rechnung nichts
    gemeldet (für Rechnungen, die sonst nur über numpy melden können)."""
    st = {k: ("ignore" if v == "ignore" else "raise") for k, v in np.geterr().items()}
    try:
        with np.errstate(**st):
            return f(), True
    except FloatingPointError:
        return None, False


def _match_days(a, b) -> np.ndarray:
    """``match(a, b)`` für Tage (0-basiert, -1 = kein Treffer). Für Gleitkommafelder seit 1.6.7 im Kern
    (``sl_kal_match``: erster Treffer, 0 = -0, NaN ohne Treffer); sonst wie bisher."""
    av = np.asarray(a)
    bv = np.asarray(b)
    if av.ndim == 1 and bv.ndim == 1 and av.dtype.kind == "f" and bv.dtype.kind == "f":
        pos = np.empty(av.size, dtype=np.int64)
        _cext.slc_kal_match(np.ascontiguousarray(av, dtype=np.float64), np.ascontiguousarray(bv, dtype=np.float64), pos)
        return pos - 1
    pos = {}
    for i, v in enumerate(b):
        if v not in pos:
            pos[v] = i
    return np.array([pos.get(v, -1) for v in a], dtype=np.int64)


# ── Kalender-, Füll- und Haltebausteine im Kern (seit 1.6.7, core/slc_kal.cpp) ─────────────────────────────────
# Einheiten wie SL_KAL_*: 0 Tag, 1 Woche (ISO), 2 Monat, 3 Quartal, 4 Jahr; Füllungen wie SL_FUELL_*.
_KAL_EINHEIT = {"day": 0, "week": 1, "month": 2, "quarter": 3, "year": 4}


def _f64(x):
    return np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())


def _kal_key(day, unit):
    """Periodenschlüssel je Tag (int64; gleich genau dann, wenn dieselbe Woche/Monat/Quartal/Jahr)."""
    d = _f64(day)
    key = np.empty(d.size, dtype=np.int64)
    _cext.slc_kal_key(d, _KAL_EINHEIT[unit], key)
    return key


def _kal_period_last(day, unit):
    """Letzte Zeile je Periode (1-basiert, int64); ``"day"``: alle Zeilen."""
    d = _f64(day)
    idx = np.empty(d.size, dtype=np.int64)
    m = _cext.slc_kal_period_last(d, _KAL_EINHEIT[unit], idx)
    return idx[:m]


def _kal_add_months(day, k):
    """Tage + k Kalendermonate auf das Monatsende begrenzt (float-Tage, NA bei NA in Tag oder k; Recycling)."""
    d, kk = _f64(day), _f64(k)
    out = np.empty(0 if not d.size or not kk.size else max(d.size, kk.size))
    _cext.slc_kal_add_months(d, kk, out)
    return out


def _kal_seq_month(day, k, unit):
    """Zweites Element von ``seq.Date(Tag, by = "k months|years", length.out = 2)`` je Tag (float-Tage, ohne Begrenzung
    auf das Monatsende; seit 1.6.7)."""
    d = _f64(day)
    out = np.empty(d.size)
    _cext.slc_kal_seq_month(d, int(k), _KAL_EINHEIT[unit], out)
    return out


def _kal_anniv_ends(day, step, zus=False):
    """Jahrestage ab dem ersten Tag (step Monate): letzte Zeile je Ziel (1-basiert, int64); mit ``zus`` (seit 1.6.7)
    dazu die Zahl der Ziele, die auf eine schon belegte Zeile fielen."""
    d = _f64(day)
    idx = np.empty(d.size, dtype=np.int64)
    m, nz = _cext.slc_kal_anniv_ends(d, int(step), idx)
    return (idx[:m], int(nz)) if zus else idx[:m]


def _kal_asof(t, x, vor):
    """Zahl der ``t <= x`` je x (findInterval; ``vor``: mindestens 1); x NA -> -1."""
    xx = _f64(x)
    pos = np.empty(xx.size, dtype=np.int64)
    _cext.slc_kal_asof(_f64(t), xx, bool(vor), pos)
    return pos


def _kal_hold(n, rows, M):
    """Werte der Zeilen von M (mr x nc) an den Entscheidungszeilen ``rows`` bis zur nächsten halten (n x nc)."""
    M = np.asarray(M, dtype=np.float64)
    mr, nc = M.shape
    out = np.empty((nc, int(n)))
    _cext.slc_kal_hold(int(n), _f64(rows), mr, np.ascontiguousarray(M.T), out)
    return np.ascontiguousarray(out.T)


def _kal_spalte(x, fuell, rolle=0):
    """Spalte füllen (Kern ``sl_kal_spalte``; ``fuell`` wie SL_FUELL_*, Rolle seit 1.6.7 nur durchgereicht)."""
    xx = _f64(x)
    out = np.empty(xx.size)
    _cext.slc_kal_spalte(xx, int(rolle), int(fuell), out)
    return out


def _kal_ppy(day, zaehlt=None, regel=0):
    """Perioden je Jahr (Kern ``sl_kal_ppy``; regel 0 (m - 1)/Spanne, 1 m/Spanne, 2 m/max(Spanne, 1e-9))."""
    z = None if zaehlt is None else np.ascontiguousarray(np.asarray(zaehlt, dtype=np.int32).ravel())
    return _cext.slc_kal_ppy(_f64(day), z, int(regel))


def _kal_fenster(day, modus, breite):
    """Erste Zeile (1-basiert) des Fensters je Zeile (modus 0 Zeilen, 1 Kalendertage)."""
    d = _f64(day)
    lo = np.empty(d.size, dtype=np.int64)
    _cext.slc_kal_fenster(d, int(modus), float(breite), lo)
    return lo


def _kal_pfadtage(n, start, daten=None):
    """Tage der Pfade ab ``start`` (Kern ``sl_kal_pfadtage``; seit 1.6.7 eine Zeile je Handelstag: Abstände der Tage
    ``daten`` der Daten, ohne sie Montag bis Freitag)."""
    out = np.empty(int(n))
    _cext.slc_kal_pfadtage(float(start), None if daten is None else _f64(daten), out)
    return out


def _kal_termin(handel, n, k, rows, lag):
    """Ausführungszeilen (Kern ``sl_kal_termin``, seit 1.6.7): ``handel`` Handelstage n × k (0/1, spaltenweise) oder
    ``None`` (alle Zeilen), ``rows`` Zeilen 1 … n oder ``None`` (alle); lag ≥ 1 der lag-te Handelstag nach der Zeile,
    0 der erste ab der Zeile; nach dem Ende n + 1. Ergebnis int64 (m × k, spaltenweise)."""
    h = None if handel is None else np.ascontiguousarray(np.asarray(handel, dtype=np.int32).ravel(order="F"))
    r = None if rows is None else np.ascontiguousarray(np.asarray(rows, dtype=np.int64).ravel())
    m = int(n) if r is None else r.size
    eff = np.empty(m * int(k), dtype=np.int64)
    _cext.slc_kal_termin(h, int(n), int(k), r, int(lag), eff)
    return eff


# Datenaufbereitung (seit 1.6.7): Kalender, Spaltenschritt von series_align, series_align_macro, series_splice, Umrechnen
_KAL_KALENDER = {"day": 0, "union": 1, "intersect": 2}
_KAL_FUELL_ALIGN = {"none": 0, "locf": 2, "linear": 4}
_KAL_TRANSFORM = {"level": 0, "yoy": 1, "mom": 2, "diff": 3, "yoy_diff": 4}


def _kal_kalender(art, tage, lo, hi):
    """Kalender von ``series_align`` (``art`` day/union/intersect) aus den Tagen je Quelle (Liste), auf [lo, hi]."""
    ln = np.array([len(t) for t in tage], dtype=np.int64)
    tt = _f64(np.concatenate([np.asarray(t, dtype=np.float64) for t in tage]) if len(tage) else [])
    a = _KAL_KALENDER[art]
    out = np.empty(_cext.slc_kal_kalender(a, ln, tt, float(lo), float(hi), None))
    m = _cext.slc_kal_kalender(a, ln, tt, float(lo), float(hi), out)
    return out[:m]


def _kal_align_col(dates, fdates, fvals, fill, von, bis, max_gap, rolle=0):
    """Spaltenschritt von ``series_align``: (Werte, filled, Zahl der langen Lücken); linear mit einem Wert: RError wie
    ``_fill_na``."""
    d = _f64(dates)
    out = np.empty(d.size)
    fl = np.empty(d.size, dtype=np.int32)
    try:
        nl = _cext.slc_kal_align_col(d, _f64(fdates), _f64(fvals), int(rolle), _KAL_FUELL_ALIGN[fill], float(von),
                                     float(bis), float(max_gap), out, fl)
    except ValueError as e:
        from ._r.linalg import RError
        raise RError(str(e)) from None   # Typ wie bis 1.6.6 (approx in _fill_na)
    return out, fl.astype(bool), nl


def _kal_raster(day, cols):
    """Kalenderraster einer Stufenreihe im Kern (``sl_kal_raster``, seit 1.6.7): Zeilentage ``day``, Spalten ``cols``
    -> ``(zeile (0-basiert), [Spalten auf dem Raster], Rastertage)`` bzw. ``None``, wenn die Tage nicht streng
    steigen oder das Raster zu lang wäre."""
    d = _f64(day)
    k = len(cols)
    z = np.empty(d.size, dtype=np.int64)
    g = int(_cext.slc_kal_raster(d, None, k, z, None, None))
    if g < 0:
        return None
    X = np.ascontiguousarray(np.concatenate([_f64(c) for c in cols]) if k else np.empty(0), dtype=np.float64)
    XG = np.empty(g * k)
    tage = np.empty(g)
    if g > 0:
        _cext.slc_kal_raster(d, X, k, None, XG, tage)
    return z - 1, [XG[j * g:(j + 1) * g] for j in range(k)], tage


def _kal_macro(md, v, periods, transform, lag, lag_unit, dates, avail=None):
    """``series_align_macro`` im Kern: Werte je Datum (periods 0 = aus den Datumsabständen; seit 1.6.7 ``avail``
    Veröffentlichungstage je Wert oder None)."""
    d = _f64(dates)
    out = np.empty(d.size)
    _cext.slc_kal_macro(_f64(md), _f64(v), int(periods), _KAL_TRANSFORM[transform],
                        None if avail is None else _f64(avail), float(lag),
                        0 if lag_unit == "day" else 2, d, out)
    return out


def _kal_splice(V, Fl):
    """``series_splice`` im Kern: V (n x nc), Fl (n x nc bool) oder None -> (Niveau, Quelle 0 ... nc, erste Zeile)."""
    V = np.asarray(V, dtype=np.float64)
    n = V.shape[0]
    lv = np.empty(n)
    src = np.empty(n, dtype=np.int32)
    F = None if Fl is None else np.ascontiguousarray(np.asarray(Fl, dtype=np.int32).T)
    a = _cext.slc_kal_splice(np.ascontiguousarray(V.T), F, n, lv, src)
    return lv, src, a


def _kal_umrechnen(x, f, modus, fb=0.0):
    """Reihe mit Reihe umrechnen (modus 0 teilen, 1 malnehmen, 2 (x / f) * fb; linke NaN-Regel wie R)."""
    xx = _f64(x)
    out = np.empty(xx.size)
    _cext.slc_kal_umrechnen(xx, _f64(f), int(modus), float(fb), out)
    return out


def _colmeans(X):
    """``colMeans`` über den Kern (long-double-Summe / n wie R); bei 0 Zeilen +NaN je Spalte (R und ``r_colmeans``:
    −NaN, Teil B M-U3; unverändert). Seit 1.6.3 eine Fassung für dependence, overfitting und tactical."""
    X = np.asarray(X, dtype=np.float64)
    if X.shape[0] == 0:
        return np.full(X.shape[1], math.nan)
    return r_colmeans(X)


def _rank_avg(x):
    """``rank(x)`` mit ``ties.method = "average"`` (overfitting, param_search)."""
    from ._r.stats import rank
    return np.asarray(rank(np.asarray(x, dtype=np.float64)), dtype=np.float64)


def _is_strategy(s) -> bool:
    """Ist ``s`` eine :class:`simlev.Strategy` (``create_strategy()``)?"""
    from .config import Strategy
    return isinstance(s, Strategy)


def _pmatch(value: str, choices: tuple) -> int | None:
    """``pmatch(value, choices)`` für eine Zeichenkette: Index der genauen bzw. eindeutigen Teilübereinstimmung."""
    if value in choices:
        return choices.index(value)
    if not value:
        return None
    hits = [i for i, c in enumerate(choices) if c.startswith(value)]
    return hits[0] if len(hits) == 1 else None


def _match_arg(arg: Any, choices: Iterable[str], argname: str | None = None, fn: str | None = None) -> str:
    """R's ``match.arg(arg, choices)`` (R 4.3.3, ``base/R/match.R``): ``None`` oder der vollständige Auswahlvektor
    ergeben die erste Wahl, eindeutige Präfixe werden ergänzt; Prüfungen und Meldungen wortgleich zu R.
    Seit 1.6.1 die einzige Fassung (bis 1.6.0 daneben eine zweite aus ``data_prep`` ohne R's Meldungen bei einer
    Wahl, leerem oder nicht textförmigem Vektor). Seit 1.6.7 mit ``fn`` (Funktion) und ``argname``: jede Ablehnung
    mit der Paketmeldung ``auswahl`` (R ``.sl_arg``); ohne ``fn`` die Meldungen von R's ``match.arg``.
    """
    choices = tuple(choices)
    if fn is not None:
        try:
            return _match_arg(arg, choices)
        except ValueError:
            from ._pruefen import chk_stop
            chk_stop("auswahl", fn, argname, ", ".join('"%s"' % c for c in choices))
    if arg is None:
        return choices[0]
    if isinstance(arg, (list, tuple, np.ndarray)):
        vals = list(arg)
        if not all(isinstance(v, str) for v in vals):
            raise ValueError("'arg' must be NULL or a character vector")
        if tuple(vals) == choices:
            return choices[0]
        if len(vals) > 1:
            raise ValueError("'arg' must be of length 1")
        arg = vals[0] if vals else ""
    if not isinstance(arg, str):
        raise ValueError("'arg' must be NULL or a character vector")
    i = _pmatch(arg, choices)
    if i is None:
        chs = [c for c in dict.fromkeys(choices) if c]
        raise ValueError(("'arg' should be %s" if len(chs) == 1 else "'arg' should be one of %s")
                         % ", ".join("\u201c%s\u201d" % c for c in chs))
    return choices[i]


def _da_rv(art, x, par, nout):
    """Rechnungen von deep_analysis, data_prep und den gemeinsamen Hilfen im Kern (seit 1.6.7; ``research_vec`` op 59,
    Arten in ``core/research_core_impl.h``)."""
    out = np.empty(int(nout))
    _cext.research_vec(59, np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel()),
                       np.ascontiguousarray(np.concatenate(([float(art)], np.asarray(par, dtype=np.float64).ravel()))),
                       out)
    return out


def _which_max(v, empty=None):
    """R's ``which.max`` (0-basiert): erster Index des größten Werts, NA und NaN übergangen; ``empty``, wenn es
    keinen gibt (R: ``integer(0)``). Seit 1.6.1 eine Fassung für alle Module (bis 1.6.0 je Modul eine Kopie); seit
    1.6.7 im Kern (op 59 Art 8)."""
    k = int(_da_rv(8, v, [1], 1)[0])
    return empty if k == 0 else k - 1


def _which_min(v, empty=None):
    """R's ``which.min`` (0-basiert) wie :func:`_which_max`."""
    k = int(_da_rv(8, v, [0], 1)[0])
    return empty if k == 0 else k - 1


_EPOCH = np.datetime64("1970-01-01", "D")


def _days(d):
    """Datum (``datetime64``-Feld) → Tage seit 1970 als float64 (NaT → NA); andere Eingaben als float64. Seit 1.6.1
    eine Fassung für ``deep_analysis`` und ``tactical`` (``data_prep._days`` liest zusätzlich Text und Einheiten,
    ``dependence``/``overfitting``/``sensitivity`` liefern NaN bzw. ganze Zahlen und bleiben eigene Fassungen)."""
    a = np.asarray(d)
    if a.dtype.kind == "M":
        a = a.astype("datetime64[D]")
        out = (a - _EPOCH).astype(np.int64).astype(np.float64)
        out[np.isnat(a)] = NA_REAL
        return out
    return np.asarray(a, dtype=np.float64)


def _dates(days):
    """Tage seit 1970 (float) → ``datetime64[D]``-Feld (NaN → NaT; Bruchteile zur Null hin abgeschnitten). Seit 1.6.1
    eine Fassung für ``deep_analysis`` und ``tactical`` (``data_prep._as_dates`` rundet ab und bleibt eigen)."""
    a = np.asarray(days, dtype=np.float64)
    out = np.full(a.shape, np.datetime64("NaT", "D"), dtype="datetime64[D]")
    # seit 1.6.4: nur endliche Tageszahlen im Bereich von int64; ±Inf und |x| >= 2^63 ergeben NaT
    # (wie NA in R) auf jeder Plattform, ohne undefinierte Umwandlung (bis 1.6.3 x86 zufällig NaT mit Warnung)
    with np.errstate(invalid="ignore"):
        ok = np.isfinite(a) & (np.abs(a) < 2.0 ** 63)
    out[ok] = _EPOCH + a[ok].astype(np.int64).astype("timedelta64[D]")
    return out


def _fmt_vec(f, v):
    """``sprintf(f, v)`` als object-Feld (auch für eine Zahl)."""
    out = _fmt.sprintf(f, np.asarray(v, dtype=np.float64))
    if isinstance(out, str):
        out = np.array([out], dtype=object)
    return np.asarray(out, dtype=object)


def _cov2cor(V):
    """``stats::cov2cor`` über den C-Kern ``sl_r_cov2cor`` (``_r.stats_cor.cov2cor``; seit 1.6.4, bis 1.6.3 eine eigene
    Fassung wie R vor 4.x ohne Warnung): bei Diagonale 0, negativ oder NA wie R 4.3.3 NaN neben der Diagonale und die
    Warnung "diag(V) had non-positive or NA entries; the non-finite result may be dubious". Ergebnis als
    zusammenhängendes float64-Feld wie bisher."""
    return np.ascontiguousarray(_stats().cov2cor(np.asarray(V, dtype=np.float64)), dtype=np.float64)


def _num_col(v):
    """``as.numeric`` einer Spalte; NA/NaN-Bitmuster numerischer Spalten bleiben erhalten (sonst NA)."""
    if getattr(v, "dtype", None) is not None and v.dtype.kind == "f":
        return v.to_numpy(dtype=np.float64, copy=True)
    return pd.to_numeric(v, errors="coerce").to_numpy(dtype=np.float64, na_value=NA_REAL)


def _n_tage(n: Any) -> str:
    """``.n_tage()``: "1 Tag" bzw. "n Tage"."""
    s = n if isinstance(n, str) else "%d" % int(n)
    return "1 Tag" if s == "1" else s + " Tage"
