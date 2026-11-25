# Sharpe-Tests in entarteten Fällen, max_sharpe ohne Überrendite, Verzögerung der Signale, Zielvolatilität für das
# Depot, Canary-Anlagen ohne Score, Rebalancing-Auslöser und eine Renditereihe als Vector{Any} in Julia (Gegenstück zu
# tests/methodik/test-signale-taktik.R; Sollwerte und Herleitungen dort).
@testset "fehler: Signale und Taktik" begin
    SL = SimLev
    function mit_stderr(f)
        p = Pipe()
        r = redirect_stderr(p) do
            with_logger(NullLogger()) do
                f()
            end
        end
        close(p.in)
        return r, read(p, String)
    end
    werte(v) = Float64[Float64(z) for z in (v isa SL.RVector ? v.values : v)]
    x = 4e-4 .+ 0.01 .* sin.((1:260) .* 0.913) .+ 0.004 .* cos.((1:260) .* 2.71)
    # sharpe_test: proportionale Reihen p = 1 mit Hinweis
    for c in (2.0, 0.5, 0.37, 7.3)
        r, err = mit_stderr(() -> SL.AnalysisTests.sharpe_test(x, c .* x; frequency = "day"))
        @test werte(r)[3:6] == [0.0, 0.0, 0.0, 1.0]
        @test occursin("proportional", err)
    end
    r, err = mit_stderr(() -> SL.AnalysisTests.sharpe_test(x, x; frequency = "day"))
    @test werte(r)[6] == 1.0 && !occursin("proportional", err)
    r, err = mit_stderr(() -> SL.AnalysisTests.sharpe_test(x, -2 .* x; frequency = "day"))
    @test werte(r)[6] < 1 && werte(r)[4] > 0
    # Vector{Any} ist keine Renditereihe (wie eine Liste in R und ein Objektfeld in Python)
    @test_throws r"muss ein SimLevResult oder ein data.frame" SL.AnalysisTests.sharpe_test(Any[1], Any[2])
    # sharpe_deflated mit einer Spalte
    R1 = reshape(x, :, 1)
    @test_logs (:warn, r"Ersatzwert 1/\(T - 1\).*T = 260") match_mode = :any SL.Overfitting.sharpe_deflated(R1; frequency = "day", n_trials = 100)
    d = with_logger(NullLogger()) do
        SL.Overfitting.sharpe_deflated(R1; frequency = "day", n_trials = 100)
    end
    @test isapprox(d["var_sr"], 252 / 259; rtol = 1e-12)
    @test isapprox(d["sr0"], sqrt(252 / 259) * 2.50759; rtol = 2e-6)
    d2 = SL.Overfitting.sharpe_deflated(R1; frequency = "day", n_trials = 10, var_sr = 0.04)
    @test isapprox(d2["sr0"], 0.2 * 1.53875; rtol = 2e-6)
    # max_sharpe ohne Überrendite
    u = repeat([1.0, -1, 1, -1], 26); v = repeat([1.0, 1, -1, -1], 26)
    R = RFrame("a" => 2e-4 .+ 0.01 .* u, "b" => 1e-4 .+ 0.02 .* v)
    @test_logs (:warn, r"Minimum-Varianz") match_mode = :any SL.Optimize.portfolio_optimize(R; method = "max_sharpe", risk_free = 50)
    o = with_logger(NullLogger()) do
        SL.Optimize.portfolio_optimize(R; method = "max_sharpe", risk_free = 50)
    end
    @test isapprox(werte(o["weights"]), [0.8, 0.2]; atol = 1e-8)
    o = SL.Optimize.portfolio_optimize(R; method = "max_sharpe", risk_free = 0)
    @test isapprox(werte(o["weights"]), [8 / 9, 1 / 9]; atol = 1e-8)
    # lag = 0: Hinweis, Zahlen gleich
    k = 100 .* cumprod(1 .+ 0.01 .* sin.((1:400) .* 0.37))
    a, err0 = mit_stderr(() -> SL.Signals.signal_sma(k; n = 50))
    b, err1 = mit_stderr(() -> SL.Signals.signal_sma(k; n = 50, lag = 1))
    @test occursin("lag = 0", err0) && !occursin("lag = 0", err1)
    @test Bool.(b["buy"]) == vcat(false, Bool.(a["buy"])[1:end-1])
    # Zielvolatilität für das Depot; Canary
    n = 4 * 365
    dt = collect(Date(2015, 1, 1):Day(1):Date(2015, 1, 1) + Day(n - 1))
    ak = 100 .* cumprod(1 .+ 3e-4 .+ 0.012 .* sin.((1:n) .* 1.37))
    ge = 100 .* cumprod(fill(1 + 0.01 / 365, n))
    dd = RFrame("date" => dt, "aktien" => ak, "geld" => ge)
    w0, e0 = mit_stderr(() -> SL.Tactical.tactical_target_volatility(dd, ["aktien" => 0.6, "geld" => 0.4], "geld"; target = 8))
    w1, e1 = mit_stderr(() -> SL.Tactical.tactical_target_volatility(dd, ["aktien" => 0.6, "geld" => 0.4], "geld"; target = 8,
                                                                      scope = "portfolio"))
    ex = Float64.(SL.attrs(w0)["exposure"])
    @test occursin("sichere Anlage 'geld'", e0) && !occursin("sichere Anlage", e1)
    @test isapprox(Float64.(w1["aktien"]), ex; rtol = 1e-14) && isapprox(Float64.(w0["aktien"]), 0.6 .* ex; rtol = 1e-14)
    can = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* cos.((1:n) .* 0.71)); can[dt .< Date(2015, 7, 1)] .= NaN
    dc = RFrame("date" => dt, "aktien" => ak, "geld" => ge, "can" => can)
    @test_logs (:warn, r"an 6 von [0-9]+ Terminen.*erster solcher Termin 2015-02-28") match_mode = :any SL.Tactical.tactical_rotation(dc, ["aktien"]; safe = ["geld"], canary = ["can"], lookbacks = [1])
    dl = RFrame("date" => dt, "aktien" => ak, "geld" => ge, "leer" => fill(NaN, n))
    @test_throws r"'leer' ohne Kurs" SL.Tactical.tactical_rotation(dl, ["aktien"]; safe = ["geld"], canary = ["leer"])
    # Auslöser
    tr(df, t; kw...) = Bool.(rebalance_trigger(df, t; kw...)["rebal_trigger"])
    @test tr(RFrame("target_leverage" => [1.0, 1, 0, 0, 0, 1.5]), "rel_leverage"; threshold = 10) == [false, false, true, false, false, true]
    @test tr(RFrame("target_leverage" => [0.0, 0, 1, 1.05]), "rel_leverage"; threshold = 10) == [false, false, true, false]
    @test tr(RFrame("sigma_ewma" => [0.1, 0.1, 0, 0, 0.12, 0.13]), "vol_band"; threshold = 20) == [false, false, true, false, true, false]
    h = RFrame("h" => [1.0, 1.07, 1.14, 1.2, 1.3, 1.31])
    @test tr(h, "combined"; lev_col = "h", triggers = [Dict("type" => "abs_leverage", "threshold" => 6.25),
                                                      Dict("type" => "abs_leverage", "threshold" => 25)]) ==
          [false, true, true, false, true, false]
end
