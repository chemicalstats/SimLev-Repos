"""Prüfzugang IND: Funktionen, die nur die Tests rufen (aus _ind_analysis_tests, _ind_indicators, _ind_signals)."""

import math
import numpy as np

from . import _ext
from ._gfe_signals_core import roll_mean_core
from ._gnu_indicators import _HANDEL
from ._gnu_indicators import _MASK
from ._ind_indicators import _mask
from ._ipr_pruefen import quiet_fp
from ._kon_data_prep import _as_numeric
from ._pz_gfe import roll_cov_core

__all__ = [
    "_sa_lrv", "_hac_cov", "_ind_mask", "_roll_mean", "_roll_var", "_roll_cov", "_ema", "_sig_clean", "_sig_out"
]


def _sa_lrv(a, b, L):
    """Langfristige Kovarianz mit Bartlett-Gewichten (R ``.sa_lrv``, seit 1.6.5; seit 1.7.0 im Kern, ind_sa_lrv)."""
    a = np.atleast_1d(np.asarray(a, dtype=np.float64)).ravel()
    b = np.atleast_1d(np.asarray(b, dtype=np.float64)).ravel()
    out = np.empty(1)
    _ext.ind_sa_lrv(np.ascontiguousarray(np.concatenate([a, b])), float(a.size), float(L), out)
    return float(out[0])


# ═══════════════════════════════════════════════════════════════════════════
# sharpe_test
# ═══════════════════════════════════════════════════════════════════════════

def _hac_cov(Y, lag=None):
    """Newey-West-Kovarianz mit Bartlett-Kern (``.hac_cov``)."""
    # seit 1.7.0 im Kern (ind_hac_cov); ab trunc(lag) >= T der Abbruch von R
    Y = np.asarray(Y, dtype=np.float64)
    if Y.ndim == 1:
        Y = Y.reshape(-1, 1)
    Tn, k = Y.shape
    o = np.empty(k * k + 1)
    _ext.ind_hac_cov(np.ascontiguousarray(Y.ravel(order="F")), float(Tn), float(k),
                     math.nan if lag is None else float(lag), o)
    if o[k * k] == 1:
        raise ValueError("subscript out of bounds")
    return o[:k * k].reshape(k, k, order="F")


def _ind_mask(x, filled=None, day=None, mode="auto", regel="keine"):
    """Nur für Proben und Gleichlauf: Handelstage, Zähler und ppy einer Spalte direkt aus dem Kern (R ``.ind_mask``;
    seit 1.7.0 mit ``regel`` "keine", "wert", "positiv"). Zähler wie bis 1.6.6 die ersten fünf (ohne die Zeilen ohne
    Wert)."""
    mask, cn, ppy = _mask(_as_numeric(x), None if filled is None else np.asarray(filled, dtype=bool),
                          None if day is None else np.asarray(day, dtype=np.float64), _MASK[mode], _HANDEL[regel])
    return {"mask": None if mask is None else mask != 0, "counts": np.array(cn[:5], dtype=np.float64), "ppy": ppy}


def _roll_mean(x, n):
    """Rollierender Mittelwert (Fenster ``n`` inkl. aktueller Zeile; NA für Fenster mit fehlendem Wert)."""
    return roll_mean_core(_as_numeric(x), int(n))


def _roll_var(x, n):
    """Rollierende Varianz (Populationsform, Zwei-Pass)."""
    x = _as_numeric(x)
    with np.errstate(invalid="ignore", over="ignore"):
        return roll_cov_core(x, x, int(n))


def _roll_cov(x, y, n):
    """Rollierende Kovarianz (Populationsform, Zwei-Pass)."""
    with np.errstate(invalid="ignore", over="ignore"):
        return roll_cov_core(_as_numeric(x), _as_numeric(y), int(n))


def _ema(x, n):
    """Exponentieller gleitender Durchschnitt (Start mit dem einfachen Mittel der ersten ``n`` Werte; seit 1.6.5
    nach führenden NA; seit 1.7.0 im Kern, ind_sig_ema)."""
    x = np.asarray(x, dtype=np.float64)
    out = np.empty(x.size)
    _ext.ind_sig_ema(np.ascontiguousarray(x.ravel()), float(int(n)), 1.0, out)
    return out


def _sig_clean(v):
    """Logischer Vektor ohne NA (NA, NaN und ``None`` → ``False``); Schnellweg für bool- und float64-Felder (seit
    1.6.1, gleiche Werte wie die Schleife: ``bool(x)`` ist dort ``x != 0``)."""
    a = np.asarray(v)
    if a.dtype == np.bool_:
        return a.ravel().astype(bool)
    if a.dtype == np.float64:
        a = a.ravel()
        return ~np.isnan(a) & (a != 0)
    return np.array([bool(x) if x is not None and not (isinstance(x, float) and math.isnan(x)) else False
                     for x in np.asarray(v, dtype=object).ravel()], dtype=bool)


def _sig_out(buy, sell, lag=0):
    """Signale um ``lag`` Zeilen verzögern und NA bereinigen (seit 1.6.4: ``lag`` ab der Länge ergibt nur False; seit
    1.7.0 im Kern ``sl_sig_run``)."""
    buy = _sig_clean(buy)
    sell = _sig_clean(sell)
    ob = np.empty(buy.size, dtype=bool)
    os_ = np.empty(buy.size, dtype=bool)
    _ext.slc_sig_run(None, buy, sell, max(0, int(lag)), 0.0, ob, os_)
    return {"buy": ob, "sell": os_}


quiet_fp(globals(), ["_hac_cov", "_roll_mean", "_roll_var", "_roll_cov", "_ema", "_sig_out"])
