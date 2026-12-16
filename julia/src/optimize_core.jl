# OptimizeCore – Optimierungskerne aus core/slk_por_research.h (geteilte C++-Kerne)
#
#   proj_box_simplex   exakte Projektion auf {w : sum w = 1, lo <= w <= hi}
#                      (Knickpunkt-Verfahren), `.proj_box_simplex`
#   qp_box_simplex     min 0.5 w'Qw + c'w auf dem beschränkten Simplex
#                      (FISTA mit adaptivem Neustart), `.qp_box_simplex`
#   min_cvar_core      minimaler CVaR (geglättete Rockafellar-Uryasev-
#                      Formulierung, FISTA mit Schrittweitensuche), `.min_cvar_core`
#   opt_weights        Gewichte von `.opt_core` (seit 1.7.0; alle Verfahren samt der Suche entlang der
#                      Effizienzgrenze, bis 1.6.6 `qp_max_ratio` und je Programm ein Aufruf), `C_opt_weights`
#   frontier           Effizienzgrenze von `portfolio_frontier` (seit 1.7.0), `C_frontier`
#
# Es rechnen die geteilten Kerne wie in R und Python über die C-ABI-Hülle core/cabi_*.cpp (CAbi).
# Der frühere Julia-Port samt der Nachbildung von libstdc++ `std::sort`/`std::nth_element` und
# `quantile7` ist seit 1.2.0 entfallen. Gegenstück zu python/simlev/_por_optimize_core.py.
module OptimizeCore

import ..SimLev
using ..SimLev: CAbi, LIBSLC
using ..SimLev: chk_stop   # ipr_pruefen.jl (seit 1.6.5)

export proj_box_simplex, qp_box_simplex, min_cvar_core, opt_weights, frontier

include("por_optimize_core.jl")
include("pz_por_optimizecore.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
