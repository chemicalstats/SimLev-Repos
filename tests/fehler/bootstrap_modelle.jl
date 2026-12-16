# Modellverfahren des Bootstraps in Julia (Gegenstück zu tests/methodik/test-bootstrap-modelle.R; Sollwerte und
# Herleitungen dort): Langfrist-Varianz des MS-GARCH aus der stationären Verteilung, Rückfall der GARCH-Schätzung auf
# konstante Schwankung, Spiegelung um das Spaltenmittel (reset), Kopplung joint und Abbruch mit Rat (evt),
# Standardverfahren, gleichmäßige Pfadauswahl, Richtung und Wilson-Intervall der Studienauswertung. Dazu (Python:
# tests/fehler/test_schutz.py): geprüfte Eingänge der Modellkerne ohne Bindung über ccall.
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

    # seit 1.7.1 (Sollwerte in test-bootstrap-modelle.R): sum pi_k mu_k = Stichprobenmittel, Kennzahlen, Merker hoch
    tt = 1:300
    y = 0.01 .* sin.(tt .* 0.7) .* (1 .+ (tt .> 150)) .+ 2e-4
    rr = SLm.bst_ms_info(y, Int32.(1 .+ (tt .> 150)), fill(1e-4, 300), [2e-6, 1e-5], [0.05, 0.1], [0.9, 0.8], [0.04, 0.08],
                         [0.97 0.03; 0.05 0.95], false, false)
    mu7, st7, h07, kn7 = rr[1], rr[7], rr[9], rr[10]
    my = sum(y) / length(y)
    @test abs(st7[1] * mu7[1] + st7[2] * mu7[2] - my) <= 1e-14 * abs(my)
    d7 = [h07[1, 1], h07[2, 2]]
    @test isapprox(kn7[1:2], [sum((y .- my) .^ 2) / 299, sqrt(maximum(d7) / minimum(d7))]; rtol = 1e-12)
    gen7(vref) = SLm.boot_ms_garch(20, 0, 1, 2, [0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [1.0, 1.0], [0.0, 0.0], [0.0, 0.0],
                                   [0.0, 0.0], [1.0 0.0; 0.0 1.0], zeros(2, 2), [1.0, 1.0], [1.0, 0.0], [Int32[1, 2], Int32[1, 2]],
                                   [-1.0, 1.0], Int[], Float64[], Float64[], Float64[], Float64[], Bool[], Float64[],
                                   zeros(0, 0); h_start = fill(4e-4, 2, 2), vref = vref, stream = SLm.main_stream(3))
    @test gen7(1e-4 * (1 - 1e-9))["hoch"] === true
    @test gen7(1e-4 * (1 + 1e-9))["hoch"] === false

    # Randlösung -> konstante Schwankung
    t2 = (1:300) .* sqrt(2)
    e = 0.01 .* (t2 .- floor.(t2) .- 0.5) .+ 3e-4
    f = q(() -> SLm.fit_garch11(e; quiet = true))
    @test f["method"] == "konstant"
    m = sum(e) / length(e); v = sum((e .- m) .^ 2) / (length(e) - 1)
    @test isapprox([f["mu"], f["omega"], f["s2_init"]], [m, v, v]; rtol = 1e-13) && f["persistence"] == 0.0
    @test f["warn"] == 0 && f["lv_ratio"] == 1.0
    # gemeinsame Warnung aus den Merkern des Kerns (seit 1.7.1; Sollwerte und Herleitung in test-bootstrap-modelle.R)
    GW = SimLev.Bootstrap._garch_warnung; CM = SimLev.chk_msg
    @test GW(Dict("warn" => 5, "persistence" => 0.995, "lv_ratio" => 2.5)) ==
          CM("m.prepare_method_info", CM("m.garch_w_pers", 0.995) * "; " * CM("m.garch_w_lang", 2.5))
    @test GW(Dict("warn" => 3, "persistence" => 1.2, "lv_ratio" => NaN)) == CM("m.prepare_method_info", CM("m.garch_w_instat", 1.2))
    @test GW(Dict("warn" => 4, "persistence" => 0.9, "lv_ratio" => 0.3)) == CM("m.prepare_method_info", CM("m.garch_w_lang", 0.3))
    @test occursin("0.9950 (Warnschwelle 0.99)", CM("m.garch_w_pers", 0.995)) && occursin(" 2.5-fach", CM("m.garch_w_lang", 2.5))
    bk = q(() -> bootstrap(RFrame("a" => fill(1.0003, 120)), bootstrap_config(Dict("a" => "a")); method = "garch", n = 1,
                           seed = 1, cores = 1, progress = false))
    pk = bk["paths"][1]
    @test isapprox(pk isa RFrame ? pk["a"] : pk.data[:, 1], 100 .* cumprod(vcat(1.0, fill(1.0003, 120))); rtol = 1e-13)
    # Drift wählbar (Sollwert wie in test-bootstrap-modelle.R): garch_drift = "sample" setzt mu auf das Stichprobenmittel
    ed = 3e-4 .+ 0.01 .* sin.(0.7 .* (1:600)) .* (1 .+ 0.5 .* cos.(0.05 .* (1:600)))
    rd = reshape(1 .+ ed, :, 1); cfd = bootstrap_config(Dict("a" => "a"))
    PI = SimLev.Bootstrap._prepare_method_info
    im = q(() -> PI(rd, cfd, "garch", SimLev.RList()))
    isd = q(() -> PI(rd, cfd, "garch", SimLev.RList("garch_drift" => "sample")))
    @test isapprox(isd["garch"]["mu"], sum(ed) / length(ed); atol = 1e-14)
    @test im["garch"]["mu"] != isd["garch"]["mu"]

    # reset: jeder Pfadtag ist v_t oder 2 mu - v_t (mu = 1,00125); mit p_break = 1 beginnt jeden Tag ein Segment mit
    # eigenem Münzwurf: in 400 Pfaden kommen je Zeile genau diese beiden Werte vor
    cfg = bootstrap_config(Dict("a" => "a"))
    vr = [1.01, 0.99, 1.02, 1.00, 1.03, 0.98, 1.01, 0.97]
    dr = RFrame("a" => vr)
    br = q(() -> bootstrap(dr, cfg; method = "reset", n = 400, params = SimLev.RList("p_break" => 1.0), seed = 1, cores = 1,
                           progress = false))
    spalte(P) = P isa RFrame ? Float64.(P["a"]) : Float64.(P.data[:, 1])
    rendite(P) = (x = spalte(P); x[2:end] ./ x[1:end-1])
    R1 = reduce(hcat, [rendite(P) for P in br["paths"]])
    @test all(sort(unique(round.(R1[t, :]; digits = 12))) == sort([vr[t], round(2.0025 - vr[t]; digits = 12)]) for t in 1:8)

    # Sollwerte der Spiegelung (wie R tests/methodik/test-bootstrap-modelle.R: 60 Tage, 4000 Pfade, Schranken 5 ZF)
    nn, mm = 60, 4000
    vs = 1 .+ 3e-4 .+ 0.01 .* sin.(1.3 .* (1:nn))
    mus = sum(vs) / nn
    function zeichen(p)
        bb = q(() -> bootstrap(RFrame("a" => vs), cfg; method = "reset", n = mm, params = SimLev.RList("p_break" => p),
                               seed = 7, cores = 1, progress = false))
        R = reduce(hcat, [rendite(P) for P in bb["paths"]])
        S = [abs(R[t, j] - vs[t]) <= 1e-9 ? 1.0 : (abs(R[t, j] - (2 * mus - vs[t])) <= 1e-9 ? -1.0 : NaN) for t in 1:nn, j in 1:mm]
        R, S
    end
    for p in (0.05, 0.2)
        _, S = zeichen(p)
        @test !any(isnan, S)
        a, z = S[1:end-1, :], S[2:end, :]
        wz(sel) = abs(sum(a[sel] .!= z[sel]) / count(sel) - p / 2) / sqrt(p / 2 * (1 - p / 2) / count(sel))
        @test all(abs(sum(S[f, :] .< 0) / length(S[f, :]) - 0.5) <= 0.04 for f in (1:1, 2:10, 11:30, 31:60))
        @test maximum(abs.(sum(S; dims = 2) ./ mm)) <= 0.08
        @test wz(trues(size(a))) <= 5 && wz(a .> 0) <= 5 && wz(a .< 0) <= 5
        @test abs(sum(a .* z) / length(a) - (1 - p)) <= 10 * sqrt(p / 2 * (1 - p / 2) / length(a))
    end
    R0, S0 = zeichen(0.0)
    @test all(all(S0[:, j] .== S0[1, j]) for j in 1:mm)
    @test abs(sum(S0[1, :] .< 0) / mm - 0.5) <= 0.04
    @test isapprox(vec(sum(R0; dims = 1)) ./ nn, fill(mus, mm); rtol = 1e-13)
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
    x0 = Vector{Float64}(vcat(zeros(1000), ones(1000))); w0 = Vector{Float64}(undef, 8)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_wprob(x0, length(x0), 1000.0, 1000.0, 0.0, 1.0, w0, length(w0)))
    @test w0[7] == 0.0 && isapprox(w0[8], 3.841458820694124 / 1003.841458820694; rtol = 1e-12)
    x5 = Vector{Float64}(vcat([1.0, 1, 0, 0], ones(4))); w5 = Vector{Float64}(undef, 8)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_wprob(x5, length(x5), 4.0, 4.0, 0.0, 1.0, w5, length(w5)))
    @test isapprox(w5[7:8], [0.5 - 0.3499610108478506, 0.5 + 0.3499610108478506]; rtol = 1e-12)

    # Geprüfte Eingänge des Kerns ohne Bindung (ccall auf libslc; die Aufrufer im Kern rufen die inneren
    # Rechenfunktionen slc_* ohne Längenprüfung): je Eingang ein gültiger Aufruf und einer mit falscher Länge
    # ("interner Fehler: …")
    @testset "Eingänge ohne Bindung" begin
        sl_ruf(f) = (cx = SimLev.SLib._ctx(); st = f(cx);
                     try SimLev.SLib._finish(cx, st); nothing catch e; e isa ErrorException ? e.msg : rethrow() end)
        # GARCH(1,1) mit GJR: theta = (mu, log omega, a, g, b), (alpha/2, (alpha + gamma)/2, beta) =
        # exp(a, g, b) / (1 + Summe)
        th = [0.001, log(2e-6), -2.0, 0.3, 1.5]; par = zeros(5)
        g_unpack(cx, nt) = ccall((:sl_garch11_unpack, SimLev.SLib.LIBSLC), Cint,
                                 (Ptr{Cvoid}, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}), cx, 1, nt, th, 5, par)
        @test sl_ruf(cx -> g_unpack(cx, 5)) === nothing
        e = exp.(th[3:5]); a2, ag2, bb = e ./ (1 + sum(e))
        @test isapprox(par, [0.001, 2e-6, 2a2, bb, 2ag2 - 2a2]; rtol = 1e-13)
        @test sl_ruf(cx -> g_unpack(cx, 4)) == "interner Fehler: sl_garch11_unpack: theta hat 4 statt 5 Werte"
        # skalierter Vorwärts-Rückwärts-Schritt des HMM gegen die Rechnung hier
        T = 4; K = 2
        Bm = [0.2 0.6; 0.5 0.3; 0.1 0.9; 0.7 0.2]; Am = [0.9 0.1; 0.3 0.7]; p0 = [0.6, 0.4]
        al = zeros(T, K); be = zeros(T, K); ga = zeros(T, K); xi = zeros(K, K); cs = zeros(T); tmp = zeros(K)
        hmm_fb(cx, nB) = ccall((:sl_hmm_fb, SimLev.SLib.LIBSLC), Cint,
            (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
             Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}),
            cx, T, K, nB, Bm, 4, Am, 2, p0, 8, al, 8, be, 8, ga, 4, xi, cs, tmp)
        @test sl_ruf(cx -> hmm_fb(cx, 8)) === nothing
        a = zeros(T, K); b = ones(T, K); c = zeros(T)
        v0 = p0 .* Bm[1, :]; c[1] = sum(v0); a[1, :] = v0 ./ c[1]
        for t in 2:T
            v0 = (Am' * a[t-1, :]) .* Bm[t, :]; c[t] = sum(v0); a[t, :] = v0 ./ c[t]
        end
        for t in T-1:-1:1
            b[t, :] = Am * (Bm[t+1, :] .* b[t+1, :]) ./ c[t+1]
        end
        g = a .* b; g = g ./ sum(g; dims = 2)
        x = sum((a[t, :] * (Bm[t+1, :] .* b[t+1, :])') .* Am ./ c[t+1] for t in 1:T-1)
        @test isapprox(al, a; rtol = 1e-13) && isapprox(be, b; rtol = 1e-13) && isapprox(ga, g; rtol = 1e-13)
        @test isapprox(xi, x; rtol = 1e-13) && isapprox(cs, c; rtol = 1e-13)
        @test sl_ruf(cx -> hmm_fb(cx, 7)) == "interner Fehler: sl_hmm_fb: B hat 7 statt 8 Werte"
        # stationäre Verteilung von P = (0.9 0.1; 0.2 0.8): (2/3, 1/3), direkt und über sl_msgarch_stat gleich
        Pm = [0.9 0.1; 0.2 0.8]; p1 = zeros(2); p2 = zeros(2); gl = Ref{Cint}(-1)
        st_exact(cx, nP) = ccall((:sl_markov_stat_exact, SimLev.SLib.LIBSLC), Cint,
            (Ptr{Cvoid}, Cint, Int64, Ptr{Float64}, Ptr{Float64}, Ref{Cint}), cx, 2, nP, Pm, p1, gl)
        st_ms(cx, nP) = ccall((:sl_msgarch_stat, SimLev.SLib.LIBSLC), Cint,
                              (Ptr{Cvoid}, Cint, Int64, Ptr{Float64}, Ptr{Float64}), cx, 2, nP, Pm, p2)
        @test sl_ruf(cx -> st_exact(cx, 4)) === nothing && gl[] == 1 && isapprox(p1, [2 / 3, 1 / 3]; rtol = 1e-14)
        @test sl_ruf(cx -> st_ms(cx, 4)) === nothing && p2 == p1
        @test sl_ruf(cx -> st_exact(cx, 3)) == "interner Fehler: sl_markov_stat_exact: P hat 3 statt 4 Werte"
        @test sl_ruf(cx -> st_ms(cx, 5)) == "interner Fehler: sl_msgarch_stat: P hat 5 statt 4 Werte"
        # MS-GARCH: pack und unpack kehren einander um (K = 2, GJR: 4 K + K (K - 1) = 10 Parameter)
        om = [1e-6, 4e-6]; alp = [0.05, 0.1]; bet = [0.9, 0.8]; gam = [0.04, -0.02]; Pp = [0.97 0.03; 0.05 0.95]
        ms_pack(cx, k, g_, na, o, P_, out) = ccall((:sl_msgarch_pack, SimLev.SLib.LIBSLC), Cint,
            (Ptr{Cvoid}, Cint, Cint, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
             Ptr{Float64}, Int64, Ptr{Float64}), cx, k, g_, o, na, alp, 2, bet, 2, g_ == 1 ? gam : zeros(2), 4, P_,
            length(out), out)
        th2 = zeros(10)
        @test sl_ruf(cx -> ms_pack(cx, 2, 1, 2, om, Pp, th2)) === nothing
        o2 = zeros(2); a2_ = zeros(2); b2 = zeros(2); g2 = zeros(2); P2 = zeros(2, 2)
        ms_unpack(cx, k, nt) = ccall((:sl_msgarch_unpack, SimLev.SLib.LIBSLC), Cint,
            (Ptr{Cvoid}, Cint, Cint, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Int64,
             Ptr{Float64}), cx, k, 1, nt, th2, o2, a2_, b2, g2, 4, P2)
        @test sl_ruf(cx -> ms_unpack(cx, 2, 10)) === nothing
        @test all(isapprox(u, w; rtol = 1e-12) for (u, w) in ((o2, om), (a2_, alp), (b2, bet), (g2, gam), (P2, Pp)))
        @test sl_ruf(cx -> ms_pack(cx, 2, 1, 1, om, Pp, th2)) ==
            "interner Fehler: sl_msgarch_pack: alpha hat 1 statt 2 Werte"
        @test sl_ruf(cx -> ms_unpack(cx, 2, 9)) == "interner Fehler: sl_msgarch_unpack: theta hat 9 statt 10 Werte"
        @test sl_ruf(cx -> ms_unpack(cx, 1001, 10)) ==
            "interner Fehler: sl_msgarch_unpack: K = 1001 außerhalb [1, 1000]"
        # stationäre Erwartungen: gleiche Zeilen in P, E[h_k] = (om_k + al_k V) / (1 - be_k),
        # V = Mittel der E[h_k] = 3e-5
        Pu = fill(0.5, 2, 2); piu = [0.5, 0.5]; H0 = zeros(2, 2); Vu = Ref{Float64}(0.0); oku = Ref{Cint}(-1)
        uncvar(cx, npi) = ccall((:sl_msgarch_uncvar, SimLev.SLib.LIBSLC), Cint,
            (Ptr{Cvoid}, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
             Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Float64}, Ref{Cint}),
            cx, 2, 4, Pu, npi, piu, 2, om, 2, alp, 2, bet, 2, zeros(2), 4, H0, Vu, oku)
        @test sl_ruf(cx -> uncvar(cx, 2)) === nothing && oku[] == 1 && isapprox(Vu[], 3e-5; rtol = 1e-12)
        @test isapprox(vec(H0), [2.5e-5, 2.5e-5, 3.5e-5, 3.5e-5]; rtol = 1e-12)
        @test sl_ruf(cx -> uncvar(cx, 1)) == "interner Fehler: sl_msgarch_uncvar: pi hat 1 statt 2 Werte"
    end
end
