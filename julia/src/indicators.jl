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
module Indicators

import ..SimLev
using ..SimLev: NA, CAbi, LIBSLC, RFrame, RVector, attrs, nrow
using ..SimLev: chk_bool1, chk_choice, chk_cols, chk_df, chk_fmt, chk_int1, chk_msg, chk_name1, chk_num1, chk_scalar,
               chk_stop
using Dates

export indicator_adx, indicator_aroon, indicator_atr, indicator_bands, indicator_cci, indicator_connors_rsi,
       indicator_correlation, indicator_distance, indicator_drawdown, indicator_efficiency, indicator_ichimoku,
       indicator_ma, indicator_macd, indicator_quantile, indicator_regression, indicator_roc, indicator_rolling,
       indicator_rsi, indicator_sar, indicator_schaff, indicator_sharpe, indicator_stochastic, indicator_stop,
       indicator_trix, indicator_tsi, indicator_volatility, series_trading_days

include("indicators_spec.jl")
include("gnu_indicators.jl")
include("ind_indicators.jl")
include("gka_indicators.jl")
include("por_indicators.jl")
include("kon_indicators.jl")
include("ind_indicators_ehlers.jl")   # seit 1.6.6: indicator_adaptive_ma, _filter, _trend_mode, _cog
include("ind_indicators_persistence.jl")   # seit 1.6.6: Persistenz, Varianzquotient, Turbulenz
include("pz_ind_indicators.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
