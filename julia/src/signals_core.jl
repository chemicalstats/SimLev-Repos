# SignalsCore – .roll_mean_core, .roll_cov_core: geteilte C++-Kerne aus core/slk_por_research.h über die
# C-ABI-Hülle (CAbi; bis 1.1.0 Julia-Port). Gegenstück zu python/simlev/_dsh_signals_core.py und python/simlev/_gfe_signals_core.py.
module SignalsCore

import ..SimLev
using ..SimLev: NA, CAbi, LIBSLC
using Dates

export roll_mean_core, roll_cov_core, roll_max_core, research_vec

include("gfe_signals_core.jl")
include("dsh_signals_core.jl")
include("pz_gfe_signalscore.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end
