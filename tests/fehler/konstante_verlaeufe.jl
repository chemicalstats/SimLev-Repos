# Reihen ohne Schwankung in Julia (Gegenstück zu tests/methodik/test-konstante-verlaeufe.R; Sollwerte und Herleitungen
# dort): RSI ohne Kursänderung mit dem Vortageswert, Stochastik auf dem RSI 50; Signale bei Gleichstand ohne Kauf und
# Verkauf; eine Schwelle der Sharpe-Funktionen; rollierende Korrelation NA mit Hinweis; RSI nach Ehlers ohne Vorwert
# NA mit Hinweis; Sammelhinweise der Studien und Abbruch von param_bootstrap mit der Ursache.
@testset "fehler: Reihen ohne Schwankung" begin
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
    # RSI (Wilder): Vortageswert; Stochastik auf dem RSI 50
    x = Float64[100, 101, 102, 101, 103, fill(103, 12)...]
    r = SL.Indicators.indicator_rsi(x; n = 3)
    st = SL.Indicators.indicator_stochastic(x; n = 3, source = "rsi", rsi_n = 3, smooth_k = 1, smooth_d = 1)
    @test isapprox(r[4], 200 / 3; rtol = 1e-14)
    @test isapprox(r[5], 250 / 3; rtol = 1e-14)
    @test r[6:17] == fill(r[5], 12)
    @test st["k"][8:17] == fill(50.0, 10)
    # Signale bei Gleichstand
    kurs = fill(100.0, 2200)
    for s in (SL.Signals.signal_ema(kurs; n = 200), SL.Signals.signal_ema(kurs ./ 100; n = 200),
              SL.Signals.signal_sma(kurs .* 1.2345; n = 50))
        @test count(s["buy"]) == 0 && count(s["sell"]) == 0
    end
    m0 = SL.Signals.signal_momentum(kurs; n = 20)       # feste Schwelle: Gleichheit kauft (Hilfe)
    @test count(m0["buy"]) == 2180 && count(m0["sell"]) == 0
    y = vcat(collect(range(100, 120; length = 60)), fill(120.0, 140))
    @test count(SL.Signals.signal_sma(y; n = 20)["sell"][81:200]) == 0
    # Sharpe-Funktionen: eine Schwelle
    z = sin.(1:300) .* 1.7 .+ cos.((1:300) .* 0.37)
    z = (z .- sum(z) / 300) ./ SL.r_sd(z)
    r1 = 1e-3 .+ 1e-11 .* z; r2 = 1e-3 .+ 1e-9 .* z; rn = 0.01 .* sin.((1:300) .* 1.3)
    @test_throws r"Renditen von x ohne Schwankung" SL.AnalysisTests.sharpe_test(r1, rn; frequency = "day")
    @test_throws r"mit Schwankung" SL.Overfitting.sharpe_probabilistic(r1)
    @test_throws r"mit Schwankung" SL.AnalysisTests.sharpe_min_track_record(r1)
    @test isfinite(SL.AnalysisTests.sharpe_test(r2, rn; frequency = "day")["p_value"])
    # rollierende Korrelation und Ehlers
    n = 400
    dt = Date[]; t = Date(2016, 1, 4)
    while length(dt) < n
        dayofweek(t) <= 5 && push!(dt, t); t += Day(1)
    end
    a = 100 .* cumprod(1 .+ 0.01 .* sin.((1:n) .* 0.7))
    f = 80 .* cumprod(1 .+ 0.01 .* cos.((1:n) .* 1.1)); f[101:260] .= f[101]
    d = RFrame("date" => dt, "a" => a, "f" => f)
    res, err = mit_stderr(() -> SL.Dependence.dependence_analysis(d, ["a", "f"]; frequency = "day", window = 20,
                                                                   copulas = false, dcc = false, B = 0))
    rc = res["rolling"]["a ~ f"]
    @test count(isnan, rc) - 19 == 140
    @test occursin("140 von 380 Fenstern ohne Schwankung", err)
    e, err = mit_stderr(() -> SL.Indicators.indicator_rsi(fill(100.0, n); method = "ehlers"))
    @test all(isnan, e)
    @test occursin("indicator_rsi: $(n - 1) Zeilen ohne Schwankung", err)
    # Studien
    h = RFrame("us" => ones(300))
    db = RFrame("date" => collect(Date(2012, 1, 2):Day(1):Date(2012, 1, 2) + Day(300)), "us" => fill(100.0, 301))
    cfg = SL.Bootstrap.bootstrap_config(named("us" => "us"))
    stg = create_strategy("us" => asset_config("etf", "signal"; signal_buy = "buy", signal_sell = "sell"))
    ps, err = mit_stderr(() -> SL.ParamSearch.param_search(db, p -> RList("strategy" => stg, "signal" => df -> SL.Signals.signal_sma(df["us"]; n = p["n"])),
                                                          SL.ParamSearch.param_space(n = [10.0, 20.0, 40.0]); burn_in = 50))
    @test all(isnan, ps["results"]["sharpe"])
    @test occursin("param_search: 3 von 3 Punkten ohne Zielgröße sharpe", err)
    @test_throws r"param_bootstrap: kein Suchpunkt mit Zielgröße sharpe" mit_stderr(() -> SL.Overfitting.param_bootstrap(ps, h, cfg; method = "raw", n = 2, progress = false))
    b, err = mit_stderr(() -> SL.Bootstrap.bootstrap_study(h, cfg; strategies = RList("bh" => create_strategy("us" => asset_config("etf", "bnh"))),
                                                          method = "raw", n = 2, seed = 1, progress = false))
    @test occursin("bootstrap_study: 2 von 2 Läufen", err)
    # Momente mit der Rauschschwelle
    g = 100 .* 1.0001 .^ (0:399); rg = diff(g) ./ g[1:end-1]
    @test isnan(SL.calculate_skewness(rg)) && isnan(SL.calculate_kurtosis(rg))
    # seit 1.7.1: RSI nach Ehlers und Keltner-%B ohne Auslöschung, Eigenzerlegung subnormal (Sollwerte und Herleitung
    # in tests/methodik/test-konstante-verlaeufe.R und test-slc.R)
    for c0 in (1.0, 1000.0, 1e6)
        r, _ = mit_stderr(() -> SL.Indicators.indicator_rsi(c0 .+ [0.0, 1, 1]; method = "ehlers", gamma = 0.6))
        @test isnan(r[1])
        @test isapprox(r[2:3], [3400 / 49, 7500 / 101]; rtol = 1e-14, atol = 0)
    end
    soll = 0.5 .+ (2 / 3) .^ (0:58) ./ 8
    for c0 in (1.0, 1000.7)
        xk = c0 .* [1.0; fill(2.0, 59)]
        b, _ = mit_stderr(() -> SL.Indicators.indicator_bands(xk; type = "keltner", n = 2, k = 2))
        p = Float64.(b["pctb"])
        @test all(isnan, p[1:2])
        @test isapprox(p[3:60], soll[2:59]; rtol = 1e-14, atol = 0)
    end
    for k in (-1060, -1072)
        s = ldexp(1.0, k)
        e = SL.SLib.eigen_sym([2.0 1.0; 1.0 2.0] .* s)
        @test e["values"] == [3 * s, s]
        @test isapprox(e["vectors"], [1.0 1.0; 1.0 -1.0] ./ sqrt(2); rtol = 1e-15)
    end
end
