"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _unique()
  _dates()
"""
from __future__ import annotations


import numpy as np


def _unique(seq) -> list:
    """``unique()`` einer Liste in Reihenfolge des ersten Auftretens (Vergleich über ``in``)."""
    out = []
    for s in seq:
        if s not in out:
            out.append(s)
    return out


def _dates(days):
    """Tage seit 1970 (float) → ``datetime64[D]``-Feld (NaN → NaT; Bruchteile zur Null hin abgeschnitten). Seit 1.6.1
    eine Fassung für ``deep_analysis`` und ``tactical`` (``_kon_data_prep._as_dates`` rundet ab und bleibt eigen)."""
    a = np.asarray(days, dtype=np.float64)
    out = np.full(a.shape, np.datetime64("NaT", "D"), dtype="datetime64[D]")
    # seit 1.6.4: nur endliche Tageszahlen im Bereich von int64; ±Inf und |x| >= 2^63 ergeben NaT
    # (wie NA in R) auf jeder Plattform, ohne undefinierte Umwandlung (bis 1.6.3 x86 zufällig NaT mit Warnung)
    with np.errstate(invalid="ignore"):
        ok = np.isfinite(a) & (np.abs(a) < 2.0 ** 63)
    out[ok] = _EPOCH + a[ok].astype(np.int64).astype("timedelta64[D]")
    return out


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_util import _EPOCH  # noqa: E402
