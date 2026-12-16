"""Hüllen der C-Bibliothek slc (SimLev core) für lineare Algebra und Glättung, Teilmodul.

Diese Datei enthält:
  _err_mm()
"""
from __future__ import annotations


# ── Matrixprodukt ──────────────────────────────────────────────────────────

def _err_mm():
    return ValueError("%m%: nicht passende Argumente")
