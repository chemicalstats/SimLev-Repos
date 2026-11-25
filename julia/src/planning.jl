# Planning – Gegenstück zu r/R/planning.R und python/simlev/planning.py
#
#   series_shift_return()  verschiebt historische Renditen auf eine eigene
#                          Renditeannahme (Streuung, Abhängigkeiten und
#                          Verlaufsmuster bleiben erhalten)
#   bootstrap_pooled()     stationärer Block-Bootstrap über mehrere Länder
#                          (Anarkulova, Cederburg & O'Doherty 2022)
#   portfolio_returns()    Periodenrenditen von Kandidaten-Portfolios
#   planning_goal()        dynamische Programmierung für Zielwahrscheinlich-
#                          keiten (Das, Ostrov, Radhakrishnan & Srivastav 2020)
module Planning

import ..SimLev
using ..SimLev: _AnaSvg, _ana_hline, _ana_legend, _ana_panel, _ana_ramp, _ana_rect, _ana_svg_done
using Dates

export series_shift_return, bootstrap_pooled, portfolio_returns, planning_goal

const DA = SimLev.DeepAnalysis
const W = SimLev.Withdrawal      # Eingabeprüfung Entnahme und Planung (_e3_*; seit 1.6.4)
const _NA = SimLev.NA

"Werte und Namen eines numerischen Arguments (Skalar, Vektor, RVector, Dict, Paare)."
function _numvals(x)
    x isa SimLev.RVector && return Any[v for v in x.values], x.names
    x isa AbstractDict && return Any[v for v in values(x)], String[String(string(k)) for k in keys(x)]
    x isa AbstractVector{<:Pair} && return Any[p.second for p in x], String[String(string(p.first)) for p in x]
    x isa NamedTuple && return Any[v for v in values(x)], String[String(k) for k in keys(x)]
    x isa Union{AbstractVector,Tuple} && return Any[v for v in x], nothing
    Any[x], nothing
end
_all_num(a) = all(DA._isnum_el, a)
_as_num(a) = Float64[Float64(e) for e in a]
_cols(columns) = columns isa AbstractString ? [String(columns)] : String[String(c) for c in columns]

# ═══════════════════════════════════════════════════════════════════════════
# series_shift_return
# ═══════════════════════════════════════════════════════════════════════════

"""
    series_shift_return(data, columns, target; type = ["returns", "prices"], ppy = nothing)

Historische Renditen auf eine Renditeannahme verschieben.

Historische Mittelwerte sind für die Zukunft oft zu optimistisch (z. B. US-Aktien des 20. Jahrhunderts). Diese
Funktion verschiebt die logarithmierten Renditen jeder Spalte um eine Konstante, so dass die geometrische
Rendite der Historie der Annahme entspricht. Streuung der Log-Renditen, Schiefe, Abhängigkeiten und zeitliche
Muster bleiben unverändert; ein anschließender `bootstrap()` zieht dann Pfade mit der gewünschten
Renditeerwartung. Eingabe ist ein Tabelle (RFrame) mit Brutto-Renditen je Zeile oder mit Kursniveaus; zurück
kommt derselbe Tabelle (RFrame) mit verschobenen Spalten.

# Argumente
- `data`: Tabelle (RFrame) mit den Spalten aus `columns`; die Spalte `date` (Klasse Date oder in Date
  umwandelbar) wird für den Standardwert von `ppy` und bei `type = "prices"` für die zeitliche Reihenfolge
  gebraucht (Zeilen müssen nicht sortiert sein, die Zeilenreihenfolge des Ergebnisses bleibt erhalten; ohne
  `date` gilt die Zeilenreihenfolge als Zeitfolge). Eine Matrix ist nicht zulässig.
- `columns`: Zeichenvektor mit den Namen der zu verschiebenden Spalten.
- `target`: Geometrische Zielrendite in Prozent p. a. (4 = 4 % p. a.): Skalar (gilt für alle `columns`) oder
  benannter Vektor mit einem Eintrag je Spalte aus `columns` (z. B. `(us = 5, eu = 5)`); fehlt eine Spalte,
  bricht die Funktion ab.
- `type`: Art der Spalten: `"returns"` (Standard; Brutto-Renditen je Zeile, z. B. 1.001 für +0,1 %, wie für
  `bootstrap()`) oder `"prices"` (Kursniveaus; die Verschiebung wird dann als Trend über die Zeilen
  aufmultipliziert).
- `ppy`: Renditen (Zeilen) je Jahr. `nothing` (Standard): bei einem Tabelle (RFrame) mit `date` Anzahl der
  Renditen geteilt durch die Spanne von `date` in Jahren (Tage / 365.25), sonst 252.

# Eingaben
Seit 1.6.4 geprüft: `data` nur als Tabelle; `columns` nicht leere Namen von Zahlenspalten; `target` endlich
und > -100; `ppy` eine Zahl > 0.

# Rückgabe
`data` mit angepassten Spalten. Attribut `shift`: benannter Vektor der angewendeten Verschiebung je Spalte in
Prozent p. a. (geometrisch; negativ = Rendite abgesenkt). Fehlende Werte werden bei der Mittelwertbildung
ignoriert.

# Beispiel
```julia
using SimLev, Dates, Random
d = RFrame("date" => Date(2000, 1, 1) .+ Day.(0:3649), "us" => exp.(3e-4 .+ 0.01 .* randn(MersenneTwister(1), 3650)))
d2 = series_shift_return(d, "us", 4)
println(prod(d2["us"])^(365.25 / 3650) - 1)   # etwa 0.04 = 4 % p. a.
```
"""
function series_shift_return(data, columns, target; type = ["returns", "prices"], ppy = nothing)
    fn = "series_shift_return"
    type = W._e3_match_arg(type, ["returns", "prices"], fn, "type")
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Tabelle, Spaltennamen, Zahlenspalten, target endlich > -100,
    # ppy > 0
    SimLev.chk_df(data, fn, "data")
    data = DA._as_frame(SimLev.as_rframe(data))
    columns = W._e3_names(columns, fn, "columns")
    nms = names(data)
    miss = [c for c in unique(columns) if !(c in nms)]
    isempty(miss) || SimLev.chk_stop("spalten", fn, join(["'$m'" for m in miss], ", "))
    for k in columns
        W._e3_numcol(data[k], k, fn)
    end
    W._e3_datecol(data, fn)
    tv, tn = _numvals(target)
    (_all_num(tv) && !any(isnan, _as_num(tv))) || SimLev.chk_stop("ut2.target_zahlen", "series_shift_return")
    tvf = _as_num(tv)
    all(v -> isfinite(v) && v > -100, tvf) ||
        SimLev.chk_stop("e3.werte_bereich", fn, "target", SimLev.chk_range_text(-100, nothing, true))
    ppy = SimLev.chk_num1(ppy, fn, "ppy"; lo = 0, lo_open = true, null_ok = true)
    tg = Dict{String,Float64}()
    if length(tvf) == 1 && tn === nothing
        for c in columns
            tg[c] = tvf[1]
        end
    elseif tn === nothing || any(c -> !(c in tn), columns)
        lst = tn === nothing ? columns : [c for c in columns if !(c in tn)]
        SimLev.chk_stop("rs.target_spalten", fn, join(lst, ", "))
    else
        for (k, v) in zip(tn, tvf)
            haskey(tg, k) || (tg[k] = v)
        end
    end
    n = SimLev.nrow(data)
    dd = "date" in nms ? DA._to_date_days(data["date"], "series_shift_return: data\$date") : nothing
    # seit 1.6.7 order() im Kern (research_vec op 58 Art 12)
    o = dd !== nothing ? Int[Int(v) for v in SimLev.Dependence._dep_rv(12, dd, Float64[], n)] : collect(1:n)
    if type == "prices" && dd !== nothing
        keys_ = [isnan(v) ? :NA : v for v in dd]
        length(unique(keys_)) < length(keys_) &&
            SimLev.chk_stop("rs.preise_doppelt", fn)
    end
    # seit 1.6.5: Werte > 0, bei Renditen Median >= 0.5, mindestens 2 Kurse bzw. eine Datumsspanne > 0
    for k in columns
        v = filter(!isnan, DA._f64(DA._as_numeric_col(data[k])))
        any(<=(0), v) && SimLev.chk_stop("b1.ssr_werte", fn, k, SimLev.chk_msg(type == "returns" ? "b1.ssr_brutto" : "b1.ssr_kurse"))
        type == "returns" && !isempty(v) && SimLev.r_median(v) < 0.5 &&
            SimLev.chk_stop("b1.ssr_median", fn, k, SimLev.chk_msg("b1.ssr_brutto"))
        type == "prices" && length(v) < 2 && SimLev.chk_stop("b1.ssr_kurz", fn)
    end
    span = nothing
    if dd !== nothing
        okd = filter(!isnan, dd)
        span = isempty(okd) ? NaN : maximum(okd) - minimum(okd)
    end
    ppy === nothing && dd !== nothing && !(span > 0) && SimLev.chk_stop("b1.ssr_kurz", fn)
    # seit 1.6.5: n - 1 Abstände auch bei Renditen (bis 1.6.4 n Renditen auf n - 1 Abstände)
    # seit 1.6.7: ppy im Kern (sl_kal_ppy, (n - 1) / Spanne der vorhandenen Daten in Jahren)
    if ppy === nothing
        ppy = dd !== nothing ? SimLev.SLib.kal_ppy(Vector{Float64}(dd), nothing, 3) : 252.0
    end
    ppy = Float64(ppy)
    out = copy(data)
    ucol = unique(columns)
    shift = Dict{String,Float64}()
    for k in columns
        # seit 1.6.7 im Kern (core/slc_ret.cpp, sl_ret_shift): mittlere Log-Rendite (Renditen: Mittel der
        # Logarithmen; Kurse seit 1.6.5 aus erstem und letztem vorhandenen Kurs in Zeitfolge über ihren Abstand),
        # Verschiebung je Zeile bzw. als Trend nach Zeitfolge, shift = 100 expm1(delta ppy)
        v = Vector{Float64}(DA._f64(DA._as_numeric_col(data[k])))
        out[k], shift[k] = SimLev.SLib.ret_shift(v, type == "returns" ? 0 : 1, type == "prices" ? o : nothing, tg[k], ppy)
    end
    SimLev.attrs(out)["shift"] = SimLev.RVector(Float64[shift[k] for k in ucol]; names = ucol)
    out
end

# ═══════════════════════════════════════════════════════════════════════════
# Periodenrenditen
# ═══════════════════════════════════════════════════════════════════════════

"Periodenrenditen (brutto) aus Kursreihen (`.period_gross`): NamedMat Perioden x Spalten."
function _period_gross(df, columns, frequency, fn = nothing, land = nothing)
    fn === nothing || (df = SimLev.DataPrep._sl_sort_date(df, fn))   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert
    df = DA._as_frame(df)
    columns = _cols(columns)
    d = DA._to_date_days(df["date"], "data\$date")
    fn === nothing || W._e3_dates_sorted(d, fn, land)   # seit 1.6.4: aufsteigend, ohne NA
    X = zeros(length(d), length(columns))
    for (j, k) in enumerate(columns)
        X[:, j] = DA._f64(DA._as_numeric_col(df[k]))
    end
    # seit 1.6.7 im Kern (core/slc_ret.cpp, sl_ret_period_gross): letzte Zeile je Kalenderperiode, Fortschreiben
    # (führende Lücken bleiben), Prüfung der Periodenkurse, Quotienten, Perioden über eine Lücke, vollständige Zeilen
    # fehlendes Datum als NA wie in R und Python (NA ist mit keinem Tag vergleichbar)
    # seit 1.6.7 keine Rendite über eine Nahtstelle der Episoden von regime_subset() (Hinweis)
    grenze = SimLev.Dependence._sl_grenze(SimLev.Dependence._sl_abschnitt(df))
    e, G, code, bc, br, gn, gf, lk = SimLev.SLib.ret_period_gross(Float64[isnan(x) ? _NA : x for x in d],
                                                              findfirst(==(frequency), ("month", "quarter", "year")) + 1, X;
                                                              grenze = grenze)
    de = d[e]
    fnm = fn === nothing ? "portfolio_returns" : fn
    # seit 1.6.5: verwendete Periodenkurse endlich und > 0, sonst Fehler mit Spalte und Datum
    code == 1 && SimLev.chk_stop("b1.niveau", fnm, columns[bc], SimLev.fmt_date(Int(de[br])))
    # seit 1.6.5: Rendite über eine fehlende Periode entfällt, mit Hinweis
    if gf > 0
        SimLev.Bootstrap._message(SimLev.chk_msg("b1.periode_luecke", fnm, gn, land === nothing ? "" : " im Datensatz '$land'",
                                SimLev.fmt_date(Int(de[gf])), SimLev.fmt_date(Int(de[gf + 1]))))
    end
    # seit 1.6.7 Lückenregel: Renditen in und aus Perioden ohne eigenen Kurs entfallen (Hinweis je Spalte); angebrochene
    # Randperioden wie bisher mit Hinweis (R .period_gross)
    wo = land === nothing ? "" : " im Datensatz '$land'"
    for j in 1:length(columns)
        lk[j] > 0 && SimLev.Bootstrap._message(SimLev.chk_msg("kal.luecke_periode", fnm, columns[j], wo, lk[j]))
    end
    de0 = Float64.(de)
    if length(de0) >= 3 && all(isfinite, de0) && isfinite(Float64(d[1]))
        sp = diff(de0); h = sum(sp) / length(sp) / 2
        de0[1] - Float64(d[1]) >= h && SimLev.Bootstrap._message(SimLev.chk_msg("kal.rand_erste", fnm, SimLev.fmt_date(Int(de0[1])), wo))
        sp[end] < h && SimLev.Bootstrap._message(SimLev.chk_msg("kal.rand_letzte", fnm, SimLev.fmt_date(Int(de0[end])), wo))
    end
    SimLev.NamedMat(G; colnames = columns)
end

_wd_ppy(frequency) = SimLev.Withdrawal._wd_ppy(frequency)

"""
    bootstrap_pooled(datasets, columns; weights = nothing, inflation = nothing,
                     frequency = ["year", "quarter", "month"], n = 1000, years = 30, L = nothing,
                     country_weights = nothing, target = nothing, seed = nothing, periods = nothing)

Länder-Bootstrap für lange Horizonte.

Stationärer Block-Bootstrap über mehrere Länder: Jeder Block stammt aus einem zufällig gezogenen Land
(Standard: gleich wahrscheinlich) und beginnt an einer zufälligen Stelle seiner Historie; Blockgrenzen sind
geometrisch verteilt (Politis & Romano 1994). Innerhalb eines Blocks bleiben alle Spalten eines Landes
gemeinsam (Aktien, Anleihen, Inflation). So gehen auch Märkte mit schlechten Phasen (Kriege, Hyperinflation,
lange Baissen) in die Planung ein - US-Daten allein überschätzen langfristige Renditen (Anarkulova, Cederburg
& O'Doherty 2022).

# Argumente
- `datasets`: Benannte Liste von Tabelle (RFrame) (Name = Land), jeweils mit Spalte `date` (Klasse Date oder
  umwandelbar), den Kursspalten aus `columns` (Total-Return-Niveaus, keine Renditen) und ggf. der
  Preisindex-Spalte aus `inflation`. Jedes Land braucht mindestens 2 vollständige Periodenrenditen.
- `columns`: Zeichenvektor der Kursspalten (in allen Ländern gleich benannt).
- `weights`: Vektor der Portfolio-Gewichte (>= 0) mit einem Eintrag je Spalte aus `columns`: benannt mit genau
  diesen Spaltennamen oder unbenannt in der Reihenfolge von `columns` (wird auf Summe 1 normiert; Rebalancing
  auf die Gewichte in jeder Periode). `nothing` (Standard) = gleiche Gewichte. Die Portfoliorendite ist die
  Renditequelle für `withdrawal_simulation()`.
- `inflation`: `nothing` (Standard; keine Inflation, Faktor 1) oder Name einer Preisindex-Spalte (Niveau, z.
  B. CPI), die in allen Ländern vorhanden ist. Sie wird im selben Block wie die Kurse gezogen.
- `frequency`: Periodenlänge: `"year"` (Standard), `"quarter"` oder `"month"`.
- `n`: Anzahl simulierter Pfade (Standard 1000).
  Seit 1.6.4 höchstens 10^8.
- `years`: Länge jedes Pfads in Jahren (Standard 30); ergibt `years` x Perioden je Jahr (1, 4 bzw. 12)
  Perioden. Seit 1.6.4 eine ganze Zahl von 1 bis 100, auch bei `"quarter"` und `"month"` (vorher jede Zahl, die
  ganze Perioden ergab).
- `periods`: Seit 1.6.5: Pfadlänge in Perioden der gewählten `frequency` (ganze Zahl von 1 bis 100 x Perioden je Jahr)
  statt `years`; erlaubt Längen, die keine ganzen Jahre sind (z. B. 30 Monate). `years` muss dann beim Standard 30
  bleiben, sonst Fehler. `nothing` (Standard) = `years` gilt.
- `L`: Mittlere Blocklänge in Perioden der gewählten `frequency` (Blocklänge = 1 + geometrisch verteilte Zahl
  mit Mittel `L` - 1). `nothing` (Standard) = 10 Jahre, also 10 Jahre, 40 Quartale bzw. 120 Monate. Seit 1.6.4
  höchstens 100 Jahre (100 Jahre, 400 Quartale bzw. 1200 Monate).
- `country_weights`: Numerischer Vektor der Ziehungswahrscheinlichkeiten je Land in der Reihenfolge von
  `datasets` (wird auf Summe 1 normiert). `nothing` (Standard) = alle Länder gleich wahrscheinlich.
  Gezogen wird je Block zuerst ein Land, dann eine Startzeile darin; ohne Angabe liefert daher ein Land mit kurzer
  Historie so viele Perioden wie eines mit langer. Anarkulova, Cederburg und O'Doherty ziehen aus allen
  Länder-Perioden (lange Historien zählen mehr); das bildet `country_weights` proportional zur Zahl der Perioden je
  Land nach.
- `target`: Optional Renditeannahmen in Prozent p. a. (geometrisch): Skalar für alle `columns` oder benannter
  Vektor je Spalte. Die Verschiebung wird für alle Länder gleich angewendet (wie `series_shift_return()`); seit
  1.7.0 so, dass die erwartete Log-Rendite der Ziehung das Ziel trifft (Mittel je Land, gewichtet mit den
  Ziehungswahrscheinlichkeiten der Länder; bis 1.6.6 das Mittel aller Zeilen, das bei ungleich langen Historien
  oder mit `country_weights` das Ziel verfehlte). `nothing` (Standard) = historische Renditen.
  Benannt auch für die Spalte aus inflation (seit 1.6.4 dokumentiert).
- `seed`: Startwert der Ziehung (Standard `nothing`). Mit Startwert (ganze Zahl, |seed| < 2^53) ist das
  Ergebnis reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird genau
  einmal ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte Aufrufe
  liefern dann verschiedene Ergebnisse. `Random.seed!()` wirkt nicht.

# Eingaben
Seit 1.6.4 geprüft: je Land eine Tabelle mit aufsteigender Spalte `date` ohne NA und den Zahlenspalten aus
`columns` (und `inflation`); `n` ganze Zahl >= 1; `years` ganze Zahl von 1 bis 100; `L` >= 1 und höchstens 100 Jahre in Perioden;
`country_weights` je Land >= 0 mit Summe > 0, benannt nach den Ländern zugeordnet; `target` endlich > -100,
benannt nur mit Spalten aus `columns` (bzw. `inflation`).

# Rückgabe
Objekt der Klasse `withdrawal_paths` (Liste) mit `returns` (Matrix Perioden x Pfade der
Brutto-Portfoliorenditen), `inflation` (Matrix gleicher Form, Brutto-Inflation je Periode; ohne `inflation`
überall 1), `frequency`, `source = "pooled_bootstrap"`, `historical = false`, `cape`, `base_rate`,
`start_dates`, `weights` (alle `nothing`) sowie den zusätzlichen Elementen `assets` (benannte Liste der
Brutto-Renditematrizen je Spalte aus `columns`), `countries` (Zeichenmatrix Perioden x Pfade: gezogenes Land)
und `country_names`.

# Details
Die Kursreihen jedes Landes werden zuerst auf Periodenrenditen der gewählten `frequency` verdichtet (Wert am
letzten Datum jeder Kalenderperiode; eine unvollständige letzte Periode zählt mit; nur Perioden ohne fehlende
Werte). Ein Block beginnt an einer zufälligen Periode und läuft am Ende der Landeshistorie zyklisch am Anfang
weiter. Das Ergebnis ist ein `withdrawal_paths`-Objekt und kann direkt an `withdrawal_simulation()`,
`withdrawal_max_rate()` oder `withdrawal_perfect_rate()` übergeben werden.

# Literatur
Anarkulova, A., Cederburg, S. & O'Doherty, M. S. (2022), Stocks for the long run? Evidence from a broad sample
of developed markets, Journal of Financial Economics 143(1), 409-433.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
land(mu) = RFrame("date" => [Date(1950 + k, 12, 31) for k in 0:69],
                  "aktien" => 100 .* cumprod(exp.(mu .+ 0.18 .* randn(rng, 70))),
                  "anleihen" => 100 .* cumprod(exp.(0.02 .+ 0.06 .* randn(rng, 70))),
                  "cpi" => 100 .* cumprod(exp.(0.025 .+ 0.02 .* randn(rng, 70))))
pb = bootstrap_pooled(RList("de" => land(0.05), "us" => land(0.07)), ["aktien", "anleihen"];
                      weights = (aktien = 0.6, anleihen = 0.4), inflation = "cpi", n = 200, years = 30, L = 5, seed = 1)
println(size(pb["returns"]))   # 30 Jahre x 200 Pfade
```
"""
function bootstrap_pooled(datasets, columns; weights = nothing, inflation = nothing,
                          frequency = ["year", "quarter", "month"], n = 1000, years = 30, L = nothing,
                          country_weights = nothing, target = nothing, seed = nothing, periods = nothing)
    fn = "bootstrap_pooled"
    _dict_warn(datasets, fn, "datasets")   # seit 1.6.5
    frequency = W._e3_match_arg(frequency, ["year", "quarter", "month"], fn, "frequency")
    dn, dv = DA._is_listlike(datasets) ? DA._list_items(datasets) : (nothing, Any[])
    (dn === nothing || isempty(dv) || any(==(""), dn)) && SimLev.chk_stop("ut2.datasets", "bootstrap_pooled")
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): je Land eine Tabelle mit date und den Spalten, Anzahlen,
    # Blocklänge, Ländergewichte, Renditeannahmen
    columns = W._e3_names(columns, fn, "columns")
    SimLev.chk_nofactor(inflation, fn, "inflation")
    inflation = SimLev.chk_name1(inflation, fn, "inflation"; null_ok = true)
    xc = inflation === nothing ? columns : vcat(columns, String(inflation))
    for (k, df) in zip(dn, dv)
        SimLev.chk_df(df, fn, "datasets[['$k']]")
        nms = names(SimLev.as_rframe(df))
        miss = String[c for c in unique(vcat("date", xc)) if !(c in nms)]
        isempty(miss) || SimLev.chk_stop("e3.spalten_land", fn, join(("'$c'" for c in miss), ", "), k)
        for cl in xc
            W._e3_numcol(df[cl], cl, fn)
        end
        W._e3_datecol(df, fn)
    end
    ppy = _wd_ppy(frequency)
    n = SimLev.chk_int1(n, fn, "n"; lo = 1)
    SimLev.chk_max(n, SimLev.SL_MAX_N, fn, "n") # seit 1.6.4
    # seit 1.6.4 ganze Jahre von 1 bis 100, auch bei frequency "quarter"/"month" (vorher
    # Baustein e3.jahre_perioden: jede Zahl > 0, die ganze Perioden ergab)
    years = SimLev.chk_jahre(years, fn, "years")
    # seit 1.6.5: Pfadlänge wahlweise in Perioden von frequency (periods; years dann nur 30)
    periods = W._chk_periods(years, periods, fn; ppy = _wd_ppy(frequency))
    L = SimLev.chk_num1(L, fn, "L"; lo = 1, null_ok = true)
    L === nothing || SimLev.chk_max(L, SimLev.SL_MAX_JAHRE * ppy, fn, "L")   # seit 1.6.4 höchstens 100 Jahre in Perioden
    if country_weights !== nothing
        nc0 = length(dv)
        cwv, cwn = _numvals(country_weights)
        (length(cwv) == nc0 && _all_num(cwv) && all(isfinite, _as_num(cwv)) && all(>=(0), _as_num(cwv)) &&
         SimLev.r_sum(_as_num(cwv)) > 0) ||
            SimLev.chk_stop("e3.gewichte", fn, "country_weights", "Land aus datasets ($nc0)")
        cwf = _as_num(cwv)
        if cwn !== nothing                                   # benannt: nach den Namen der Länder (wie weights)
            (length(unique(cwn)) == length(cwn) && Set(cwn) == Set(dn)) ||
                SimLev.chk_stop("e3.namen_passen", fn, "country_weights", "datasets")
            cwf = Float64[cwf[findfirst(==(k), cwn)] for k in dn]
        end
        country_weights = cwf
    end
    if target !== nothing
        tv0, tn0 = _numvals(target)
        (!isempty(tv0) && _all_num(tv0)) || SimLev.chk_stop("zahlen", fn, "target")
        all(v -> isfinite(v) && v > -100, _as_num(tv0)) ||
            SimLev.chk_stop("e3.werte_bereich", fn, "target", SimLev.chk_range_text(-100, nothing, true))
        bad = tn0 === nothing ? length(tv0) != 1 : (length(unique(tn0)) != length(tn0) || any(k -> !(k in xc), tn0))
        bad && SimLev.chk_stop("e3.ziel", fn)
    end
    wpair = nothing
    if weights !== nothing
        wv, wn = _numvals(weights)
        if !_all_num(wv) || length(wv) != length(columns) || any(isnan, _as_num(wv)) || any(<(0), _as_num(wv)) ||
           SimLev.r_sum(_as_num(wv)) <= 0
            SimLev.chk_stop("e3.gewichte", fn, "weights", "Spalte aus columns ($(length(columns)))")
        end
        if wn === nothing
            wn = copy(columns)
        elseif Set(wn) != Set(columns)
            SimLev.chk_stop("rs.weights_namen", fn, join(wn, ", "), join(columns, ", "))
        end
        wpair = (wn, _as_num(wv))
    end
    cols = inflation === nothing ? columns : vcat(columns, String(inflation))
    G = Matrix{Float64}[Matrix(_period_gross(df, cols, frequency, fn, k).data) for (k, df) in zip(dn, dv)]
    any(g -> size(g, 1) < 2, G) && SimLev.chk_stop("rs.land_kurz", fn)
    ci = Dict{String,Int}()
    for (i, c) in enumerate(cols)
        haskey(ci, c) || (ci[c] = i)
    end
    Gall = reduce(vcat, G)                                          # alle Länder untereinander
    if target !== nothing
        tv, tn = _numvals(target)
        tvf = _as_num(tv)
        tg = (length(tvf) == 1 && tn === nothing) ? [(c, tvf[1]) for c in columns] :
             tn === nothing ? Tuple{String,Float64}[] : collect(zip(tn, tvf))
        # seit 1.6.7 im Kern (sl_ret_target, Regel 1): Verschiebung um log1p(target / 100) / ppy - erwartete
        # Log-Rendite der Ziehung (Mittel je Land mit den Ziehungsgewichten; bis 1.6.6 Mittel aller Zeilen)
        lens = Int64[size(g_, 1) for g_ in G]
        cwv = country_weights === nothing ? nothing : DA._f64(country_weights)
        for (k, t) in tg
            Gall[:, ci[k]] = SimLev.SLib.ret_target(Gall[:, ci[k]], t, ppy, lens, cwv)
        end
    end
    # seit 1.6.7 im Kern (research_vec op 62 Art 4): L (Standard 10 ppy), Pfadlänge, Ländergewichte / Summe
    nc = length(G)
    lp = SimLev.Signals._tsp_rv(4, country_weights === nothing ? Float64[] : DA._f64(country_weights),
                                Float64[nc, years, ppy, periods === nothing ? NaN : Float64(SimLev.chk_scalar(periods)),
                                        L === nothing ? NaN : Float64(L)], nc + 2)
    Lf = lp[1]
    nper = Int(lp[2])
    cw = lp[3:end]
    nrs = [size(g, 1) for g in G]
    nn = Int(n)
    # seit 1.6.5 im Kern (sl_pooled_draw): je Pfad und Block Land (Gewichte cw), Länge
    # 1 + rgeom(1 / L) und Startzeile, dieselben Züge in derselben Reihenfolge wie bis 1.6.4 die Schleife hier
    dc, dr = SimLev.SLib.pooled_draw(nrs, cw, Lf, nper, nn; stream = SimLev.SLib.main_stream(seed, "bootstrap_pooled"))   # Hauptstrom
    off = Int64.(vcat(0, cumsum(nrs))[1:nc])
    # seit 1.6.7 im Kern (sl_ret_pooled): Zeile off[Land] + Zeile je Periode und Pfad, Mischung mit w / sum(w) (ohne
    # weights gleich) als Summe von links
    wn, wv = wpair === nothing ? (copy(columns), nothing) : wpair
    Aall, Rv = SimLev.SLib.ret_pooled(Gall, Float64.(vec(dc)), Float64.(vec(dr)), off, Cint[ci[k] for k in wn], wv)
    A = Dict{String,Matrix{Float64}}()
    for c in unique(cols)
        A[c] = reshape(Aall[:, ci[c]], nper, nn)
    end
    Rp = reshape(Rv, nper, nn)
    Inf_m = inflation !== nothing ? A[String(inflation)] : ones(nper, nn)
    cmat = Matrix{String}(undef, nper, nn)
    for j in 1:nn
        cmat[:, j] = dn[dc[:, j]]
    end
    assets = SimLev.RList()
    for k in columns
        assets[k] = A[k]
    end
    SimLev.RList("returns" => Rp, "inflation" => Inf_m, "cape" => nothing, "base_rate" => nothing, "frequency" => frequency,
                 "historical" => false, "start_dates" => nothing, "weights" => nothing, "source" => "pooled_bootstrap",
                 "assets" => assets, "countries" => cmat, "country_names" => dn; class = ["withdrawal_paths"])
end

# ═══════════════════════════════════════════════════════════════════════════
# portfolio_returns
# ═══════════════════════════════════════════════════════════════════════════

"""
    portfolio_returns(data, candidates; frequency = ["year", "quarter", "month"])

Periodenrenditen von Kandidaten-Portfolios (feste Gewichte, Rebalancing je Periode).

Berechnet aus Kursreihen die Brutto-Periodenrenditen mehrerer Kandidaten-Portfolios mit festen Gewichten
(Rebalancing auf die Gewichte zu Beginn jeder Periode). Eingabe ist ein Tabelle (RFrame) mit Spalte `date`
(Klasse Date) und Kursspalten (Niveaus, keine Renditen); Periodenwerte sind die Kurse am letzten Datum jeder
Kalenderperiode (fehlende Kurse werden fortgeschrieben, eine unvollständige letzte Periode zählt mit). Das
Ergebnis dient als Szenario-Stichprobe für `planning_goal()`.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` und allen in `candidates` genannten Kursspalten (Niveaus).
- `candidates`: Liste von benannten Gewichtsvektoren (Namen = Kursspalten; je Kandidat auf Summe 1 normiert),
  z. B. aus `lapply(seq(0, 1, 0.1), function(a) (aktien = a, anleihen = 1 - a))`. Die Listennamen werden
  Spaltennamen des Ergebnisses; ohne Namen `"P1"`, `"P2"`, ...
- `frequency`: Periodenlänge und Rebalancing-Rhythmus: `"year"` (Standard), `"quarter"` oder `"month"`.

# Eingaben
Seit 1.6.4 geprüft: `data` nur als Tabelle mit aufsteigender Spalte `date` ohne NA; `candidates` nicht leer,
je Kandidat benannte Gewichte (Namen = Zahlenspalten), endlich mit Summe > 0 (einzelne negative Gewichte
erlaubt).

# Rückgabe
Numerische Matrix Perioden x Kandidaten mit Brutto-Renditen (z. B. 1.05 = +5 %); nur Perioden, in denen alle
beteiligten Kursspalten Werte haben.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 3650
d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["anleihen"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.002 .* randn(rng, n))
cand = RList("a20" => RList("aktien" => 0.2, "anleihen" => 0.8), "a60" => RList("aktien" => 0.6, "anleihen" => 0.4))
println(size(portfolio_returns(d, cand)))
```
"""
function portfolio_returns(data, candidates; frequency = ["year", "quarter", "month"])
    _dict_warn(candidates, "portfolio_returns", "candidates")   # seit 1.6.5
    fn = "portfolio_returns"
    frequency = W._e3_match_arg(frequency, ["year", "quarter", "month"], fn, "frequency")
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Tabelle; Kandidaten als benannte Gewichtsvektoren mit endlichen
    # Werten und positiver Summe (einzelne negative Gewichte bleiben erlaubt); Spalten vorhanden und numerisch
    SimLev.chk_df(data, fn, "data")
    data = SimLev.as_rframe(data)
    cn, cands = DA._is_listlike(candidates) ? DA._list_items(candidates) : (nothing, Any[])
    cn === nothing && (cn = ["P$i" for i in eachindex(cands)])
    ws = Tuple{Vector{String},Vector{Float64}}[]
    for w in cands
        wv, wn = _numvals(w)
        if wn === nothing || isempty(wv) || !_all_num(wv) || !all(k -> !isempty(k), wn)
            empty!(ws)
            break
        end
        push!(ws, (wn, _as_num(wv)))
    end
    isempty(ws) && SimLev.chk_stop("e3.kandidaten", fn)
    for ((wn, wv), cnm) in zip(ws, cn)
        (all(isfinite, wv) && SimLev.r_sum(wv) > 0) || SimLev.chk_stop("e3.kandidat_summe", fn, cnm)
    end
    a = unique(vcat([wn for (wn, _) in ws]...))
    SimLev.chk_cols(data, vcat("date", a), fn)
    for k in a
        W._e3_numcol(data[k], k, fn)
    end
    W._e3_datecol(data, fn)
    G = _period_gross(data, a, frequency, fn)
    # seit 1.6.7 im Kern (sl_ret_portfolio): je Kandidat G[, names(w)] %m% (w / sum(w))
    M = SimLev.SLib.ret_portfolio(Matrix{Float64}(G.data), Int64[length(wn) for (wn, _) in ws],
                                  Cint[findfirst(==(k), a) for (wn, _) in ws for k in wn],
                                  Float64[x for (_, wv) in ws for x in wv])
    SimLev.NamedMat(M; colnames = cn)
end

# ═══════════════════════════════════════════════════════════════════════════
# planning_goal
# ═══════════════════════════════════════════════════════════════════════════

"`as.matrix(returns)` → (Matrix, Spaltennamen, numerisch?)."
function _as_matrix(r)
    if r isa SimLev.NamedMat
        return r.data, r.colnames, eltype(r.data) <: Real && !(eltype(r.data) <: Bool)
    elseif r isa SimLev.RFrame
        isnum = all(c -> DA._col_is_numeric(c), r.cols)
        isnum || return nothing, nothing, false
        M = isempty(r.cols) ? zeros(SimLev.nrow(r), 0) : reduce(hcat, [DA._as_numeric_col(c) for c in r.cols])
        return reshape(M, SimLev.nrow(r), length(r.cols)), names(r), true
    elseif r isa AbstractMatrix
        isnum = eltype(r) <: Real && !(eltype(r) <: Bool)
        return isnum ? Matrix{Float64}(r) : nothing, nothing, isnum
    elseif r isa AbstractVector
        isnum = all(DA._isnum_el, r)
        return isnum ? reshape(DA._f64(r), :, 1) : nothing, r isa SimLev.RVector ? nothing : nothing, isnum
    end
    nothing, nothing, false
end

"""
    planning_goal(returns, start_value, goal, horizon; contributions = 0, n_grid = 301,
                  n_sim = 5000, seed = nothing)

Zielbasierte Allokation per dynamischer Programmierung (Das et al. 2020).

Bestimmt für jeden Zeitpunkt und jedes Vermögen das Portfolio aus einer Kandidatenliste, das die
Wahrscheinlichkeit maximiert, zum Horizont ein Zielvermögen zu erreichen (Das et al. 2020). Ein- und
Auszahlungen je Periode sind möglich; mit Auszahlungen und `goal = 0` wird die Wahrscheinlichkeit maximiert,
dass das Geld bis zum Horizont reicht. Die Renditen werden je Periode aus der Stichprobe `returns` gezogen
(unabhängig über die Zeit; Zeilen = Szenarien, gemeinsam über die Kandidaten). Die Wertfunktion wird auf einem
logarithmischen Vermögensraster gespeichert und dazwischen linear in log(Vermögen) auf der Probit-Skala
(`qnorm` der Wahrscheinlichkeit) interpoliert; in der letzten Periode wird die 0/1-Zielbedingung exakt
ausgewertet.

# Argumente
- `returns`: Numerische Matrix (Szenarien x Kandidaten) von Brutto-Periodenrenditen (z. B. 1.05 = +5 %), z. B.
  aus `portfolio_returns()` (historische Perioden) oder aus Bootstrap-Pfaden. Jede Zeile ist ein gleich
  wahrscheinliches Szenario für eine Periode. Spaltennamen benennen die Kandidaten (fehlen sie: `"P1"`,
  `"P2"`, ...); für die Grafik aufsteigend nach Risiko sortieren.
- `start_value`: Startvermögen (Geldbetrag, > 0).
- `goal`: Zielvermögen zum Horizont (Geldbetrag in denselben Einheiten wie `start_value`; real oder nominal,
  passend zu den Renditen). Erfolg heißt Endvermögen >= `goal`.
- `horizon`: Anzahl Perioden bis zum Ziel (ganze Zahl >= 1; Periodenlänge wie die Zeilen von `returns`, z. B.
  Jahre bei Jahresrenditen). Nicht zu verwechseln mit `horizon` in `withdrawal_simulation()` (Objekt aus
  `withdrawal_horizon()` oder Jahre).
  Seit 1.6.4 höchstens 36600 Perioden (wie path_length: 100 Jahre in Tagen).
- `contributions`: Zahlung je Periode als Geldbetrag (Standard 0): Skalar oder Vektor (wird mit `rep_len()`
  auf `horizon` Perioden gebracht); positiv = Einzahlung, negativ = Entnahme, jeweils zu Periodenbeginn vor
  der Rendite.
- `n_grid`: Anzahl Punkte des logarithmischen Vermögensrasters (Standard 301, mindestens 2; dazu Ziel und
  Startwert); mehr Punkte = genauer, aber langsamer.
  Seit 1.6.4 höchstens 10^6.
- `n_sim`: Anzahl Pfade der Vorwärtssimulation der optimalen Politik (Standard 5000).
  Seit 1.6.4 höchstens 10^8.
- `seed`: Startwert für die Vorwärtssimulation (Standard `nothing`). Mit Startwert (ganze Zahl, |seed| < 2^53)
  ist das Ergebnis reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird
  genau einmal ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte
  Aufrufe liefern dann verschiedene Ergebnisse. `Random.seed!()` wirkt nicht.

# Eingaben
Seit 1.6.4 geprüft: `n_grid` und `n_sim` sind ganze Zahlen.

# Rückgabe
Objekt der Klasse `SimLevGoalPlan` (Liste):

- `probability`: Zielwahrscheinlichkeit der gefundenen Politik als Anteil (0.8 = 80 Prozent): Erfolgsquote der
  Vorwärtssimulation (`mean(simulation["success"])`, siehe Details, Verzerrung).
- `probability_se`: Simulationsfehler (Standardfehler der Vorwärtssimulation) von `probability` (Anteil,
  aus `n_sim`).
- `probability_dp`: Wert der dynamischen Programmierung (Anteil; Näherung, meist über dem Optimum).
- `static`: Benannter Vektor: Zielwahrscheinlichkeit (Anteil), wenn durchgehend derselbe Kandidat gehalten
  wird.
- `policy`: Ganzzahlige Matrix Perioden x Rasterpunkte: Nummer des optimalen Kandidaten (Spalte von
  `returns`).
- `grid`: Vermögensraster (Geldbeträge, aufsteigend; Länge `n_grid` plus Ziel und Startwert).
- `value`: Liste der Länge `horizon + 1`: Element `t` ist die Zielwahrscheinlichkeit je Rasterpunkt zu Beginn
  von Periode `t` (letztes Element: 0/1 am Horizont).
- `simulation`: Liste mit `terminal` (Endvermögen je Pfad), `choice` (Matrix Perioden x Pfade: gewählter
  Kandidat) und `success` (logisch: nie ruiniert und Endvermögen >= `goal`).
- `goal`, `start_value`, `horizon`: Eingaben.
- `contributions`: Zahlungen je Periode (Länge `horizon`).
- `candidates`: Namen der Kandidaten.

Ausgabe mit `print()`, Grafik der Politik mit `plot()`.

# Details
Das Raster reicht logarithmisch gleichabständig von `max(1e-6, m / 1000)` (m = kleinster positiver Wert von
`goal` und `start_value`) bis `20 * max(goal, start_value)`; `goal` (falls > 0) und `start_value` sind
zusätzlich exakte Rasterpunkte. Fällt das Vermögen nach einer Zahlung auf 0 oder darunter, gilt der Pfad als
gescheitert. Bei Gleichstand (Unterschied unter 1e-9) wählt die Politik den Kandidaten mit der geringsten
Streuung der Log-Renditen. Die Vorwärtssimulation wendet die Politik auf `n_sim` zufällige Pfade an (Kandidat
des nächstniedrigeren Rasterpunkts des Vermögens vor der Zahlung).

Seit 1.7.0: Folgt einer Einzahlung später eine Entnahme (etwa erst sparen, dann entnehmen), reicht das Raster bis 20 x
max(`goal`, `start_value`, Summe der Entnahmen), und über dem Raster gilt der Wert am oberen Rand. Bis 1.6.6 galt ein
Vermögen über 20 x max(`goal`, `start_value`) stets als Erfolg, auch wenn die späteren Entnahmen es aufzehrten
(Proben: bis 100 % statt 0 bis 43 %). Reine Spar- und reine Entnahmepläne rechnen wie bisher. `probability_se` ist nur
der Simulationsfehler der Vorwärtssimulation (aus `n_sim`), nicht die Unsicherheit aus den Daten: Beruht `returns` auf
wenigen Jahren, streut die Zielwahrscheinlichkeit viel stärker (ein Bootstrap von 19 Jahreszeilen um etwa 30
Prozentpunkte). Bei weniger als 100 Szenariozeilen warnt die Funktion.

Verzerrung: Der DP-Wert (`probability_dp`) ist eine Näherung des Optimums und liegt typischerweise darüber,
weil die interpolierte Wertfunktion die Zielstufe zwischen den Rasterpunkten glättet und das Maximum über
Kandidaten diese Fehler bevorzugt (bei grobem Raster einige Prozentpunkte). Gemeldet wird daher als
`probability` die in der Vorwärtssimulation erreichte Erfolgsquote der gefundenen Politik: eine unverzerrte
Schätzung der Zielwahrscheinlichkeit einer tatsächlich umsetzbaren Politik, also im Erwartungswert höchstens
das Optimum (Stichprobenfehler `probability_se`). Weicht der DP-Wert um mehr als 4 Standardfehler plus 1
Prozentpunkt davon ab, warnt die Funktion (`n_grid` erhöhen). Auch `static` beruht auf der interpolierten
Wertfunktion und kann leicht überschätzt sein.

# Literatur
Das, S. R., Ostrov, D., Radhakrishnan, A. & Srivastav, D. (2020), Dynamic portfolio allocation in goals-based
wealth management, Computational Management Science 17, 613-640.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1); a = [0.2 0.6 1.0]
R = exp.((0.01 .+ 0.04 .* a) .+ (0.02 .+ 0.16 .* a) .* randn(rng, 500, 3))
gp = planning_goal(R, 100000, 150000, 10; contributions = 2000, n_grid = 101, n_sim = 1000, seed = 1)
println(gp["probability"])
```
"""
function planning_goal(returns, start_value, goal, horizon; contributions = 0, n_grid = 301, n_sim = 5000, seed = nothing)
    @nospecialize   # seit 1.6.3: ein Rumpf für alle Typen der Schlüsselwörter (Übersetzung je Aufrufform entfällt)
    returns = SimLev.as_rframe(returns)
    R, cn0, isnum = _as_matrix(returns)
    S, K = R === nothing ? (0, 0) : size(R)
    if !isnum || S == 0 || K == 0 || any(!isfinite, R) || any(<(0), R)
        SimLev.chk_stop("ut2.goal_returns", "planning_goal")
    end
    num1(v) = (a = v isa Union{AbstractVector,Tuple} ? collect(v) : [v]; length(a) == 1 && DA._isnum_el(a[1]) && isfinite(Float64(a[1])))
    v1(v) = Float64(DA._first(v))
    # Meldungen ohne den Eingabewert (seit 1.6.4); n_grid und n_sim seit 1.6.4 ganzzahlig
    whole(v) = v1(v) == round(v1(v))
    (num1(start_value) && v1(start_value) > 0) || SimLev.chk_stop("ut2.geldbetrag_gt0", "planning_goal", "start_value")
    (num1(goal) && v1(goal) >= 0) || SimLev.chk_stop("ut2.geldbetrag_ge0", "planning_goal", "goal")
    (num1(horizon) && v1(horizon) >= 1 && whole(horizon)) ||
        SimLev.chk_stop("ganz", "planning_goal", "horizon", "1")
    (num1(n_grid) && v1(n_grid) >= 2 && whole(n_grid)) || SimLev.chk_stop("ganz", "planning_goal", "n_grid", "2")
    (num1(n_sim) && v1(n_sim) >= 1 && whole(n_sim)) || SimLev.chk_stop("ganz", "planning_goal", "n_sim", "1")
    # seit 1.6.4 Obergrenzen (horizon in Perioden wie path_length: 36 600 = 100 Jahre in Tagen)
    SimLev.chk_max(horizon, SimLev.SL_MAX_TAGE, "planning_goal", "horizon")
    SimLev.chk_max(n_grid, SimLev.SL_MAX_GITTER, "planning_goal", "n_grid")
    SimLev.chk_max(n_sim, SimLev.SL_MAX_N, "planning_goal", "n_sim")
    cv = contributions isa Union{AbstractVector,Tuple} ? collect(contributions) : Any[contributions]
    (_all_num(cv) && !isempty(cv) && all(isfinite, _as_num(cv))) ||
        SimLev.chk_stop("ut2.contributions", "planning_goal")
    start_value = v1(start_value); goal = v1(goal); horizon = Int(v1(horizon))
    ngrid = v1(n_grid); nsim = Int(trunc(v1(n_sim)))
    cn = cn0 !== nothing ? cn0 : ["P$j" for j in 1:K]
    cvf = _as_num(cv)
    cf = Float64[cvf[mod1(i, length(cvf))] for i in 1:horizon]
    # Raster und Rangfolge im Kern (core/research_core_impl.h, goal_grid; bis 1.6.6 hier): Ziel und Startwert als
    # exakte Rasterpunkte, seit 1.6.5 ohne Rasterpunkte relativ näher als 1e-12 daneben
    ngr = Int(ceil(ngrid))
    # seit 1.6.7 mit den Zahlungen: folgt einer Einzahlung später eine Entnahme, reicht das Raster bis 20 max(goal,
    # start, Summe der Entnahmen) und über ihm gilt der Wert am oberen Rand (bis 1.6.6 1); letzter Wert: 1 = weniger
    # als 100 Szenariozeilen
    gg = SimLev.SignalsCore.research_vec(46, vcat(vec(Matrix{Float64}(R)), cf), Float64[S, K, start_value, goal, ngr, 0, horizon],
                                         3 + ngr + 2 + K + 1)
    wmin = gg[1]; wmax = gg[2]; ng = Int(gg[3])
    grid = gg[3 .+ (1:ng)]
    risk_rank = gg[3 + ngr + 2 .+ (1:K)]
    gg[end] == 1 && @warn SimLev.chk_msg("m.goal_zeilen", S)
    # Rückwärtsrekursion im Kern (core/research_core_impl.h, goal_dp; bis 1.4.3 hier in Julia); Gleichstand
    # (innerhalb 1e-9): Kandidat mit der geringsten Streuung der Log-Renditen
    dp = SimLev.DependenceCore.goal_dp(R, grid, cf, goal, wmin, wmax, start_value, Float64.(K + 1 .- risk_rank))
    for _ in 1:dp.collapsed                         # wie stats::approx bei gleichen log(grid)-Werten
        @warn "collapsing to unique 'x' values"
    end
    static = dp.static
    pol = dp.policy
    Vt = Any[dp.value[:, t] for t in 1:horizon+1]
    p_dp = dp.p_dp
    # Vorwärtssimulation der Politik im Kern (goal_forward; bis 1.6.6 hier) aus dem Hauptstrom
    fw = SimLev.DependenceCore.goal_forward(R, grid, cf, pol, start_value, goal, wmin, nsim, p_dp,
                                            SimLev.SLib.main_stream(seed, "planning_goal"))
    sim = SimLev.RList("terminal" => fw.terminal, "choice" => Matrix{Int}(fw.choice), "success" => BitVector(fw.success .== 1))
    p_sim = fw.kz[1]; se = fw.kz[2]
    fw.warn && @warn SimLev.chk_msg("m.num1_2", 100 * p_dp, 100 * p_sim)
    SimLev.RList("probability" => p_sim, "probability_se" => se, "probability_dp" => p_dp,
                 "static" => SimLev.RVector(static; names = cn), "policy" => pol, "grid" => grid, "value" => Vt,
                 "simulation" => sim, "goal" => goal, "start_value" => start_value, "horizon" => horizon,
                 "contributions" => cf, "candidates" => cn; class = ["SimLevGoalPlan"])
end

# seit 1.6.5 über "f" (bis 1.6.4 "d": ab 2^31 "NA")
_eur(v) = DA._strs(SimLev.RFmt.formatC(DA._rround.(DA._f64(v isa AbstractVector ? v : [v])); format = "f", digits = 0, big_mark = " "))

"""Julia `Dict` hat keine feste Reihenfolge: Hinweis, wo die Reihenfolge das Ergebnis bestimmt (seit 1.6.5;
später ein Fehler)."""
_dict_warn(x, fn, arg) = (x isa AbstractDict && !(x isa SimLev.RList) && length(x) > 1 && @warn SimLev.chk_msg("b1.dict_reihenfolge", fn, arg); nothing)

"`print.SimLevGoalPlan`."
function _print_goalplan(io::IO, x)
    cf = DA._f64(x["contributions"])
    # seit 1.6.5: +0 und -0 als eine Zahlung (cf .+ 0.0 macht -0 zu +0; wie R unique)
    pay = any(!=(0), cf) ? ", Zahlungen " * join(_eur(unique(cf .+ 0.0)), "/") * " je Periode" : ""
    print(io, DA._sp("Zielplanung: Ziel %s in %d Perioden, Start %s%s\n", _eur(x["goal"])[1], Int(x["horizon"]),
                     _eur(x["start_value"])[1], pay))
    pse = get(x, "probability_se", nothing)
    print(io, DA._sp("Zielwahrscheinlichkeit dynamisch: %.1f %% (Vorwärtssimulation, Simulationsfehler %.1f Prozentpunkte; DP-Wert %.1f %%)\n",
                     100 * x["probability"], 100 * (pse === nothing ? _NA : pse), 100 * x["probability_dp"]))
    st = x["static"]; sv = DA._f64(st.values)
    best = something(SimLev._which_max(sv), 0)
    print(io, DA._sp("Bester fester Kandidat: %s mit %.1f %%\n\n", st.names[best], 100 * sv[best]))
    DA._print_vector(io, SimLev.RVector(Float64[DA._rround(100 * v, 1) for v in sv]; names = st.names))
    cands = DA._strs(x["candidates"])
    first_ = vec(x["simulation"]["choice"][1, :])
    cnt = [count(==(j), first_) for j in eachindex(cands)]
    print(io, "\nWahl im ersten Schritt: ", cands[something(SimLev._which_max(Float64.(cnt)), 0)], "\n")
    nothing
end

"""
Gezeichnete Gitterwerte (seit 1.6.7, im Kern research_vec op 55 Art 13): von min(goal / 20, start_value / 2) bis
max(3 goal, 2 start_value), bei goal <= 0 am Startwert (start_value / 20 bis 3 start_value); nur Werte > 0; ohne Wert
im Ausschnitt alle > 0.
"""
function _goal_keep(g, goal, start_value)
    o = SimLev.SignalsCore.research_vec(55, Float64.(g), Float64[13, length(g), goal, start_value], length(g))   # im Kern
    return findall(==(1), o)
end

"`plot.SimLevGoalPlan` (SVG): optimale Kandidatenwahl je Periode und Vermögen (log10)."
function _plot_goalplan(x)
    g = DA._f64(x["grid"]); goal = Float64(x["goal"])
    keep = _goal_keep(g, goal, Float64(x["start_value"]))
    P = x["policy"][:, keep]
    K = length(DA._strs(x["candidates"])); H = Int(x["horizon"])
    pal = _ana_ramp(["#2C6E9B", "#F2E9DC", "#B5562B"], max(K, 1))
    lg = log10.(g[keep])
    s = _AnaSvg(900, 520)
    yr = isempty(lg) ? (0.0, 1.0) : (minimum(lg), maximum(lg))
    p = _ana_panel(s, 0, 0, 800, 520, (0.5, H + 0.5), yr; title = "Optimale Wahl je Zeit und Vermögen",
                   xlab = "Periode", ylab = "Vermögen (log10)", xticks = collect(1:H))
    for t in 1:H, (q, y) in enumerate(lg)
        lo = q == 1 ? y : (lg[q-1] + y) / 2; hi = q == length(lg) ? y : (lg[q+1] + y) / 2
        _ana_rect(s, p, t - 0.5, lo, t + 0.5, hi; fill = pal[clamp(P[t, q], 1, length(pal))])
    end
    goal > 0 && _ana_hline(s, p, log10(goal); col = "#000", dash = "5,4")
    sv = Float64(x["start_value"])
    sv > 0 && _ana_hline(s, p, log10(sv); col = "#555555", dash = "2,3")   # seit 1.6.7: Startwert als Marke
    _ana_legend(s, p, DA._strs(x["candidates"]), pal; x = 800.0, y = 50.0, box = true)
    # gezeichnete Zellen: Periode, Vermögen (Gitterwert, nicht log10), gewählter Kandidat (Nummer und Name)
    cands = DA._strs(x["candidates"])
    nq = length(keep)
    per = Int[t for t in 1:H for _ in 1:nq]
    ch = Int[Int(P[t, q]) for t in 1:H for q in 1:nq]
    gk = g[keep]   # einmal (bis 1.6.3 je Zelle neu angelegt)
    data = SimLev.RList("policy" => SimLev.RFrame("period" => per, "wealth" => Float64[gk[q] for _ in 1:H for q in 1:nq],
                                                  "choice" => ch, "candidate" => String[cands[clamp(c, 1, K)] for c in ch]))
    return (_ana_svg_done(s), data)
end

function __init__()
    SimLev.register_print!("SimLevGoalPlan", _print_goalplan)
    SimLev.register_plot!("SimLevGoalPlan", SimLev._plot_method(_plot_goalplan, "SimLevGoalPlan"))
end

end # module
