# julia/src/pz_aus.jl – Prüfzugang AUS im Modul DeepAnalysis: Einheiten, die nur die Tests erreichen (aus aus_deep_analysis.jl).

"""
Ergebnis ohne Element `filled` (wie `x\$filled <- NULL` in R, ältere Ergebnisse):
bei einer Liste wird das Element entfernt, bei einem Strukturtyp leer gesetzt.
"""
function _without_filled(x)
    if x isa SimLev.SimLevResult
        d = copy(getfield(x, :data)); delete!(d, "filled")
        return SimLev.SimLevResult(d, getfield(x, :trades))
    elseif x isa AbstractDict
        y = copy(x); delete!(y, "filled"); return y
    end
    T = typeof(x)
    vals = Any[f == :filled ? similar(getfield(x, f), 0) : getfield(x, f) for f in fieldnames(T)]
    T(vals...)
end
