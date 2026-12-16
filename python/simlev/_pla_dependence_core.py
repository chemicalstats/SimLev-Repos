"""Python-Hüllen gemeinsamer Rechenkerne (über ``simlev._ext``), Teilmodul.

Diese Datei enthält:
  goal_dp()
  goal_forward()
Hüllen im Modul simlev._ext: src/_ext_pla.cpp (goal_dp, goal_forward).
"""
from __future__ import annotations

import numpy as np

from . import _ext

__all__ = ["goal_dp", "goal_forward"]


def goal_dp(R, grid, cf, goal, wmin, wmax, start_value, tie_score):
    """Rückwärtsrekursion von ``planning_goal()`` (R: ``.goal_dp``, seit 1.5.0): dict ``static``, ``policy``
    (horizon x ng, ganzzahlig), ``value`` (ng x (horizon + 1)), ``p_dp``, ``collapsed`` (Zahl der approx-Aufrufe
    mit zusammengefassten gleichen log(grid)-Werten)."""
    R = np.asarray(R, dtype=np.float64)
    S, K = R.shape
    grid = np.ascontiguousarray(np.asarray(grid, dtype=np.float64).ravel())
    cf = np.ascontiguousarray(np.asarray(cf, dtype=np.float64).ravel())
    ng, h = grid.size, cf.size
    stat = np.empty(K)
    pol = np.empty(h * ng, dtype=np.int32)
    val = np.empty(ng * (h + 1))
    nc, p_dp = _ext.goal_dp(np.ascontiguousarray(np.ravel(R, order="F")), S, K, grid, cf, float(goal), float(wmin),
                            float(wmax), float(start_value),
                            np.ascontiguousarray(np.asarray(tie_score, dtype=np.float64).ravel()), stat, pol, val)
    return {"static": stat, "policy": pol.reshape(ng, h).T.astype(np.int64), "value": val.reshape(h + 1, ng).T.copy(),
            "p_dp": p_dp, "collapsed": nc}


def goal_forward(R, grid, cf, policy, start_value, goal, wmin, n_sim, p_dp, stream):
    """Vorwärtssimulation von ``planning_goal()`` aus ``stream`` (seit 1.7.0; R ``C_goal_forward``): ``(terminal,
    choice (horizon x n_sim, int32), success (int32 0/1), kz = (p_sim, se, tol), warn)``."""
    R = np.asarray(R, dtype=np.float64)
    S, K = R.shape
    grid, cf = _f64(grid), _f64(cf)
    h, n = cf.size, int(n_sim)
    pol = np.ascontiguousarray(np.ravel(np.asarray(policy), order="F").astype(np.int32))
    terminal, choice, success, kz = np.empty(n), np.empty(h * n, dtype=np.int32), np.empty(n, dtype=np.int32), np.empty(3)
    res = []
    _with_state(stream, lambda st, *a: res.append(_ext.goal_forward(st, *a)), np.ravel(R, order="F"), S, K, grid, cf,
                pol, _f64([start_value, goal, wmin, n, p_dp]), terminal, choice, success, kz)
    return terminal, choice.reshape((h, n), order="F"), success, kz, bool(res[0])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_dependence_core import _with_state  # noqa: E402
from ._ueb_dependence_core import _f64  # noqa: E402
