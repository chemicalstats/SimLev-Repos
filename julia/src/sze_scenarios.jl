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

_D() = SimLev.Dependence

_fvec(x) = SimLev.Dependence._fvec(x)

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
                          SimLev.nrow(v["pairs"]), VN._vine_counts(collect(v["pairs"]["family"])), D._cop_crit_text(v["criterion"]), extra)
    end
    get(cop, "pair", nothing) !== nothing &&
        return D._sprintf("Copula: Paar-Copula %s, Kriterium %s%s", cop["family"], D._cop_crit_text(cop["criterion"]), extra)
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
kleinste Szenariorendite, bei der die kumulierte Wahrscheinlichkeit den Wert erreicht (verglichen mit
a (1 - 4ε) für das Niveau a, ε = Maschinengenauigkeit 2.2e-16). Der CVaR ist der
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
Benannter numerischer Vektor: `mean`, `volatility` (gewichtete Standardabweichung ohne Freiheitsgradkorrektur),
`var`, `cvar` (Verluste positiv), `q05`, `q50`, `q95`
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
    # seit 1.7.0 im Kern (sze_scenario_risk; Quantile mit Toleranz, CVaR nach Rockafellar & Uryasev)
    x_rq = Vector{Float64}(vcat(r, q)); o = Vector{Float64}(undef, 8)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_sze_scenario_risk(x_rq, length(x_rq), Float64(length(r)), Float64(alpha), o,
                                                             length(o)))
    RVector(o; names = ["mean", "volatility", "var", "cvar", "q05", "q50", "q95", "prob_loss"])
end

const _DEFAULT_CRISES = RFrame(
    "crisis" => ["Ölkrise 1973/74", "Schwarzer Montag 1987", "Dotcom 2000-02", "Finanzkrise 2007-09",
                 "Eurokrise 2011", "Covid 2020", "Inflation/Zinsen 2022"],
    "start" => Date.(["1973-01-11", "1987-08-25", "2000-03-24", "2007-10-09", "2011-04-29", "2020-02-19", "2022-01-03"]),
    "end" => Date.(["1974-10-03", "1987-12-04", "2002-10-09", "2009-03-09", "2011-10-03", "2020-03-23", "2022-10-12"]))

"""
    scenario_crisis(data, weights; crises = nothing, rebalance = false)

Portfolio durch historische Krisen führen.

Rechnet ein heutiges Portfolio durch historische Krisenfenster (Standard: große Aktienkrisen von 1973 bis
2022, Hoch bis Tief des US-Aktienmarkts) und meldet Rendite, maximalen Drawdown und die Erholungsdauer nach
dem Fensterende, je Anlage und für das Portfolio. Das Fenster beginnt an der ersten Datenzeile ab `start` und
endet an der letzten Zeile bis `end`; fehlende Kurse werden mit dem letzten Wert fortgeschrieben. Krisen
außerhalb des Datenzeitraums (oder mit höchstens einer Datenzeile im Fenster oder mit fehlendem Startkurs einer
Anlage) werden übersprungen; liegt keine im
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
Fenster in Prozent, höchstens 0), `days_to_recover` (Kalendertage ab Fensterende, bis der Kaufen-und-Halten-Wert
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
    # seit 1.7.0 im Kern (core/slc_sze_scen.cpp, sl_scen_crisis): Fenster, Portfolio, Drawdown, Erholung je Krise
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
