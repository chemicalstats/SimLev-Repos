"""Vertiefte Auswertung gespeicherter Ergebnisse.

Diese Datei enthält:
  _NAN
  _to_date_days()  ``.to_date(x, what)`` (Teil A) → Tage als float64.
"""
from __future__ import annotations


# Grafik: Bausteine des Stils Analysegrafiken und Zahlen wie in Julia aus _iau_svg.py
from ._gnu_util import _days
from ._gnu_util import _ext


_NAN = float("nan")   # R-NaN (z. B. mean() leerer Vektoren)


def _to_date_days(x, what):
    """``.to_date(x, what)`` (Teil A) → Tage als float64."""
    return _days(_ext("_gnu_data_prep", "_to_date")(x, what))
