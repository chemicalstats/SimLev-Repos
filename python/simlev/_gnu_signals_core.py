"""Python-Hüllen rollierender Kerne und der Forschungskerne (über ``simlev._ext``), Teilmodul.

Diese Datei enthält:
  research_vec()
Hüllen im Modul simlev._ext: src/_ext_iba.cpp (research_vec).
"""
from __future__ import annotations


import numpy as np

from . import _ext

__all__ = ["research_vec"]


def research_vec(op, x, par, nout):
    """``.research_vec(op, x, par, nout)``: Hilfskerne seit 1.6.5 (``core/slk_iba_verteiler.h``, ``research_vec``):
    1 erwartetes Maximum von N Standardnormalen, 2 harmonische Summe wie R, 3 Risikozustand der Zielvolatilität,
    4 expandierender Median, 5 Drawdown-Polster; seit 1.7.0 die Statistik-Helfer (ops 11–22 und 39, Liste im Kommentar
    über ``research_vec`` im Kern) mit den Warnungen der Verteilungsbausteine."""
    x = np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())
    par = np.ascontiguousarray(np.asarray(par, dtype=np.float64).ravel())
    out = np.empty(int(nout))
    _ext.research_vec(int(op), x, par, out)
    return out
