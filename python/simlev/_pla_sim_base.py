"""Grundfunktionen der Engine, Teilmodul.

Diese Datei enthält:
  _memo_seed_dates()
"""
from __future__ import annotations

from typing import Any

import numpy as np
import pandas as pd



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


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_sim_base import _StudyCache  # noqa: E402
from ._kon_sim_base import _column_dt  # noqa: E402
