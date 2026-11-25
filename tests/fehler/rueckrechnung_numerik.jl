# Numerikbausteine und Rückrechnung in Julia (Gegenstück zu tests/methodik/test-rueckrechnung-numerik.R; Sollwerte und
# Herleitungen dort): Konditionsprüfung des SPD-Lösers, Regression mit winzigen Spalten, fehlende Werte der rollierenden
# Volatilität, gewichtete Stichprobe ohne Zurücklegen, Achsenabschnitt je Kalendertag, kein Rückwärtsfüllen,
# Reststreuung.
@testset "fehler: Rückrechnung und Numerik" begin
    q(f) = redirect_stderr(() -> redirect_stdout(f, devnull), devnull)
    SLm = SimLev.SLib
    A(d) = [1.0 1-d; 1-d 1.0]
    d = 2.0^-30
    @test isapprox(vec(SLm.solve_spd(A(d), [1.0, 0.0])), [1.0, -(1 - d)] ./ (2d - d^2); rtol = 1e-6)
    @test_throws Exception SLm.solve_spd(A(2.0^-52), [1.0, 0.0])
    H(n) = [1.0 / (i + j - 1) for i in 1:n, j in 1:n]
    @test isapprox(vec(SLm.solve_spd(H(10), H(10) * ones(10))), ones(10); rtol = 1e-2)
    @test_throws Exception SLm.solve_spd(H(12), ones(12))
    # Regression: Skalierung mit 2^-k gibt die Koeffizienten b 2^k
    X = hcat(ones(50), sin.(1:50)); y = X * [1.0, 2.0] .+ 0.1 .* cos.(3 .* (1:50))
    b = SLm.lsfit(X, y)["coefficients"]
    for k in (500, 540, 600)
        @test isapprox(SLm.lsfit(X .* 2.0^-k, y)["coefficients"], b .* 2.0^k; rtol = 1e-12)
    end
    # rollierende Volatilität: Lücke in Zeile 4, Fenster 3
    x = 1 .+ [0.01, -0.02, 0.015, NaN, 0.01, -0.01, 0.02, 0.005]
    v = SLm.rolling_vol(x, 3)
    @test isnan.(v) == [false, false, false, true, true, true, false, false]
    @test_throws Exception SLm.assign_regimes(v, [0.0, 0.01, 1.0])
    # gewichtete Stichprobe ohne Zurücklegen: P(i in S) = 5/12, 11/15, 17/20
    st = SLm.main_stream(11, "test")
    S = [SLm.sample(3, 2; prob = [1.0, 2.0, 3.0] ./ 6, stream = st) for _ in 1:20000]
    @test all(s -> s[1] != s[2], S)
    p = [count(s -> i in s, S) for i in 1:3] ./ 20000
    @test isapprox(p, [5 / 12, 11 / 15, 17 / 20]; atol = 0.02)
    @test_throws Exception SLm.sample(2, 2; prob = [1e308, 1e308])
    # lineare Regression je Kalendertag: y = a dd + b x exakt
    dh = filter(t -> Dates.dayofweek(t) <= 5, Date(2012, 1, 2) .+ Day.(0:1599))
    m = length(dh)
    xi = [0.01 * sin(0.7 * i) + 3e-4 for i in 1:m]
    idx = 100 .* cumprod(1 .+ xi)
    dd = vcat(1.0, Float64.(Dates.value.(diff(dh))))
    xr = vcat(NaN, diff(idx) ./ idx[1:end-1])
    yv = -2e-5 .* dd .+ 1.8 .* xr
    etf = fill(NaN, m); k0 = div(m, 2) + 1
    etf[k0] = 50.0
    for i in k0+1:m
        etf[i] = etf[i-1] * (1 + yv[i])
    end
    dfr = RFrame("date" => dh, "idx" => idx, "etf" => etf)
    f = q(() -> SimLev.backcast_fit(dfr, "etf", "idx"; model = "linear", validate = false, fit = String[]))
    @test isapprox(collect(Float64, f["regression"]["coef"].values), [-2e-5, 1.8]; rtol = 1e-9)
    # kein Rückwärtsfüllen und Reststreuung
    n = 400
    d2 = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:n-1), "idx" => 100 .* cumprod(1 .+ 0.01 .* sin.(1:n)),
                "etf" => vcat(fill(NaN, 199), 50 .* cumprod(1 .+ 0.02 .* sin.(1:201))),
                "zins" => vcat(fill(NaN, 30), fill(2.0, n - 30)))
    bc = q(() -> SimLev.backcast(; data = d2, product = "etf", index = "idx", leverage = 2, rate = "zins"))
    @test findfirst(!isnan, bc["value"]) == 31
    f2 = q(() -> SimLev.backcast_fit(d2, "etf", "idx"; model = "linear", validate = false))
    b0 = q(() -> SimLev.backcast(f2)); b1 = q(() -> SimLev.backcast(f2; residuals = "none"))
    @test isequal(b0["value"], b1["value"])
    r1 = q(() -> SimLev.backcast(f2; residuals = "resample", seed = 1))
    r2 = q(() -> SimLev.backcast(f2; residuals = "resample", seed = 1))
    @test isequal(r1["value"], r2["value"])
    @test isequal(r1["model"], b0["model"])
    @test_throws Exception q(() -> SimLev.backcast(; data = d2, product = "etf", index = "idx", residuals = "resample"))
end
