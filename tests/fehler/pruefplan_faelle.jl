# Fälle für Einheiten, die am Stand ohne eigenen Test blieben (Prüfplan, Klasse ungeprüft); je Fall ein Sollwert, der
# unabhängig von SimLev belegt ist (geschlossene Form, Kalenderrechnung oder Gegenrechnung), wie
# tests/fehler/test-pruefplan-faelle.R und test_pruefplan_faelle.py.
@testset "fehler: Prüfplan-Fälle" begin
    SLf = SimLev.SLib
    @testset "Betafunktion mit kleinem Formparameter: geschlossene Form" begin
        # I_x(a, 1) = x^a und I_x(1, b) = 1 - (1 - x)^b; Sollwerte mit decimal auf 60 Stellen
        for (x, a, s) in ((0.1, 1e-4, 0.00023023200184341366), (0.3, 1e-8, 1.2039727970781835e-08),
                          (0.5, 5e-4, 0.0003465135405906454), (0.25, 1e-3, 0.001385333898971076))
            @test abs(SLf.pbeta(x, a, 1.0; lower_tail = false) / s - 1) < 1e-12
        end
        for (x, b, s) in ((0.5, 1e-4, 6.931231584642809e-05), (0.7, 1e-8, 1.2039727970781833e-08),
                          (0.9, 5e-4, 0.0011506300634948506))
            @test abs(SLf.pbeta(x, 1.0, b) / s - 1) < 1e-12
        end
    end

    @testset "Parameterbereich: Raster 10, 20, 30, 40" begin
        n = 300
        d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1), "A" => 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* sin.(1.3 .* (1:n))))
        st = create_strategy(A = asset_config("etf", "signal"; signal_buy = "buy", signal_sell = "sell"))
        bld = p -> Dict("strategy" => st, "signal" => df -> signal_sma(df["A"]; n = Int(p["n"])))
        ps = redirect_stderr(() -> param_search(d, bld, param_space(n = param_range(10, 40; n = 4)); cores = 1), devnull)
        @test Float64.(collect(ps["results"]["n"])) == [10.0, 20.0, 30.0, 40.0]
    end
    @testset "Regime-Bootstrap mit Fenster in Kalendertagen wie Zeilen" begin
        n = 400
        t = 1:n
        d = RFrame("date" => Date(2019, 1, 1) .+ Day.(0:n-1),
                   "A" => 100 .* cumprod(1 .+ 2e-4 .+ 0.01 .* sin.(0.7 .* t) .* (1 .+ (t .> 200))))
        cfg = bootstrap_config(Dict("a" => "A"); input = "prices")
        lauf(u) = redirect_stderr(() -> bootstrap(d, cfg; method = "regime", n = 3, path_length = 100,
                                                  params = SimLev.RList("vol_window" => 20, "vol_unit" => u), seed = 3,
                                                  cores = 1, progress = false), devnull)
        a = lauf("days"); b = lauf("rows")
        spalte(P) = P isa RFrame ? Float64.(P["a"]) : Float64.(P.data[:, 1])
        @test all(reinterpret(UInt64, spalte(x)) == reinterpret(UInt64, spalte(y)) for (x, y) in zip(a["paths"], b["paths"]))
    end
    @testset "Bedingungen mit Datum: %a %A %b %j %y %OS und Datumsdifferenz" begin
        # Zeichenketten aus Dates.format (englische Namen) und dayofyear; Sollwert: Zeilenzahl aus der Kalenderrechnung
        n = 366
        dt = Date(2020, 1, 1) .+ Day.(0:n-1)
        s1 = [Dates.format(x, "e dd u yy") for x in dt]
        s2 = [Dates.format(x, "E ") * lpad(string(dayofyear(x)), 3, '0') * " " * string(year(x)) for x in dt]
        s3 = [Dates.format(x, "yyyy-mm-dd") * " 12:30:07.25" for x in dt]
        d = RFrame("date" => collect(dt), "x" => collect(1:n), "s1" => s1, "s2" => s2, "s3" => s3)
        @test SimLev.nrow(regime_subset(d, "as.Date(s1, format = \"%a %d %b %y\") == date")) == n
        @test SimLev.nrow(regime_subset(d, "as.Date(s2, format = \"%A %j %Y\") == date")) == n
        @test SimLev.nrow(regime_subset(d, "as.Date(s3, format = \"%Y-%m-%d %H:%M:%OS\") == date")) == n
        @test SimLev.nrow(regime_subset(d, "date - as.Date(\"2020-01-01\") >= 59")) == n - 59
    end
    @testset "isna_strict: fehlend genau bei NaN" begin
        @test isna_strict([1.0, NaN, -Inf, 0.0]) == [false, true, false, false]
        @test isna_strict(NaN) && !isna_strict(1.0)
    end

    @testset "Druck von Parameterbereich und Konfiguration: Text nach der Bauregel" begin
        @test sprint(print, param_range(10, 40; n = 4)) == "SimLev-Parameterbereich: Bereich [10, 40], Raster 4 Punkte"
        # summary druckt wie die Textanzeige (text/plain) und gibt die Konfiguration zurück; Kopfzeile nach Bauregel
        a = asset_config("etf", "bnh")
        s = sprint(io -> @test(summary(a; io = io) === a))
        @test s == sprint(show, MIME("text/plain"), a) && startswith(s, "Asset-Konfiguration\n")
    end

    @testset "RFrame und RList: Abmessungen, Schlüssel, Kopie, Text" begin
        # Sollwerte aus der Bauvorschrift (3 Zeilen, 2 Spalten, Namen a, b; show nach julia/src/r/types.jl)
        df = RFrame((a = [1.0, 2.0, 3.0], b = ["x", "y", "z"]))
        @test size(df) == (3, 2) && size(df, 1) == 3 && size(df, 2) == 2
        @test SimLev.nrow(df) == 3 && SimLev.ncol(df) == 2
        @test haskey(df, :a) && !haskey(df, :c) && propertynames(df) == (:a, :b)
        @test [k for (k, _) in pairs(df)] == ["a", "b"]
        c = copy(df); c["a"][1] = 9.0
        @test df["a"][1] == 1.0 && c["a"][1] == 9.0
        @test sprint(show, df) == "RFrame(3 × 2: a, b)"
        l = SimLev.RList(Dict("u" => 1); class = ["K"])
        @test haskey(l, :u) && get(l, :v, 0) == 0 && propertynames(l) == (:u,) && sprint(show, l) == "RList(u)"
        @test SimLev.inherits(l, "K") && SimLev.inherits(l, ["X", "K"]) && !SimLev.inherits(l, "X")
        @test SimLev.nrow(SimLev.as_rframe(["p" => [1, 2], "q" => [3, 4]])) == 2
        @test SimLev.named(:a => 1, :b => 2).names == ["a", "b"]
        @test SimLev.attrs(l) isa AbstractDict
        @test_throws Exception SimLev.attrs(1)
        @test_throws Exception SimLev.nrow(1)
    end
end
