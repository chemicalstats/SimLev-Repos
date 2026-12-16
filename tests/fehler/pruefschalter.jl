# Prüfschalter SIMLEV_TEST_PARALLEL (nur für Tests; Kern sl_par_test in core/slc_gpa_prep.cpp): p (1 bis 9 ASCII-Ziffern,
# p >= 1) legt den Plan des parallelen Pfads fest: p Prozessoren, genau zwei gemessene Elemente, min(p, cores, Rest)
# Aufgaben (auch mit einem Julia-Thread: RParallel._ntasks) mit max(1, p ÷ Aufgaben) Kern-Threads, Kern-Threads ohne
# Mindestzahl von Elementen je Thread. Ohne Variable oder mit einem anderen Wert keine Wirkung. Sollwerte unabhängig vom
# Plan: Quadrate, qt(p, 2) = (2p - 1) / sqrt(2p(1 - p)) und die Spiegelregel von reset; dazu bitgleich mit und ohne
# Schalter (wie tests/fehler/test-pruefschalter.R).
@testset "fehler: Prüfschalter SIMLEV_TEST_PARALLEL" begin
    SLp = SimLev.SLib
    RP = SimLev.RParallel
    mit(f, p) = p === nothing ? withenv(f, "SIMLEV_TEST_PARALLEL" => nothing) : withenv(f, "SIMLEV_TEST_PARALLEL" => p)
    ohne = mit(SLp.nprocs, nothing)
    @test mit(SLp.nprocs, "3") == 3
    @test mit(SLp.nprocs, "123456789") == 123456789
    for w in ["", "0", "x", "2.5", "+2", " 2", "1234567890", "２"]
        @test mit(SLp.nprocs, w) == ohne
    end

    soll = Any[i^2 for i in 1:6]
    f(i) = i^2
    @test mit(() -> RP.par_lapply(1:6, f, 1), nothing) == soll
    @test mit(() -> RP.par_lapply(1:6, f, "auto"), "2") == soll
    @test RP._PAR_LAST[] == (2, 2, 1)       # gemessen 2, Aufgaben min(2, 2, 4), Threads 2 ÷ 2
    @test mit(() -> RP.par_lapply(1:6, f, 2), "3") == soll
    @test RP._PAR_LAST[] == (2, 2, 1)       # cores = 2 begrenzt die Aufgaben; Threads 3 ÷ 2

    p = ((1:600) .- 0.5) ./ 600             # 600 < 2 * 512: ohne Schalter ein Thread, mit p = 3 drei
    sollq = (2 .* p .- 1) ./ sqrt.(2 .* p .* (1 .- p))
    q0 = mit(() -> SLp.qt(collect(p), 2.0), nothing)
    q3 = mit(() -> SLp.qt(collect(p), 2.0), "3")
    @test reinterpret(UInt64, q3) == reinterpret(UInt64, q0)
    @test maximum(abs.(q3 .- sollq) ./ max.(1.0, abs.(sollq))) < 1e-12

    v = [1.01, 0.99, 1.02, 1.00, 1.03, 0.98, 1.01, 0.97]
    cfg = bootstrap_config(Dict("a" => "a"))
    lauf(pp) = mit(() -> redirect_stderr(() -> bootstrap(RFrame("a" => v), cfg; method = "reset", n = 8,
                                                         params = SimLev.RList("p_break" => 1.0), seed = 1,
                                                         cores = "auto", progress = false), devnull), pp)
    b0 = lauf(nothing); b2 = lauf("2")
    spalte(P) = P isa RFrame ? Float64.(P["a"]) : Float64.(P.data[:, 1])
    @test all(reinterpret(UInt64, spalte(a)) == reinterpret(UInt64, spalte(b)) for (a, b) in zip(b0["paths"], b2["paths"]))
    @test length(b2["paths"]) == 8
    for P in b2["paths"]
        x = spalte(P); r = x[2:end] ./ x[1:end-1]
        @test all(round(r[t]; digits = 12) in (round(v[t]; digits = 12), round(2.0025 - v[t]; digits = 12)) for t in 1:8)
    end
end
