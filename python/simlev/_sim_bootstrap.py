"""Bootstrap-Pfade für Indizes, Hebelprodukte und Signale.

Diese Datei enthält:
  _LINE
  summary()  ``summary()`` für Bootstrap-Studien und Entnahme-Ergebnisse.
"""
from __future__ import annotations


from ._ipr_pruefen import chk_stop

__all__ = ["summary"]


_LINE = "═" * 62


def summary(object, *args, **kwargs):  # noqa: A002
    """``summary()`` für Bootstrap-Studien und Entnahme-Ergebnisse."""
    if hasattr(object, "summary"):
        return object.summary(*args, **kwargs)
    chk_stop("e5.methode", "summary")   # seit 1.6.5 wie simlev.summary (bis 1.6.4 TypeError mit Typnamen)


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["summary"])
