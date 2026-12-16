# Sensitivity – Gegenstück zu r/R/stu_sensitivity.R und python/simlev/_stu_sensitivity.py
#
#  sensitivity_grid()         beliebige simulation()-Argumente im Raster
#  sensitivity_rebalancing()  Rebalancing-Frequenz, Versatz und Bänder
#  planning_lumpsum_vs_dca()           Einmalanlage gegen gestreckten Einstieg
#  series_leverage()         Hebelreihe aus einem Index (MSCI-Formel)
#  sensitivity_leverage()     Kennzahlen über den Hebel, optimaler Hebel

"Vergleich mit Toleranz (seit 1.6.5; R `.near_eq`): gleich, wenn |a - b| <= tol max(1, |a|, |b|)."
# seit 1.7.0 im Kern (core/slc_gnu_num.h, gnu_near_eq); NA zählt als ungleich
function _near_eq(a::Real, b::Real, tol = 1e-12)
    xv = Float64[a, b]; out = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_gnu_near_eq(xv, length(xv), 1.0, 1.0, Float64(tol), out, length(out)))
    out[1] == 1.0
end
function _near_eq(a::AbstractVector, b::Real, tol = 1e-12)
    n = length(a)
    n == 0 && return falses(0)
    xv = vcat(Float64.(a), fill(Float64(b), n)); out = Vector{Float64}(undef, n)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_gnu_near_eq(xv, length(xv), Float64(n), Float64(n), Float64(tol), out,
                                                         length(out)))
    out .== 1.0
end
