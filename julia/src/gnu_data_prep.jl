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

"""Auswahl wie R `match.arg` (`nothing` oder der ganze Auswahlvektor = erste Wahl, eindeutige Präfixe werden ergänzt;
Länge 1 wie Einzelwert); alles andere mit der Meldung `auswahl` (R `.e5_choice`, gleiche Regel wie
`Withdrawal._e3_match_arg`)."""
function _e5_match_arg(@nospecialize(x), choices, fn, arg)
    ch = String[String(c) for c in choices]
    x === nothing && return ch[1]
    chk_nofactor(x, fn, arg)
    if x isa Union{AbstractVector,Tuple} && length(x) == length(ch) && all(v -> v isa AbstractString, x) &&
       String[String(v) for v in x] == ch
        return ch[1]
    end
    x = chk_scalar(x)
    if x isa AbstractString
        v = String(x)
        i = findfirst(==(v), ch)
        if i === nothing && !isempty(v)
            hits = findall(c -> startswith(c, v), ch)
            length(hits) == 1 && (i = hits[1])
        end
        i === nothing || return ch[i]
    end
    chk_stop("auswahl", fn, arg, join(("\"$c\"" for c in ch), ", "))
end

"""
Zahlenvektor wie `chk_numvec`; ein Vektor nur aus `missing`/NaN (ohne Text-Elementtyp) gilt wie in R (`c(NA, NA)`) als
Zahlenvektor mit NA (R `.e5_numvec`). Ergebnis: `x` bzw. bei nur `missing` ein Vektor aus NA.
"""
function _e5_numvec(@nospecialize(x), fn, arg)
    if x isa AbstractVector && !isempty(x)
        T = nonmissingtype(eltype(x))
        if (T === Union{} || T === Any) && all(z -> z === missing || (z isa AbstractFloat && isnan(z)), x) &&
           !all(z -> z isa AbstractFloat, x)
            return fill(NA, length(x))
        end
    end
    chk_numvec(x, fn, arg)
    return x
end

"""Tabelle nach Datum ordnen (R `.sl_sort_rows`; seit 1.7.0 eine Regel für alle Funktionen mit Tabelle und Spalte
`date`, wie `simulation()`): ist das Datum lesbar, ohne NA und nicht aufsteigend, werden die Zeilen stabil aufsteigend
sortiert (Hinweis bs.sortiert; Attribut `filled` mit den Zeilen); sonst bleibt `data` unverändert, und die Prüfungen
danach melden wie bisher. Ergebnis (Tabelle, Ordnung oder `nothing`)."""
function _sl_sort_rows(@nospecialize(data), fn)
    (data isa RFrame && nrow(data) >= 2 && "date" in Base.names(data)) || return (data, nothing)
    d = try   # Kategorie, Zahl oder nicht lesbarer Text: unverändert (die Prüfung danach meldet)
        _days(_to_date(data["date"], "date"))
    catch
        return (data, nothing)
    end
    (any(isnan, d) || !any(i -> d[i+1] < d[i], 1:(length(d)-1))) && return (data, nothing)
    message(SimLev.chk_msg("bs.sortiert", fn))
    o = sortperm(d, alg = Base.Sort.DEFAULT_STABLE)
    return (_sl_zeilen(data, o), o)
end

"Zeilen einer Tabelle in der Folge `i` (Attribute bleiben, `filled` mit den Zeilen)."
function _sl_zeilen(x::RFrame, i)
    f = get(attrs(x), "filled", nothing)
    y = rows(x, i)
    (f isa RFrame && nrow(f) == length(i)) && (attrs(y)["filled"] = rows(f, i))
    return y
end

"""Ergebnis je Zeile zurück in die Zeilenfolge der Eingabe (R `.sl_zurueck`; `o` aus `_sl_sort_rows`, `nothing` =
nicht sortiert): Vektor, Matrix, Tabelle oder NamedTuple/RList/Dict solcher Teile (z. B. buy/sell) der Länge `length(o)`."""
_sl_zurueck(@nospecialize(x), ::Nothing) = x
function _sl_zurueck(@nospecialize(x), o::AbstractVector{<:Integer})
    n = length(o)
    inv = Vector{Int}(undef, n)
    inv[o] = 1:n
    x isa RFrame && return nrow(x) == n ? _sl_zeilen(x, inv) : x
    if x isa SimLev.NamedMat
        size(x, 1) == n || return x
        return SimLev.NamedMat(x.data[inv, :]; rownames = x.rownames === nothing ? nothing : x.rownames[inv],
                               colnames = x.colnames)
    end
    x isa AbstractMatrix && return size(x, 1) == n ? x[inv, :] : x
    if x isa SimLev.RVector   # Attribute je Zeile (z. B. duration und convexity von index_bond) mit den Zeilen
        length(x) == n || return x
        at = Dict{String,Any}(k => (v isa AbstractVector && length(v) == n ? v[inv] : v) for (k, v) in x.attrs)
        return SimLev.RVector(x.values[inv], x.names === nothing ? nothing : x.names[inv], at)
    end
    x isa AbstractVector && return length(x) == n ? x[inv] : x
    x isa NamedTuple && return map(v -> v === nothing ? v : _sl_zurueck(v, o), x)
    if x isa RList || x isa AbstractDict
        for k in collect(keys(x))
            x[k] === nothing || (x[k] = _sl_zurueck(x[k], o))
        end
        return x
    end
    return x
end

_stable_order(x) = sortperm(x; alg = Base.Sort.DEFAULT_STABLE)
