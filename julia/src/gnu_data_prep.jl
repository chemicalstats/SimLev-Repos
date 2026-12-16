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
`_e3_match_arg`)."""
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

"R-`message()`: Text mit Zeilenumbruch auf `stderr`."
message(text) = (io = SimLev.RParallel.r_stderr(); println(io, text); flush(io); nothing)

_date_of(z::Real) = Date(Dates.UTD(_UTD0 + Int64(floor(z))))

"Datumswerte → Float64-Tage seit 1970-01-01 (NA = `SimLev.NA`)."
_days(x::Nothing) = Float64[]
_days(x::Date) = [_day_of(x)]
_days(x::DateTime) = [_day_of(x)]
_days(x::Missing) = [NA]
_days(x::Real) = [Float64(x)]
_days(x::RVector) = _days(x.values)
function _days(x::AbstractVector)
    all(v -> v === missing || v === nothing || v isa Union{Date,DateTime,Real}, x) || return _days(_to_date(x))
    out = Vector{Float64}(undef, length(x))
    for (i, v) in enumerate(x)
        out[i] = v === missing || v === nothing ? NA : v isa Union{Date,DateTime} ? _day_of(v) :
                 Float64(v)
    end
    out
end
_days(x) = _days(_to_date(x))

"Float64-Tage → Datumsvektor (NA/NaN → `missing`; Bruchteile abgerundet)."
function _as_dates(d)
    dv = d isa AbstractVector ? d : [d]
    if any(v -> v === missing || (v isa AbstractFloat && isnan(v)), dv)
        return Union{Missing,Date}[v === missing || isnan(v) ? missing : _date_of(v) for v in dv]
    end
    return Date[_date_of(v) for v in dv]
end

"`as.Date(s, format = \"%Y-%m-%d\")` (bzw. `/`) für einen Text; NA = `SimLev.NA` (core/slc_gka_rbase_date.cpp)."
function _strptime_ymd(s, sep::Char = '-')
    (s === nothing || s === missing) && return NA
    z = SimLev._rb_strptime_ymd(s, sep)
    return z === nothing ? NA : Float64(z)
end

_trimws(s) = s === nothing ? nothing : String(strip(s, [' ', '\t', '\r', '\n']))

# seit 1.6.4 ohne Eingabewert
function _todate_numeric_error(what, x1)
    error(chk_msg("a.m_to_date", what))
end

"""
    _to_date(x, what = "date"; strict = true)

Datumsangaben in Date umwandeln (R: `.to_date`): `Date`/`DateTime`
(Kalendertag), Text nur "JJJJ-MM-TT" und "JJJJ/MM/TT" mit vierstelliger
Jahreszahl; numerische Werte und (seit 1.6.4) Faktoren werden abgelehnt. Mit `strict = true` Fehler für
nicht lesbare Werte, sonst NA. Seit 1.7.0 Fehler für Tage vor dem 01.01.0001 (auch mit `strict = false`; Meldung wie
bei Einzeldaten, `chk_tage_ab1`). Liefert immer einen Vektor (`Vector{Date}`,
mit NA `Vector{Union{Missing,Date}}`).
"""
_to_date(x, what = "date"; strict::Bool = true) = chk_tage_ab1(_to_date_tage(x, what; strict = strict), what)

"`_to_date` ohne die Grenze 01.01.0001."
function _to_date_tage(x, what; strict::Bool)
    x === nothing && return Date[]
    x isa SimLev.RFmt.RFactor && chk_stop("e5.datum_faktor", what)   # seit 1.6.4 (bis 1.6.3 als Text)
    x isa RVector && (x = x.values)
    x isa Union{Date,DateTime,AbstractString,Real,Missing} && (x = [x])
    x isa Tuple && (x = collect(x))
    x isa AbstractVector || chk_stop("a.m_to_date_2", what, typeof(x))
    T = nonmissingtype(eltype(x))
    if T <: Date
        return any(ismissing, x) ? Union{Missing,Date}[v for v in x] : Date[v for v in x]
    elseif T <: DateTime || T <: Union{Date,DateTime}
        return any(ismissing, x) ? Union{Missing,Date}[v === missing ? missing : Date(v) for v in x] :
               Date[Date(v) for v in x]
    end
    vals = [v for v in x if !_isna(v)]
    if !isempty(vals) && all(v -> v isa Union{Date,DateTime}, vals)
        return _as_dates([v === missing || v === nothing ? NA : _day_of(v) for v in x])
    end
    if (T <: Real && !(T <: Bool) && T !== Union{}) || (!isempty(vals) && all(_isnum, vals))
        # seit 1.6.5: nur NA ergibt NA wie in R und Python
        (!isempty(x) && isempty(vals)) && return _as_dates(fill(NA, length(x)))
        _todate_numeric_error(what, isempty(x) ? missing : (x[1] === nothing ? missing : x[1]))
    end
    s = Union{Nothing,String}[_isna(v) || v isa Bool ? (v isa Bool ? (v ? "TRUE" : "FALSE") : nothing) : string(v) for v in x]
    s = [v === nothing ? nothing : _trimws(v) for v in s]
    s = [v !== nothing && v == "" ? nothing : v for v in s]
    d = Float64[_strptime_ymd(v, '-') for v in s]
    for i in eachindex(s)
        if s[i] !== nothing && isnan(d[i])
            d[i] = _strptime_ymd(s[i], '/')
        end
    end
    bad = [i for i in eachindex(s) if s[i] !== nothing && (isnan(d[i]) || !occursin(_RX4, s[i]))]
    if !isempty(bad) && strict
        chk_stop("e.datum_format", what, length(bad), bad[1])   # seit 1.6.5 sprachneutral
    end
    d[bad] .= NA
    return _as_dates(d)
end

_day_of(d::Date) = Float64(Dates.value(d) - _UTD0)
_day_of(d::DateTime) = _day_of(Date(d))

"Wie `_sl_sort_rows`, nur die Tabelle (R `.sl_sort_date`)."
_sl_sort_date(@nospecialize(data), fn) = _sl_sort_rows(data, fn)[1]

# ── Kalender (proleptisch gregorianisch, beliebige Jahre) ───────────────────

const _UTD0 = 719163   # Dates.value(Date(1970, 1, 1))

# seit 1.6.5: vierstellige Jahreszahl vorn, nach dem Tag nur das Ende oder eine Uhrzeit
const _RX4 = r"^[0-9]{4}[-/][0-9]{1,2}[-/][0-9]{1,2}([ T][0-9]{1,2}:[0-9]{2}.*)?$"s
