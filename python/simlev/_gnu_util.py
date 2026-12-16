"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _stats()  Modul :mod:`simlev._r.stats` (spät geladen).
  _KAL_EINHEIT
  _kal_spalte()
  _kal_pfadtage()
  _num_col()
  _ext()
  _days()
  _HINWEISE
  _HINWEISE_ZIEL
  _message()
  _hinweise_sammeln()
  _f64()
  _EPOCH
  _dates()
  _quiet()
  _fmt1()
  _is_num()
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_kal_pfadtage, slc_kal_spalte); Rechnung in slc_gka_kal.cpp
  (src/core/, Kopien von core/).
"""
from __future__ import annotations

import importlib
import sys
import warnings

import numpy as np
import pandas as pd

from . import _ext as _cext
from ._r import fmt as _fmt
from ._r.rnum import NA_REAL


def _stats():
    """Modul :mod:`simlev._r.stats` (spät geladen)."""
    from ._r import stats
    return stats


# ── Kalender-, Füll- und Haltebausteine im Kern (seit 1.7.0, core/slc_gka_kal.cpp) ─────────────────────────────────
# Einheiten wie SL_KAL_*: 0 Tag, 1 Woche (ISO), 2 Monat, 3 Quartal, 4 Jahr; Füllungen wie SL_FUELL_*.
_KAL_EINHEIT = {"day": 0, "week": 1, "month": 2, "quarter": 3, "year": 4}


def _kal_spalte(x, fuell, rolle=0):
    """Spalte füllen (Kern ``sl_kal_spalte``; ``fuell`` wie SL_FUELL_*, Rolle seit 1.7.0 nur durchgereicht)."""
    xx = _f64(x)
    out = np.empty(xx.size)
    _cext.slc_kal_spalte(xx, int(rolle), int(fuell), out)
    return out


def _kal_pfadtage(n, start, daten=None):
    """Tage der Pfade ab ``start`` (Kern ``sl_kal_pfadtage``; seit 1.7.0 eine Zeile je Handelstag: Abstände der Tage
    ``daten`` der Daten, ohne sie Montag bis Freitag)."""
    out = np.empty(int(n))
    _cext.slc_kal_pfadtage(float(start), None if daten is None else _f64(daten), out)
    return out


def _num_col(v):
    """``as.numeric`` einer Spalte; NA/NaN-Bitmuster numerischer Spalten bleiben erhalten (sonst NA)."""
    if getattr(v, "dtype", None) is not None and v.dtype.kind == "f":
        return v.to_numpy(dtype=np.float64, copy=True)
    return pd.to_numeric(v, errors="coerce").to_numpy(dtype=np.float64, na_value=NA_REAL)


def _ext(mod, name):
    """Funktion ``name`` aus ``simlev.<mod>`` (spät geladen; parallel portierte Module)."""
    return getattr(importlib.import_module("simlev." + mod), name)


def _days(d):
    """Datum (``datetime64``-Feld) → Tage seit 1970 als float64 (NaT → NA); andere Eingaben als float64. Seit 1.6.1
    eine Fassung für ``deep_analysis`` und ``tactical`` (``_gnu_data_prep._days`` liest zusätzlich Text und Einheiten,
    ``dependence``/``overfitting``/``sensitivity`` liefern NaN bzw. ganze Zahlen und bleiben eigene Fassungen)."""
    a = np.asarray(d)
    if a.dtype.kind == "M":
        a = a.astype("datetime64[D]")
        out = (a - _EPOCH).astype(np.int64).astype(np.float64)
        out[np.isnat(a)] = NA_REAL
        return out
    return np.asarray(a, dtype=np.float64)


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


_EPOCH = np.datetime64("1970-01-01", "D")


def _dates(days):
    """Tage seit 1970 (float) → ``datetime64[D]``-Feld (NaN → NaT; Bruchteile zur Null hin abgeschnitten). Seit 1.6.1
    eine Fassung für ``deep_analysis`` und ``tactical`` (``_gnu_data_prep._as_dates`` rundet ab und bleibt eigen)."""
    a = np.asarray(days, dtype=np.float64)
    out = np.full(a.shape, np.datetime64("NaT", "D"), dtype="datetime64[D]")
    # seit 1.6.4: nur endliche Tageszahlen im Bereich von int64; ±Inf und |x| >= 2^63 ergeben NaT
    # (wie NA in R) auf jeder Plattform, ohne undefinierte Umwandlung (bis 1.6.3 x86 zufällig NaT mit Warnung)
    with np.errstate(invalid="ignore"):
        ok = np.isfinite(a) & (np.abs(a) < 2.0 ** 63)
    out[ok] = _EPOCH + a[ok].astype(np.int64).astype("timedelta64[D]")
    return out


def _quiet(fn):
    """numpy-Gleitkommawarnungen unterdrücken (R warnt bei Arithmetik nicht)."""
    import functools

    @functools.wraps(fn)
    def wrapper(*args, **kwargs):
        with np.errstate(all="ignore"):
            return fn(*args, **kwargs)
    return wrapper


def _fmt1(x, **kw) -> str:
    """R-``format(x)`` einer Zahl/Zeichenkette als Text, mehrere Werte als ``paste(…, collapse = ", ")``."""
    r = _fmt.format(x, **kw)
    if isinstance(r, str):
        return r
    return ", ".join(str(s) for s in np.asarray(r, dtype=object).ravel())


def _is_num(x) -> bool:
    return isinstance(x, (int, float, np.integer, np.floating)) and not isinstance(x, (bool, np.bool_))

