"""Prüfzugang KON: Funktionen, die nur die Tests rufen (aus _kon_backcast, _kon_data_prep, _kon_lib_models, _kon_util)."""

import math
import numpy as np
import pandas as pd

from . import _ext
from . import _ext as _cext
from . import _kon_lib_models
from ._ipr_pruefen import chk_msg
from ._kon_backcast import _BC_METRIK
from ._kon_data_prep import _as_date_any
from ._kon_data_prep import _as_dates
from ._kon_lib_linalg import _vec
from ._kon_lib_models import _bc_prob
from ._kon_util import _kal_add_months

__all__ = [
    "_bc_loss", "_BC_LOSS", "_bc_metric_table", "_bc_rprob", "_bc_errors", "_bc_objective", "_add_months",
    "backcast_err", "backcast_loss", "backcast_metric_table", "_P39_1", "_num39_1", "_pow1m1"
]


def _bc_loss(e, loss):
    """Verlustfunktionen für den Fit (R: ``.bc_loss``; seit 1.7.0 im Kern, kompensierte Summen wie die Zielfunktion)."""
    e = np.asarray(e, dtype=np.float64)
    if not np.isfinite(e).any():
        return math.inf
    if loss not in _BC_LOSS:
        raise ValueError(chk_msg("m.bc_loss", loss))
    return backcast_loss(e, _BC_LOSS.index(loss) + 1)


_BC_LOSS = ("rmse", "mse", "mae", "median", "max")


def _bc_metric_table(err_mat, grid, m=None):
    """Grid-Search-Metriken (R: ``.bc_metric_table``): bestes Gitterelement je Metrik. ``err_mat``: Matrix (Spalten =
    Gitterpunkte) oder Liste der Spalten (Länge ``m`` je Spalte). Seit 1.7.0 im Kern (je Spalte a = |x ohne NA|: median,
    mean, mean(a^2), Wurzel, max, |letzter endlicher Wert|; je Kennzahl erstes Minimum)."""
    E = np.column_stack([np.asarray(c, dtype=np.float64) for c in err_mat]) if isinstance(err_mat, list) \
        else np.asarray(err_mat, dtype=np.float64)
    b = backcast_metric_table(E)
    grid = np.asarray(grid, dtype=np.float64)
    return pd.Series({k: float(grid[i - 1]) for k, i in zip(_BC_METRIK, b)})


def _bc_rprob(r, win, obs, objective, horizon, loss, hybrid_weight):
    """Problem der Zielfunktion aus gegebenen Modellrenditen r[win] (Basis, ohne spread und drag)."""
    rr = np.array(np.asarray(r, dtype=np.float64)[win], dtype=np.float64)
    z = np.zeros(rr.size)
    o = 1 if objective == "level" else 2 if objective == "return" else 3
    h = 1 if horizon is None else max(1, int(horizon))
    return (None, rr, None, 1.0, z, z, np.asarray(obs["pos"]) + 1, np.asarray(obs["logp"], dtype=np.float64),
            (o, loss, h), float(hybrid_weight))


def _bc_errors(r, win, obs, objective, horizon):
    """Abweichungsvektor(en) im Fit-Fenster (R: ``.bc_errors``; ``win`` 0-basiert; seit 1.7.0 im Kern)."""
    e = backcast_err(_bc_rprob(r, win, obs, objective, horizon, 1, 0.5), [0.0, 0.0, 1.0])
    if objective == "level":
        return e["level"]
    if objective == "return":
        return e["ret"]
    return {"level": e["level"], "ret": e["ret"]}


def _bc_objective(r, win, obs, objective, horizon, loss, hybrid_weight):
    """Zielfunktion (R: ``.bc_objective``; seit 1.7.0 im Kern, kompensierte Summen)."""
    if objective == "hybrid":
        l = 1
    elif loss in _BC_LOSS:
        l = _BC_LOSS.index(loss) + 1
    else:
        return _bc_loss(_bc_errors(r, win, obs, objective, horizon), loss)
    return _kon_lib_models.backcast_obj(_bc_rprob(r, win, obs, objective, horizon, l, hybrid_weight), [0.0, 0.0, 1.0], [])["value"]


def _add_months(x, k) -> np.ndarray:
    """Datum plus ``k`` Kalendermonate, auf das Monatsende begrenzt (R: ``.add_months``).

    31.01. + 1 Monat = 28.02. bzw. 29.02., 29.02. + 12 Monate = 28.02.
    Vektorisiert über ``x`` und ``k`` (ganze Zahlen, auch negativ; Recycling wie R).

    Returns:
        ``numpy.ndarray`` mit dtype ``datetime64[D]``.
    """
    # seit 1.7.0 im Kern (sl_kal_add_months, core/slc_gka_kal.cpp; auch außerhalb der Jahre 0 bis 9999)
    dx = _as_date_any(x)
    kk = np.atleast_1d(np.asarray(k, dtype=np.float64)).ravel()
    return _as_dates(_kal_add_months(dx, kk))


def backcast_err(prob, par):
    """Zielwert mit Fehlervektoren (``.sl_backcast_err``); dict(value, level, ret)."""
    pr = _bc_prob(prob)
    nobs, h = len(pr[6]), int(pr[10])
    el = np.empty(nobs); er = np.empty(max(nobs - h, 0))
    f = _ext.slc_backcast_err(*pr, _vec(par), el, er)
    return {"value": f, "level": el, "ret": er}


def backcast_loss(e, loss):
    return _ext.slc_backcast_loss(_vec(e), int(loss))


def backcast_metric_table(err):
    """Beste Spalte je Kennzahl (1-basiert) einer Fehlermatrix (Zeilen = Beobachtungen)."""
    e = np.asarray(err, dtype=np.float64)
    n, G = e.shape
    return _ext.slc_backcast_metric_table(np.ascontiguousarray(e.ravel(order="F")), n, G)


_P39_1 = np.array([1.0, 1.0, 1.0, 0.0])


def _num39_1(par, a, b):
    """Einzelwert (dieselbe Rechnung wie _num39, weniger Aufwand je Aufruf)."""
    out = np.empty(1)
    _cext.research_vec(39, np.array([a, b], dtype=np.float64), par, out)
    return float(out[0])


def _pow1m1(x, e):
    return _num39_1(_P39_1, x, e)
