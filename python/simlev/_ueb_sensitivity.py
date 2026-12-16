"""Parameterstudien um ``simulation()`` (R: ``ueb_sensitivity.R``).

Diese Datei enthält:
  _sens_best_line()
Hüllen im Modul simlev._ext: src/_ext_ueb.cpp (slc_bst_richtung); src/_ext_ueb_research.cpp (ueb_best_line);
  Rechnung in
  slc_ueb_bst.cpp (src/core/, Kopien von core/).
"""
from __future__ import annotations


import numpy as np

from . import _ext as _cext  # seit 1.7.0


def _sens_best_line(v, metric):
    """Linie beim besten Wert (seit 1.7.0): Richtung aus dem Kern (Regel 1); (Zeile 1-basiert, 0 Maximum /
    1 Minimum), Zeile 0 ohne Linie (Kennzahl ohne Richtung oder ohne Wert)."""
    r = int(_cext.slc_bst_richtung(metric, 1))
    vv = np.ascontiguousarray(np.asarray(v, dtype=np.float64))
    o = np.empty(1)
    _cext.ueb_best_line(vv, float(vv.size), float(r), o)   # im Kern (ueb_best_line)
    return (int(o[0]), 0 if o[0] == 0 else r)
