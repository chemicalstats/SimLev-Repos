# Herkunft:           übersetzt aus R 4.3.3, src/main/summary.c, cum.c, array.c, arithmetic.c;
#                     src/library/stats/src/zeroin.c (R_zeroin2); nachgebildet nach R 4.3.3,
#                     src/library/stats/R/nlm.R (uniroot)
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle); Verfahren R. P. Brent, Algorithms for
#                     Minimization without Derivatives (1973), über Netlib go/fmin.f (ohne Urheber-
#                     und Lizenzvermerk) bzw. c/brent.shar (Kopf nicht geprüft); zeroin.c:
#                     Ergänzungen von Peter Dalgaard
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang: Summen und Kumulationen rechnen die C-Kerne
#                     core/slc_g*_rbase*.
# RBase – Basis-Numerik wie in R (long-double-Akkumulation; über die C-Kerne core/slc_g*_rbase*.cpp)
#
# Bietet die Engine-Hilfen aus `rnum.jl` (`r_sum`, `r_mean`, `r_var`,
# `r_sd`, `r_cumsum`, `r_prod`, `r_rowsums`, `r_pow`,
# `r_mean_int`) auch unter `RBase` an (importiert, ohne `export`; Zugriff als `RBase.r_sd` usw.) und ergänzt
# weitere Funktionen von R's base:
# `colSums`, `colMeans`, `rowSums`, `rowMeans`, `r_cumprod`, `r_cummax`,
# `r_cummin`, `mean`, `pmin`, `pmax` (seit 1.6.1 ohne `r_diff`, `r_range`: nur Referenzfälle).
# Vorlage: python/simlev/_r/base.py; maßgeblich R's `src/main/array.c`
# (do_colsum), `cum.c`, `summary.c` (do_pmin, rmin/rmax).
#
# Eingaben: Vektoren, `RVector` (Namen bleiben erhalten), Matrizen,
# `NamedMat` und `RFrame` (für die Spalten-/Zeilenfunktionen).
module RBase

import ..SimLev
using ..SimLev: RVector, NamedMat, RFrame, NA, isna_strict
using ..SimLev: r_sum, r_mean, r_mean_int, r_var, r_sd, r_cumsum, r_prod, r_rowsums,
                r_pow

# ── Matrizen ────────────────────────────────────────────────────────────────

# ── Vektoren ────────────────────────────────────────────────────────────────

_fl(v) = v === missing ? NA : Float64(v)
"→ (Werte als Vector{Float64} (spaltenweise), Namen)."
_vec(x::RVector) = (Float64[_fl(v) for v in x.values], x.names)
_vec(x::NamedMat) = (Float64[_fl(v) for v in vec(x.data)], nothing)
_vec(x::AbstractArray) = (Float64[_fl(v) for v in vec(x)], nothing)
_vec(x::Real) = (Float64[x], nothing)
_vec(::Missing) = (Float64[NA], nothing)
_vec(::Nothing) = (Float64[], nothing)
_vec(x::Tuple) = _vec(collect(x))

function _pext(args, na_rm::Bool, greater::Bool)
    isempty(args) && error("no arguments")
    vals = [_vec(a) for a in args]
    any(isempty(v) for (v, _) in vals) && return Float64[]
    n = maximum(length(v) for (v, _) in vals)
    # seit 1.6.4 wie R do_pmin, eine Warnung je Aufruf
    any(n % length(v) != 0 for (v, _) in vals) && @warn "an argument will be fractionally recycled"
    first_, nm = vals[1]
    out = Float64[first_[mod1(i, length(first_))] for i in 1:n]
    for (t, _) in vals[2:end]
        nt = length(t)
        @inbounds for i in 1:n
            a = out[i]
            b = t[mod1(i, nt)]
            if (na_rm && isnan(a)) || (greater ? b > a : b < a) || (!na_rm && isnan(b))
                out[i] = b
            end
        end
    end
    if nm !== nothing && length(nm) == n
        return RVector(out; names = nm)
    end
    # seit 1.6.4 wie R mostattributes(): Form (dim, dimnames) des ersten Arguments, wenn die Länge passt
    a1 = args[1]
    if a1 isa NamedMat && length(a1) == n
        return NamedMat(reshape(out, size(a1)); rownames = a1.rownames, colnames = a1.colnames)
    elseif a1 isa AbstractArray && ndims(a1) >= 2 && length(a1) == n
        return reshape(out, size(a1))
    end
    return out
end

"`pmax(..., na.rm)` mit Recycling; Namen vom ersten Argument."
pmax(args...; na_rm::Bool = false) = _pext(args, na_rm, true)
"`pmin(..., na.rm)`."
pmin(args...; na_rm::Bool = false) = _pext(args, na_rm, false)

include("pz_irn_rbase.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
