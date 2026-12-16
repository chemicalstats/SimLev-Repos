"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _which_max()
  _cov2cor()
"""
from __future__ import annotations


import numpy as np

from . import _ext as _cext


def _which_max(v, empty=None):
    """R's ``which.max`` (0-basiert): erster Index des größten Werts, NA und NaN übergangen; ``empty``, wenn es
    keinen gibt (R: ``integer(0)``). Seit 1.6.1 eine Fassung für alle Module (bis 1.6.0 je Modul eine Kopie); seit
    1.7.0 im Kern (por_which_minmax)."""
    o = np.empty(1)
    _cext.por_which_minmax(np.ascontiguousarray(np.asarray(v, dtype=np.float64).ravel()), 1.0, o)
    k = int(o[0])
    return empty if k == 0 else k - 1


def _cov2cor(V):
    """``stats::cov2cor`` über den C-Kern ``sl_r_cov2cor`` (``_r.stats_cor.cov2cor``; seit 1.6.4, bis 1.6.3 eine eigene
    Fassung wie R vor 4.x ohne Warnung): bei Diagonale 0, negativ oder NA wie R 4.3.3 NaN neben der Diagonale und die
    Warnung "diag(V) had non-positive or NA entries; the non-finite result may be dubious". Ergebnis als
    zusammenhängendes float64-Feld wie bisher."""
    return np.ascontiguousarray(_stats().cov2cor(np.asarray(V, dtype=np.float64)), dtype=np.float64)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_util import _stats  # noqa: E402
