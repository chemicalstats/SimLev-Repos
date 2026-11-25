# Hilfe-Punkte mit Wirkung auf Meldungen und Druck in Julia (Gegenstück zu tests/methodik/test-hilfe-entnahme.R;
# Sollwerte und Herleitungen dort): ratchet_threshold = 0 abgelehnt, Hinweise der PWR bei negativem Wert und bei
# Überlauf, Zusatz der SWR-Zeile bei timing = "end".
@testset "fehler: Hilfe-Punkte der Entnahme" begin
    using Random
    function mit(f)
        p = Pipe(); tl = Test.TestLogger()
        r = redirect_stderr(p) do
            with_logger(tl) do
                f()
            end
        end
        close(p.in)
        return r, read(p, String) * join([string(l.message) for l in tl.logs], " ")
    end
    fehler(f) = try
        f(); ""
    catch e
        sprint(showerror, e)
    end
    @test occursin("ratchet_threshold", fehler(() -> withdrawal_rule("ratchet"; ratchet_threshold = 0)))
    @test occursin("ratchet_threshold", fehler(() -> withdrawal_rule("ratchet"; ratchet_threshold = -1)))
    @test fehler(() -> withdrawal_rule("ratchet"; ratchet_threshold = 1e-9)) == ""

    R = reshape([1.05, 0, 1.05, 1.05, 1.05], 5, 1)
    p, m = mit(() -> withdrawal_perfect_rate(R; legacy = 0.5))
    @test occursin("1 Pfad(e) mit negativer PWR", m)
    @test isapprox(p[1], -0.5 / (1.05^3 + 1.05^2 + 1.05) * 100; rtol = 1e-12)
    R2 = [1.05 1.05; 1.02 1.02; 0.97 0.97; 1.04 1.04; 1.05 7.0]
    p2, m2 = mit(() -> withdrawal_perfect_rate(R2))
    @test m2 == ""
    r = [1.05, 1.02, 0.97, 1.04]
    soll = prod(r) / (1 + sum(prod(r[i:4]) for i in 1:4)) * 100
    @test isapprox(p2[1], soll; rtol = 1e-12) && isapprox(p2[2], soll; rtol = 1e-12)

    R3 = [1e200 1.05; 1e200 1.05; 1e200 1.05]
    p3, m3 = mit(() -> withdrawal_perfect_rate(R3))
    @test occursin("1 Pfad(e) ohne PWR (NA)", m3)
    @test isnan(p3[1]) && isapprox(p3[2], 1.05^3 / (1.05^3 + 1.05^2 + 1.05) * 100; rtol = 1e-12)

    Rw = exp.(0.04 .+ 0.1 .* randn(MersenneTwister(1), 20, 30))
    a, _ = mit(() -> withdrawal_simulation(Rw, withdrawal_rule("constant"; rate = 4); start_value = 1e6, inflation = 2))
    b, _ = mit(() -> withdrawal_simulation(Rw, withdrawal_rule("constant"; rate = 4); start_value = 1e6, inflation = 2,
                                           timing = "end"))
    za = filter(z -> occursin("SWR", z), split(sprint(show, MIME"text/plain"(), a), "\n"))
    zb = filter(z -> occursin("SWR", z), split(sprint(show, MIME"text/plain"(), b), "\n"))
    @test !isempty(za) && !any(z -> occursin("jährlich, Jahresbeginn", z), za)
    @test any(z -> occursin("(jährlich, Jahresbeginn)", z), zb)
end
