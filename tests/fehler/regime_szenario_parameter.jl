# Regime, Szenarien, Signalanalyse und Parametersuche in Julia (Gegenstück zu
# tests/methodik/test-regime-szenario-parameter.R; Sollwerte und Herleitungen dort): Mindestzahl und Vergleich ohne
# Regime, Prüfung je Annahme im Entropy Pooling, Hansen-Hodrick-Gewichte und tatsächlicher Polynomgrad, Gleichstand
# nach dem eigenen Wert, gewichtetes Plateau, gleichmäßige ganzzahlige Ziehung, NA von param_range.
@testset "fehler: Regime, Szenarien, Parametersuche" begin
    using Random, LinearAlgebra
    function mit(f)
        p = Pipe(); tl = Test.TestLogger()
        r = redirect_stderr(p) do
            with_logger(tl) do
                f()
            end
        end
        close(p.in)
        return r, read(p, String), join([string(l.message) for l in tl.logs], " ")
    end
    tage(n) = Date(2012, 1, 2) .+ Day.(0:n-1)

    # Regimemodell: Mindestzahl 2 * max(50, 70) = 140 Perioden; loglik_1 und bic_1 von Hand; converged
    rng = MersenneTwister(3)
    R = 0.01 .* randn(rng, 141, 14)
    P = 100 .* exp.(vcat(zeros(1, 14), cumsum(R; dims = 1)))
    cols = ["x$j" for j in 1:14]
    d0 = RFrame("date" => tage(142), (cols[j] => P[:, j] for j in 1:14)...)
    d1 = RFrame("date" => tage(140), (cols[j] => P[1:140, j] for j in 1:14)...)
    msg = try mit(() -> regime_hmm(d1, cols; k = 2, frequency = "day")); "" catch ex; sprint(showerror, ex) end
    @test occursin("mindestens 140", msg)
    h, _, w = mit(() -> regime_hmm(d0, cols; k = 2, frequency = "day", n_start = 1))
    @test size(h["filtered"], 1) == 141 && occursin("241 Parameter", w)
    T = 400
    R2 = hcat(3e-4 .+ 0.01 .* randn(rng, T), 1e-4 .+ 0.02 .* randn(rng, T))
    P2 = 100 .* exp.(vcat(zeros(1, 2), cumsum(R2; dims = 1)))
    d = RFrame("date" => tage(T + 1), "a" => P2[:, 1], "b" => P2[:, 2])
    h, err, _ = mit(() -> regime_hmm(d, ["a", "b"]; k = 2, frequency = "day"))
    X = diff(log.(P2); dims = 1); mu = vec(sum(X; dims = 1)) ./ T; Xc = X .- mu'
    vq = (sum((X[:, 1] .- mu[1]) .^ 2) / (T - 1) + sum((X[:, 2] .- mu[2]) .^ 2) / (T - 1)) / 2
    S = Xc' * Xc ./ T + Diagonal(fill(1e-10 + 1e-6 * vq, 2))
    q = vec(sum((Xc / S) .* Xc; dims = 2))
    ll = sum(-0.5 .* (2 * log(2pi) + log(det(S)) .+ q))
    @test isapprox(h["loglik_1"], ll; rtol = 1e-9) && isapprox(h["bic_1"], -2 * ll + 5 * log(T); rtol = 1e-9)
    @test h["bic_1"] < h["bic"] && occursin("ein Modell ohne Regime", err)
    v = repeat(repeat([0.006, 0.02]; inner = 100), 3)
    d = RFrame("date" => tage(601), "a" => 100 .* exp.(cumsum(vcat(0.0, v .* randn(MersenneTwister(5), 600)))))
    h, _, _ = mit(() -> regime_hmm(d, "a"; k = 2, frequency = "day", n_start = 1))
    it = h["iterations"]
    r, _, w = mit(() -> regime_hmm(d, "a"; k = 2, frequency = "day", n_start = 1, max_iter = it))
    @test r["converged"] === true && r["iterations"] == it && !occursin("Iterationsgrenze", w)
    r, _, w = mit(() -> regime_hmm(d, "a"; k = 2, frequency = "day", n_start = 1, max_iter = it - 1))
    @test r["converged"] === false && occursin("Iterationsgrenze", w)

    # Ausreißer am Rand (seit 1.7.1): kein Abbruch, Varianz je Zustand >= 1e-3 x Datenvarianz, konvergiert
    rng = MersenneTwister(7)
    for (pos, m) in ((250, 8), (1, 6))
        x = 0.01 .* randn(rng, 250)
        x[pos] = sum(x) / 250 + m * sqrt(sum((x .- sum(x) / 250) .^ 2) / 249)
        d = RFrame("date" => tage(251), "a" => 100 .* exp.(cumsum(vcat(0.0, x))))
        h, _, _ = mit(() -> regime_hmm(d, "a"; k = 2, frequency = "day"))
        X = diff(log.(collect(d["a"]))); v = sum((X .- sum(X) / length(X)) .^ 2) / length(X)
        vol = h["volatility"][:, 1]
        @test h["converged"] === true
        @test all((vol ./ 100) .^ 2 ./ h["ppy"] .>= 1e-3 * v)
        @test minimum(vol) / maximum(vol) > 0.01
    end

    # Entropy Pooling: je Annahme an ihrer eigenen Größe
    rng = MersenneTwister(2); n = 400
    s = RFrame("A" => vcat(0.05, -0.05 .+ 0.099 .* rand(rng, n - 1)), "N" => 1000 .+ 50 .* randn(rng, n))
    ep, _, w = mit(() -> scenario_entropy_pooling(s, ["A"], [view_mean("A", 0.08), view_mean("N", 1e6; op = "<=")];
                                                  states = ["N"]))
    @test occursin("1 Bedingung(en)", w) && occursin("effective_n", w) && ep["effective_n"] < 2
    ep, _, w = mit(() -> scenario_entropy_pooling(s, ["A"], [view_mean("A", 0.01), view_mean("N", 1e6; op = "<=")];
                                                  states = ["N"]))
    @test w == "" && isapprox(sum(collect(ep["prob"]) .* collect(s["A"])), 0.01; rtol = 1e-6)

    # Signalanalyse: Spread seit 1.7.1 mit der Varianz der Differenz aus den Tagesrenditen (Herleitung in
    # test-regime-szenario-parameter.R): Gewichte w der Stichtage t0 auf den Tagen t0 + 1 ... t0 + h
    function tage_var(P, t0, w, h)
        r = [NaN; P[2:end] ./ P[1:end-1] .- 1]; W = zeros(length(P)); drin = falses(length(P))
        for (a, g) in zip(t0, w)
            W[a+1:a+h] .+= g; drin[a+1:a+h] .= true
        end
        rq = sum(r[drin]) / count(drin)
        return sum(W[drin] .^ 2 .* (r[drin] .- rq) .^ 2)
    end
    rng = MersenneTwister(7); n = 160
    d = RFrame("date" => Date(2018, 1, 1) .+ Day.(0:n-1), "p" => 100 .* cumprod(1 .+ 5e-4 .+ 0.01 .* randn(rng, n)),
               "s" => randn(rng, n))
    sa = signal_analysis(d, "s", "p"; horizon = 6, step = 2, bins = 3, degree = 0)
    @test sa["test"] == "hansen_hodrick"
    f = Float64.(collect(sa["data"]["forward"])); b = Int.(sa["data"]["bin"].codes)
    t0 = 1 .+ 2 .* (0:length(f)-1); w = (b .== 3) ./ count(b .== 3) .- (b .== 1) ./ count(b .== 1)
    tt = (sum(f[b .== 3]) / count(b .== 3) - sum(f[b .== 1]) / count(b .== 1)) /
         sqrt(tage_var(Float64.(collect(d["p"])), t0, w, 6))
    @test isapprox(sa["spread"]["t"], tt; rtol = 1e-12)
    @test occursin("t nach Hansen-Hodrick", sprint(show, MIME("text/plain"), sa))
    # se und t NA bei Varianz 0 (alle Stichtage eines Bereichs innerhalb von 59 Abständen), Quantilsgrenzen aus i / bins
    rng = MersenneTwister(3); n = 160
    d = RFrame("date" => Date(2018, 1, 1) .+ Day.(0:n-1), "p" => 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n)),
               "s" => collect(1.0:n))
    sa, _, w = mit(() -> signal_analysis(d, "s", "p"; horizon = 60, step = 1, bins = 3, degree = 0))
    @test w == "signal_analysis: Standardfehler (se) und t sind in 3 Zeile(n) NA (Bereiche bzw. alle Stichtage): " *
               "Alle Stichtage dort liegen innerhalb eines Horizonts, die Varianz des Mittels ist daher 0."
    @test all(isnan, collect(sa["bins"]["se"])) && all(isnan, collect(sa["bins"]["t"])) && isfinite(sa["overall"]["t"])
    n = 135; x = fill(NaN, n); x[1:5:n-5] = Float64.(randperm(rng, 26))
    d = RFrame("date" => Date(2018, 1, 1) .+ Day.(0:n-1), "p" => 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n)),
               "x" => x, "y" => 3 .* x .+ 7)
    a = signal_analysis(d, "x", "p"; horizon = 5, degree = 0); bb = signal_analysis(d, "y", "p"; horizon = 5, degree = 0)
    @test collect(a["bins"]["n"]) == [5, 5, 5, 5, 6]
    @test a["data"]["bin"].codes == bb["data"]["bin"].codes
    rng = MersenneTwister(9); m = 240
    d = RFrame("date" => Date(2016, 1, 1) .+ Day.(0:m-1), "p" => 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, m)),
               "s" => repeat([1, 2, 3, 4, 4 + 1e-10, 4 + 2e-10], 40))
    sa, _, w = mit(() -> signal_analysis(d, "s", "p"; horizon = 5, bins = 3, degree = 4))
    @test occursin("Grad 4 ist nicht vollst", w) && sa["fit"]["model"]["degree"] == 3

    # Parametersuche: Gleichstand nach dem eigenen Wert, gewichtetes Plateau, ganzzahlige Ziehung, NA
    st = create_strategy(A = asset_config("etf", "signal"; signal_buy = "buy", signal_sell = "sell"))
    bld = p -> Dict("strategy" => st, "signal" => df -> signal_sma(df["A"]; n = Int(p["n"]), band = p["band"]))
    rng = MersenneTwister(1)
    da = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:299), "A" => 100 .* cumprod(1 .+ 3e-4 .+ 0.011 .* randn(rng, 300)))
    ps, _, _ = mit(() -> param_search(da, bld, param_space(n = [10, 30], band = [0, 1]); burn_in = 40))
    obj = ps["objective"]
    for vv in ([0.1, 0.9, 0.3, 0.2], [0.5, 0.5, Inf, 0.5])
        qq = copy(ps); res = copy(ps["results"]); res[obj] = vv; qq["results"] = res
        sm = SimLev.ParamSearch._summary_ps(qq)
        @test collect(sm["best_plateau"]["id"])[1] == collect(res["id"])[argmax(vv)]
    end
    pw = collect(param_plateau(ps; weighted = true)["plateau_mean"])
    @test pw == collect(param_plateau(ps)["plateau_mean"])              # 2 x 2: alle Punkte vier Nachbarn (M = valid)
    u = ((0:9999) .+ 0.5) ./ 10000
    zz = SimLev.ParamSearch._ps_map(param_range(1, 5; integer = true), u)
    @test [count(==(k), zz) for k in 1:5] == fill(2000, 5)
    @test param_range(1, 5; n = 2.7, step = 1)["n"] === missing
end
