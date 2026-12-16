# Numerikbausteine und Rückrechnung in Julia (Gegenstück zu tests/methodik/test-rueckrechnung-numerik.R; Sollwerte und
# Herleitungen dort): Konditionsprüfung des SPD-Lösers, Regression mit winzigen Spalten, fehlende Werte der rollierenden
# Volatilität, gewichtete Stichprobe ohne Zurücklegen, Achsenabschnitt je Kalendertag, kein Rückwärtsfüllen,
# Reststreuung. Dazu (Python: tests/fehler/test_schutz.py): geprüfte Eingänge der R-Grundfunktionen ohne
# Bindung über ccall.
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

    # Geprüfte Eingänge des Kerns ohne Bindung (ccall auf libslc; die Aufrufer im Kern rufen die inneren
    # Rechenfunktionen slc_* ohne Längenprüfung): je Eingang ein gültiger Aufruf und einer mit falscher Länge
    # ("interner Fehler: …")
    @testset "Eingänge ohne Bindung" begin
        sl_ruf(f) = (cx = SimLev.SLib._ctx(); st = f(cx);
                     try SimLev.SLib._finish(cx, st); nothing catch e; e isa ErrorException ? e.msg : rethrow() end)
        # x ^ y mit Recycling wie R
        x = [2.0, 3.0, -4.0]; y = [2.0, 3.0]; out = zeros(3); nw = Ref{Int64}(-1)
        pow_rec(cx, cap) = ccall((:sl_r_pow_rec, SimLev.SLib.LIBSLC), Cint,
            (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Int64}),
            cx, 3, x, 2, y, cap, out, nw)
        @test sl_ruf(cx -> pow_rec(cx, 3)) === nothing && out == [4.0, 27.0, 16.0] && nw[] == 0
        @test sl_ruf(cx -> pow_rec(cx, 2)) == "interner Fehler: sl_r_pow_rec: out hat 2 statt mindestens 3 Werte"
        # colMeans(x[c(1, 3, 3), ]) einer 4 x 3-Matrix ohne Kopie (Schrittweiten 1 und 4)
        X = collect(1.0 .+ 0.5 .* (0:11)); idx = Int64[0, 2, 2]; cm = zeros(3)
        colsums_idx(cx, nx) = ccall((:sl_r_colsums_idx, SimLev.SLib.LIBSLC), Cint,
            (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Int64, Int64, Ptr{Int64}, Int64, Cint, Cint,
             Ptr{Float64}), cx, 4, 3, nx, X, 1, 4, 3, idx, 0, 0, 1, cm)
        @test sl_ruf(cx -> colsums_idx(cx, 12)) === nothing
        @test cm == vec(sum(reshape(X, 4, 3)[[1, 3, 3], :]; dims = 1) ./ 3)
        @test sl_ruf(cx -> colsums_idx(cx, 11)) == "interner Fehler: sl_r_colsums_idx: x hat 11 statt 12 Werte"
        # rowSums(na.rm = TRUE) über Spaltenzeiger
        c0 = [1.0, 2.0, 3.0]; c1 = [0.5, NaN, 1.5]; rs = zeros(3)
        GC.@preserve c0 c1 begin
            cols = Ptr{Float64}[pointer(c0), pointer(c1)]
            rowsums_cols(cx, nc) = ccall((:sl_r_rowsums_cols, SimLev.SLib.LIBSLC), Cint,
                (Ptr{Cvoid}, Int64, Int64, Int64, Int64, Ptr{Ptr{Float64}}, Cint, Cint, Ptr{Float64}),
                cx, 3, 2, nc, 3, cols, 1, 0, rs)
            @test sl_ruf(cx -> rowsums_cols(cx, 2)) === nothing && rs == [1.5, 2.0, 4.5]
            @test sl_ruf(cx -> rowsums_cols(cx, 1)) == "interner Fehler: sl_r_rowsums_cols: cols hat 1 statt 2 Werte"
        end
        # ein euklidischer Abstand: Zeilen (0, 0) und (3, 4)
        D = [0.0, 3.0, 1.0, 0.0, 4.0, 1.0]; w = Ref{Cint}(0); d = Ref{Float64}(0.0)   # w = 1: nicht endliche Werte
        dist1(cx, nx) = ccall((:sl_r_dist1, SimLev.SLib.LIBSLC), Cint,
                              (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Int64, Cint, Float64, Ref{Cint},
                               Ref{Float64}), cx, 3, 2, nx, D, 1, 0, 1, 2.0, w, d)
        @test sl_ruf(cx -> dist1(cx, 6)) === nothing && d[] == 5.0 && w[] == 0
        @test sl_ruf(cx -> dist1(cx, 5)) == "interner Fehler: sl_r_dist1: x hat 5 statt 6 Werte"
    end
end
