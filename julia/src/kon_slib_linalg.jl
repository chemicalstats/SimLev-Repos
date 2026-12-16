# SLib – Hüllen der C-Bibliothek slc über ccall: lineare Algebra, Matrixprodukt,
# kleinste Quadrate und Logit-IRLS, Stineman-Interpolation, Glättungsspline, Kerndichte.
#
# Wird innerhalb von `module SLib` (slib.jl) eingebunden und nutzt dessen Kontext (_ctx/_finish)
# und LIBSLC. Gegenstück zu r/R/kon_slc_linalg.R (R) und python/simlev/_gla_lib_linalg.py (Python). Die
# Rechnung steht in deps/core/slc_{gla_linalg,gla_matmul,gla_lsq,gla_stine,gla_spline,gmo_kde}.cpp (Kopien von core/).
# Fehlertexte und Warnungen kommen aus dem Kern. Matrizen sind AbstractMatrix (spaltenweise wie
# in C), Vektoren AbstractVector bzw. Zahlen. Benannte Ergebnisse als Dict{String,Any}.
#
# Seit 1.0.0 rufen die Ports diese Hüllen an denselben Stellen wie R.

"""Rechnungen von backcast und scenarios und der Bindungshüllen im Kern (seit 1.7.0, `research_vec` op 63; Arten in
`core/slk_por_research.h` bei `research_vec`)."""
function bcs_rv(art, x, par = Float64[], nout = length(x))
    pv = Float64[Float64(art)]
    for p in par
        push!(pv, Float64(p))
    end
    xv = Float64[]
    for v in x
        push!(xv, Float64(v))
    end
    return parentmodule(@__MODULE__).SignalsCore.research_vec(63, xv, pv, nout)
end
