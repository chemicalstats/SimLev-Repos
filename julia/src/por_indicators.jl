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
Gemeinsame Handelstage mehrerer Spalten aus dem Kern (seit 1.7.0; R `.ind_mask_gemeinsam`): `X` Werte je Spalte oder
`nothing` (nur Modus "filled"/"all" ohne Regel), `filled` je Spalte (`nothing` = ohne filled); Modus "filled": eine
Spalte ohne filled zählt überall. Ergebnis `Vector{Bool}` (n).
"""
function _mask_gemeinsam(n::Integer, X, filled::AbstractVector, day, mode::Integer, regel::Integer = 0)
    k = length(filled)
    Xm = X === nothing ? C_NULL : Float64[X[j][i] for i in 1:n, j in 1:k]
    F = zeros(Cint, n, k)
    hat = zeros(Cint, k)
    for (j, f) in enumerate(filled)
        f === nothing && continue
        hat[j] = 1
        for i in 1:n
            F[i, j] = f[i] ? 1 : 0
        end
    end
    dp = day === nothing ? C_NULL : Vector{Float64}(day)
    mask = Vector{Cint}(undef, n)
    GC.@preserve Xm F hat dp mask begin
        # Längen hinter dem Feld (C_NULL: 0), geprüft im Kern
        CAbi.check(SimLev.SLib.simlev_c_gka_mask_gemeinsam(
                         Xm, Int64(Xm isa Ptr ? 0 : length(Xm)), n, k, F, Int64(length(F)), hat, Int64(length(hat)),
                         dp, Int64(dp isa Ptr ? 0 : length(dp)), Cint(mode), Cint(regel), mask))
    end
    return Bool[v != 0 for v in mask]
end
