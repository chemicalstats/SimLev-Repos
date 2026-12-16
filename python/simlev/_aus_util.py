"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _fp_quiet()
Hüllen im Modul simlev._ext: src/_ext_iba.cpp (research_vec).
"""
from __future__ import annotations

import numpy as np



def _fp_quiet(f):
    """``(f(), True)``, wenn ``f`` ohne Gleitkomma-Ausnahme läuft, die im aktuellen ``np.errstate`` gemeldet würde
    (diese werden für den Versuch zu Fehlern); sonst ``(None, False)`` ohne Meldung. Seit 1.6.4
    für die Wiederverwendung eines Zwischenergebnisses: ohne Ausnahme hätte auch eine zweite Rechnung nichts
    gemeldet (für Rechnungen, die sonst nur über numpy melden können)."""
    st = {k: ("ignore" if v == "ignore" else "raise") for k, v in np.geterr().items()}
    try:
        with np.errstate(**st):
            return f(), True
    except FloatingPointError:
        return None, False


