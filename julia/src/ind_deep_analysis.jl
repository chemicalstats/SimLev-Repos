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

"R's `max()` für Doubles (NA vor NaN, erstes Maximum bei Gleichstand)."
function _rmax(x)
    s = -Inf; upd = false
    for v in x
        v = Float64(v)
        if isnan(v)
            (!upd || !SimLev.isna_strict(s)) && (s = v)
            upd = true
        elseif !upd || v > s
            s = v; upd = true
        end
    end
    upd || @warn "no non-missing arguments to max; returning -Inf"
    s
end
"R's `min()` für Doubles."
function _rmin(x)
    s = Inf; upd = false
    for v in x
        v = Float64(v)
        if isnan(v)
            (!upd || !SimLev.isna_strict(s)) && (s = v)
            upd = true
        elseif !upd || v < s
            s = v; upd = true
        end
    end
    upd || @warn "no non-missing arguments to min; returning Inf"
    s
end

"Schlüssel `format(date, \"%Y\")`."
_key_year(days) = Int[Dates.year(_date1(v)) for v in days]

# ── Statistik / Formatierung (Infrastruktur) ────────────────────────────────

_vecf(x) = x isa AbstractArray ? Float64[Float64(e) for e in vec(collect(x isa SimLev.RVector ? x.values : x))] :
           x isa Real ? [Float64(x)] : _f64(collect(x))

"`print(<matrix>)`."
_print_matrix(io::IO, M) = print(io, _print_txt(SimLev.RFmt.print_matrix, M))
