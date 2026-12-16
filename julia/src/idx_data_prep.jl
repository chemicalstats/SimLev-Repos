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

"`as.Date(names(x), optional = TRUE)` → Float64-Tage (NA bei Fehlschlag)."
function _names_as_dates_optional(nms)
    r = _as_date_chr(nms)
    r === nothing ? fill(NA, length(nms)) : r
end

_nrow(x::RFrame) = nrow(x)
_nrow(x) = (f = _as_frame(x); f isa RFrame ? nrow(f) : length(x))

_col(x::RFrame, k) = x[String(k)]
_col(x, k) = _as_frame(x)[String(k)]

"Benannter numerischer Vektor (`RVector` mit Namen, Paare oder Dict aus Zahlen)?"
_is_named_numeric(x) = false
_is_named_numeric(x::RVector) = x.names !== nothing && _is_numeric_col(x.values)
_is_named_numeric(x::AbstractVector{<:Pair}) = !isempty(x) && all(p -> _isnum(p.second) || p.second === missing, x)
_is_named_numeric(x::AbstractDict) = !(x isa RList) && !isempty(x) && all(v -> _isnum(v) || v === missing, values(x))
_is_named_numeric(x::Pair) = _isnum(x.second)

"(Namen, Werte) eines benannten numerischen Vektors."
_named_parts(x::RVector) = (copy(x.names), _as_numeric(x.values))
_named_parts(x::AbstractVector{<:Pair}) = (String[string(p.first) for p in x], _as_numeric([p.second for p in x]))
_named_parts(x::AbstractDict) = (String[string(k) for k in keys(x)], _as_numeric(collect(values(x))))
_named_parts(x::Pair) = ([string(x.first)], _as_numeric([x.second]))

# Zahlenangabe als Vector{Float64} für den Kern (nothing bleibt nothing; Skalar -> ein Wert)
_tr_vek(v) = v === nothing ? nothing : (a = _as_numeric(v); a isa AbstractVector ? Vector{Float64}(a) : [Float64(a)])
"""
    index_total_return(price; dividends = nothing, yield = nothing, withholding = 0,
                       dates = nothing, start = nothing)

Total-Return-Index aus Kursindex und Ausschüttungen.

r_t = (P_t + D_t (1 - w)) / P_{t-1} - 1 + y_t/100 · (1 - w) · Δt/365.25 mit Ausschüttung je Anteil D_t am
Ex-Tag, Quellensteuer w und alternativ laufend aufgezinster Dividendenrendite y_t (Prozent p. a.). Δ t ist der
Abstand zur Vorzeile in Kalendertagen.

# Argumente
- `price`: Kursreihe als numerischer Vektor (Niveaus); NA werden per LOCF gefüllt.
- `dividends`: Ausschüttung je Anteil in Währungseinheiten am Ex-Tag (numerischer Vektor gleicher Länge, 0
  oder NA an Tagen ohne Ausschüttung). Standard `nothing` = keine.
  Seit 1.6.4 ein Fehler bei anderer Länge.
- `yield`: Dividendenrendite in Prozent p. a. (2 = 2 %; Skalar oder Vektor gleicher Länge), anteilig je Zeile
  aufgezinst. Standard `nothing` = keine.
  Seit 1.6.4 endlich, Länge 1 oder wie price.
- `withholding`: Quellensteuer in Prozent (15 = 15 %), mindert `dividends` und `yield`. Standard 0.
- `dates`: Datumsvektor gleicher Länge für Δ t, aufsteigend sortiert wie `price` (sonst Fehler); Standard
  `nothing` = seit 1.7.0 eine Zeile je Handelstag Montag bis Freitag, 7/5 Kalendertage je Zeile, mit Hinweis (bis
  1.6.6 1 Tag; nur für `yield` von Bedeutung).
- `start`: Startwert des Index (Standard `nothing` = erster Kurs).

# Rückgabe
Numerischer Indexvektor gleicher Länge wie `price`.

# Details
Wandelt einen Kursindex (Preisindex ohne Ausschüttungen) in einen Total-Return-Index um (Ausschüttungen nach
Quellensteuer reinvestiert). Arbeitet auf Vektoren; das Ergebnis kann direkt als neue Kursspalte in den
Tabelle (RFrame) für `simulation()` geschrieben werden. Werden `dividends` und `yield` zugleich angegeben,
wirken beide.

# Total-Return-Index aus Kursindex und Ausschüttungen
`r_t = (P_t + D_t (1 - w)) / P_{t-1} - 1 + y_t/100 (1-w) Δt/365.25`.

# Beispiel
```julia
using SimLev
p = [100, 101, 99, 100, 102, 103]
div = [0, 0, 0, 2, 0, 0]             # 2 je Anteil am Ex-Tag (Zeile 4)
println(index_total_return(p; dividends = div, withholding = 15))
```
"""
function index_total_return(price; dividends = nothing, yield = nothing, yield_ = nothing, withholding = 0,
                            dates = nothing, start = nothing)
    yv = yield === nothing ? yield_ : yield
    fn = "index_total_return"
    # seit 1.6.4: Zahlenvektoren (kein Faktor), dividends gleich lang wie price, yield ein
    # Wert oder je Zeile und endlich, withholding 0 bis 100, start Zahl > 0
    chk_nofactor(price, fn, "price"); price = _e5_numvec(price, fn, "price")
    (price isa AbstractMatrix || price isa RFrame) && chk_stop("zahlen", fn, "price")
    np_ = price isa Union{AbstractVector,Tuple} ? length(price) : 1
    if dividends !== nothing
        chk_nofactor(dividends, fn, "dividends"); dividends = _e5_numvec(dividends, fn, "dividends")
        (dividends isa Union{AbstractVector,Tuple} ? length(dividends) : 1) == np_ ||
            chk_stop("laenge", fn, "dividends", chk_fmt(np_))
    end
    if yv !== nothing
        chk_nofactor(yv, fn, "yield"); yv = _e5_numvec(yv, fn, "yield")
        yy = _as_numeric(yv isa Union{AbstractVector,Tuple} ? yv : [yv])
        all(isfinite, yy) || chk_stop("e2.zahlen_endlich", fn, "yield")
        (length(yy) == 1 || length(yy) == np_) || chk_stop("laenge", fn, "yield", chk_fmt(np_))
    end
    withholding = chk_num1(withholding, fn, "withholding"; lo = 0, hi = 100)
    start = chk_num1(start, fn, "start"; lo = 0, lo_open = true, null_ok = true)
    dates === nothing || chk_nofactor(dates, fn, "dates")
    p = _as_numeric(price)
    n = length(p)
    any(isnan, p) && (p = SimLev.Backcast._fill_na(p, "locf"))
    # seit 1.6.5: Kurse endlich und > 0 (bis 1.6.4 still NaN)
    ib = findfirst(v -> !isnan(v) && (isinf(v) || v <= 0), p)
    ib === nothing || chk_stop("a.werte_positiv", fn, "price", ib)
    tage = nothing   # eigener Name: dd bleibt einmal zugewiesen (sonst Box in der Prüfschleife)
    if dates !== nothing
        dd = _days(_to_date(dates, "index_total_return: dates"))
        length(dd) != n && chk_stop("m.index_total_return", length(dd), n)
        (any(isnan, dd) || any(i -> dd[i+1] < dd[i], 1:length(dd)-1)) &&
            chk_stop("a.m_index_total_return")
        tage = Vector{Float64}(dd)
    end
    # seit 1.7.0 im Kern (sl_idx_total_return, core/slc_idx_idx.cpp): Dividenden ohne Angabe = 0, yield je Zeile,
    # Quellensteuer, Tagesabstand aus dates (sonst seit 1.7.0 eine Zeile = ein Handelstag Montag bis Freitag, 7/5 Tage,
    # mit Hinweis; bis 1.6.6 1 Tag); start nothing = erster Kurs
    (yv !== nothing && dates === nothing && n > 1) && message(SimLev.chk_msg("kal.itr_tage", "index_total_return"))
    return SimLev.SLib.idx_total_return(Vector{Float64}(p), _tr_vek(dividends), _tr_vek(yv), Float64(withholding),
                                        tage, start === nothing ? nothing : Float64(start))
end
