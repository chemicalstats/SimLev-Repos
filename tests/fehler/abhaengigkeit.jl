# Abhängigkeit in Julia (Gegenstück zu tests/methodik/test-abhaengigkeit.R; Sollwerte und Herleitungen dort): Teiler der
# Randabhängigkeit, p-Wert und gültige Wiederholungen des Regimevergleichs, Vergleich der DCC mit konstanter
# Korrelation, Randhinweis für den zweiten Copula-Parameter, Bootstrap-Intervalle von tail_covar und früher Abbruch
# unerfüllbarer Stress-Bänder. Dazu (Python: tests/fehler/test_schutz.py): geprüfter Eingang
# sl_cop_valid ohne Bindung über ccall.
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

    # Copula-Standard seit 1.7.1 (Sollwerte aus der Definition, Daten ohne Zufall wie in R und Python)
    ci = collect(1.0:300.0)
    ca = mod.(ci .* 0.6180339887498949, 1.0); cb = mod.(ci .* ci .* 0.7548776662466927 .+ 0.3, 1.0)
    cy = 0.15 .* ca .+ mod.(ci .* 0.41421356237 .+ 0.1, 1.0)
    f = still(() -> copula_fit(ca, cb)); fa = still(() -> copula_fit(ca, cb; criterion = "aic"))
    fb = still(() -> copula_fit(ca, cb; criterion = "bic"))
    @test SimLev.attrs(f)["tau"] < 0 && minimum(col(fb, "bic")) >= 0
    @test col(fa, "family")[1] == "clayton_270" && col(fa, "aic")[1] < 0
    @test col(f, "family")[1] == "independence" && isnan(col(f, "par1")[1]) && isnan(col(f, "par2")[1])
    @test all(col(f, k)[1] == 0.0 for k in ("loglik", "aic", "bic", "lambda_lower", "lambda_upper"))
    for k in ("family", "loglik", "aic", "bic", "lambda_lower", "lambda_upper")
        @test isequal(col(f, k)[2:end], col(fa, k))
    end
    @test isequal(col(f, "par1")[2:end], col(fa, "par1")) && isequal(col(f, "par2")[2:end], col(fa, "par2"))
    g = still(() -> copula_fit(ca, cy)); ga = still(() -> copula_fit(ca, cy; criterion = "aic"))
    @test col(g, "family") == col(ga, "family") && isequal(col(g, "aic"), col(ga, "aic")) && col(g, "family")[1] == "gaussian"
    @test minimum(col(still(() -> copula_fit(ca, cy; criterion = "bic")), "bic")) < 0
    @test col(still(() -> copula_fit(ca, cb; families = "all")), "family") == col(f, "family")
    f6n = ["gaussian", "t", "clayton_90", "clayton_270", "gumbel_90", "gumbel_270", "frank", "joe_90", "joe_270"]
    @test col(copula_fit(ca, cb; families = f6n), "family") == col(fa, "family")
    @test col(copula_fit(ca, cb; families = f6n, criterion = "bic_aic"), "family") == col(f, "family")
    @test_throws ErrorException copula_fit(ca, cb; criterion = "aicc")
    CX = RFrame("a" => ca, "b" => cb)
    v = still(() -> copula_vine_fit(CX))
    @test v["criterion"] == "bic_aic" && col(v["pairs"], "family") == ["independence"]
    @test col(still(() -> copula_vine_fit(CX; criterion = "aic"))["pairs"], "family") == ["clayton_270"]
    vy = still(() -> copula_vine_fit(RFrame("a" => ca, "y" => cy)))
    @test col(vy["pairs"], "family") == ["gaussian"] && col(vy["pairs"], "aic")[1] == col(g, "aic")[1]
    @test occursin("Kriterium AIC, Unabhängigkeit nach BIC", sprint(show, MIME"text/plain"(), v))
    @test still(() -> scenario_copula(CX, ["a", "b"]; n = 200, families = "all", seed = 1))["copula"]["family"] == "independence"
    # Galambos und Tawn experimentell: nur mit Namen, Hinweis einmal je Sitzung und Funktion
    SimLev._experimentell_neu()
    try
        withenv("SIMLEV_EXPERIMENTAL" => nothing) do
            @test mit(() -> copula_fit(ca, cb; families = "all"))[2] == ""
            @test !any(occursin("galambos", x) || occursin("tawn", x) for x in col(copula_fit(ca, cb), "family"))
            @test occursin("copula_fit(families: galambos, tawn1, tawn2) ist experimentell",
                           mit(() -> copula_fit(ca, cb; families = ["gaussian", "galambos_90"]))[2])
            @test mit(() -> copula_fit(ca, cb; families = ["tawn2_270"]))[2] == ""
            @test occursin("copula_vine_fit(families: galambos, tawn1, tawn2) ist experimentell",
                           mit(() -> copula_vine_fit(CX; families = ["gumbel", "tawn1"]))[2])
            @test occursin("scenario_copula(families: galambos, tawn1, tawn2) ist experimentell",
                           mit(() -> scenario_copula(CX, ["a", "b"]; n = 50, families = "galambos", seed = 1))[2])
        end
        SimLev._experimentell_neu()
        withenv("SIMLEV_EXPERIMENTAL" => "0") do
            @test mit(() -> copula_fit(ca, cb; families = "galambos"))[2] == ""
        end
    finally
        SimLev._experimentell_neu()
    end

    # Geprüfte Eingänge des Kerns ohne Bindung (ccall auf libslc; die Aufrufer im Kern rufen die inneren
    # Rechenfunktionen slc_* ohne Längenprüfung): je Eingang ein gültiger Aufruf und einer mit falscher Länge
    # ("interner Fehler: …")
    @testset "Eingänge ohne Bindung" begin
        sl_ruf(f) = (cx = SimLev.SLib._ctx(); st = f(cx);
                     try SimLev.SLib._finish(cx, st); nothing catch e; e isa ErrorException ? e.msg : rethrow() end)
        v = Ref{Cint}(-1); par = [0.5, 4.0]
        cop_valid(cx, np, p) = ccall((:sl_cop_valid, SimLev.SLib.LIBSLC), Cint,
                                     (Ptr{Cvoid}, Cint, Cint, Int64, Ptr{Float64}, Ref{Cint}), cx, 2, 0, np, p, v)
        @test sl_ruf(cx -> cop_valid(cx, 2, par)) === nothing && v[] == 1          # t-Copula (Familie 2), rho 0.5, nu 4
        @test sl_ruf(cx -> cop_valid(cx, 2, [1.5, 4.0])) === nothing && v[] == 0   # rho außerhalb (-1, 1)
        @test sl_ruf(cx -> cop_valid(cx, 1, par)) == "interner Fehler: sl_cop_valid: par hat 1 statt mindestens 2 Werte"
    end
end
