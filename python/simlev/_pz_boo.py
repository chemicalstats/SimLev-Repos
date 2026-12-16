"""Prüfzugang BOO: Funktionen, die nur die Tests rufen (aus _boo_bootstrap, _boo_lib_models)."""

import numpy as np
import pandas as pd

from . import _ext
from ._boo_bootstrap import _tail_fit_dict
from ._gnu_util import _quiet
from ._gla_lib_linalg import _mat
from ._ipr_pruefen import quiet_fp
from ._gla_lib_linalg import _vec
from ._kon_lib_models import _ivec

__all__ = ["_pw_block", "_fit_tail", "assign_regimes", "estimate_trans_mat"]


# ═══════════════════════════════════════════════════════════════════════════
# Automatische Blocklänge
# ═══════════════════════════════════════════════════════════════════════════

@_quiet
def _pw_block(x):
    """Optimale Blocklänge nach Politis & White (2004), R: ``.pw_block`` (seit 1.7.0 im Kern, boo_block_length).

    Returns:
        ``pandas.Series`` mit ``stationary`` und ``circular``.
    """
    x = np.asarray(x, dtype=np.float64).ravel()
    r = np.empty(2)
    x_block_length = np.ascontiguousarray(np.asarray(x, dtype=np.float64).ravel())
    _ext.boo_block_length(x_block_length, float(x.size), 1.0, 0.0, 0.0, r)
    return pd.Series([float(r[0]), float(r[1])], index=["stationary", "circular"])


@_quiet
def _fit_tail(base_ret, prob, side):
    """Tail-Schätzung (GPD-ML -> Momente -> empirisch -> Default), R: ``.fit_tail``; seit 1.7.0 im Kern
    (``sl_bst_fit_tail``). Fehler des GPD-Fits führen wie das ``tryCatch`` in R zur nächsten Stufe."""
    x = np.ascontiguousarray(np.asarray(base_ret, dtype=np.float64).ravel())
    out = np.empty(3)
    mask = np.zeros(x.size, dtype=np.uint8)
    meth, ne, code = _ext.slc_bst_fit_tail(x, float(prob), 1 if side == "left" else 0, 0, out, mask)
    return _tail_fit_dict(code, out, meth, ne, mask.astype(bool), prob, side)


def assign_regimes(vol, thresh):
    v = _vec(vol)
    out = np.empty(v.size, dtype=np.int32)
    _ext.slc_assign_regimes(v, _vec(thresh), out)
    return out


def estimate_trans_mat(regimes, K, alpha=0.1):
    K = int(K)
    if K < 1:
        raise ValueError("K muss >= 1 sein")
    out = np.empty(K * K)
    _ext.slc_estimate_trans_mat(_ivec(regimes), K, float(alpha), out)
    return _mat(out, K, K)


quiet_fp(globals(), ["_pw_block", "_fit_tail"])
