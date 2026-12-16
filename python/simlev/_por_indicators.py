"""Indikatorbibliothek, Teilmodul.

Diese Datei enthält:
  _mask_gemeinsam()
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (gka_mask_gemeinsam).
"""
from __future__ import annotations


import numpy as np

from . import _ext


def _mask_gemeinsam(n, X, filled, day, mode, regel=0):
    """Gemeinsame Handelstage mehrerer Spalten aus dem Kern (seit 1.7.0; R ``.ind_mask_gemeinsam``): ``X`` Liste der
    Werte je Spalte oder ``None`` (nur Modus "filled"/"all" ohne Regel), ``filled`` Liste je Spalte (``None`` = ohne
    filled; Werte wie ``bool``); Modus "filled": eine Spalte ohne filled zählt überall. Ergebnis bool (n)."""
    n, k = int(n), len(filled)
    Xa = None
    if X is not None:
        Xa = np.empty((k, n))
        for j, x in enumerate(X):
            Xa[j] = x
    F = np.zeros((k, n), dtype=np.int32)
    hat = np.zeros(k, dtype=np.int32)
    for j, f in enumerate(filled):
        if f is not None:
            hat[j] = 1
            F[j] = np.asarray(f, dtype=bool)
    mask = np.empty(n, dtype=np.int32)
    _ext.gka_mask_gemeinsam(Xa, k, F, hat, None if day is None else np.ascontiguousarray(day, dtype=np.float64),
                            int(mode), int(regel), mask)
    return mask != 0
