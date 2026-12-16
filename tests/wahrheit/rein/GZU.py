"""Reine Fälle GZU: Zufallszustand der C-Bibliothek (simlev_seed mit Startwert, mit großem und negativem Startwert und
ohne Startwert)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein_rein import ausfuehren, fall, s  # noqa: E402,F401


@fall
def gzu_startwerte():
    s.simlev_seed(1)
    s.simlev_seed(2 ** 53 - 1)
    s.simlev_seed(-12345)
    s.simlev_seed(None)
    s.simlev_seed()


ausfuehren()
