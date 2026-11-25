# Engine in Julia (Gegenstück zu tests/methodik/test-engine-kalender-je-anlage.R; Sollwerte und Herleitungen dort):
# Termine je Anlage an ihrem eigenen Handelstag (Sparplan, Rebalancing mit wartendem Käufer bzw. Verkäufer, Ernte),
# Geldzins auf Geld im Depot (cash_rate).
@testset "fehler: Engine, Termine je Anlage und Geldzins" begin
    q(f) = redirect_stderr(() -> redirect_stdout(f, devnull), devnull)
    tg = [Date(2024, 4, 29), Date(2024, 4, 30), Date(2024, 5, 1), Date(2024, 5, 2), Date(2024, 5, 3)]
    st = create_strategy(A = asset_config("etf"; share = 0.5), B = asset_config("etf"; share = 0.5))
    lauf(a, b; s = st, kw...) = q(() -> simulation(RFrame("date" => tg, "A" => Float64.(a), "B" => Float64.(b)), s;
                                                   start_value = 10000, kw...))
    zeile(r, t) = findfirst(==(t), r["dates"])
    # Sparplan: B kauft am 02.05. zu 80 (6,25 Stück), Endwert 10000
    r = lauf(fill(100, 5), [100, 100, NaN, 80, 80]; dca = dca_plan(; value = 1000, span = 1, unit = "month"))
    @test isapprox(r["worth"][end], 10000; rtol = 1e-12)
    @test isapprox(r["report"]["B"]["money"][zeile(r, Date(2024, 5, 1))], 500; rtol = 1e-12)
    @test isapprox(r["report"]["B"]["worth"][zeile(r, Date(2024, 5, 2))], 56.25 * 80; rtol = 1e-12)
    err = IOBuffer()
    SimLev.RParallel.with_message_stream(() -> simulation(RFrame("date" => tg, "A" => fill(100.0, 5),
                                                                 "B" => [100, 100, NaN, 80, 80]), st;
                                                          dca = dca_plan(; value = 1000, span = 1, unit = "month")), err)
    m = String(take!(err))
    @test occursin("an 1 Tagen fielen Termine", m) && occursin("erstmals am 2024-05-01", m)
    # Rebalancing: Käufer wartet (12250), Verkäufer wartet (11600)
    r = lauf([100, 100, 120, 120, 120], [100, 100, NaN, 125, 125]; rebalance = rebalance_plan(; unit = "month"))
    @test isapprox(r["worth"][end], 12250; rtol = 1e-12)
    s = lauf([100, 120, NaN, 132, 132], fill(100, 5); rebalance = rebalance_plan(; unit = "month"))
    @test isapprox(s["worth"][end], 11600; rtol = 1e-12)
    @test isapprox(s["report"]["A"]["worth"][zeile(s, Date(2024, 5, 2))], 6100; rtol = 1e-12)
    # Ernte am 02.05.: Gewinn 1000 = Pauschbetrag
    sc = create_strategy(A = asset_config("certificate"; share = 0.5), B = asset_config("certificate"; share = 0.5))
    r = lauf(fill(100, 5), [100, 110, NaN, 120, 120]; s = sc, tax = tax_profile(; harvest = harvest_rule(; day = "05-01")))
    @test isapprox(r["tax_report"]["sparer_pauschbetrag_used"], 1000; rtol = 1e-12)
    @test abs(r["tax_report"]["total_taxes_paid"]) <= 1e-12
    # Geldzins: 10000 (1,03)^(366/365,25); cash_rate = 0 wie ohne Angabe; wartendes Geld einen Tag verzinst
    td = collect(Date(2024, 1, 1):Day(1):Date(2025, 1, 1))
    d = RFrame("date" => td, "A" => 100 .* 1.0002 .^ (0:length(td) - 1), "kauf" => falses(length(td)),
               "verkauf" => falses(length(td)))
    ss = create_strategy(A = asset_config("etf"; share = 1, trading = "signal", signal_buy = "kauf", signal_sell = "verkauf"))
    @test isapprox(q(() -> simulation(d, ss; cash_rate = 3))["worth"][end], 10000 * 1.03^(366 / 365.25); rtol = 1e-13)
    @test q(() -> simulation(d, ss))["worth"] == q(() -> simulation(d, ss; cash_rate = 0))["worth"]
    g = 1.03^(1 / 365.25)
    s = lauf(fill(100, 5), [100, 100, NaN, 80, 80]; dca = dca_plan(; value = 1000, span = 1, unit = "month"), cash_rate = 3)
    @test isapprox(s["worth"][end], 10000 + 500 * (g - 1); rtol = 1e-13)
    @test_throws Exception q(() -> simulation(d, ss; cash_rate = -100))
end
