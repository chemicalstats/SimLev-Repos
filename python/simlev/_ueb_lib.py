"""Hüllen der C-Bibliothek slc (SimLev core) für Zufallszustand, Ströme, Threads und Speicher, Teilmodul.

Diese Datei enthält:
  check_seed()
"""
from __future__ import annotations


import numpy as np


__all__ = ["check_seed"]


def check_seed(seed, fn="simlev_seed"):
    """Seed prüfen: ganze Zahl mit ``|seed| < 2**53`` wie R (``int``, NumPy-Ganzzahl oder ganzzahliger ``float``,
    kein ``bool``; Länge 1 wie Einzelwert). Seit 1.6.4 ohne Eingabewert in der Meldung und
    wie R auch ``42.0`` (bis 1.6.3 nur ``int``); mit dem Namen ``fn`` der Funktion (Baustein
    ``ut1.seed``; bis dahin "seed: ganze Zahl erwartet") und ohne ``OverflowError`` bei ``10**400``."""
    import math
    from ._ipr_pruefen import _to_float, chk_scalar, chk_stop
    seed = chk_scalar(seed)
    ok = isinstance(seed, (int, float, np.integer, np.floating)) and not isinstance(seed, (bool, np.bool_)) and \
        math.isfinite(_to_float(seed)) and float(seed) == math.trunc(float(seed)) and abs(float(seed)) < 2 ** 53
    if not ok:
        chk_stop("ut1.seed", fn)
    return int(seed)
