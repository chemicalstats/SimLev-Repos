"""Hüllen der C-Bibliothek slc (SimLev core) für Zufallszustand, Ströme, Threads und Speicher, Teilmodul.

* Strom-Objekt: :class:`Stream` (32 Byte); Ströme sind nicht gesperrt (je Einheit einer);

Diese Datei enthält:
  resolve_seed()
  main_stream()  Hauptstrom einer zufälligen Funktion: ``Stream(resolve_seed(seed, fn))``.
  _THREADS_HINT
  _THREAD_CAP
  env_threads()
  nthreads()
Hüllen im Modul simlev._ext: src/_ext_gzu.cpp (slc_seed); Rechnung in slc_gzu_rng.cpp (src/core/, Kopien von
  core/).
"""
from __future__ import annotations

import os
import sys


from . import _ext

__all__ = ["Stream", "resolve_seed", "main_stream"]


class Stream:
    """Zufallsstrom (32 Byte Zustand). ``Stream(seed)`` wie ``simlev_seed(seed)``, aber eigenständig."""

    __slots__ = ("state",)

    def __init__(self, seed=None, state=None):
        self.state = bytearray(32)
        if state is not None:
            self.state[:] = bytes(state)
        else:
            _ext.slc_seed(self.state, check_seed(seed))

    def hex(self):
        return state_hex(self)


def resolve_seed(seed, fn="simlev_seed"):
    """``None`` -> :func:`next_seed`, sonst geprüft (G bleibt unberührt; ``fn`` für die Meldung)."""
    return next_seed() if seed is None else check_seed(seed, fn)


def main_stream(seed, fn="simlev_seed"):
    """Hauptstrom einer zufälligen Funktion: ``Stream(resolve_seed(seed, fn))``."""
    return Stream(resolve_seed(seed, fn))


_THREADS_HINT = [False]
# Threads je parallele Einheit (seit 1.6.4; von _r.parallel vor dem Fork gesetzt), sonst None
_THREAD_CAP = [None]


def env_threads():
    """``SIMLEV_THREADS`` als ganze Zahl >= 1, sonst 0 (ohne Begrenzung und Hinweis; seit 1.6.4 nur ASCII-Ziffern;
    "2.7", "0x10", "+3", "３" wie andere Fehlwerte: 0; R ``.sl_env_threads``)."""
    v = os.environ.get("SIMLEV_THREADS", "").strip(" \t\r\n")
    n = int(v) if v and all(c in "0123456789" for c in v) else 0
    return n if 1 <= n < 2 ** 31 else 0


def nthreads():
    """Threads der elementweisen Kerne (seit 1.6.0): ``SIMLEV_THREADS`` (ganze Zahl >= 1, seit 1.6.4 nur ASCII-Ziffern),
    sonst 0 = Höchstwert
    (Zahl der Prozessoren; bis 1.6.3 höchstens 8). Seit 1.6.4 wird mehr als der Höchstwert
    mit einem Hinweis (einmal je Sitzung) begrenzt; wie ``.sl_nthreads`` in R. Seit 1.6.4
    zusätzlich je parallele Einheit höchstens ``_THREAD_CAP`` Threads, auch bei gesetztem ``SIMLEV_THREADS``."""
    n = env_threads()
    mx = nprocs()
    if n > mx:
        if not _THREADS_HINT[0]:
            _THREADS_HINT[0] = True
            from ._meldungen import EINGABE
            sys.stderr.write(EINGABE["hinweis.prozessoren"] % ("SIMLEV_THREADS", mx) + "\n")
        n = mx
    cap = _THREAD_CAP[0]
    if cap is not None:
        n = cap if n == 0 else min(n, cap)
    return n


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gpa_lib import nprocs  # noqa: E402
from ._gzu_lib import next_seed, state_hex  # noqa: E402
from ._ueb_lib import check_seed  # noqa: E402
