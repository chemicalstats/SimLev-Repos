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

"Zeichenketten eines (Vektor-)Ergebnisses."
_strs(x) = x isa AbstractString ? [String(x)] : String[String(e) for e in x]

"Druckausgabe (Text von `print()`, RFmt.print_*) mit abschließendem Zeilenumbruch."
_print_txt(f::Function, args...; kw...) = String(f(args...; kw...)) * "\n"

"`print(<named vector>)`."
_print_vector(io::IO, v) = print(io, _print_txt(SimLev.RFmt.print_vector, v))
