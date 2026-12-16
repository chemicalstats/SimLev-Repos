# Scenarios – Gegenstück zu r/R/por_scenarios.R und python/simlev/_por_scenarios.py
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

# Spalte mit Zahlen (auch logisch und fehlend), kein Faktor, kein Text (view_vol auf weiteren Spalten)
_zahlenspalte(v) = !(v isa SimLev.RFmt.RFactor) && all(e -> e === missing || e === nothing || e isa Real, v)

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

"`stats::cov2cor`."

_vget(v, k) = SimLev.Dependence._getopt(v, k)

"""
    scenario_entropy_pooling(x, assets, views; states = nothing, frequency = "week", prior = nothing, env = Main)

Entropy Pooling: Szenarien auf eigene Annahmen umgewichten.

Sucht die Szenario-Wahrscheinlichkeiten q, die alle Annahmen erfüllen und dabei der Ausgangsverteilung p
(Standard: gleichgewichtete Historie) am nächsten kommen, min_q Σ_j q_j log(q_j / p_j) u. d. N. Aq = b, Gq
≤ h, Σ q = 1. Gelöst über das duale Problem (projizierter BFGS der C-Bibliothek von SimLev). Damit lassen sich
Fragen stellen wie: "Wie sieht die gemeinsame Verteilung von Aktien und Anleihen aus, wenn die Inflation im
Mittel 5 % beträgt?" - die Szenarien bleiben die der Historie, nur ihre Gewichte ändern sich (damit
kann sich auch die Abhängigkeit ändern). Sind die Annahmen nicht (genau genug) erfüllbar, gibt die Funktion eine Warnung aus. Seit 1.7.0 wird jede
Annahme an ihrer eigenen Größe geprüft: verfehlt gilt eine Bedingung, wenn ihre Abweichung 1e-4 mal das Größere aus
ihrem Zielwert und der Streuung ihrer Größe unter der Ausgangsverteilung übersteigt (bis 1.6.6 eine Schwelle nach der
größten Annahme, so dass eine unerfüllbare Annahme neben einer Annahme in großen Einheiten ohne Warnung blieb). Bei
`view_vol` ist die Bedingung das zweite Moment: Zielwert ist das Quadrat des angenommenen Werts, Größe die
quadrierte Abweichung vom festen Mittelwert (Varianzeinheit, nicht Einheit der Annahme). Eine zweite Warnung kommt, wenn die Lösung fast das ganze Gewicht auf ein Szenario legt (`effective_n < 2`).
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
    # seit 1.7.0 im Kern (core/slc_por_scen.cpp, sl_scen_ep_prep): p = prior / sum(prior), m0 = sum(p x), sd_of um mu_of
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
    # seit 1.7.0: Zeilen der Annahmen auf vars rechnet der Kern (Bauplan); view_prob und Annahmen auf weiteren Spalten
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
                    # seit 1.7.0: Spalte ohne Zahlen in allen Sprachen mit derselben Meldung abgelehnt
                    _zahlenspalte(sv) || chk_stop("c.m_sd_of", vn)
                    let x_sv = Float64[Float64(e) for e in _fvec(sv)], f_sv = Vector{Float64}(undef, length(x_sv))
                        SimLev.CAbi.check(SimLev.SLib.simlev_c_por_sq_dev(x_sv, length(x_sv), Float64(mu), f_sv,
                                                                        length(f_sv)))
                        f_sv
                    end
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
        val = Float64(val0)
        if t == "vol" && a == 0
            vv = Vector{Float64}(undef, 1); mx = Float64[Float64(val0), Float64(val0)]
            SimLev.CAbi.check(SimLev.SLib.simlev_c_kon_mul(mx, length(mx), 1.0, vv, length(vv)))
            val = vv[1]
        end
        sd1, sd2 = t == "cor" ? (sd_of(String(_vget(v, "var")[1])), sd_of(String(_vget(v, "var")[2]))) : (0.0, 0.0)
        sg = Dict("=" => 0, "<=" => 1, ">=" => -1)[_vget(v, "op")]
        if a == 0
            push!(Fs, f); i1 = length(Fs)
        end
        push!(art, a); push!(j1, i1); push!(j2, i2); push!(c1, m1); push!(c2, m2); push!(vals, val); push!(s1, sd1)
        push!(s2, sd2); push!(sgs, sg)
    end
    F = isempty(Fs) ? Matrix{Float64}(undef, Tn, 0) : reduce(hcat, Fs)
    # seit 1.7.0 im Kern (sl_scen_ep_solve): duale Aufgabe mit dem Optimierer (projizierter BFGS), Erfüllung,
    # effektive Anzahl
    q, _viol, vmax, effn, code, _conv = SimLev.SLib.scen_ep_solve(X, Matrix{Float64}(reshape(F, Tn, length(Fs))), art, j1,
                                                                  j2, c1, c2, vals, s1, s2, sgs, p; regel = 1)
    # seit 1.7.0 (Regel 1 des Kerns): jede Annahme an ihrer eigenen Größe geprüft (bis 1.6.6 eine Schwelle nach der
    # größten Annahme), Zahl der verfehlten Bedingungen; Warnung, wenn die Lösung fast alles auf ein Szenario legt
    (code & 1) != 0 && @warn chk_msg("c.m_gr", D._sprintf("%.2e", vmax), code >> 2)
    (code & 2) != 0 && @warn chk_msg("c.ep_effn", D._sprintf("%.2f", effn))
    # seit 1.7.0 im Kern (sl_scen_wstats): Zusammenfassung; Korrelation nachher, Varianz 0 als NA ohne die Rohwarnung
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

function __init__()
    SimLev.register_print!("SimLevScenarios", _print_scenarios)
end
