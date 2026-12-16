# julia/src/pz_por_simlev.jl – Prüfzugang POR im Modul SimLev: Einheiten, die nur die Tests erreichen (aus por_util.jl).

# ─────────────────────────────────────────────────────────────────────────────
# Genauere Renditeformeln (seit 1.6.2; gleicher Ausdruck wie .cagr_q, .pow1m, .geo_ret, .geo_ann,
# .log1mr2 in r/R/pz_sim.R, Python _pz_por und im Kern): außerhalb der Bereiche, in denen die genaue Fassung dasselbe
# bedeutet, die bisherige Formel.
# ─────────────────────────────────────────────────────────────────────────────
# Seit 1.7.0 rechnet der Kern (core/slc_gnu_num.h über research_vec op 39; SignalsCore ist erst zur Laufzeit geladen).
_num39(w, a::Vector{Float64}, nb, extra, nout) =
    SimLev.SignalsCore.research_vec(39, a, Float64[w, length(a) - nb, nb, extra], nout)
"`q^(1/yrs) - 1` als `expm1(log(q) / yrs)` (q >= 0, yrs endlich und != 0)."
_cagr_q(q::Real, yrs::Real) = _num39(2, Float64[q, yrs], 1, 0.0, 1)[1]
"`(1 + x)^e - 1` als `expm1(log1p(x) * e)` (x >= -1, e endlich und != 0)."
_pow1m(x::Real, e::Real) = _num39(1, Float64[x, e], 1, 0.0, 1)[1]

"`prod(1 + x) - 1` als `expm1(sum(log1p(x)))` (kein NA, alle x >= -1)."
_geo_ret(x::AbstractVector) = _num39(4, Float64.(x), 0, 0.0, 1)[1]
"`prod(1 + x)^(1/yrs) - 1` als `expm1(sum(log1p(x)) / yrs)` (wie `_geo_ret` und `_cagr_q`)."
_geo_ann(x::AbstractVector, yrs::Real) = _num39(5, Float64.(x), 0, Float64(yrs), 1)[1]
"`log(1 - r^2)`: `log1p(-r^2)` für r^2 < 1/2, sonst `log((1 - r)(1 + r))` (höchstens 1,4 ulp)."
function _log1mr2(r::Real)
    o = _num39(3, Float64[r], 0, 0.0, 2)
    o[2] > 0 && @warn "NaNs produced"                    # wie R's log
    o[1]
end
