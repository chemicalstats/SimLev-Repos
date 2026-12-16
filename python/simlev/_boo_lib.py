"""Hüllen der C-Bibliothek slc (SimLev core) für Zufallszustand, Ströme, Threads und Speicher, Teilmodul.

Diese Datei enthält:
  _with_state()
  _draw()
"""
from __future__ import annotations


import numpy as np


def _with_state(stream, fn, *args):
    """``fn(Zustand, *args)`` mit dem Zustand von ``stream`` bzw. dem globalen Zustand unter der Sperre (seit 1.6.3
    eine Fassung für _draw, sample und _boo_lib_models._run)."""
    if stream is None:
        _global_check()
        with _LOCK:
            fn(_G, *args)
    else:
        fn(stream.state, *args)


def _draw(fn, stream, n, *par, dtype=np.float64):
    out = np.empty(_count(n), dtype=dtype)
    _with_state(stream, fn, out, *par)
    return out


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._ent_lib import _global_check  # noqa: E402
from ._gzu_lib import _LOCK, _G, _count  # noqa: E402
