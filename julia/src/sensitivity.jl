# Sensitivity – Gegenstück zu r/R/stu_sensitivity.R und python/simlev/_stu_sensitivity.py
#
#  sensitivity_grid()         beliebige simulation()-Argumente im Raster
#  sensitivity_rebalancing()  Rebalancing-Frequenz, Versatz und Bänder
#  planning_lumpsum_vs_dca()           Einmalanlage gegen gestreckten Einstieg
#  series_leverage()         Hebelreihe aus einem Index (MSCI-Formel)
#  sensitivity_leverage()     Kennzahlen über den Hebel, optimaler Hebel
module Sensitivity

import ..SimLev
using ..SimLev: _res_fig, _res_finish, _res_line!, _res_panel, _res_points!, _res_range, _res_rect!, _res_vline!
using Dates

include("gnu_sensitivity.jl")
include("gel_sensitivity.jl")
include("kon_sensitivity.jl")
include("stu_sensitivity.jl")
include("sim_sensitivity.jl")
include("irn_sensitivity.jl")
include("pla_sensitivity.jl")
include("ent_sensitivity.jl")
include("ueb_sensitivity.jl")
end # module
