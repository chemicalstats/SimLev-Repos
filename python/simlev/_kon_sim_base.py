"""Grundfunktionen der Engine, Teilmodul.

Diese Datei enthält:
  _classify_values()
  _column()  Eine Spalte (pandas.Series, ndarray, Folge) in (Art, Array) umwandeln.
"""
from __future__ import annotations

import datetime as _dt
from typing import Any

import numpy as np
import pandas as pd

from ._r.rformat import _is_num  # noqa: F401 (_is_num auch für Nachbarmodule)
from ._r.rnum import NA_REAL as NA  # fehlender Wert (nan)


def _classify_values(vals: list) -> tuple[str, np.ndarray]:
    ok = [v for v in vals if not _isna(v)]
    n = len(vals)
    if not ok:
        return "logical", np.array([None] * n, dtype=object)
    if all(_is_bool(v) for v in ok):
        return "logical", np.array([None if _isna(v) else bool(v) for v in vals], dtype=object)
    if all(_is_num(v) for v in ok):
        return "numeric", np.array([NA if _isna(v) else float(v) for v in vals], dtype=np.float64)
    if all(isinstance(v, str) for v in ok):
        return "character", np.array([None if _isna(v) else v for v in vals], dtype=object)
    if all(isinstance(v, (_dt.date, np.datetime64)) for v in ok):
        days, midnight = [], True
        for v in vals:
            if _isna(v) or (isinstance(v, np.datetime64) and np.isnat(v)):
                days.append(NA)
                continue
            if isinstance(v, pd.Timestamp):
                if v.tzinfo is not None:
                    midnight = False
                    v = v.tz_localize(None)
                if v != v.normalize():
                    midnight = False
                days.append(float(v.normalize().to_pydatetime().date().toordinal() - _EPOCH_ORD))
            elif isinstance(v, _dt.datetime):
                if v.tzinfo is not None or v.time() != _dt.time(0):
                    midnight = False
                days.append(float(v.date().toordinal() - _EPOCH_ORD))
            elif isinstance(v, np.datetime64):
                d = v.astype("datetime64[D]")
                if d != v:
                    midnight = False
                days.append(float(d.astype(np.int64)))
            else:
                days.append(float(v.toordinal() - _EPOCH_ORD))
        return ("date" if midnight else "posixct"), np.array(days, dtype=np.float64)
    return "other", np.array(vals, dtype=object)


def _column(v: Any) -> tuple[str, np.ndarray]:
    """Eine Spalte (pandas.Series, ndarray, Folge) in (Art, Array) umwandeln."""
    if isinstance(v, pd.Series):
        dt = v.dtype
        if isinstance(dt, pd.CategoricalDtype):
            return "factor", np.array([None if _isna(x) else str(x) for x in v], dtype=object)
        if pd.api.types.is_bool_dtype(dt):
            if dt == bool:   # numpy-bool: object-Feld aus True/False (seit 1.6.3 ohne Schleife, gleiche Objekte)
                return "logical", v.to_numpy(dtype=bool).astype(object)
            return "logical", np.array([None if _isna(x) else bool(x) for x in v], dtype=object)
        if pd.api.types.is_datetime64_any_dtype(dt):
            raw = v.to_numpy() if getattr(dt, "tz", None) is None else None
            if raw is not None:                 # Studie: einmal je Datumsspalte (seit 1.5.1)
                hit = _memo_arr("datecol", raw)
                if hit is not None:
                    return hit[0], hit[1].copy()
                i0 = _memo_slice("datecol_full", raw)      # Zeitfenster der ganzen Daten (nur Tage ohne Uhrzeit)
                if i0 is not None:
                    return "date", _StudyCache.m["datecol_full"][1][i0:i0 + raw.size].copy()
            out = _column_dt(v, dt)
            if raw is not None:
                _memo_set("datecol", raw, (out[0], out[1].copy()))
            return out
        if pd.api.types.is_complex_dtype(dt):
            # seit 1.6.4: komplexe Zahlen nicht still in ihren Realteil umwandeln (bis 1.6.3
            # mit numpys ComplexWarning); Art "other" wie andere nicht darstellbare Werte
            return "other", v.to_numpy(dtype=object)
        if pd.api.types.is_numeric_dtype(dt):
            return "numeric", v.to_numpy(dtype=np.float64, na_value=np.nan)
        if pd.api.types.is_string_dtype(dt) and not pd.api.types.is_object_dtype(dt):
            return "character", np.array([None if _isna(x) else str(x) for x in v], dtype=object)
        return _classify_values(list(v))
    arr = np.asarray(v)
    if arr.ndim == 0:
        arr = arr.reshape(1)
    if arr.dtype.kind == "b":
        return "logical", np.array([bool(x) for x in arr], dtype=object)
    if arr.dtype.kind in "iuf":
        return "numeric", arr.astype(np.float64)
    if arr.dtype.kind == "M":
        return _column(pd.Series(arr))
    if arr.dtype.kind in "US":
        return "character", np.array([str(x) for x in arr], dtype=object)
    return _classify_values(list(arr))


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._grx_sim_base import _EPOCH_ORD  # noqa: E402
from ._pla_sim_base import _column_dt  # noqa: E402
from ._sim_base import _isna, _is_bool, _StudyCache, _memo_arr, _memo_set, _memo_slice  # noqa: E402
