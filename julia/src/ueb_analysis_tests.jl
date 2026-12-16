# AnalysisTests – Gegenstück zu r/R/ind_analysis_tests.R und python/simlev/_ind_analysis_tests.py
#
#   signal_analysis()    Vorwärtsrenditen je Signalbereich (Regressogramm)
#   sharpe_test()        Unterschied zweier Sharpe Ratios (Ledoit & Wolf 2008)
#   overfit_reality_check()      White (2000) Reality Check und Hansen (2005) SPA
#   sharpe_min_track_record()   Mindestlänge einer Historie (Bailey & López de Prado 2012)
#   result_heatmap()     annualisierte (reale) Renditen je Startjahr und Haltedauer

"`is.numeric(x) && is.null(dim(x))`."
# seit 1.7.0 nur Vektoren mit Zahlentyp (auch mit missing): ein Vector{Any} ist wie eine Liste in R und ein
# Objektfeld in Python keine Renditereihe (Meldung wie dort; 1.6.5 bis 1.6.6 als Zahlen gelesen)
_is_num_vector(x) = DA._isnum_el(x) ||
                    (x isa AbstractVector && nonmissingtype(eltype(x)) <: Real && !(nonmissingtype(eltype(x)) <: Bool))

"Periodenrenditen aus Ergebnis, data.frame oder Vektor (`.ret_from`): `RList(r, date)`."
function _ret_from(x, frequency, inflation = nothing)
    x = SimLev.as_rframe(x)
    _is_num_vector(x) && return SimLev.RList("r" => DA._f64(x isa AbstractVector ? x : [x]), "date" => nothing)
    s = DA._da_series(x, "x")
    inflation === nothing || (s = DA._da_deflate(s, inflation))
    if frequency == "day"
        keep = vcat(true, .!s.filled[2:end])
        d = s.date[keep]; v = s.value[keep]
    else
        e = SimLev.SLib.kal_period_last(Vector{Float64}(s.date), frequency)   # seit 1.7.0 im Kern
        d = s.date[e]; v = s.value[e]
    end
    SimLev.RList("r" => DA._ratio_m1(v), "date" => DA._dates(d[2:end]), "lvl" => v, "ldate" => DA._dates(d))
end

# ═══════════════════════════════════════════════════════════════════════════
# sharpe_test
# ═══════════════════════════════════════════════════════════════════════════

_mat(r) = Matrix{Float64}(r isa SimLev.NamedMat ? r.data : r)

"Hauptstrom."
_main_stream(seed, fn) = SimLev.SLib.main_stream(seed, fn)

"benchmark: Zahl, Zahlenvektor oder ein einzelner Name (R: numerisch oder Text der Länge 1, kein Faktor)."
function _bench_ok(b)
    b isa AbstractString && return true
    v = b isa SimLev.RVector ? b.values : b isa Union{AbstractVector,Tuple} ? collect(Any, b) : Any[b]
    b isa AbstractMatrix && return false
    isempty(v) && return false
    length(v) == 1 && v[1] isa AbstractString && return true
    return all(e -> e isa Real && !(e isa Bool), v)
end
_ppy_default(frequency) = Dict("day" => 252.0, "week" => 52.0, "month" => 12.0)[frequency]

const _SHARPE_NAMES = ["sharpe_x", "sharpe_y", "difference", "se", "z", "p_value", "ci_low", "ci_high", "n"]

"""
    sharpe_test(x, y; frequency = ["week", "day", "month"], method = ["hac", "bootstrap"],
                B = 2000, block = nothing, ppy = nothing, seed = nothing, studentize = true, kernel = nothing,
                prewhiten = nothing)

Test auf gleiche Sharpe Ratios (Ledoit & Wolf 2008).

Prüft, ob sich die Sharpe Ratios zweier Strategien unterscheiden, mit Standardfehlern für autokorrelierte,
heteroskedastische und schwer verteilte Renditen (Ledoit & Wolf 2008; bei Volatilitätsclustern zusammen mit höherer
Sharpe Ratio nicht verlässlich, siehe Wahl des Verfahrens): mit der Delta-Methode und Newey-West-Kovarianz (`"hac"`)
oder einem Block-Bootstrap der Renditepaare (`"bootstrap"`, seit 1.6.5 studentisiert und zirkulär). Der klassische
Jobson-Korkie-Test unterstellt Normalverteilung und unabhängige Renditen und ist für Finanzdaten zu optimistisch.

# Argumente
- `x`, `y`: Zwei Renditequellen derselben Art (nicht mischen, sonst Fehler):

  - numerische Vektoren einfacher Periodenrenditen als Anteil (0.01 = 1 %), gleich lang und zeitgleich; Paare
    mit einem nicht endlichen Wert werden entfernt;
  - `SimLevResult` aus `simulation()` (verwendet wird der um Ein- und Auszahlungen bereinigte Wertindex aus
    `result_index()`; bei `"day"` ohne aufgefüllte Tage) oder `data.frame` mit Spalte `date` und einer
    Wertspalte (`value`, sonst die erste numerische Spalte; Niveaus, keine Renditen). Daraus werden Renditen
    von Periodenende zu Periodenende der `frequency` gebildet und nur gemeinsame Perioden-Enddaten verwendet.
- `frequency`: Periodenlänge: `"week"` (Standard, ISO-Wochen), `"day"` oder `"month"`. Bei Vektor-Eingabe
  bestimmt sie nur den Standardwert von `ppy`.
- `method`: "hac" (Standard): Delta-Methode mit HAC-Kovarianz (Standard Newey-West, Bartlett-Kern, Lag ⌊4
  (T/100)^(2/9)⌋; siehe kernel, prewhiten); "bootstrap": seit 1.6.5 studentisierter zirkulärer Block-Bootstrap der
  Renditepaare nach Ledoit & Wolf (2008, Abschnitt 3.2.2, siehe studentize und Details); mit studentize = `false`
  stationärer Block-Bootstrap wie bis 1.6.4 (Standardfehler = Standardabweichung der Bootstrap-Differenzen, p-Wert =
  Anteil der Wiederholungen mit |d^* - d| ≥ |d|, Intervall = 2.5- und 97.5-%-Quantil der Bootstrap-Differenzen).
- `B`: Anzahl Bootstrap-Wiederholungen (ganze Zahl, Standard 2000); nur bei `method = "bootstrap"`.
  Seit 1.6.4 höchstens 10^8.
- `block`: Blocklänge in Perioden: mit studentize = `true` die feste Länge b der Blöcke des zirkulären
  Block-Bootstraps (ganze Zahl), sonst die mittlere Blocklänge des stationären Bootstraps (geometrisch verteilte
  Blocklängen, Blöcke laufen zyklisch über das Ende); `nothing` (Standard) = max(2, round(T^(1/3))) mit T = Anzahl
  Renditepaare. Nur bei method = "bootstrap".
  Seit 1.6.4 eine Zahl ≥ 1. Mit studentize = `true` seit 1.6.5 höchstens T/4: die Block-Kovarianz Ψ* braucht
  mindestens 4 Blöcke (l = floor(T/b) ≥ 4, sonst Fehler; bei weniger Blöcken ist sie singulär und p-Wert und
  Intervall sind unbrauchbar). Die Güte des Tests sinkt schon vorher mit wachsender Blocklänge; T/4 ist nur die
  Mindestbedingung.
- `ppy`: Perioden je Jahr für die Annualisierung. `nothing` (Standard) = bei Vektoren 252 (`"day"`), 52
  (`"week"`) bzw. 12 (`"month"`); bei Ergebnissen und Tabelle (RFrame) aus den gemeinsamen Daten geschätzt:
  (Anzahl Perioden - 1) / (Zeitspanne in Tagen / 365.25).
  Seit 1.6.4 eine Zahl > 0.
- `seed`: Startwert für den Bootstrap (Standard `nothing`). Mit Startwert (ganze Zahl, |seed| < 2^53) ist das
  Ergebnis reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird genau
  einmal ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte Aufrufe
  liefern dann verschiedene Ergebnisse. `Random.seed!()` wirkt nicht.
- `studentize`: Logisch (seit 1.6.5, Standard `true`): bei method = "bootstrap" der studentisierte zirkuläre
  Block-Bootstrap nach Ledoit & Wolf (2008); `false` = der nicht studentisierte stationäre Block-Bootstrap bis 1.6.4
  (bitgleich). Von `studentize = false` wird abgeraten (siehe Wahl des Verfahrens).
- `kernel`: Kern der HAC-Kovarianz (seit 1.6.5): "bartlett" (Lag ⌊4 (T/100)^(2/9)⌋) oder "qs" (Quadratic Spectral mit
  automatischer Bandbreite S_T = 1.3221 (α(2) T)^(1/5) nach Andrews 1991 aus AR(1)-Näherungen je Moment). `nothing`
  (Standard) = "bartlett" bei method = "hac" (bitgleich zu 1.6.4 außer 142), "qs" beim studentisierten Bootstrap
  (Standardfehler der Ausgangsstichprobe wie bei Ledoit & Wolf 2008). Die automatische Bandbreite hängt seit 1.7.1
  nicht von der Maßeinheit der Renditen ab: jede Momentreihe geht mit dem Gewicht 1/s_a^4 ein (s_a^2
  Innovationsvarianz ihrer AR(1)-Näherung), also α(2) = Σ_a 4 ρ_a^2/(1 - ρ_a)^8 / Σ_a (1 - ρ_a)^-4. Bis 1.7.0 und im
  R-Paket PeerPerformance (`sharpeTesting`) ist das Gewicht 1; dort hängt das Ergebnis leicht von der Einheit ab
  (Anteil oder Prozent; z um bis etwa 0,07).
- `prewhiten`: Logisch (seit 1.6.5): Prewhitening mit einem VAR(1) nach Andrews & Monahan (1992). `nothing` (Standard)
  = `false` bei method = "hac", `true` beim studentisierten Bootstrap. Außer bei Bartlett ohne Prewhitening
  (Newey-West wie bisher) rechnet SimLev den Schätzer von Ledoit & Wolf (2008, Abschnitt 3.1) mit dem Faktor T/(T -
  4). Seit 1.7.1 schätzt SimLev das VAR(1) auf je Moment normierten Momenten und prüft die Singularität dort, also
  unabhängig von der Maßeinheit (bis 1.7.0 brach es schon bei Streuungen je Periode um 1e-6 ab).

# Rückgabe
Benannter numerischer Vektor: `sharpe_x`, `sharpe_y` (Sharpe Ratios p. a.), `difference` (`sharpe_x -
sharpe_y`, p. a.), `se` (Standardfehler der Differenz, p. a.), `z` (`difference / se`), `p_value` (zweiseitig,
Anteil), `ci_low`, `ci_high` (95-%-Intervall der Differenz, p. a.) und `n` (Anzahl verwendeter Renditepaare).

# Details
Fertige Simulationen lassen sich direkt vergleichen: `x` und `y` dürfen Ergebnisse von `simulation()` sein.
Die Sharpe Ratio ist hier Mittelwert / Standardabweichung der Periodenrenditen, ohne Abzug eines risikolosen
Zinses, annualisiert mit √(ppy).

Mindestens 10 gemeinsame Renditepaare sind nötig, und keine der beiden Reihen darf die Varianz 0 haben (sonst
Fehler). Identische Reihen ergeben `difference = 0`, `se = 0`, `z = 0` und `p_value = 1`.

Studentisierter Bootstrap (Standard bei method = "bootstrap" seit 1.6.5, Ledoit & Wolf 2008, Abschnitt 3.2.2 und
Bemerkung 3.2): Δ = μ_x/σ_x - μ_y/σ_y; Standardfehler s(Δ) = √(∇f' Ψ ∇f / T) (Gl. 5) mit der HAC-Kovarianz der Momente
(r_x, r_y, r_x^2, r_y^2); Teststatistik d = |Δ| / s(Δ). Je Wiederholung m werden Blöcke der festen Länge b mit
gleichverteiltem Start zyklisch gezogen; der Standardfehler der Stichprobe ist s(Δ^*_m) aus Ψ^* = l^-1 Σ_j ζ_j ζ_j',
ζ_j = b^(-1/2) Σ_{t=1..b} y^*_{(j-1)b+t}, l = ⌊T/b⌋ (Gl. 8), d^*_m = |Δ^*_m - Δ| / s(Δ^*_m). p-Wert (#{d^*_m ≥ d} +
1)/(B + 1) (Gl. 9), Intervall Δ ± z^*_0.95 s(Δ) mit dem 95-%-Quantil der d^*_m (Gl. 7); se ist s(Δ), z = difference /
se. Die Blocklänge wählt SimLev nicht datenabhängig (die Kalibrierung von Ledoit & Wolf, Algorithmus 3.1, ist nicht
umgesetzt).

# Literatur
Ledoit, O. & Wolf, M. (2008), Robust performance hypothesis testing with the Sharpe ratio, Journal of
Empirical Finance 15(5), 850-859.
Andrews, D. W. K. (1991), Heteroskedasticity and autocorrelation consistent covariance matrix estimation, Econometrica
59(3), 817-858. Andrews, D. W. K. & Monahan, J. C. (1992), An improved heteroskedasticity and autocorrelation
consistent covariance matrix estimator, Econometrica 60(4), 953-966.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["a"] = 100 .* cumprod(1 .+ 4e-4 .+ 0.01 .* randn(rng, n))
d["b"] = 100 .* cumprod(1 .+ 2e-4 .+ 0.01 .* randn(rng, n))
println(sharpe_test(RFrame("date" => d["date"], "a" => d["a"]), RFrame("date" => d["date"], "b" => d["b"])))
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Reihe mit Standardabweichung höchstens 1e-10 je Periode gilt wie bei den übrigen Sharpe-Funktionen als ohne
Schwankung; die Sharpe Ratio ist dann nicht definiert (Abbruch; bis 1.6.6 nur bei Varianz genau 0).

# Wahl des Verfahrens und entartete Fälle (seit 1.7.0, Zahlen seit 1.7.1)
Gemessen in einer Studie mit simulierten Renditen (echte Märkte nicht geprüft; 120 bis 1250 Perioden, Sharpe Ratio 0,1
je Periode, je Zelle 10 000 Läufe, nominal 5 Prozent): Der Standard `method = "hac"` (Delta-Methode mit Newey-West)
lehnte die Nullhypothese gleicher Sharpe Ratios bei unabhängigen Renditen (normal, t-verteilt, schief) in 5,0 bis 7,3
Prozent der Läufe ab (bei 120 Perioden 6,0 bis 7,3, ab 250 Perioden höchstens 5,9 Prozent), bei Autokorrelation (AR(1)
0,2) und Volatilitätsclustern (GARCH) in 5,8 bis 8,1 Prozent (GARCH mit t-Schocks 7,3 bis 7,5 Prozent bei jeder
Länge). Nicht verlässlich ist er bei Volatilitätsclustern zusammen mit höherer Sharpe Ratio: mit GARCH-Renditen (alpha
+ beta = 0,975) und einer Sharpe Ratio ab etwa 0,2 je Periode (bei Wochenrenditen etwa 1,4 p. a., bei Tagesrenditen
etwa 3,2 p. a.) deckte das 95-Prozent-Intervall den wahren Unterschied nur in 80 bis 89 Prozent der Fälle; bei 0,3 je
Periode lehnte er in 15 bis 17 Prozent der Läufe ab. Mehr Daten helfen dort nicht (1250 Perioden waren schlechter als
250). Bei 0,1 je Periode und kleinem Unterschied lag die Überdeckung bei 91 bis 93 Prozent. Der studentisierte
Bootstrap (`method = "bootstrap"`, Ledoit & Wolf 2008) lag bei GARCH mit t-Schocks bei 4,3 bis 6,2 Prozent (0,1 je
Periode) bzw. 10 bis 14 Prozent (0,3 je Periode); bei 120 Perioden lehnte er mit der Standard-Blocklänge eher zu
selten ab (3,4 bis 4,3 Prozent). Er ist deutlich langsamer (mit B = 999 in der Studie 60- bis 140-mal) und nur mit
`seed` wiederholbar; bei Volatilitätsclustern ist er dem Standard vorzuziehen. Die Delta-Methode mit `kernel = "qs"`
und `prewhiten = true` lag bei 4,9 bis 6,2 (unabhängig) bzw. 5,0 bis 7,2 Prozent (abhängig). Der nicht studentisierte
Bootstrap (`studentize = false`) deckte in keiner Zelle besser ab als der Standard (Überdeckung 90,3 bis 94,4 Prozent,
Fehlalarm 5,2 bis 9,0 Prozent; gemessen bis 500 Perioden); von ihm wird abgeraten. Identische Reihen und proportionale
Reihen (`y = c * x` mit `c > 0`, bis auf die Rundung; relativ höchstens 1e-12 je Wert) haben dieselbe Sharpe Ratio;
der Test ist dann entartet und liefert Differenz 0, `se = 0`, `z = 0` und `p_value = 1` (proportionale Reihen mit
Hinweis; bis 1.6.6 NaN, in Python ein Abbruch).
"""
function sharpe_test(x, y; frequency = ["week", "day", "month"], method = ["hac", "bootstrap"], B = 2000,
                     block = nothing, ppy = nothing, seed = nothing, studentize = true, kernel = nothing,
                     prewhiten = nothing)
    SimLev.DataPrep._e5_match_arg(frequency, ("week", "day", "month"), "sharpe_test", "frequency")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    SimLev.DataPrep._e5_match_arg(method, ("hac", "bootstrap"), "sharpe_test", "method")
    frequency = DA._match_arg(frequency, ["week", "day", "month"])
    method = DA._match_arg(method, ["hac", "bootstrap"])
    # seit 1.6.4: B, block, ppy und seed vor der Rechnung; Tabellen nur als RFrame
    B = SimLev.chk_int1(B, "sharpe_test", "B")
    SimLev.chk_max(B, SimLev.SL_MAX_N, "sharpe_test", "B")   # seit 1.6.4 (wie n)
    block = SimLev.chk_num1(block, "sharpe_test", "block"; lo = 1, null_ok = true)
    ppy = SimLev.chk_num1(ppy, "sharpe_test", "ppy"; lo = 0, lo_open = true, null_ok = true)
    seed = SimLev.chk_scalar(seed)
    seed === nothing || SimLev.SLib.check_seed(seed, "sharpe_test")
    # seit 1.6.5: studentisierter zirkulärer Block-Bootstrap (Standard), Kern und Prewhitening
    studentize = SimLev.chk_bool1(studentize, "sharpe_test", "studentize")
    kernel = SimLev.chk_scalar(kernel)
    kernel === nothing || SimLev.DataPrep._e5_match_arg(kernel, ("bartlett", "qs"), "sharpe_test", "kernel")
    prewhiten = SimLev.chk_scalar(prewhiten)
    prewhiten === nothing || (prewhiten = SimLev.chk_bool1(prewhiten, "sharpe_test", "prewhiten"))
    stud = method == "bootstrap" && studentize
    kernel = kernel === nothing ? (stud ? "qs" : "bartlett") : String(kernel)
    prewhiten = prewhiten === nothing ? stud : prewhiten
    stud && block !== nothing && block != trunc(block) && SimLev.chk_stop("b2b.st_block_ganz", "sharpe_test")
    _no_list(x, "x"); _no_list(y, "y")
    a = _ret_from(x, frequency); b = _ret_from(y, frequency)
    (a["date"] === nothing) != (b["date"] === nothing) &&
        DA._stop(SimLev.chk_msg("b2b.m_sharpe_test"))
    if a["date"] !== nothing
        # seit 1.6.5: erst die gemeinsamen Perioden-Enddaten, dann die Renditen zwischen ihnen
        la = DA._days(a["ldate"]); lb = DA._days(b["ldate"])
        sb = Set(lb)
        cl = unique([v for v in la if v in sb])
        sc = Set(cl)
        nskip = length(setdiff(Set(la), sc)) + length(setdiff(Set(lb), sc))
        nskip > 0 && DA._message(SimLev.chk_msg("b2.st_luecke", "sharpe_test", nskip))
        va = Float64.(a["lvl"])[DA._match(cl, la)]; vb = Float64.(b["lvl"])[DA._match(cl, lb)]
        m = length(cl)
        ra = DA._ratio_m1(va)                                           # seit 1.7.0 im Kern (ueb_ratio_m1)
        rb = DA._ratio_m1(vb)
        common = cl[2:end]
        # seit 1.7.0: ppy aus den gemeinsamen Enddaten im Kern (sl_kal_ppy, Regel 0); ohne gemeinsame Enddaten die
        # Rohwarnungen von R's range() (bis 1.6.6 hier Abbruch „reducing over an empty collection“)
        if ppy === nothing && isempty(common)
            @warn "no non-missing arguments to min; returning Inf"
            @warn "no non-missing arguments to max; returning -Inf"
        end
        day = Vector{Float64}(common)
    else
        length(a["r"]) != length(b["r"]) &&
            DA._stop(SimLev.chk_msg("m.sharpe_test", length(a["r"]), length(b["r"])))
        ra = a["r"]; rb = b["r"]
        ppy === nothing && (ppy = _ppy_default(frequency))
        day = Float64[]
    end
    ok = isfinite.(ra) .& isfinite.(rb)
    ra = Vector{Float64}(ra[ok]); rb = Vector{Float64}(rb[ok]); Tn = length(ra)
    Tn < 10 && DA._stop(SimLev.chk_msg("m.sharpe_test_2", Tn))
    # seit 1.7.0 im Kern (sharpe_delta, sharpe_boot in core/slk_por_research.h; bis 1.6.6 hier mit einem Kernaufruf je
    # Wiederholung), wie R
    par = Float64[ppy === nothing ? SimLev.NA : Float64(ppy), method == "bootstrap" ? 1 : 0, stud ? 1 : 0,
                  kernel == "qs" ? 2 : 1, prewhiten ? 1 : 0, block === nothing ? SimLev.NA : Float64(block), 1, 1]
    out, aux, info = SimLev.DependenceCore.sharpe_delta(ra, rb, day, par)
    code = Int(info[3]); flags = Int(info[4])
    (code == 1 || code == 2) && DA._stop(SimLev.chk_msg("b2b.m_sharpe_test_2", code == 1 ? "x" : "y"))
    code == 3 && SimLev.chk_stop("b2b.st_prewhiten", "sharpe_test")
    code == 4 && SimLev.chk_stop("b2b.st_bandbreite", "sharpe_test")
    flags & 2 != 0 && @warn "NaNs produced"
    code == 5 && SimLev.chk_stop("b2.st_block", "sharpe_test", Tn)
    code == 6 && SimLev.chk_stop("pf2.st_bloecke", "sharpe_test", Tn ÷ 4, Tn)
    flags & 4 != 0 && DA._message(SimLev.chk_msg("k.sharpe_prop"))   # seit 1.7.0: proportionale Reihen (p = 1)
    info[2] != 0 && return SimLev.RVector(out; names = _SHARPE_NAMES)
    S = _main_stream(seed, "sharpe_test")
    bo = SimLev.DependenceCore.sharpe_boot(ra, rb, vcat(Float64[stud ? 1 : 0, info[1], B, 1], aux), S)
    bo[10] > 0 && SimLev.chk_stop("b2.st_var0", "sharpe_test", Int(bo[10]), Int(B))
    SimLev.RVector(bo[1:9]; names = _SHARPE_NAMES)
end

# ═══════════════════════════════════════════════════════════════════════════
# overfit_reality_check
# ═══════════════════════════════════════════════════════════════════════════

"""
    overfit_reality_check(x; benchmark = nothing, B = 999, block = nothing,
                  frequency = ["week", "day", "month"], dates = nothing, seed = nothing)

White Reality Check und Hansen-SPA-Test.

Prüft, ob die beste von K Strategien (z. B. alle Punkte einer Parametersuche) eine Benchmark mehr als zufällig
schlägt, unter Berücksichtigung, dass die beste aus vielen gewählt wurde. Der SPA-Test (Hansen 2005) ist
weniger empfindlich gegen schlechte, irrelevante Strategien als der Reality Check (White 2000). Beide mit
stationärem Block-Bootstrap der Ueberrenditen d_t,k = r_t,k - b_t.

Die SPA-Statistik der Daten ist mit ω_k studentisiert, der Streuung von √T d̄_k, geschätzt mit dem Kernschätzer, der
zum stationären Bootstrap passt (seit 1.6.6; Autokovarianz zum Lag i mit Gewicht (1 - i/T) ρ^i + (i/T) ρ^(T-i), ρ = 1
- 1/block; Politis & Romano 1994; Kernschätzer wie in Python arch). Seit 1.7.1 ist auch jede Bootstrap-Wiederholung
mit ihrer eigenen Streuung ω*_k studentisiert (derselbe Kernschätzer auf der gezogenen Reihe; ein Kandidat ohne
Schwankung in der gezogenen Reihe zählt in dieser Wiederholung nicht). Das weicht bewusst von Hansen (2005) ab, der
ω_k der Daten für alle Wiederholungen nimmt: Mit Blöcken länger als eine Periode ist ω_k verrauscht und im Mittel zu
klein, und die SPA lehnte ohne echten Vorteil zu oft ab (die Simulation der Quelle nutzt Blocklänge 1). Gemessen nur
mit simulierten Daten (echte Märkte sind nicht geprüft; Renditen ohne Vorteil, `B = 499`, Standardblock, Anteil `p_spa
< 0.05`, dieselben Datensätze vor und nach 1.7.1): normalverteilt mit 50 Strategien und 250 Perioden 5,2 % (bis 1.7.0
10,5 %), mit 120 Perioden 5,8 % (14,7 %), mit 10 Strategien und 250 Perioden 5,8 % (7,9 %; je 4000 Datensätze), mit 25
zusätzlichen deutlich schlechteren Strategien 4,3 % (8,6 %), GARCH(1,1) mit t-Schocks 4,8 % (8,9 %; je 2000), 200
Strategien 6,5 % (600 Datensätze). Preis: etwas weniger Trennschärfe – einen Vorteil, den ein Test mit bekannter
Verteilung ohne Vorteil in 80 % der Fälle findet, fand die SPA in 74,6 % statt 81,2 % (normal) bzw. 76,4 % statt 82,2
% (GARCH-t) der Datensätze (50 Strategien, 250 Perioden, je 500) – und gut die doppelte Rechenzeit (50 Strategien, 250
Perioden, `B = 499`: 0,07 statt 0,03 s). Der Reality Check (`p_rc`) ist unverändert. Bis 1.6.5 kam ω_k aus der
Standardabweichung derselben B Bootstrap-Mittel, aus denen auch der p-Wert gezählt wird; die SPA-p-Werte schwankten
dadurch mit `seed` etwa doppelt so stark wie bei arch und änderten sich mit 1.6.6 (der Reality Check nicht).

Trennschärfe des Reality Checks bei unruhigen Daten: Er ist nicht studentisiert, Strategien mit zufällig großer
Schwankung bestimmen sein Maximum. Unter GARCH(1,1) mit t-Schocks (50 Strategien, nur simulierte Daten) fand er einen
Vorteil, den ein Test mit bekannter Verteilung ohne Vorteil in rund 80 % der Fälle findet, nur in 53, 58 bzw. 63 % der
Datensätze (120, 250, 500 Perioden; die SPA seit 1.7.1 in 76 % bei 250 Perioden). Bei unruhigen Daten ist `p_spa`
vorzuziehen.

# Argumente
- `x`: Renditequelle:

  - `SimLevParamSearch` aus `param_search()` mit gespeicherten Renditen (`keep_returns = "day"`); verwendet
    werden `x["returns"]` (tägliche Renditen je Punkt, Spalten `p<id>`) und `x["dates"]`;
  - numerische Matrix oder Tabelle (RFrame) nur aus numerischen Spalten (ohne Datumsspalte): Zeilen =
    Perioden, Spalten = Strategien, einfache Renditen als Anteil (0.01 = 1 %); ohne Spaltennamen heißen die
    Spalten `p1`, `p2`, ...

  Spalten ohne endlichen Wert werden verworfen, danach alle Zeilen mit einem fehlenden Wert. Bei `print()`:
  Objekt der Klasse `SimLevRealityCheck`.
- `benchmark`: Vergleich: `nothing` (Standard) = Rendite 0; eine einzelne Zahl oder Zeichenkette =
  Spaltennummer bzw. -name in `x` (nach dem Verwerfen leerer Spalten), diese Spalte wird aus den Kandidaten
  entfernt; ein numerischer Vektor (Länge > 1) = Benchmark-Renditen als Anteil mit genau einem Wert je Periode
  nach Aggregation und Entfernen unvollständiger Zeilen.
  Seit 1.6.4 eine Spaltennummer als ganze Zahl, kein Faktor.
- `B`: Anzahl Bootstrap-Wiederholungen (ganze Zahl, Standard 999).
  Seit 1.6.4 höchstens 10^8.
- `block`: Mittlere Blocklänge des stationären Bootstraps in Perioden (geometrisch verteilte Blocklängen,
  zyklisch); `nothing` (Standard) = `max(2, round(T^(1/3)))` mit T = Anzahl Perioden.
  Seit 1.6.4 eine Zahl ≥ 1.
- `frequency`: Periodenlänge: `"week"` (Standard), `"day"` oder `"month"`. Mit Datum (bei `SimLevParamSearch`
  immer, bei Matrizen über `dates`) werden die Renditen geometrisch zu ISO-Wochen bzw. Kalendermonaten
  verkettet; ohne Datum wird nicht aggregiert, die Zeilen gelten dann als Perioden.
- `dates`: Datum je Zeile von `x` (Date oder umwandelbar), nur bei Matrix-Eingabe für die Aggregation;
  `nothing` (Standard) = keine Aggregation. Bei `SimLevParamSearch` wird `x["dates"]` verwendet.
- `seed`: Startwert (Standard `nothing`). Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis
  reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird genau einmal ein
  Startwert aus dem Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte Aufrufe liefern
  dann verschiedene Ergebnisse. `Random.seed!()` wirkt nicht.

# Rückgabe
Objekt der Klasse `SimLevRealityCheck`, eine Liste mit `p_rc` (p-Wert Reality Check), `p_spa` (p-Wert SPA,
konsistente Variante), `p_spa_lower`, `p_spa_upper` (untere und obere SPA-Variante), `best` (Name der Spalte
mit der höchsten mittleren Überrendite), `mean_excess` (benannter Vektor: mittlere Überrendite je Periode
gegenüber `benchmark`, Anteil, nicht annualisiert), `n` (Anzahl Perioden), `k` (Anzahl Kandidaten) und `B`.
Kleiner p-Wert = die beste Strategie schlägt die Benchmark auch nach Berücksichtigung der Auswahl.

# Details
Eingabe ist eine Parametersuche oder eine Renditematrix mit einer Spalte je Strategie. Mehrere fertige
Simulationen (Liste von `SimLevResult`) werden vorher zu einer Matrix zusammengefasst, z. B. mit
`sapply(liste, function(r) { v <- result_index(r)\$value; v[-1] / v[-length(v)] - 1 })` (gleicher Kalender
aller Läufe vorausgesetzt; Datum dazu `result_index(liste[[1]])\$date[-1]`), siehe Beispiel.

# Literatur
White, H. (2000), A reality check for data snooping, Econometrica 68(5); Hansen, P. R. (2005), A test for
superior predictive ability, Journal of Business & Economic Statistics 23(4).

# Beispiel
```julia
using SimLev, Random
R = 0.01 .* randn(MersenneTwister(4), 800, 10); R[:, 2] .+= 0.003   # eine Strategie mit echter Überrendite
println(overfit_reality_check(R; B = 200, frequency = "day", seed = 1))
```
"""
function overfit_reality_check(x; benchmark = nothing, B = 999, block = nothing, frequency = ["week", "day", "month"],
                       dates = nothing, seed = nothing)
    SimLev.DataPrep._e5_match_arg(frequency, ("week", "day", "month"), "overfit_reality_check", "frequency")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    frequency = DA._match_arg(frequency, ["week", "day", "month"])
    # seit 1.6.4: benchmark nur Zahl(en) oder ein Name, Spaltennummer ganz; B, block, seed vorab; x nicht als
    # NamedTuple/Dict (R: Liste)
    benchmark === nothing || _bench_ok(benchmark) || SimLev.chk_stop("e2.benchmark", "overfit_reality_check")
    B = SimLev.chk_int1(B, "overfit_reality_check", "B")
    SimLev.chk_max(B, SimLev.SL_MAX_N, "overfit_reality_check", "B")   # seit 1.6.4 (wie n)
    block = SimLev.chk_num1(block, "overfit_reality_check", "block"; lo = 1, null_ok = true)
    seed = SimLev.chk_scalar(seed)
    seed === nothing || SimLev.SLib.check_seed(seed, "overfit_reality_check")
    (x isa Union{NamedTuple,AbstractVector{<:Pair}} ||
     (x isa AbstractDict && !(x isa SimLev.RList && SimLev.inherits(x, "SimLevParamSearch")))) &&
        SimLev.chk_stop("ut2.of_x", "overfit_reality_check")
    rr = SimLev.Overfitting._of_returns(x, frequency, dates)
    Rf = DA._rget(rr, "R")
    R = _mat(Rf)
    cn = Rf isa SimLev.NamedMat && Rf.colnames !== nothing ? copy(Rf.colnames) :
         Rf isa SimLev.RFrame ? names(Rf) : ["p$j" for j in 1:size(R, 2)]
    if benchmark === nothing
        b = zeros(size(R, 1))
    else
        barr = benchmark isa SimLev.RVector ? benchmark.values : benchmark isa Union{AbstractVector,Tuple} ? collect(benchmark) : Any[benchmark]
        if length(barr) == 1
            e = barr[1]
            # seit 1.6.5: Nummer = Spalte der Eingabe (bei einer Suche die id); leere Spalte: Fehler
            j = if e isa AbstractString
                e in cn ? findfirst(==(e), cn) : nothing
            else
                j0 = (e isa Real && !(e isa Bool) && isfinite(Float64(e)) && Float64(e) == trunc(Float64(e))) ? Float64(e) : nothing
                cols = Float64[Float64(c) for c in (DA._rget(rr, "cols") isa SimLev.RVector ? DA._rget(rr, "cols").values : DA._rget(rr, "cols"))]
                jj = j0 === nothing ? nothing : findfirst(==(j0), cols)
                jj === nothing && j0 !== nothing && 1 <= j0 <= maximum(cols) &&
                    SimLev.chk_stop("b2.bench_leer", "overfit_reality_check")
                jj
            end
            j === nothing && SimLev.chk_stop("b2.bench_spalte", "overfit_reality_check")
            b = R[:, j]
            keepc = [i for i in 1:size(R, 2) if i != j]
            R = R[:, keepc]; cn = cn[keepc]
        else
            b = DA._f64(barr)
        end
    end
    length(b) != size(R, 1) && SimLev.chk_stop("rs.benchmark_laenge", "overfit_reality_check")
    # seit 1.6.5: Inf in der Vergleichsreihe Fehler, Perioden mit NA/NaN entfallen für alle
    any(isinf, b) && SimLev.chk_stop("b2.bench_inf", "overfit_reality_check")
    if any(isnan, b)
        okb = .!isnan.(b); R = R[okb, :]; b = b[okb]
    end
    size(R, 1) < 3 && SimLev.chk_stop("b2.rc_perioden", "overfit_reality_check")   # seit 1.6.5
    Tn, K = size(R)
    S = _main_stream(seed, "overfit_reality_check")
    if K == 0                 # kein Kandidat: wie R (Rohwarnung von max, Rohfehler von pmax; bis 1.6.6 BoundsError)
        @warn "no non-missing arguments to max; returning -Inf"
        error("no arguments")
    end
    # seit 1.7.0 im Kern (reality_check in core/slk_por_research.h; bis 1.6.6 hier mit einem Kernaufruf je
    # Wiederholung), wie R
    fbar, out = SimLev.DependenceCore.reality_check(Matrix{Float64}(R), Vector{Float64}(b),
                                                    block === nothing ? SimLev.NA : Float64(block), Int(B), S)
    jbest = Int(out[5])
    SimLev.RList("p_rc" => out[1], "p_spa" => out[2], "p_spa_lower" => out[3],
                 "p_spa_upper" => out[4], "best" => cn[jbest], "mean_excess" => SimLev.RVector(fbar; names = cn),
                 "n" => Tn, "k" => K, "B" => B; class = ["SimLevRealityCheck"])
end

"`print.SimLevRealityCheck`."
function _print_rc(io::IO, x)
    print(io, DA._sp("Reality Check und SPA: %d %s, %d Perioden, B = %d\n", Int(x["k"]),
                     Int(x["k"]) == 1 ? "Strategie" : "Strategien", Int(x["n"]), Int(x["B"])))
    print(io, DA._sp("  Beste Strategie: %s (mittlere Überrendite %.4f je Periode)\n", string(x["best"]), DA._rmax(DA._f64(x["mean_excess"]))))
    print(io, DA._sp("  p-Wert Reality Check (White):   %.3f\n  p-Wert SPA (Hansen, konsistent): %.3f  [untere %.3f, obere %.3f]\n",
                     x["p_rc"], x["p_spa"], x["p_spa_lower"], x["p_spa_upper"]))
    print(io, "  Lesart: kleiner p-Wert = die beste Strategie schlägt die Benchmark auch nach Berücksichtigung der Auswahl.\n")
    nothing
end

# ═══════════════════════════════════════════════════════════════════════════
# sharpe_min_track_record
# ═══════════════════════════════════════════════════════════════════════════

"""
    sharpe_min_track_record(x; target = 0, prob = 0.95, frequency = ["week", "day", "month"], ppy = nothing)

Mindestlänge einer Historie (Minimum Track Record Length, Bailey & López de Prado 2012).

Wie viele Perioden braucht es, um mit Wahrscheinlichkeit `prob` sagen zu können, dass die wahre Sharpe Ratio
über `target` liegt? MinTRL = 1 + (1 - γ_3 SR + (γ_4 - 1)/(4)SR^2) ((z_prob)/(SR - SR^*))^2 Dabei sind SR und
SR^* Sharpe Ratios je Periode (Mittelwert / Standardabweichung, ohne Abzug eines risikolosen Zinses), γ_3 die
Schiefe und γ_4 die Wölbung (nicht Exzess) der Renditen, geschätzt als Mittel von z^3 bzw. z^4 mit
z = (r - Mittelwert)/s und der Standardabweichung s mit Teiler T - 1 (weder Populations- noch bereinigte
Momente; der Unterschied zu den Populationsmomenten ist gering). Eingabe ist ein Renditevektor oder eine
fertige Simulation bzw. Kursreihe.

# Argumente
- `x`: Renditequelle: numerischer Vektor einfacher Periodenrenditen als Anteil (0.01 = 1 %; nicht endliche
  Werte werden entfernt), `SimLevResult` aus `simulation()` (bereinigter Wertindex aus `result_index()`) oder
  `data.frame` mit `date` und einer Wertspalte (`value`, sonst erste numerische Spalte; Niveaus). Die beiden
  letzten werden in Renditen der `frequency` umgerechnet.
  Seit 1.6.4 mindestens zwei endliche Renditen, die nicht alle gleich sind (sonst Fehler, in allen Sprachen wie
  bisher in R).
- `target`: Vergleichs-Sharpe-Ratio SR^* p. a. (Standard 0); intern durch √(ppy) geteilt.
- `prob`: Geforderte Sicherheit als Anteil (Standard 0.95 = 95 %).
  Seit 1.6.4 eine Zahl > 0 und < 1.
- `frequency`: Periodenlänge `"week"` (Standard, ISO-Wochen), `"day"` oder `"month"`: bei `SimLevResult` und
  Tabelle (RFrame) die Aggregation (Wert am Periodenende); bei Vektoren nur für den Standardwert von `ppy`.
- `ppy`: Perioden je Jahr. `nothing` (Standard) = bei Vektoren 252 (`"day"`), 52 (`"week"`) bzw. 12
  (`"month"`); sonst geschätzt als (Anzahl Renditen - 1) / (Zeitspanne in Tagen / 365.25).
  Seit 1.6.4 eine Zahl > 0.

# Rückgabe
Benannter numerischer Vektor: `sharpe` (Sharpe Ratio p. a.), `periods` (vorhandene Perioden), `needed_periods`
(MinTRL in Perioden; `Inf`, wenn die Sharpe Ratio nicht über `target` liegt), `needed_years` (`needed_periods
/ ppy`), `available_years` (`periods / ppy`) und `sufficient` (1 = `periods >= needed_periods`, sonst 0).

# Literatur
Bailey, D. H. & Lopez de Prado, M. (2012), The Sharpe ratio efficient frontier, Journal of Risk 15(2).

# Beispiel
```julia
using SimLev, Random
r = 0.002 .+ 0.02 .* randn(MersenneTwister(1), 520)   # 10 Jahre Wochenrenditen
println(sharpe_min_track_record(r; target = 0, ppy = 52))
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Reihe mit Standardabweichung höchstens 1e-10 je Periode gilt wie bei den übrigen Sharpe-Funktionen als ohne
Schwankung (Abbruch; bis 1.6.6 nur bei lauter gleichen Werten).

# Bedeutung der Länge (seit 1.7.1)
`needed_periods` ist die Länge, bei der die PSR zum Ziel `target` mit den eingesetzten Schätzwerten gerade `prob`
erreicht. Eine Historie
dieser Länge reicht deshalb nur mit etwa 50 Prozent Chance: in einer Studie mit simulierten Renditen (echte Märkte
nicht geprüft; Sharpe Ratio 0,06 bis 0,2 je Periode, `target` 0, `prob` 0,95) erreichte die Hälfte der Reihen
`sufficient` bei 0,85 bis 1,03 dieser Länge (unabhängige Renditen), vier Fünftel erst beim 1,9- bis 2,6-Fachen (bei
Autokorrelation teils mehr). Bei GARCH-Renditen mit Sharpe Ratio 0,2 je Periode meldete die Funktion schon ab etwa 0,7
dieser Länge in der Hälfte der Fälle `sufficient`, weil kurze Fenster die Sharpe Ratio überschätzen. Aus einer
Stichprobe geschätzt schwankt die Länge stark (250 Perioden bei wahrer Länge 273: 5-Prozent-Punkt das 0,25-Fache,
95-Prozent-Punkt unendlich).
"""
function sharpe_min_track_record(x; target = 0, prob = 0.95, frequency = ["week", "day", "month"], ppy = nothing)
    SimLev.DataPrep._e5_match_arg(frequency, ("week", "day", "month"), "sharpe_min_track_record", "frequency")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    frequency = DA._match_arg(frequency, ["week", "day", "month"])
    # seit 1.6.4: target endlich, prob in (0, 1), ppy > 0; Tabellen nur als RFrame
    target = SimLev.chk_num1(target, "sharpe_min_track_record", "target")
    prob = SimLev.chk_num1(prob, "sharpe_min_track_record", "prob"; lo = 0, hi = 1, lo_open = true, hi_open = true)
    ppy = SimLev.chk_num1(ppy, "sharpe_min_track_record", "ppy"; lo = 0, lo_open = true, null_ok = true)
    _no_list(x, "x")
    a = _ret_from(x, frequency)
    r = filter(isfinite, a["r"])
    # seit 1.6.4: entartete Renditen (weniger als zwei, alle gleich) sind ein Fehler wie in R (seit 1.7.0 prüft der Kern
    # die Schwankung)
    length(r) < 2 && SimLev.chk_stop("renditen_entartet", "sharpe_min_track_record")
    if ppy === nothing
        if a["date"] !== nothing
            # (length(r) - 1) / Spanne der Daten in Jahren seit 1.7.0 im Kern (ueb_ppy_dates)
            x_pd = Float64[Float64(e) for e in DA._days(a["date"])]; o_pd = Vector{Float64}(undef, 1)
            SimLev.CAbi.check(SimLev.SLib.simlev_c_ueb_ppy_dates(x_pd, length(x_pd), Float64(length(r)), o_pd,
                                                                 length(o_pd)))
            ppy = o_pd[1]
        else
            ppy = _ppy_default(frequency)
        end
    end
    ppy = Float64(ppy)
    # seit 1.7.0 im Kern (ueb_sharpe_min_track): Momente, Mindestlänge 1 + (1 - g3 sr + (g4 - 1)/4 sr^2) (z / (sr - sr0))^2
    x_mt = Vector{Float64}(Float64.(r)); o = Vector{Float64}(undef, 7)
    SimLev.DependenceCore._cabi_ctx() do cx               # Schwelle 1e-10
        SimLev.SLib.simlev_c_ueb_sharpe_min_track(x_mt, length(x_mt), Float64(target), Float64(prob), Float64(ppy), 1.0,
                                                  o, length(o), cx)
    end
    o[1] == 1 && SimLev.chk_stop("renditen_entartet", "sharpe_min_track_record")
    SimLev.RVector(o[2:7];
                   names = ["sharpe", "periods", "needed_periods", "needed_years", "available_years", "sufficient"])
end

function __init__()
    SimLev.register_print!("SimLevSignalAnalysis", _print_signal)
    SimLev.register_plot!("SimLevSignalAnalysis", SimLev._plot_method(_plot_signal, "SimLevSignalAnalysis"))
    SimLev.register_print!("SimLevRealityCheck", _print_rc)
    SimLev.register_print!("SimLevHeatmap", _print_heatmap)
    SimLev.register_plot!("SimLevHeatmap", SimLev._plot_method(_plot_heatmap, "SimLevHeatmap"))
end
