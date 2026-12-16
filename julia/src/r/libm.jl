# Herkunft:           nachgebildet nach R 4.3.3, Randregeln von src/main/arithmetic.c um die
#                     libm-Funktionen
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle)
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang.
# RLibm – libm-Funktionen von glibc (statt Julias eigener exp/log/pow), elementweise
#
# Julia rechnet exp, log, log1p, expm1, ^, tanh, sin, … selbst (bzw. über
# openlibm); diese weichen in den letzten Bits von glibc-libm ab, die R
# benutzt. Die Funktionen hier rufen glibc (Linux; macOS libSystem, Windows
# UCRT – dort nicht bitgleich) direkt per `ccall` auf und bilden
# R's Randfälle nach (`R_log`: log(0) = -Inf, log(<0) = NaN; NA/NaN bleiben
# erhalten). Vorlage: python/simlev/_r/libm.py.
#
# Jede Funktion hat eine Skalarvariante (`Real` → `Float64`, Broadcast-fähig:
# `RLibm.exp.(x)`) und eine Vektor-/Matrixvariante (`AbstractArray` → Array
# gleicher Form). `pow` recycelt wie R (Länge 1 oder gleich lang).
#
# Seit 1.6.4 warnen die Funktionen wie R's `math1`/`math2` einmal je Aufruf mit
# "NaNs produced", wenn ein Ergebnis NaN ist, ohne dass die Eingabe (bei `log(x, base)` keine der beiden) NaN war;
# `pow` warnt wie R's Arithmetik bei Längen, die kein Vielfaches voneinander sind, und wie R's `R_pow` je Element
# `(-Inf)^y` mit endlichem `y > 2^64`. Der Punktaufruf `RLibm.log.(x)`
# rechnet wie ein Aufruf mit dem ganzen Feld (eine Warnung, nicht eine je Element). Ohne Warnung: die Skalarkerne
# `_exp`, `_log`, … und `_logb` (RExpr warnt selbst je Ausdruck).
module RLibm

import ..SimLev

# Bibliothek je Betriebssystem: an einer Stelle in rnum.jl (`SimLev._LIBM`)
const LIBM = SimLev._LIBM

# ── rohe glibc-Aufrufe (C-Semantik) ─────────────────────────────────────────
# (seit 1.6.4 nur die genutzten; atanh, asin, acos, sinh, cosh, lgamma und atan2 ohne Nutzer entfallen wie in Python 1.6.3)
for f in (:exp, :log, :log1p, :expm1, :log2, :log10, :sin, :cos, :tan, :tanh, :atan)
    cf = Symbol(:c_, f)
    @eval @inline $cf(x::Float64) = ccall(($(QuoteNode(f)), LIBM), Float64, (Float64,), x)
end

# ── Skalarkerne mit R-Randfällen ───────────────────────────────────────────
# seit 1.6.4 wie R: exp/expm1 geben wie math1 ein NaN in x Bit für Bit zurück (auch NA
# 0x7FF0…07A2; bis 1.6.3 von libm still gemacht), log2/log10 wie math2/logbase NA_real_ für NA und R_NaN für jedes
# andere NaN (bis 1.6.3 x selbst, auch -NaN)
@inline _exp(x::Float64) = isnan(x) ? x : c_exp(x)
@inline _expm1(x::Float64) = isnan(x) ? x : c_expm1(x)
@inline _log(x::Float64) = x > 0 ? c_log(x) : x == 0 ? -Inf : isnan(x) ? x : NaN
@inline _log1p(x::Float64) = x > -1 ? c_log1p(x) : x == -1 ? -Inf : isnan(x) ? x : NaN
@inline _nan_lb(x::Float64) = SimLev.isna_strict(x) ? SimLev.NA : NaN
@inline _log2(x::Float64) = x > 0 ? c_log2(x) : x == 0 ? -Inf : _nan_lb(x)
@inline _log10(x::Float64) = x > 0 ? c_log10(x) : x == 0 ? -Inf : _nan_lb(x)
@inline _nanin(f, x::Float64) = (y = f(x); isnan(y) ? (isnan(x) ? x : NaN) : y)
@inline _sin(x::Float64) = _nanin(c_sin, x)
@inline _cos(x::Float64) = _nanin(c_cos, x)
@inline _tan(x::Float64) = _nanin(c_tan, x)
@inline _tanh(x::Float64) = c_tanh(x)
@inline _atan(x::Float64) = c_atan(x)

for (f, k) in ((:exp, :_exp), (:log1p, :_log1p), (:expm1, :_expm1), (:log2, :_log2),
               (:log10, :_log10), (:sin, :_sin), (:cos, :_cos), (:tan, :_tan), (:tanh, :_tanh),
               (:atan, :_atan))
    @eval $f(x::Real) = _nanw($k(Float64(x)), x)
    @eval $f(x::AbstractArray) = _nanw(apply1($k, x), x)
    @eval $f(x::Union{AbstractString,AbstractChar}) = apply1($k, x)   # Text: Fehler wie R (seit 1.6.4)
end

"""
    log(x[, base])

R's `log(x)` (`R_log`); mit `base` wie R's `logbase`: `base == 10` → `log10`,
`base == 2` → `log2`, sonst `R_log(x) / R_log(base)`.
"""
log(x::Real) = _nanw(_log(Float64(x)), x)
log(x::AbstractArray) = _nanw(apply1(_log, x), x)
log(x::Union{AbstractString,AbstractChar}) = apply1(_log, x)   # Text: Fehler wie R (seit 1.6.4)
function log(x, base::Real)
    base == 10 && return log10(x)
    base == 2 && return log2(x)
    lb = _log(Float64(base))
    fb = Float64(base)
    # NaN in x oder base nach R's math2 (seit 1.6.4: NA ergibt NA_real_, sonst R_NaN)
    one(v) = (isnan(v) || isnan(fb)) ? _nan_lb2(v, fb) : _log(v) / lb
    return x isa Real ? _nanw(one(Float64(x)), x, base) : _nanw(apply1(one, x), x, base)
end
log(x, ::Nothing) = log(x)
log(x, base) = _istext(base) ? error("non-numeric argument to mathematical function") :
    throw(MethodError(log, (x, base)))   # Text als Basis: Fehler wie R
"Skalar `log(x, b)` wie `log(x, base)`, ohne Warnung (für RExpr; seit 1.6.4)."
_logb(x::Float64, b::Real) = (isnan(x) || isnan(b)) ? _nan_lb2(x, Float64(b)) :
    b == 10 ? _log10(x) : b == 2 ? _log2(x) : _log(x) / _log(Float64(b))
# NaN-Regel von R's math2 (seit 1.6.4): NA in x oder base ergibt NA_real_, sonst ein NaN R_NaN
_nan_lb2(x::Float64, b::Float64) = (SimLev.isna_strict(x) || SimLev.isna_strict(b)) ? SimLev.NA : NaN

# Punktaufruf mit einem Feld wie ein Aufruf mit dem ganzen Feld (seit 1.6.4): gleiche Werte je Element, eine
# Warnung je Aufruf wie R
for f in (:exp, :log, :log1p, :expm1, :log2, :log10, :sin, :cos, :tan, :tanh, :atan)
    @eval Base.broadcasted(::typeof($f), x::AbstractArray{<:Real}) = $f(x)
    @eval Base.broadcasted(::typeof($f), x::Base.Broadcast.Broadcasted) = $f(Base.materialize(x))
end

include("pz_gel.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
