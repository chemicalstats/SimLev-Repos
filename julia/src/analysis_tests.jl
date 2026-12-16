# AnalysisTests – Gegenstück zu r/R/ind_analysis_tests.R und python/simlev/_ind_analysis_tests.py
#
#   signal_analysis()    Vorwärtsrenditen je Signalbereich (Regressogramm)
#   sharpe_test()        Unterschied zweier Sharpe Ratios (Ledoit & Wolf 2008)
#   overfit_reality_check()      White (2000) Reality Check und Hansen (2005) SPA
#   sharpe_min_track_record()   Mindestlänge einer Historie (Bailey & López de Prado 2012)
#   result_heatmap()     annualisierte (reale) Renditen je Startjahr und Haltedauer
module AnalysisTests

import ..SimLev
using ..SimLev: _AnaSvg, _ana_hline, _ana_legend, _ana_lines, _ana_panel, _ana_points, _ana_ramp, _ana_rect,
                _ana_svg_done
using Dates

export signal_analysis, sharpe_test, overfit_reality_check, sharpe_min_track_record, result_heatmap

include("gnu_analysis_tests.jl")
include("ueb_analysis_tests.jl")
include("ind_analysis_tests.jl")
include("por_analysis_tests.jl")
include("aus_analysis_tests.jl")
include("pz_ind_analysistests.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
