# DataPrep – Gegenstück zu r/R/kon_data_prep.R und python/simlev/_kon_data_prep.py
#
#   series_align        Quellen nach Datum zusammenführen, Kalender, Füllung
#   series_check        Prüfbericht (Lücken, Ausreißer, Spikes, Splits, stehende Kurse)
#   series_align_macro         Makroreihen mit Veröffentlichungsverzug auf den Tageskalender
#   series_convert_currency    Währungsumrechnung
#   index_total_return  Kurs- zu Total-Return-Index
#   series_deflate             reale Werte über einen Preisindex
#   series_splice       Ketten aus mehreren Reihen
#   strategy_from_weights, portfolio_template
#
# Datumswerte: R-`Date`-Vektoren entsprechen `Vector{Date}` (mit NA:
# `Vector{Union{Missing,Date}}`). Intern wird mit Tagen seit 1970-01-01 als
# Float64 gerechnet (`_days`, NA = `SimLev.NA`); `_as_dates` wandelt zurück.

"""
Einheit einer Studie über `simulation()` mit gesammelten Hinweisen und Warnungen (seit 1.7.0; R `.lauf_sammeln`):
NamedTuple `(v = f(), hinweise, warnungen)`.
"""
_lauf_sammeln(f) = _hinweise_sammeln(() -> (v = f(),); warnungen = true)

"""
Hinweise und Warnungen der Einheiten nach der Studie ausgeben (seit 1.7.0; R `.laeufe_ausgeben`); Ergebnis die Tabelle
für das Attribut `warnings` (Spalten `warning`, `count`) oder `nothing`.
"""
function _laeufe_ausgeben(out)
    _hinweise_ausgeben(Any[o.hinweise for o in out])
    return _warnungen_ausgeben(Any[o.warnungen for o in out])
end

"""
Gesammelte Hinweise der Einheiten ausgeben (R `.hinweise_ausgeben`): jeder Text einmal in der Reihenfolge des ersten
Auftretens, bei mehr als einem Auftreten mit der Anzahl.
"""
function _hinweise_ausgeben(hs)
    reihe = String[]
    zahl = Dict{String,Int}()
    for h in hs
        h === nothing && continue
        for t in h
            haskey(zahl, t) || push!(reihe, t)
            zahl[t] = get(zahl, t, 0) + 1
        end
    end
    for t in reihe
        message(zahl[t] > 1 ? SimLev.chk_msg("bs.mehrfach", t, zahl[t]) : t)
    end
    return nothing
end
