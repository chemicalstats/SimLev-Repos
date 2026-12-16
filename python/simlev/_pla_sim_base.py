"""Grundfunktionen der Engine, Teilmodul.

Diese Datei enthält:
  _memo_seed_dates()
  _TICKS_PER_DAY
  _column_dt()
"""
from __future__ import annotations

from typing import Any

import numpy as np
import pandas as pd

from ._r.rnum import NA_REAL as NA  # fehlender Wert (nan)


def _memo_seed_dates(col: Any) -> None:
    """Studie über Zeitfenster (seit 1.5.1): Datumsspalte der ganzen Daten einmal umwandeln und, wenn sie nur
    Tage ohne Uhrzeit, keine NA und keine doppelten Tage enthält, als Ganzes merken ("datecol_full",
    "dates_full"); Fenster daraus brauchen dann weder Umwandlung noch Prüfung auf doppelte Tage."""
    if not _StudyCache.on or not isinstance(col, pd.Series):
        return
    dt = col.dtype
    if not pd.api.types.is_datetime64_any_dtype(dt) or getattr(dt, "tz", None) is not None:
        return
    raw = col.to_numpy()
    kind, days = _column_dt(col, dt)
    if kind != "date" or np.isnan(days).any() or np.unique(days).size != days.size:
        return
    _StudyCache.m["datecol_full"] = (np.array(raw, copy=True), days)
    _StudyCache.m["dates_full"] = (days.copy(), True)


_TICKS_PER_DAY = {"s": 86400, "ms": 86400 * 10 ** 3, "us": 86400 * 10 ** 6, "ns": 86400 * 10 ** 9}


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


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._sim_base import _StudyCache  # noqa: E402
