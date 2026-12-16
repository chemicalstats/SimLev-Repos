"""Parameterstudien um ``simulation()`` (R: ``ent_sensitivity.R``).

Diese Datei enthält:
  _near_eq()
Hüllen im Modul simlev._ext: src/_ext_iba.cpp (research_vec).
"""
from __future__ import annotations


import numpy as np

from . import _ext as _cext  # seit 1.7.0 (research_vec)


def _near_eq(a, b, tol=1e-12):
    """Vergleich mit Toleranz (seit 1.6.5; R ``.near_eq``): gleich, wenn
    |a - b| <= tol * max(1, |a|, |b|); seit 1.7.0 im Kern (core/slc_gnu_num.h über research_vec op 39), NA als falsch."""
    a = np.asarray(a, dtype=np.float64)
    b = np.asarray(b, dtype=np.float64)
    shape = np.broadcast_shapes(a.shape, b.shape)
    aa = np.broadcast_to(a, shape).ravel()
    bb = np.broadcast_to(b, shape).ravel()
    out = np.empty(aa.size)
    _cext.research_vec(39, np.ascontiguousarray(np.concatenate([aa, bb])),
                       np.array([6.0, float(aa.size), float(bb.size), float(tol)]), out)
    e = (out == 1.0).reshape(shape)
    return e[()] if shape == () else e
