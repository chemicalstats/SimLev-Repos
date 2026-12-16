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
