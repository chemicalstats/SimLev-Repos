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

"""Namen und Elemente einer R-Liste (`names(x)` → nothing, wenn unbenannt). Seit 1.6.5: ein
ungeordnetes `Dict` mit mehr als einem Eintrag gibt eine Warnung (Hash-Reihenfolge; später ein Fehler); `fn` nennt
die aufrufende Funktion."""
function _list_items(x; fn = nothing)
    if x isa Base.Dict && length(x) > 1
        @warn chk_msg("c.dict_reihenfolge", fn === nothing ? "SimLev" : String(fn))
    end
    if x isa AbstractDict
        return String[String(string(k)) for k in keys(x)], Any[v for v in values(x)]
    elseif x isa AbstractVector{<:Pair}
        return String[String(string(p.first)) for p in x], Any[p.second for p in x]
    end
    nothing, Any[v for v in x]
end
