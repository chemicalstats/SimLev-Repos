# Scenarios – Gegenstück zu r/R/por_scenarios.R und python/simlev/_por_scenarios.py
#
#   scenario_entropy_pooling()   gewichtet Szenarien so um, dass sie eigene Annahmen
#                       ("Views") erfüllen, bei minimaler relativer Entropie
#                       (Meucci 2008, Fully Flexible Probabilities)
#   view_mean(), view_prob(), view_vol()   Bausteine für Annahmen
#   scenario_copula()  Szenarien aus t- bzw. Gauss-Copula mit empirischen
#                       Rändern, optional unter Stress
#   scenario_risk()     Portfolio-Kennzahlen auf (gewichteten) Szenarien
#   scenario_crisis()     ein Portfolio durch historische Krisenfenster
#
# `view_prob(expr, …)`: `expr` ist ein Ausdruck als Text in R-Syntax über den
# Spalten der Szenarien (z. B. "aktien < -2 & inflation > 2"), ausgewertet wie
# `Dependence._eval_condition` mit dem gemeinsamen Auswerter `SimLev.RExpr`
# (R-Syntax, Vorrang und NA-Logik wie R; freie Variablen aus `env`).
module Scenarios

import ..SimLev
using Dates
using ..SimLev: chk_msg, chk_stop   # ipr_pruefen.jl (seit 1.6.5)

export view_mean, view_prob, view_vol, view_cor, view_rank, scenario_entropy_pooling, scenario_copula, scenario_risk, scenario_crisis

include("gnu_scenarios.jl")
include("sze_scenarios.jl")
include("abh_scenarios.jl")
include("por_scenarios.jl")
end # module
