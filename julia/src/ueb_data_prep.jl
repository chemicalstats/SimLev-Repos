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
Hinweise einer Einheit einer Studie sammeln statt ausgeben (seit 1.6.6; R `.hinweise_sammeln`): `f()` läuft mit
umgeleiteten Meldungen; Ergebnis das von `f()` als NamedTuple mit dem Feld `hinweise` (Zeilen in der Reihenfolge des
Auftretens), `nothing` bleibt `nothing`. Mit `warnungen = true` (seit 1.7.0, Studien über `simulation()`) auch die
Warnungen der Einheit (`@warn`) im Feld `warnungen`.
"""
function _hinweise_sammeln(f; warnungen::Bool = false)
    io = IOBuffer()
    w = String[]
    r = warnungen ? SimLev.Bootstrap._collect_warnings(() -> SimLev.RParallel.with_message_stream(f, io), w) :
                    SimLev.RParallel.with_message_stream(f, io)
    t = String(take!(io))
    h = isempty(t) ? String[] : String.(split(chomp(t), "\n"))
    r isa NamedTuple || return r
    return warnungen ? merge(r, (hinweise = h, warnungen = w)) : merge(r, (hinweise = h,))
end

"""
Gesammelte Warnungen der Einheiten (seit 1.7.0; R `.warnungen_ausgeben`): jeder Text einmal in der Reihenfolge des
ersten Auftretens, bei mehr als einem Auftreten mit der Anzahl; Ergebnis die Tabelle für das Attribut `warnings`
(Spalten `warning`, `count`) oder `nothing` ohne Warnung.
"""
function _warnungen_ausgeben(ws)
    reihe = String[]
    zahl = Dict{String,Int}()
    for w in ws
        w === nothing && continue
        for t in w
            haskey(zahl, t) || push!(reihe, t)
            zahl[t] = get(zahl, t, 0) + 1
        end
    end
    isempty(reihe) && return nothing
    for t in reihe
        @warn zahl[t] > 1 ? SimLev.chk_msg("bs.mehrfach", t, zahl[t]) : t
    end
    return SimLev.RFrame("warning" => reihe, "count" => Int[zahl[t] for t in reihe])
end
