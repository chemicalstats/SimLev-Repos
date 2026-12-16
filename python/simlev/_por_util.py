"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Nur Standardbibliothek, numpy, pandas und :mod:`simlev._r` (keine Paketmodule: keine Importzyklen). Seit 1.6.1
eine Fassung von ``which.max``/``which.min``; ``match.arg`` (``_match_arg``, ``_pmatch``) steht in
:mod:`simlev._ipr_pruefen`.
"""
from __future__ import annotations

import math

import numpy as np

from . import _ext as _cext
from ._r.rnum import r_colmeans


def _kal_hold(n, rows, M):
    """Werte der Zeilen von M (mr x nc) an den Entscheidungszeilen ``rows`` bis zur nächsten halten (n x nc)."""
    M = np.asarray(M, dtype=np.float64)
    mr, nc = M.shape
    out = np.empty((nc, int(n)))
    _cext.slc_kal_hold(int(n), _f64(rows), mr, np.ascontiguousarray(M.T), out)
    return np.ascontiguousarray(out.T)


def _colmeans(X):
    """``colMeans`` über den Kern (long-double-Summe / n wie R); bei 0 Zeilen +NaN je Spalte (R und ``r_colmeans``:
    −NaN, Teil B M-U3; unverändert). Seit 1.6.3 eine Fassung für dependence, overfitting und tactical."""
    X = np.asarray(X, dtype=np.float64)
    if X.shape[0] == 0:
        return np.full(X.shape[1], math.nan)
    return r_colmeans(X)


def _which_min(v, empty=None):
    """R's ``which.min`` (0-basiert) wie :func:`_which_max`."""
    o = np.empty(1)
    _cext.por_which_minmax(np.ascontiguousarray(np.asarray(v, dtype=np.float64).ravel()), 0.0, o)
    k = int(o[0])
    return empty if k == 0 else k - 1


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_util import _f64
