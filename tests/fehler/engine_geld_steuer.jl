# Engine in Julia (Gegenstück zu tests/methodik/test-engine-geld-steuer.R; Sollwerte und Herleitungen dort):
# Verkaufsziel des Rebalancings mit Steuer als Fixpunkt, Tages-Batch der Verkäufe, Erstattung nur an gestartete
# Anlagen, Kauf- und Verkaufssignal am selben Tag, Grundlage der Drawdowns.
@testset "fehler: Engine, Geld und Steuer" begin
    q(f) = redirect_stderr(() -> redirect_stdout(f, devnull), devnull)
    r_satz = 0.26375
    werktage(von, n) = filter(t -> dayofweek(t) <= 5, collect(von:Day(1):(von + Day(2n + 10))))[1:n]
    zeile(r, t) = findfirst(==(t), r["dates"])
    # Fixpunkt: V = (15000 - 10000 k) / (1 - k/2), k = r (1 - TFS) / 2
    tg = werktage(Date(2021, 1, 4), 40)
    for tfs in (0.0, 30.0)
        st = create_strategy(A = asset_config("etf"; share = 0.5, partial_exemption = tfs),
                             B = asset_config("etf"; share = 0.5))
        r = q(() -> simulation(RFrame("date" => tg, "A" => [fill(100.0, 20); fill(200.0, 20)], "B" => fill(100.0, 40),
                                      "ev" => (1:40) .== 31), st;
                               rebalance = rebalance_plan(; event_col = "ev", event_mode = "replace", skip = true),
                               tax = tax_profile(; sparer_pauschbetrag = 0, base_rate = 0)))
        k = r_satz * (1 - tfs / 100) / 2
        V = (15000 - 10000k) / (1 - k / 2)
        z = zeile(r, tg[31])
        @test isapprox(r["report"]["A"]["total"][z], V / 2; rtol = 1e-12)
        @test isapprox(r["report"]["B"]["total"][z], V / 2; rtol = 1e-12)
        @test isapprox(r["tax_report"]["total_taxes_paid"], 15000 - V; rtol = 1e-12)
    end
    # Tages-Batch: A +2500, B +1500 am letzten Tag, Pauschbetrag 1000 -> X = r 3000, anteilig; Reihenfolge egal
    tb = werktage(Date(2021, 3, 1), 6)
    pa, pb = [fill(100.0, 5); 125.0], [fill(100.0, 5); 115.0]
    for ord in (("A", "B"), ("B", "A"))
        st = create_strategy(; (Symbol(a) => asset_config("etf"; share = 0.5) for a in ord)...)
        cols = Dict("A" => pa, "B" => pb)
        r = q(() -> simulation(RFrame("date" => tb, ord[1] => cols[ord[1]], ord[2] => cols[ord[2]]), st;
                               start_value = 20000, liquidate = true, tax = tax_profile(; base_rate = 0)))
        X = r_satz * 3000
        @test isapprox(r["tax_report"]["total_taxes_paid"], X; rtol = 1e-12)
        @test isapprox(r["report"]["A"]["total"][end], 12500 - X * 2500 / 4000; rtol = 1e-12)
        @test isapprox(r["report"]["B"]["total"][end], 11500 - X * 1500 / 4000; rtol = 1e-12)
    end
    # Erstattung nur an gestartete Anlagen
    td = Date.(["2021-01-04", "2021-03-01", "2021-05-03", "2021-07-01", "2021-09-01", "2021-11-01", "2022-01-03",
                "2022-02-01", "2022-03-01", "2022-04-01"])
    st = create_strategy(A = asset_config("etf"; share = 0.5, trading = "signal", signal_buy = "k", signal_sell = "v"),
                         B = asset_config("etf"; share = 0.5, start = "2022-03-01"))
    r = q(() -> simulation(RFrame("date" => td, "A" => [100.0, 100, 130, 130, 100, 100, 100, 100, 100, 100],
                                  "B" => fill(100.0, 10), "k" => in.(1:10, Ref([1, 4])), "v" => in.(1:10, Ref([3, 5]))),
                           st; tax = tax_profile(; base_rate = 0)))
    nach = (13000 - r_satz * 2000) / 130 * 100
    @test isapprox(r["report"]["A"]["money"][zeile(r, Date(2022, 1, 3))], nach + r_satz * 2000; rtol = 1e-12)
    @test r["report"]["B"]["money"][zeile(r, Date(2022, 2, 1))] == 0.0
    @test r["tax_report"]["total_taxes_paid"] == 0.0
    # Kauf- und Verkaufssignal am selben Tag: ein Kauf, ein Verkauf
    ts = werktage(Date(2021, 3, 1), 16)
    st = create_strategy(A = asset_config("etf"; trading = "signal", signal_buy = "k", signal_sell = "v", spread = 1))
    r = q(() -> simulation(RFrame("date" => ts, "A" => fill(100.0, 16), "k" => in.(1:16, Ref([2, 4, 5, 6, 12, 13])),
                                  "v" => in.(1:16, Ref([9, 4, 5, 6, 12, 13]))), st))
    @test isapprox(r["worth"][end], 10000 * 99.5 / 100.5; rtol = 1e-12)
    # Drawdown-Grundlage: twr_index 0,5, Depotwert 0,4, Einmalanlage 0,5
    dd_t = Date.(["2021-01-29", "2021-02-01", "2021-02-02"])
    st = create_strategy(A = asset_config("etf"))
    f = RFrame("date" => dd_t, "A" => [100.0, 50.0, 100.0])
    dd(r) = r["drawdowns"][in.(r["dates"], Ref(dd_t))]
    @test isapprox(dd(simulation(f, st; dca = dca_plan(1000, 1; skip = true))), [0, 0.5, 0]; atol = 1e-15)
    @test isapprox(dd(simulation(f, st; dca = dca_plan(1000, 1; skip = true, drawdown = "worth"))), [0, 0.4, 0]; atol = 1e-15)
    @test isapprox(dd(simulation(f, st)), [0, 0.5, 0]; atol = 1e-15)
    @test_throws Exception dca_plan(1000, 1; drawdown = "x")
end
