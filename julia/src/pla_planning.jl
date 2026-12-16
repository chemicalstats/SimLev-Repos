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
(`qnorm` der Wahrscheinlichkeit, vorher auf [1e-12, 1 - 1e-12] begrenzt; bei mehrfach vorkommendem log(Vermögen)
im Raster gilt das Mittel der Probit-Werte) interpoliert; in der letzten Periode wird die 0/1-Zielbedingung exakt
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
zusätzlich exakte Rasterpunkte. Unter dem kleinsten Rasterpunkt ist der Wert 0, auch wenn später Einzahlungen
folgen (bei `goal = 0` der Wert am kleinsten Rasterpunkt, solange das Vermögen positiv ist). Fällt das Vermögen nach einer Zahlung auf 0 oder darunter, gilt der Pfad als
gescheitert. Bei Gleichstand (Unterschied unter 1e-9) wählt die Politik den Kandidaten mit der geringsten
Streuung der Log-Renditen (Standardabweichung von `log(max(R, 1e-300))` der Bruttorenditen R, eine Bruttorendite 0
zählt also als `log(1e-300)`). Die Vorwärtssimulation wendet die Politik auf `n_sim` zufällige Pfade an (Kandidat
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
    # Raster und Rangfolge im Kern (core/slk_pla_research.h, goal_grid; bis 1.6.6 hier): Ziel und Startwert als
    # exakte Rasterpunkte, seit 1.6.5 ohne Rasterpunkte relativ näher als 1e-12 daneben
    ngr = Int(ceil(ngrid))
    # seit 1.7.0 mit den Zahlungen: folgt einer Einzahlung später eine Entnahme, reicht das Raster bis 20 max(goal,
    # start, Summe der Entnahmen) und über ihm gilt der Wert am oberen Rand (bis 1.6.6 1); letzter Wert: 1 = weniger
    # als 100 Szenariozeilen
    x_gg = Vector{Float64}(vcat(vec(Matrix{Float64}(R)), cf)); gg = Vector{Float64}(undef, 3 + ngr + 2 + K + 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_pla_goal_grid(x_gg, length(x_gg), Float64(S), Float64(K), Float64(start_value),
                                                         Float64(goal), Float64(ngr), 0.0, Float64(horizon), gg,
                                                         length(gg)))
    wmin = gg[1]; wmax = gg[2]; ng = Int(gg[3])
    grid = gg[3 .+ (1:ng)]
    risk_rank = gg[3 + ngr + 2 .+ (1:K)]
    gg[end] == 1 && @warn SimLev.chk_msg("m.goal_zeilen", S)
    # Rückwärtsrekursion im Kern (core/slk_pla_research.h, goal_dp; bis 1.4.3 hier in Julia); Gleichstand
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
Gezeichnete Gitterwerte (seit 1.7.0, im Kern pla_goal_keep): von min(goal / 20, start_value / 2) bis
max(3 goal, 2 start_value), bei goal <= 0 am Startwert (start_value / 20 bis 3 start_value); nur Werte > 0; ohne Wert
im Ausschnitt alle > 0.
"""
function _goal_keep(g, goal, start_value)
    x_g = Vector{Float64}(Float64.(g)); o = Vector{Float64}(undef, length(g))
    SimLev.CAbi.check(SimLev.SLib.simlev_c_pla_goal_keep(x_g, length(x_g), Float64(length(g)), Float64(goal), Float64(start_value),
                                                         o, length(o)))   # im Kern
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
    sv > 0 && _ana_hline(s, p, log10(sv); col = "#555555", dash = "2,3")   # seit 1.7.0: Startwert als Marke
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
