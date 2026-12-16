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

const _MASK = Dict("vektor" => 0, "auto" => 1, "filled" => 2, "all" => 3)
