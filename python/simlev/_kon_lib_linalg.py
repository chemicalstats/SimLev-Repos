"""Hüllen der C-Bibliothek slc (SimLev core) für lineare Algebra und Glättung, Teilmodul.

Diese Datei enthält:
  _vec()
  bcs_rv()
"""
from __future__ import annotations

import numpy as np

from ._dsh_signals_core import research_vec as _research_vec


def _vec(x):
    return np.ascontiguousarray(_arr(x).reshape(-1))


def bcs_rv(art, x, par=(), nout=None):
    """Rechnungen von backcast und scenarios und der Bindungshüllen im Kern (seit 1.7.0, ``research_vec`` op 63; Arten
    in ``core/slk_por_research.h`` bei ``research_vec``)."""
    xv = np.asarray(x, dtype=np.float64).ravel()
    pv = np.concatenate([[float(art)], np.asarray(par, dtype=np.float64).ravel()])
    return _research_vec(63, xv, pv, xv.size if nout is None else nout)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gla_lib_linalg import _arr  # noqa: E402
