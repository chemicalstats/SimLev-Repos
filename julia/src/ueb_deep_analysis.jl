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

"Quotient - 1 aufeinanderfolgender Werte (auch analysis_tests.jl; seit 1.7.0 im Kern, ueb_ratio_m1)."
function _ratio_m1(v)
    x_rm = Float64[Float64(e) for e in v]; o = Vector{Float64}(undef, max(length(v) - 1, 0))
    SimLev.CAbi.check(SimLev.SLib.simlev_c_ueb_ratio_m1(x_rm, length(x_rm), o, length(o)))
    return o
end
