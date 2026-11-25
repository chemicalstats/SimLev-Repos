# Modellverfahren des Bootstraps in Julia (Gegenstück zu tests/methodik/test-bootstrap-modelle.R; Sollwerte und
# Herleitungen dort): Langfrist-Varianz des MS-GARCH aus der stationären Verteilung, Rückfall der GARCH-Schätzung auf
# konstante Schwankung, Spiegelung um das Spaltenmittel (reset), Kopplung joint und Abbruch mit Rat (evt),
# Standardverfahren, gleichmäßige Pfadauswahl, Richtung und Wilson-Intervall der Studienauswertung.
@testset "fehler: Bootstrap-Modelle" begin
    q(f) = redirect_stderr(f, devnull)
    SLm = SimLev.SLib
    ms_unc(om, al, be, ga, P) = begin
        n = 40; reg = Int32[isodd(i) ? 1 : 2 for i in 1:n]
        SLm.bst_ms_info(0.01 .* sin.(Float64.(1:n)), reg, fill(1e-4, n), Float64.(om), Float64.(al), Float64.(be),
                        Float64.(ga), P, false, false)[4]
    end
    P0 = fill(0.5, 2, 2)
    @test isapprox(ms_unc([1e-6, 4e-6], [0.05, 0.1], [0.9, 0.8], [0.0, 0.0], P0), [2.5e-5, 3.5e-5]; rtol = 1e-13)
    @test isapprox(ms_unc([1e-6, 4e-6], [0.03, 0.06], [0.9, 0.8], [0.04, 0.08], P0), [2.5e-5, 3.5e-5]; rtol = 1e-13)
    # beharrende Regime: geschlossene Lösung des linearen Systems (Herleitung in test-bootstrap-modelle.R)
    P = [0.99 0.01; 0.02 0.98]
    om = [2e-6, 1e-5]; al = [0.05, 0.1]; be = [0.9, 0.8]; ga = [0.04, 0.08]
    # zwei Zustände: pi = (p21, p12) / (p12 + p21); 2 x 2-Systeme mit der Cramerschen Regel
    pi_ = [P[2, 1], P[1, 2]] ./ (P[1, 2] + P[2, 1])
    l2(A, b) = (dt = A[1, 1] * A[2, 2] - A[1, 2] * A[2, 1];
                [(b[1] * A[2, 2] - A[1, 2] * b[2]) / dt, (A[1, 1] * b[2] - b[1] * A[2, 1]) / dt])
    E2 = [1.0 0.0; 0.0 1.0]
    mv(A, x) = [A[1, 1] * x[1] + A[1, 2] * x[2], A[2, 1] * x[1] + A[2, 2] * x[2]]   # Matrix mal Vektor
    a = al .+ ga ./ 2
    Am = zeros(2, 2); cc = zeros(2)
    for k in 1:2
        r = l2(E2 .- be[k] .* P, E2[:, k])
        cc[k] = om[k] * sum(r .* pi_); Am[k, :] = a[k] .* mv(P, r)
    end
    d = l2(E2 .- Am, cc)
    soll = [l2(E2 .- be[k] .* permutedims(P), om[k] .* pi_ .+ a[k] .* mv(permutedims(P), d))[k] / pi_[k] for k in 1:2]
    @test isapprox(ms_unc(om, al, be, ga, P), soll; rtol = 1e-12)

    # Randlösung -> konstante Schwankung
    t2 = (1:300) .* sqrt(2)
    e = 0.01 .* (t2 .- floor.(t2) .- 0.5) .+ 3e-4
    f = q(() -> SLm.fit_garch11(e; quiet = true))
    @test f["method"] == "konstant"
    m = sum(e) / length(e); v = sum((e .- m) .^ 2) / (length(e) - 1)
    @test isapprox([f["mu"], f["omega"], f["s2_init"]], [m, v, v]; rtol = 1e-13) && f["persistence"] == 0.0
    bk = q(() -> bootstrap(RFrame("a" => fill(1.0003, 120)), bootstrap_config(Dict("a" => "a")); method = "garch", n = 1,
                           seed = 1, cores = 1, progress = false))
    pk = bk["paths"][1]
    @test isapprox(pk isa RFrame ? pk["a"] : pk.data[:, 1], 100 .* cumprod(vcat(1.0, fill(1.0003, 120))); rtol = 1e-13)

    # reset: Spiegelung 2 mu - v (p_break = 1: Zeilen 1, 3, 5, 7 gespiegelt)
    cfg = bootstrap_config(Dict("a" => "a"))
    dr = RFrame("a" => [1.01, 0.99, 1.02, 1.00, 1.03, 0.98, 1.01, 0.97])
    br = q(() -> bootstrap(dr, cfg; method = "reset", n = 1, params = SimLev.RList("p_break" => 1.0), seed = 1, cores = 1,
                           progress = false))
    pr = br["paths"][1]
    @test isapprox(pr isa RFrame ? pr["a"] : pr.data[:, 1],
                   100 .* cumprod([1, 0.9925, 0.99, 0.9825, 1.00, 0.9725, 0.98, 0.9925, 0.97]); rtol = 1e-13)
    fehler(f) = try q(f); "" catch err; sprint(showerror, err) end
    @test occursin("Zeile 3 der Spalte 'a' ist >= 2",
                   fehler(() -> bootstrap(RFrame("a" => [1.01, 0.99, 2.5, 1.00]), cfg; method = "reset", n = 1, progress = false)))
    @test occursin("Zeile 4 der Spalte 'a' liegt nicht unter dem doppelten Spaltenmittel",
                   fehler(() -> bootstrap(RFrame("a" => [0.3, 0.3, 0.3, 1.5, 0.3, 0.3]), cfg; method = "reset", n = 1,
                                          progress = false)))

    # evt: Standard joint, Abbruch mit Rat bzw. bei gleichen Überschreitungen
    @test cfg["cross"] == "joint"
    t = 1:400
    u = ((t .* sqrt(2)) .% 1.0) .* 0.98 .+ 0.01
    av = 1 .+ 0.02 .* SimLev.SLib.qnorm.(Float64.(u))
    @test occursin("nur 3 Werte jenseits der Schwelle",
                   fehler(() -> bootstrap(RFrame("a" => av[1:60]), cfg; method = "evt", n = 1, progress = false)))
    a10 = av[1:200]; a10[sortperm(a10)[1:10]] .= minimum(a10) - 0.01
    @test occursin("nicht bestimmbar: alle 10 Werte",
                   fehler(() -> bootstrap(RFrame("a" => a10), cfg; method = "evt", n = 1, progress = false)))

    # Standardverfahren, Pfadauswahl, Richtung, Wilson
    bs = q(() -> bootstrap(RFrame("a" => 1 .+ e[1:200]), cfg; n = 2, seed = 1, cores = 1, progress = false))
    @test bs["method"] == "stationary"
    @test SLm.dep_path_pick(10, 4.0; regel = 1) == Int32[1, 3, 6, 8]
    @test SLm.dep_path_pick(9, 3.0; regel = 1) == Int32[1, 4, 7]
    @test [SLm.bst_richtung(x; regel = 1) for x in ("sd", "lpm", "taxes", "max_drawdown", "cagr", "sharpe", "skewness",
                                                    "eigene")] == [1, 1, 1, 1, 0, 0, 2, 2]
    @test [SLm.bst_richtung(x) for x in ("sd", "max_drawdown", "skewness")] == [0, 1, 0]
    rv = SimLev.SignalsCore.research_vec
    w0 = rv(33, vcat(zeros(1000), ones(1000)), Float64[0, 1000, 1000, 0, 1], 8)
    @test w0[7] == 0.0 && isapprox(w0[8], 3.841458820694124 / 1003.841458820694; rtol = 1e-12)
    w5 = rv(33, vcat([1.0, 1, 0, 0], ones(4)), Float64[0, 4, 4, 0, 1], 8)
    @test isapprox(w5[7:8], [0.5 - 0.3499610108478506, 0.5 + 0.3499610108478506]; rtol = 1e-12)
end
