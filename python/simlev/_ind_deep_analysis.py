"""Vertiefte Auswertung gespeicherter Ergebnisse.

Diese Datei enthält:
  _stats()
  _key_year()
  _message()
  _s()
  _sp()
"""
from __future__ import annotations

import importlib

import numpy as np


from ._r import fmt as _fmt
# Grafik: Bausteine des Stils Analysegrafiken und Zahlen wie in Julia aus _iau_svg.py
from ._gnu_util import _dates


# ═══════════════════════════════════════════════════════════════════════════
# Gemeinsame Hilfen (auch für _pla_planning.py und _ind_analysis_tests.py)
# ═══════════════════════════════════════════════════════════════════════════

def _stats(name):
    return getattr(importlib.import_module("simlev._r.stats"), name)


def _key_year(days):
    return [str(s) for s in _fmt.format_date(_dates(days), "%Y")]


def _message(text):
    """``message()``: Hinweis auf stderr (seit 1.6.6 über ``_gnu_util._message``, in Studien gesammelt)."""
    from ._gnu_util import _message as m
    m(text)


def _s(x):
    """Erstes Element einer fmt-Ausgabe als ``str``."""
    if isinstance(x, str):
        return x
    return str(np.asarray(x, dtype=object).ravel()[0])


def _sp(fmtstr, *args):
    return _s(_fmt.sprintf(fmtstr, *args))
