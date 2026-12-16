# Withdrawal – Gegenstück zu r/R/ent_withdrawal.R und python/simlev/_ent_withdrawal.py
#
# Entnahme-Simulationen (Ruhestand / Decumulation):
#   withdrawal_rule        Regel-Objekt (14 Regeln)
#   withdrawal_cohorts     historische rollierende Kohorten (Bengen/Trinity)
#   withdrawal_paths       Periodenrenditen aus Bootstrap-Pfaden, Ergebnislisten oder Studien
#   result_index           zeitgewichteter Wertindex eines Simulationsergebnisses
#   withdrawal_simulation  schneller Kern über viele Pfade, optional mit Steuern
#   withdrawal_perfect_rate, withdrawal_max_rate, withdrawal_horizon
#
# PROZENT-KONVENTION: rate, ceiling, floor, cut, raise, exp_return usw. in
# Prozent (rate = 4 bedeutet 4 % p. a.), wie im restlichen Paket.
module Withdrawal

import ..SimLev
using Dates
using Printf

export withdrawal_rule, withdrawal_cohorts, result_index, withdrawal_paths, withdrawal_perfect_rate,
       withdrawal_simulation, withdrawal_max_rate, withdrawal_horizon

include("gnu_withdrawal.jl")
include("gel_withdrawal.jl")
include("grx_withdrawal.jl")
include("ent_withdrawal.jl")
include("kon_withdrawal.jl")
include("aus_withdrawal.jl")
include("sim_withdrawal.jl")
include("pz_ent_withdrawal.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
