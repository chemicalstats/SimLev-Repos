# SignalsCore – roll_max_core: geteilter C++-Kern aus core/slk_gfe_research.h über die C-ABI-Hülle (CAbi; bis
# 1.1.0 Julia-Port); roll_mean_core und roll_cov_core stehen im Prüfzugang (pz_gfe_signalscore.jl).
# Gegenstück zu python/simlev/_gfe_signals_core.py.

"""
    roll_max_core(x, w)

Gleitendes Maximum über `w >= 1` Zeilen einschließlich der aktuellen (am Anfang kürzer; seit 1.6.3): Kern
`roll_max_core` (core/slk_gfe_research.h, monotone Schlange, O(m)) mit der Ordnung von Julias `maximum`
(`zero = 1`: −0 < +0); NaN/NA zählen wie −Inf. Gleich `maximum(x[max(1, i - w + 1):i])` je Zeile.
"""
function roll_max_core(x::Vector{Float64}, w::Int)
    out = Vector{Float64}(undef, length(x))
    CAbi.check(SimLev.SLib.simlev_c_roll_max_core(
                     x, length(x), w, Cint(1), out))
    return out
end
