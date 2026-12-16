# Indicators – Indikatorbibliothek (seit 1.6.6: Gerüst und Durchstich: Bausteine und Glättung,
# indicator_quantile, indicator_correlation, indicator_regression: Momentum, Volatilität, Bänder, Stopps,
# indicator_distance … indicator_stop: Trend, Regime, Drawdown, indicator_sar, _ichimoku, _aroon, _adx,
# _efficiency, _drawdown, _sharpe); Gegenstück zu r/R/ind_indicators.R und
# python/simlev/_ind_indicators.py.
#
# Familie indicator_*: Indikatoren auf Schlusskursen nach dem Erfinder, gerechnet auf Handelstagen
# im gemeinsamen Kern core/slk_ind_core.h (C-ABI simlev_c_gka_mask, simlev_c_indicator). Dieses
# Modul rechnet nichts: _ind_call prüft die Argumente gegen IND_SPEC (indicators_spec.jl, erzeugt aus
# core/indikatoren.tsv) in fester Reihenfolge (gleiche erste Meldung wie R und Python), setzt `nothing` als NaN-Platz,
# erkennt die Eingabeform (Vektor bzw. data + columns), gibt die Hinweise aus und baut die Ausgabe (Vector{Float64}
# bzw. RFrame mit Spalten <spalte> oder <spalte>.<ausgabe> und attrs(df)["filled"]).

"""
    series_trading_days(data, column; trading_days = ("auto", "filled", "all"))

Handelstage einer Kursspalte (R `series_trading_days`): `Vector{Bool}` je Zeile (`true` = Handelstag), dieselbe Maske
wie die Indikatoren für diese Spalte (Stufen und Hinweise wie bei `indicator_ma`), zum Weitergeben an Indikatoren auf
Vektoren (`trading =`). Für abgeleitete Reihen dieselbe Maske übergeben.

# Argumente
- `data`: Tabelle (RFrame) mit Datumsspalte `date`.
- `column`: Name einer Kursspalte.
- `trading_days`: `"auto"` (Standard), `"filled"` oder `"all"` wie bei `indicator_ma`.


# Beispiel
```julia
using SimLev, Dates
d = RFrame("date" => Date(2024, 1, 5) .+ Day.(0:9), "spx" => Float64[100, 100, 100, 101, 102, 103, 104, 105, 105, 105])
println(series_trading_days(d, "spx"))
```
"""
function series_trading_days(data, column; trading_days = ("auto", "filled", "all"))
    @nospecialize
    fn = "series_trading_days"
    chk_df(data, fn, "data")
    data = SimLev.as_rframe(data)
    column = String(chk_name1(column, fn, "column"))
    chk_cols(data, ["date", column], fn)
    DP._e5_numcols(data, [column], fn)
    trading_days = String(chk_choice(_choice_std(trading_days, _TD), fn, "trading_days", _TD))
    nr = nrow(data)
    nr == 0 && return Bool[]
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    data, _o = SimLev.DataPrep._sl_sort_rows(data, fn)
    _o === nothing || return SimLev.DataPrep._sl_zurueck(series_trading_days(data, column; trading_days = trading_days), _o)
    day = _tage(DP._e5_data_dates(data, fn, fn * ": data\$date"))
    xv = DP._as_numeric(data[column])
    mask, _, _ = _spalte_maske(fn, column, xv, data, day, trading_days)
    return Bool[v != 0 for v in mask]
end
