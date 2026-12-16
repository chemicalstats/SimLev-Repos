"""Daten- und Portfolio-Aufbereitung (Gegenstück zu ``r/R/tak_data_prep.R``).

Diese Datei enthält:
  _e5_sorted()
  _sl_sort_date()  Wie ``_sl_sort_rows``, nur die Tabelle (R ``.sl_sort_date``).
  _e5_weights_ok()
  _e5_weights()
"""
from __future__ import annotations

import math
from collections.abc import Mapping

import numpy as np
import pandas as pd


def _e5_sorted(d):
    """Tage (float, NaN = NA) ohne NA und aufsteigend (R ``!anyNA(d) && !is.unsorted(d)``)."""
    d = np.asarray(d, dtype=np.float64)
    return not (np.isnan(d).any() or (d.size > 1 and (np.diff(d) < 0).any()))


def _sl_sort_date(data, fn):
    """Wie ``_sl_sort_rows``, nur die Tabelle (R ``.sl_sort_date``)."""
    return _sl_sort_rows(data, fn)[0]


def _e5_weights_ok(w):
    """Benannte Gewichte (``dict``/``Mapping``, ``pandas.Series`` mit Namen): Namen nicht leer, Werte endliche
    Zahlen >= 0 (kein ``bool``, kein Text)."""
    from ._ipr_pruefen import chk_is_factor
    if chk_is_factor(w):
        return None
    if isinstance(w, pd.Series):
        if isinstance(w.index, pd.RangeIndex) or w.dtype.kind not in "iuf" or not len(w):
            return None
        items = [(k, v) for k, v in zip(w.index, w.to_numpy())]
    elif isinstance(w, Mapping):
        items = list(w.items())
    else:
        return None
    if not items:
        return None
    for k, v in items:
        if not (isinstance(k, str) and k != ""):
            return None
        if isinstance(v, (bool, np.bool_)) or not isinstance(v, (int, float, np.integer, np.floating)) or \
                not math.isfinite(float(v)) or float(v) < 0:
            return None
    return items


def _e5_weights(w, fn, arg):
    """Gewichte: benannter Vektor endlicher Zahlen >= 0 (R ``.e5_weights``; doppelte Namen sind in ``dict`` nicht
    darstellbar, ``pandas.Series`` mit doppeltem Index wie R abgelehnt)."""
    from ._ipr_pruefen import chk_nofactor, chk_stop
    chk_nofactor(w, fn, arg)
    items = _e5_weights_ok(w)
    if items is None:
        chk_stop("e5.gewichte", fn, arg)
    nm = [k for k, _ in items]
    if len(set(nm)) != len(nm):
        chk_stop("e2.doppelt", fn, arg)
    return w


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_data_prep import _sl_sort_rows  # noqa: E402
