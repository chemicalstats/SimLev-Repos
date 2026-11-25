# Engine in Julia (Gegenstück zu tests/methodik/test-engine-ernte-zins.R; Sollwerte und Herleitungen dort):
# Ernte nur, wenn die Steuerersparnis Spread und Gebühren übersteigt, nicht allein gegen den Verlusttopf, anteilig im
# Tages-Batch, vorgezogen ohne Handelstag bis zum 30.12.; Steuer auf Zinsen aus cash_rate; Vergleich
# Einmalanlage/Sparplan (Starttermine, liquidate, cash_rate).
@testset "fehler: Engine, Ernte und Steuer auf Zinsen" begin
    q(f) = redirect_stderr(() -> redirect_stdout(f, devnull), devnull)
    tg = collect(Date(2024, 1, 1):Day(1):Date(2024, 8, 31))
    kurs = [t < Date(2024, 6, 3) ? 100.0 : 110.0 for t in tg]
    zert = create_strategy(A = asset_config("certificate"))
    ernte(cc = true; kw...) = tax_profile(; harvest = harvest_rule(; day = "06-03", cost_check = cc), kw...)
    d = RFrame("date" => tg, "A" => kurs)
    lauf(f, tax) = q(() -> simulation(d, zert; start_value = 10000, costs = sim_costs(; order_fee = f), tax = tax))
    a = lauf(100, ernte()); b = lauf(110, ernte()); b0 = lauf(110, tax_profile()); c = lauf(110, ernte(false))
    @test isapprox(a["worth"][end], 10690; rtol = 1e-12)
    @test isapprox(a["tax_report"]["sparer_pauschbetrag_used"], 790; rtol = 1e-12)
    @test isapprox(b["worth"][end], 10879; rtol = 1e-12)
    @test b["worth"] == b0["worth"]
    @test isapprox(c["worth"][end], 10659; rtol = 1e-12)
    # Spread 1 % (Ernte) und 2 % (keine)
    sp(s) = q(() -> simulation(d, create_strategy(A = asset_config("certificate"; spread = s)); start_value = 10000,
                               tax = ernte()))
    u1 = 10000 / 100.5; u2 = 10000 / 101
    @test isapprox(sp(1)["tax_report"]["sparer_pauschbetrag_used"], u1 * (110 * 0.995 - 100.5); rtol = 1e-12)
    @test isapprox(sp(2)["worth"][end], 110 * u2; rtol = 1e-12)
    # Tages-Batch: zwei Anlagen je 500, Reihenfolge ohne Wirkung
    d2 = RFrame("date" => tg, "A" => kurs, "B" => kurs)
    s1 = create_strategy(A = asset_config("certificate"; share = 0.5), B = asset_config("certificate"; share = 0.5))
    s2 = create_strategy(B = asset_config("certificate"; share = 0.5), A = asset_config("certificate"; share = 0.5))
    r1 = q(() -> simulation(d2, s1; start_value = 20000, tax = ernte()))
    r2 = q(() -> simulation(d2, s2; start_value = 20000, tax = ernte()))
    @test isapprox(r1["tax_report"]["sparer_pauschbetrag_used"], 1000; rtol = 1e-9)
    @test r1["worth"] == r2["worth"]
    # Verlusttopf: ohne Pauschbetrag keine Ernte, mit Pauschbetrag Topf + Pauschbetrag genutzt
    v = RFrame("date" => tg, "A" => [t < Date(2024, 3, 1) ? 100.0 : 80.0 for t in tg],
               "B" => [t < Date(2024, 6, 3) ? 100.0 : 150.0 for t in tg],
               "k" => tg .== tg[1], "v" => tg .== Date(2024, 3, 1))
    sv = create_strategy(A = asset_config("certificate", "signal"; share = 0.5, signal_buy = "k", signal_sell = "v"),
                         B = asset_config("certificate"; share = 0.5))
    v0 = q(() -> simulation(v, sv; start_value = 10000, tax = ernte(; sparer_pauschbetrag = 0)))
    v1 = q(() -> simulation(v, sv; start_value = 10000, tax = ernte(; sparer_pauschbetrag = 1000)))
    @test isapprox(v0["tax_report"]["loss_carryforward_capital"], 1000; rtol = 1e-12)
    @test isapprox(v1["tax_report"]["loss_carryforward_capital"], 0; atol = 1e-9)
    @test isapprox(v1["tax_report"]["sparer_pauschbetrag_used"], 1000; rtol = 1e-9)
    # vorgezogene Ernte am 27.12.2023 mit Hinweis
    dd = collect(Date(2023, 11, 1):Day(1):Date(2024, 1, 10))
    keep = [!(Date(2023, 12, 28) <= t <= Date(2023, 12, 31)) for t in dd]
    dv = RFrame("date" => dd[keep], "A" => (100 .+ (0:length(dd) - 1) .* 0.5)[keep])
    err = IOBuffer()
    rv = SimLev.RParallel.with_message_stream(() -> simulation(dv, zert; start_value = 10000,
                                                                tax = tax_profile(; harvest = harvest_rule(; day = "12-28"))), err)
    m = String(take!(err))
    @test isapprox(rv["tax_report"]["sparer_pauschbetrag_used"], 1000; rtol = 1e-9)
    @test occursin("an 1 Tagen zog eine Anlage ihre Ernte", m) && occursin("erstmals am 2023-12-27", m)
    @test rv["harvest_days"] == [Date(2023, 12, 27)]
    # Steuer auf Zinsen
    dz = collect(Date(2024, 1, 1):Day(1):Date(2025, 3, 31))
    z = RFrame("date" => dz, "A" => 100 .+ (0:length(dz) - 1) .* 1e-6, "k" => falses(length(dz)), "v" => falses(length(dz)))
    sz = create_strategy(A = asset_config("certificate", "signal"; signal_buy = "k", signal_sell = "v"))
    rz = q(() -> simulation(z, sz; start_value = 100000, cash_rate = 3, tax = tax_profile()))
    g = 1.03^(1 / 365.25); z1 = 100000 * (g^365 - 1); t1 = 0.26375 * (z1 - 1000); m1 = 100000 * g^365 - t1
    @test isapprox(rz["tax_report"]["total_taxes_paid"], t1; rtol = 1e-12)
    @test isapprox(rz["worth"][end], m1 * g^90; rtol = 1e-12)
    # Vergleich Einmalanlage/Sparplan
    dp_ = collect(Date(2015, 1, 1):Day(1):Date(2019, 12, 31))
    p = RFrame("date" => dp_, "A" => 100 .+ (0:length(dp_) - 1) .* 0.02)
    wk = [Dates.dayofweek(t) <= 5 for t in dp_]
    pw = RFrame("date" => dp_[wk], "A" => (100 .+ (0:length(dp_) - 1) .* 0.02)[wk])
    se = create_strategy(A = asset_config("etf"))
    c1 = q(() -> planning_lumpsum_vs_dca(pw, se; amount = 12000, months = 12, horizon = 3, step = 1))
    @test length(c1["start"]) == 25 && c1["start"][5] == Date(2015, 5, 1)
    pa = q(() -> planning_lumpsum_vs_dca(p, se; amount = 12000, months = 12, horizon = 3, step = 6))
    pb = q(() -> planning_lumpsum_vs_dca(p, se; amount = 12000, months = 12, horizon = 3, step = 6,
                                         sim_args = RList("liquidate" => true)))
    @test all(pb["exact"]) && pb["dca"] == pa["dca"]
    pz = q(() -> planning_lumpsum_vs_dca(p, se; amount = 2000, months = 2, horizon = 1, step = 12, cash_rate = 3))
    wz = 1000 * (g^31 - 1)
    @test isapprox(pz["dca"][1], (1000 / 100 + (1000 + wz) / (100 + 31 * 0.02)) * (100 + 364 * 0.02); rtol = 1e-12)
end
