"""Rückrechnung (Backcast) von Produkt-Kursreihen.

1. :func:`backcast_fit` passt die Modellparameter auf dem Überlappungszeitraum
   von Produkt und Basisindex an (Abweichungsminimierung),
2. :func:`backcast` rechnet das Produkt vor der Auflegung zurück und verkettet
   (Chain-Linking) mit der echten Kursreihe.

    r_t = beta * L * x_t + (1 - L) * rate_t * T_t / rate_basis - TER_t * T_t / ter_basis
        - spread * m(L) * T_t / rate_basis - drag * T_t / 365

PROZENT-KONVENTION: ter, rate, spread und drag in Prozent p. a.

Diese Datei enthält:
  summary()  Generisches ``summary()`` für Objekte dieses Moduls.
"""
from __future__ import annotations


from ._ipr_pruefen import chk_stop  # seit 1.6.5
from ._ipr_pruefen import quiet_fp


def summary(object, *args, **kwargs):  # noqa: A002
    """Generisches ``summary()`` für Objekte dieses Moduls."""
    if isinstance(object, SimLevBackcastFit):
        return summary_SimLevBackcastFit(object)
    chk_stop("e5.methode", "summary")   # seit 1.6.5 wie simlev.summary: ohne Typ


quiet_fp(globals(), ["summary"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_backcast import SimLevBackcastFit, summary_SimLevBackcastFit  # noqa: E402
