# Entnahme und Planung in Julia (Gegenstück zu tests/methodik/test-entnahme-planung.R; Sollwerte und Herleitungen dort):
# Basiszins vom Jahresanfang, hebeler im letzten Planjahr, ce_spending gescheiterter Pfade, nominale Beträge,
# Zielplanung mit späten Entnahmen, Knock-out im Hebelvergleich, ganze Bausteine als Listenelement im Raster von
# sensitivity_grid (seit 1.7.1), einzelner Baustein und Bausteinspalte als Kurztext (seit 1.7.1), gleiche Gewichte in
# withdrawal_max_rate, Liquidation im
# Sparplan-Vergleich, Lots mit negativem Geldrest und Druck der Entnahme.
@testset "fehler: Entnahme und Planung" begin
    SL = SimLev
    W = SimLev.Withdrawal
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
    still(f) = mit_stderr(f)[1]
    druck(s) = (io = IOBuffer(); W._print_summary_wd(io, s); String(take!(io)))
    konst(r) = withdrawal_rule("constant"; rate = r)
    # Basiszins vom Jahresanfang: 2 321,00 bzw. 6 198,125
    R = fill(1.005, 12, 1); inc = [RList("start" => 1, "amount" => 1e6)]
    tx(B) = still(() -> withdrawal_simulation(R; rule = konst(4), start_value = 1e6, frequency = "month", tax = tax_profile(),
                                              base_rate = reshape(Float64.(B), 12, 1), income = inc))["paths"]["taxes"][1]
    @test isapprox(tx(vcat(2, fill(5, 11))), 2321; rtol = 1e-12)
    @test isapprox(tx(fill(2, 12)), 2321; rtol = 1e-12)
    @test isapprox(tx(vcat(5, fill(2, 11))), 6198.125; rtol = 1e-12)
    # hebeler im letzten Planjahr: 100/3, 100/3, 100/6, Erfolg, Endvermögen 0
    h = still(() -> withdrawal_simulation(reshape([1.0, 0.5, 1.0], 3, 1); rule = withdrawal_rule("hebeler"; exp_return = 0, smoothing = 75),
                                          start_value = 100))
    @test isapprox(vec(h["planned"]), [100 / 3, 100 / 3, 100 / 6]; rtol = 1e-14)
    @test h["paths"]["success"][1] == true && h["paths"]["terminal_real"][1] == 0
    # ce_spending gescheiterter Pfade NA, Hinweis
    c, err = mit_stderr(() -> withdrawal_simulation([1.0 2.0; 1.0 2.0; 1.0 2.0]; rule = konst(50), start_value = 100))
    @test collect(c["paths"]["success"]) == [false, true]
    @test isnan(c["paths"]["ce_spending"][1]) && c["paths"]["ce_spending"][2] == 50
    @test count("ce_spending", err) == 1
    # nominal
    Rn = reshape([1.05, 0.97, 1.08, 1.02], 4, 1)
    a, ea = mit_stderr(() -> withdrawal_simulation(Rn; rule = konst(4), start_value = 1000))
    b, eb = mit_stderr(() -> withdrawal_simulation(Rn; rule = konst(4), start_value = 1000, inflation = 2))
    @test occursin("nominal", ea) && !occursin("nominal", eb)
    @test a["nominal"] === true && b["nominal"] === false
    @test occursin("nominal (inflation = 0)", druck(W._summary_wd(a)))
    # planning_goal mit späten Entnahmen
    cf = vcat(fill(12000.0, 30), fill(-60000.0, 30))
    g5 = still(() -> planning_goal(fill(1.05, 1, 1), 10000, 0, 60; contributions = cf, n_grid = 301, n_sim = 100, seed = 1))
    @test g5["probability"] == 0 && g5["probability_dp"] < 1e-3
    @test isapprox(g5["grid"][end], 20 * 30 * 60000; rtol = 1e-14)
    g6 = still(() -> planning_goal(fill(1.06, 1, 1), 10000, 0, 60; contributions = cf, n_grid = 301, n_sim = 100, seed = 1))
    @test g6["probability"] == 1 && g6["probability_dp"] > 1 - 1e-3
    # Knock-out
    n = 700
    r = 3e-4 .+ 0.01 .* sin.((1:n) .* 0.913); r[350] = -0.45
    d = RFrame("date" => collect(Date(2015, 1, 1):Day(1):Date(2015, 1, 1) + Day(n - 1)), "idx" => 100 .* cumprod(1 .+ r))
    k = still(() -> sensitivity_leverage(d, "idx"; leverages = [1.0, 2.0, 3.0, 4.0], cores = 1))
    @test collect(k["knockout"]) == [false, false, true, true]
    @test collect(k["cagr"])[3:4] == [-1.0, -1.0]
    @test SL.attrs(k)["optimal"].values[1] in (1.0, 2.0)
    d2 = RFrame("date" => d["date"], "idx" => 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* cos.((1:n) .* 1.37)))
    k2, e2 = mit_stderr(() -> sensitivity_leverage(d2, "idx"; leverages = [1.0, 1.5, 2.0], rate = 3, cores = 1))
    @test SL.attrs(k2)["optimal"].values[2] == 1.0 && occursin("am Rand des Rasters", e2)
    # sensitivity_grid: ganze Bausteine als Listenelement wie die Tabelle mit Objektspalte; nothing lässt den Baustein
    # weg; ein Baustein der falschen Art wird weiter abgelehnt
    ng = 500
    dg = RFrame("date" => collect(Date(2015, 1, 1):Day(1):Date(2015, 1, 1) + Day(ng - 1)),
                "A" => 100 .* cumprod(1 .+ 5e-4 .+ 0.01 .* sin.((1:ng) .* 0.913)))
    sg = create_strategy("A" => asset_config("etf", "bnh"))
    gr(g) = still(() -> sensitivity_grid(dg, sg, g; sim_args = (liquidate = true,), cores = 1))
    gleich(a, b) = names(a) == names(b) && all(k -> isequal(collect(a[k]), collect(b[k])), names(a))
    tp = [tax_profile(), tax_profile(church_tax = 9)]
    ga = gr(["tax" => tp])
    @test gleich(ga, gr(RFrame("tax" => Any[tp...])))
    @test ga["cagr"][1] > ga["cagr"][2]
    sc = Any[nothing, sim_costs(order_fee = 5)]
    gb = gr(["costs" => sc])
    @test gleich(gb, gr(RFrame("costs" => sc)))
    @test gb["cagr"][1] == gr(["liquidate" => [true]])["cagr"][1]
    falsch = "tax muss NULL oder ein Objekt aus tax_profile() sein"
    for g in (["tax" => [sim_costs()]], RFrame("tax" => Any[sim_costs()]))
        @test occursin(falsch, try gr(g); "" catch e; sprint(showerror, e) end)
    end
    leer = try gr(["tax" => Any[]]); "" catch e; sprint(showerror, e) end   # wie bisher abgelehnt
    @test occursin("sensitivity_grid: Leeres Raster.", leer)
    # sensitivity_grid: einzelner Baustein wie die Liste mit einem Element; Bausteinspalte als Kurztext (Sollwerte
    # wörtlich wie in R und Python)
    dk = RFrame("date" => dg["date"], "A" => dg["A"], "sig" => collect((1:ng) .% 90 .== 0))
    gk(g) = still(() -> sensitivity_grid(dk, sg, g; sim_args = (liquidate = true,), cores = 1))
    # Liste einfacher Werte mit fehlendem Element: Text "NA" (Sollwert wörtlich wie in R und Python; bis dahin Abbruch)
    @test collect(gk(["splits.thresh" => Any[[20, 500], missing]])["splits.thresh"]) == ["20/500", "NA"]
    bs = [
        "costs" => Any[nothing, sim_costs(), sim_costs(order_fee = 5), sim_costs(order_fee = 5, dca_fee = 0)],
        "dca" => Any[nothing, dca_plan(100, 1), dca_plan(100, 1; unit = "quarter"), dca_plan(100, 1; days = [1, 15], skip = true)],
        "rebalance" => Any[nothing, rebalance_plan(), rebalance_plan(; unit = "year"), rebalance_plan(; thresh = 2.5, event_col = "sig")],
        "splits" => Any[nothing, split_rule([20, 500]), split_rule([1 / 3, 1e15])],
        "tax" => Any[nothing, tax_profile(), tax_profile(; church_tax = 9),
                     tax_profile(; base_rate = -0.5, harvest = harvest_rule(; loss_pot = false))],
    ]
    soll = Dict(
        "costs" => ["", "sim_costs()", "sim_costs(order_fee=5)", "sim_costs(order_fee=5, dca_fee=0)"],
        "dca" => ["", "dca_plan(value=100, span=1)", "dca_plan(value=100, span=1, unit=\"quarter\")",
                  "dca_plan(value=100, span=1, days=c(1, 15), skip=TRUE)"],
        "rebalance" => ["", "rebalance_plan()", "rebalance_plan(unit=\"year\")", "rebalance_plan(thresh=2.5, event_col=\"sig\")"],
        "splits" => ["", "split_rule(thresh=c(20, 500))", "split_rule(thresh=c(0.333333333333333, 1e+15))"],
        "tax" => ["", "tax_profile()", "tax_profile(church_tax=9)",
                  "tax_profile(base_rate=-0.5, harvest=harvest_rule(loss_pot=FALSE))"],
    )
    for (k, v) in bs
        g = gk([k => v])
        @test collect(g[k]) == soll[k]
        @test collect(gk(RFrame(k => v))[k]) == soll[k]                  # Tabellenform gleich
        e = gk([k => v[3]])                                              # einzelner Baustein ohne Liste
        @test gleich(e, gk([k => Any[v[3]]]))
        @test names(e) == names(g) && all(c -> isequal(collect(e[c]), collect(g[c])[3:3]), names(e))
        @test collect(e[k]) == [soll[k][3]]
    end
    m = gk(["tax" => tax_profile(; income = income_rate(42)), "start_value" => [1000, 2000]])
    @test collect(m["tax"]) == fill("tax_profile(income=income_rate(marginal_rate=42))", 2)
    @test collect(m["start_value"]) == [1000, 2000]
    # gleiche Gewichte wie keine
    gg = 1 .+ collect(range(0, 0.038; length = 20)); ny = 25
    Rg = repeat(permutedims(gg), ny, 1)
    w0 = still(() -> withdrawal_max_rate(Rg; success = 0.95))
    xp = RList("returns" => Rg, "inflation" => ones(ny, 20), "frequency" => "year", "weights" => fill(0.1, 20);
               class = "withdrawal_paths")
    w1 = still(() -> withdrawal_max_rate(xp; success = 0.95))
    @test w1.values[1] == w0.values[1]
    # Lots mit negativem Geldrest
    _, ln, lb, lv, _ = SimLev.WithdrawalCore.wd_lots(Int32[2], [10.0, 5.0], [1.0, 2.0], [0.5, 0.0], [20.0], 18.0, 1e-12)
    @test isapprox(ln, [34 / 3, 20 / 3]; rtol = 1e-14) && isapprox(lb, [8.5, 10]; rtol = 1e-14) && isapprox(lv, [0.425, 0]; rtol = 1e-14)
    _, ln2, _, _, lg2 = SimLev.WithdrawalCore.wd_lots(Int32[1, 2], [1.0, 2.0, 1.0], [1.0, 1.0, 1.0], [0.0, 0.0, 0.0], [5.0, 15.0], 10.0, 1e-12)
    @test isapprox(ln2, [5.0, 5.0]; rtol = 1e-14) && collect(lg2) == [0, 1]
    # Druck: Konsumzeilen, Quantilnamen, SWR ohne PWR, probs
    Rd = exp.(0.04 .+ 0.12 .* sin.(reshape(1:1000, 25, 40) .* 0.77))
    s = W._summary_wd(still(() -> withdrawal_simulation(Rd; rule = konst(4), start_value = 1000, inflation = 2)))
    @test s["spending_by_year"].rownames == ["Jahr 1", "Jahr 10", "Jahr 20", "Jahr 25"]
    @test !occursin("Entnahme Jahr 1", druck(s))
    @test occursin("q02.5", druck(W._summary_wd(still(() -> withdrawal_simulation(Rd; rule = konst(4), start_value = 1000,
                                                                                  inflation = 2)); probs = [0.025, 0.5, 0.975])))
    @test_throws Exception W._summary_wd(still(() -> withdrawal_simulation(Rd; rule = konst(4), start_value = 1000, inflation = 2)); probs = [1.5])
    Rq = exp.(0.01 .+ 0.06 .* sin.(reshape(1:800, 80, 10) .* 0.53))
    q = still(() -> withdrawal_simulation(Rq; rule = konst(4), start_value = 1000, frequency = "quarter", inflation = 2,
                                          horizon = withdrawal_horizon("fixed"; years = 15)))
    sq, eq = mit_stderr(() -> W._summary_wd(q))
    @test isnan(sq["swr"]) && !occursin("min", eq)
    @test occursin("nicht verfügbar", druck(sq))
    o = still(() -> withdrawal_simulation(ones(24, 1); rule = withdrawal_rule("one_over_n"), start_value = 1e6, frequency = "month"))
    @test o["paths"]["terminal_real"][1] == 0
end
