# Meldungen, Sprachgleichheit und R-Nachbildung in Julia (Gegenstück zu tests/methodik/test-meldungen-sprachen.R;
# Sollwerte und Herleitungen dort): unsortierte Tabellen mit Hinweis sortiert (Ergebnis je Zeile in der Folge der
# Eingabe), series_check bei 0 Zeilen, Datumstexte nach einer Regel, Abbruch und Warnung bei unmöglichen bzw.
# wirkungslosen Angaben, häufige Argumente nach Stellung, var(use) in Regeltexten, MWRR ohne Zahlungen.
@testset "fehler: Meldungen und Sprachgleichheit" begin
    using Random
    function mit(f)
        p = Pipe(); tl = Test.TestLogger()
        r = redirect_stderr(p) do
            with_logger(tl) do
                f()
            end
        end
        close(p.in)
        return r, read(p, String), join([string(l.message) for l in tl.logs], " ")
    end
    fehler(f) = try
        f(); ""
    catch e
        sprint(showerror, e)
    end
    rng = MersenneTwister(11); n = 300
    tg = Date(2020, 1, 1) .+ Day.(0:n-1)
    A = 100 .* cumprod(1 .+ 0.01 .* randn(rng, n)); B = 100 .* cumprod(1 .+ 0.005 .* randn(rng, n))
    d = RFrame("date" => tg, "A" => A, "B" => B)
    o = vcat(2, 1, n, 3:n-1)
    u = rows(d, o)

    # unsortiert: Hinweis, Rechnung wie sortiert, Ergebnis je Zeile in der Folge der Eingabe
    s1, _, _ = mit(() -> signal_sma(d; column = "A", n = 20, lag = 1))
    s2, m, _ = mit(() -> signal_sma(u; column = "A", n = 20, lag = 1))
    @test occursin("nicht nach 'date' sortiert", m)
    @test s2["buy"] == s1["buy"][o] && s2["sell"] == s1["sell"][o]
    i1, _, _ = mit(() -> indicator_ma(d; n = 20, columns = "A"))
    i2, _, _ = mit(() -> indicator_ma(u; n = 20, columns = "A"))
    @test isequal(i2["A"], i1["A"][o]) && i2["date"] == u["date"]
    m1, _, _ = mit(() -> SimLev.momentum_score(d, ["A", "B"]; lookbacks = 1))
    m2, _, _ = mit(() -> SimLev.momentum_score(u, ["A", "B"]; lookbacks = 1))
    @test isequal(Matrix(m2), Matrix(m1)[o, :])
    l1, _, _ = mit(() -> SimLev.series_leverage(d, "A"; leverage = 2))
    l2, _, _ = mit(() -> SimLev.series_leverage(u, "A"; leverage = 2))
    @test isequal(collect(l2), collect(l1)[o])
    b1, _, _ = mit(() -> SimLev.index_bond(RFrame("date" => tg, "y" => fill(3.0, n)), "y"))
    b2, _, _ = mit(() -> SimLev.index_bond(rows(RFrame("date" => tg, "y" => fill(3.0, n)), o), "y"))
    @test collect(b2) == collect(b1)[o] && b2.attrs["duration"] == b1.attrs["duration"][o]
    v = rows(u, 1:n); v["date"] = Union{Missing,Date}[i == 5 ? missing : x for (i, x) in enumerate(u["date"])]
    @test occursin("darf kein NA", fehler(() -> mit(() -> signal_sma(v; column = "A", n = 20, lag = 1))))

    # series_check: 0 Zeilen
    r0 = SimLev.series_check(rows(d, Int[]))
    @test r0["issues"]["type"] == ["keine Daten (0 Zeilen)"]

    # Datumstexte nach einer Regel; Sparplan ab Datum
    gp(st) = SimLev.tactical_glidepath(d, (A = 1, B = 0), (A = 0, B = 1); start = st)
    @test occursin("start muss ein einzelnes Datum", fehler(() -> gp("2020-01-011")))
    @test occursin("start muss ein einzelnes Datum", fehler(() -> gp("05-01-2020")))
    @test isequal(gp("2020/01/05")["A"], gp(Date(2020, 1, 5))["A"])
    lst = RList("A" => RList("share" => 0.5, "asset_class" => "etf", "trading" => "bnh"),
                "B" => RList("share" => 0.5, "asset_class" => "etf", "trading" => "bnh", "start" => "2020-02-011"))
    @test occursin("start muss ein einzelnes Datum", fehler(() -> simulation(d, lst)))

    # Datenreihen mit Tagen vor dem 01.01.0001 wie Einzeldaten (seit 1.7.0)
    m1(w, z) = "$w: Zeile $z muss ein einzelnes Datum sein (Date oder \"JJJJ-MM-TT\")."
    dv = RFrame("date" => Date(1, 1, 1) .+ Day.([1, -1, 2, 3]), "A" => [1.0, 2.0, 3.0, 4.0])
    st1 = create_strategy(A = asset_config("etf"; share = 1))
    @test fehler(() -> mit(() -> simulation(dv, st1))) == m1("simulation: date", 2)
    @test fehler(() -> SimLev.series_check(dv)) == m1("series_check: date", 2)
    @test fehler(() -> mit(() -> simulation(RFrame("date" => ["0001-01-02", "0000-12-31"], "A" => [1.0, 2.0]), st1))) ==
          m1("simulation: date", 2)
    @test SimLev.DataPrep._to_date(Date(1, 1, 1), "x") == [Date(1, 1, 1)]
    @test fehler(() -> SimLev.DataPrep._to_date("0000-06-01", "x"; strict = false)) == m1("x", 1)

    # Abbruch und Warnung
    @test occursin("kleiner als 200", fehler(() -> asset_config(; spread = 200)))
    @test mit(() -> asset_config(; spread = 20))[3] == ""
    @test occursin("über 20", mit(() -> asset_config(; spread = 20.5))[3])
    @test occursin("keine Wirkung", mit(() -> asset_config(; signal_buy = "kauf"))[3])
    @test occursin("keine Wirkung", mit(() -> asset_config("etf"; deliverable = true))[3])
    tm = Date(2000, 1, 28) .+ Month.(0:120)
    dm = RFrame("date" => tm, "value" => 100 .* 1.005 .^ (0:120))
    @test size(SimLev.withdrawal_cohorts(dm; years = 10, wrap = true)["returns"]) == (10, 120)
    @test occursin("132 Monate", fehler(() -> SimLev.withdrawal_cohorts(dm; years = 11, wrap = true)))
    rw, _, ww = mit(() -> SimLev.withdrawal_simulation(fill(1.004, 24, 3); years = 3, frequency = "month", inflation = 2))
    @test occursin("36 Perioden", ww) && rw["years"] == 2
    res, _, _ = mit(() -> simulation(d, create_strategy(A = asset_config())))
    r2, _, _ = mit(() -> simulation(RFrame("date" => tg .+ Day(1), "A" => A), create_strategy(A = asset_config())))
    @test occursin("anderes Datum am Tag 1: 2020-01-02 statt 2020-01-01", fehler(() -> plot_dashboard(res; compare = r2)))

    # Argumente nach Stellung
    s = create_strategy(A = asset_config("etf", "bnh", 1.0))
    a5, _, _ = mit(() -> simulation(d, s, 5000)); k5, _, _ = mit(() -> simulation(d, s; start_value = 5000))
    @test a5["worth"] == k5["worth"]

    # var(x, use = ...) in Regeltexten wie R
    x = [1.0, NaN, 3.0]; z = [NaN, NaN]
    w(e) = SimLev.tactical_rules(d, [(when = "A > 0 & " * e, weights = (A = 1,))], (B = 1,); env = Dict("x" => x, "z" => z))["A"][1]
    @test w("is.na(var(x, use = \"everything\"))") == 1
    @test occursin("missing observations in cov/cor", fehler(() -> w("var(x, use = \"all.obs\") == 2")))
    for us in ("complete.obs", "na.or.complete", "pairwise.complete.obs", "c", "n", "p")
        @test w("var(x, use = \"$us\") == 2") == 1
    end
    @test occursin("no complete element pairs", fehler(() -> w("var(z, use = \"complete.obs\") > 0")))
    @test w("is.na(var(z, use = \"na.or.complete\")) & is.na(var(z, use = \"pairwise.complete.obs\"))") == 1
    @test occursin("invalid 'use' argument", fehler(() -> w("var(x, use = \"zz\") > 0")))
    @test w("var(x, na.rm = TRUE) == 2") == 1
end

# Obergrenzen der Rechenarten (Gegenstück: tests/fehler/test_schutz.py): Zahl der Tests der p-Wert-Korrektur höchstens
# 1e8 (Laufzeit der harmonischen Summe), Markenzahl und Mindestzahl der Achsenteilung höchstens 2^31 - 1; an der Grenze
# rechnet der Kern
@testset "fehler: Obergrenzen der Rechenarten" begin
    PA = SimLev.Overfitting._of_p_adjust
    p = [0.01, 0.02]
    @test PA(p, "bonferroni", 1e8) == [1.0, 1.0]
    @test_throws "interner Fehler: rv_op_19: par[0] = 100000001 außerhalb (-Inf, 1e8]" PA(p, "BY", 1e8 + 1)
    @test_throws "interner Fehler: rv_op_19: par[0] = " PA(p, "BY", NaN)
    @test length(SimLev.r_pretty(0.0, 1.0, 5; min_n = 1)) == 6
    @test_throws "interner Fehler: rv_svix: par[3] = 2147483648 außerhalb (-Inf, 2^31 - 1]" SimLev.r_pretty(0.0, 1.0, 2^31)
    @test_throws "interner Fehler: rv_svix: par[4] = 2147483648 außerhalb (-Inf, 2^31 - 1]" SimLev.r_pretty(0.0, 1.0, 5; min_n = 2^31)
end
