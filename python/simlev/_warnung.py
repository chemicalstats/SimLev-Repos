"""Warnungen von SimLev (seit 1.6.7): eigene Klasse :class:`SimLevWarning` und Ausgabe bei jedem Aufruf wie R.

R zeigt eine Warnung bei jedem Aufruf (``warning()``); Python zeigt mit seinen Standardfiltern dieselbe Warnung von
derselben Stelle nur einmal je Sitzung (Register ``__warningregistry__`` des Moduls). :func:`warn` löst die Warnung
über :func:`warnings.warn_explicit` ohne dieses Register aus: die Filter gelten weiter (``ignore``, ``error``,
``once`` und eigene Regeln für :class:`SimLevWarning`), aber die Aktion ``default`` zeigt jede Warnung wie in R und
Julia. Alle Warnungen des Pakets (Python-Schicht und C-Erweiterung) laufen hierüber.

Nutzer filtern SimLev-Warnungen über die Klasse, z. B. ``warnings.filterwarnings("ignore", category=SimLevWarning)``.
"""
from __future__ import annotations

import sys
import warnings

__all__ = ["SimLevWarning", "warn"]


class SimLevWarning(UserWarning):
    """Warnung von SimLev (Unterklasse von :class:`UserWarning`; seit 1.6.7). Sie erscheint bei jedem Aufruf, auch
    wenn dieselbe Stelle schon gewarnt hat; filtern lässt sie sich über diese Klasse."""


def warn(message, category=None, stacklevel=1):
    """Wie :func:`warnings.warn`, aber bei jedem Aufruf (ohne Register der Wiederholungen). ``category`` ``None`` oder
    :class:`UserWarning` wird :class:`SimLevWarning`; ``stacklevel`` wie bei :func:`warnings.warn` (1 = Aufrufer)."""
    if isinstance(message, Warning):
        category = type(message)
    elif category is None or category is UserWarning:
        category = SimLevWarning
    try:
        f = sys._getframe(stacklevel)
    except ValueError:
        f = None
    if f is None:
        warnings.warn_explicit(message, category, "sys", 1, module="sys", registry=None)
        return
    g = f.f_globals
    warnings.warn_explicit(message, category, f.f_code.co_filename, f.f_lineno, module=g.get("__name__", "<string>"),
                           registry=None, module_globals=g)
