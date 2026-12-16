# Dashboard und Druckausgaben in Julia (Gegenstück zu tests/methodik/test-ausgabe-dashboard.R; Sollwerte und
# Herleitungen dort): Fenster der rollierenden Renditen, Linien je Vorzeichen, Endwert fehlend bzw. unendlich, Linien mit
# Lücken über mehr als 1600 Punkte, Ausschnitt der Zielplanung, Linie nach Richtung, Schwelle der Gewichtssumme, Druck
# von Strategie, Wrapper, Steuerteil und Tarif, Zahltexte unter deutscher Spracheinstellung, Hinweisschalter je Task,
# Überlauf der Achsenteilung (Fehler des Kerns, wie Python).
@testset "fehler: Dashboard und Druckausgaben" begin
    still(f) = with_logger(Test.TestLogger()) do
        redirect_stderr(devnull) do
            f()
        end
    end
    txt(x) = sprint(show, MIME"text/plain"(), x)
    tage(n, s = Date(2020, 1, 1)) = s .+ Day.(0:n-1)

    # Fenster in Jahren: Wert 100 * 1.1^(t / 365.25), Rendite über D Tage annualisiert genau 10 %
    n = 1200; t = Float64.(0:n-1); v = 100 .* 1.1 .^ (t ./ 365.25)
    r = v[2:end] ./ v[1:end-1] .- 1
    function rollierend(x, n, w, nout)
        xv = collect(Float64, x); o = Vector{Float64}(undef, nout)
        SimLev.CAbi.check(SimLev.SLib.simlev_c_dsh_rolling(xv, length(xv), Float64(n), Float64(w), o, length(o)))
        return o
    end
    for (w, D) in ((1, 365), (0.5, 183), (2, 730))
        o = rollierend([r; t], n, w, n + 5)
        @test o[1:3] == [D, D + 1, n - D]
        @test all(isapprox.(o[6:5+n-D], 10; rtol = 1e-10))
    end
    @test rollierend([r; t], n, 0.3, n + 5)[4:5] == [110, 0]
    @test rollierend([r[1:99]; t[1:100]], 100, 1, 105)[3] == 0
    d = RFrame("date" => tage(n), "A" => v)
    res = still(() -> simulation(d, create_strategy("A" => asset_config(; share = 1.0))))
    rr = SimLev._rolling_returns(res)
    @test rr.window == 365 && rr.idx[1] == 366 && length(rr.values) == n - 365
    @test rr.title == "Rollierende 1-Jahres-Renditen (annualisiert)"
    @test SimLev._rolling_returns(res, 0.5).title == "Rollierende 6-Monats-Renditen (annualisiert)"

    # Linien je Vorzeichen: x = 0, 1, 2 mit 2, -2, 1 -> Nulldurchgänge 0.5 und 5/3
    lx, pos, neg = SimLev._sign_lines([0, 1, 2], [2, -2, 1])
    @test isapprox(lx, [0, 0.5, 1, 5 / 3, 2]; atol = 1e-15)
    @test isnan.(pos) == [false, false, true, false, false] && isnan.(neg) == [true, false, false, false, true]
    @test pos[[1, 2, 4, 5]] == [2, 0, 0, 1] && neg[2:4] == [0, -2, 0]

    # Endwert fehlend bzw. unendlich: "NA", "Inf Mio."; das Dashboard zeichnet
    @test SimLev._format_amount([NaN, Inf, -Inf]; signif3 = true) == ["NA", "Inf Mio.", "-Inf Mio."]
    w = copy(res["worth"]); w[end] = NaN; res2 = deepcopy(res); res2["worth"] = w
    @test length(string(still(() -> plot_dashboard(res2)).svg)) > 100

    # Lücken über mehr als 1600 Punkte: genau ein NaN-Punkt zwischen den Abschnitten (x der Lücke davor)
    xs = Float64.(0:3999); ys = sin.(xs ./ 50); ys[2001:2010] .= NaN
    ox, oy = SimLev._decimate(xs, ys)
    k = findall(isnan, oy)
    @test length(k) == 1 && ox[k[1]] == 2009 && ox[k[1]-1] < 2000 && ox[k[1]+1] >= 2010

    # Zielplanung: Ausschnitt mit Startwert, Ziel 0 am Startwert
    g = [1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, 50000, 1e5, 1e6]
    @test g[SimLev.Planning._goal_keep(g, 1000.0, 10000.0)] == [50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]
    @test g[SimLev.Planning._goal_keep(g, 0.0, 100.0)] == [5, 10, 20, 50, 100, 200]

    # Linie nach Richtung der Kennzahl
    @test SimLev.Sensitivity._sens_best_line([0.1, 0.3, 0.2], "cagr") == (2, 0)
    @test SimLev.Sensitivity._sens_best_line([0.1, 0.05, 0.2], "max_drawdown") == (2, 1)
    @test SimLev.Sensitivity._sens_best_line([0.1, 0.05, 0.2], "skewness") == (0, 0)

    # Gewichtssumme: Hinweis genau oberhalb 1e-6 mit der Summe; Anteile mit einer Nachkommastelle; Teilfreistellung
    # nach dem Steuerregime; Wrapper-Zeile ohne Exponentenschreibweise
    st1 = create_strategy("A" => asset_config(; share = 0.500002), "B" => asset_config(; share = 0.5))
    st2 = create_strategy("A" => asset_config(; share = 0.5000005), "B" => asset_config(; share = 0.5))
    @test occursin("Anteile summieren sich auf 1.000002", sprint(io -> summary(st1; io = io)))
    @test !occursin("Hinweis", sprint(io -> summary(st2; io = io)))
    @test occursin("Anteil: 12.5%", txt(create_strategy("A" => asset_config(; share = 0.125), "B" => asset_config(; share = 0.875))))
    @test !occursin("Teilfrei", txt(asset_config("etf"; tax_regime = "capital_gains")))
    @test occursin("Teilfrei", txt(asset_config("etc"; tax_regime = "investment_fund")))
    inner = create_strategy("A" => asset_config(; share = 0.999995), "B" => asset_config(; share = 0.000005))
    wa = asset_config(; share = 1.0, wrapper = wrapper_config(inner; costs = funds_costs(0.0005, 0.0001)))
    @test occursin("B 0.0005 %", txt(wa)) && occursin("Fondskosten 0.0005 %", txt(wa))

    # Steuerteil sobald mit tax_profile() gerechnet (0 EUR)
    dk = RFrame("date" => tage(400), "A" => fill(100.0, 400))
    sk = create_strategy("A" => asset_config(; share = 1.0))
    r1 = still(() -> simulation(dk, sk; tax = tax_profile(; base_rate = 0)))
    r0 = still(() -> simulation(dk, sk))
    @test occursin("Gezahlte Steuern: 0.00 EUR", txt(r1)) && !occursin("Steuern", txt(r0))
    s1 = summary(r1)
    @test occursin("Gezahlte Steuern 0.00 EUR", txt(s1)) && s1["tax_profile"] === true

    # Tarif: Koeffizienten mit allen Stellen, Geltung nur mit ASCII-Leerraum
    tf = tempname() * ".csv"
    write(tf, join(["# Geltung: X", "art,ab,bezug,teiler,a,b,c", "zone,0,0,1,0,0,0", "zone,7665,7664,10000,883.745,1500,0",
                    "zone,12740,12739,10000,228.74,2397,989.0625", "zone,52152,0,1,0,0.42,-7914", "soli,972,,,5.5,20,"], "\n") * "\n")
    tt = tax_tariff(tf); rm(tf)
    @test tt["geltung"] === missing || tt["geltung"] === nothing
    @test occursin("(883,745 · y + 1 500) · y", txt(tt)) && occursin("(228,74 · z + 2 397) · z + 989,0625", txt(tt))

    # Hinweisschalter je Task: in einem Block aus, ein neuer Task sieht den Standard
    @test SimLev.Optimize._lw_hint() === true
    task_local_storage(:simlev_lw_hint, false) do
        @test SimLev.Optimize._lw_hint() === false
        @test fetch(Threads.@spawn SimLev.Optimize._lw_hint()) === true
    end
    @test SimLev.Optimize._lw_hint() === true

    # Zahltexte unter deutscher Spracheinstellung (LC_NUMERIC de_DE.UTF-8 im Prozess): Punkt wie unter C.
    # Ohne SIMLEV_LOCPATH (glibc-Ordner mit übersetzter Locale de_DE.UTF-8) bzw. wenn setlocale scheitert:
    # als übersprungen gezählt (wie pytest.skip in Python), nicht stillschweigend weggelassen
    pfad = get(ENV, "SIMLEV_LOCPATH", "")
    if !(Sys.islinux() && !isempty(pfad))
        @test_skip SimLev.r_sprintf("%.2f", 7.5) == "7.50"
    else
        alt_lp = get(ENV, "LOCPATH", nothing); ENV["LOCPATH"] = pfad
        alt = unsafe_string(ccall(:setlocale, Cstring, (Cint, Ptr{Cchar}), 1, C_NULL))
        ok = ccall(:setlocale, Cstring, (Cint, Cstring), 1, "de_DE.UTF-8") != C_NULL
        try
            if ok
                @test SimLev.r_sprintf("%.2f", 7.5) == "7.50"
            else
                @test_skip SimLev.r_sprintf("%.2f", 7.5) == "7.50"
            end
        finally
            ccall(:setlocale, Cstring, (Cint, Cstring), 1, alt)
            alt_lp === nothing ? delete!(ENV, "LOCPATH") : (ENV["LOCPATH"] = alt_lp)
        end
    end

    # Achsenteilung r_pretty (Kern): gültige Teilung unverändert; ist die Spannweite nicht darstellbar, bricht der Kern
    # mit dem Text m.r_pretty ab (derselbe Text wie in Python)
    @test SimLev.r_pretty(0.0, 1.0) == [0.0, 0.2, 0.4, 0.6000000000000001, 0.8, 1.0]
    for (lo, hi) in ((-1e308, 1e308), (-floatmax(Float64), floatmax(Float64)))
        e = try
            SimLev.r_pretty(lo, hi); nothing
        catch err
            err
        end
        @test e isa ErrorException && e.msg == SimLev.chk_msg("m.r_pretty", "r_pretty")
    end
end
