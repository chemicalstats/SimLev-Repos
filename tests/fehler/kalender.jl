# Kalender und Datenmodell in Julia (Gegenstück zu tests/methodik/test-kalender.R): Zeilen ohne Kurs in einer Tabelle
# sind keine Handelstage (Sollwerte aus Handrechnung, siehe dort), Rollen je Spalte (series_roles, series_align(roles =))
# mit den Meldungen und der Haltbarkeit bei rows(); Stufenreihen in Kalendertagen, Verzug von Makroreihen,
# Kalendertabellen ohne filled und Signalspalten in simulation().
@testset "fehler: Kalender und Rollen" begin
    tage = Date[Date(2024, 1, 2), Date(2024, 1, 3), Date(2024, 1, 4), Date(2024, 1, 5), Date(2024, 1, 8), Date(2024, 1, 9)]
    d = RFrame("date" => tage, "A" => [1.0, 2, NaN, 4, 5, 6], "B" => [2.0, 1, 3, 5, NaN, 4])
    sma = redirect_stderr(devnull) do
        indicator_ma(d; columns = "A", n = 2)["A"]
    end
    @test isnan(sma[1]) && sma[2:end] == [1.5, 1.5, 3, 4.5, 5.5]
    ema = redirect_stderr(devnull) do
        indicator_ma(d; columns = "A", n = 2, method = "ema")["A"]
    end
    @test isapprox(ema[2:end], [3 / 2, 3 / 2, 19 / 6, 79 / 18, 295 / 54]; rtol = 1e-14)
    kor = redirect_stderr(devnull) do
        indicator_correlation(d; columns = "A", y = "B", n = 3)["A"]
    end
    @test all(isnan, kor[1:3]) && isapprox(kor[4:6], [48 / sqrt(3276), 48 / sqrt(3276), 18 / sqrt(624)]; rtol = 1e-14)
    m = redirect_stderr(devnull) do
        series_trading_days(d, "A"; trading_days = "all")
    end
    @test m == [true, true, false, true, true, true]
    leer = RFrame("date" => Date(2024, 1, 1) .+ Day.(0:3), "spx" => [100.0, 101, 102, 103], "zins" => [3.5, 3.5, 3.75, 3.75])
    @test isempty(series_roles(leer))
    r = series_roles(series_roles(leer; roles = Dict("zins" => "stufe")); roles = ["spx" => "kurs"])
    rr = series_roles(r)
    @test rr.names == ["spx", "zins"] && rr.values == ["kurs", "stufe"]
    @test !haskey(SimLev.attrs(leer), "roles")
    @test series_roles(SimLev.rows(r, 2:3)).values == ["kurs", "stufe"]
    @test series_roles(series_roles(r; roles = Dict("zins" => nothing))).names == ["spx"]
    for (bad, text) in ((Dict("x" => "stufe"), "series_roles: roles nennt Spalte(n) 'x', die es nicht gibt"),
                        (Dict("zins" => "zins"), "roles muss ein nach Spalten benannter Vektor"),
                        ("stufe", "roles muss ein nach Spalten benannter Vektor"),
                        (["zins" => "kurs", "zins" => "stufe"], "roles darf keine doppelten Namen"))
        e = try
            series_roles(leer; roles = bad); ""
        catch ex
            sprint(showerror, ex)
        end
        @test occursin(text, e)
    end
    a = RFrame("date" => Date(2024, 1, 1) .+ Day.(0:9), "value" => 100.0 .+ (0:9))
    z = RFrame("date" => [Date(2024, 1, 1), Date(2024, 1, 6)], "value" => [3.5, 3.75])
    mit = series_align(spx = a, zins = z, roles = Dict("zins" => "stufe"))
    ohne = series_align(spx = a, zins = z)
    @test SimLev.attrs(mit)["roles"].values == ["stufe"] && !haskey(SimLev.attrs(ohne), "roles")
    @test mit["zins"] == ohne["zins"] && mit["spx"] == ohne["spx"]
end

@testset "fehler: Stufenreihen, Makroverzug, simulation() ohne filled" begin
    q1 = collect(Date(2024, 1, 1):Day(1):Date(2024, 3, 31))
    zins = [t < Date(2024, 2, 1) ? 2.0 : t < Date(2024, 3, 1) ? 3.5 : 1.0 for t in q1]
    wt = [dayofweek(t) <= 5 for t in q1]
    dk = series_roles(RFrame("date" => q1, "zins" => zins); roles = Dict("zins" => "stufe"))
    dh = SimLev.rows(dk, findall(wt))
    @test series_roles(dh).values == ["stufe"]
    a = signal_threshold(; data = dk, column = "zins", buy = 3, sell = 1.5, lag = 3)
    b = signal_threshold(; data = dh, column = "zins", buy = 3, sell = 1.5, lag = 3)
    erst(v, tage) = tage[findfirst(v)]
    @test (erst(a["buy"], q1), erst(a["sell"], q1)) == (Date(2024, 2, 4), Date(2024, 3, 4))
    @test (erst(b["buy"], q1[wt]), erst(b["sell"], q1[wt])) == (Date(2024, 2, 5), Date(2024, 3, 4))
    @test a["buy"][wt] == b["buy"] && a["sell"][wt] == b["sell"]
    m1 = indicator_ma(dk; columns = "zins", n = 10)["zins"]
    m2 = indicator_ma(dh; columns = "zins", n = 10)["zins"]
    @test isapprox(m1[[32, 36]], [2.15, 2.75]; rtol = 1e-14)
    @test isequal(m2, m1[wt])
    @test all(series_trading_days(dh, "zins"))
    d3 = series_roles(RFrame("date" => q1, "zins" => zins, "spx" => 100 .+ cumsum(Float64.(wt)));
                      roles = Dict("zins" => "stufe"))
    cc = signal_threshold(; data = d3, column = "zins", buy = 3, sell = 1.5, lag = 3, lag_column = "spx")
    @test erst(cc["buy"], q1) == Date(2024, 2, 6)
    e = try
        signal_threshold(zins; buy = 3, sell = 1.5, lag_column = "spx"); ""
    catch ex
        sprint(showerror, ex)
    end
    @test occursin("signal_threshold: lag_column braucht eine Tabelle", e)
    cpi = RFrame("date" => [Date(2020, 1, 1) + Month(k) for k in 0:5], "value" => 100.0 .+ (0:5),
                 "release" => [Date(2020, 2, 14) + Month(k) for k in 0:5])
    dd = collect(Date(2020, 1, 1):Day(1):Date(2020, 6, 30))
    v0 = redirect_stderr(devnull) do
        series_align_macro(dd, cpi)
    end
    v1 = series_align_macro(dd, cpi; release = "release")
    an(v, tage) = [v[findfirst(==(t), dd)] for t in tage]
    @test isequal(an(v0, [Date(2020, 1, 31), Date(2020, 2, 1), Date(2020, 2, 29), Date(2020, 3, 1)]), [NaN, 100, 100, 101])
    @test isequal(v0, series_align_macro(dd, cpi; lag = 1, lag_unit = "month"))
    @test isequal(an(v1, [Date(2020, 2, 13), Date(2020, 2, 14), Date(2020, 3, 13), Date(2020, 3, 14)]), [NaN, 100, 100, 101])
    tg = collect(Date(2024, 1, 1):Day(1):Date(2024, 1, 15))
    A = [100, 101, 102, 103, 104, 104, 104, 105, 106, 107, 108, 108, 108, 108, 109.0]
    B = [50, 51, 51, 52, 53, 53, 53, 54, 55, 56, 57, 57, 57, 57, 58.0]
    st = create_strategy(A = asset_config("etf"; share = 0.5), B = asset_config("etf"; share = 0.5))
    frei = [day(t) in (6, 7, 12, 13, 14) for t in tg]
    r1 = redirect_stderr(devnull) do
        simulation(RFrame("date" => tg, "A" => A, "B" => B), st)
    end
    r2 = simulation(RFrame("date" => tg[.!frei], "A" => A[.!frei], "B" => B[.!frei]), st)
    @test Vector{Bool}(r1["filled"]) == frei
    @test r1["worth"] == r2["worth"] && isequal(r1["statistics"]["sharpe"], r2["statistics"]["sharpe"])
    ss = create_strategy(A = asset_config("etf"; trading = "signal", signal_buy = "kauf", signal_sell = "verk"))
    h = RFrame("date" => tg[.!frei], "A" => A[.!frei], "kauf" => [NaN, NaN, 1.0, 0, 0, 0, 0, 0, 0, 0],
               "verk" => zeros(10))
    hl = RFrame("date" => tg[.!frei], "A" => A[.!frei], "kauf" => [false, false, true, false, false, false, false,
               false, false, false], "verk" => falses(10))
    s1 = redirect_stderr(devnull) do
        simulation(h, ss)
    end
    @test s1["worth"] == simulation(hl, ss)["worth"]
end

@testset "fehler: Pfade im Kalender der Daten, Hebelreihen, ppy, Lückenregel" begin
    # Sollwerte wie tests/methodik/test-kalender.R
    q(f) = redirect_stderr(f, devnull)
    dd = RFrame("date" => [Date(2024, 1, 8), Date(2024, 1, 9), Date(2024, 1, 12), Date(2024, 1, 15)], "r" => fill(1.0, 4))
    cfg = bootstrap_config(Dict("idx" => "r"))
    b = q(() -> bootstrap(dd, cfg; method = "raw", n = 1, seed = 1, progress = false))
    x1 = q(() -> bootstrap_data(b))
    @test collect(x1["date"]) == [Date(2000, 1, 3), Date(2000, 1, 4), Date(2000, 1, 7), Date(2000, 1, 10), Date(2000, 1, 11)]
    b0 = q(() -> bootstrap(RFrame("r" => fill(1.0, 4)), cfg; method = "raw", n = 1, seed = 1, progress = false))
    @test collect(q(() -> bootstrap_data(b0))["date"]) == collect(Date(2000, 1, 3):Day(1):Date(2000, 1, 7))
    dw = RFrame("date" => collect(Date(2024, 1, 1):Day(7):Date(2024, 3, 11)), "r" => fill(1.0, 11))
    cl = bootstrap_config(Dict("idx" => "r"); letfs = [Dict("base" => "idx", "leverage" => 2, "finance" => 0, "expense" => 0.365)])
    bw = q(() -> bootstrap(dw, cl; method = "raw", n = 1, seed = 2, progress = false))
    bo = q(() -> bootstrap(RFrame("r" => fill(1.0, 11)), cl; method = "raw", n = 1, seed = 2, progress = false))
    pw = bw["paths"][1]; po = bo["paths"][1]
    lw = pw isa RFrame ? pw["idx_l2"] : pw.data[:, findfirst(==("idx_l2"), pw.colnames)]
    lo = po isa RFrame ? po["idx_l2"] : po.data[:, findfirst(==("idx_l2"), po.colnames)]
    @test isapprox(lw, 100 .* (1 - 7e-5) .^ (0:11); rtol = 1e-13)
    @test isapprox(lo, 100 .* (1 - 1.4e-5) .^ (0:11); rtol = 1e-13)
    @test isapprox(q(() -> index_total_return([100.0, 100, 100]; yield = 2)), 100 .* (1 + 0.02 * 1.4 / 365.25) .^ (0:2);
                   rtol = 1e-13)
    tg = collect(Date(2024, 1, 1):Day(1):Date(2024, 1, 15))
    wk = [dayofweek(t) <= 5 for t in tg]
    idx = 100 .* cumprod([wk[i] && i > 1 ? 1.001 : 1.0 for i in eachindex(tg)])
    l2 = q(() -> series_leverage(RFrame("date" => tg, "idx" => idx), "idx"; leverage = 2, rate = 2))
    @test l2[6] == l2[5]
    @test isapprox(l2[8] / l2[5], 1 + 2 * 0.001 - 0.02 * 3 / 360; rtol = 1e-14)
    d = RFrame("date" => [Date(2020, 1, 31), Date(2020, 2, 29), Date(2020, 3, 31), Date(2020, 4, 30)],
               "A" => [100, 110, 121, 133.1], "B" => [100, 120, NaN, NaN])
    pr = q(() -> portfolio_returns(d, Dict("x" => Dict("A" => 0.5, "B" => 0.5)); frequency = "month"))
    prx = pr isa RFrame ? pr["x"] : vec(pr.data)
    @test isapprox(collect(prx), [1.15]; rtol = 1e-15)
    df = RFrame("date" => collect(Date(2024, 1, 1):Day(1):Date(2024, 1, 6)), "A" => fill(100.0, 6))
    fx = q(() -> series_convert_currency(df, "A", RFrame("date" => [Date(2024, 1, 4)], "v" => [2.0]); suffix = "_e"))
    @test isequal(collect(fx["A_e"]), [NaN, NaN, NaN, 50, 50, 50])
    mm = q(() -> index_money_market(df, RFrame("date" => [Date(2024, 1, 3)], "v" => [3.6])))
    @test isnan(mm[1]) && isnan(mm[2]) && isapprox(mm[3:6], 100 .* 1.0001 .^ (0:3); rtol = 1e-13)
end

@testset "fehler: Anleihe, Prüfbericht, Länderziel, Nahtstellen, Taktik über Handelstage" begin
    # Sollwerte wie tests/methodik/test-kalender.R (Herleitung dort)
    q(f) = redirect_stderr(f, devnull)
    tg = collect(Date(2020, 1, 1):Day(1):Date(2021, 12, 31))
    t = Float64[Dates.value(x - tg[1]) for x in tg]
    d = RFrame("date" => tg)
    @test isapprox(q(() -> index_bond(d, 5; coupon_frequency = 1)), 100 .* 1.05 .^ (t ./ 365.25); rtol = 1e-12)
    @test isapprox(q(() -> index_bond(d, 5; coupon_frequency = 2)), 100 .* 1.025 .^ (2 .* t ./ 365.25); rtol = 1e-12)
    wt = [dayofweek(x) <= 5 for x in tg]
    @test isapprox(q(() -> index_bond(RFrame("date" => tg[wt]), 5)), 100 .* 1.05 .^ (t[wt] ./ 365.25); rtol = 1e-12)
    ck = RFrame("date" => [Date(2024, 1, 1), Date(2024, 1, 2), Date(2024, 1, 3), Date(2024, 1, 20), Date(2024, 1, 21),
                           Date(2024, 1, 22), Date(2024, 1, 23)],
                "B" => fill(NaN, 7), "A" => [100, 101, Inf, 102, 103, -Inf, 104.0])
    ch = q(() -> series_check(ck; columns = ["B", "A"]))
    iss = ch["issues"]
    @test collect(iss["type"]) == ["Kalenderlücke (Tage)", "Wert nicht endlich", "Wert nicht endlich"]
    @test isequal(collect(iss["value"]), [NaN, Inf, -Inf])
    @test isequal(collect(iss["info"]), [17, NaN, NaN])
    st = collect(ch["summary"]["start"])
    @test ismissing(st[1]) && st[2] == Date(2024, 1, 1)
    @test collect(ch["summary"]["nonpositive"]) == [0, 0]
    ye(n) = [Date(2000 + i, 12, 31) for i in 0:n-1]
    ds = Dict("a" => RFrame("date" => ye(5), "x" => 100 .* 1.1 .^ (0:4)),
              "b" => RFrame("date" => ye(3), "x" => 100 .* 0.9 .^ (0:2)))
    p1 = q(() -> bootstrap_pooled(ds, "x"; n = 50, years = 10, target = 5, seed = 3))
    p2 = q(() -> bootstrap_pooled(ds, "x"; n = 50, years = 10, target = 5, seed = 3, country_weights = [1, 3]))
    d2 = log(1.05) - (log(1.1) + 3 * log(0.9)) / 4
    @test isapprox(sort(unique(round.(vec(collect(p1["returns"])); digits = 12))),
                   sort([1.05 * sqrt(1.1 / 0.9), 1.05 * sqrt(0.9 / 1.1)]); rtol = 1e-12)
    @test isapprox(sort(unique(round.(vec(collect(p2["returns"])); digits = 12))), sort([1.1 * exp(d2), 0.9 * exp(d2)]);
                   rtol = 1e-12)
    e = RFrame("date" => Date(2024, 1, 1) .+ Day.(0:9), "A" => 100.0 .+ (0:9), "k" => [1.0, 1, 1, 0, 0, 0, 1, 1, 1, 0])
    s = q(() -> regime_subset(e, "k == 1"))
    rd = q(() -> SimLev.Dependence._dep_returns(s, ["A"], nothing, "day"))
    @test isapprox(collect(rd["A"]), log.([101 / 100, 102 / 101, 107 / 106, 108 / 107]); rtol = 1e-12)
    ex = q(() -> SimLev.Bootstrap._extract_returns(s, bootstrap_config(Dict("a" => "A"); input = "prices")))
    @test isapprox(vec(collect(ex["ret"])), [101 / 100, 102 / 101, 107 / 106, 108 / 107]; rtol = 1e-15)
    m = RFrame("date" => [Date(2020, 1, 31), Date(2020, 2, 29), Date(2020, 3, 31), Date(2020, 4, 30), Date(2020, 5, 31),
                          Date(2020, 6, 30)], "A" => [100, 110, 120, 130, 140, 154.0], "k" => [1.0, 1, 0, 0, 1, 1])
    pr = q(() -> portfolio_returns(regime_subset(m, "k == 1"), Dict("x" => Dict("A" => 1)); frequency = "month"))
    @test isapprox(vec(collect(pr isa RFrame ? pr["x"] : pr)), [1.1, 1.1]; rtol = 1e-15)
    # Taktik: Kalendertabelle ohne filled, Rohtabelle mit NaN am Wochenende, Handelstagstabelle
    kal = collect(Date(2024, 1, 1):Day(1):Date(2024, 3, 31))
    we = [dayofweek(x) >= 6 for x in kal]
    px = 100 .* 1.001 .^ cumsum(.!we)
    kt = RFrame("date" => kal, "A" => px, "G" => fill(100.0, length(kal)))
    roh = RFrame("date" => kal, "A" => ifelse.(we, NaN, px), "G" => ifelse.(we, NaN, 100.0))
    ht = RFrame("date" => kal[.!we], "A" => px[.!we], "G" => fill(100.0, count(.!we)))
    regel(x) = tactical_rules(x, [(when = collect(x["date"]) .>= Date(2024, 1, 5), weights = (A = 1,))], (G = 1,))
    ts(x) = with_logger(NullLogger()) do
        q(() -> tactical_simulation(x, regel(x); lag = 2))
    end
    r_k = ts(kt); r_r = ts(roh); r_h = ts(ht)
    @test collect(r_k["tactical"]["events"])[1] == Date(2024, 1, 9)
    @test collect(r_r["worth"])[end] == collect(r_k["worth"])[end] == collect(r_h["worth"])[end]
    rot = q(() -> tactical_rotation(kt, ["A"]; safe = "G", lookbacks = 1))
    @test Date(2024, 3, 29) in collect(rot["date"])[SimLev.attrs(rot)["decision_rows"]]
    e1 = RFrame("date" => Date(2024, 1, 2) .+ Day.(0:2), "A" => [NaN, 5, NaN], "B" => [6, 4, 6.0])
    w1 = q(() -> tactical_rules(e1, [(when = "B > mean(A)", weights = (B = 1,))], (A = 1,)))
    @test collect(SimLev.attrs(w1)["regime"]) == [1, 0, 1]
    x = 100 .* exp.(cumsum(repeat([0.01, -0.01], 15))); x[10] = NaN
    sv = @test_logs (:warn, r"2 Renditen fehlen") match_mode = :any q(() -> signal_volatility(x; n = 5,
                                                                                               threshold = 1000))
    @test findall(.!collect(sv["buy"]) .& .!collect(sv["sell"])) == [1:5; 10:15]
    k2 = q(() -> series_align(A = RFrame("date" => kal[.!we], "A" => px[.!we]); calendar = "day", fill = "locf"))
    k2["kauf"] = collect(k2["date"]) .== Date(2024, 1, 6); k2["verk"] = falses(SimLev.nrow(k2))
    k3 = deepcopy(k2); k3["kauf"] = collect(k3["date"]) .== Date(2024, 1, 8)
    stg = create_strategy(A = asset_config("etf"; trading = "signal", signal_buy = "kauf", signal_sell = "verk"))
    s_ohne = q(() -> simulation(k2, stg))
    s_ev = q(() -> simulation(series_roles(k2; roles = Dict("kauf" => "ereignis")), stg))
    s_mo = q(() -> simulation(k3, stg))
    @test collect(s_ohne["buys"])[1] == 0
    @test s_ev["worth"] == s_mo["worth"]
    wv = regel(RFrame("date" => kal[kal .>= Date(2024, 1, 10)], "A" => px[kal .>= Date(2024, 1, 10)],
                      "G" => fill(100.0, count(kal .>= Date(2024, 1, 10)))))
    @test_logs((:warn, r"Zeilen von data liegen vor dem ersten Datum der Gewichte"), match_mode = :any,
               q(() -> tactical_simulation(kt, wv)))
end
