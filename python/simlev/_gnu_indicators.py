"""Indikatorbibliothek, Teilmodul.

Diese Datei enthält:
  _MASK
  _HANDEL
  _TD
  _choice_std()  R-Standard ``c(...)`` bzw. Tupel aller Werte = erster Wert.
Ohne eigene Bindung (kein .Call, keine Funktion aus simlev._ext).
"""
from __future__ import annotations


_MASK = {"vektor": 0, "auto": 1, "filled": 2, "all": 3}
# Zusatzregeln der Handelstage (seit 1.7.0, Bits; trading_mask): Handelstag nur mit Wert bzw. nur mit positivem Wert
_HANDEL = {"keine": 0, "wert": 1, "positiv": 2}
_TD = ("auto", "filled", "all")


def _choice_std(x, choices):
    """R-Standard ``c(...)`` bzw. Tupel aller Werte = erster Wert."""
    if isinstance(x, (list, tuple)) and len(x) == len(choices) and all(isinstance(v, str) for v in x) and \
            tuple(x) == tuple(choices):
        return choices[0]
    return x
