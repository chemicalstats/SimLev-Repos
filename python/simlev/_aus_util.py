"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _is_num_scalar()
  _ext()
  _fp_quiet()
  _da_rv()
  _days()
Hüllen im Modul simlev._ext: src/_ext_iba.cpp (research_vec).
"""
from __future__ import annotations

import importlib

import numpy as np

from . import _ext as _cext
from ._r.rnum import NA_REAL


def _is_num_scalar(x) -> bool:
    """Zahl als Skalar (int, float, numpy), kein Wahrheitswert (seit 1.6.4 eine Fassung für deep_analysis und
    scenarios)."""
    return isinstance(x, (int, float, np.integer, np.floating)) and not isinstance(x, (bool, np.bool_))


def _ext(mod, name):
    """Funktion ``name`` aus ``simlev.<mod>`` (spät geladen; parallel portierte Module)."""
    return getattr(importlib.import_module("simlev." + mod), name)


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


def _da_rv(art, x, par, nout):
    """Rechnungen von deep_analysis, data_prep und den gemeinsamen Hilfen im Kern (seit 1.7.0; ``research_vec`` op 59,
    Arten in ``core/slk_por_research.h``)."""
    out = np.empty(int(nout))
    _cext.research_vec(59, np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel()),
                       np.ascontiguousarray(np.concatenate(([float(art)], np.asarray(par, dtype=np.float64).ravel()))),
                       out)
    return out


def _days(d):
    """Datum (``datetime64``-Feld) → Tage seit 1970 als float64 (NaT → NA); andere Eingaben als float64. Seit 1.6.1
    eine Fassung für ``deep_analysis`` und ``tactical`` (``_kon_data_prep._days`` liest zusätzlich Text und Einheiten,
    ``dependence``/``overfitting``/``sensitivity`` liefern NaN bzw. ganze Zahlen und bleiben eigene Fassungen)."""
    a = np.asarray(d)
    if a.dtype.kind == "M":
        a = a.astype("datetime64[D]")
        out = (a - _EPOCH).astype(np.int64).astype(np.float64)
        out[np.isnat(a)] = NA_REAL
        return out
    return np.asarray(a, dtype=np.float64)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_util import _EPOCH  # noqa: E402
