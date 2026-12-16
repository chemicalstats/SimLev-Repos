# DataPrep – Gegenstück zu r/R/kon_data_prep.R und python/simlev/_kon_data_prep.py
#
#   series_align        Quellen nach Datum zusammenführen, Kalender, Füllung
#   series_check        Prüfbericht (Lücken, Ausreißer, Spikes, Splits, stehende Kurse)
#   series_align_macro         Makroreihen mit Veröffentlichungsverzug auf den Tageskalender
#   series_convert_currency    Währungsumrechnung
#   index_total_return  Kurs- zu Total-Return-Index
#   series_deflate             reale Werte über einen Preisindex
#   series_splice       Ketten aus mehreren Reihen
#   strategy_from_weights, portfolio_template
#
# Datumswerte: R-`Date`-Vektoren entsprechen `Vector{Date}` (mit NA:
# `Vector{Union{Missing,Date}}`). Intern wird mit Tagen seit 1970-01-01 als
# Float64 gerechnet (`_days`, NA = `SimLev.NA`); `_as_dates` wandelt zurück.
module DataPrep

import ..SimLev
using ..SimLev: _match_arg, _which_min, _da_rv   # por_util.jl, aus_util.jl (_match_arg auch für Backcast über DP.) (seit 1.6.1 eine Fassung; _da_rv seit 1.7.0)
using ..SimLev: chk_numvec   # ipr_pruefen.jl (seit 1.6.4)
using ..SimLev: chk_msg, chk_stop   # ipr_pruefen.jl (seit 1.6.5)
using ..SimLev: chk_tage_ab1   # ipr_pruefen.jl (seit 1.7.0)
using ..SimLev: RList, RFrame, RVector, nrow, attrs, NA, rows,
                register_print!, inherits
using Dates

export series_align, series_check, series_align_macro, series_convert_currency, index_total_return, series_deflate,
       series_splice, strategy_from_weights, portfolio_template, series_roles

include("kon_data_prep.jl")
include("ueb_data_prep.jl")
include("stu_data_prep.jl")
include("grx_data_prep.jl")
include("sim_data_prep.jl")
include("idx_data_prep.jl")
include("gnu_data_prep.jl")
include("ind_data_prep.jl")
include("tak_data_prep.jl")
include("por_data_prep.jl")
include("pz_kon_dataprep.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
