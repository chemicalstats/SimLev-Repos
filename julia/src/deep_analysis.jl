# DeepAnalysis – Gegenstück zu r/R/aus_deep_analysis.R und python/simlev/_aus_deep_analysis.py
#
# result_analysis() analysiert ein oder mehrere Ergebnisse von simulation()
# (oder beliebige Kursreihen) nachträglich: Benchmark-Kennzahlen (Alpha, Beta,
# Capture, Tracking Error, Information Ratio, M²), VaR/CVaR, Rendite- und
# Monatstabellen, Saisonalität, Drawdown-Tabelle, rollierende Kennzahlen und
# geldgewichtete Rendite (MWRR).
#
# Die Hilfen im ersten Abschnitt (Datum, Schlüssel, Statistik-/Formatierungs-
# aufrufe, SVG) nutzen auch Planning und AnalysisTests.
module DeepAnalysis

import ..SimLev
using ..SimLev: _match_arg, _which_min, _da_rv   # por_util.jl, aus_util.jl (seit 1.6.1 eine Fassung; _da_rv seit 1.7.0)
using ..SimLev: _AnaSvg, _MONATE_KURZ, _ana_hline, _ana_legend, _ana_lines, _ana_panel, _ana_ramp, _ana_rect,
                _ana_svg_done, _ana_text, _ana_year_ticks
using Dates

export result_analysis

include("gnu_deep_analysis.jl")
include("aus_deep_analysis.jl")
include("grx_deep_analysis.jl")
include("pla_deep_analysis.jl")
include("ind_deep_analysis.jl")
include("ueb_deep_analysis.jl")
include("sim_deep_analysis.jl")
include("stu_deep_analysis.jl")
include("pz_aus.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
