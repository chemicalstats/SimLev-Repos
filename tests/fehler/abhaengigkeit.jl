# Abhängigkeit in Julia (Gegenstück zu tests/methodik/test-abhaengigkeit.R; Sollwerte und Herleitungen dort): Teiler der
# Randabhängigkeit, p-Wert und gültige Wiederholungen des Regimevergleichs, Vergleich der DCC mit konstanter
# Korrelation, Randhinweis für den zweiten Copula-Parameter, Bootstrap-Intervalle von tail_covar und früher Abbruch
# unerfüllbarer Stress-Bänder.
@testset "fehler: Abhängigkeit" begin
    using Random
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
    still(f) = mit(f)[1]
    col(t, k) = collect(t[k])

    # Randabhängigkeit: y = x genau 1; Handrechnung mit zehn Paaren; kein Rang im Rand -> NA
    rng = MersenneTwister(1)
    for n in (100, 333, 997)
        x = randn(rng, n)
        q = [v for v in (0.01, 0.03, 0.05, 0.07, 0.1, 0.2) if v * (n + 1) >= 1]
        t = tail_dependence(x, x; q = q)
        @test col(t, "lower") == ones(length(q)) && col(t, "upper") == ones(length(q))
    end
    t = tail_dependence(collect(1.0:10.0), [3.0, 1, 2, 4, 5, 6, 7, 8, 9, 10]; q = [0.25])
    @test col(t, "lower") == [0.5] && col(t, "upper") == [1.0]
    t = tail_dependence(randn(rng, 50), randn(rng, 50); q = [0.01, 0.1])
    @test isnan(col(t, "lower")[1]) && isnan(col(t, "upper")[1]) && isfinite(col(t, "lower")[2])

    # p-Wert mit Zuschlag: 2 / (B + 1), alle Wiederholungen gültig
    function regime(n, hoch, tief, seed)
        r = MersenneTwister(seed)
        infl = 2 .+ cumsum(0.05 .* randn(r, n)); e1 = randn(r, n); e2 = randn(r, n)
        rho = [v > sort(infl)[div(n, 2)] ? hoch : tief for v in infl]
        RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1), "stocks" => 100 .* exp.(cumsum(0.01 .* e1)),
               "bonds" => 100 .* exp.(cumsum(0.005 .* (rho .* e1 .+ sqrt.(1 .- rho .^ 2) .* e2))), "inflation" => infl)
    end
    d = regime(1500, 0.9, -0.3, 1)
    for B in (19, 49)
        da = still(() -> dependence_analysis(d, ["stocks", "bonds"]; conditions = "inflation", B = B, seed = 1, dcc = false,
                                             copulas = false, frequency = "day", n_regimes = 2))
        df = da["differences"]
        @test col(df, "p_pearson") == [2 / (B + 1)] && col(df, "p_spearman") == [2 / (B + 1)]
        @test col(df, "n_boot") == [B]
    end

    # zu wenige gültige Wiederholungen: NA mit Warnung genau bei n_boot < B / 2
    r5 = MersenneTwister(5); n = 61
    d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1), "stocks" => 100 .* exp.(cumsum(0.01 .* randn(r5, n))),
               "bonds" => 100 .* exp.(cumsum(0.01 .* randn(r5, n))), "state" => vcat(zeros(50), ones(11)))
    gesehen = Set{Bool}()
    for s in 1:8
        da, _, w = mit(() -> dependence_analysis(d, ["stocks", "bonds"]; conditions = "state", B = 99, seed = s, dcc = false,
                                                 copulas = false, frequency = "day",
                                                 breaks = Dict("state" => [-Inf, 0.5, Inf])))
        df = da["differences"]; nb = col(df, "n_boot")[1]; wenige = nb < 99 / 2
        push!(gesehen, wenige)
        @test isnan(col(df, "p_pearson")[1]) == wenige
        @test occursin("Bootstrap-Wiederholungen gültig", w) == wenige
    end
    @test gesehen == Set([true, false])

    # DCC: Likelihood-Quotient gegen konstante Korrelation von Hand
    r1 = MersenneTwister(1); n = 600
    e = randn(r1, n, 2); rt = 0.5 .+ 0.3 .* sin.((1:n) ./ 40)
    R = hcat(0.01 .* e[:, 1], 0.01 .* (rt .* e[:, 1] .+ sqrt.(1 .- rt .^ 2) .* e[:, 2]))
    fit = still(() -> dependence_dcc(R))
    z = Matrix{Float64}(fit["z"]); z1 = z[:, 1]; z2 = z[:, 2]
    m1 = sum(z1) / n; m2 = sum(z2) / n
    rho = sum((z1 .- m1) .* (z2 .- m2)) / sqrt(sum((z1 .- m1) .^ 2) * sum((z2 .- m2) .^ 2))
    l0 = -0.5 * sum(log(1 - rho^2) .+ (z1 .^ 2 .- 2 * rho .* z1 .* z2 .+ z2 .^ 2) ./ (1 - rho^2) .- z1 .^ 2 .- z2 .^ 2)
    @test isapprox(fit["loglik_const"], l0; rtol = 1e-10)
    @test isapprox(fit["lr_stat"], 2 * (fit["loglik"] - l0); rtol = 1e-9, atol = 1e-12)
    @test isapprox(fit["p_value"], exp(-fit["lr_stat"] / 2); rtol = 1e-12)

    # copula_fit: nu der t-Copula an 2 mit Hinweis
    r3 = MersenneTwister(3); n = 1000
    zz = randn(r3, n, 2) * [1.0 0.5; 0.0 sqrt(0.75)]
    w = sqrt.([sum(randn(r3, 1) .^ 2) for _ in 1:n])
    cf, err, _ = mit(() -> copula_fit(zz[:, 1] ./ w, zz[:, 2] ./ w; families = ["t", "gaussian"]))
    @test isapprox(col(cf, "par2")[findfirst(==("t"), col(cf, "family"))], 2; atol = 1e-12)
    @test occursin("zweite Parameter der Familie 't' liegt am Rand des Suchbereichs (2, Grenze 2)", err)

    # tail_covar: Bootstrap nur auf Wunsch, Punktschätzung unverändert
    r1 = MersenneTwister(1); n = 3 * 365
    ee = randn(r1, n)
    dc = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1), "aktien" => 100 .* cumprod(1 .+ 0.01 .* ee))
    dc["anleihen"] = 100 .* cumprod(1 .+ 0.004 .* (0.3 .* ee .+ randn(r1, n)))
    dc["portfolio"] = 0.6 .* dc["aktien"] .+ 0.4 .* dc["anleihen"]
    a0 = tail_covar(dc, "portfolio", ["aktien", "anleihen"]; q = 0.05)
    @test !("beta_se" in names(a0["summary"])) && !haskey(a0, "B")
    b = tail_covar(dc, "portfolio", ["aktien", "anleihen"]; q = 0.05, B = 49, seed = 1)
    s = b["summary"]
    @test col(s, "beta") == col(a0["summary"], "beta") && col(s, "delta_covar") == col(a0["summary"], "delta_covar")
    @test all(col(s, "beta_lower") .<= col(s, "beta_upper")) && col(s, "B_failed") == [0, 0] && b["B"] == 49
    @test col(tail_covar(dc, "portfolio", ["aktien", "anleihen"]; q = 0.05, B = 49, seed = 1)["summary"], "beta_upper") ==
          col(s, "beta_upper")
    @test occursin("90%-KI", sprint(show, MIME("text/plain"), b))

    # Stress: unerfüllbare Bänder brechen nach dem ersten aussichtslosen Block ab
    r1 = MersenneTwister(1); n = 500
    L = [1.0 0.0 0.0; 0.9 sqrt(0.19) 0.0; 0.9 0.9 * 0.1 / sqrt(0.19) sqrt(1 - 0.81 - (0.09 / sqrt(0.19))^2)]
    zz = randn(r1, n, 3) * L'
    ds = RFrame("date" => Date(2010, 1, 1) .+ Week.(0:n-1), "A" => 100 .* exp.(cumsum(0.02 .* zz[:, 1])),
                "B" => 100 .* exp.(cumsum(0.02 .* zz[:, 2])), "C" => 100 .* exp.(cumsum(0.02 .* zz[:, 3])))
    st = RList("A" => [0, 0.001], "B" => [0.999, 1], "C" => [0, 0.001])
    m1 = try still(() -> scenario_copula(ds, ["A", "B", "C"]; family = "gaussian", stress = st, seed = 1)); "" catch ex; sprint(showerror, ex) end
    @test occursin("bei 1e+05 Ziehungen", m1)
    m2 = try still(() -> scenario_copula(ds, ["A", "B", "C"]; families = ["gaussian"], stress = st, seed = 1)); "" catch ex; sprint(showerror, ex) end
    @test occursin("bei 4e+04 Ziehungen", m2)
end
