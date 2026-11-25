# Scenarios – Gegenstück zu r/R/scenarios.R und python/simlev/scenarios.py
#
#   scenario_entropy_pooling()   gewichtet Szenarien so um, dass sie eigene Annahmen
#                       ("Views") erfüllen, bei minimaler relativer Entropie
#                       (Meucci 2008, Fully Flexible Probabilities)
#   view_mean(), view_prob(), view_vol()   Bausteine für Annahmen
#   scenario_copula()  Szenarien aus t- bzw. Gauss-Copula mit empirischen
#                       Rändern, optional unter Stress
#   scenario_risk()     Portfolio-Kennzahlen auf (gewichteten) Szenarien
#   scenario_crisis()     ein Portfolio durch historische Krisenfenster
#
# `view_prob(expr, …)`: `expr` ist ein Ausdruck als Text in R-Syntax über den
# Spalten der Szenarien (z. B. "aktien < -2 & inflation > 2"), ausgewertet wie
# `Dependence._eval_condition` mit dem gemeinsamen Auswerter `SimLev.RExpr`
# (R-Syntax, Vorrang und NA-Logik wie R; freie Variablen aus `env`).
module Scenarios

import ..SimLev
using Dates
using ..SimLev: chk_msg, chk_stop   # pruefen.jl (seit 1.6.5)

export view_mean, view_prob, view_vol, view_cor, view_rank, scenario_entropy_pooling, scenario_copula, scenario_risk, scenario_crisis

const _NA = SimLev.NA
const RFrame = SimLev.RFrame
const RList = SimLev.RList
const RVector = SimLev.RVector
const NamedMat = SimLev.NamedMat

_D() = SimLev.Dependence
_fmat(X) = SimLev.Dependence._fmat(X)
_fvec(x) = SimLev.Dependence._fvec(x)
_bcs_rv(art, x, par = Float64[], nout = length(x)) = SimLev.SLib.bcs_rv(art, x, par, nout)   # research_vec op 63
# Spalte mit Zahlen (auch logisch und fehlend), kein Faktor, kein Text (view_vol auf weiteren Spalten)
_zahlenspalte(v) = !(v isa SimLev.RFmt.RFactor) && all(e -> e === missing || e === nothing || e isa Real, v)

using ..SimLev: _isnum, _cummax   # util.jl (seit 1.6.4 eine Fassung)
const _is_num_scalar = _isnum

"Zielwert einer Annahme prüfen (eine endliche Zahl, ggf. mit Bereich)."
function _view_value(value, what, lo = -Inf, hi = Inf)
    a = value === nothing ? Any[] : value isa AbstractVector || value isa Tuple ? collect(value) : Any[value]
    ok = length(a) == 1 && _is_num_scalar(a[1]) && isfinite(Float64(a[1])) && lo <= a[1] <= hi &&
         !(value isa SimLev.RFmt.RFactor)
    if !ok
        rng = (isfinite(lo) && isfinite(hi)) ? _D()._sprintf(" zwischen %g und %g", lo, hi) :
              isfinite(lo) ? _D()._sprintf(" >= %g", lo) : ""
        chk_stop("c.m_view_value", what, rng)   # seit 1.6.4 ohne Wert
    end
    value isa AbstractVector ? value[1] : value
end

const _ops = ("=", "<=", ">=")

"`.view_op` (seit 1.6.5): genau einer von \"=\", \"<=\", \">=\" (bis 1.6.4 Teilabgleich)."
function _view_op(op, fn)
    (op isa Tuple && op == _ops) && return "="
    SimLev.chk_choice(op, fn, "op", collect(_ops))
    String(op)
end

"""
    view_mean(var, value; op = "=")

Annahme an den Erwartungswert einer Spalte (Einheit der Spalte).

Bausteine für die Annahmen ("Views") von `scenario_entropy_pooling()`. Jede Funktion beschreibt nur die
Annahme; geprüft und umgesetzt wird sie erst in `scenario_entropy_pooling()` auf der Szenario-Tabelle. Werte
stehen in der Einheit der Szenario-Spalten: Bei Kursdaten sind das einfache Renditen in Prozent je Periode (-5
= -5 %), Zustandsvariablen in ihrer eigenen Einheit.

- view_mean: Erwartungswert einer Spalte (Rendite in Prozent je Periode oder Zustandsvariable in ihrer
  Einheit).
- view_prob: Wahrscheinlichkeit eines Ereignisses, als Ausdruck über die Spalten (z. B. `"aktien < -5"`).
- view_vol: Standardabweichung einer Spalte (um ihren Erwartungswert unter der Ausgangsverteilung bzw. einer
  `view_mean`-Annahme mit `op = "="` für dieselbe Spalte). Umgesetzt wird die Bedingung an das zweite Moment
  um diesen festen Wert; verschiebt sich der Mittelwert durch andere Annahmen, kann die Standardabweichung
  nach der Umgewichtung davon abweichen.
- view_cor: Korrelation zweier Spalten (seit 1.6.5, siehe `view_cor()`).
- view_rank: Rangfolge der Erwartungswerte mehrerer Spalten (seit 1.6.5, siehe `view_rank()`).

# Argumente
- `var`: Spaltenname der Szenario-Tabelle (Zeichenkette, Anlage oder Zustandsvariable).
- `value`: Zielwert: bei `view_mean` und `view_vol` in der Einheit der Spalte (bei Kursdaten Prozent je
  Periode), bei `view_prob` eine Wahrscheinlichkeit als Anteil (0.2 = 20 %). Eine endliche Zahl; bei
  `view_vol` >= 0, bei `view_prob` zwischen 0 und 1 (sonst Fehler).
- `op`: Art der Bedingung: `"="` (Standard), `"<="` oder `">="`.

# Rückgabe
Liste mit `type` (`"mean"`, `"prob"` oder `"vol"`; `view_cor`/`view_rank`: `"cor"`, `"rank"`), `var`
bzw. `expr`, `value` und `op`.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
X = RFrame("aktien" => 0.15 .+ 2 .* randn(rng, 1000), "anleihen" => 0.05 .+ 0.6 .* randn(rng, 1000))
ep = scenario_entropy_pooling(X, ["aktien", "anleihen"], [view_mean("aktien", -0.2)])
println(ep["summary"])
```
"""
view_mean(var, value, op_pos = _ops; op = op_pos) =
    (var = SimLev.chk_name1(var, "view_mean", "var"); v = _view_value(value, "view_mean"); RList("type" => "mean", "var" => var, "value" => v, "op" => _view_op(op, "view_mean")))

"""
    view_prob(expr, value; op = "=")

Annahme an die Wahrscheinlichkeit eines Ereignisses (Ausdruck in R-Syntax über die Spalten, z. B. `"aktien < -2 & inflation > 2"`).

Bausteine für die Annahmen ("Views") von `scenario_entropy_pooling()`. Jede Funktion beschreibt nur die
Annahme; geprüft und umgesetzt wird sie erst in `scenario_entropy_pooling()` auf der Szenario-Tabelle. Werte
stehen in der Einheit der Szenario-Spalten: Bei Kursdaten sind das einfache Renditen in Prozent je Periode (-5
= -5 %), Zustandsvariablen in ihrer eigenen Einheit.

- view_mean: Erwartungswert einer Spalte (Rendite in Prozent je Periode oder Zustandsvariable in ihrer
  Einheit).
- view_prob: Wahrscheinlichkeit eines Ereignisses, als Ausdruck über die Spalten (z. B. `"aktien < -5"`).
- view_vol: Standardabweichung einer Spalte (um ihren Erwartungswert unter der Ausgangsverteilung bzw. einer
  `view_mean`-Annahme mit `op = "="` für dieselbe Spalte). Umgesetzt wird die Bedingung an das zweite Moment
  um diesen festen Wert; verschiebt sich der Mittelwert durch andere Annahmen, kann die Standardabweichung
  nach der Umgewichtung davon abweichen.
- view_cor: Korrelation zweier Spalten (seit 1.6.5, siehe `view_cor()`).
- view_rank: Rangfolge der Erwartungswerte mehrerer Spalten (seit 1.6.5, siehe `view_rank()`).

# Argumente
- `expr`: Ereignis als Zeichenkette, ein R-Ausdruck über die Spaltennamen der Szenario-Tabelle, der einen
  logischen Wert je Szenario liefert (z. B. `"aktien < -5 & inflation > 3"`).
  Seit 1.6.4 in R, Python und Julia gleich im gemeinsamen Ausdrucksumfang wie die Regeltexte von
  `tactical_rules()`; auch eine Funktion der Szenario-Tabelle (Ergebnis ein Wert je Szenario).
- `value`: Zielwert: bei `view_mean` und `view_vol` in der Einheit der Spalte (bei Kursdaten Prozent je
  Periode), bei `view_prob` eine Wahrscheinlichkeit als Anteil (0.2 = 20 %). Eine endliche Zahl; bei
  `view_vol` >= 0, bei `view_prob` zwischen 0 und 1 (sonst Fehler).
- `op`: Art der Bedingung: `"="` (Standard), `"<="` oder `">="`.

# Rückgabe
Liste mit `type` (`"mean"`, `"prob"` oder `"vol"`; `view_cor`/`view_rank`: `"cor"`, `"rank"`), `var`
bzw. `expr`, `value` und `op`.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
X = RFrame("aktien" => 0.15 .+ 2 .* randn(rng, 1000), "anleihen" => 0.05 .+ 0.6 .* randn(rng, 1000))
ep = scenario_entropy_pooling(X, ["aktien", "anleihen"], [view_prob("aktien < -2", 0.15; op = ">=")])
println(ep["summary"])
```
"""
view_prob(expr, value, op_pos = _ops; op = op_pos) =
    (expr = expr isa Function ? expr : SimLev.chk_name1(expr, "view_prob", "expr"); v = _view_value(value, "view_prob", 0, 1); RList("type" => "prob", "expr" => expr, "value" => v, "op" => _view_op(op, "view_prob")))

"""
    view_vol(var, value; op = "=")

Annahme an die Standardabweichung einer Spalte (Einheit der Spalte, >= 0).

Bausteine für die Annahmen ("Views") von `scenario_entropy_pooling()`. Jede Funktion beschreibt nur die
Annahme; geprüft und umgesetzt wird sie erst in `scenario_entropy_pooling()` auf der Szenario-Tabelle. Werte
stehen in der Einheit der Szenario-Spalten: Bei Kursdaten sind das einfache Renditen in Prozent je Periode (-5
= -5 %), Zustandsvariablen in ihrer eigenen Einheit.

- view_mean: Erwartungswert einer Spalte (Rendite in Prozent je Periode oder Zustandsvariable in ihrer
  Einheit).
- view_prob: Wahrscheinlichkeit eines Ereignisses, als Ausdruck über die Spalten (z. B. `"aktien < -5"`).
- view_vol: Standardabweichung einer Spalte (um ihren Erwartungswert unter der Ausgangsverteilung bzw. einer
  `view_mean`-Annahme mit `op = "="` für dieselbe Spalte). Umgesetzt wird die Bedingung an das zweite Moment
  um diesen festen Wert; verschiebt sich der Mittelwert durch andere Annahmen, kann die Standardabweichung
  nach der Umgewichtung davon abweichen.
- view_cor: Korrelation zweier Spalten (seit 1.6.5, siehe `view_cor()`).
- view_rank: Rangfolge der Erwartungswerte mehrerer Spalten (seit 1.6.5, siehe `view_rank()`).

# Argumente
- `var`: Spaltenname der Szenario-Tabelle (Zeichenkette, Anlage oder Zustandsvariable).
- `value`: Zielwert: bei `view_mean` und `view_vol` in der Einheit der Spalte (bei Kursdaten Prozent je
  Periode), bei `view_prob` eine Wahrscheinlichkeit als Anteil (0.2 = 20 %). Eine endliche Zahl; bei
  `view_vol` >= 0, bei `view_prob` zwischen 0 und 1 (sonst Fehler).
- `op`: Art der Bedingung: `"="` (Standard), `"<="` oder `">="`.

# Rückgabe
Liste mit `type` (`"mean"`, `"prob"` oder `"vol"`; `view_cor`/`view_rank`: `"cor"`, `"rank"`), `var`
bzw. `expr`, `value` und `op`.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
X = RFrame("aktien" => 0.15 .+ 2 .* randn(rng, 1000), "anleihen" => 0.05 .+ 0.6 .* randn(rng, 1000))
ep = scenario_entropy_pooling(X, ["aktien", "anleihen"], [view_vol("anleihen", 0.8)])
println(ep["summary"])
```
"""
function view_vol(var, value, op_pos = _ops; op = op_pos)
    var = SimLev.chk_name1(var, "view_vol", "var")
    v = _view_value(value, "view_vol", 0)
    o = _view_op(op, "view_vol")
    v == 0 && SimLev.Dependence.message(SimLev.chk_msg("c.view_vol0", "view_vol"))   # seit 1.6.5
    RList("type" => "vol", "var" => var, "value" => v, "op" => o)
end

"""
    view_cor(var1, var2, value, op = "=")

Annahme an die Korrelation zweier Spalten (seit 1.6.5; Meucci 2008). Umgesetzt als Bedingung an
E[(x_1 - m_1)(x_2 - m_2)] = value · s_1 · s_2 mit festen Mitteln m und Standardabweichungen s: aus Annahmen
`view_mean`/`view_vol` mit `op = "="` für dieselbe Spalte, sonst aus der Ausgangsverteilung. Seit der Prüfrunde
1.6.5 hält `scenario_entropy_pooling()` dazu Mittel und Standardabweichung beider Spalten als
Gleichungen fest (Mittel m, zweites Moment um m gleich s²), damit die Korrelation nach der Umgewichtung die Annahme
trifft. Eigene Annahmen gehen vor: kein festes Mittel für eine Spalte mit `view_mean` oder `view_rank`, keine feste
Streuung für eine Spalte mit `view_vol`; verschieben diese Mittel oder Streuung, kann die Korrelation danach abweichen.

# Argumente
- `var1`, `var2`: zwei verschiedene Spaltennamen der Szenario-Tabelle.
- `value`: Korrelation zwischen -1 und 1.
- `op`: Art der Bedingung: `"="` (Standard), `"<="` oder `">="`.

# Rückgabe
Liste mit `type` (`"cor"`), `var` (beide Namen), `value` und `op`.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
X = RFrame("aktien" => 0.15 .+ 2 .* randn(rng, 1000), "anleihen" => 0.05 .+ 0.6 .* randn(rng, 1000))
ep = scenario_entropy_pooling(X, ["aktien", "anleihen"], [view_cor("aktien", "anleihen", -0.3)])
display(ep["summary"])
```
"""
function view_cor(var1, var2, value, op_pos = _ops; op = op_pos)
    fn = "view_cor"
    var1 = SimLev.chk_name1(var1, fn, "var1"); var2 = SimLev.chk_name1(var2, fn, "var2")
    var1 == var2 && SimLev.chk_stop("c.view_gleich", fn)
    RList("type" => "cor", "var" => [String(var1), String(var2)], "value" => _view_value(value, fn, -1, 1),
          "op" => _view_op(op, fn))
end

"""
    view_rank(vars)

Annahme an die Rangfolge der Erwartungswerte (seit 1.6.5; Meucci 2008): `vars[1] >= vars[2] >= ...`, je
benachbartes Paar eine Ungleichung an die Mittel.

# Argumente
- `vars`: mindestens zwei Spaltennamen der Szenario-Tabelle, absteigend nach Erwartungswert.

# Rückgabe
Liste mit `type` (`"rank"`), `var` (die Namen), `value` (0) und `op` (`">="`).

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
X = RFrame("aktien" => 0.15 .+ 2 .* randn(rng, 1000), "anleihen" => 0.05 .+ 0.6 .* randn(rng, 1000))
ep = scenario_entropy_pooling(X, ["aktien", "anleihen"], [view_rank(["anleihen", "aktien"])])
display(ep["summary"])
```
"""
function view_rank(vars)
    fn = "view_rank"
    vs = _D()._e4_names(vars, fn, "vars"; no_date = false)
    length(vs) < 2 && SimLev.chk_stop("c.view_rang", fn)
    RList("type" => "rank", "var" => vs, "value" => 0.0, "op" => ">=")
end

"Szenario-Tabelle aus Daten (Renditen in Prozent je Periode, Zustände verzögert) oder `as.data.frame(x)`."
function _scen_frame(x, assets, states, frequency, fn)
    D = _D()
    # seit 1.6.4 vor der Rechnung (R `.scen_frame`): Namen ohne NA, doppelte und "date", keine gemeinsame
    # Spalte; Kursdaten wie `_e4_data`, eine fertige Tabelle bzw. Matrix nur mit Zahlenspalten
    assets = D._e4_names(assets, fn, "assets")
    states = D._e4_names(states, fn, "states"; null_ok = true)
    D._e4_disjoint(assets, states, fn, "assets", "states")
    cols = states === nothing ? assets : vcat(assets, states)
    if x isa RFrame && haskey(x, "date")
        D._e4_data(x, cols, fn)
    elseif x isa RFrame
        SimLev.chk_cols(x, cols, fn)
        for k in cols
            D._e4_numcol(x, k, fn)
        end
    elseif x isa NamedMat && x.colnames !== nothing
        SimLev.chk_cols([c => nothing for c in x.colnames], cols, fn)   # seit 1.6.4 wie R (bis 1.6.3 KeyError)
    elseif !(x isa NamedMat || (x isa AbstractMatrix && all(D._e4_numscalar, x)))
        SimLev.chk_stop("e4.szenarien", fn)
    else                                                       # seit 1.6.5: Matrix ohne Namen hat V1, V2, ... (wie R)
        SimLev.chk_cols(["V$j" => nothing for j in 1:size(x, 2)], cols, fn)
    end
    if D._is_frame(x) && haskey(D._as_frame(x), "date")
        SimLev.nrow(D._as_frame(x)) < 2 && SimLev.chk_stop("e4.wenige", fn)   # seit 1.6.4 (0 oder 1 Zeile)
        rd = D._dep_returns(x, assets, states, frequency)
        for a in D._as_names(assets)
            rd[a] = _bcs_rv(5, _fvec(rd[a]))   # Renditen in Prozent (seit 1.6.7 im Kern)
        end
        ok = D._complete_rows((rd[c] for c in names(rd))...)
        count(ok) < 2 && SimLev.chk_stop("e4.wenige", fn)
        return SimLev.rows(rd, findall(ok))
    end
    S = if D._is_frame(x)
        D._as_frame(x)
    elseif x isa NamedMat && x.colnames !== nothing
        M = _fmat(x)
        RFrame((x.colnames[j] => M[:, j] for j in 1:size(M, 2))...)
    else
        M = _fmat(x)
        RFrame(("V$j" => M[:, j] for j in 1:size(M, 2))...)
    end
    for k in cols                                              # seit 1.6.5: nur endliche Werte
        all(isfinite, _fvec(S[k])) || SimLev.chk_stop("e3.werte", fn, "Spalte '$k'")
    end
    S
end

"`stats::cov2cor`."

_vget(v, k) = SimLev.Dependence._getopt(v, k)

"""
    scenario_entropy_pooling(x, assets, views; states = nothing, frequency = "week", prior = nothing, env = Main)

Entropy Pooling: Szenarien auf eigene Annahmen umgewichten.

Sucht die Szenario-Wahrscheinlichkeiten q, die alle Annahmen erfüllen und dabei der Ausgangsverteilung p
(Standard: gleichgewichtete Historie) am nächsten kommen, min_q Σ_j q_j log(q_j / p_j) u. d. N. Aq = b, Gq
≤ h, Σ q = 1. Gelöst über das duale Problem (projizierter BFGS der C-Bibliothek von SimLev). Damit lassen sich
Fragen stellen wie: "Wie sieht die gemeinsame Verteilung von Aktien und Anleihen aus, wenn die Inflation im
Mittel 5 % beträgt?" - alle Abhängigkeiten bleiben aus der Historie erhalten, nur die Gewichte der Szenarien
ändern sich. Sind die Annahmen nicht (genau genug) erfüllbar, gibt die Funktion eine Warnung aus. Seit 1.7.0 wird jede
Annahme an ihrer eigenen Größe geprüft: verfehlt gilt eine Bedingung, wenn ihre Abweichung 1e-4 mal das Größere aus
ihrem Zielwert und der Streuung ihrer Größe unter der Ausgangsverteilung übersteigt (bis 1.6.6 eine Schwelle nach der
größten Annahme, so dass eine unerfüllbare Annahme neben einer Annahme in großen Einheiten ohne Warnung blieb). Eine
zweite Warnung kommt, wenn die Lösung fast das ganze Gewicht auf ein Szenario legt (`effective_n < 2`).
Genauigkeit: Der Optimierer trifft erfüllbare Annahmen auf etwa 1e-8 bis 4e-8 (relativ zu `max(1, |Zielwert|)`),
nicht auf Rechengenauigkeit; eine andere Reihenfolge der Szenarien ändert die Wahrscheinlichkeiten um bis zu etwa
1e-9.

# Argumente
- `x`: Tabelle (RFrame) mit Spalte `date` (Date) und Kursspalten (Kursniveaus; Renditen werden gebildet) oder
  eine fertige Szenario-Tabelle (Tabelle (RFrame) oder Matrix ohne `date`, z. B. simulierte Renditen).
- `assets`: Zeichenvektor der Anlagespalten (bei Kursdaten Kursspalten).
- `views`: Liste von Annahmen aus `view_mean()`, `view_prob()`, `view_vol()`, `view_cor()` und `view_rank()`;
  eine leere Liste liefert die Ausgangsverteilung.
- `states`: Zeichenvektor der Zustandsspalten (z. B. Inflation, in ihrer eigenen Einheit), bei Kursdaten
  verzögert wie in `dependence_analysis()`. `nothing` (Standard) = keine.
- `frequency`: Renditefrequenz bei Kursdaten: `"week"` (Standard, ISO-Woche), `"day"` oder `"month"`; bei
  einer fertigen Tabelle nur Beschriftung.
  Seit 1.6.6: bei `"day"` nur gemeinsame Handelstage aller Anlagen (Attribut `filled` aus
  `series_align()`, ohne `filled` die Regel der Indikatoren; fehlende Kurse zählen nicht); die Rendite reicht bis zum
  vorigen gemeinsamen Handelstag (wie `calendar = "intersect"`). Bis 1.6.5 jede Zeile mit Nullrenditen an den
  Feiertagen einzelner Anlagen.
- `prior`: Ausgangswahrscheinlichkeiten als numerischer Vektor mit einem Wert je Szenario (also je Zeile nach
  der Aufbereitung; andere Längen, negative oder nicht endliche Werte sind ein Fehler), wird auf Summe 1
  normiert. `nothing` (Standard) = gleichverteilt.
- `env`: Modul, in dem freie Variablen und Funktionen in den Ausdrücken von `view_prob` gesucht werden
  (Standard `Main`).

# Rückgabe
Objekt der Klasse `SimLevScenarios`, eine Liste mit `scenarios` (Szenario-Tabelle; bei Kursdaten mit `date`,
Renditen in Prozent je Periode und Zuständen), `prob` (neue Wahrscheinlichkeiten, Summe 1), `prior`,
`effective_n` (effektive Szenarioanzahl exp(H), H = Entropie von `prob`), `summary` (Tabelle (RFrame) je
Anlage und Zustand: `var`, `mean_prior`, `mean_post`, `sd_prior`, `sd_post`, in der Einheit der Spalte),
`correlation` (Korrelationsmatrix der Anlagen nachher), `assets`, `states`, `views`, `frequency` und `kind`
(`"entropy_pooling"`). Methode `print`.

# Details
Szenarien: Bei einem Tabelle (RFrame) mit Spalte `date` wird je Periode ein Szenario gebildet. Die Kurse
werden wie in `dependence_analysis()` aufbereitet (Fortschreiben fehlender Werte, letzte Zeile je ISO-Woche
bzw. Kalendermonat) und in einfache Renditen in Prozent je Periode umgerechnet, 100 (P_t / P_t-1 - 1);
Zustandsspalten gehen mit dem Wert am Ende der Vorperiode ein, Perioden mit fehlenden Werten entfallen. Jede
andere Eingabe wird unverändert als Szenario-Tabelle verwendet (eine Zeile je Szenario, Einheiten wie
geliefert).

# Literatur
Meucci, A. (2008), Fully Flexible Views: Theory and Practice, Risk 21(10), 97-102.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
X = RFrame("aktien" => 0.15 .+ 2 .* randn(rng, 1000), "anleihen" => 0.05 .+ 0.6 .* randn(rng, 1000))
ep = scenario_entropy_pooling(X, ["aktien", "anleihen"], [view_mean("aktien", -0.2)])
println(ep["summary"])
```
"""
function scenario_entropy_pooling(x, assets, views; states = nothing, frequency = ("week", "day", "month"), prior = nothing, env = Main)
    D = _D()
    frequency = D._match_arg(frequency, ("week", "day", "month"); fn = "scenario_entropy_pooling", arg = "frequency")
    fn = "scenario_entropy_pooling"
    (views isa Union{AbstractVector,Tuple} && all(v -> (t = _vget(v, "type"); t isa AbstractString && t in ("mean", "prob", "vol", "cor", "rank")), views)) ||
        SimLev.chk_stop("e4.views", fn)                        # seit 1.6.4
    S = _scen_frame(x, assets, states, frequency, fn)
    assets = D._as_names(assets)
    states_l = D._as_names(states)
    Tn = SimLev.nrow(S)
    if prior !== nothing
        pa = prior isa RVector ? prior.values : prior isa AbstractVector ? prior : [prior]
        isnum = all(v -> v isa Real && !(v isa Bool), pa) && !(prior isa SimLev.RFmt.RFactor)
        bad = !isnum || length(pa) != Tn
        if !bad
            pf = _fvec(pa)
            bad = !all(isfinite, pf) || any(<(0), pf) || SimLev.r_sum(pf) <= 0
        end
        bad && chk_stop("m.scenario_entropy_pooling", Tn)   # seit 1.6.4 ohne Wert
        p = _fvec(pa)
    else
        p = nothing   # gleiche Gewichte rechnet der Kern (sl_scen_ep_prep)
    end
    vars = [v for v in unique(vcat(assets, states_l)) if haskey(S, v)]
    cols = Dict(v => _fvec(S[v]) for v in vars)
    views = views === nothing ? Any[] : collect(views)
    views0 = views
    mean_view = Dict{String,Float64}()
    vol_view = Dict{String,Float64}()
    for v in views
        (_vget(v, "type") == "mean" && _vget(v, "op") == "=") && (mean_view[String(_vget(v, "var"))] = Float64(_vget(v, "value")))
        (_vget(v, "type") == "vol" && _vget(v, "op") == "=") && (vol_view[String(_vget(v, "var"))] = Float64(_vget(v, "value")))
    end
    # seit 1.6.7 im Kern (core/slc_scen.cpp, sl_scen_ep_prep): p = prior / sum(prior), m0 = sum(p x), sd_of um mu_of
    K = length(vars)
    X = Matrix{Float64}(undef, Tn, K)
    for (j, v) in enumerate(vars)
        X[:, j] = cols[v]
    end
    p, m0v, sdc, _flat = SimLev.SLib.scen_ep_prep(X, prior === nothing ? nothing : p, Bool[haskey(mean_view, k) for k in vars],
                                                  Float64[haskey(mean_view, k) ? mean_view[k] : 0.0 for k in vars])
    m0 = Dict(v => m0v[j] for (j, v) in enumerate(vars))
    jx = Dict(v => j for (j, v) in enumerate(vars))
    # seit 1.6.5: Korrelation mit festen Mitteln und Standardabweichungen, Rangfolge als Ungleichungen
    mu_of(k) = haskey(mean_view, k) ? mean_view[k] : m0[k]
    sd_of(k) = haskey(vol_view, k) ? vol_view[k] : sdc[jx[k]]
    ex = Any[]
    for v in views
        if _vget(v, "type") == "rank"
            vv = String.(collect(_vget(v, "var")))
            for j in 1:(length(vv)-1)
                push!(ex, RList("type" => "rank", "var" => vv[j:j+1], "value" => 0.0, "op" => ">="))
            end
        else
            push!(ex, v)
        end
    end
    views = ex
    for v in views
        if _vget(v, "type") in ("cor", "rank")
            miss = [k for k in String.(collect(_vget(v, "var"))) if !(k in vars)]
            isempty(miss) || chk_stop("c.m_sd_of", miss[1])
        end
    end
    # seit 1.6.5: view_cor hält Mittel und Streuung beider Spalten fest (Gleichungen an das
    # Mittel mu_of und das zweite Moment um mu_of mit sd_of wie in der Korrelationsbedingung); eigene Annahmen gehen
    # vor (Mittel: view_mean oder view_rank mit der Spalte, Streuung: view_vol); Reihenfolge wie R
    cv = String[]
    for v in views
        _vget(v, "type") == "cor" && append!(cv, [k for k in String.(collect(_vget(v, "var"))) if !(k in cv)])
    end
    if !isempty(cv)
        vars_of = v -> (x = _vget(v, "var"); x isa AbstractString ? [String(x)] : String.(collect(x)))
        own_m = Set{String}(k for v in views if _vget(v, "type") in ("mean", "rank") for k in vars_of(v))
        own_v = Set{String}(k for v in views if _vget(v, "type") == "vol" for k in vars_of(v))
        views = vcat(views,
                     Any[RList("type" => "mean", "var" => k, "value" => mu_of(k), "op" => "=") for k in cv if !(k in own_m)],
                     Any[RList("type" => "vol", "var" => k, "value" => sd_of(k), "op" => "=") for k in cv if !(k in own_v)])
    end
    # seit 1.6.7: Zeilen der Annahmen auf vars rechnet der Kern (Bauplan); view_prob und Annahmen auf weiteren Spalten
    # der Tabelle kommen als fertige Zeilen (Spalten von F)
    Fs = Vector{Float64}[]
    art = Int32[]; j1 = Int32[]; j2 = Int32[]; c1 = Float64[]; c2 = Float64[]; vals = Float64[]; s1 = Float64[]
    s2 = Float64[]; sgs = Int32[]
    for v in views
        t = _vget(v, "type")
        a = 0; i1 = 0; i2 = 0; m1 = 0.0; m2 = 0.0
        f = if t == "cor"
            x1, x2 = String.(collect(_vget(v, "var")))
            a = 3; i1 = jx[x1]; i2 = jx[x2]; m1 = mu_of(x1); m2 = mu_of(x2)
            Float64[]
        elseif t == "rank"
            x1, x2 = String.(collect(_vget(v, "var")))
            a = 4; i1 = jx[x1]; i2 = jx[x2]
            Float64[]
        elseif t == "mean"
            vn = _vget(v, "var")
            if vn isa AbstractString && haskey(jx, String(vn))
                a = 1; i1 = jx[String(vn)]
                Float64[]
            else
                haskey(S, String(vn)) ? _fvec(S[String(vn)]) : nothing
            end
        elseif t == "prob"
            ex = _vget(v, "expr")
            r = D._eval_condition(ex, S; env = env, fn = "view_prob")
            ex isa AbstractString ? SimLev.RExpr.as_numeric(r) : Float64[D._num1(e isa Bool ? Float64(e) : e) for e in r]
        elseif t == "vol"
            vn = String(_vget(v, "var"))
            if haskey(S, vn)
                mu = get(mean_view, vn, get(m0, vn, _NA))
                if haskey(jx, vn)
                    a = 2; i1 = jx[vn]; m1 = Float64(mu)
                    Float64[]
                else
                    sv = S[vn]
                    # seit 1.6.7: Spalte ohne Zahlen in allen Sprachen mit derselben Meldung abgelehnt
                    _zahlenspalte(sv) || chk_stop("c.m_sd_of", vn)
                    _bcs_rv(6, _fvec(sv), [mu])
                end
            else
                Float64[]
            end
        else
            error(chk_msg("m.sd_of"))
        end
        if a == 0 && (f === nothing || length(f) != Tn)
            nm = _vget(v, "var") !== nothing ? _vget(v, "var") : _vget(v, "expr")
            nm isa Function && (nm = "<Funktion>")
            chk_stop("c.m_sd_of", nm)
        end
        val0 = _vget(v, "value")
        t == "vol" && !(_is_num_scalar(val0) && val0 >= 0) && chk_stop("c.m_sd_of_2")
        val = t == "vol" && a == 0 ? _bcs_rv(0, [Float64(val0), Float64(val0)], [1], 1)[1] : Float64(val0)
        sd1, sd2 = t == "cor" ? (sd_of(String(_vget(v, "var")[1])), sd_of(String(_vget(v, "var")[2]))) : (0.0, 0.0)
        sg = Dict("=" => 0, "<=" => 1, ">=" => -1)[_vget(v, "op")]
        if a == 0
            push!(Fs, f); i1 = length(Fs)
        end
        push!(art, a); push!(j1, i1); push!(j2, i2); push!(c1, m1); push!(c2, m2); push!(vals, val); push!(s1, sd1)
        push!(s2, sd2); push!(sgs, sg)
    end
    F = isempty(Fs) ? Matrix{Float64}(undef, Tn, 0) : reduce(hcat, Fs)
    # seit 1.6.7 im Kern (sl_scen_ep_solve): duale Aufgabe mit dem Optimierer (projizierter BFGS), Erfüllung,
    # effektive Anzahl
    q, _viol, vmax, effn, code, _conv = SimLev.SLib.scen_ep_solve(X, Matrix{Float64}(reshape(F, Tn, length(Fs))), art, j1,
                                                                  j2, c1, c2, vals, s1, s2, sgs, p; regel = 1)
    # seit 1.6.7 (Regel 1 des Kerns): jede Annahme an ihrer eigenen Größe geprüft (bis 1.6.6 eine Schwelle nach der
    # größten Annahme), Zahl der verfehlten Bedingungen; Warnung, wenn die Lösung fast alles auf ein Szenario legt
    (code & 1) != 0 && @warn chk_msg("c.m_gr", D._sprintf("%.2e", vmax), code >> 2)
    (code & 2) != 0 && @warn chk_msg("c.ep_effn", D._sprintf("%.2f", effn))
    # seit 1.6.7 im Kern (sl_scen_wstats): Zusammenfassung; Korrelation nachher, Varianz 0 als NA ohne die Rohwarnung
    # von cov2cor (seit 1.6.5)
    sm, Cr, cw = SimLev.SLib.scen_wstats(X, length(assets), p, q)
    summ = RFrame("var" => vars, "mean_prior" => sm[:, 1], "mean_post" => sm[:, 2], "sd_prior" => sm[:, 3],
                  "sd_post" => sm[:, 4])
    cw != 0 && @warn "diag(V) had non-positive or NA entries; the non-finite result may be dubious"
    out = RList(; class = ["SimLevScenarios"])
    out["scenarios"] = S
    out["prob"] = q
    out["prior"] = p
    out["assets"] = assets
    out["states"] = states
    out["views"] = views0
    out["effective_n"] = effn
    out["summary"] = summ
    out["correlation"] = NamedMat(Cr; rownames = assets, colnames = assets)
    out["frequency"] = frequency
    out["kind"] = "entropy_pooling"
    out
end


"Benannte Liste (Stress-Bänder): Paare Name => Wert in Reihenfolge; `nothing`, wenn unbenannt."
function _named_list(x)
    x isa NamedTuple && return [String(k) => v for (k, v) in pairs(x)]
    x isa AbstractDict && return [String(k) => v for (k, v) in x]
    x isa AbstractVector{<:Pair} && return [String(p.first) => p.second for p in x]
    nothing
end

"""
    scenario_copula(x, assets; n = 10000, family = "t", stress = nothing, frequency = "week", seed = nothing,
                    families = nothing, structure = nothing, truncation = nothing, criterion = "aic",
                    independence = nothing, copula = nothing)

Szenarien aus einer Copula mit empirischen Rändern.

Passt eine t-Copula (oder Gauß-Copula) an die Periodenrenditen an: Korrelationsmatrix aus Kendalls Tau (ρ =
sin(πτ/2)), Freiheitsgrade per Profil-Likelihood auf den Rängen, Ränder empirisch. Mit `stress` wird bedingt
simuliert: Die genannten Anlagen werden in ein Quantilband gezwungen (z. B. Aktien in ihre schlechtesten 5 %
der Wochen), die übrigen folgen der bedingten Copula-Verteilung - so zeigt sich, was die Abhängigkeitsstruktur
für die anderen Anlagen in solchen Phasen erwarten lässt (einschließlich gemeinsamer Abstürze bei der
t-Copula).

# Argumente
- `x`: Tabelle (RFrame) mit Spalte `date` (Date) und Kursspalten (Kursniveaus) oder fertige Tabelle von
  Periodenrenditen ohne `date`.
- `assets`: Zeichenvektor der Kurs- bzw. Renditespalten.
- `n`: Anzahl Szenarien (ganze Zahl, Standard 10000).
  Seit 1.6.4 höchstens 10^8.
- `family`: Copula: `"t"` (Standard) oder `"gaussian"` (eine elliptische Copula für alle Reihen; nicht zusammen mit
  `families`, `structure` oder `copula`).
- `stress`: Optional benannte Liste von Quantilbändern je Anlage als Anteile `[von, bis]` mit 0 <= von < bis
  <= 1, z. B. `(aktien = [0, 0.05],)` (schlechteste 5 % der Perioden). Unbenannte Einträge, unbekannte Anlagen
  und ungültige Bänder sind ein Fehler. `nothing` (Standard) = unbedingte Simulation. Die Randverteilungen sind empirisch und enden am historischen Minimum bzw. Maximum: Stress-Szenarien
  werden nie schlechter als die schlechteste beobachtete Periode, und ein Band unter 1/T häuft sich auf diesem Wert.
  Reicht ein Band unter 1/T bzw. über 1 - 1/T (T = Anzahl Perioden), kommt seit 1.6.5 ein Hinweis.
- `frequency`: Renditefrequenz bei Kursdaten: `"week"` (Standard, ISO-Woche), `"day"` oder `"month"`.
- `seed`: Startwert der Ziehung. Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis reproduzierbar und
  der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird genau einmal ein Startwert aus dem
  Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte Aufrufe liefern dann verschiedene
  Ergebnisse. `Random.seed!()` wirkt nicht.
- `families`: Seit 1.6.6: Kandidaten je Paar wie in `copula_vine_fit()` (`"all"` oder Namen; ein Name ohne Rotation
  steht für alle zum Vorzeichen von Kendalls Tau passenden Drehungen). Mit `families`, `structure` oder `copula`
  rechnet die Funktion mit einer Paar-Copula (zwei Reihen) bzw. Vine-Copula (ab drei Reihen) statt der einen
  elliptischen Copula. `nothing` (Standard) = bisheriger Weg.
- `structure`: Seit 1.6.6: `"rvine"`, `"cvine"` oder `"dvine"` (ab drei Reihen; ohne Angabe bei gesetztem
  `families` `"rvine"`). `nothing` (Standard) = bisheriger Weg, sofern `families` und `copula` fehlen.
- `truncation`, `criterion`, `independence`: Seit 1.6.6: wie in `copula_vine_fit()` (Kürzung, `"aic"` oder
  `"bic"`, Unabhängigkeitstest); nur zusammen mit `families` oder `structure`.
- `copula`: Seit 1.6.6: fertige Anpassung aus `copula_vine_fit()` an dieselben `assets` (wiederverwendbar für
  mehrere Stress-Fälle; die Ränder kommen aus `x`). Dann sind `families`, `structure`, `truncation`, `criterion`
  und `independence` nicht anzugeben.

# Rückgabe
Objekt der Klasse `SimLevScenarios` mit `scenarios` (Tabelle (RFrame) mit `n` Zeilen, eine Spalte je Anlage,
in der Einheit der Eingangsrenditen, bei Kursdaten Prozent je Periode), `prob` und `prior` (je 1 / n),
`effective_n` (= n), `copula` (Liste: `family`, `correlation`, `df`; `Inf` bei `"gaussian"`; seit 1.6.6 im neuen
Weg `family` = Struktur `"rvine"`/`"cvine"`/`"dvine"` bzw. Name der Paar-Copula, `correlation` = sin(πτ/2) (nur
beschreibend), `df` = NA und `vine` (Ergebnis von `copula_vine_fit()`) bzw. bei zwei Reihen `pair` (Tabelle der
Paar-Copula) und `criterion`), `stress`,
`summary` (`var`, `mean_prior`, `sd_prior` der Historie, `mean_post`, `sd_post` der Szenarien), `correlation`
(Pearson-Korrelation der Szenarien), `assets`, `frequency`, `kind` (`"copula"`). Methode `print`; weiter mit
`scenario_risk()`.

# Details
Die Periodenrenditen werden wie bei `scenario_entropy_pooling()` gebildet (einfache Renditen in Prozent je
Periode aus Kursdaten; eine fertige Tabelle ohne `date` wird unverändert verwendet). Die Ränder sind die
empirischen Quantilfunktionen mit linearer Interpolation; simulierte Werte liegen daher nie außerhalb der
historischen Spannweite. Die Freiheitsgrade werden im Bereich 2.1 bis 100 gesucht; liegen sie an der Obergrenze 100,
gibt die Funktion seit 1.6.6 einen Hinweis (die Daten sind dann von der Gauß-Copula kaum zu unterscheiden). Bei einer
Anlage in
`stress` wird ihr Quantil gleichverteilt im Band gezogen; bei mehreren werden deren Werte gemeinsam aus der
Copula gezogen und nur Ziehungen behalten, die in allen Bändern liegen (Verwerfungsverfahren, exakt bedingt;
bei einer gemeinsamen Trefferquote, die nach 5e7 Ziehungen keine `n` Treffer liefert, bricht die Funktion ab; seit
1.7.0 schon früher, sobald die bisherige Trefferquote auch mit einem Zuschlag von rund fünf Standardabweichungen keine
`n` Treffer bis 5e7 Ziehungen erwarten lässt).

Seit 1.6.6 (neuer Weg mit `families`, `structure` oder `copula`): Paar- bzw. Vine-Copula aus `copula_vine_fit()`,
Simulation über die inverse Rosenblatt-Transformation (je Szenario d gleichverteilte Zahlen in der Ziehreihenfolge
der Vine). Mit `stress` steht die Stress-Anlage mit dem schmalsten Band (Gleichstand: die zuerst genannte) vorn in
der Ziehreihenfolge und wird gleichverteilt im Band gezogen; jede Vine erlaubt jede Reihe als erste, das Modell
bleibt dasselbe wie ohne `stress`. Weitere Stress-Anlagen stehen so früh wie möglich; eine Ziehung wird verworfen,
sobald eine ihr Band verfehlt (exakt bedingt; Obergrenze 5e7 Ziehungen wie oben, Hinweis bei mehr als 100 Ziehungen
je Szenario). Ohne die neuen Angaben rechnet die Funktion Bit für Bit wie bis 1.6.5.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
e = randn(rng, n)
d["aktien"] = 100 .* cumprod(1 .+ 0.01 .* e)
d["anleihen"] = 100 .* cumprod(1 .+ 0.004 .* (0.3 .* e .+ randn(rng, n)))
cs = scenario_copula(d, ["aktien", "anleihen"]; n = 2000, stress = (aktien = [0, 0.05],), seed = 1)
println(scenario_risk(cs, (aktien = 0.6, anleihen = 0.4)))
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Anlage ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs oder
Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.
"""
function scenario_copula(x, assets; n = 10000, family = ("t", "gaussian"), stress = nothing,
                          frequency = ("week", "day", "month"), seed = nothing, families = nothing, structure = nothing,
                          truncation = nothing, criterion = ("aic", "bic"), independence = nothing, copula = nothing)
    D = _D()
    # seit 1.6.6: Paar- bzw. Vine-Copula nur mit families, structure oder copula; ohne
    # diese Angaben wie bisher (eine elliptische Copula, gleiche Bits)
    if families !== nothing || structure !== nothing || copula !== nothing
        return _scen_copula_vine(x, assets, n, family, stress, frequency, seed, families, structure, truncation, criterion,
                                 independence, copula)
    end
    (truncation !== nothing || !(criterion isa Tuple && criterion == ("aic", "bic")) || independence !== nothing) &&
        chk_stop("co2.copula_alt")
    family = D._match_arg(family, ("t", "gaussian"); fn = "scenario_copula", arg = "family")
    frequency = D._match_arg(frequency, ("week", "day", "month"); fn = "scenario_copula", arg = "frequency")
    fn = "scenario_copula"
    n = D._e4_count(n, fn, "n")
    S = _scen_frame(x, assets, nothing, frequency, fn)
    assets = D._as_names(assets)
    X = reshape(reduce(hcat, [_fvec(S[a]) for a in assets]), SimLev.nrow(S), length(assets))
    Tn, k = size(X)
    X = Matrix{Float64}(X)
    SimLev.flach_stop(fn, X, assets)              # seit 1.6.7: Reihe ohne Schwankung -> Abbruch mit Spaltennamen
    # seit 1.6.7 im Kern (core/slc_scen.cpp, sl_scen_cop_fit): Pseudo-Beobachtungen, Kendall-Matrix, R = sin(pi tau / 2)
    # mit Eigenwertkorrektur, nu der t-Copula (Suchbereich 2.1 bis 100) und Randhinweis als Merker
    th = family == "t" ? SimLev.SLib.nthreads() : 1
    R, nu, korr, rand, sdk, _ = SimLev.SLib.scen_cop_fit(X, family == "t" ? 0 : 1, th)
    sdk && @warn "the standard deviation is zero"
    # seit 1.6.6: Hinweis bei nu an der Obergrenze 100 (Szenarien unverändert)
    rand & 1 != 0 &&
        SimLev.Dependence.message(SimLev.chk_msg("bi.copula_nu_rand", fn, SimLev.RFmt.format(nu; digits = 6)))
    st_list = stress === nothing ? nothing : _scen_stress_check(stress, assets, Tn, fn)
    n = Int(n)
    rs = SimLev.SLib.main_stream(seed, "scenario_copula")                    # Hauptstrom
    st = st_list === nothing ? Int32[] : Int32[findfirst(==(p.first), assets) for p in st_list]
    lo = st_list === nothing ? Float64[] : [Float64(_fvec(p.second)[1]) for p in st_list]
    hi = st_list === nothing ? Float64[] : [Float64(_fvec(p.second)[2]) for p in st_list]
    # seit 1.6.7 im Kern (sl_scen_cop_draw): Ziehung ohne, mit einem und mit mehreren Bändern (Verwerfung, höchstens
    # 5e7 Zeilen), übrige Anlagen bedingt
    Z, hits, drawn = SimLev.SLib.scen_cop_draw(R, nu, n, st, lo, hi, th; stream = rs)
    hits < n && error(chk_msg("c.m_draw", D._sprintf("%.1e", hits / drawn), D._sprintf("%.0e", drawn)))
    cop = RList("family" => family, "correlation" => korr ? R : NamedMat(R; rownames = assets, colnames = assets),
                "df" => nu)
    stress_out = stress === nothing ? nothing : RList((p.first => p.second for p in st_list)...)
    _scen_cop_out(X, Z, n, isfinite(nu) ? 0 : 1, nu, th, assets, frequency, stress_out, cop)
end

"""Ränder, Zusammenfassung und Ergebnis beider Wege (seit 1.6.7 im Kern, `sl_scen_cop_margins`):
`Y[:, j] = approx((1:T - 0.5) / T, sort(X[:, j]), V[:, j], rule = 2)` mit V = pt bzw. pnorm der Ziehung (art 0, 1)
oder der gleichverteilten Ziehung der Vine (art 2)."""
function _scen_cop_out(X, Z, n, art, nu, th, assets, frequency, stress_out, cop)
    Y, summ, C, sd0 = SimLev.SLib.scen_cop_margins(Matrix{Float64}(X), Matrix{Float64}(Z), art, Float64(nu), th)
    k = length(assets)
    out = RList(; class = ["SimLevScenarios"])
    out["scenarios"] = RFrame((assets[j] => Y[:, j] for j in 1:k)...)
    w1 = _bcs_rv(7, Float64[], [n], 1)[1]                       # gleiche Gewichte (seit 1.6.7 im Kern)
    out["prob"] = fill(w1, n)
    out["prior"] = fill(w1, n)
    out["assets"] = assets
    out["states"] = nothing
    out["effective_n"] = n
    out["copula"] = cop
    out["stress"] = stress_out
    out["summary"] = RFrame("var" => assets, "mean_prior" => summ[:, 1], "mean_post" => summ[:, 2],
                            "sd_prior" => summ[:, 3], "sd_post" => summ[:, 4])
    sd0 && @warn "the standard deviation is zero"
    out["correlation"] = NamedMat(C; rownames = assets, colnames = assets)
    out["frequency"] = frequency
    out["kind"] = "copula"
    out
end

"Stress-Angabe prüfen wie der bisherige Weg (R `.scen_stress_check`); Ergebnis Paare Name => Band."
function _scen_stress_check(stress, assets, Tn, fn)
    st_list = _named_list(stress)
    if st_list === nothing || isempty(st_list) || any(p -> p.first == "", st_list) ||
       length(unique(first.(st_list))) < length(st_list)
        chk_stop("c.m_ll_t")
    end
    unk = [p.first for p in st_list if !(p.first in assets)]
    isempty(unk) || error(chk_msg("m.ll_t", join(["'$u'" for u in unique(unk)], ", "), join(assets, ", ")))
    for (a, b) in st_list
        ba = b isa AbstractVector || b isa Tuple ? collect(b) : Any[b]
        good = length(ba) == 2 && all(_is_num_scalar, ba) && all(v -> isfinite(Float64(v)), ba) &&
               ba[1] >= 0 && ba[2] <= 1 && ba[1] < ba[2]
        good || chk_stop("c.m_ll_t_2", a)
    end
    for (a, b) in st_list
        ba = b isa AbstractVector || b isa Tuple ? collect(b) : Any[b]
        (Float64(ba[1]) < 1 / Tn || Float64(ba[2]) > 1 - 1 / Tn) &&
            SimLev.Dependence.message(SimLev.chk_msg("c.copula_rand", fn, a, Tn))
    end
    st_list
end

"Neuer Weg (seit 1.6.6) wie R `.scen_copula_vine`: Paar- bzw. Vine-Copula, Simulation im Kern."
function _scen_copula_vine(x, assets, n, family, stress, frequency, seed, families, structure, truncation, criterion,
                           independence, copula)
    D = _D(); VN = SimLev.Vine
    fn = "scenario_copula"
    (family isa Tuple && family == ("t", "gaussian")) || chk_stop("co2.copula_family")
    frequency = D._match_arg(frequency, ("week", "day", "month"))
    n = D._e4_count(n, fn, "n")
    if copula !== nothing
        SimLev.inherits(copula, "SimLevVine") || chk_stop("co2.copula_copula")
        (families !== nothing || structure !== nothing || truncation !== nothing || independence !== nothing ||
         !(criterion isa Tuple && criterion == ("aic", "bic"))) && chk_stop("co2.copula_fest")
    end
    S = _scen_frame(x, assets, nothing, frequency, fn)
    assets = D._as_names(assets)
    X = Matrix{Float64}(reshape(reduce(hcat, [_fvec(S[a]) for a in assets]), SimLev.nrow(S), length(assets)))
    Tn, k = size(X)
    copula !== nothing && collect(String, copula["assets"]) != assets &&
        chk_stop("co2.copula_assets", join(copula["assets"], ", "))
    st_list = stress === nothing ? nothing : _scen_stress_check(stress, assets, Tn, fn)
    fit = copula === nothing ? VN._vine_fit_X(X, assets, families, structure, truncation, criterion, independence, nothing, fn) :
          copula
    ed = VN._vine_edges(fit)
    st = st_list === nothing ? Int[] : [findfirst(==(p.first), assets) for p in st_list]
    lo = st_list === nothing ? Float64[] : [Float64(_fvec(p.second)[1]) for p in st_list]
    hi = st_list === nothing ? Float64[] : [Float64(_fvec(p.second)[2]) for p in st_list]
    n = Int(n)
    rs = SimLev.SLib.main_stream(seed, fn)                                   # Hauptstrom
    V, hits, drawn, flag = SimLev.SLib.vine_sim(ed.M, ed.var1, ed.var2, ed.fam, ed.rot, ed.par, n, st, lo, hi; stream = rs)
    hits < n && error(chk_msg("c.m_draw", D._sprintf("%.1e", hits / drawn), D._sprintf("%.0e", drawn)))
    length(st) > 1 && drawn > 100 * n &&
        D.message(chk_msg("co2.copula_treffer", D._sprintf("%.1e", n / drawn), D._sprintf("%.0e", drawn), n))
    flag && D.message(chk_msg("co2.vine_umkehr", fn))
    tauM = _fmat(fit["tau"])
    R = NamedMat(reshape(_bcs_rv(8, tauM), size(tauM)); rownames = assets, colnames = assets)   # seit 1.6.7 im Kern
    cop = k == 2 ? RList("family" => collect(fit["pairs"]["family"])[1], "correlation" => R, "df" => _NA,
                         "pair" => fit["pairs"], "criterion" => fit["criterion"]) :
          RList("family" => fit["structure"], "correlation" => R, "df" => _NA, "vine" => fit)
    stress_out = stress === nothing ? nothing : RList((p.first => p.second for p in st_list)...)
    _scen_cop_out(X, V, n, 2, _NA, 1, assets, frequency, stress_out, cop)
end

"Kopfzeile der Copula in `print` (seit 1.6.6 auch Paar- und Vine-Copula), wie R `.scen_copula_line`."
function _scen_copula_line(x)
    D = _D(); VN = SimLev.Vine
    cop = x["copula"]
    st = get(x, "stress", nothing)
    extra = ""
    if st !== nothing && length(st) > 0
        extra = ", Stress: " * join([D._sprintf("%s in [%g, %g]", k, _fvec(b)[1], _fvec(b)[2]) for (k, b) in st], "; ")
    end
    if get(cop, "vine", nothing) !== nothing
        v = cop["vine"]
        return D._sprintf("Copula: %s, %d Reihen, %d Paare (%s), Kriterium %s%s", VN._LAB[v["structure"]], length(v["assets"]),
                          SimLev.nrow(v["pairs"]), VN._vine_counts(collect(v["pairs"]["family"])), uppercase(v["criterion"]), extra)
    end
    get(cop, "pair", nothing) !== nothing &&
        return D._sprintf("Copula: Paar-Copula %s, Kriterium %s%s", cop["family"], uppercase(cop["criterion"]), extra)
    D._sprintf("Copula: %s, Freiheitsgrade %.1f%s", cop["family"], Float64(cop["df"]), extra)
end

function _print_scenarios(io::IO, x)
    D = _D()
    fr = Dict("week" => "Woche", "day" => "Tag", "month" => "Monat")[x["frequency"]]
    print(io, D._sprintf("SimLev-Szenarien (%s): %d Szenarien, effektiv %.0f, Renditen in %% je %s", x["kind"],
                         SimLev.nrow(x["scenarios"]), Float64(x["effective_n"]), fr) * "\n")
    cop = get(x, "copula", nothing)
    cop !== nothing && print(io, _scen_copula_line(x) * "\n")
    s = x["summary"]
    y = RFrame("Variable" => collect(s["var"]), "Mittel vorher" => D._sprintf_vec("%.3f", _fvec(s["mean_prior"])),
               "Mittel nachher" => D._sprintf_vec("%.3f", _fvec(s["mean_post"])),
               "Sd vorher" => D._sprintf_vec("%.3f", _fvec(s["sd_prior"])), "Sd nachher" => D._sprintf_vec("%.3f", _fvec(s["sd_post"])))
    D._ln(io, D._print_df(y))
    print(io, "\nKorrelation nachher\n")
    C = x["correlation"]
    rn = C isa NamedMat ? C.rownames : nothing; cn = C isa NamedMat ? C.colnames : nothing
    D._ln(io, D._print_matrix(D._r_round(_fmat(C), 3), rn, cn))
    nothing
end

"Gewichte als (Namen, Werte); Namen `nothing`, wenn unbenannt."
function _named_weights(w)
    w isa RVector && return w.names, collect(w.values)
    w isa NamedTuple && return [String(k) for k in keys(w)], collect(values(w))
    w isa AbstractDict && return [String(k) for k in keys(w)], collect(values(w))
    w isa AbstractVector{<:Pair} && return [String(p.first) for p in w], [p.second for p in w]
    nothing, (w isa AbstractVector ? collect(w) : [w])
end
_isnum_arr(a) = all(v -> v isa Real && !(v isa Bool), a)

"""
    scenario_risk(x, weights; alpha = 0.05)

Portfolio-Kennzahlen auf Szenarien (gewichtet mit `x["prob"]`).

Berechnet die Portfoliorendite r_j = Σ_i w_i X_ji je Szenario und daraus Kennzahlen, gewichtet mit den
Szenario-Wahrscheinlichkeiten `x["prob"]` (z. B. nach `scenario_entropy_pooling()`). Quantile sind die
kleinste Szenariorendite, bei der die kumulierte Wahrscheinlichkeit den Wert erreicht. Der CVaR ist der
erwartete Verlust in der Wahrscheinlichkeitsmasse `alpha` der schlechtesten Szenarien (Rockafellar & Uryasev
2002): Szenarien unterhalb des VaR zählen voll, das Grenzszenario (das den VaR bestimmt) mit dem Teil seiner
Wahrscheinlichkeit, der die Masse auf `alpha` auffüllt. Damit ist der CVaR kohärent und fällt monoton in
`alpha`. Dieser Weg passt zu ungleich gewichteten Szenarien. `result_analysis()` und die
Kennzahl `cvar` von `portfolio_optimize()` rechnen den historischen CVaR dagegen wie PerformanceAnalytics: Mittel
aller Verluste ab dem Quantil nach Typ 7. Bei gleich gewichteten Szenarien und ganzzahligem α n ohne gleiche
Werte stimmen beide überein, sonst unterscheiden sie sich meist erst in der vierten Stelle.

# Argumente
- `x`: Objekt der Klasse `SimLevScenarios` aus `scenario_entropy_pooling()` oder `scenario_copula()`.
- `weights`: Benannter Gewichtsvektor (Anteile, Namen = Anlagespalten der Szenarien); wird nicht normiert.
- `alpha`: Tail-Wahrscheinlichkeit als Anteil für VaR und CVaR (Standard 0.05).

# Rückgabe
Benannter numerischer Vektor: `mean`, `volatility`, `var`, `cvar` (Verluste positiv), `q05`, `q50`, `q95`
(Quantile der Portfoliorendite mit Vorzeichen) in der Einheit der Szenarien (bei Kursdaten Prozent je Periode)
sowie `prob_loss` (Wahrscheinlichkeit einer negativen Rendite als Anteil 0 bis 1).

# Literatur
Rockafellar, R. T. & Uryasev, S. (2002), Conditional value-at-risk for general loss distributions, Journal of
Banking & Finance 26(7), 1443-1471.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
X = RFrame("aktien" => 0.15 .+ 2 .* randn(rng, 1000), "anleihen" => 0.05 .+ 0.6 .* randn(rng, 1000))
ep = scenario_entropy_pooling(X, ["aktien", "anleihen"], [view_mean("aktien", -0.2)])
println(scenario_risk(ep, (aktien = 0.6, anleihen = 0.4)))
```
"""
function scenario_risk(x, weights; alpha = 0.05)
    x = SimLev.as_rframe(x)
    D = _D()
    SimLev.inherits(x, "SimLevScenarios") || chk_stop("c.m_scenario_risk")
    av = alpha isa AbstractVector ? alpha : [alpha]
    (length(av) == 1 && _is_num_scalar(av[1]) && isfinite(Float64(av[1])) && 0 < av[1] < 1 && !(alpha isa SimLev.RFmt.RFactor)) ||
        chk_stop("c.m_scenario_risk_2")   # seit 1.6.4 ohne Wert
    alpha = Float64(av[1])
    nms, vals = _named_weights(weights)
    (!_isnum_arr(vals) || nms === nothing || isempty(nms) || any(==(""), nms) || weights isa SimLev.RFmt.RFactor) &&
        chk_stop("c.m_scenario_risk_3")
    all(v -> isfinite(Float64(v)), vals) || SimLev.chk_stop("e3.werte", "scenario_risk", "weights")   # seit 1.6.4
    length(unique(nms)) < length(nms) && SimLev.chk_stop("e2.doppelt", "scenario_risk", "weights")
    unk = unique([k for k in nms if !haskey(x["scenarios"], k)])
    isempty(unk) || error(chk_msg("m.scenario_risk", join(["'$u'" for u in unk], ", ")))
    w = _fvec(vals)
    X = reshape(reduce(hcat, [_fvec(x["scenarios"][k]) for k in nms]), SimLev.nrow(x["scenarios"]), length(nms))
    q = _fvec(x["prob"])
    r = D._matvec(X, w)
    # seit 1.6.7 im Kern (research_vec op 25; Quantile mit Toleranz, CVaR nach Rockafellar & Uryasev)
    o = SimLev.SignalsCore.research_vec(25, vcat(r, q), Float64[length(r), alpha], 8)
    RVector(o; names = ["mean", "volatility", "var", "cvar", "q05", "q50", "q95", "prob_loss"])
end

const _DEFAULT_CRISES = RFrame(
    "crisis" => ["Ölkrise 1973/74", "Schwarzer Montag 1987", "Dotcom 2000-02", "Finanzkrise 2007-09",
                 "Eurokrise 2011", "Covid 2020", "Inflation/Zinsen 2022"],
    "start" => Date.(["1973-01-11", "1987-08-25", "2000-03-24", "2007-10-09", "2011-04-29", "2020-02-19", "2022-01-03"]),
    "end" => Date.(["1974-10-03", "1987-12-04", "2002-10-09", "2009-03-09", "2011-10-03", "2020-03-23", "2022-10-12"]))

"`cumprod` (long double)."
_cumprod(x) = SimLev._rb_cumprod(Float64[Float64(v) for v in x])   # C-Kern

"""
    scenario_crisis(data, weights; crises = nothing, rebalance = false)

Portfolio durch historische Krisen führen.

Rechnet ein heutiges Portfolio durch historische Krisenfenster (Standard: große Aktienkrisen von 1973 bis
2022, Hoch bis Tief des US-Aktienmarkts) und meldet Rendite, maximalen Drawdown und die Erholungsdauer nach
dem Fensterende, je Anlage und für das Portfolio. Das Fenster beginnt an der ersten Datenzeile ab `start` und
endet an der letzten Zeile bis `end`; fehlende Kurse werden mit dem letzten Wert fortgeschrieben. Krisen
außerhalb des Datenzeitraums (oder mit fehlendem Startkurs einer Anlage) werden übersprungen; liegt keine im
Zeitraum, bricht die Funktion ab.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Date) und Kursspalten (Kursniveaus, keine Renditen, positiv),
  typischerweise täglich. Die Zeilen werden nach `date` sortiert (mit Hinweis, falls nötig); fehlende oder
  doppelte Daten sind ein Fehler.
- `weights`: Benannter Gewichtsvektor (Namen = Kursspalten), wird auf Summe 1 normiert (Summe muss positiv
  sein; unbekannte Namen sind ein Fehler).
- `crises`: Tabelle (RFrame) mit `crisis` (Name), `start`, `end` (Date). `nothing` (Standard) = eingebaute
  Liste (siehe oben).
- `rebalance`: Logisch: `false` (Standard, Kaufen und Halten ab Fensterbeginn) oder `true` (an jeder
  Datenzeile auf die Gewichte zurück).

# Rückgabe
Tabelle (RFrame) je Krise im Datenzeitraum: `crisis`, `start`, `end` (tatsächlich verwendete Datenzeilen),
`portfolio` (Portfoliorendite im Fenster in Prozent), `max_drawdown` (maximaler Drawdown des Portfolios im
Fenster in Prozent, negativ), `days_to_recover` (Kalendertage ab Fensterende, bis der Kaufen-und-Halten-Wert
des Portfolios (auch bei `rebalance = true`) wieder den Wert bei Fensterbeginn erreicht; 0 = am Fensterende
nicht darunter; `NA` = nicht erholt bzw. Daten enden) und je Anlage deren Rendite im Fenster in Prozent.
Seit 1.6.5: `days_to_recover` auch, wenn das Fenster an der letzten Datenzeile endet (0, wenn der Wert dort
nicht unter dem Start liegt); mit `rebalance = true` zusätzlich die Spalte `days_to_recover_rebalanced`
(Erholung des täglich umgeschichteten Portfolios, nach dem Fenster mit denselben Umschichtungen fortgeschrieben).
Eine Anlage, die wie eine Ergebnisspalte heißt, ist ein Fehler; liegt eine Krise nur teilweise in den
Daten (Beginn bzw. Ende mehr als 7 Tage daneben), kommt ein Hinweis; Anlagen mit Gewicht 0 brauchen keinen
Startkurs.

# Details
Eingebaute Krisen (`crises = nothing`): Ölkrise 1973/74 (1973-01-11 bis 1974-10-03), Schwarzer Montag 1987
(1987-08-25 bis 1987-12-04), Dotcom 2000-02 (2000-03-24 bis 2002-10-09), Finanzkrise 2007-09 (2007-10-09 bis
2009-03-09), Eurokrise 2011 (2011-04-29 bis 2011-10-03), Covid 2020 (2020-02-19 bis 2020-03-23),
Inflation/Zinsen 2022 (2022-01-03 bis 2022-10-12).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1460
d = RFrame("date" => Date(2018, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.012 .* randn(rng, n))
d["anleihen"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.003 .* randn(rng, n))
kr = RFrame("crisis" => ["Test"], "start" => [Date(2019, 5, 1)], "end" => [Date(2019, 9, 30)])
println(scenario_crisis(d, (aktien = 0.6, anleihen = 0.4); crises = kr))
```
"""
function scenario_crisis(data, weights, crises_pos = nothing; crises = crises_pos, rebalance = false)
    D = _D()
    fn = "scenario_crisis"
    crises === nothing && (crises = _DEFAULT_CRISES)
    # seit 1.6.4 nur Tabellen (bis 1.6.3 auch NamedTuple, Dict)
    (data isa RFrame && haskey(data, "date")) || chk_stop("c.m_scenario_crisis")
    (crises isa RFrame && all(c -> haskey(crises, c), ("crisis", "start", "end"))) ||
        chk_stop("c.m_scenario_crisis_2")
    nms, vals = _named_weights(weights)
    (!_isnum_arr(vals) || nms === nothing || isempty(nms) || any(==(""), nms) || !all(v -> isfinite(Float64(v)), vals) ||
     weights isa SimLev.RFmt.RFactor) &&
        chk_stop("c.m_scenario_crisis_3")
    length(unique(nms)) < length(nms) && SimLev.chk_stop("e2.doppelt", fn, "weights")   # seit 1.6.4
    unk = unique([k for k in nms if !(k in setdiff(names(data), ["date"]))])
    isempty(unk) || error(chk_msg("m.scenario_crisis", join(["'$u'" for u in unk], ", ")))
    SimLev.chk_col_nofactor(data, "date", fn)                  # seit 1.6.4
    for k in nms
        D._e4_numcol(data, k, fn)
    end
    for k in ("start", "end")
        crises[k] isa SimLev.RFmt.RFactor && SimLev.chk_stop("spalte_faktor", fn, k)
    end
    rebalance = SimLev.chk_bool1(rebalance, fn, "rebalance")::Bool
    wv = _fvec(vals)
    SimLev.r_sum(wv) <= 0 && SimLev.chk_stop("ut3.krise_summe", fn)          # seit 1.6.4 ohne Wert und Zusatz
    # seit 1.6.5: Anlage mit dem Namen einer Ergebnisspalte ist ein Fehler
    res_cols = vcat(["crisis", "start", "end", "portfolio", "max_drawdown", "days_to_recover"],
                    rebalance ? ["days_to_recover_rebalanced"] : String[])
    kol = [k for k in unique(nms) if k in res_cols]
    isempty(kol) || SimLev.chk_stop("c.krise_name", fn, join(["'$k'" for k in kol], ", "))
    data = D._dep_sort_dates(data)
    d = collect(data["date"])
    dd = D._days(d)
    cs = D._days(collect(D._to_date(crises["start"], "scenario_crisis: crises\$start")))
    ce = D._days(collect(D._to_date(crises["end"], "scenario_crisis: crises\$end")))
    P = reduce(hcat, [D._fill_na(D._dep_check_prices(D._num(data[a]), a, d), "locf"; keep_leading = true) for a in nms])
    P = reshape(P, length(d), length(nms))
    # seit 1.6.7 im Kern (core/slc_scen.cpp, sl_scen_crisis): Fenster, Portfolio, Drawdown, Erholung je Krise
    ok, se, res = SimLev.SLib.scen_crisis(Matrix{Float64}(P), Vector{Float64}(dd), Vector{Float64}(wv), Vector{Float64}(cs),
                                          Vector{Float64}(ce), rebalance)
    rowsv = Dict{String,Any}[]
    for i in 1:SimLev.nrow(crises)
        ok[i] || continue
        s = Int(se[i, 1]); e = Int(se[i, 2])
        if dd[s] - cs[i] > 7 || ce[i] - dd[e] > 7              # seit 1.6.5: angeschnittene Krise
            D.message(SimLev.chk_msg("c.krise_teil", fn, string(crises["crisis"][i]), D._date_str(dd[s]), D._date_str(dd[e]),
                                     D._date_str(cs[i]), D._date_str(ce[i])))
        end
        row = Dict{String,Any}("crisis" => crises["crisis"][i], "start" => d[s], "end" => d[e],
                               "portfolio" => res[i, 1], "max_drawdown" => res[i, 2], "days_to_recover" => res[i, 3])
        rebalance && (row["days_to_recover_rebalanced"] = res[i, 4])   # seit 1.6.5: Erholung umgeschichtet
        for (j, a) in enumerate(nms)
            row[a] = res[i, 4 + j]
        end
        push!(rowsv, row)
    end
    isempty(rowsv) && SimLev.chk_stop("c.krise_keine", fn)    # seit 1.6.5 mit Funktionsnamen
    cols = vcat(res_cols, unique(nms))
    RFrame((c => (c == "crisis" ? [r[c] for r in rowsv] : c in ("start", "end") ? Date[r[c] for r in rowsv] :
                  Float64[r[c] for r in rowsv]) for c in cols)...)
end

function __init__()
    SimLev.register_print!("SimLevScenarios", _print_scenarios)
end

end # module
