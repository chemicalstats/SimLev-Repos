"""Datumshelfer. Daten werden intern wie in R als Tage seit 1970-01-01 geführt."""
from __future__ import annotations


def year_of(z: int) -> int:
    return from_days(z).year


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_util import from_days  # noqa: E402
