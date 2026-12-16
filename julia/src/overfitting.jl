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
module Overfitting

import ..SimLev
using ..SimLev: _match_arg, _which_max   # ipr_pruefen.jl, reg_util.jl (_match_arg auch für ParamSearch/Sensitivity über OF.) (seit 1.6.1 eine Fassung)
using ..SimLev: _res_abline!, _res_fig, _res_finish, _res_hline!, _res_legend!, _res_line!, _res_panel, _res_points!,
                _res_range, _res_rect!, _res_vline!
using Dates
using Base.CoreLogging: with_logger, NullLogger   # ohne Paketabhängigkeit Logging (seit 1.6.3)

include("gnu_overfitting.jl")
include("gel_overfitting.jl")
include("ueb_overfitting.jl")
include("stu_overfitting.jl")
include("kon_overfitting.jl")
include("pz_ueb_overfitting.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
