# DependenceCore – .kendall_tau_core, .quantile_reg_core, .hmm_em_core, .goal_dp, .pbo_cscv und seit 1.7.0 die
# Bootstrap-Schleifen von sharpe_test, overfit_reality_check und tail_regression aus
# core/slk_por_research.h (.hmm_forward_backward ohne Aufrufer im Paket entfällt seit 1.6.4): geteilte C++-Kerne
# wie in R und Python über die C-ABI-Hülle core/cabi_*.cpp (CAbi). Der frühere Julia-Port (samt der Nachbildung von libstdc++
# `std::sort` und dem NaN-genauen HMM-Weg) ist seit 1.2.0 entfallen, der Port des DCC-Filters seit
# 1.0.0 (den DCC-Filter rechnet die C-Bibliothek slc, SimLev.SLib.dcc_filter). Gegenstück zu
# python/simlev/_ueb_dependence_core.py.
module DependenceCore

import ..SimLev
using ..SimLev: CAbi, LIBSLC
using ..SimLev: chk_stop   # ipr_pruefen.jl (seit 1.6.5)

export kendall_tau_core, quantile_reg_core, hmm_em, goal_dp, goal_forward, pbo_cscv, QuantileRegError, sharpe_delta, sharpe_boot,
       reality_check, tail_reg_boot, tail_covar_boot

include("abh_dependence_core.jl")
include("pla_dependence_core.jl")
include("reg_dependence_core.jl")
include("ueb_dependence_core.jl")
end # module
