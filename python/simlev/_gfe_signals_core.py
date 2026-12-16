"""Python-Hüllen rollierender Kerne und der Forschungskerne (über ``simlev._ext``), Teilmodul.

Diese Datei enthält:
  _I32
  _n32()
  roll_mean_core()
  roll_cov_core()  ``.roll_cov_core(x, y, n)``: rollierende Kovarianz (Populationsform, Zwei-Pass).
Hüllen im Modul simlev._ext: src/_ext_gfe.cpp (roll_cov_core, roll_mean_core).
"""
from __future__ import annotations


import numpy as np

from . import _ext

__all__ = ["roll_mean_core"]


_I32 = 2147483647


def _n32(n):
    """Fensterlänge wie R's ``as.integer`` für den Kern: außerhalb von int32 bleibt sie außerhalb von
    1 … Länge (der Kern liefert dann nur NA)."""
    return min(max(int(n), -_I32 - 1), _I32)


def roll_mean_core(x, n):
    """``.roll_mean_core(x, n)``: rollierender Mittelwert mit kompensierter Summe (Neumaier).

    Fenster der Länge ``n`` einschließlich der aktuellen Zeile; NA für
    Fenster mit nicht endlichen Werten. Die Summe wird alle 4096 Schritte neu
    aufgebaut.
    """
    x = np.asarray(x, dtype=np.float64).ravel()
    out = np.empty(x.size)
    _ext.roll_mean_core(np.ascontiguousarray(x), _n32(n), out)
    return out


# R's NA_real_ ist ein signalisierendes NaN; numpy-Warnungen "invalid value" unterdrücken (R kennt sie nicht).
roll_mean_core = np.errstate(invalid="ignore")(roll_mean_core)
