"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _kal_asof()  Zahl der ``t <= x`` je x (findInterval; ``vor``: mindestens 1); x NA -> -1.
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_kal_asof); Rechnung in slc_gka_kal.cpp (src/core/, Kopien von
  core/).
"""
from __future__ import annotations


import numpy as np

from . import _ext as _cext


def _kal_asof(t, x, vor):
    """Zahl der ``t <= x`` je x (findInterval; ``vor``: mindestens 1); x NA -> -1."""
    xx = _f64(x)
    pos = np.empty(xx.size, dtype=np.int64)
    _cext.slc_kal_asof(_f64(t), xx, bool(vor), pos)
    return pos


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_util import _f64  # noqa: E402
