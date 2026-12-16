# Planning – Gegenstück zu r/R/pla_planning.R und python/simlev/_pla_planning.py
#
#   series_shift_return()  verschiebt historische Renditen auf eine eigene
#                          Renditeannahme (Streuung, Abhängigkeiten und
#                          Verlaufsmuster bleiben erhalten)
#   bootstrap_pooled()     stationärer Block-Bootstrap über mehrere Länder
#                          (Anarkulova, Cederburg & O'Doherty 2022)
#   portfolio_returns()    Periodenrenditen von Kandidaten-Portfolios
#   planning_goal()        dynamische Programmierung für Zielwahrscheinlich-
#                          keiten (Das, Ostrov, Radhakrishnan & Srivastav 2020)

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
    frequency = SimLev._e3_match_arg(frequency, ["year", "quarter", "month"], fn, "frequency")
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
        # seit 1.7.0 im Kern (sl_ret_target, Regel 1): Verschiebung um log1p(target / 100) / ppy - erwartete
        # Log-Rendite der Ziehung (Mittel je Land mit den Ziehungsgewichten; bis 1.6.6 Mittel aller Zeilen)
        lens = Int64[size(g_, 1) for g_ in G]
        cwv = country_weights === nothing ? nothing : DA._f64(country_weights)
        for (k, t) in tg
            Gall[:, ci[k]] = SimLev.SLib.ret_target(Gall[:, ci[k]], t, ppy, lens, cwv)
        end
    end
    # seit 1.7.0 im Kern (boo_pooled_setup): L (Standard 10 ppy), Pfadlänge, Ländergewichte / Summe
    nc = length(G)
    x_pl = Float64[Float64(v) for v in (country_weights === nothing ? Float64[] : DA._f64(country_weights))]
    lp = Vector{Float64}(undef, nc + 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_pooled_setup(
        x_pl, length(x_pl), Float64(nc), Float64(years), Float64(ppy),
        periods === nothing ? NaN : Float64(SimLev.chk_scalar(periods)), L === nothing ? NaN : Float64(L), lp, length(lp)))
    Lf = lp[1]
    nper = Int(lp[2])
    cw = lp[3:end]
    nrs = [size(g, 1) for g in G]
    nn = Int(n)
    # seit 1.6.5 im Kern (sl_pooled_draw): je Pfad und Block Land (Gewichte cw), Länge
    # 1 + rgeom(1 / L) und Startzeile, dieselben Züge in derselben Reihenfolge wie bis 1.6.4 die Schleife hier
    dc, dr = SimLev.SLib.pooled_draw(nrs, cw, Lf, nper, nn; stream = SimLev.SLib.main_stream(seed, "bootstrap_pooled"))   # Hauptstrom
    off = Int64.(vcat(0, cumsum(nrs))[1:nc])
    # seit 1.7.0 im Kern (sl_ret_pooled): Zeile off[Land] + Zeile je Periode und Pfad, Mischung mit w / sum(w) (ohne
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
