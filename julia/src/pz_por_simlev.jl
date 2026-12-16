# julia/src/pz_por_simlev.jl – Prüfzugang POR im Modul SimLev: Einheiten, die nur die Tests erreichen (aus por_util.jl).

# ─────────────────────────────────────────────────────────────────────────────
# Genauere Renditeformeln (seit 1.6.2; gleicher Ausdruck wie .cagr_q, .pow1m, .geo_ret, .geo_ann,
# .log1mr2 in r/R/pz_por.R, Python _pz_por und im Kern): außerhalb der Bereiche, in denen die genaue Fassung dasselbe
# bedeutet, die bisherige Formel.
# ─────────────────────────────────────────────────────────────────────────────
# Seit 1.7.0 rechnet der Kern (core/slc_gnu_num.h, Rechenarten gnu_pow1m bis gnu_near_eq, je Formel eine Bindung; SLib ist erst zur Laufzeit
# geladen). Feld x = (a, b) mit den Längen von a und b.
"`q^(1/yrs) - 1` als `expm1(log(q) / yrs)` (q >= 0, yrs endlich und != 0)."
function _cagr_q(q::Real, yrs::Real)
    xv = Float64[q, yrs]; o = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_gnu_cagr_q(xv, length(xv), 1.0, 1.0, 0.0, o, length(o)))
    o[1]
end
"`(1 + x)^e - 1` als `expm1(log1p(x) * e)` (x >= -1, e endlich und != 0)."
function _pow1m(x::Real, e::Real)
    xv = Float64[x, e]; o = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_gnu_pow1m(xv, length(xv), 1.0, 1.0, 0.0, o, length(o)))
    o[1]
end

"`prod(1 + x) - 1` als `expm1(sum(log1p(x)))` (kein NA, alle x >= -1)."
function _geo_ret(x::AbstractVector)
    xv = Float64.(x); o = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_gnu_geo_ret(xv, length(xv), Float64(length(xv)), 0.0, 0.0, o, length(o)))
    o[1]
end
"`prod(1 + x)^(1/yrs) - 1` als `expm1(sum(log1p(x)) / yrs)` (wie `_geo_ret` und `_cagr_q`)."
function _geo_ann(x::AbstractVector, yrs::Real)
    xv = Float64.(x); o = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_gnu_geo_ann(xv, length(xv), Float64(length(xv)), 0.0, Float64(yrs), o,
                                                         length(o)))
    o[1]
end
"`log(1 - r^2)`: `log1p(-r^2)` für r^2 < 1/2, sonst `log((1 - r)(1 + r))` (höchstens 1,4 ulp)."
function _log1mr2(r::Real)
    xv = Float64[r]; o = Vector{Float64}(undef, 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_gnu_log1mr2(xv, length(xv), 1.0, 0.0, 0.0, o, length(o)))
    o[2] > 0 && @warn "NaNs produced"                    # wie R's log
    o[1]
end
