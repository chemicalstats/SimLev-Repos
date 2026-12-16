# julia/src/pz_iba.jl – Prüfzugang IBA im Modul SimLev: Einheiten, die nur die Tests erreichen (aus precompile.jl).

const _PC_INIT_OHNE = (:SLib, :RStats)

"Untermodule mit __init__, die weder in _PC_INIT noch in _PC_INIT_OHNE stehen (Prüfung in `_precompile_check`)."
_precompile_init_fehlt() = [String(nm) for nm in names(SimLev; all = true)
                            if isdefined(SimLev, nm) && (v = getfield(SimLev, nm)) isa Module && v !== SimLev &&
                               parentmodule(v) === SimLev && isdefined(v, :__init__) && !(nm in _PC_INIT) &&
                               !(nm in _PC_INIT_OHNE)]

"""Arbeitslast im laufenden Prozess mit sichtbaren Fehlern (seit 1.6.4): Engine und Erweiterungen wie
beim Vorkompilieren, danach `_precompile_reset()`. Rückgabe: Vektor `Bezeichnung => Meldung` der gescheiterten Schritte
(leer: alle liefen). Werkzeug: `julia --project=julia tests/werkzeuge/precompile_check.jl`."""
function _precompile_check()
    errs = Pair{String,String}[]
    for nm in _precompile_init_fehlt()   # seit 1.6.6: Registrierung, die beim Vorkompilieren fehlen würde
        push!(errs, "init" => "Untermodul $nm hat __init__, fehlt in _PC_INIT (precompile.jl)")
    end
    _PRECOMPILE_ERRORS[] = errs
    try
        try
            _precompile_engine()
        catch e
            _precompile_fail("engine", e)
        end
        try
            _precompile_ext()
        catch e
            _precompile_fail("ext", e)
        end
    finally
        _PRECOMPILE_ERRORS[] = nothing
        _precompile_reset()
    end
    return errs
end
