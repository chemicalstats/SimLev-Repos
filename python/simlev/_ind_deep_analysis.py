"""Vertiefte Auswertung gespeicherter Ergebnisse.

Diese Datei enthält:
  _stats()
  _key_year()
"""
from __future__ import annotations

import importlib


from ._r import fmt as _fmt
# Grafik: Bausteine des Stils Analysegrafiken und Zahlen wie in Julia aus _iau_svg.py
from ._tak_util import _dates


# ═══════════════════════════════════════════════════════════════════════════
# Gemeinsame Hilfen (auch für _pla_planning.py und _ind_analysis_tests.py)
# ═══════════════════════════════════════════════════════════════════════════

def _stats(name):
    return getattr(importlib.import_module("simlev._r.stats"), name)


def _key_year(days):
    return [str(s) for s in _fmt.format_date(_dates(days), "%Y")]
