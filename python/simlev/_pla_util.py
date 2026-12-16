"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _kal_seq_month()
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_kal_seq_month); Rechnung in slc_gka_kal.cpp (src/core/, Kopien
  von core/).
"""
from __future__ import annotations


import numpy as np

from . import _ext as _cext


def _kal_seq_month(day, k, unit):
    """Zweites Element von ``seq.Date(Tag, by = "k months|years", length.out = 2)`` je Tag (float-Tage, ohne Begrenzung
    auf das Monatsende; seit 1.7.0)."""
    d = _f64(day)
    out = np.empty(d.size)
    _cext.slc_kal_seq_month(d, int(k), _KAL_EINHEIT[unit], out)
    return out


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_util import _KAL_EINHEIT  # noqa: E402
from ._kon_util import _f64  # noqa: E402
