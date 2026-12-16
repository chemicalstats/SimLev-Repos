# ParamSearch – Gegenstück zu r/R/ueb_param_search.R und python/simlev/_ueb_param_search.py
#
#  param_space() / param_range()   Suchraum (diskret oder kontinuierlich)
#  param_search()                  Raster, Zufallssuche oder Latin Hypercube;
#                                  simulation() je Punkt, Kennzahlen und
#                                  tägliche TWR-Renditen
#  param_plateau()                       Nachbarschafts-Glättung der Zielgröße
module ParamSearch

import ..SimLev
using ..SimLev: _res_fig, _res_finish, _res_line!, _res_panel, _res_points!, _res_pal, _res_range, _res_rect!,
                _res_text!, _res_tx, _res_ty
using Dates

include("gnu_param_search.jl")
include("gel_param_search.jl")
include("grx_param_search.jl")
include("stu_param_search.jl")
include("ueb_param_search.jl")
include("sim_param_search.jl")
include("pla_param_search.jl")
include("pz_ueb_paramsearch.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
