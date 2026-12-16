"""Grundfunktionen der Engine, Teilmodul.

Diese Datei enthält:
  _classify_values()
  _column()  Eine Spalte (pandas.Series, ndarray, Folge) in (Art, Array) umwandeln.
  _isna()
  _is_bool()
  _StudyCache()
  _memo_arr()
  _memo_set()
  _memo_slice()
  _column_dt()
  _TICKS_PER_DAY
"""
from __future__ import annotations

import datetime as _dt
import math
from typing import Any

import numpy as np
import pandas as pd

from ._gnu_util import _is_num  # noqa: F401 (_is_num auch für Nachbarmodule)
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


def _isna(x: Any) -> bool:
    if x is None:
        return True
    if isinstance(x, (float, np.floating)) and math.isnan(x):
        return True
    try:
        return x is pd.NA or x is pd.NaT
    except Exception:  # noqa: BLE001
        return False


def _is_bool(x: Any) -> bool:
    return isinstance(x, (bool, np.bool_))


class _StudyCache:
    """Prüf-Cache je Studie (seit 1.5.1; R ``.sim_study_env``): Studien (``bootstrap_study``, ``param_search``,
    ``sensitivity_*``, ``planning_lumpsum_vs_dca``) rufen ``simulation()`` vielfach mit denselben Daten auf. Solange
    eine Studie läuft, merkt sich ``simulation()`` je Art den zuletzt gesehenen Schlüssel und das Ergebnis von
    Umwandlungen und Prüfungen, die ohne Meldung durchgingen (Datumsspalte, eindeutige Tage); Meldungen und
    Warnungen entstehen weiter je Lauf, Fehler brechen vor dem Merken ab. Außerhalb einer Studie wirkungslos."""
    on = False
    m: dict = {}
    # Studienkern (seit 1.6.5; _sim_prepared.py): Vorlagen, einmal gesehene und nie gemerkte Schlüssel,
    # Merker "nächster Lauf wird Vorlage" und die gemerkte Vorlage
    prep: list = []
    seen: list = []
    never: list = []
    cap = False
    cap_out = None


def _memo_arr(what: str, key: np.ndarray):
    """Eintrag ``what`` des Prüf-Caches, wenn sein Schlüssel gleich ``key`` ist (Typ, Form, Werte), sonst None."""
    if not _StudyCache.on:
        return None
    e = _StudyCache.m.get(what)
    if e is None:
        return None
    k = e[0]
    if k.dtype != key.dtype or k.shape != key.shape or not np.array_equal(k, key):
        return None
    return e[1]


def _memo_set(what: str, key: np.ndarray, val: Any) -> None:
    if _StudyCache.on:
        _StudyCache.m[what] = (np.array(key, copy=True), val)


def _memo_slice(what: str, key: np.ndarray):
    """Anfang ``i``, wenn ``key`` ein zusammenhängender Ausschnitt des Schlüssels von ``what`` ist (Studien über
    Zeitfenster derselben Daten, planning_lumpsum_vs_dca), sonst None."""
    if not _StudyCache.on or key.size == 0:
        return None
    e = _StudyCache.m.get(what)
    if e is None:
        return None
    k = e[0]
    if k.dtype != key.dtype or k.ndim != 1 or key.ndim != 1 or key.size > k.size:
        return None
    for i in np.flatnonzero(k[:k.size - key.size + 1] == key[0])[:1]:
        if np.array_equal(k[i:i + key.size], key):
            return int(i)
    return None


def _column_dt(v: pd.Series, dt: Any) -> tuple[str, np.ndarray]:
    """Datums-/Zeitspalte (pandas datetime64) in ("date" bzw. "posixct", Tage seit 1970)."""
    # seit 1.6.4 ohne Zeitzone über die ganzzahligen Zeitstempel (Tag = abgerundeter Quotient, Mitternacht =
    # Rest 0, NaT -> NA) statt dt.normalize(); gleiche Werte wie der Weg über pandas (normalize rundet ebenfalls ab)
    if isinstance(dt, np.dtype) and dt.kind == "M":
        unit, cnt = np.datetime_data(dt)
        tpd = _TICKS_PER_DAY.get(unit)
        if tpd is not None and cnt == 1:
            raw = v.to_numpy()
            nat = np.isnat(raw)
            q, r = np.divmod(raw.view(np.int64), tpd)
            # erster darstellbarer Tag der Auflösung und davor (bei ns 1677-09-22 bzw. 1677-09-21): wie bisher über
            # pandas und numpy (dort OverflowError bzw. „Cannot normalize Timestamp without integer overflow“)
            if not bool(np.any(~nat & (q <= -((2 ** 63 - 1) // tpd)))):
                midnight = bool(np.all(nat | (r == 0)))
                days = q.astype(np.float64)
                if nat.any():
                    days[nat] = NA
                return ("date" if midnight else "posixct"), days
    s = v
    midnight = True
    if getattr(dt, "tz", None) is not None:
        s = v.dt.tz_localize(None)
        midnight = False
    norm = s.dt.normalize()
    if not (norm.isna() | (norm == s)).all():
        midnight = False
    # Tage seit 1970 des (auf Mitternacht gesetzten) Zeitpunkts, NaT -> NA;
    # auf dem ganzen Feld statt je Element über to_pydatetime()
    na = norm.isna().to_numpy()
    days = norm.to_numpy().astype("datetime64[D]").astype(np.int64).astype(np.float64)
    if na.any():
        days[na] = NA
    return ("date" if midnight else "posixct"), days


_TICKS_PER_DAY = {"s": 86400, "ms": 86400 * 10 ** 3, "us": 86400 * 10 ** 6, "ns": 86400 * 10 ** 9}


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._grx_sim_base import _EPOCH_ORD  # noqa: E402
