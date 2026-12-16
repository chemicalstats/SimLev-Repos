# indicator_roc mit accel (Beschleunigung, experimentell) in Julia (Gegenstück zu tests/methodik/test-beschleunigung.R;
# Sollwerte und Herleitungen dort): Handrechnung je type, skip, Glättung, Anlauf, Lücken, Fassung der Quelle in Monaten
# (Gl. 1 und 3), Reihe ohne Schwankung, Kurse mal Konstante, Meldungen und der Hinweis "experimentell".
@testset "fehler: Beschleunigung (indicator_roc mit accel)" begin
    still(f) = redirect_stderr(f, devnull)
    text(f) = mktemp() do pfad, io
        redirect_stderr(f, io); flush(io); read(pfad, String)
    end
    gleich(a, b) = length(a) == length(b) && all((a .== b) .| (isnan.(a) .& isnan.(b)))
    x = Float64[100, 102, 101, 105, 107, 106, 110, 112, 111, 115]
    na(k) = fill(NaN, k)
    @test gleich(still(() -> indicator_roc(x; n = 2, type = "diff", accel = 2)), [na(4); 5; -2; -3; 5; -2; -3])
    r = [na(4); [(x[t] / x[t-2] - 1) - (x[t-2] / x[t-4] - 1) for t in 5:10]]
    @test isapprox(still(() -> indicator_roc(x; n = 2, accel = 2))[5:end], r[5:end]; rtol = 1e-12)
    @test gleich(still(() -> indicator_roc(x; n = 3, skip = 1, type = "diff", accel = 2)), [na(5); 5; -2; -3; 5; -2])
    @test gleich(still(() -> indicator_roc(x; n = 2, type = "sign", accel = 2)), [na(4); zeros(6)])
    # Glättung und Anlauf
    @test gleich(still(() -> indicator_roc(x; n = 2, type = "diff", accel = 2, smooth = 2)), [na(5); 1.5; -2.5; 1; 1.5; -2.5])
    @test gleich(still(() -> indicator_roc(x; n = 2, type = "diff", accel = 2, smooth = 2, ma = "wilder")),
                 [na(5); 1.5; -0.75; 2.125; 0.0625; -1.46875])
    @test isapprox(still(() -> indicator_roc(x; n = 2, type = "diff", accel = 2, smooth = 2, ma = "ema"))[6:end],
                   [1.5, -1.5, 17 / 6, -7 / 18, -115 / 54]; rtol = 1e-12)
    @test findall(!isnan, still(() -> indicator_roc(x; n = 3, accel = 4))) == 8:10
    # Lücke in Zeile 6: je Abschnitt neuer Anlauf
    y = [x; 117.0; 116; 120; 119]; y[6] = NaN
    soll = fill(NaN, 14)
    for t in [3:5; 9:14]
        soll[t] = y[t] - 2 * y[t-1] + y[t-2]
    end
    @test gleich(still(() -> indicator_roc(y; n = 1, type = "diff", accel = 1)), soll)
    # Fassung der Quelle in Monaten (Gl. 1 und 3)
    tage = [Date(2000, 1, 1) + Month(i) for i in 0:29]
    p = round.(100 .* exp.(cumsum(0.03 .* sin.((1:30) .* 1.3))); digits = 4)
    d = RFrame("date" => tage, "a" => p)
    rr(t, f) = p[t] / p[t-f] - 1
    g1 = [rr(t, 6) - rr(t - 6, 6) for t in 13:30]
    g3 = [rr(t - 6, 6) - rr(t - 12, 6) for t in 19:30]
    a1 = still(() -> indicator_roc(d; columns = "a", n = 6, unit = "months", accel = 6))["a"]
    a3 = still(() -> indicator_roc(d; columns = "a", n = 12, skip = 6, unit = "months", accel = 6))["a"]
    @test all(isnan, a1[1:12]) && isapprox(a1[13:end], g1; rtol = 1e-12)
    @test all(isnan, a3[1:18]) && isapprox(a3[19:end], g3; rtol = 1e-12)
    # Reihe ohne Schwankung, Kurse mal Konstante
    g = 100 .* 1.0003 .^ (0:39)
    @test gleich(still(() -> indicator_roc(g; n = 5, accel = 5)), [na(10); zeros(30)])
    @test occursin("Spalte(n) 'x' ohne Schwankung", text(() -> indicator_roc(g; n = 5, accel = 5)))
    @test all(still(() -> indicator_roc(g; n = 5, type = "diff", accel = 5))[11:end] .> 0)
    z = 100 .* cumprod(1 .+ 0.01 .* sin.(1:80) .* cos.((1:80) ./ 7))
    @test gleich(still(() -> indicator_roc(2 .* z; n = 5, type = "diff", accel = 3)),
                 2 .* still(() -> indicator_roc(z; n = 5, type = "diff", accel = 3)))
    # Meldungen und Hinweis "experimentell"
    @test_throws r"smooth gilt nur mit accel" still(() -> indicator_roc(x; n = 2, smooth = 3))
    @test_throws r"ma gilt nur mit smooth" still(() -> indicator_roc(x; n = 2, accel = 2, ma = "ema"))
    withenv("SIMLEV_EXPERIMENTAL" => nothing) do
        SimLev._experimentell_neu()
        @test occursin("indicator_roc(accel) ist experimentell", text(() -> indicator_roc(x; n = 2, accel = 2)))
        @test text(() -> indicator_roc(x; n = 2, accel = 2)) == ""
    end
    withenv("SIMLEV_EXPERIMENTAL" => "0") do
        SimLev._experimentell_neu()
        @test text(() -> indicator_roc(x; n = 2, accel = 2)) == ""
    end
    SimLev._experimentell_neu()
end
