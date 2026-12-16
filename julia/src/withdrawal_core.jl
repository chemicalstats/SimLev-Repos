# WithdrawalCore – .wd_simulate aus core/slk_ent_withdrawal.h: geteilter C++-Kern wie in R und Python über
# die C-ABI-Hülle core/cabi_*.cpp (CAbi). Der frühere Julia-Port (rule_amount, pmt_due,
# FIFO-Steuer) ist seit 1.2.0 entfallen. Seit 1.5.0 auch die Auswertung je Pfad (wd_metrics, wd_pwr,
# wd_tariff_compact). Gegenstück zu python/simlev/_ent_withdrawal_core.py.
module WithdrawalCore

import ..SimLev
using ..SimLev: CAbi, LIBSLC

export wd_simulate, wd_metrics, wd_pwr, wd_tariff_compact, wd_lots, wd_tariff_check

include("ent_withdrawal_core.jl")
include("sim_withdrawal_core.jl")
end # module
