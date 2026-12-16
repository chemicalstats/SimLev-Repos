# Backcast – Gegenstück zu r/R/kon_backcast.R und python/simlev/_kon_backcast.py
#
# Verlängert die Historie eines ETF/ETP (auch gehebelt oder invers) über
# dessen Auflegung hinaus:
#   1. backcast_fit()  passt die Modellparameter auf dem Überlappungszeitraum
#                      von Produkt und Basisindex an,
#   2. backcast()      rechnet das Produkt zurück und verkettet mit der echten
#                      Kursreihe.
#
# Strukturmodell:
#   r_t = beta * L * x_t + (1 - L) * rate_t * T_t / rate_basis - TER_t * T_t / ter_basis
#       - spread * m(L) * T_t / rate_basis - drag * T_t / 365
# PROZENT-KONVENTION: ter, rate, spread und drag in Prozent p. a.
module Backcast

import ..SimLev
using ..SimLev: _bc_doc, _bc_panel
using ..SimLev: RList, RFrame, RVector, nrow, ncol, attrs, NA, rows,
                register_print!, register_summary!, register_plot!, inherits
using Dates
using ..SimLev: chk_msg, chk_stop   # ipr_pruefen.jl (seit 1.6.5)

export backcast_fit, backcast

include("gnu_backcast.jl")
include("kon_backcast.jl")
include("idx_backcast.jl")
include("pz_kon_backcast.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
