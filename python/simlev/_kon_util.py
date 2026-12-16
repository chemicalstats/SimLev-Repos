"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält: _kal_add_months(), _kal_ppy(), _KAL_KALENDER, _KAL_FUELL_ALIGN, _KAL_TRANSFORM,
  _kal_kalender(), _kal_align_col(), _kal_macro(), _kal_splice(), _kal_umrechnen(), EPOCH, EPOCH_ORD, from_days(),
  fmt_date(), _da_rv(), _unique().
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_kal_add_months, slc_kal_kalender, slc_kal_ppy);
  src/_ext_kon.cpp (slc_kal_align_col, slc_kal_macro, slc_kal_splice, slc_kal_umrechnen); Rechnung in
  slc_gka_kal.cpp, slc_gka_kal.h, slc_kon_kal.cpp, slc_kon_kal.h (src/core/, Kopien von core/).
"""
from __future__ import annotations

import datetime as _dt

import numpy as np

from . import _ext as _cext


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


EPOCH = _dt.date(1970, 1, 1)


EPOCH_ORD = EPOCH.toordinal()


def from_days(z: int) -> _dt.date:
    return _dt.date.fromordinal(int(z) + EPOCH_ORD)


def fmt_date(z: int) -> str:
    return from_days(z).isoformat()


def _da_rv(art, x, par, nout):
    """Rechnungen von deep_analysis, data_prep und den gemeinsamen Hilfen im Kern (seit 1.7.0; ``research_vec`` op 59,
    Arten in ``core/slk_iba_verteiler.h``)."""
    out = np.empty(int(nout))
    _cext.research_vec(59, np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel()),
                       np.ascontiguousarray(np.concatenate(([float(art)], np.asarray(par, dtype=np.float64).ravel()))),
                       out)
    return out


def _unique(seq) -> list:
    """``unique()`` einer Liste in Reihenfolge des ersten Auftretens (Vergleich über ``in``)."""
    out = []
    for s in seq:
        if s not in out:
            out.append(s)
    return out


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_util import _f64  # noqa: E402
