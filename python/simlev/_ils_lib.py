"""Hüllen der C-Bibliothek slc (SimLev core) für Zufallszustand, Ströme, Threads und Speicher, Teilmodul.

* innerhalb einer parallelen Einheit (:func:`in_unit`) darf G nicht benutzt werden.

Diese Datei enthält:
  _in_unit()
  unit_threads()
"""
from __future__ import annotations

import contextlib


__all__ = ["in_unit"]


def _in_unit():
    return getattr(_UNIT, "flag", False)


@contextlib.contextmanager
def in_unit():
    """Block als parallele Einheit ausführen: G ist darin gesperrt."""
    old = _in_unit()
    _UNIT.flag = True
    try:
        yield
    finally:
        _UNIT.flag = old


def unit_threads(w):
    """Threads je Einheit bei ``w`` gleichzeitigen Einheiten (seit 1.6.4): Zahl der Prozessoren
    // ``w``, mindestens 1 (R ``.sl_unit_threads``)."""
    return max(1, nprocs() // int(w))


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gpa_lib import nprocs  # noqa: E402
from ._tak_lib import _UNIT  # noqa: E402
