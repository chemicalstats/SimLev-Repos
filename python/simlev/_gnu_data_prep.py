"""Daten- und Portfolio-Aufbereitung (Gegenstück zu ``r/R/gnu_data_prep.R``).

Diese Datei enthält:
  _NAN
  _e5_numvec()
  _sl_sort_rows()
  _sl_zeilen()
  _sl_zurueck()
"""
from __future__ import annotations

import math

import numpy as np
import pandas as pd

from ._r.fmt import NA_REAL
from ._kon_util import _message as message


_NAN = NA_REAL   # R-NA_real_ (alle fehlenden Werte in kon_data_prep.R sind NA)


def _e5_numvec(x, fn, arg):
    """Zahlenvektor wie ``chk_numvec``; ein Vektor nur aus NA (``None``, ``pd.NA``, NaN) gilt wie in R (``c(NA, NA)``)
    als Zahlenvektor mit NA (R ``.e5_numvec``). Ergebnis: ``x`` bzw. bei nur ``None``/``pd.NA``
    ein Feld aus NA_real_."""
    from ._ipr_pruefen import chk_numvec
    if isinstance(x, (list, tuple)) or (isinstance(x, np.ndarray) and x.dtype == object) or \
            (isinstance(x, pd.Series) and x.dtype == object):
        vals = list(np.asarray(x.to_numpy() if isinstance(x, pd.Series) else x, dtype=object).ravel())
        if vals and all(v is None or v is pd.NA or (isinstance(v, (float, np.floating)) and math.isnan(v)) for v in vals) \
                and not all(isinstance(v, (float, np.floating)) for v in vals):
            return np.full(len(vals), NA_REAL)
    chk_numvec(x, fn, arg)
    return x


def _sl_sort_rows(data, fn):
    """Tabelle nach Datum ordnen (R ``.sl_sort_rows``; seit 1.7.0 eine Regel für alle Funktionen mit Tabelle und
    Spalte ``date``, wie ``simulation()``): ist das Datum lesbar, ohne NA und nicht aufsteigend, werden die Zeilen stabil
    aufsteigend sortiert (Hinweis bs.sortiert; ``attrs["filled"]`` mit den Zeilen, ein ``RangeIndex`` neu); sonst
    bleibt ``data`` unverändert, und die Prüfungen danach melden wie bisher. Ergebnis (Tabelle, Ordnung oder None)."""
    if not isinstance(data, pd.DataFrame) or len(data) < 2 or "date" not in data.columns:
        return data, None
    col = data["date"]
    if not isinstance(col, pd.Series) or isinstance(col.dtype, pd.CategoricalDtype):
        return data, None
    try:
        d = _days(_to_date(col, "date"))
    except Exception:  # noqa: BLE001 - nicht lesbar: die Prüfung danach meldet
        return data, None
    if np.isnan(d).any() or not (d[1:] < d[:-1]).any():
        return data, None
    from ._ipr_pruefen import chk_msg
    message(chk_msg("bs.sortiert", fn))
    o = np.argsort(d, kind="stable")
    return _sl_zeilen(data, o), o


def _sl_zeilen(x, i):
    """Zeilen einer Tabelle in der Folge ``i`` (``attrs`` bleiben, ``filled`` mit den Zeilen, ``RangeIndex`` neu)."""
    f = x.attrs.get("filled")
    y = x.iloc[i]
    if isinstance(x.index, pd.RangeIndex):
        y = y.reset_index(drop=True)
    y.attrs.update(x.attrs)
    if isinstance(f, pd.DataFrame) and len(f) == len(i):
        y.attrs["filled"] = f.iloc[i].reset_index(drop=True)
    return y


def _sl_zurueck(x, o):
    """Ergebnis je Zeile zurück in die Zeilenfolge der Eingabe (R ``.sl_zurueck``; ``o`` aus ``_sl_sort_rows``, None =
    nicht sortiert): Feld, Series, Tabelle oder dict/RList solcher Teile (z. B. buy/sell) der Länge ``len(o)``."""
    if o is None:
        return x
    n = len(o)
    inv = np.empty(n, dtype=np.int64)
    inv[o] = np.arange(n)
    if isinstance(x, pd.DataFrame):
        return _sl_zeilen(x, inv) if len(x) == n else x
    if isinstance(x, pd.Series):
        if len(x) != n:
            return x
        y = x.iloc[inv]
        return y.reset_index(drop=True) if isinstance(x.index, pd.RangeIndex) else y
    if isinstance(x, np.ndarray):
        if x.ndim < 1 or x.shape[0] != n:
            return x
        y = x[inv]
        at = getattr(x, "attrs", None)
        if isinstance(at, dict):   # Attribute je Zeile (z. B. duration und convexity von index_bond) mit den Zeilen
            y.attrs = {k: (np.asarray(v)[inv] if isinstance(v, np.ndarray) and v.ndim == 1 and v.size == n else v)
                       for k, v in at.items()}
        return y
    if isinstance(x, dict):
        for k in list(x.keys()):
            if x[k] is not None:
                x[k] = _sl_zurueck(x[k], o)
        return x
    return x


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_data_prep import _days, _to_date  # noqa: E402
