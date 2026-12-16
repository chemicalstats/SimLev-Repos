"""Datumshelfer. Daten werden intern wie in R als Tage seit 1970-01-01 geführt."""
from __future__ import annotations

import datetime as _dt


def days_from_civil(y: int, m: int, d: int) -> int:
    return _dt.date(y, m, d).toordinal() - EPOCH_ORD


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._sim_dates import EPOCH_ORD  # noqa: E402
