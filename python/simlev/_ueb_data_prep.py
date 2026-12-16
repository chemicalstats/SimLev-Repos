"""Daten- und Portfolio-Aufbereitung (Gegenstück zu ``r/R/ueb_data_prep.R``).

Diese Datei enthält:
  _e5_choice()
"""
from __future__ import annotations


import numpy as np


def _e5_choice(x, choices, fn, arg):
    """Auswahl wie R ``match.arg`` (``None`` oder der ganze Auswahlvektor = erste Wahl, eindeutige Präfixe werden
    ergänzt; Länge 1 wie Einzelwert); alles andere mit der Meldung ``auswahl`` (R ``.e5_choice``, gleiche Regel wie
    ``_ent_withdrawal._e3_choice``)."""
    from ._ipr_pruefen import chk_nofactor, chk_scalar, chk_stop
    from ._por_util import _pmatch
    choices = tuple(choices)
    if x is None:
        return choices[0]
    chk_nofactor(x, fn, arg)
    if isinstance(x, (list, tuple, np.ndarray)) and len(x) == len(choices) and \
            all(isinstance(v, str) for v in x) and tuple(str(v) for v in x) == choices:
        return choices[0]
    x = chk_scalar(x)
    if isinstance(x, str):
        i = _pmatch(str(x), choices)
        if i is not None:
            return choices[i]
    chk_stop("auswahl", fn, arg, ", ".join('"%s"' % c for c in choices))
