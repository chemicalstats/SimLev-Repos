# Herkunft:           übersetzt aus R 4.3.3, src/library/stats/src/approx.c, filter.c; nachgebildet
#                     nach R 4.3.3, src/library/stats/R/approx.R, filter.R
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle)
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang; seit 1.6.0 rechnen regularize.values und filter im C-Kern
#                     core/slc_gnu_rbase_smooth.cpp (sl_r_regularize, sl_r_filter_conv, sl_r_filter_rec).
# Interpolation und Filter (approx, approxfun, r_filter) aus R 4.3.3 stats/R/approx.R, filter.R und
# stats/src/approx.c, filter.c; Python: _r/stats_smooth.py. Die Interpolation je Punkt (approx.c) rechnet seit
# 1.5.0 der C-Kern sl_r_approx (core/slc_gla_rbase.cpp).
# Teil des Untermoduls RStats (eingebunden in stats.jl).
#
# Seit 1.0.0 entfallen fft, bw_nrd0, density, smooth_spline und predict_smooth_spline: SimLev
# nutzt die eigene Gauß-Kerndichte und den eigenen Glättungsspline der C-Bibliothek slc (SimLev.SLib).

# ── approx / approxfun / filter ──────────────────────────────────────────

"Interpolationsfunktion aus `approxfun()`/`ecdf()`; aufrufbar `f(v)`."
struct ApproxFun <: Function
    x::Vector{Float64}
    y::Vector{Float64}
    method::Int
    yleft::Float64
    yright::Float64
    f::Float64
    attrs::Dict{String,Any}
end
