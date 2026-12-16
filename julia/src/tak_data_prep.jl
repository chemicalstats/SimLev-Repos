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

"Tage (Float64, NaN = NA) ohne NA und aufsteigend (R `!anyNA(d) && !is.unsorted(d)`)."
_e5_sorted(d) = !(any(isnan, d) || any(i -> d[i] < d[i-1], 2:length(d)))

"Wie `_sl_sort_rows`, nur die Tabelle (R `.sl_sort_date`)."
_sl_sort_date(@nospecialize(data), fn) = _sl_sort_rows(data, fn)[1]

"""Benannte Gewichte (`NamedTuple`, `Dict`, Paar-Vektor, `RVector` mit Namen): Namen nicht leer, Werte endliche
Zahlen ≥ 0 (kein `Bool`); `nothing`, wenn nicht."""
function _e5_weights_items(@nospecialize(w))
    w isa SimLev.RFmt.RFactor && return nothing
    items = w isa RVector ? (w.names === nothing ? nothing : collect(zip(w.names, w.values))) :
            w isa Union{AbstractDict,NamedTuple} ? [(string(k), v) for (k, v) in pairs(w)] :
            w isa Pair ? [(string(w.first), w.second)] :
            (w isa AbstractVector && !isempty(w) && all(p -> p isa Pair, w)) ? [(string(p.first), p.second) for p in w] :
            nothing
    (items === nothing || isempty(items)) && return nothing
    for (k, v) in items
        (k isa AbstractString && !isempty(k)) || return nothing
        (v isa Real && !(v isa Bool) && isfinite(Float64(v)) && Float64(v) >= 0) || return nothing
    end
    return items
end

"Gewichte: benannter Vektor endlicher Zahlen ≥ 0, Namen nicht doppelt (R `.e5_weights`)."
function _e5_weights(@nospecialize(w), fn, arg)
    chk_nofactor(w, fn, arg)
    items = _e5_weights_items(w)
    items === nothing && chk_stop("e5.gewichte", fn, arg)
    nm = [k for (k, _) in items]
    length(unique(nm)) == length(nm) || chk_stop("e2.doppelt", fn, arg)
    return w
end
