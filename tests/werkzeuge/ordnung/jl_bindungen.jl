# Bindungen und Methoden der Julia-Hülle (Prüfung namensaufloesung für Julia): je Modul von SimLev jeder Name mit Art (M Methode mit Signatur,
# T Typ mit Feldern, Mod Untermodul, K sonstiger Wert mit Typ), sortiert; nur Methoden aus SimLev. Zwei Stände sind gleich,
# wenn die Ausgaben bytegleich sind (Dateien und Zeilen der Definitionen zählen nicht).
#
#   julia --project=<baum>/julia tests/werkzeuge/ordnung/jl_bindungen.jl > <stand>.tsv
using SimLev
function mods(m, seen = Set{Module}())
    m in seen && return seen; push!(seen, m)
    for n in names(m; all = true)
        isdefined(m, n) || continue
        v = getfield(m, n)
        v isa Module && parentmodule(v) === m && v !== m && mods(v, seen)
    end
    seen
end
out = String[]
istsimlev(mm) = (p = mm; while true; p === SimLev && return true; q = parentmodule(p); q === p && return false; p = q; end)
for m in mods(SimLev)
    for n in names(m; all = true)
        isdefined(m, n) || continue
        startswith(string(n), "#") && continue
        v = getfield(m, n)
        if v isa Function
            for me in methods(v)
                istsimlev(me.module) || continue
                push!(out, string(m, "\t", n, "\tM\t", me.sig))
            end
        elseif v isa DataType
            push!(out, string(m, "\t", n, "\tT\t", isstructtype(v) ? join(string.(fieldnames(v), "::", fieldtypes(v)), ",") : ""))
        elseif v isa Module
            push!(out, string(m, "\t", n, "\tMod"))
        else
            push!(out, string(m, "\t", n, "\tK\t", typeof(v)))
        end
    end
end
foreach(println, sort(unique(out)))
