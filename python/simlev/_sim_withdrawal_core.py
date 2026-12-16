"""Entnahme-Kerne (Python-Hüllen um den gemeinsamen Kern), Teilmodul.

Diese Datei enthält:
  wd_tariff_check()
Hüllen im Modul simlev._ext: src/_ext_sim.cpp (wd_tariff_check).
"""
from __future__ import annotations

import numpy as np

from . import _ext
from ._r.rnum import _c64 as _f64   # zusammenhängendes float64-Feld (seit 1.6.4 eine Fassung)


def wd_tariff_check(par, x, mode):
    """Zugang zum Tarifkern (seit 1.7.0; R ``.wd_tariff_check``): mode 1 ESt, 2 Soli, 4 x nach § 32a, 5 Grenzsteuersatz
    je Wert; 6 Beispielwerte (Matrix n x 4: ESt, Soli, Durchschnitt, Grenzsatz); 3 Jahresabschluss (x n x 5, Ergebnis
    n x 25)."""
    x = np.asarray(x, dtype=np.float64)
    mode = int(mode)
    if mode == 3:
        n = x.shape[0]
        out = np.empty(n * 25)
        _ext.wd_tariff_check(_f64(par), np.ascontiguousarray(x.ravel(order="F")), 3, out)
        return out.reshape((n, 25), order="F")
    xv = _f64(np.atleast_1d(x).ravel())
    out = np.empty(xv.size * (4 if mode == 6 else 1))
    _ext.wd_tariff_check(_f64(par), xv, mode, out)
    return out.reshape((xv.size, 4), order="F") if mode == 6 else out
