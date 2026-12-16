# Sensitivity – Gegenstück zu r/R/stu_sensitivity.R und python/simlev/_stu_sensitivity.py
#
#  sensitivity_grid()         beliebige simulation()-Argumente im Raster
#  sensitivity_rebalancing()  Rebalancing-Frequenz, Versatz und Bänder
#  planning_lumpsum_vs_dca()           Einmalanlage gegen gestreckten Einstieg
#  series_leverage()         Hebelreihe aus einem Index (MSCI-Formel)
#  sensitivity_leverage()     Kennzahlen über den Hebel, optimaler Hebel

"Vergleich mit Toleranz (seit 1.6.5; R `.near_eq`): gleich, wenn |a - b| <= tol max(1, |a|, |b|)."
# seit 1.7.0 im Kern (core/slc_gnu_num.h über research_vec op 39); NA zählt als ungleich
_near_eq(a::Real, b::Real, tol = 1e-12) =
    SimLev.SignalsCore.research_vec(39, Float64[a, b], Float64[6, 1, 1, tol], 1)[1] == 1.0
function _near_eq(a::AbstractVector, b::Real, tol = 1e-12)
    n = length(a)
    n == 0 && return falses(0)
    SimLev.SignalsCore.research_vec(39, vcat(Float64.(a), fill(Float64(b), n)), Float64[6, n, n, tol], n) .== 1.0
end
