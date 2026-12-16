# julia/src/ils_slib.jl – Merker der parallelen Einheit (in_unit)
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: in_unit gibt an, ob die laufende Aufgabe eine parallele Einheit ist (Merker je Task, gesetzt von
# RParallel.par_lapply); innerhalb einer Einheit darf der globale Zustand nicht benutzt werden. Gegenstück:
# python/simlev/_ils_lib.py.

_in_unit() = get(task_local_storage(), :simlev_in_unit, false)::Bool

"`f()` als parallele Einheit ausführen: G ist darin gesperrt."
in_unit(f) = task_local_storage(f, :simlev_in_unit, true)
