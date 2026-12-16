"""Namensraum aus mehreren Hüllenmodulen für den Python-Code der Referenzfälle (seit 1.8.0).

Die Fälle teilen kurze Namen mit Julia (``L.pnorm(x)``: in Julia das Modul ``SimLev.SLib``). Seit die Python-Hüllen nach
Bereich in Dateien geteilt sind, liegen die Funktionen eines früheren Moduls in mehreren Teilen; der Fallcode bindet den
kurzen Namen an deren gemeinsamen Namensraum, z. B. ``L = namensraum('_gzu_lib', '_abh_lib')``. Gleiche Namen müssen in
allen genannten Teilen dasselbe Objekt sein (sonst ImportError). Aus einem Prüfzugangsmodul (``_pz_<ber>``) kommen nur
die Namen aus seinem ``__all__`` (seine eigenen Funktionen und Konstanten, nicht seine Importe). Nur Standardbibliothek.
"""
import importlib
import types


def namensraum(*module):
    """Namensraum mit den Namen der Module ``simlev.<modul>`` (ohne Dunder-Namen)."""
    d = {}
    for m in module:
        mod = importlib.import_module("simlev." + m)
        eigen = vars(mod) if not m.startswith("_pz_") else {k: getattr(mod, k) for k in mod.__all__}
        for k, v in eigen.items():
            if k.startswith("__"):
                continue
            if k in d and d[k] is not v:
                raise ImportError("namensraum: %s in %s verschieden von einem früheren Modul" % (k, m))
            d[k] = v
    return types.SimpleNamespace(**d)
