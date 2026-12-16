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

"`as.character(x)` (R) eines Skalars."
function _as_chr(x)
    x isa AbstractString && return String(x)
    s = SL.RFmt.as_character(x)
    return s isa AbstractString ? String(s) : String(first(s))
end

"Benannter Vektor einer Kennzahlfunktion → (Namen, Werte)."
function _metric_pairs(m)
    if m isa SL.RVector
        nm = m.names === nothing ? String[] : m.names
        return nm, Float64[_f64(v) for v in m.values]
    elseif m isa Union{SL.RList,AbstractDict,NamedTuple,AbstractVector{<:Pair}}
        kv = _kv(m)
        return String[p.first for p in kv], Float64[_f64(p.second) for p in kv]
    end
    SL.chk_stop("b2b.m_metric_pairs")
end
