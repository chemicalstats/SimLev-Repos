# Bonds – Gegenstück zu r/R/idx_bonds.R und python/simlev/_idx_bonds.py
#
#   index_bond  Total-Return-Index einer Anleihe konstanter Laufzeit
#                           aus einer Renditereihe (Swinkels 2019)
#   index_money_market      Geldmarkt-Index aus einem Tageszins (Act/360)
#   index_currency_hedged   währungsgesicherte Reihe (gedeckte Zinsparität)
#
# Alle Zinsen in Prozent p. a.; Eingaben als Spaltenname, Vektor, Skalar oder
# RFrame(date, value) (Stufenfunktion).
module Bonds

import ..SimLev
using ..SimLev: RFrame, RVector, nrow, attrs
using Dates

export index_bond, index_money_market, index_currency_hedged

const DP = SimLev.DataPrep
const BC = SimLev.Backcast
using ..SimLev: chk_cols, chk_df, chk_len, chk_msg, chk_name1, chk_num1, chk_numvec, chk_scalar, chk_stop

"data nur als RFrame mit Spalte date (seit 1.6.4; R: .idx_data)."
function _idx_data(data, fn)
    @nospecialize
    chk_df(data, fn, "data")
    chk_cols(data, ["date"], fn)
    data["date"] isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", fn, "date")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    nrow(data) == 0 && chk_stop("zeilen_keine", fn, "data")   # seit 1.6.4 Fehler (bis 1.6.3 R 100)
    # seit 1.6.5: Datum aufsteigend und ohne NA (bis 1.6.4 gingen negative Tageszahlen still ein)
    d = DP._days(DP._to_date(DP._col(DP._as_frame(data), "date"), "data\$date"))
    (any(isnan, d) || any(k -> d[k+1] < d[k], 1:length(d)-1)) && chk_stop("e3.datum", fn)
    return data
end

"""Stufentabelle (RFrame(date, Wert) oder benannter Vektor mit Datumsnamen), die erst nach dem ersten Datentag
beginnt: mit `vorher = false` (so rufen alle Funktionen) ein Hinweis, mit `vorher = true` eine Warnung
(R `.step_start_warn`); wie die Zeilen davor gerechnet werden, entscheidet der Aufrufer (mit `vorher = false`
ohne Rückwärtsfüllen). Ungültige Tabellen meldet
danach `_resolve_series` wie bisher."""
function _step_start_warn(x, data, fn, arg; vorher::Bool = true)
    @nospecialize
    first_ = try
        xf = DP._as_frame(x)
        if xf isa RFrame
            if SimLev.ncol(xf) >= 2
                nm = SimLev.names(xf)
                fd = DP._days(DP._to_date(xf["date" in nm ? "date" : nm[1]], "x"))
                (!isempty(fd) && !any(isnan, fd)) ? minimum(fd) : nothing
            else
                nothing
            end
        elseif DP._is_named_numeric(x)
            nd = Float64.(DP._names_as_dates_optional(DP._named_parts(x)[1]))
            (!isempty(nd) && !any(isnan, nd)) ? minimum(nd) : nothing
        else
            nothing
        end
    catch
        nothing
    end
    first_ === nothing && return nothing
    d = try
        DP._days(DP._to_date(DP._col(DP._as_frame(data), "date"), "x"))
    catch
        return nothing
    end
    (isempty(d) || all(isnan, d)) && return nothing
    d0 = minimum(v for v in d if !isnan(v))
    if first_ > d0
        # seit 1.7.0 mit vorher = false Hinweis (kein Rückwärtsfüllen, Ergebnis davor NA) statt Warnung
        if vorher
            @warn chk_msg("a.stufe_spaet", fn, arg, SimLev.fmt_date(Int(first_)), SimLev.fmt_date(Int(d0)))
        else
            DP.message(chk_msg("kal.stufe_vor", fn, arg, SimLev.fmt_date(Int(first_)), SimLev.fmt_date(Int(d0))))
        end
    end
    return nothing
end

"""
Seit 1.7.0 (Lückenregel): Indexreihe erst ab der ersten Zeile `k0` (`nothing` = keine) mit allen Angaben (davor NaN,
Startwert in k0); `rechne(z)` rechnet auf den Zeilen z (R `.idx_ab`).
"""
function _idx_ab(n, k0, rechne)
    k0 === nothing && return fill(NaN, n)
    k0 == 1 && return rechne(1:n)
    return vcat(fill(NaN, k0 - 1), rechne(k0:n))
end

"Spalte numerisch (eine Spalte nur aus NA zählt als Zahlenspalte)."
function _idx_numcol(data, col, fn)
    data[col] isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", fn, col)
    all(ismissing, data[col]) && return nothing   # nur NA: Zahlenspalte
    kind, arr = SimLev._column(data[col])
    (kind == :numeric || (kind == :logical && all(ismissing, arr))) || chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    return nothing
end

"""Zinsangabe (R: .idx_rate): Spaltenname einer numerischen Spalte oder einzelne endliche Zahl; die übrigen Formen
prüft _resolve_series. nothing (R NULL) fehlt; ein Wahrheitswert ist wie in R nicht interpretierbar."""
function _idx_rate(x, data, fn, arg)
    @nospecialize
    x === nothing && chk_stop("fehlt", fn, arg)
    x isa RFrame && for k in SimLev.names(x); SimLev.chk_col_nofactor(x, k, fn); end   # R .no_factor_df
    SimLev.chk_nofactor(x, fn, arg)
    x1 = chk_scalar(x)
    if x1 isa AbstractString
        chk_name1(x1, fn, arg)
        x1 in SimLev.names(data) && _idx_numcol(data, String(x1), fn)
    elseif x1 isa Bool
        chk_stop("m.resolve_series", arg, SimLev.nrow(data))
    elseif x1 isa Real || x1 === missing
        chk_num1(x1, fn, arg)
    end
    return nothing
end

"""
    index_bond(data, yield; maturity = 10, coupon_frequency = 1,
                           method = "exact", start = 100)

Anleihe-Index aus Renditen (konstante Laufzeit).

Bildet einen Total-Return-Index einer Staatsanleihe mit konstanter Restlaufzeit aus einer Renditereihe. An
jedem Tag wird eine neue Par-Anleihe (Kupon = Rendite des Vortags) gekauft und am Folgetag zur neuen Rendite
bewertet: r_t = P(y_t; c = y_{t-1}, M) - 1 + (1 + y_{t-1}/m)^(m Δt) - 1 mit m = coupon_frequency und Δt =
Kalendertage seit der Vorzeile / 365.25 (seit 1.7.0 Kupon geometrisch: bei unveränderter Rendite wächst der Index
mit der effektiven Rendite der Anleihe, unabhängig von der Zeilendichte; bis 1.6.6 linear y_{t-1} Δt). Mit
`method = "duration"` wird die Kursänderung über modifizierte Duration und Konvexität angenähert, -D Δy +
(1/2) C Δy^2 (wie bei Swinkels 2019) mit D und C zur Rendite des Vortags. Eine nicht ganzzahlige
Kuponzahl n = M m geht unverändert als Exponent in Kurs, Duration und Konvexität ein (ohne Restperiode und
Stückzins). Roll-down-Effekte entlang der Zinskurve und Kosten sind nicht
enthalten. Das Ergebnis kann als Kursspalte (Niveau) in `simulation()` oder `bootstrap_config()` verwendet
werden.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Date oder umwandelbar, eine Zeile je Tag des gewünschten Index).
- `yield`: Rendite in Prozent p. a. (2.5 = 2,5 Prozent): Spaltenname, Vektor der Länge `nrow(data)`, Skalar,
  `data.frame(date, value)` (z. B. Monatswerte, Stufenfunktion ab Datum) oder benannter Vektor mit
  Datumsnamen. Je Kuponperiode muss die Rendite größer als -100 Prozent sein (`yield / coupon_frequency > -100`; seit
  1.6.4 geprüft).
- `maturity`: Konstante Restlaufzeit in Jahren (Standard 10).
- `coupon_frequency`: Kupons je Jahr (Standard 1 = jährlich wie Bundesanleihen; 2 = halbjährlich wie
  US-Treasuries).
- `method`: `"exact"` (Standard, Neubewertung) oder `"duration"` (Duration-/Konvexitätsnäherung).
- `start`: Startwert des Index in der ersten Zeile (Standard 100; > 0). Seit 1.6.4 geprüft: `data` nur als
  `RFrame` mit Spalte `date` (mindestens eine Datenzeile; seit 1.6.4 ist 0 Zeilen ein Fehler), Zahlen endlich (Laufzeit, Kupons, Basis > 0), eine Spalte
  als Zinsangabe numerisch, `nothing` als Zins fehlt.

# Rückgabe
Numerischer Indexvektor (Niveau, Länge `nrow(data)`) mit Attribut `duration` (modifizierte Duration der
Par-Anleihe zur Rendite des jeweiligen Tages, in Jahren) und seit 1.6.5 `convexity` (Konvexität der Par-Anleihe
zur Rendite des jeweiligen Tages, in Jahren², geschlossen wie beim Verfahren `"duration"`; `attrs(b)["convexity"]`).
Duration (und beim Verfahren `"duration"` die Konvexität) seit 1.6.4 geschlossen gerechnet, auf alle Stellen genau;
bis 1.6.3 über zentrale Differenzen (relativer Fehler bis etwa 2e-6 bei 30 Jahren). Seit 1.6.5 muss `date`
aufsteigend und ohne NA sein; der Kurs der Anleihe wird über `log1p` ohne Auslöschung bei sehr kleinen Renditen
gerechnet (Änderung in den letzten Stellen); eine Stufentabelle als `yield`, die erst nach dem ersten Datentag
beginnt, ergibt einen Hinweis; davor ist der Index NA, er beginnt an der ersten Zeile mit Wert.

# Literatur
Swinkels, L. (2019), Treasury Bond Return Data Starting in 1962, Data 4(3), 91.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 400
d = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:n-1))
d["y10"] = 2 .+ cumsum(0.03 .* randn(rng, n))
b = index_bond(d, "y10"; maturity = 10, coupon_frequency = 1)
println(b[end])
```
"""
function index_bond(data, yield; maturity = 10, coupon_frequency = 1,
                                method = ("exact", "duration"), start = 100)
    fn = "index_bond"
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    data, _o = SimLev.DataPrep._sl_sort_rows(data, fn)
    _o === nothing || return SimLev.DataPrep._sl_zurueck(index_bond(data, yield; maturity = maturity, coupon_frequency = coupon_frequency, method = method, start = start), _o)
    _idx_data(data, fn)
    _idx_rate(yield, data, fn, "yield")
    maturity = chk_num1(maturity, fn, "maturity"; lo = 0, lo_open = true)
    coupon_frequency = chk_num1(coupon_frequency, fn, "coupon_frequency"; lo = 0, lo_open = true)
    start = chk_num1(start, fn, "start"; lo = 0, lo_open = true)
    method = DP._match_arg(chk_scalar(method), ("exact", "duration"); fn = "index_bond", arg = "method")
    data = DP._as_frame(data)
    # seit 1.7.0 Lückenregel: Rendite vor ihrem ersten Datum bzw. Wert NA (bis 1.6.6 der erste Wert, mit Warnung), in
    # Lücken der Vorwert (Spalte und Tabelle gleich); Index ab der ersten Zeile mit Rendite
    _step_start_warn(yield, data, fn, "yield"; vorher = false)
    y = Vector{Float64}(BC._resolve_series(yield, data, "yield"; vorher = false))
    d = Vector{Float64}(DP._days(DP._to_date(DP._col(data, "date"), "data\$date")))
    n = length(y)
    dur = fill(NaN, n); cvx = fill(NaN, n)
    # seit 1.7.0 im Kern (sl_idx_bond, core/slc_idx_idx.cpp): Kurs, Kupon, Index, Duration und Konvexität je Tag
    out = _idx_ab(n, findfirst(!isnan, y), z -> begin
        o, du, cv, bad = SimLev.SLib.idx_bond(y[z], d[z], Float64(maturity), Float64(coupon_frequency), method == "exact",
                                              Float64(start))
        # seit 1.6.4: Renditen von -100 % je Kuponperiode oder weniger ablehnen (wie R und Python)
        bad > 0 && chk_stop("ut1.rendite", fn)
        dur[z] = du; cvx[z] = cv
        o
    end)
    return RVector(out; attrs = Dict{String,Any}("duration" => dur, "convexity" => cvx))
end

"""
    index_money_market(data, rate; spread = 0, basis = 360, start = 100)

Geldmarkt-Index aus einem Tageszins: `I_t = I_{t-1} (1 + (i_{t-1} - s)/100 Δt/B)`.

Bildet einen Geldmarkt- bzw. Tagesgeld-Index (Niveau) aus einem Zinssatz, z. B. ESTR oder EFFR, als Kursspalte
für `simulation()`: I_t = I_{t-1} · (1 + (i_{t-1} - s)/100 · Δt/B) mit Zins i des Vortags, Abschlag s (z. B.
Fondskosten), Kalendertagen Δt seit der Vorzeile und Tagesbasis B (Act/360).

Seit 1.6.5 muss `date` aufsteigend und ohne NA sein (sonst Fehler); eine Stufentabelle als `rate`, die erst nach
dem ersten Datentag beginnt, ergibt einen Hinweis; davor ist der Index NA, er beginnt an der ersten Zeile mit Wert.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (eine Zeile je Indextag).
- `rate`: Zins in Prozent p. a. (3 = 3 Prozent): Spaltenname, Vektor der Länge `nrow(data)`, Skalar,
  `data.frame(date, value)` (Stufenfunktion ab Datum) oder benannter Vektor mit Datumsnamen.
- `spread`: Abschlag in Prozent p. a. (Standard 0), auf derselben Tagesbasis wie der Zins.
- `basis`: Tagesbasis (Standard 360; üblich 360 oder 365).
- `start`: Startwert des Index in der ersten Zeile (Standard 100; > 0). Seit 1.6.4 geprüft: `data` nur als
  `RFrame` mit Spalte `date` (mindestens eine Datenzeile; seit 1.6.4 ist 0 Zeilen ein Fehler), Zahlen endlich (Laufzeit, Kupons, Basis > 0), eine Spalte
  als Zinsangabe numerisch, `nothing` als Zins fehlt.

# Rückgabe
Numerischer Indexvektor (Niveau, Länge `nrow(data)`).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 730
d = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:n-1))
d["estr"] = fill(3.0, n)
mm = index_money_market(d, "estr"; spread = 0.1)
println(mm[end])
```
"""
function index_money_market(data, rate; spread = 0, basis = 360, start = 100)
    fn = "index_money_market"
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    data, _o = SimLev.DataPrep._sl_sort_rows(data, fn)
    _o === nothing || return SimLev.DataPrep._sl_zurueck(index_money_market(data, rate; spread = spread, basis = basis, start = start), _o)
    _idx_data(data, fn)
    _idx_rate(rate, data, fn, "rate")
    spread = chk_num1(spread, fn, "spread")
    basis = chk_num1(basis, fn, "basis"; lo = 0, lo_open = true)
    start = chk_num1(start, fn, "start"; lo = 0, lo_open = true)
    data = DP._as_frame(data)
    # seit 1.7.0 Lückenregel: Zins vor seinem ersten Datum bzw. Wert NA (bis 1.6.6 der erste Wert, mit Warnung); Index
    # ab der ersten Zeile mit Zins (davor NA)
    _step_start_warn(rate, data, fn, "rate"; vorher = false)
    i = Vector{Float64}(BC._resolve_series(rate, data, "rate"; vorher = false))
    d = Vector{Float64}(DP._days(DP._to_date(DP._col(data, "date"), "data\$date")))
    # seit 1.6.5: Zinsreihe ohne Lücken, Tagesfaktor > 0
    raw = (rate isa AbstractString && rate in SimLev.names(data)) ?
          [SimLev._isna(v) ? NaN : Float64(v) for v in DP._col(data, rate)] : i
    k0 = findfirst(!isnan, i)
    k = findfirst(t -> isnan(raw[t]) && t >= (k0 === nothing ? 1 : k0), 1:length(raw))
    k === nothing || chk_stop("a.mm_luecke", fn, "rate", SimLev.fmt_date(Int(d[k])))
    # seit 1.7.0 im Kern (sl_idx_money_market, core/slc_idx_idx.cpp)
    return _idx_ab(length(i), k0, z -> begin
        o, bad = SimLev.SLib.idx_money_market(i[z], d[z], Float64(spread), Float64(basis), Float64(start))
        bad > 0 && chk_stop("a.mm_faktor", fn, SimLev.fmt_date(Int(d[z][bad])))
        o
    end)
end

"""
    index_currency_hedged(data, local_, domestic_rate, foreign_rate; cost = 0,
                          basis = 360, start = nothing)

Währungsgesicherte Reihe: lokale Rendite plus Zinsdifferenz, minus Sicherungskosten.

Näherung einer rollierend per Devisentermingeschäft gesicherten Anlage: Die Rendite in Lokalwährung plus die
Zinsdifferenz zwischen Heimat- und Fremdwährung (gedeckte Zinsparität), abzüglich Sicherungskosten: r^h_t =
r^lokal_t + (i^heim_{t-1} - i^fremd_{t-1})/100 · Δt/B - k/100 · Δt/365 mit Zinsen des Vortags und
Kalendertagen Δt seit der Vorzeile. Effekte aus der Absicherung nur des Anfangswerts einer Rollperiode
(Restrisiko auf Kursgewinne) sind nicht enthalten.

Seit 1.6.5 muss `date` aufsteigend und ohne NA sein und `local` (nach dem Füllen) endliche Werte > 0 haben
(sonst Fehler); eine Stufentabelle als Zins, die erst nach dem ersten Datentag beginnt, ergibt einen Hinweis;
davor ist der Index NA, er beginnt an der ersten Zeile mit Wert.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date`.
- `local_`: Kursreihe in Lokalwährung (Niveau): Spaltenname in `data` oder numerischer Vektor der Länge
  `nrow(data)`; Lücken werden mit dem letzten Wert gefüllt.
- `domestic_rate`, `foreign_rate`: Zinsen der Heimat- bzw. Fremdwährung in Prozent p. a. (Spaltenname, Vektor,
  Skalar, `data.frame(date, value)` oder benannter Vektor mit Datumsnamen).
- `cost`: Sicherungskosten in Prozent p. a. (Standard 0; Tagesbasis 365).
- `basis`: Tagesbasis der Zinsdifferenz (Standard 360).
- `start`: Startwert; `nothing` (Standard) = erster Wert der lokalen Reihe; sonst > 0. Seit 1.6.4 geprüft:
  `local_` als Vektor mit der Länge `nrow(data)`, `cost` endlich, `basis` > 0.

# Rückgabe
Numerischer Indexvektor (Niveau, Länge `nrow(data)`).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 730
d = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:n-1))
d["sp500"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
h = index_currency_hedged(d, "sp500", 3, 5; cost = 0.1)
println(d["sp500"][end], " ", h[end])
```
"""
function index_currency_hedged(data, local_, domestic_rate, foreign_rate; cost = 0, basis = 360, start = nothing)
    fn = "index_currency_hedged"
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    data, _o = SimLev.DataPrep._sl_sort_rows(data, fn)
    _o === nothing || return SimLev.DataPrep._sl_zurueck(index_currency_hedged(data, local_, domestic_rate, foreign_rate; cost = cost, basis = basis, start = start), _o)
    _idx_data(data, fn)
    local_ === nothing && chk_stop("fehlt", fn, "local")
    # local: Spaltenname einer numerischen Spalte oder numerischer Vektor der Länge nrow(data)
    if chk_scalar(local_) isa AbstractString
        local_ = chk_name1(local_, fn, "local")
        chk_cols(data, [local_], fn)
        _idx_numcol(data, String(local_), fn)
    else
        SimLev.chk_nofactor(local_, fn, "local")
        local_ isa AbstractMatrix && chk_stop("zahlen", fn, "local")
        chk_numvec(local_, fn, "local")
        chk_len(local_ isa Union{AbstractVector,Tuple} ? local_ : [local_], nrow(data), fn, "local")
    end
    _idx_rate(domestic_rate, data, fn, "domestic_rate")
    _idx_rate(foreign_rate, data, fn, "foreign_rate")
    cost = chk_num1(cost, fn, "cost")
    basis = chk_num1(basis, fn, "basis"; lo = 0, lo_open = true)
    start = chk_num1(start, fn, "start"; lo = 0, lo_open = true, null_ok = true)
    data = DP._as_frame(data)
    x = local_ isa AbstractString ? DP._as_numeric(DP._col(data, local_)) : DP._as_numeric(local_)
    x = Vector{Float64}(BC._fill_na(x, "locf"; keep_leading = true))   # seit 1.7.0 ohne Rückwärtsfüllen
    # seit 1.6.5: Kurse endlich und > 0 (bis 1.6.4 still -Inf bzw. sinnlose Werte)
    ib = findfirst(v -> !isnan(v) && (isinf(v) || v <= 0), x)
    ib === nothing || chk_stop("a.werte_positiv", fn, "local", ib)
    # seit 1.7.0 Lückenregel: Zinsen vor ihrem ersten Datum bzw. Wert NA (bis 1.6.6 der erste Wert, mit Warnung); Reihe
    # ab der ersten Zeile mit Kurs und beiden Zinsen (davor NA)
    _step_start_warn(domestic_rate, data, fn, "domestic_rate"; vorher = false)
    _step_start_warn(foreign_rate, data, fn, "foreign_rate"; vorher = false)
    id = Vector{Float64}(BC._resolve_series(domestic_rate, data, "domestic_rate"; vorher = false))
    ifr = Vector{Float64}(BC._resolve_series(foreign_rate, data, "foreign_rate"; vorher = false))
    d = Vector{Float64}(DP._days(DP._to_date(DP._col(data, "date"), "data\$date")))
    # seit 1.7.0 im Kern (sl_idx_hedged, core/slc_idx_idx.cpp); start nothing = erster Kurs
    k0 = findfirst(t -> !isnan(x[t]) && !isnan(id[t]) && !isnan(ifr[t]), 1:length(x))
    return _idx_ab(length(x), k0, z -> SimLev.SLib.idx_hedged(x[z], id[z], ifr[z], d[z], Float64(cost), Float64(basis),
                                                               start === nothing ? nothing : Float64(start)))
end

end # module
