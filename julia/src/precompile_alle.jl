# Arbeitslast für alle Exporte (seit 1.6.6: so viel wie möglich vorkompilieren), eingebunden
# aus precompile.jl und aufgerufen am Ende von _precompile_ext (Abschalter SIMLEV_SKIP_PRECOMPILE_EXT gilt mit).
#
# Bis 1.6.5 deckte die Arbeitslast die Hauptfunktion je Modul ab; die übrigen Exporte (Indikatoren, Signale,
# Datenaufbereitung, Anleihen, Bausteine, Ansichten, Entnahmeregeln …) übersetzten beim ersten Aufruf alles neu
# (gemessen: bis über 1 s je Funktion). Hier läuft jede exportierte Funktion mit den üblichen Eingangsformen
# (RFrame mit date, Vektor Float64 und Int, Matrix bzw. NamedMat, RList), jeder Auswahl, deren Weg eigenen Code
# übersetzt (Methoden der Indikatoren, Filter, Bootstrap-Verfahren, Entnahmeregeln, Optimierer …), und mit der Ausgabe,
# wie sie beim Anwender entsteht: `display` im Skript und `print`/`println` drucken über
# `sprint(…; context = io)`, also mit `IOContext{IOBuffer}` – eine andere Spezialisierung der Druckfunktionen als
# `show(::IOBuffer, …)`, das die Arbeitslast bis 1.6.5 allein nutzte.
#
# Regeln wie in precompile.jl: Daten aus eigenen Strömen (`SLib.main_stream(2)` bis `(4)`), fester `seed` für jede
# zufällige Funktion (der globale Zufallszustand bleibt unberührt, auch in `_precompile_check()` im laufenden Prozess),
# jeder Schritt in `step` (try; Fehler meldet `_precompile_check()`), Dateien nur im eigenen temporären Ordner (gelöscht).

"Aufruf, der scheitern darf (Fehlerweg wird mit übersetzt)."
_pc_try(f) = try
    f()
catch
    nothing
end

"Ausgabe wie beim Anwender: REPL-Druck (`show` text/plain), `display` im Skript und `print`/`println` (IOContext)."
function _pc_zeig(io::IO, x)
    show(io, MIME"text/plain"(), x)
    print(io, sprint(show, MIME"text/plain"(), x; context = io))   # display() im Skript (_display_text)
    print(io, x)                                                    # print/println/string (RList, RFrame: über sprint)
    show(io, x)
    return x
end

"Indikatoren: jede Funktion, jede umgesetzte Methode, Vektor (Float64, Int) und Tabelle, Handelstage und Hinweise."
function _pc_indikatoren(step, zeig, x::Vector{Float64}, y::Vector{Float64}, z::Vector{Float64}, dw::Vector{Date})
    sp_all = Indicators.IND_SPEC
    xi = round.(Int, x)
    tab = RFrame("date" => dw, "x" => x, "y" => y, "z" => z)
    mask = [i % 7 != 3 for i in eachindex(x)]
    # Pflichtargumente je Methode (kleinste zulässige ganze Zahl ab 5, Mitte des Bereichs, erster Wert der Auswahl)
    function kw(fn, sp, j, tabelle)
        out = Pair{Symbol,Any}[]
        for a in sp.argnamen
            A = sp.args[a]
            (A.gilt[j] && A.pflicht[j]) || continue
            v = if A.typ == "ganz"
                max(A.lo[j] === nothing ? 1 : Int(ceil(A.lo[j])), 5)
            elseif A.typ == "zahl"
                lo = A.lo[j] === nothing ? 0.0 : A.lo[j]; hi = A.hi[j] === nothing ? Inf : A.hi[j]
                isfinite(hi) ? (lo + hi) / 2 : lo + 1.0
            elseif A.typ == "wahr"
                true
            elseif A.typ == "auswahl"
                A.werte[1]
            else
                tabelle ? "y" : y
            end
            push!(out, Symbol(a) => v)
        end
        # Vektor: Perioden je Jahr angeben, wo die Methode sie braucht (Tabelle: aus den Daten)
        (!tabelle && haskey(sp.args, "ppy") && sp.args["ppy"].gilt[j]) && push!(out, :ppy => 252)
        return out
    end
    for fn in sort!(collect(keys(sp_all)))
        sp = sp_all[fn]
        f = getfield(SimLev, Symbol(fn))
        step("ind_" * fn) do
            multi = sp.eingabe == "multi"
            cols = multi ? ["x", "z"] : ["x"]
            for (j, m) in enumerate(sp.methoden)
                sp.umgesetzt[j] || continue
                sel = sp.auswahl === nothing ? Pair{Symbol,Any}[] : Pair{Symbol,Any}[Symbol(sp.auswahl) => m]
                a = vcat(sel, kw(fn, sp, j, false))
                at = vcat(sel, kw(fn, sp, j, true))
                multi || zeig(f(x; a...))
                zeig(f(tab; columns = cols, at...))
                # Auswahl-Argumente: jeder Wert (eigene Wege im Kern; in Julia nur Prüfung und Ausgabe)
                for nm in sp.argnamen
                    A = sp.args[nm]
                    (A.typ == "auswahl" && A.gilt[j]) || continue
                    for w in A.werte
                        multi || _pc_try(() -> f(x; a..., Symbol(nm) => w))   # manche Werte nur mit Tabelle
                    end
                end
            end
            # Standardmethode bzw. erste Methode in den übrigen Formen
            j1 = sp.auswahl_std === nothing ? 1 : findfirst(==(sp.auswahl_std), sp.methoden)
            sel = (sp.auswahl === nothing || sp.auswahl_std !== nothing) ? Pair{Symbol,Any}[] :
                  Pair{Symbol,Any}[Symbol(sp.auswahl) => sp.methoden[j1]]
            a = vcat(sel, kw(fn, sp, j1, false)); at = vcat(sel, kw(fn, sp, j1, true))
            if !multi
                zeig(f(xi; a...))                                    # ganze Kurse
                f(x; trading = mask, a...)                           # eigene Handelstage
                haskey(sp.args, "n") && sp.args["n"].gilt[j1] && _pc_try(() -> f(x; n = 20, a...))
                _pc_try(() -> f(x[1:3]; a...))                       # zu kurz: Hinweis "nur NA" (bzw. Fehler)
                f(; data = tab, columns = "x", at...)
            end
            for td in ("auto", "all")
                zeig(f(tab; columns = multi ? cols : ["x", "y"], trading_days = td, at...))
            end
        end
    end
    step("ind_roc_accel") do                                         # seit 1.7.1: Beschleunigung (experimentell)
        try
            zeig(indicator_roc(x; n = 5, accel = 5, smooth = 3))
            zeig(indicator_roc(tab; columns = ["x"], n = 1, accel = 1, unit = "months"))
            indicator_roc(fill(100.0, 30); n = 2, accel = 2)          # ohne Schwankung: Hinweis
        finally
            SimLev._experimentell_neu()                               # der Hinweis bleibt für die Sitzung offen
        end
    end
    step("ind_tage") do
        zeig(series_trading_days(tab, "x"))
        cal = collect(dw[1]:Day(1):dw[end])
        xc = [x[searchsortedlast(dw, t)] for t in cal]               # Wochenende wiederholt: Hinweise
        tc = RFrame("date" => cal, "x" => xc)
        series_trading_days(tc, "x"); series_trading_days(tc, "x"; trading_days = "all")
        indicator_ma(xc; n = 5)                                      # Vektor mit Wochenendmuster: Hinweis
        zeig(indicator_ma(tc; columns = "x", n = 5))
        zeig(indicator_rsi(tc; columns = ["x"]))
        f2 = indicator_ma(tc; columns = "x", n = 5)                  # Tabelle mit filled aus einem Ergebnis
        tf = RFrame("date" => cal, "x" => f2["x"]); attrs(tf)["filled"] = attrs(f2)["filled"]
        indicator_ma(tf; columns = "x", n = 3, trading_days = "filled"); series_trading_days(tf, "x"; trading_days = "filled")
        indicator_rolling(fill(1.0, 50); n = 5, stat = "sd")       # konstante Reihe: Hinweis
    end
    return nothing
end

"Signale: alle Funktionen, Vektor (Float64, Int), Tabelle mit data und column, eigene Handelstage."
function _pc_signale(step, zeig, x::Vector{Float64}, y::Vector{Float64}, dw::Vector{Date})
    xi = round.(Int, x)
    tab = RFrame("date" => dw, "x" => x, "y" => y)
    mask = [i % 7 != 3 for i in eachindex(x)]
    step("signale") do
        for v in (x, xi)
            zeig(signal_sma(v, 50; band = 1, lag = 1)); zeig(signal_sma(v; n = 50))
            zeig(signal_ema(v; n = 50, band = 1)); signal_ema(v, 50)
            zeig(signal_crossover(v, 10, 50)); signal_crossover(v; fast = 10, slow = 50, type = "ema")
            zeig(signal_momentum(v, 50)); signal_momentum(v; n = 50, threshold = 1)
            zeig(signal_drawdown(v, 20, 10)); signal_drawdown(v; sell_dd = 10, buy_dd = 5, window = 50)
            zeig(signal_volatility(v, 20; threshold = 25)); signal_volatility(v; n = 20, threshold = 25, ppy = 252)
            zeig(signal_threshold(v; buy = 110, sell = 90))
            zeig(signal_cross(v; y = y))
        end
        for (f, k) in ((signal_sma, (n = 50,)), (signal_ema, (n = 50,)), (signal_crossover, (fast = 10, slow = 50)),
                       (signal_momentum, (n = 50,)), (signal_drawdown, (sell_dd = 20, buy_dd = 10)),
                       (signal_volatility, (n = 20, threshold = 25)), (signal_threshold, (buy = 110, sell = 90)),
                       (signal_cross, (y = "y",)))
            zeig(f(; data = tab, column = "x", k...))
            f === signal_cross || f(x; trading = mask, k..., (f === signal_volatility ? (ppy = 252,) : NamedTuple())...)
        end
        signal_cross(x; y = y, trading = mask)
        a = signal_sma(x, 50); b = signal_volatility(x, 20; threshold = 25)
        zeig(signal_combine(a, b)); zeig(signal_combine(a, b; op = "or"))
        zeig(signal_combine(signal_sma(; data = tab, column = "x", n = 50), signal_ema(; data = tab, column = "x", n = 50)))
        zeig(signal_state(a)); zeig(signal_state(RList("buy" => x .> 101, "sell" => x .< 98)))
        # seit 1.7.0: Rolle "stufe" (Kalenderraster) und lag in Handelstagen einer Anlage
        ts = series_roles(tab; roles = Dict("y" => "stufe"))
        zeig(signal_threshold(; data = ts, column = "y", buy = 110, sell = 90, lag = 2, lag_column = "x"))
        zeig(signal_cross(; data = ts, column = "y", y = "x", lag = 1)); zeig(indicator_ma(ts; columns = "y", n = 5))
    end
    return nothing
end

"Konfiguration, Bausteine, Steuertarif, Typen und Ausgabe der Ergebnisse von simulation()."
function _pc_konfig(step, zeig, io, d, dates)
    step("konfig") do
        a = zeig(asset_config("etf", "bnh"; share = 0.6, spread = 0.1, partial_exemption = 30))
        g = zeig(asset_config("etc"; share = 0.2, deliverable = true))
        zeig(asset_config("certificate", "signal"; share = 0.2, signal_buy = "b", signal_sell = "s"))
        st = zeig(create_strategy(A = a, B = asset_config("etf"; share = 0.4)))
        zeig(create_strategy("A" => asset_config("etf"; share = 0.6), "B" => asset_config("etf"; share = 0.4)))
        zeig(strategy_validate(st, d))
        st = zeig(strategy_add_asset(st, "C", g))
        st = zeig(strategy_update_asset(st, "A"; share = 0.4, spread = 0.2))
        st = zeig(strategy_remove_asset(st, "C"))
        summary(st; io = io); summary(a; io = io)
        zeig(strategy_from_weights((A = 0.7, B = 0.3); asset_class = (A = "etf", B = "etc"), partial_exemption = (A = 30, B = 0)))
        zeig(strategy_from_weights(RList("A" => 0.7, "B" => 0.3)))
        zeig(portfolio_template())   # Liste
        for (t, _) in DataPrep._PORTFOLIO_TEMPLATES
            zeig(portfolio_template(t))
        end
        zeig(portfolio_template("permanent"; map = (stocks = "A", long_bonds = "B", cash = "C", gold = "D")))
        for b in (sim_costs((fixed = 1, percent = 0.25, min = 2, max = 20), 0), sim_costs(), dca_plan(100, 1),
                  dca_plan(; value = 500, span = 1), rebalance_plan(; unit = "quarter", thresh = 5), rebalance_plan(1; unit = "year"),
                  split_rule([20, 500]), tax_profile(26.375), tax_profile(; church_tax = 9, guenstigerpruefung = true, income = income_rate(42)),
                  tax_profile(; income = income_tariff(60000)), tax_profile(; harvest = harvest_rule("12-15")),
                  income_rate(42), income_tariff(60000), harvest_rule(), harvest_rule("12-15"), funds_costs(0.5, 10), funds_costs())
            zeig(b)
        end
        w = zeig(wrapper_config(create_strategy(A = asset_config("etf"; share = 0.7), B = asset_config("etc"; share = 0.3));
                                rebalance = rebalance_plan(; unit = "quarter"), costs = funds_costs(0.95, 10)))
        zeig(wrapper_nav(d, w))
        zeig(rebalance_trigger(RFrame("date" => dates, "target_leverage" => 2 .+ 0.5 .* sin.((1:length(dates)) ./ 50),
                                      "sigma_ewma" => 0.01 .+ 0.004 .* abs.(sin.((1:length(dates)) ./ 7))), "abs_leverage"; threshold = 10))
        isna_strict([1.0, NaN]); isna_strict(NA); isna_strict(1)
        zeig(RVector([1.0, 2.0]; names = ["a", "b"])); zeig(named("a" => 1.0, "b" => 2.0))
        m = zeig(NamedMat(reshape(collect(1.0:6.0), 3, 2); colnames = ["a", "b"]))
        l = zeig(RList("a" => 1, "b" => [1.0, 2.0], "c" => "x")); r_class(l); inherits(d, "data.frame")
        nrow(d); ncol(d); zeig(rows(d, 1:10)); attrs(d)   # simlev_seed nicht: globaler Zustand (Regel)
    end
    step("tarif") do
        for y in SimLev._tariff_years()
            t = tax_tariff(; year = y)
            y in (2001, 2025, 2026) && zeig(t)
        end
        zeig(tax_tariff())
        print(io, SimLev.format_SimLevTaxTariff(tax_tariff(; year = 2001); income = [15000, 40000]))
        zeig(tax_tariff_compare(2025, 2026; income = [20000, 60000]))
        zeig(tax_tariff_compare(2024, 2026))
        zeig(tax_tariff_compare(tax_tariff(; year = 2001), tax_tariff(; year = 2026)))
    end
    step("ergebnis") do
        st = create_strategy(A = asset_config("etf", "bnh"; share = 0.6, spread = 0.1, partial_exemption = 30),
                             B = asset_config("etf", "bnh"; share = 0.4, spread = 0.1))
        r = simulation(d, st; start_value = 1e4, rebalance = rebalance_plan(1; unit = "year"), tax = tax_profile(26.375),
                       liquidate = true, risk_free = 2)
        zeig(r); summary(r; io = io); summary(r; verbose = true, io = io)
        s = zeig(summary(r)); print(io, format_summary(s)); print(io, format_result(r))
        zeig(r_summary(r))
        for sty in ("full", "compact")
            zeig(plot_dashboard(r; style = sty))
        end
        zeig(r_plot(r))
        p = mktempdir()
        try
            export_dashboard(r, joinpath(p, "d.svg"))
        finally
            rm(p; recursive = true, force = true)
        end
        zeig(result_index(r))
        zeig(bootstrap_study_metrics(r))
        r1 = simulation(d, create_strategy(A = asset_config("etf")))
        zeig(result_analysis(RList("X" => r, "Y" => r1); benchmark = "X", risk_free = 1))
        zeig(r_plot(result_analysis(r)))
        zeig(result_heatmap(RFrame("date" => d["date"], "value" => d["A"]); inflation = 2, max_years = 2))
        zeig(result_heatmap(r))
    end
    return nothing
end

"Datenaufbereitung, Rückrechnung, Anleihen, Planung."
function _pc_daten(step, zeig, d, dates, ra)
    n = length(dates)
    cpi = RFrame("date" => [Date(2014, 1, 1) + Month(k) for k in 0:47], "value" => 100 .* 1.002 .^ (0:47))
    step("daten") do
        zeig(series_align(us = RFrame("date" => dates[1:2:end], "value" => d["A"][1:2:end]), eu = RFrame("date" => dates, "value" => d["B"])))
        zeig(series_align(a = RFrame("date" => dates, "A" => d["A"]), b = RFrame("date" => dates[1:3:end], "B" => d["B"][1:3:end]);
                          calendar = "union", roles = Dict("b" => "stufe")))
        zeig(series_roles(series_roles(d; roles = Dict("A" => "kurs", "B" => nothing))))   # seit 1.7.0
        zeig(series_check(d)); zeig(series_check(d; columns = ["A"]))
        zeig(series_align_macro(d, cpi; name = "inflation", lag = 45, transform = "yoy"))
        dm = zeig(series_align_macro(d, cpi; name = "cpi", lag = 1, lag_unit = "month"))
        cpi_r = copy(cpi); cpi_r["release"] = [Date(2014, 2, 14) + Month(k) for k in 0:47]   # seit 1.7.0
        zeig(series_align_macro(d, cpi_r; name = "cpi_r", release = "release")); zeig(series_align_macro(d, cpi))
        zeig(series_deflate(dm, "A", "cpi"))
        fx = RFrame("date" => dates, "usd" => d["A"], "fx" => 1 .+ 0.1 .* sin.((1:n) ./ 90))
        zeig(series_convert_currency(fx, "usd", "fx"; suffix = "_eur"))
        series_convert_currency(fx, "usd", "fx"; method = "multiply")
        zeig(index_total_return([100, 101, 99, 100, 102, 103]; dividends = [0, 0, 0, 2, 0, 0], withholding = 15))
        zeig(index_total_return(d["A"]; yield = 2))
        zeig(series_splice(fonds = RFrame("date" => dates[500:end], "value" => 0.5 .* d["A"][500:end]),
                           proxy = RFrame("date" => dates, "value" => d["A"])))
    end
    step("anleihen") do
        zeig(index_bond(RFrame("date" => dates, "y10" => 2 .+ 0.3 .* sin.((1:n) ./ 60)), "y10"; maturity = 10, coupon_frequency = 1))
        zeig(index_money_market(RFrame("date" => dates, "estr" => fill(3.0, n)), "estr"; spread = 0.1))
        zeig(index_currency_hedged(d, "A", 3, 5; cost = 0.1))
        zeig(series_leverage(d, "A"; leverage = 2, rate = 2, expense = 0.6))
        zeig(series_leverage(RFrame("date" => dates, "A" => d["A"], "zins" => fill(2.0, n)), "A"; leverage = 2, rate = "zins", spread = 0.3))
        zeig(sensitivity_leverage(d, "A"; leverages = [1, 2, 3], rate = 2, expense = 0.5))
        r = [0; diff(d["A"]) ./ d["A"][1:end-1]]
        etf = 50 .* cumprod(1 .+ 2 .* r .- 2 / 100 / 360 .- 0.6 / 100 / 365); etf[1:500] .= NaN
        bc = RFrame("date" => dates, "idx" => d["A"], "etf" => etf, "rate" => fill(2.0, n))
        f = zeig(backcast_fit(bc, "etf", "idx"; ter = 0.5, leverage = 2, rate = "rate"))
        zeig(backcast(f))
        zeig(backcast(; data = bc, product = "etf", index = "idx", leverage = 2, rate = 2, ter = 0.6, rebase = 100))
    end
    step("planung") do
        zeig(series_shift_return(d, "A", 4))
        zeig(series_shift_return(d, ["A", "B"], 4))
        rs = SLib.main_stream(3)
        land = RFrame("date" => [Date(1950 + k, 12, 31) for k in 0:69],
                      "A" => 100 .* r_cumprod(exp.(0.05 .+ 0.18 .* SLib.rnorm(70, 0, 1; stream = rs))),
                      "B" => 100 .* r_cumprod(exp.(0.02 .+ 0.06 .* SLib.rnorm(70, 0, 1; stream = rs))))
        zeig(bootstrap_pooled(RList("de" => land, "us" => land), ["A", "B"]; weights = (A = 0.6, B = 0.4), n = 20, years = 10, L = 5, seed = 1))
        cand = RList("a20" => RList("A" => 0.2, "B" => 0.8), "a60" => RList("A" => 0.6, "B" => 0.4))
        for fr in ("year", "quarter", "month")
            zeig(portfolio_returns(d, cand; frequency = fr))
        end
        G = exp.(0.04 .+ 0.1 .* reshape(SLib.rnorm(300, 0, 1; stream = rs), 100, 3))
        zeig(planning_goal(G, 100000, 150000, 10; contributions = 2000, n_grid = 11, n_sim = 50, seed = 1))
        zeig(planning_lumpsum_vs_dca(d, create_strategy(A = asset_config("etf")); amount = 12000, months = 6, horizon = 1, step = 6))
        st = create_strategy(A = asset_config("etf"; share = 0.6), B = asset_config("etf"; share = 0.4))
        zeig(sensitivity_grid(d, st, ("rebalance.unit" => ["month", "year"],); sim_args = (rebalance = rebalance_plan(1),)))
        zeig(sensitivity_rebalancing(d, st; frequencies = (monthly = ["month", 1], yearly = ["year", 1]), bands = [missing, 5]))
    end
    return nothing
end

"Bootstrap (alle Verfahren), Entnahme (alle Regeln und Horizonte), Abhängigkeit, Regime, Szenarien, Optimierung, Taktik, Analyse."
function _pc_modelle(step, zeig, d, dates, ra, rb, rc)
    n = length(dates)
    cfg = bootstrap_config((A = "A",); input = "prices")
    step("bootstrap_verfahren") do
        dr = RFrame("date" => dates, "A" => d["A"], "B" => d["B"])
        cf2 = bootstrap_config((A = "A", B = "B"); input = "prices", regime_index = "A")
        for m in Bootstrap._BOOT_METHODS   # wild und reset erhalten die Chronologie (Pfadlänge = Daten)
            b = bootstrap(dr, m == "regime" ? cf2 : cfg; method = m, n = 2, path_length = m in ("wild", "reset") ? nothing : 200,
                          seed = 1, progress = false, cores = 1)
            m in ("raw", "stationary") && zeig(b)
        end
        b = bootstrap(d, cfg; method = "stationary", n = 5, params = (L = 20,), path_length = 400, seed = 1, progress = false)
        zeig(bootstrap(d, cfg, "stationary"; n = 2, params = RList("L" => "auto"), path_length = 200, seed = 1, progress = false))
        redirect_stdout(() -> zeig(bootstrap_validate(b)), devnull); bootstrap_validate(b; verbose = false)
        zeig(bootstrap_data(b, 2; start = "2030-01-01"))
        zeig(bootstrap_block_length(ra)); zeig(bootstrap_block_length(hcat(ra, rb)))
        zeig(bootstrap_config((us = "us_ret", eu = "eu_ret"); regime_index = "us",
                              letfs = [(base = "eu", leverage = 2, finance = "rate", expense = 0.5)], aux = (rate = "eu_rate",)))
        st = bootstrap_study(d, cfg; method = "stationary", n = 5, params = (L = 20,), path_length = 400, seed = 1, progress = false,
                             strategies = (a = create_strategy(A = asset_config("etf")),))
        zeig(st); zeig(r_summary(st)); zeig(r_plot(st))
        zeig(bootstrap_probability(st, "cagr > 0")); zeig(bootstrap_probability(st, "cagr > 0"; joint = "cagr > 0.05 & max_drawdown <= 0.3"))
        b2 = bootstrap(d, bootstrap_config((A = "A", B = "B"); input = "prices"); method = "stationary", n = 5, params = (L = 20,),
                       path_length = 400, seed = 1, progress = false)
        zeig(dependence_validate(b2, d; agg = 5, q = 0.10))
    end
    step("entnahme_regeln") do
        W = exp.(0.05 .+ 0.15 .* reshape(SLib.rnorm(30 * 40, 0, 1; stream = SLib.main_stream(4)), 30, 40))
        for (t, _) in Withdrawal._WD_RULES
            ru = zeig(withdrawal_rule(t))
            t == "cape" || zeig(withdrawal_simulation(W, ru; start_value = 1e6, inflation = 2))
        end
        zeig(withdrawal_rule("vanguard"; rate = 5, ceiling = 5, floor = 2.5))
        zeig(withdrawal_max_rate(W, withdrawal_rule("constant"); success = 0.9, inflation = 2))
        zeig(withdrawal_perfect_rate(W[:, 1:5]))
        for h in (withdrawal_horizon("fixed"; years = 25), withdrawal_horizon("uniform"; min = 20, max = 30),
                  withdrawal_horizon("discrete"; years = [25, 30], prob = [0.5, 0.5]),
                  withdrawal_horizon("normal"; mean = 25, sd = 3, min = 20, max = 30),
                  withdrawal_horizon("triangular"; min = 20, mode = 25, max = 30), withdrawal_horizon("sample"; years = [20, 25, 30]))
            zeig(h)
            zeig(withdrawal_simulation(W, withdrawal_rule("constant"; rate = 4); inflation = 2, horizon = h))
        end
        zeig(withdrawal_cohorts(RFrame("date" => dates, "depot" => d["A"]); price = "depot", inflation = 2, years = 1))
        mdt = [Date(1990, 1, 1) + Month(k) for k in 0:359]
        coh = zeig(withdrawal_cohorts(RFrame("date" => mdt, "depot" => 100 .* r_cumprod(exp.(0.005 .+ 0.04 .* sin.(1:360)))); price = "depot",
                                      inflation = 2, years = 20, step = "year"))
        zeig(withdrawal_simulation(coh, withdrawal_rule("constant"; rate = 4)))
        coc = withdrawal_cohorts(RFrame("date" => mdt, "depot" => 100 .* r_cumprod(exp.(0.005 .+ 0.04 .* sin.(1:360))),
                                        "cape" => 20 .+ 5 .* sin.((1:360) ./ 30)); price = "depot", inflation = 2, years = 20, step = "year",
                                 cape = "cape")
        zeig(withdrawal_simulation(coc, withdrawal_rule("cape")))
        b = bootstrap(d, cfg; method = "stationary", n = 3, params = (L = 20,), path_length = 800, seed = 1, progress = false)
        zeig(withdrawal_paths(b; column = "A"))
    end
    step("abhaengigkeit") do
        zeig(copula_fit(ra[1:400], rb[1:400] .+ 0.5 .* ra[1:400]))
        zeig(tail_dependence(ra[1:400], rb[1:400] .+ ra[1:400], [0.05, 0.10]))
        zeig(dependence_dcc(hcat(ra, rb)))
        zeig(dependence_analysis(d, ["A", "B"]; B = 5, seed = 1, copulas = false))
        dc = RFrame("date" => dates, "A" => d["A"], "B" => d["B"], "infl" => 2 .+ 0.5 .* sin.((1:n) ./ 100))
        zeig(dependence_analysis(dc, ["A", "B"]; conditions = "infl", B = 5, seed = 1))
        zeig(quantile_regression(ra[1:400], rb[1:400], 0.9))
        zeig(tail_regression(dc, "A", "infl"; quantiles = [0.05, 0.5], B = 9, seed = 1))
        zeig(tail_covar(RFrame("date" => dates, "p" => 0.6 .* d["A"] .+ 0.4 .* d["B"], "A" => d["A"], "B" => d["B"]), "p", ["A", "B"]; q = 0.05))
        s = zeig(regime_subset(RFrame("r" => 1 .+ ra[1:100], "infl" => [fill(1.0, 40); fill(5.0, 30); fill(1.0, 30)]), "infl >= 4"; min_run = 10))
        h = zeig(regime_hmm(d, "A"; k = 2, n_start = 1))
        for t in ("filtered", "smoothed", "viterbi")
            zeig(regime_states(h, d; type = t))
        end
        regime_states(h, d; output = "probability")
    end
    step("szenarien") do
        X = RFrame("a" => ra[1:500], "b" => rb[1:500], "c" => rc[1:500])
        vs = [view_mean("a", -0.001), view_prob("a < -0.02", 0.15; op = ">="), view_vol("b", 0.005), view_cor("a", "b", 0.2),
              view_rank(["a", "b"])]
        foreach(zeig, vs)
        for v in vs
            zeig(scenario_entropy_pooling(X, ["a", "b"], [v]))
        end
        ep = scenario_entropy_pooling(X, ["a", "b"], [view_mean("a", -0.001)])
        zeig(scenario_risk(ep, (a = 0.6, b = 0.4)))
        cs = zeig(scenario_copula(d, ["A", "B"]; n = 200, seed = 1, stress = (A = [0, 0.05],)))
        zeig(scenario_risk(cs, (A = 0.6, B = 0.4)))
        zeig(scenario_crisis(d, (A = 0.6, B = 0.4); crises = RFrame("crisis" => ["Test"], "start" => [Date(2016, 5, 1)], "end" => [Date(2016, 9, 30)])))
        dk = RFrame("date" => dates .+ Day(1826), "A" => d["A"], "B" => d["B"])   # 2020–2023: Krisen der Standardliste
        zeig(scenario_crisis(dk, (A = 0.6, B = 0.4))); scenario_crisis(dk, (A = 0.6, B = 0.4); rebalance = true)
    end
    step("optimierung") do
        X = RFrame("a" => ra[1:520], "b" => rb[1:520], "c" => rc[1:520])
        Rm = NamedMat(hcat(ra, rb, rc); colnames = ["a", "b", "c"])
        for m in Optimize._METHODS
            zeig(portfolio_optimize(X; method = m))
            portfolio_optimize(d; assets = ["A", "B", "C"], method = m)
        end
        for c in Optimize._COVS
            portfolio_optimize(Rm; method = "min_variance", cov = c)
        end
        portfolio_optimize(hcat(ra, rb, rc); method = "min_variance")
        zeig(portfolio_frontier(X; n = 5, upper = 0.7))
        zeig(portfolio_rolling(d, ["A", "B"]; window = 1, every = "quarter"))
        zeig(portfolio_risk_contributions(X, (a = 0.5, b = 0.2, c = 0.3)))
        zeig(portfolio_cpcv(X; methods = ["equal", "inverse_vol", "min_variance"], n_groups = 5, test_groups = 2))
    end
    step("taktik") do
        zeig(momentum_score(d, ["A", "B"])); momentum_score(d, ["A", "B"]; type = "13612w"); momentum_score(d, ["A", "B"]; unit = "days", lookbacks = [21, 63])
        w1 = zeig(tactical_rules(d, [(when = signal_sma(d["A"], 200), weights = (A = 1,))], (B = 1,)))
        w2 = zeig(tactical_rotation(d, ["A", "B"]; safe = "C"))
        zeig(tactical_target_volatility(d, (A = 0.8, B = 0.2), "C"; target = 8))
        zeig(tactical_conditional_volatility(d, (A = 1,), "C"; base = 0.8))
        g = zeig(tactical_glidepath(d, (A = 0.8, B = 0.2), (A = 0.5, B = 0.5)))
        zeig(tactical_glidepath(collect(Date(2025, 1, 1):Day(1):Date(2030, 12, 31)), (A = 0.9, B = 0.1), (A = 0.4, B = 0.6)))
        zeig(tactical_blend(g, w2; shares = [0.7, 0.3]))
        for rb_ in ("switch", "month")
            zeig(tactical_simulation(d, w1; rebalance = rb_, lag = 1))
        end
        zeig(r_plot(w2))
    end
    step("analyse_alle") do
        Rm = hcat(ra, rb, rc, ra .- rb)
        dd = RFrame("date" => dates, "A" => d["A"], "m" => [i > 60 ? d["A"][i] / d["A"][i-60] - 1 : NaN for i in 1:n])
        zeig(signal_analysis(dd, "m", "A"; horizon = 21, bins = 4, splits = 2))
        zeig(sharpe_test(RFrame("date" => dates, "a" => d["A"]), RFrame("date" => dates, "b" => d["C"])))
        zeig(sharpe_test(ra[1:52], rb[1:52]; method = "bootstrap", B = 20, ppy = 52, seed = 1))
        zeig(overfit_reality_check(Rm; B = 20, frequency = "day", seed = 1))
        zeig(sharpe_min_track_record(2 .* ra; target = 0, ppy = 52))
        zeig(overfit_pbo(Rm; S = 4, frequency = "day"))
        zeig(sharpe_probabilistic(ra; benchmark = 0, ppy = 52))
        zeig(sharpe_deflated(Rm; frequency = "day"))
        zeig(sharpe_haircut([1, 0.5]; n_obs = 520, n_tests = 50, ppy = 52))
        zeig(param_space(n = [50, 100, 200], w = param_range(0.3, 0.9; step = 0.1)))
        zeig(param_range(50, 400; n = 8, integer = true, log = true))
        st = create_strategy(A = asset_config("etf", "signal"; signal_buy = "buy", signal_sell = "sell"))
        ps = zeig(param_search(d, p -> (strategy = st, signal = df -> signal_sma(df["A"]; n = p["n"])), param_space(n = [20, 50]); burn_in = 100))
        zeig(param_plateau(ps))
        zeig(overfit_walk_forward(ps; train = 1, test = 1))
        zeig(param_bootstrap(ps, RFrame("A" => 1 .+ ra), bootstrap_config((A = "A",)); top = 2, method = "stationary", n = 2,
                             params = (L = 50,), seed = 1, progress = false))
    end
    return nothing
end

"""Ausgabestrom als Datei: `simulation()` und die summary-Methoden spezialisieren auf den Typ von `io` (Standard
`stdout`; die Schlüsselwörter nach den ersten 32 Argumenten von `_sim_check_inputs` sind nicht `@nospecialize`). Die
übrige Arbeitslast schreibt nach `devnull` bzw. in einen IOBuffer; ein Skript mit umgeleiteter Ausgabe hat `IOStream`
(erster Aufruf von `simulation()` sonst 2 s). Für das Terminal (`Base.TTY`) stehen die Methoden in
precompile_statements.jl."""
function _pc_strom(step, d)
    step("strom_datei") do
        p = mktempdir()
        try
            open(joinpath(p, "aus.txt"), "w") do f
                redirect_stdout(f) do
                    st = create_strategy(A = asset_config("etf", "bnh"; share = 0.6, spread = 0.1, partial_exemption = 30),
                                         B = asset_config("etf", "bnh"; share = 0.4, spread = 0.1))
                    r = simulation(d, st; start_value = 1e4, rebalance = rebalance_plan(1; unit = "year"),
                                   tax = tax_profile(26.375), liquidate = true, risk_free = 2)
                    simulation(d, create_strategy(A = asset_config("etf")))
                    simulation(d, st; dca = dca_plan(100, 1), tax = tax_profile(; church_tax = 9, income = income_tariff(50000)))
                    simulation(d, st; rebalance = rebalance_plan(; unit = "quarter", thresh = 5), details = true)
                    println(r); display(TextDisplay(stdout), r); summary(r); summary(r; verbose = true)
                    summary(st); summary(st["A"])
                    sv = bootstrap_study(d, bootstrap_config((A = "A",); input = "prices"); method = "stationary", n = 2,
                                         params = (L = 20,), path_length = 200, seed = 1, progress = false,
                                         strategies = (a = create_strategy(A = asset_config("etf")),),
                                         sim_args = RList("rebalance" => rebalance_plan(; unit = "quarter"),
                                                          "tax" => tax_profile(; base_rate = 2)))
                    println(sv); display(TextDisplay(stdout), sv)
                    println(d); display(TextDisplay(stdout), d)
                end
            end
        finally
            rm(p; recursive = true, force = true)
        end
    end
    return nothing
end

"""Ausgabe auf Terminal, im REPL und in eine Datei (`precompile` statt Arbeitslast: beim Vorkompilieren gibt es kein
Terminal). Der Druck spezialisiert auf den Typ des Stroms: `println(x)`/`print` mit `stdout` (Terminal `Base.TTY`, Datei
`IOStream`) über `sprint(f, x; context = io)`, `display(x)` im Skript über `sprint(show, …; context = io)`, die Anzeige
im REPL über `show(::IOContext{Base.TTY}, …)` und damit jede registrierte Druckfunktion; Vektoren und Matrizen
(`Vector{Float64}` der Indikatoren, `RVector`, `NamedMat`) über die Druckfunktionen von Base, die je Strom neu
übersetzen (erster `display` eines Vektors im Terminal sonst 1,1 bis 1,7 s)."""
function _precompile_ausgabe()
    M = MIME"text/plain"
    ios = (Base.TTY, IOContext{Base.TTY}, Base.IOStream)
    druck = unique!(Any[collect(values(_PRINTERS)); RFmt._default_print])
    felder = (Vector{Float64}, Vector{Int}, Vector{Bool}, BitVector, Vector{String}, Vector{Date}, Matrix{Float64},
              RVector{Float64}, RVector{Int}, RVector{String}, NamedMat{Float64}, Strategy, AssetConfig, SimLevResult,
              SimLevPlot)
    for T in ios
        for X in (RList, RFrame)
            precompile(show, (T, M, X)); precompile(print, (T, X)); precompile(show, (T, X)); precompile(println, (T, X))
            precompile(Core.kwcall, (NamedTuple{(:context,),Tuple{T}}, typeof(sprint), typeof(show), M, X))
            for f in druck
                precompile(Core.kwcall, (NamedTuple{(:context,),Tuple{T}}, typeof(sprint), typeof(f), X))
                T <: IOContext && precompile(f, (T, X))   # REPL: Druckfunktion direkt auf dem Terminal
            end
        end
        for X in felder
            precompile(show, (T, M, X)); precompile(print, (T, X)); precompile(println, (T, X))
        end
    end
    for X in (RList, RFrame, felder...)   # display(x) im Skript (TextDisplay; der Strom ist dort ohne Typ)
        precompile(display, (TextDisplay, M, X)); precompile(display, (TextDisplay, X))
    end
    return nothing
end

"Typ `T` mit `alt` durch `neu` ersetzt (rekursiv in den Parametern; Union, UnionAll und Vararg bleiben)."
function _pc_ersetze(@nospecialize(T), @nospecialize(alt), @nospecialize(neu))
    T === alt && return neu
    (T isa DataType && !isempty(T.parameters)) || return T
    ps = Any[p isa Type ? _pc_ersetze(p, alt, neu) : p for p in T.parameters]
    all(i -> ps[i] === T.parameters[i], eachindex(ps)) && return T
    try
        return T.name.wrapper{ps...}
    catch
        return T
    end
end

"""Zwillinge für das Terminal: Jede Spezialisierung einer SimLev-Methode (auch Schlüsselwort-Rümpfe, `Core.kwcall` und
die SimLev-Methoden von `show`/`print`/`summary`) sowie von `merge`, die die Arbeitslast für `alt` (Datei, `IOStream`)
übersetzt hat, wird für `neu` (`Base.TTY`, Standardausgabe im Terminal und REPL) übersetzt. Ein Terminal gibt es beim
Vorkompilieren nicht; die Signaturen nennt so niemand von Hand (Schlüsselwort-Rümpfe heißen je Stand anders).
Rückgabe: Zahl der übersetzten Zwillinge."""
function _pc_zwillinge(alt = Base.IOStream, neu = Base.TTY)
    mods = Module[SimLev]
    for nm in names(SimLev; all = true)
        isdefined(SimLev, nm) || continue
        v = getfield(SimLev, nm)
        (v isa Module && v !== SimLev && parentmodule(v) === SimLev) && push!(mods, v)
    end
    ms = Method[]
    for M in mods, nm in names(M; all = true)
        isdefined(M, nm) || continue
        f = getfield(M, nm)
        (f isa Function && parentmodule(f) === M) || continue
        for m in methods(f)
            push!(ms, m)
        end
    end
    for g in (Core.kwcall, show, print, println, summary, display)
        for m in methods(g)
            parentmodule(m) in mods && push!(ms, m)
        end
    end
    append!(ms, methods(merge))
    n = 0
    for m in unique!(ms), mi in Base.specializations(m)
        mi isa Core.MethodInstance || continue
        S = mi.specTypes
        S2 = _pc_ersetze(S, alt, neu)
        S2 === S && continue
        try
            precompile(S2) && (n += 1)
        catch
        end
    end
    return n
end

"""Vine-Copulas und Wege der neuen Copula-Familien (precompile_vine.jl) als Schritt mit Ausgabe wie beim Anwender,
dazu Druck und summary in eine Datei (Vorlage der Terminal-Zwillinge)."""
function _pc_vine(step, zeig, io)
    step("vine") do
        vf, s1 = _precompile_vine(zeig, io)
        p = mktempdir()
        try
            open(joinpath(p, "aus.txt"), "w") do f
                redirect_stdout(f) do
                    println(vf); display(TextDisplay(stdout), vf); r_summary(vf)
                    println(s1); display(TextDisplay(stdout), s1)
                end
            end
        finally
            rm(p; recursive = true, force = true)
        end
    end
    return nothing
end

"Arbeitslast aller Exporte (seit 1.6.6); `step` wie in _precompile_ext."
function _precompile_alle(step)
    io = IOBuffer()
    zeig(x) = _pc_zeig(io, x)
    rs = SLib.main_stream(2)
    dw = filter(t -> Dates.dayofweek(t) <= 5, collect(Date(2018, 1, 1):Day(1):Date(2019, 6, 30)))
    nw = length(dw)
    x = 100 .* r_cumprod(1 .+ SLib.rnorm(nw, 3e-4, 0.01; stream = rs))
    y = 100 .* r_cumprod(1 .+ SLib.rnorm(nw, 2e-4, 0.008; stream = rs))
    z = 100 .* r_cumprod(1 .+ SLib.rnorm(nw, 1e-4, 0.005; stream = rs))
    n = 1100
    dates = collect(Date(2015, 1, 1):Day(1):Date(2015, 1, 1) + Day(n - 1))
    ra = SLib.rnorm(n, 3e-4, 0.01; stream = rs); rb = SLib.rnorm(n, 1e-4, 0.004; stream = rs); rc = SLib.rnorm(n, 2e-4, 0.008; stream = rs)
    d = RFrame("date" => dates, "A" => 100 .* r_cumprod(1 .+ ra), "B" => 50 .* r_cumprod(1 .+ rb), "C" => 100 .* r_cumprod(1 .+ rc))
    _pc_indikatoren(step, zeig, x, y, z, dw)
    _pc_signale(step, zeig, x, y, dw)
    _pc_konfig(step, zeig, io, d, dates)
    _pc_daten(step, zeig, d, dates, ra)
    _pc_modelle(step, zeig, d, dates, ra, rb, rc)
    _pc_vine(step, zeig, io)
    _pc_strom(step, d)
    step(_precompile_ausgabe, "ausgabe_typen")
    # zuletzt (alle Spezialisierungen der Arbeitslast gibt es dann): Datei und devnull (Engine-Arbeitslast, io = devnull)
    # als Vorlage für das Terminal, devnull auch für die Datei
    step(() -> (_pc_zwillinge(Base.IOStream, Base.TTY); _pc_zwillinge(Base.DevNull, Base.TTY);
                _pc_zwillinge(Base.DevNull, Base.IOStream)), "zwillinge")
    return nothing
end
