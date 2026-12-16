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

"Zahlenspalten (kein Faktor, kein Text, kein Datum); nur NA gilt als Zahlenspalte (R `.e5_numcols`)."
function _e5_numcols(@nospecialize(data), cols, fn)
    for col in cols
        v = data[col]
        v isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", fn, col)
        k, a = SimLev._column(v)
        (k == :numeric || (!(k in (:character, :date, :posixct, :factor)) &&
                           all(z -> z === missing || z === nothing || (z isa AbstractFloat && isnan(z)), a))) ||
            chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    end
    return data
end

"""Tabelle mit Datumsspalte: `RFrame`, Spalte `date` vorhanden und kein Faktor, mindestens eine Zeile, Datum ohne NA
und aufsteigend; Ergebnis das Datum (R `.e5_data_dates`)."""
function _e5_data_dates(@nospecialize(data), fn, what)
    chk_df(data, fn, "data")
    chk_cols(data, ["date"], fn)
    chk_col_nofactor(data, "date", fn)
    nrow(data) < 1 && chk_stop("zeilen_keine", fn, "data")
    d = _to_date(data["date"], what)
    _e5_dates_sorted(d) || chk_stop("e3.datum", fn)
    return d
end

"""Datum ohne NA und aufsteigend (seit 1.6.6 eigene Funktion: Julia übersetzt sie für den Elementtyp des Datums; bis
dahin lief die Prüfung im Rumpf ohne festen Typ, rund 0,3–0,4 µs je Zeile)."""
function _e5_dates_sorted(d::AbstractVector)
    prev = typemin(Int64)
    for v in d
        v === missing && return false
        x = Int64(Dates.value(v))
        x < prev && return false
        prev = x
    end
    return true
end

"Rückblicke in Monaten: ganze Zahlen 1 bis 1200 (R `.e5_lookbacks`)."
function _e5_lookbacks(@nospecialize(lookbacks), fn)
    chk_nofactor(lookbacks, fn, "lookbacks")
    chk_intvec(lookbacks, fn, "lookbacks"; lo = 1)
    chk_max(lookbacks, 1200, fn, "lookbacks")
    return lookbacks
end

"Rolle einer Spalte: \"kurs\", \"stufe\", \"ereignis\" oder `nothing` (keine Angabe; R `.sl_rolle`)."
function _rolle(data, col)
    r = _rollen(data)
    i = findfirst(==(String(col)), r.names)
    return i === nothing ? nothing : r.values[i]
end
