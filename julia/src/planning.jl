# Planning – Gegenstück zu r/R/pla_planning.R und python/simlev/_pla_planning.py
#
#   series_shift_return()  verschiebt historische Renditen auf eine eigene
#                          Renditeannahme (Streuung, Abhängigkeiten und
#                          Verlaufsmuster bleiben erhalten)
#   bootstrap_pooled()     stationärer Block-Bootstrap über mehrere Länder
#                          (Anarkulova, Cederburg & O'Doherty 2022)
#   portfolio_returns()    Periodenrenditen von Kandidaten-Portfolios
#   planning_goal()        dynamische Programmierung für Zielwahrscheinlich-
#                          keiten (Das, Ostrov, Radhakrishnan & Srivastav 2020)
module Planning

import ..SimLev
using ..SimLev: _AnaSvg, _ana_hline, _ana_legend, _ana_panel, _ana_ramp, _ana_rect, _ana_svg_done
using Dates

export series_shift_return, bootstrap_pooled, portfolio_returns, planning_goal

include("gnu_planning.jl")
include("kon_planning.jl")
include("boo_planning.jl")
include("por_planning.jl")
include("pla_planning.jl")
end # module
