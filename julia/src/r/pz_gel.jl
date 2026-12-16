# julia/src/r/pz_gel.jl – Prüfzugang GEL im Modul RLibm: Einheiten, die nur die Tests erreichen (aus libm.jl).

# Teil:               _nanw, apply1, _istext, apply2, _powloss, _powloss_warn, pow (aus libm.jl)
# Herkunft:           nachgebildet nach R 4.3.3, Randregeln von src/main/arithmetic.c um die
#                     libm-Funktionen
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle)
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang.
# ── Anwendung elementweise ─────────────────────────────────────────────────
"R `math1`: \"NaNs produced\", wenn ein Ergebnis NaN ist und die Eingabe nicht (seit 1.6.4); Ergebnis unverändert."
@inline function _nanw(y::Float64, x::Real, b::Real = 0.0)
    isnan(y) && !isnan(Float64(x)) && !isnan(Float64(b)) && @warn "NaNs produced"
    y
end
function _nanw(out::AbstractArray, x, b::Real = 0.0)
    isnan(Float64(b)) && return out
    @inbounds for (i, v) in zip(eachindex(out), x)
        if isnan(out[i]) && !isnan(Float64(v))
            @warn "NaNs produced"
            break
        end
    end
    out
end

"`f` (Skalarfunktion Float64 → Float64) elementweise auf `x` anwenden."
apply1(f, x::Real) = f(Float64(x))
# Text wie R ablehnen (seit 1.6.4; bis 1.6.3 MethodError bzw. Zeichencodes)
_istext(x) = x isa AbstractString || x isa AbstractChar ||
             (x isa AbstractArray && eltype(x) <: Union{AbstractString,AbstractChar}) ||   # Textfeld, auch leer
             ((x isa AbstractArray || x isa Tuple) && any(t -> t isa AbstractString || t isa AbstractChar, x))
apply1(f, x::Union{AbstractString,AbstractChar}) = error("non-numeric argument to mathematical function")
function apply1(f, x::AbstractArray)
    _istext(x) && error("non-numeric argument to mathematical function")
    out = Array{Float64}(undef, size(x))
    @inbounds for (i, v) in enumerate(x)
        out[i] = f(Float64(v))
    end
    return out
end
apply1(f, x::Tuple) = apply1(f, collect(x))
