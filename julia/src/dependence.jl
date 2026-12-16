# Dependence – Gegenstück zu r/R/abh_dependence.R und python/simlev/_abh_dependence.py
#
#   dependence_analysis()   Korrelationen (Pearson, Spearman, Kendall), empirische
#                           Tail-Abhängigkeit, Exceedance-Korrelationen, Copula-Fits,
#                           rollierende Korrelation, DCC(1,1), bedingte Analyse nach
#                           Regimen von Drittvariablen mit Block-Bootstrap
#   copula_fit()            Gauss, t, Clayton, Gumbel, Frank inkl. Rotationen
#   tail_dependence()       empirische Tail-Koeffizienten und Exceedance-Korrelationen
#   dependence_dcc()               DCC(1,1) nach Engle (2002)
#   quantile_regression()          lineare Quantilsregression (exakt, mit Optimalitätsnachweis)
#   tail_regression()       Renditequantile in Abhängigkeit von Drittvariablen
#   tail_covar()        CoVaR / Delta-CoVaR (Adrian & Brunnermeier 2016)
#   dependence_validate()   erhalten Bootstrap-Pfade die Abhängigkeitsstruktur?
#   regime_subset()         Zeilen eines Regimes für Stress-Bootstraps
#
# Drittvariablen gehen immer verzögert ein: Die Rendite der Periode t wird dem
# Zustand zugeordnet, der am Ende der Periode t - 1 bekannt war.
#
# Bedingungen als Text (`regime_subset(condition = "infl >= 4 & us > 1")`,
# `view_prob(expr)` in Scenarios) werden wie in R über den Spalten ausgewertet,
# siehe `_eval_condition`.
module Dependence

import ..SimLev
using ..SimLev: _match_arg   # ipr_pruefen.jl (seit 1.6.1 eine Fassung)
using ..SimLev: _grid_bars!, _grid_lines!, _grid_scatter!, _grid_svg
using Dates

export copula_fit, tail_dependence, dependence_dcc, dependence_analysis, quantile_regression, tail_regression,
       tail_covar, dependence_validate, regime_subset

include("gnu_dependence.jl")
include("reg_dependence.jl")
include("kon_dependence.jl")
include("abh_dependence.jl")
include("sze_dependence.jl")
include("grx_dependence.jl")
include("por_dependence.jl")
include("pz_abh_dependence.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
