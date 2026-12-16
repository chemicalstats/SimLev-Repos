# Indicators – Indikatorbibliothek (seit 1.6.6: Gerüst und Durchstich: Bausteine und Glättung,
# indicator_quantile, indicator_correlation, indicator_regression: Momentum, Volatilität, Bänder, Stopps,
# indicator_distance … indicator_stop: Trend, Regime, Drawdown, indicator_sar, _ichimoku, _aroon, _adx,
# _efficiency, _drawdown, _sharpe); Gegenstück zu r/R/ind_indicators.R und
# python/simlev/_ind_indicators.py.
#
# Familie indicator_*: Indikatoren auf Schlusskursen nach dem Erfinder, gerechnet auf Handelstagen
# im gemeinsamen Kern core/slk_ind_core.h (C-ABI simlev_c_ind_mask, simlev_c_indicator). Dieses
# Modul rechnet nichts: _ind_call prüft die Argumente gegen IND_SPEC (indicators_spec.jl, erzeugt aus
# core/indikatoren.tsv) in fester Reihenfolge (gleiche erste Meldung wie R und Python), setzt `nothing` als NaN-Platz,
# erkennt die Eingabeform (Vektor bzw. data + columns), gibt die Hinweise aus und baut die Ausgabe (Vector{Float64}
# bzw. RFrame mit Spalten <spalte> oder <spalte>.<ausgabe> und attrs(df)["filled"]).

const DP = SimLev.DataPrep

# Zusatzregeln der Handelstage (seit 1.7.0, Bits; trading_mask): Handelstag nur mit Wert bzw. nur mit positivem Wert
const _HANDEL = Dict("keine" => 0, "wert" => 1, "positiv" => 2)
const _TD = ("auto", "filled", "all")
const message = SimLev.DataPrep.message

"R-Standard c(...) bzw. Tupel aller Werte = erster Wert."
function _choice_std(@nospecialize(x), choices)
    if x isa Union{Tuple,AbstractVector} && length(x) == length(choices) && all(v -> v isa AbstractString, x) &&
       String[String(v) for v in x] == String[String(c) for c in choices]
        return String(choices[1])
    end
    return x
end
