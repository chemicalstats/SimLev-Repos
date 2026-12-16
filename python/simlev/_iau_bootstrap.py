"""Bootstrap-Pfade für Indizes, Hebelprodukte und Signale.

Diese Datei enthält:
  plot()
"""
from __future__ import annotations


from ._ipr_pruefen import chk_stop

__all__ = ["plot"]


def plot(x, *args, **kwargs):
    """``plot()`` für Bootstrap-Studien und Entnahme-Ergebnisse: ruft die Methode ``x.plot()`` auf.

    Ergebnis ist ein :class:`simlev.SimLevPlot` (SVG in ``svg``, dargestellte Werte in ``data``);
    geschrieben wird nur mit ``file="….svg"``."""
    if hasattr(x, "plot"):
        return x.plot(*args, **kwargs)
    chk_stop("e5.methode", "plot")   # seit 1.6.5 wie simlev.plot


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["plot"])
