# Messbasis SimLev, Julia (tests/werkzeuge/bench). Aufgaben siehe README.md.
#
# Aufruf aus der Repo-Wurzel:
#   LC_ALL=C.UTF-8 julia --project=julia tests/werkzeuge/bench/bench.jl [ausgabe.csv] [aufgaben]
# aufgaben: kommagetrennt (z. B. T1,T8), Voreinstellung alle außer P1. P1 (= P1c1, P1c2) misst
# bootstrap mit cores = 1 und 2 (Threads; Julia mit `-t 2` starten) nur auf Anforderung.
# Je Aufgabe 1 Aufwärmlauf (erster_lauf_s; enthält in Julia die Kompilierung),
# dann 3 gemessene Läufe (Median, Min, Max). Ein Kern: cores = 1, wo die
# Funktion es kennt; Threads setzt run.py. Die Daten entstehen mit dem
# Zufall von SimLev (simlev_seed, SimLev.SLib; seit 1.0.0) und sind dieselben
# Zahlen wie in bench.R (Prüfsumme in der Ausgabe).

const OUT = length(ARGS) >= 1 ? ARGS[1] : joinpath("tests", "werkzeuge", "bench", "out", "julia.csv")
const ONLY = length(ARGS) >= 2 ? reduce(vcat, [a == "P1" ? ["P1c1", "P1c2"] : [String(a)] for a in split(ARGS[2], ",")]) : nothing
const RUNS = 3

const T_LOAD = @elapsed @eval using SimLev
using Dates, Printf, Logging

median(v) = (s = sort(v); n = length(s); isodd(n) ? s[(n + 1) ÷ 2] : (s[n ÷ 2] + s[n ÷ 2 + 1]) / 2)

const R = SimLev.SLib   # seit 1.0.0: Zufall von SimLev (vorher RRng)
const RB = SimLev.RBase

path(level, n, m, s) = level .* RB.r_cumprod(1 .+ R.rnorm(n, m, s))

# ── Daten wie bench.R ──
SimLev.simlev_seed(1); n = 10958
A = path(100, n, 3e-4, 0.01); B = path(50, n, 1e-4, 0.003)
# Tabellen als RFrame (seit 1.6.4 nimmt simulation() bzw. bootstrap() kein NamedTuple mehr)
d30 = RFrame(pairs((date = collect(Date(1995, 1, 1):Day(1):(Date(1995, 1, 1) + Day(n - 1))), A = A, B = B))...)
SimLev.simlev_seed(7); n = 7305
ak = path(100, n, 3e-4, 0.011); bo = path(100, n, 1e-4, 0.003); go = path(100, n, 2e-4, 0.009); em = path(100, n, 3e-4, 0.014)
d = RFrame(pairs((date = collect(Date(2000, 1, 1):Day(1):(Date(2000, 1, 1) + Day(n - 1))), aktien = ak, bonds = bo, gold = go, em = em))...)
W = reshape(1 .+ R.rnorm(30 * 2000, 0.05, 0.15), 30, 2000)

function sim_msgjr(n, om, al, ga, be, P, seed)
    SimLev.simlev_seed(seed); K = length(om)
    hk = om ./ (1 .- al .- ga ./ 2 .- be); s = 1; y = zeros(n)
    for t in 1:n
        if t > 1
            s = Int(first(R.sample(K, 1; prob = P[s, :]))); e = y[t-1]
            hk = om .+ (al .+ ga .* Float64(e < 0)) .* (e * e) .+ be .* hk
        end
        y[t] = sqrt(hk[s]) * first(R.rnorm(1))
    end
    y
end
y8 = sim_msgjr(2000, [2e-6, 2e-5], [0.02, 0.05], [0.04, 0.10], [0.92, 0.85], [0.99 0.01; 0.03 0.97], 7)

fp(x) = @sprintf("%.17g", RB.r_sum(vec(x)))
println("Daten: S30 ", fp(A), ", T ", fp(em), ", W ", fp(W), ", T8 ", fp(y8))
# seit 1.6.5 (Messung gegen 1.6.4): T10 drei Signale aus einer Kursreihe mit 10^6 Zeilen (Seed 3)
SimLev.simlev_seed(3); x10 = path(100, 1000000, 2e-4, 0.01)
s10 = [signal_sma(x10; n = 200), signal_volatility(x10; n = 20, threshold = 25), signal_momentum(x10; n = 60)]
println("Daten2: T10 ", fp(x10), ", Signale ", join([string(count(==(true), z["buy"]) + 2 * count(==(true), z["sell"])) for z in s10], " "))

st30 = create_strategy(A = asset_config("etf", "bnh"; share = 0.7), B = asset_config("etf", "bnh"; share = 0.3))
cfg = bootstrap_config((akt = "aktien",); input = "prices")
st = create_strategy(akt = asset_config("etf", "bnh"))
A4 = ["aktien", "bonds", "gold", "em"]
# seit 1.6.5: T3s Studie mit zwei Anlagen, Steuer und Rebalancing (Blocklänge fest 20, in 1.6.4 und 1.6.5 gleich);
# T9 bootstrap_pooled aus zwei Ländern (aktien, em als Spalte A)
cfg2 = bootstrap_config(SimLev.RList("akt" => "aktien", "bo" => "bonds"); input = "prices")
st2 = create_strategy("akt" => asset_config("etf", "bnh"; share = 0.6), "bo" => asset_config("etf", "bnh"; share = 0.4))
ds9 = SimLev.RList("x" => RFrame("date" => d["date"], "A" => d["aktien"]), "y" => RFrame("date" => d["date"], "A" => d["em"]))
# seit 1.6.6 (Messung gegen 1.6.5): T11 quantile_regression, n = 5 000, zwei Regressoren (Seed 11); T14 gleitender
# Median auf den ersten 200 000 Zeilen von x10. Aufgaben mit Funktionen, die es erst seit 1.6.6 gibt (T13, T14, T15),
# entfallen in älteren Ständen.
SimLev.simlev_seed(11); x11a = R.rnorm(5000); x11b = R.rnorm(5000); x11 = hcat(x11a, x11b); y11 = 1 .+ 0.5 .* x11a .- 0.3 .* x11b .+ R.rnorm(5000)
x14 = x10[1:200000]
println("Daten3: T11 ", fp(x11), " ", fp(y11))
const NEU166 = isdefined(SimLev, :indicator_ma)

const TASKS = [
    "S30" => () -> simulation(d30, st30; start_value = 1e4, dca = dca_plan(; value = 200, span = 1), rebalance = rebalance_plan(; unit = "quarter"), tax = tax_profile(; base_rate = 2)),
    # seit 1.6.6: T1 und T3 mit fester Blocklänge L = 20 (wie bis 1.6.4 der Standard), "auto"
    # (Standard seit 1.6.5) als eigene Aufgaben T1a und T3a
    "T1" => () -> bootstrap(d, cfg, "stationary"; n = 200, seed = 1, progress = false, path_length = 2520, params = SimLev.RList("L" => 20), cores = 1),
    "T1a" => () -> bootstrap(d, cfg, "stationary"; n = 200, seed = 1, progress = false, path_length = 2520, params = SimLev.RList("L" => "auto"), cores = 1),
    "T2" => () -> bootstrap(d, cfg, "garch"; n = 50, seed = 1, progress = false, path_length = 2520, cores = 1),
    "T3" => () -> bootstrap_study(d, cfg, "stationary"; n = 50, path_length = 2520, seed = 1, progress = false, params = SimLev.RList("L" => 20),
                                  strategies = (a = st,), cores = 1),
    "T3a" => () -> bootstrap_study(d, cfg, "stationary"; n = 50, path_length = 2520, seed = 1, progress = false, params = SimLev.RList("L" => "auto"),
                                   strategies = (a = st,), cores = 1),
    "T4" => () -> withdrawal_simulation(W, withdrawal_rule("constant"; rate = 4); start_value = 1e6),
    # Entnahme mit Steuern (Satz mit Kirchensteuer und Günstigerprüfung) und mit Tarifweg (Veranlagung je Planjahr)
    "T4s" => () -> withdrawal_simulation(W, withdrawal_rule("constant"; rate = 4); start_value = 1e6, base_rate = 2.5, cost_basis = 60,
                                         tax = SimLev.tax_profile(; church_tax = 9, guenstigerpruefung = true, income = SimLev.income_rate(30))),
    "T4t" => () -> withdrawal_simulation(W, withdrawal_rule("constant"; rate = 4); start_value = 1e6, base_rate = 2.5, cost_basis = 60,
                                         tax = SimLev.tax_profile(; church_tax = 9, guenstigerpruefung = true, income = SimLev.income_tariff(40000))),
    "T5" => () -> dependence_analysis(d, A4; copulas = false),
    "T6" => () -> portfolio_optimize(d; assets = A4, method = "min_cvar"),
    "T7" => () -> portfolio_optimize(d; assets = A4, method = "hrp"),
    "T8" => () -> SimLev.MsGarch._ms_garch_fit(y8, 2, "gjrGARCH"),
    "T3s" => () -> bootstrap_study(d, cfg2, "stationary"; n = 200, path_length = 2520, seed = 1, progress = false, params = SimLev.RList("L" => 20),
                                   strategies = SimLev.RList("a" => st2), sim_args = SimLev.RList("rebalance" => rebalance_plan(; unit = "quarter"),
                                                                                                  "tax" => tax_profile(; base_rate = 2)), cores = 1),
    "T4m" => () -> withdrawal_max_rate(W, withdrawal_rule("constant"); success = 0.9),
    "T9" => () -> bootstrap_pooled(ds9, "A"; n = 2000, years = 15, frequency = "month", seed = 1),
    "T10" => () -> signal_combine(s10[1], s10[2], s10[3]),
    # seit 1.6.6: max_sharpe (auch mit resample), quantile_regression, signal_sma auf 10^6 Zeilen, Indikatoren, Copulas
    "T6s" => () -> portfolio_optimize(d; assets = A4, method = "max_sharpe"),
    "T6r" => () -> portfolio_optimize(d; assets = A4, method = "max_sharpe", resample = 200, seed = 1),
    "T11" => () -> quantile_regression(y11, x11; tau = 0.05),
    "T12" => () -> signal_sma(x10; n = 200),
    "T13" => () -> indicator_ma(x10; n = 20),
    "T14" => () -> indicator_quantile(x14; n = 20, stat = "median"),
    "T15" => () -> copula_vine_fit(d; assets = A4),
    "T16" => () -> scenario_copula(d, A4; n = 10000, seed = 1),
    "P1c1" => () -> bootstrap(d, cfg, "stationary"; n = 400, seed = 1, progress = false, path_length = 2520, cores = 1),
    "P1c2" => () -> bootstrap(d, cfg, "stationary"; n = 400, seed = 1, progress = false, path_length = 2520, cores = 2),
]
any(t -> startswith(t, "P"), something(ONLY, String[])) && Threads.nthreads() < 2 &&
    @warn "P1: Julia läuft mit einem Thread; cores = 2 rechnet dann nacheinander (julia -t 2)"


function el(f)
    with_logger(NullLogger()) do
        redirect_stdio(stdout = devnull, stderr = devnull) do
            t = time_ns(); f(); (time_ns() - t) / 1e9
        end
    end
end

rows = Any[("Laden", "Julia", T_LOAD, T_LOAD, T_LOAD, T_LOAD)]
for (k, f) in TASKS
    (ONLY === nothing ? !startswith(k, "P") : k in ONLY) || continue
    (NEU166 || !(k in ("T13", "T14", "T15"))) || continue
    first_s = el(f)
    ts = [el(f) for _ in 1:RUNS]
    push!(rows, (k, "Julia", median(ts), minimum(ts), maximum(ts), first_s))
    @printf("%-4s median %.3f s (min %.3f, max %.3f; erster Lauf %.3f)\n", k, median(ts), minimum(ts), maximum(ts), first_s)
    flush(stdout)
end
mkpath(dirname(OUT))
open(OUT, "w") do io
    println(io, "aufgabe,sprache,median_s,min_s,max_s,erster_lauf_s")
    for r in rows
        @printf(io, "%s,%s,%.4f,%.4f,%.4f,%.4f\n", r...)
    end
end
println("-> ", OUT)
