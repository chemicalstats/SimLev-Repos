# Overfitting – Gegenstück zu r/R/ueb_overfitting.R und python/simlev/_ueb_overfitting.py
#
#  overfit_pbo()                    Probability of Backtest Overfitting (CSCV)
#  sharpe_probabilistic()   Probabilistic Sharpe Ratio
#  sharpe_deflated()        Deflated Sharpe Ratio inkl. effektiver Versuchsanzahl
#  overfit_walk_forward()           rollierende Auswahl In-Sample, Bewertung Out-of-Sample
#  param_bootstrap()        beste Punkte einer Suche auf Bootstrap-Pfaden
#  sharpe_haircut()         Sharpe-Ratio-Abschlag für Mehrfachtests
#
# Daneben die kleinen R-Hilfen (colSums, order, rank, median, match.arg,
# modifyList, SVG-Grafik …), die ParamSearch und Sensitivity mitbenutzen.

const SL = SimLev

export overfit_pbo, sharpe_probabilistic, sharpe_deflated, overfit_walk_forward, param_bootstrap, sharpe_haircut

# ═════════════════════════════════════════════════════════════════════════════
# Kleine R-Hilfen (auch von ParamSearch / Sensitivity benutzt)
# ═════════════════════════════════════════════════════════════════════════════

using ..SimLev: _isna, _f64   # gnu_util.jl, r/rnum.jl (seit 1.6.3 bzw. 1.6.4)
using ..SimLev: chk_bool1, chk_dots, chk_fmt, chk_int1, chk_max, chk_nofactor, chk_num1, chk_scalar,
                chk_stop   # ipr_pruefen.jl (seit 1.6.4)

"Schlüssel/Werte einer benannten Liste (RList, Dict, NamedTuple, Pair-Vektor, RVector)."
_kv(x::Nothing) = Pair{String,Any}[]
_kv(x::SL.RList) = Pair{String,Any}[k => v for (k, v) in x]
_kv(x::AbstractDict) = Pair{String,Any}[String(string(k)) => v for (k, v) in x]
_kv(x::NamedTuple) = Pair{String,Any}[String(k) => v for (k, v) in pairs(x)]
_kv(x::SL.RVector) = x.names === nothing ? Pair{String,Any}[] : Pair{String,Any}[k => v for (k, v) in zip(x.names, x.values)]
_kv(x::AbstractVector{<:Pair}) = Pair{String,Any}[String(string(p.first)) => p.second for p in x]
_kv(x::Tuple) = Pair{String,Any}[String(string(p.first)) => p.second for p in x]
_kv(x::SL.RFrame) = Pair{String,Any}[k => c for (k, c) in pairs(x)]
_kv(x) = Pair{String,Any}[]
