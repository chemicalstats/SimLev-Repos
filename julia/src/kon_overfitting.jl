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

"Datumswerte über `SimLev.DataPrep._to_date` → Vector{Date}."
function _dates(x, what)
    d = SL.DataPrep._to_date(x, what)
    d isa Date && return [d]
    return collect(d)
end

"Element einer Liste (`x\$k`, `NULL` → `nothing`)."
function _lget(x, k::AbstractString)
    x === nothing && return nothing
    x isa SL.RList && return get(x, k, nothing)
    x isa SL.RFrame && return haskey(x, k) ? x[k] : nothing
    x isa NamedTuple && return get(x, Symbol(k), nothing)
    x isa SL.Strategy && return nothing
    if x isa AbstractDict
        haskey(x, k) && return x[k]
        haskey(x, Symbol(k)) && return x[Symbol(k)]
        return nothing
    end
    x isa AbstractVector{<:Pair} && (for p in x; String(string(p.first)) == k && return p.second; end; return nothing)
    return nothing
end

_days(d::Date) = Dates.value(d - Date(1970, 1, 1))

_tofloat(v) = Float64[_f64(e) for e in v]
