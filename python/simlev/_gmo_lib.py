"""Hüllen der C-Bibliothek slc (SimLev core) für Zufallszustand, Ströme, Threads und Speicher, Teilmodul.

Diese Datei enthält:
  auto_threads()
"""
from __future__ import annotations


def auto_threads():
    """Kern-Threads außerhalb paralleler Einheiten als Zahl >= 1 (``cores = "auto"`` für die Starts des MS-GARCH-Fits,
    seit 1.6.4): :func:`nthreads`, 0 = Zahl der Prozessoren (R ``.sl_auto_threads``)."""
    v = nthreads()
    return nprocs() if v == 0 else v


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gpa_lib import nthreads  # noqa: E402
from ._gpa_lib import nprocs  # noqa: E402
