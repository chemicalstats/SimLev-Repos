"""Hüllen der C-Bibliothek slc (SimLev core) für Zufallszustand, Ströme, Threads und Speicher, Teilmodul.

Diese Datei enthält:
  _UNIT
"""
from __future__ import annotations

import threading


_UNIT = threading.local()
