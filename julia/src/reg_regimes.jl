# Regimes – Gegenstück zu r/R/reg_regimes.R und python/simlev/_reg_regimes.py
#
#   regime_hmm()     schätzt K Marktphasen aus den Periodenrenditen einer oder
#                    mehrerer Reihen (Gauss'sches Hidden-Markov-Modell, Baum-Welch,
#                    mehrere Startwerte); gefilterte und geglättete
#                    Wahrscheinlichkeiten sowie der Viterbi-Pfad
#   regime_states()  legt die Regime auf einen Tageskalender (Standard: gefiltert,
#                    verzögert; Parameter aus der ganzen Schätzhistorie)
module Regimes

import ..SimLev
using ..SimLev: _which_max   # reg_util.jl (seit 1.6.1 eine Fassung)
using ..SimLev: _grid_lines!, _grid_svg
using Dates
using ..SimLev: chk_msg, chk_stop   # ipr_pruefen.jl (seit 1.6.5)

export regime_hmm, regime_states

const _NA = SimLev.NA
const RFrame = SimLev.RFrame
const RList = SimLev.RList
const RVector = SimLev.RVector
const NamedMat = SimLev.NamedMat

_D() = SimLev.Dependence
_fmat(X) = SimLev.Dependence._fmat(X)
_fvec(x) = SimLev.Dependence._fvec(x)

"""
Baum-Welch-EM des Gauss'schen HMM aus einem Startwert (`.hmm_em`).

`X`: Matrix Perioden × Spalten; `k`: Anzahl Zustände; `init`: NamedTuple
`(mu, S, A)` (mu k × Spalten, S Vektor von k Kovarianzmatrizen, A
Übergangsmatrix k × k), Startverteilung gleichverteilt; `max_iter`, `tol`:
Höchstzahl Iterationen und relative Abbruchschranke (Abbruch, wenn sich die
Log-Likelihood um weniger als `tol * (1 + |logL|)` ändert); `ridge`: Matrix,
die jeder Kovarianzmatrix im M-Schritt zugeschlagen wird. Liefert
`(mu, S, A, p0, ll, filtered, smoothed, lB, iter)`; ll, filtered, smoothed und
lB zu den gelieferten (zuletzt geschätzten) Parametern.
"""
function _hmm_em(X, k, init, max_iter, tol, ridge)
    # E- und M-Schritte im Kern (core/slk_reg_research.h, hmm_em; bis 1.4.3 hier in Julia); ein Fehler dort
    # verwirft wie in R den Startwert (regime_hmm fängt ihn ab)
    ni = trunc(Int, max_iter)                     # max_iter = 0: nur der E-Schritt zum Startwert
    ni < 0 && error("argument of length 0")       # R: seq_len(max_iter) scheitert
    r = SimLev.DependenceCore.hmm_em(_fmat(X), Int(k), init.mu, init.S, init.A, ni, Float64(tol), _fmat(ridge))
    r === nothing && error(chk_msg("m.hmm_em"))
    return r
end

"""
HMM-Startwert aus einer Einteilung `cl` der Perioden in k Gruppen (`.hmm_init_cl`):
Mittelwert und Kovarianz (plus `ridge`) je Gruppe, Übergangsmatrix 0.9 auf der
Diagonale, Rest gleich verteilt.
"""
_hmm_init_cl(X, cl, k, ridge) = _hmm_init_kern(X, Float64.(collect(cl)), k, 0, ridge)

"""Startwert im Kern (`core/slk_reg_research.h`, `hmm_init`, reg_hmm_init; bis 1.6.6 hier): Mittelwert
(leere Klasse NaN) und Kovarianz (unter zwei Zeilen NA) plus `ridge` je Klasse, Übergangsmatrix; `cl = nothing`:
Klassen aus der Rangeinteilung von `_hmm_init_rank`. `nothing`, wenn die Einteilung scheitert."""
function _hmm_init_kern(X, cl, k, win, ridge)
    X = _fmat(X)
    Tn, d = size(X)
    k = Int(k)
    rid = zeros(d, d) .+ (ridge isa Number ? Float64(ridge) : _fmat(ridge))   # wie cov .+ ridge (Zahl oder Matrix)
    x = vcat(vec(X), cl === nothing ? Float64[] : cl, vec(rid))
    xi = Vector{Float64}(x); o = Vector{Float64}(undef, k * d + d * d * k + k * k + 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_reg_hmm_init(xi, length(xi), Float64(Tn), Float64(d), Float64(k),
                                                        Float64(win), Float64(cl === nothing ? 1 : 0), o, length(o)))
    o[k * d + d * d * k + k * k + 1] != 0 && return nothing
    mu = reshape(o[1:k * d], k, d)
    S = [reshape(o[k * d + (j - 1) * d * d .+ (1:d * d)], d, d) for j in 1:k]
    A = reshape(o[k * d + d * d * k .+ (1:k * k)], k, k)
    (mu = mu, S = S, A = A)
end

"""
Deterministischer HMM-Startwert (`.hmm_init_rank`): Rangeinteilung einer
rollierenden Volatilität (Wurzel des gleitenden Mittelwerts von `rowSums(X^2)`
über `win` Perioden; fehlende Anfangswerte = Median) in k gleich große Gruppen
(`cut(rank(vol), k)`), daraus `_hmm_init_cl`.
"""
function _hmm_init_rank(X, k, win, ridge)
    r = _hmm_init_kern(X, nothing, k, win, ridge)
    r === nothing || return r
    # ohne endliche Volatilität ranken alle Perioden in ihrer Reihenfolge (R rank mit na.last); Klassen cut(1:n, k) seit
    # 1.7.0 im Kern (ind_cut_seq); scheitert cut (k < 2), kommt die Meldung von cut wie bisher
    n = size(_fmat(X), 1)
    cl = Vector{Float64}(undef, n + 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_ind_cut_seq(Float64(n), Float64(k), cl, length(cl)))
    cl[n + 1] != 0 && _D()._cut_n(collect(1.0:n), Int(k))
    _hmm_init_cl(X, Int[Int(v) for v in cl[1:n]], k, ridge)
end

"`stats::cov2cor` (über RStats, mit R's Warnung)."
_cov2cor(V) = _fmat(SimLev.RStats.cov2cor(_fmat(V)))

"""Datumsvektor (Date, DateTime oder Text wie R Date/character), keine Zahl, kein Faktor, nicht leer
(R `regime_states`)."""
function _e4_dates(@nospecialize(dv), fn)
    dv isa RVector && (dv = dv.values)
    isd(v) = v isa Union{Date,DateTime,AbstractString} || v === missing
    ok = !(dv isa SimLev.RFmt.RFactor) && (dv isa Union{Date,DateTime,AbstractString} ||
         (dv isa AbstractVector && !(dv isa AbstractMatrix) && !isempty(dv) && all(isd, dv) &&
          # nur fehlende Werte: gültig, wenn der Vektor als Datum oder Text getypt ist (seit 1.6.4; R
          # as.Date(c(NA, NA))); ein ungetyptes [missing] bleibt abgelehnt
          ((nonmissingtype(eltype(dv)) !== Union{} && nonmissingtype(eltype(dv)) <: Union{Date,DateTime,AbstractString}) ||
           !all(v -> v === missing, dv))))
    ok || SimLev.chk_stop("e4.daten", fn)
    return dv
end

function _isint_scalar(k)
    k isa AbstractVector && (length(k) == 1 ? (k = k[1]) : return false)
    (k isa Real && !(k isa Bool)) || return false
    kf = Float64(k)
    isfinite(kf) && kf == Float64(SimLev.RFmt.r_round(kf)) && kf >= 2
end

"""
    regime_hmm(data, columns; k = 2, frequency = "week", n_start = 5, max_iter = 5000,
               tol = 1e-7, seed = 1)

Hidden-Markov-Modell für Marktregime.

Gauß'sches HMM mit `k` Zuständen (eigener Mittelwert und eigene Kovarianzmatrix je Zustand) auf den
Periodenrenditen der Spalten, geschätzt mit dem Baum-Welch-Algorithmus aus mehreren Startwerten. Die Zustände
werden nach Volatilität sortiert (Zustand 1 = ruhigster; bei mehreren Spalten nach der Wurzel der mittleren Varianz
über die Spalten, bei Gleichstand in der Reihenfolge der Schätzung). Für Handelsregeln und bedingte Analysen sind die
**gefilterten** Wahrscheinlichkeiten maßgeblich - sie nutzen bei gegebenen Parametern nur Daten bis zum
jeweiligen Zeitpunkt (die Parameter selbst sind auf der ganzen Historie geschätzt);
geglättete Wahrscheinlichkeiten und der Viterbi-Pfad verwenden die ganze Historie und dienen nur der
Beschreibung.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Date oder umwandelbar) und den Kursspalten (Niveaus, keine
  Renditen); fehlende Kurse werden fortgeschrieben. Das Argument `data` von `plot()` wird nicht verwendet.
- `columns`: Zeichenvektor der Kursspalten (eine oder mehrere; bei mehreren ein multivariates Modell mit
  Kovarianzmatrix je Zustand).
- `k`: Anzahl Zustände (ganze Zahl >= 2, Standard 2); es werden mindestens `k * max(50, 5 * d)` Perioden benötigt
  (d = Zahl der Spalten; seit 1.7.0, bis 1.6.6 `50 * k`), sonst Abbruch. Kommen weniger als 10 Datenwerte (Perioden
  mal Spalten) auf einen Parameter, erscheint eine Warnung. Spalten ohne Schwankung (z. B. konstante Kurse) sind ein Fehler.
  Seit 1.6.4 höchstens 10^8.
- `frequency`: Periodenlänge der Renditen: `"week"` (Standard, ISO-Wochen), `"day"` oder `"month"`. Bei
  `"day"` entfallen Tage, an denen alle Renditen 0 sind (z. B. fortgeschriebene Wochenenden).
  Seit 1.6.6: bei `"day"` nur gemeinsame Handelstage aller Anlagen (Attribut `filled` aus
  `series_align()`, ohne `filled` die Regel der Indikatoren; fehlende Kurse zählen nicht); die Rendite reicht bis zum
  vorigen gemeinsamen Handelstag (wie `calendar = "intersect"`). Bis 1.6.5 jede Zeile mit Nullrenditen an den
  Feiertagen einzelner Anlagen.
- `n_start`: Anzahl Startwerte (ganze Zahl, Standard 5): der erste aus Quantilen einer rollierenden
  Volatilität (ist sie nirgends bestimmbar, aus `k` gleich langen aufeinanderfolgenden Zeitabschnitten), die
  übrigen zufällig; es zählt das Ergebnis mit der höchsten Log-Likelihood.
  Seit 1.6.4 höchstens 10^8.
- `max_iter`, `tol`: Höchstzahl Baum-Welch-Iterationen je Start (Standard 5000, bis 1.7.0 300) und relative
  Abbruchschranke: Abbruch, wenn sich die Log-Likelihood um weniger als `tol * (1 + |logL|)` ändert (Standard 1e-7).
  Seit 1.6.4 max_iter eine ganze Zahl von 0 bis 10^8, tol eine Zahl ≥ 0.
- `seed`: Startwert (Standard 1) für die zufälligen Startzuordnungen (nur bei `n_start > 1`). Mit Startwert
  (ganze Zahl, |seed| < 2^53) ist das Ergebnis reproduzierbar und der Zufallszustand von SimLev bleibt
  unverändert; mit `nothing` wird genau einmal ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe
  `simlev_seed()`), wiederholte Aufrufe liefern dann verschiedene Ergebnisse. `Random.seed!()` wirkt nicht.

# Rückgabe
Objekt der Klasse `SimLevHMM`, eine Liste mit

- `transition`: Übergangsmatrix k x k (Zeile = von, Spalte = nach; Namen `Z1`, ..., `Zk`).
- `means`: Matrix Zustand x Spalte: mittlere Log-Rendite, annualisiert (mal `ppy`), in Prozent p. a.
- `volatility`: Matrix Zustand x Spalte: Volatilität, annualisiert (mal √(ppy)), in Prozent p. a.
- `correlation`: Liste der Korrelationsmatrizen je Zustand.
- `filtered`, `smoothed`: Matrizen Perioden x Zustand der gefilterten bzw. geglätteten Wahrscheinlichkeiten
  (Anteil).
- `viterbi`: wahrscheinlichster Zustandspfad (ganze Zahlen 1 bis k).
- `dates`: Perioden-Enddaten (eine je Zeile von `filtered`).
- `columns`, `k`, `frequency`: Einstellungen.
- `loglik`, `bic`: Log-Likelihood und BIC zu den gelieferten Parametern (nach dem letzten M-Schritt neu
  berechnet, ebenso `filtered` und `smoothed`).
- `loglik_1`, `bic_1`: Log-Likelihood und BIC des Modells mit einem Zustand (seit 1.7.0): eine Normalverteilung mit
  Mittelwert und Kovarianz der Daten (plus Ridge-Zuschlag), d + d(d + 1)/2 Parameter. Ist `bic_1` kleiner als
  `bic`, erscheint ein Hinweis: nach BIC zeigen die Daten dann keine Regime, die Zustände können Scheinphasen sein.
- `iterations`, `converged`, `n_failed`: Baum-Welch-Schritte des gewählten Starts, ob die Abbruchschranke erreicht
  wurde (seit 1.7.0 auch, wenn sie genau im letzten erlaubten Schritt erfüllt war; sonst Warnung) und Zahl der
  verworfenen Startwerte. Mit dem Standard max_iter = 5000 (seit 1.7.1) erreichten in einer Simulationsstudie (nur
  simulierte Daten, 250 bis 2 500 Perioden, Reihen mit und ohne Regime) alle Schätzungen die Schranke, mit 300 bei
  Reihen ohne Regime nur rund 60 bis 85 %.
- `initial`: Startverteilung der Zustände (Anteile).
- `duration`: erwartete Dauer je Zustand in Perioden, 1 / (1 - p_jj).
- `ppy`: Perioden je Jahr, geschätzt als (Anzahl Perioden - 1) / (Zeitspanne in Tagen / 365.25).
- `share`: mittlere geglättete Wahrscheinlichkeit je Zustand (Anteil).

`print()` fasst die Zustände zusammen, `plot()` zeichnet die gefilterte Wahrscheinlichkeit des unruhigsten
Zustands.

# Details
Eingabe ist ein Tabelle (RFrame) mit Kursniveaus; geschätzt wird auf den Log-Renditen von Periodenende zu
Periodenende. Die Zustände werden danach mit `regime_states()` auf einen Tageskalender gelegt, z. B. als
Signal oder als Bedingung für `regime_subset()` und `dependence_analysis()`.

# Quellen und Abweichungen
Angelehnt an Hamilton (1989): gefilterte Wahrscheinlichkeiten wie im Hamilton-Filter; abweichend: Gauß'sches
HMM ohne autoregressiven Teil (eigener Mittelwert und eigene Kovarianzmatrix je Zustand), geschätzt mit dem
EM-Verfahren nach Baum u. a. (1970) statt durch numerische Maximierung der Likelihood.
Vorwärts-Rückwärts-Rekursion mit Skalierung, Neuschätzung der Startverteilung und Viterbi-Pfad nach Rabiner
(1989) bzw. Viterbi (1967); BIC nach Schwarz (1978) mit k - 1 + k(k - 1) + kd + kd(d + 1)/2 Parametern. Eigene
Festlegungen von SimLev: Ridge-Zuschlag auf die Kovarianzmatrizen, Startwerte aus einer Rangeinteilung der
rollierenden Volatilität und zufälligen Zuordnungen, Sortierung der Zustände nach Volatilität. Anwendung auf
Regime-Allokation wie bei Nystrup u. a. (2015); abweichend werden die Parameter einmal auf der ganzen Historie
geschätzt (dort adaptiv), die gefilterten Wahrscheinlichkeiten sind also nur bei gegebenen Parametern frei von
Zukunftsinformation.

# Literatur
Hamilton, J. D. (1989), A new approach to the economic analysis of nonstationary time series and the business
cycle, Econometrica 57(2), 357-384, doi:10.2307/1912559; Baum, L. E., Petrie, T., Soules, G. & Weiss, N.
(1970), Annals of Mathematical Statistics 41(1), 164-171, doi:10.1214/aoms/1177697196; Rabiner, L. R. (1989),
A tutorial on hidden Markov models and selected applications in speech recognition, Proceedings of the IEEE
77(2), 257-286, doi:10.1109/5.18626; Viterbi, A. J. (1967), IEEE Transactions on Information Theory 13(2),
260-269, doi:10.1109/TIT.1967.1054010; Schwarz, G. (1978), Estimating the dimension of a model, Annals of
Statistics 6(2), 461-464, doi:10.1214/aos/1176344136; Nystrup, P., Hansen, B. W., Madsen, H. & Lindström, E.
(2015), Regime-based versus static asset allocation: Letting the data speak, Journal of Portfolio Management
42(1), 103-109, doi:10.3905/jpm.2015.42.1.103.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 2920
d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1))
vol = repeat([fill(0.006, 500); fill(0.02, 200)], 5)[1:n]   # ruhig / turbulent
d["aktien"] = 100 .* exp.(cumsum(2e-4 .+ vol .* randn(rng, n)))
hmm = regime_hmm(d, "aktien"; k = 2)
println(hmm["volatility"])
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Spalte ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs oder
Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.

# Grenzen (seit 1.7.1)
Zeigen die Daten keine Regime, ist die Likelihood flach: `loglik` und die Zustände hängen dann vom Start ab;
maßgeblich ist der Vergleich mit `bic_1`. Seit 1.7.1 wird ein Zustand, der in einem Schritt weniger Gewicht als d + 1
Perioden trägt, in diesem Schritt nicht neu geschätzt, und jede Varianz eines Zustands ist mindestens 1/1000 der
Varianz der Daten (Volatilität mindestens rund 3 % der Daten); bis 1.7.0 konnte ein Zustand auf eine einzelne Periode
zusammenfallen, und ein Ausreißer in der letzten Periode führte oft zum Abbruch („Schätzung fehlgeschlagen“). Ein
einzelner Ausreißer kann weiterhin als eigener Zustand erscheinen und den BIC zu Regimen kippen. Ausreißer-Grenze in
einer Simulationsstudie (nur simulierte Daten; normalverteilte Renditen ohne Regime, ein Wert auf Mittelwert plus m
Standardabweichungen gesetzt): Bei 250 Perioden meldet der BIC ab m = 7 fast immer Regime, darunter in keinem Lauf;
bei 1 250 Perioden ab m = 8. In der ersten Periode liegt die Grenze eine Stufe tiefer (m = 6 bzw. 7), und der zweite
Zustand umfasst dort oft nur diese Periode (Anteil 1/T), auch unterhalb der Grenze. Bei dicken Rändern (t-Verteilung
mit 5 Freiheitsgraden) oder GARCH(1,1)-Volatilität ohne Regime meldet der BIC-Vergleich meist Phasen, bei 250 / 500 /
1 250 / 2 500 Perioden in 34 / 71 / 100 / 100 % (t) bzw. 23 / 56 / 98 / 100 % (GARCH) der Läufe; die Zustände sind
dann Phasen hoher und niedriger Schwankung, keine getrennten Regime. Schwache Regime (Volatilität 2 % und 3 % je
Periode) erkennt der BIC erst mit vielen Perioden: in 1 / 5 / 38 / 91 % der Läufe.
"""
function regime_hmm(data, columns; k = 2, frequency = ("week", "day", "month"), n_start = 5, max_iter = 5000,
                    tol = 1e-7, seed = 1)
    D = _D()
    frequency = D._match_arg(frequency, ("week", "day", "month"); fn = "regime_hmm", arg = "frequency")
    fn = "regime_hmm"                                          # seit 1.6.4 vor der Rechnung
    (!D._e4_isfactor(k) && _isint_scalar(k)) || error(chk_msg("c.m_regime_hmm"))   # seit 1.6.4 ohne Wert
    SimLev.chk_max(SimLev.chk_scalar(k), SimLev.SL_MAX_N, fn, "k")
    columns = D._e4_names(columns, fn, "columns")
    D._e4_data(data, columns, fn)
    data = SimLev.as_rframe(data)
    n_start = D._e4_count(n_start, fn, "n_start")
    max_iter = D._e4_count(max_iter, fn, "max_iter"; lo = 0)
    tol = SimLev.chk_num1(tol, fn, "tol"; lo = 0)
    k = Int(Float64(k isa AbstractVector ? k[1] : k))
    rd = D._dep_returns(data, columns, nothing, frequency)
    X = reduce(hcat, [_fvec(rd[c]) for c in columns])
    Tn, d = size(X)
    # seit 1.7.0 Mindestzahl k * max(50, 5 * Spalten) Perioden (bis 1.6.6 50 * k), Zahl der Parameter und Merker
    # "weniger als 10 Datenwerte je Parameter" im Kern (hmm_mindest, reg_hmm_mindest)
    mz = Vector{Float64}(undef, 3)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_reg_hmm_mindest(Float64(Tn), Float64(d), Float64(k), mz, length(mz)))
    Tn < mz[1] && chk_stop("m.regime_hmm", Tn, Int(mz[1]))
    SimLev.flach_stop(fn, X, columns)            # seit 1.7.0 die eine Prüfung (Standardabweichung <= 1e-10)
    mz[3] == 1 && @warn SimLev.chk_msg("c.hmm_parameter", fn, Int(mz[2]), Tn, d)
    dd = D._days(rd["date"])
    ppy = SimLev.SLib.kal_ppy(Vector{Float64}(dd), nothing, 0)   # seit 1.7.0 im Kern: (Tn - 1) / Spanne in Jahren
    # ridge diag(1e-10 + 1e-6 mittlere Varianz) und Fenster max(4, round(ppy / 12)) im Kern (hmm_prep, reg_hmm_prep;
    # bis 1.6.6 hier); seit 1.7.0 dazu loglik und BIC des Modells mit einem Zustand (Vergleich ohne Regime)
    xp = Vector{Float64}(vec(_fmat(X))); pr = Vector{Float64}(undef, d * d + 3)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_reg_hmm_prep(xp, length(xp), Float64(Tn), Float64(d), Float64(ppy), pr,
                                                        length(pr)))
    ridge = reshape(pr[1:d * d], d, d)
    win = pr[d * d + 1]
    rs = n_start >= 2 ? SimLev.SLib.main_stream(seed, "regime_hmm") : nothing   # Hauptstrom, nur bei Zufallsstarts
    inits = Any[]
    for s in 1:Int(n_start)
        if s == 1
            push!(inits, _hmm_init_rank(X, k, win, ridge))
        else
            cl = Vector{Int}(SimLev.SLib.sample(k, Tn; replace = true, stream = rs))
            push!(inits, _hmm_init_cl(X, cl, k, ridge))
        end
    end
    fits = Any[]
    n_failed = 0
    for i in inits
        f = try
            _hmm_em(X, k, i, max_iter, tol, ridge)
        catch e
            e isa InterruptException && rethrow()
            nothing
        end
        f === nothing ? (n_failed += 1) : push!(fits, f)   # seit 1.6.5
    end
    isempty(fits) && chk_stop("c.m_regime_hmm_3")
    xw = Float64[Float64(v) for v in Float64[fi.ll for fi in fits]]; ow = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_reg_which_max(xw, length(xw), ow, length(ow)))
    j = Int(ow[1])                                   # bester Start im Kern seit 1.7.0
    f = fits[j > 0 ? j : nothing]
    converged = f.abbruch == 1                  # seit 1.7.0 aus dem Abbruchmerker (bis 1.6.6 iter < max_iter)
    converged || @warn SimLev.chk_msg("c.hmm_grenze", fn, Int(max_iter))
    # Ordnung nach Volatilität (stabil) und Kennzahlen im Kern (hmm_order, reg_hmm_order; bis 1.6.6 hier)
    xs = vcat(vec(f.mu), (vec(s) for s in f.S)..., vec(f.A), f.p0, vec(f.smoothed))
    xh = Vector{Float64}(xs); ho = Vector{Float64}(undef, k + k * k + 2 * k * d + 3 * k + 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_reg_hmm_order(xh, length(xh), Float64(Tn), Float64(d), Float64(k),
                                                         Float64(ppy), Float64(f.ll), ho, length(ho)))
    o = Int.(ho[1:k]); h = k + k * k
    A = reshape(ho[k .+ (1:k * k)], k, k); S = f.S[o]
    # Viterbi-Pfad aus lB, log(A) und log(p0) im Kern (seit 1.7.0, reg_viterbi; NA/NaN: rs.viterbi_na)
    xv = Float64[Float64(v) for v in vcat(vec(f.lB[:, o]), vec(A), f.p0[o])]; vo = Vector{Float64}(undef, Tn + 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_reg_viterbi(xv, length(xv), Float64(Tn), Float64(k), vo, length(vo)))
    vo[Tn + 1] != 0 && SimLev.chk_stop("rs.viterbi_na", fn)
    path = Int[Int(v) for v in vo[1:Tn]]
    zn = ["Z$j" for j in 1:k]
    bic = ho[h + 2 * k * d + 2 * k + 1]
    # seit 1.7.0: Hinweis, wenn das Modell mit einem Zustand nach BIC besser ist
    pr[d * d + 3] < bic && _D().message(chk_msg("c.hmm_ein_zustand", fn, pr[d * d + 3], bic, k))
    out = RList(; class = ["SimLevHMM"])
    out["transition"] = NamedMat(A; rownames = zn, colnames = zn)
    out["means"] = NamedMat(reshape(ho[h .+ (1:k * d)], k, d); rownames = zn, colnames = columns)
    out["volatility"] = NamedMat(reshape(ho[h + k * d .+ (1:k * d)], k, d); rownames = zn, colnames = columns)
    out["correlation"] = Any[NamedMat(_cov2cor(s); rownames = columns, colnames = columns) for s in S]
    out["filtered"] = f.filtered[:, o]
    out["smoothed"] = f.smoothed[:, o]
    out["viterbi"] = path
    out["dates"] = collect(rd["date"])
    out["columns"] = columns
    out["k"] = k
    out["loglik"] = f.ll
    out["bic"] = bic
    out["loglik_1"] = pr[d * d + 2]             # seit 1.7.0
    out["bic_1"] = pr[d * d + 3]
    out["initial"] = RVector(ho[h + 2 * k * d + k .+ (1:k)]; names = zn)
    out["duration"] = RVector(ho[h + 2 * k * d .+ (1:k)]; names = zn)
    out["frequency"] = frequency
    out["ppy"] = ppy
    out["share"] = ho[h + 2 * k * d + 2 * k + 1 .+ (1:k)]
    out["iterations"] = Int(f.iter)            # seit 1.6.5
    out["converged"] = converged
    out["n_failed"] = n_failed
    out
end

function _print_hmm(io::IO, x)
    D = _D()
    k = Int(x["k"])
    print(io, D._sprintf("Hidden-Markov-Modell: %d Zustände auf %s (%s), %d Perioden, logL %.1f, BIC %.1f", k,
                         join(x["columns"], ", "), x["frequency"], length(x["dates"]), x["loglik"], x["bic"]) * "\n\n")
    mu = _fmat(x["means"]); vo = _fmat(x["volatility"]); share = _fvec(x["share"]); dur = _fvec(x["duration"])
    for j in 1:k
        print(io, D._sprintf("  Z%d: Anteil %.0f %%, erwartete Dauer %.1f Perioden, Rendite %s %% p. a., Vola %s %%", j,
                             100 * share[j], dur[j], join(D._sprintf_vec("%.1f", mu[j, :]), "/"),
                             join(D._sprintf_vec("%.1f", vo[j, :]), "/")) * "\n")
    end
    if haskey(x, "iterations")                 # seit 1.6.5: Schritte der Schätzung
        nf = Int(x["n_failed"])
        print(io, D._sprintf("  Schritte: %d%s%s", Int(x["iterations"]), x["converged"] === true ? "" : " (Grenze erreicht)",
                             nf > 0 ? D._sprintf(", %d Startwert(e) verworfen", nf) : "") * "\n")
    end
    if haskey(x, "bic_1")                      # seit 1.7.0: Vergleich mit dem Modell ohne Regime
        print(io, D._sprintf("  Ohne Regime (ein Zustand): logL %.1f, BIC %.1f%s", x["loglik_1"], x["bic_1"],
                             x["bic_1"] < x["bic"] ? " - nach BIC besser" : "") * "\n")
    end
    print(io, "\nÜbergangsmatrix\n")
    T = x["transition"]
    D._ln(io, D._print_matrix(D._r_round(_fmat(T), 3), T.rownames, T.colnames))
    F = _fmat(x["filtered"])
    last = F[size(F, 1), :]
    print(io, D._sprintf("\nAktueller Zustand (gefiltert): Z%d mit %.0f %%", _which_max(last), 100 * D._rmax(last)) * "\n")
    nothing
end

function _plot_hmm(x; data = nothing, width = 900, height = 380)   # data: wie R angenommen, ungenutzt
    D = _D()
    k = Int(x["k"])
    top = _fmat(x["filtered"])[:, k]
    data = SimLev.RList("filtered" => SimLev.RFrame("date" => collect(Date, x["dates"]), "probability" => top))
    svg = _grid_svg(["p"], _ -> ((c, box) -> _grid_lines!(c, box, [(D._days(x["dates"]), top, "#B5562B", "P(Z$k | bis t)")];
                                                       ylim = (0.0, 1.0), hline = [(0.5, "grey")], dates = true,
                                                       ylabel = "P(Z$k | bis t)",
                                                       title = "Gefilterte Wahrscheinlichkeit des unruhigsten Zustands (Z$k)"));
                width = width, height = height)
    return (svg, data)
end

"""
    regime_states(x, dates; type = "filtered", output = "state", state_prob = x["k"], lag = 1)

Regime auf einen Tageskalender legen.

Ordnet jedem Tag den Zustand bzw. die Wahrscheinlichkeit zu, die zum Ende der letzten abgeschlossenen Periode
(plus `lag` Tage) bekannt war. Mit `type = "filtered"` (Standard) nutzt jeder Wert nur Renditen bis zum jeweiligen Periodenende. Die
Parameter des Modells (Mittelwerte, Kovarianzen, Übergangsmatrix) schätzt `regime_hmm()` aber aus der ganzen
Historie: frei von Zukunftsinformation ist das Ergebnis nur für Tage nach dem Ende der Schätzdaten (für einen
Backtest das Modell auf einem früheren Abschnitt schätzen). Bis 1.6.6 versprach die Hilfe das ohne Einschränkung.

# Argumente
- `x`: Objekt der Klasse `SimLevHMM` aus `regime_hmm()`.
- `dates`: Zieldaten: Date-Vektor (oder umwandelbar) oder Tabelle (RFrame) mit Spalte `date`, z. B. derselbe
  Datensatz wie in `regime_hmm()`.
- `type`: `"filtered"` (Standard), `"smoothed"` oder `"viterbi"` (die beiden letzten nutzen die ganze Historie
  - nur zur Beschreibung; es erscheint eine Warnung).
- `output`: `"state"` (Standard: Nummer 1 bis k des wahrscheinlichsten Zustands bzw. Viterbi-Zustand) oder
  `"probability"` (Wahrscheinlichkeit von `state_prob` als Anteil; nicht mit `type = "viterbi"`).
- `state_prob`: Zustandsnummer (1 bis k) für `output = "probability"`; Standard `x["k"]`, der unruhigste
  Zustand.
  Seit 1.6.4 eine ganze Zahl von 1 bis k.
- `lag`: Verzögerung in Kalendertagen (Standard 1): Der Wert einer Periode gilt ab Periodenende + `lag` Tage;
  0 = schon am Periodenende.
  Seit 1.6.4 eine ganze Zahl ≥ 0.

# Rückgabe
Vektor mit einem Wert je Datum in `dates`: ganze Zahlen (Zustand) bzw. Wahrscheinlichkeiten als Anteil; `NA`
vor dem ersten Periodenende + `lag`.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 2920
d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1))
vol = repeat([fill(0.006, 500); fill(0.02, 200)], 5)[1:n]
d["aktien"] = 100 .* exp.(cumsum(2e-4 .+ vol .* randn(rng, n)))
hmm = regime_hmm(d, "aktien"; k = 2)
s = regime_states(hmm, d)
println(count(isequal(2), s))
```
"""
function regime_states(x, dates; type = ("filtered", "smoothed", "viterbi"), output = ("state", "probability"),
                       state_prob = nothing, lag = 1)
    D = _D()
    type = D._match_arg(type, ("filtered", "smoothed", "viterbi"); fn = "regime_states", arg = "type")
    output = D._match_arg(output, ("state", "probability"); fn = "regime_states", arg = "output")
    fn = "regime_states"                                       # seit 1.6.4 vor der Rechnung
    SimLev.inherits(x, "SimLevHMM") || SimLev.chk_stop("klasse", fn, "x", "regime_hmm()")
    state_prob === nothing && (state_prob = x["k"])
    dates isa RFrame && SimLev.chk_cols(dates, ["date"], fn)
    _e4_dates(dates isa RFrame ? dates["date"] : dates, fn)
    state_prob = SimLev.chk_int1(state_prob, fn, "state_prob"; lo = 1, hi = x["k"])
    lag = SimLev.chk_int1(lag, fn, "lag"; lo = 0)
    type != "filtered" && @warn chk_msg("c.m_regime_states")
    src = D._is_frame(dates) ? D._as_frame(dates)["date"] : dates
    d = D._to_date(src isa AbstractVector ? src : [src], "regime_states: dates")
    P = type == "filtered" ? x["filtered"] : type == "smoothed" ? x["smoothed"] : nothing
    prob = output == "probability"
    prob && P === nothing && chk_stop("c.m_regime_states_2")
    # Auswahl im Kern (regime_pick, reg_regime_pick; bis 1.6.6 hier): Wert der letzten Periode mit Ende + lag <= Tag,
    # Zustand als erstes Maximum der Zeile (max.col "first"); NA davor und bei fehlendem Datum
    M = P === nothing ? reshape(Float64[ismissing(v) ? _NA : Float64(v) for v in x["viterbi"]], :, 1) : _fmat(P)
    dv = Float64.(D._days(collect(d)))
    ref = Float64.(D._days(x["dates"]))
    nd = length(dv)
    art = !prob && P !== nothing ? 1 : 0
    xm = Vector{Float64}(vcat(vec(M), ref, dv)); r = Vector{Float64}(undef, nd + 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_reg_regime_pick(xm, length(xm), Float64(length(ref)), Float64(size(M, 2)),
                                                           Float64(nd), Float64(art),
                                                           Float64(prob ? Int(state_prob) : 1), Float64(lag), r,
                                                           length(r)))
    prob && return r[1:nd]
    Union{Missing,Int}[isnan(v) ? missing : Int(v) for v in r[1:nd]]
end

function __init__()
    SimLev.register_print!("SimLevHMM", _print_hmm)
    SimLev.register_plot!("SimLevHMM", SimLev._plot_method(_plot_hmm, "SimLevHMM"))
end

include("pz_reg.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
end # module
