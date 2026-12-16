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

const _NA = SimLev.NA
const RFrame = SimLev.RFrame
const RList = SimLev.RList
const RVector = SimLev.RVector
const NamedMat = SimLev.NamedMat

_fmat(X) = SimLev.Dependence._fmat(X)

using ..SimLev: _isnum   # idx_util.jl
const _is_num_scalar = _isnum
