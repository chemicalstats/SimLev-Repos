"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält: _Missing(), _HINWEISE, _HINWEISE_ZIEL, _message(), _hinweise_sammeln(), _f64(),
  _kal_add_months(), _kal_ppy(), _KAL_KALENDER, _KAL_FUELL_ALIGN, _KAL_TRANSFORM, _kal_kalender(),
  _kal_align_col(), _kal_macro(), _kal_splice(), _kal_umrechnen(), _EPOCH.
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_kal_add_months, slc_kal_kalender, slc_kal_ppy);
  src/_ext_kon.cpp (slc_kal_align_col, slc_kal_macro, slc_kal_splice, slc_kal_umrechnen); Rechnung in
  slc_gka_kal.cpp, slc_gka_kal.h, slc_kon_kal.cpp, slc_kon_kal.h (src/core/, Kopien von core/).
"""
from __future__ import annotations

import sys
import warnings

import numpy as np

from . import _ext as _cext


class _Missing:
    """Platzhalter für ein R-Argument ohne Standardwert (R prüft ``missing()``; seit 1.6.3 eine Klasse für
    ``_sim_blocks``, ``param_search`` und ``tactical``)."""

    __slots__ = ()

    def __repr__(self) -> str:
        return "<missing>"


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
    ``warnungen=True`` (seit 1.7.0, Studien über ``simulation()``) auch die Warnungen der Einheit (Klasse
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


def _f64(x):
    return np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())


def _kal_add_months(day, k):
    """Tage + k Kalendermonate auf das Monatsende begrenzt (float-Tage, NA bei NA in Tag oder k; Recycling)."""
    d, kk = _f64(day), _f64(k)
    out = np.empty(0 if not d.size or not kk.size else max(d.size, kk.size))
    _cext.slc_kal_add_months(d, kk, out)
    return out


def _kal_ppy(day, zaehlt=None, regel=0):
    """Perioden je Jahr (Kern ``sl_kal_ppy``; regel 0 (m - 1)/Spanne, 1 m/Spanne, 2 m/max(Spanne, 1e-9))."""
    z = None if zaehlt is None else np.ascontiguousarray(np.asarray(zaehlt, dtype=np.int32).ravel())
    return _cext.slc_kal_ppy(_f64(day), z, int(regel))


# Datenaufbereitung (seit 1.7.0): Kalender, Spaltenschritt von series_align, series_align_macro, series_splice, Umrechnen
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


def _kal_macro(md, v, periods, transform, lag, lag_unit, dates, avail=None):
    """``series_align_macro`` im Kern: Werte je Datum (periods 0 = aus den Datumsabständen; seit 1.7.0 ``avail``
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


_EPOCH = np.datetime64("1970-01-01", "D")
