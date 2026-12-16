"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _fmt1()
  _kal_anniv_ends()
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_kal_anniv_ends); Rechnung in slc_gka_kal.cpp, slc_gka_kal.h
  (src/core/, Kopien von core/).
"""
from __future__ import annotations


import numpy as np

from . import _ext as _cext
from ._r import fmt as _fmt


def _fmt1(x, **kw) -> str:
    """R-``format(x)`` einer Zahl/Zeichenkette als Text, mehrere Werte als ``paste(…, collapse = ", ")``."""
    r = _fmt.format(x, **kw)
    if isinstance(r, str):
        return r
    return ", ".join(str(s) for s in np.asarray(r, dtype=object).ravel())


def _kal_anniv_ends(day, step, zus=False):
    """Jahrestage ab dem ersten Tag (step Monate): letzte Zeile je Ziel (1-basiert, int64); mit ``zus`` (seit 1.7.0)
    dazu die Zahl der Ziele, die auf eine schon belegte Zeile fielen."""
    d = _f64(day)
    idx = np.empty(d.size, dtype=np.int64)
    m, nz = _cext.slc_kal_anniv_ends(d, int(step), idx)
    return (idx[:m], int(nz)) if zus else idx[:m]


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_util import _f64  # noqa: E402
