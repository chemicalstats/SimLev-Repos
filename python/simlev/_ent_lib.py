"""Hüllen der C-Bibliothek slc (SimLev core) für Zufallszustand, Ströme, Threads und Speicher, Teilmodul.

* Kindprozess (seit 1.7.0): G merkt sich die Prozessnummer, unter der er gesetzt wurde, und ob er aus einem festen
  Startwert stammt (``simlev_seed(s)``). Wird G in einem anderen Prozess benutzt (Fork, z. B. ``multiprocessing``,
  ``os.fork``) und stammt er nicht aus einem festen Startwert, setzt :func:`_global_check` dort zuerst einen neuen
  Zustand wie ``simlev_seed(None)``; nach ``simlev_seed(s)`` bleiben alle Kinder gleich und wiederholbar;
"""
from __future__ import annotations

import os


def _global_check():
    if _in_unit():
        raise RuntimeError("interner Fehler: globaler Zufallszustand in paralleler Einheit")
    if not _FEST[0] and _PID[0] != os.getpid():   # seit 1.7.0: Kindprozess ohne festen Startwert
        with _LOCK:
            if not _FEST[0] and _PID[0] != os.getpid():
                _entropy_state(_G)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gzu_lib import _LOCK, _G, _PID, _FEST, _entropy_state  # noqa: E402
from ._ils_lib import _in_unit  # noqa: E402
