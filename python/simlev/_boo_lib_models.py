"""Hüllen der Modelle der C-Bibliothek slc (SimLev core), Teilmodul.

Diese Datei enthält: _run(), _n(), boot_idx_iid(), boot_idx_block(), boot_idx_stationary(), boot_idx_regime(),
  boot_idx_tails(), boot_wild(), boot_reset(), boot_evt(), _cross(), boot_garch(), boot_ms_garch().
Hüllen im Modul simlev._ext: src/_ext_boo.cpp (slc_boot_evt, slc_boot_garch, slc_boot_idx_block, slc_boot_idx_iid,
  slc_boot_idx_regime, slc_boot_idx_stationary, slc_boot_idx_tails, slc_boot_ms_garch, slc_boot_reset,
  slc_boot_wild); Rechnung in slc_boo_boot.cpp, slc_models.h (src/core/, Kopien von core/).
"""
from __future__ import annotations


import numpy as np

from . import _ext
from ._gla_lib_linalg import _fmat, _mat  # gleiche Hilfen (seit 1.6.1 nur dort)
from ._kon_lib_linalg import _vec  # gleiche Hilfen (seit 1.6.1 nur dort)

__all__ = [
    "boot_idx_iid", "boot_idx_block", "boot_idx_stationary", "boot_idx_regime", "boot_idx_tails", "boot_wild",
    "boot_reset", "boot_evt", "boot_garch", "boot_ms_garch"
]


# ── Bootstrap-Kerne (Zufall aus stream bzw. dem globalen Zustand) ────────────

def _run(stream, fn, *args):
    from . import _boo_lib as L  # _lib lädt _lib_models am Ende (Zirkelimport), daher im Aufruf
    L._with_state(stream, fn, *args)


def _n(v):
    v = int(v)
    if v < 0:
        raise ValueError("n_out muss >= 0 sein")
    return v


def boot_idx_iid(n_src, n_out, stream=None):
    out = np.empty(_n(n_out), dtype=np.int32)
    _run(stream, _ext.slc_boot_idx_iid, out, int(n_src))
    return out


def boot_idx_block(n_src, n_out, block_length, circular, stream=None):
    out = np.empty(_n(n_out), dtype=np.int32)
    _run(stream, _ext.slc_boot_idx_block, out, int(n_src), int(block_length), bool(circular))
    return out


def boot_idx_stationary(n_src, n_out, L, stream=None):
    out = np.empty(_n(n_out), dtype=np.int32)
    _run(stream, _ext.slc_boot_idx_stationary, out, int(n_src), float(L))
    return out


def boot_idx_regime(regimes, trans, n_out, stream=None):
    t, K, kc = _fmat(trans)
    if kc != K:
        raise ValueError("interner Fehler: trans muss quadratisch sein")
    out = np.empty(_n(n_out), dtype=np.int32)
    _run(stream, _ext.slc_boot_idx_regime, out, _ivec(regimes), K, t)
    return out


def boot_idx_tails(n_out, p_l, p_r, bulk_idx, left_idx, right_idx, stream=None):
    out = np.empty(_n(n_out), dtype=np.int32)
    _run(stream, _ext.slc_boot_idx_tails, out, float(p_l), float(p_r), _ivec(bulk_idx), _ivec(left_idx),
         _ivec(right_idx))
    return out


def boot_wild(returns, type, stream=None):  # noqa: A002 (Name wie in R)
    x, n, k = _fmat(returns)
    out = np.empty(n * k)
    _run(stream, _ext.slc_boot_wild, x, n, k, int(type), out)
    return _mat(out, n, k)


def boot_reset(returns, p_break, stream=None):
    x, n, k = _fmat(returns)
    out = np.empty(n * k)
    _run(stream, _ext.slc_boot_reset, x, n, k, float(p_break), out)
    return _mat(out, n, k)


def boot_evt(returns, base, n_out, p_l, thresh_l, scale_l, shape_l, pool_l,
             p_r, thresh_r, scale_r, shape_r, pool_r, bulk_idx, stream=None, joint=False):
    x, n, k = _fmat(returns)
    no = _n(n_out)
    out, idx = np.empty(no * k), np.empty(no, dtype=np.int32)
    _run(stream, _ext.slc_boot_evt, x, n, k, int(base), bool(joint), no,
         np.array([p_l, thresh_l, scale_l, shape_l], dtype=np.float64), _ivec(pool_l),
         np.array([p_r, thresh_r, scale_r, shape_r], dtype=np.float64), _ivec(pool_r), _ivec(bulk_idx), out, idx)
    return {"ret": _mat(out, no, k), "idx": idx}


def _cross(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross):
    cols = _ivec(cross_cols)
    z = _fmat(z_cross)[0] if cols.size else np.empty(0)
    return (cols, _vec(cmu), _vec(com), _vec(cal), _vec(cbe),
            np.ascontiguousarray(np.asarray(cratio, dtype=bool).reshape(-1).astype(np.int32)), _vec(cs2), z)


def boot_garch(n_out, base, k, mu, omega, alpha, beta, gamma, s2_init, z_base, valid,
               cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross, stream=None):
    no, k = _n(n_out), int(k)
    out, idx = np.empty(no * k), np.empty(no, dtype=np.int32)
    _run(stream, _ext.slc_boot_garch, no, int(base), k,
         np.array([mu, omega, alpha, beta, gamma, s2_init], dtype=np.float64), _vec(z_base), _ivec(valid),
         _cross(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross), out, idx)
    return {"ret": _mat(out, no, k), "idx": idx}


def boot_ms_garch(n_out, base, k, K, mu, omega, alpha, beta, gamma, phi, lambda_,
                  trans, delta, unc_var, stat_prob, pools, z_base, cross_cols,
                  cmu, com, cal, cbe, cratio, cs2, z_cross, h_start=None, vref=0.0, stream=None):
    # seit 1.7.1: h_start (K x K, Start der Varianzpfade je Start-Regime; None = stationärer Zustand des Modells wie bis
    # 1.7.0), vref (Stichprobenvarianz; 0 = ohne Prüfung); Ergebnis zusätzlich hoch
    no, k, K = _n(n_out), int(k), int(K)
    pl = [_ivec(p) for p in pools]
    if len(pl) != K:
        raise ValueError("interner Fehler: pools muss K Einträge haben")
    off = np.ascontiguousarray(np.concatenate([[0], np.cumsum([p.size for p in pl])]).astype(np.int32))
    pidx = np.ascontiguousarray(np.concatenate(pl).astype(np.int32)) if pl else np.empty(0, dtype=np.int32)
    m = (_vec(mu), _vec(omega), _vec(alpha), _vec(beta), _vec(gamma), _vec(phi), _vec(lambda_),
         _fmat(trans)[0], _fmat(delta)[0], _vec(unc_var), _vec(stat_prob),
         np.empty(0) if h_start is None else _fmat(h_start)[0], _vec([vref]))
    out, idx, reg = np.empty(no * k), np.empty(no, dtype=np.int32), np.empty(no, dtype=np.int32)
    hoch = np.zeros(1, dtype=np.int32)
    _run(stream, _ext.slc_boot_ms_garch, no, int(base), k, K, m, off, pidx, _vec(z_base),
         _cross(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross), out, idx, reg, hoch)
    return {"ret": _mat(out, no, k), "idx": idx, "regime": reg, "hoch": bool(hoch[0] != 0)}


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_lib_models import _ivec  # noqa: E402
