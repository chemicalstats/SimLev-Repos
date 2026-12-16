"""Rückrechnung (Backcast) von Produkt-Kursreihen.

1. :func:`backcast_fit` passt die Modellparameter auf dem Überlappungszeitraum
   von Produkt und Basisindex an (Abweichungsminimierung),
2. :func:`backcast` rechnet das Produkt vor der Auflegung zurück und verkettet
   (Chain-Linking) mit der echten Kursreihe.

    r_t = beta * L * x_t + (1 - L) * rate_t * T_t / rate_basis - TER_t * T_t / ter_basis
        - spread * m(L) * T_t / rate_basis - drag * T_t / 365

PROZENT-KONVENTION: ter, rate, spread und drag in Prozent p. a.

Diese Datei enthält:
  _NAN
"""
from __future__ import annotations


from ._r.fmt import NA_REAL


_NAN = NA_REAL   # R-NA_real_
