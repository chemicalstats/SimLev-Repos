# julia/src/ent_slib.jl – Zufallszustand im Kindprozess (_global_check)
#
# Teil des Moduls SLib (eingebunden in slib.jl; dort Bau von libslc, Fehlertexte, Kontext und Zufallszustand im
# Überblick). Hier: _global_check setzt in einem anderen Prozess als dem, in dem der globale Zustand gesetzt wurde, zuerst
# einen neuen Zustand wie simlev_seed(nothing), wenn er nicht aus einem festen Startwert stammt (wie R und Python).
# Gegenstücke: r/R/ent_slc.R, python/simlev/_ent_lib.py.

function _global_check()
    _in_unit() && error("interner Fehler: globaler Zufallszustand in paralleler Einheit")
    # seit 1.7.0: Kindprozess ohne festen Startwert
    if !_FEST[] && _PID[] != Int(getpid())
        lock(_LOCK) do
            (!_FEST[] && _PID[] != Int(getpid())) && _entropy!(_G)
        end
    end
    nothing
end
