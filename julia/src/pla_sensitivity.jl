# Sensitivity – Gegenstück zu r/R/stu_sensitivity.R und python/simlev/_stu_sensitivity.py
#
#  sensitivity_grid()         beliebige simulation()-Argumente im Raster
#  sensitivity_rebalancing()  Rebalancing-Frequenz, Versatz und Bänder
#  planning_lumpsum_vs_dca()           Einmalanlage gegen gestreckten Einstieg
#  series_leverage()         Hebelreihe aus einem Index (MSCI-Formel)
#  sensitivity_leverage()     Kennzahlen über den Hebel, optimaler Hebel

# ═════════════════════════════════════════════════════════════════════════════
# Lump Sum vs. DCA
# ═════════════════════════════════════════════════════════════════════════════

_num_str(x) = OF._as_chr(Float64(x))

"`seq.Date(s, by = \"<k> <einheit>\", length.out = 2)[2]` (POSIXlt-Normalisierung; seit 1.7.0 C-Kern `sl_kal_seq_month`)."
function _seq_date_2nd(s::Date, by::AbstractString)
    parts = split(by, " ")
    unit = parts[end]
    k = length(parts) > 1 ? trunc(Int, parse(Float64, parts[1])) : 1
    z = SimLev.SLib.kal_seq_month([SimLev.DataPrep._day_of(s)], k, startswith(unit, "year") ? "year" : "month")[1]
    return SimLev.DataPrep._date_of(z)
end

# seit 1.6.5: eine Spalte vom Typ Vector{Float64} ohne Kopie (bis 1.6.4 elementweise umgewandelt, rund 40 %
# der Laufzeit); Leser verändern sie nicht
function _rep_get(rep, a, key)
    r = rep[a]
    v = r isa AbstractDict || r isa SL.RList ? r[key] : getproperty(r, Symbol(key))
    return v isa Vector{Float64} ? v : Float64[Float64(e) for e in v]
end

"""
    planning_lumpsum_vs_dca(data, strategy; amount = 10000, months = 12, horizon = 10, step = 1,
                   sim_args = nothing, cores = "auto", cash_rate = 0)

Einmalanlage gegen gestreckten Einstieg (Lump Sum vs. DCA).

Vergleicht für rollierende Starttermine (jeweils am Monatsersten) die sofortige Anlage eines Betrags mit einem
Einstieg in `months` gleichen Monatsraten. Verglichen wird das Vermögen nach `horizon` Jahren.

# Argumente
- `data`, `strategy`: Wie in `simulation()`: Tabelle (RFrame) mit Spalte `date` und Kursspalten (Niveaus) bzw.
  Strategie aus `create_strategy()`.
- `amount`: Anlagebetrag in Währungseinheiten (Standard 10000); bei DCA in `months` Raten von `amount /
  months` aufgeteilt.
  Seit 1.6.4 eine Zahl > 0.
- `months`: Anzahl Monatsraten des gestreckten Einstiegs (Standard 12).
  Seit 1.6.4 eine ganze Zahl ≥ 1.
  Seit 1.6.4 höchstens 1200; seit 1.6.5 höchstens 12 * `horizon`.
- `horizon`: Vergleichshorizont in Jahren ab Start (Standard 10).
  Seit 1.6.4 eine ganze Zahl ≥ 1.
  Seit 1.6.4 höchstens 100.
- `step`: Jeder wievielte mögliche Starttermin verwendet wird (Standard 1 = jeder Monat; 12 = jährlich).
  Seit 1.6.4 eine ganze Zahl ≥ 1.
- `sim_args`: Benannte Liste weiterer Argumente für `simulation()` (z. B. `tax = tax_profile()`): Argumente
  von `simulation()` außer `data` und `strategy`, also auch Bausteine (z. B. `dca = dca_plan(100, 1)`, `tax =
  tax_profile()`) und Pfade zu Parametern der Bausteine (`"dca.value"`, siehe `sensitivity_grid`). Alte
  Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B. `dca_value`) ergeben einen Fehler, der den Baustein
  nennt. `start_value` und `dca` (auch Pfade `"dca.*"` und die alten `dca_*`) setzt die Funktion selbst (in
  `sim_args` ein Fehler).
- `cores`: Anzahl Läufe:
  `"auto"` (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl ≥ 1.
  Mit `"auto"` rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und wählt dann
  die Zahl der Aufgaben (Tasks auf Threads statt Prozesse) und der Kern-Threads je Lauf selbst (Planer,
  gleiche Regel in R, Python und Julia): höchstens Zahl der freien Prozessoren (Prozessoren minus andere laufende
  Prozesse gleicher oder höherer Priorität) und der Julia-Threads, so viele, wie
  der freie Speicher trägt, und nur, wenn die Startkosten kleiner sind als der Gewinn (kleine Rechnungen
  bleiben bei einer Aufgabe; mit einem Thread, `julia` ohne `-t`, immer einer).
  Ausgaben, Meldungen, Warnungen und Fehler der Einheiten erscheinen dabei wie mit `cores = 1`, in
  Einheitenreihenfolge.
  Eine feste Zahl ist seit 1.6.5 der Höchstwert der automatischen Wahl: SimLev misst und plant wie mit
  `"auto"`, nimmt aber höchstens so viele Aufgaben (bis 1.6.4 immer so viele ohne Messung; höchstens Zahl der
  Julia-Threads, mit einem Thread nacheinander); höchstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis begrenzt.
  Ausgaben, die eigene Funktionen
  (etwa `metrics`) direkt mit `println` oder `print` schreiben, erscheinen bei mehreren Aufgaben in der Reihenfolge,
  in der die Einheiten fertig werden; Warnungen (`@warn`) und SimLevs eigene Meldungen erscheinen in
  Einheitenreihenfolge (R und Python: alle Ausgaben in Einheitenreihenfolge). Das Ergebnis hängt nicht von cores ab.
  Je paralleler Einheit rechnen die Kerne mit höchstens Zahl der Prozessoren / Läufe Threads (mindestens 1).
- `cash_rate`: Zins auf den noch nicht gezahlten Betrag des Sparplans in Prozent p. a. (seit 1.7.0; Prozent-
  Konvention wie in `simulation()`, Standard 0 = kein Zins). Der noch nicht angelegte Betrag wächst je Kalendertag
  mit (1 + cash_rate/100)^(1/365,25); die Zinsen werden mit der letzten Rate angelegt (danach ist alles angelegt
  wie bei der Einmalanlage), ohne Steuer. Zins auf Geld im Depot beider Läufe: `sim_args = RList("cash_rate" =>
  …)`.

# Rückgabe
Tabelle (RFrame) der Klasse `SimLevLumpSum` mit einer Zeile je Start: `start` (Datum), `lump_sum` und `dca`
(Endvermögen nach `horizon` Jahren in Währungseinheiten), `advantage` (Lump Sum / DCA - 1, als Anteil) und
`exact` (logisch: DCA-Depot exakt über Stückzahlen fortgeschrieben, siehe oben). Attribut `summary`:
`win_rate` (Anteil der Starttermine mit Vorsprung der Einmalanlage), `mean_advantage`, `median_advantage`,
`mlsa` (mittlerer Vorsprung bei Gewinn) und `mlsd` (mittlerer Rückstand bei Verlust), alle als Anteil;
ein Start mit |`advantage`| höchstens 1e-12 ist ein Gleichstand und zählt weder als Gewinn noch als Verlust (auch
nicht in `win_rate`); Attribut `settings`.

Warnungen und Hinweise der einzelnen Läufe (z. B. von `simulation()`) erscheinen seit 1.7.0 nach der Studie je Text
einmal, bei mehreren Läufen mit der Anzahl (z. B. „(3-mal)“); die Warnungen stehen zusätzlich im Attribut `warnings`
(Tabelle mit `warning` und `count`, `SimLev.attrs(x)["warnings"]`; fehlt ohne Warnung).

# Details
Die Einmalanlage wird über den ganzen Horizont mit `simulation()` gerechnet, der gestreckte Einstieg über die
`months` Monate der Einstiegsphase (Sparplan). Danach wird das DCA-Depot fortgeschrieben:

- exakt: Handelt die Strategie nach der Einstiegsphase nicht mehr (in der Einmalanlage bleibt die Stückzahl
  jedes Assets bis zum Horizont gleich, z. B. Buy-and-Hold ohne Rebalancing, ohne Steuern), hält auch das
  DCA-Depot seine Stückzahlen: Endwert = Summe der Stückzahlen am Ende der Einstiegsphase x Kurs am Horizont
  plus Cash. Jedes Asset behält so seine eigenen Gewichte. Gleich heißt: Abweichung höchstens 1e-9 mal das
  Größere aus 1 und der Stückzahl am Ende der Einstiegsphase.
- Näherung: Sonst (Rebalancing, Signale, Steuern mit Vorabpauschale oder Kosten, die Stück verkaufen) wächst
  das DCA-Depot mit dem zeitgewichteten Index der Einmalanlage (`result_index()`), als hätte es ab dem Ende
  der Einstiegsphase deren Gewichte; mit Steuern (`tax = tax_profile()`) erscheint dazu eine Warnung.

Welche Variante verwendet wurde, steht je Start in der Spalte `exact`. Für Fonds-Wrapper
(`asset_config(wrapper = )`) ist der Kurs der Anteilswert aus `wrapper_nav()` im Fenster der Einmalanlage, wie
ihn `simulation()` rechnet.

Mit `sim_args = RList("liquidate" => true)` ohne Steuern, Ordergebühr und Spread kostet die Liquidation nichts;
ihr Tag zählt dann nicht zur Prüfung der Stückzahlen, und das DCA-Depot wird exakt fortgeschrieben (seit 1.7.0;
bis 1.6.6 stets die Näherung).

Mit `liquidate = TRUE` und Kosten (Näherung) liquidiert seit 1.7.0 nur die Einmalanlage am Horizont; der Sparplan-Lauf
liquidiert nicht schon am Ende der Einstiegsphase (bis 1.6.6 zählten die Kosten der Liquidation für das DCA-Depot
doppelt, einmal dort und einmal im Index der Einmalanlage).

Als Starttermine dienen alle Monatserste des Kalenders ab dem ersten Datentag, nach denen noch `horizon` Jahre
Daten folgen (seit 1.7.0; bis 1.6.6 nur Monatserste, die als Zeile in `data` vorkommen, auf Handelstagsdaten also
nie im Januar oder Mai). Beide Läufe beginnen am ersten Handelstag ab dem Ersten (Zeile mit einem Kurs der
Strategie, im selben Monat); die Spalte `start` nennt den Monatsersten.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 2190
d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1))
d["ETF"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
ld = planning_lumpsum_vs_dca(d, create_strategy(ETF = asset_config("etf")); amount = 12000, months = 12,
                             horizon = 3, step = 6)
println(ld)
```
"""
SimLev.@study function planning_lumpsum_vs_dca(data, strategy; amount = 10000, months = 12, horizon = 10, step = 1, sim_args = nothing,
                        cores = "auto", cash_rate = 0)
    fn = "planning_lumpsum_vs_dca"
    _sens_check_sim(data, strategy)
    amount = SL.chk_num1(amount, fn, "amount"; lo = 0, lo_open = true)   # seit 1.6.4
    months = SL.chk_int1(months, fn, "months")
    horizon = SL.chk_int1(horizon, fn, "horizon")
    # seit 1.6.4 Obergrenzen: Laufzeiten bis 100 Jahre (months in Monaten)
    SL.chk_max(months, SL.SL_MAX_MONATE, fn, "months")
    SL.chk_max(horizon, SL.SL_MAX_JAHRE, fn, "horizon")
    # seit 1.6.5: Einstiegsphase höchstens so lang wie der Horizont (bis 1.6.4 Rohfehler MethodError)
    months > 12 * horizon && SL.chk_stop("b2b.months_horizont", fn, Int(months), Int(horizon))
    step = SL.chk_int1(step, fn, "step")
    # seit 1.7.0: Zins auf den noch nicht gezahlten Betrag des Sparplans (Prozent p. a., Konvention wie simulation())
    cash_rate = cash_rate === nothing ? 0 : SL.chk_scalar(cash_rate)
    cash_rate = SL.chk_num1(cash_rate, fn, "cash_rate"; lo = -100, lo_open = true)
    cr = Float64(cash_rate)
    if 0 < cr < 0.05
        @warn(SL.chk_msg("e.prozent_anteil", fn, "cash_rate", SL.r_format1(cr), SL.r_format1(cr), SL.r_format1(cr * 100)))
    end
    cores = _sens_check_common(fn, sim_args, cores; check_metrics = false)
    sim_args = SL.Bootstrap._e2_sim_args(sim_args)
    sim_args = SL.RList(SL._sim_kv(sim_args)...)
    own = [k for k in keys(sim_args) if k in ("start_value", "dca", "dca_mode", "dca_value", "dca_span", "dca_unit", "dca_skip") ||
           startswith(k, "dca.")]
    isempty(own) || SL.chk_stop("rs.sim_args_eigen", fn, join(own, ", "))
    sim_args = SL._sim_args_set(SL.RList(), sim_args, "planning_lumpsum_vs_dca")
    data = PS._as_frame(data)
    data["date"] isa SL.RFmt.RFactor && SL.chk_stop("spalte_faktor", "planning_lumpsum_vs_dca", "date")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    data["date"] = OF._dates(data["date"], "planning_lumpsum_vs_dca: data\$date")
    data = SL.rows(data, OF._of_order(Float64[OF._days(v) for v in data["date"]]))
    d = collect(Date, data["date"])
    dn = Float64[OF._days(v) for v in d]
    get(sim_args, "tax", nothing) !== nothing &&
        @warn SL.chk_msg("b2b.m_planning_lumpsum_vs_dca")
    wraps = SL._strategy_wrappers(strategy)   # Fonds-Wrapper: Asset-Name ist keine Kursspalte (_strategy_columns)
    # seit 1.7.0: jeder Monatserste des Kalenders ist ein Starttermin; der Lauf beginnt am ersten Handelstag ab diesem
    # Tag im selben Monat (Zeile mit mindestens einem Kurs der Strategie). Bis 1.6.6 nur Monatserste, die eine
    # Datenzeile sind (auf Handelstagsdaten nie im Januar oder Mai; mit Zeilen ohne Kurs am Ersten ein Abbruch)
    # seit 1.6.5: ein Start zählt, wenn sein Fenster am letzten Datentag endet (ab max(d) + 1 gerechnet)
    last_ok = _seq_date_2nd(maximum(d) + Day(1), "-" * _num_str(horizon) * " years")
    kcols = [c for c in SL._strategy_columns(strategy) if c in names(data)]
    x_sd = Float64[Float64(v) for v in vcat(dn, (OF._tofloat(data[c]) for c in kcols)...)]; o = Vector{Float64}(undef, 2 * length(d) + 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_pla_ls_start_dates(x_sd, length(x_sd), Float64(length(d)), Float64(length(kcols)),
                                                              Float64(OF._days(last_ok)), o, length(o)))
    m = Int(o[1])
    starts = Date[SL.from_days(Int(v)) for v in o[2:1 + m]]
    s0 = Date[SL.from_days(Int(v)) for v in o[2 + length(d):1 + length(d) + m]]
    isempty(starts) && SL.chk_stop("rs.horizont_kurz", fn)   # seit 1.6.4 vor seq (vorher "wrong sign in 'by' argument")
    sel = PS._seq_by(1, length(starts), step)
    starts = starts[Int.(sel)]; s0 = s0[Int.(sel)]
    # seit 1.7.0: mit liquidate = true exakt, wenn die Liquidation nichts kostet (ohne Steuer, Ordergebühr und
    # Spread): der Tag der Liquidation zählt dann nicht zur Prüfung der Stückzahlen (bis 1.6.6 stets die Näherung)
    costs = get(sim_args, "costs", nothing)
    liq_frei = get(sim_args, "liquidate", nothing) === true && get(sim_args, "tax", nothing) === nothing &&
               (costs === nothing || get(costs, "order_fee", nothing) === nothing) &&
               all(p -> (sp = SL._aget(p.second, "spread"); sp === nothing || sp == 0), SL._strategy_pairs(strategy))
    # seit 1.7.0: das DCA-Depot liquidiert nie schon am Ende der Einstiegsphase (es wird bis zum Horizont
    # fortgeschrieben; in der Näherung enthält der Index der Einmalanlage deren Liquidation am Horizont, die Kosten
    # zählten sonst doppelt)
    dargs = get(sim_args, "liquidate", nothing) === true ? SL.RList(SL._sim_kv(sim_args)..., "liquidate" => false) : sim_args
    hz = _num_str(horizon) * " years"; mo = _num_str(months) * " months"
    # Kurse je Spalte, gefüllt beim ersten Zugriff; seit 1.6.4 nur unter der Sperre (die Einheiten laufen
    # mit cores >= 2 in mehreren Aufgaben, Dict ist nicht threadsicher)
    cache = Dict{String,Vector{Float64}}()
    cache_lock = ReentrantLock()
    function px(a, dates, navs = nothing)
        if a in wraps                          # Kurs = Anteilswert im Fenster der Einmalanlage (findInterval, mindestens 1)
            nd, nv = navs[a]
            return Float64[nv[max(searchsortedlast(nd, Float64(OF._days(t))), 1)] for t in dates]
        end
        pa = lock(cache_lock) do
            get!(() -> OF._tofloat(SL.Backcast._fill_na(OF._tofloat(data[a]), "locf")), cache, a)
        end
        return Float64[pa[searchsortedlast(dn, Float64(OF._days(t)))] for t in dates]
    end
    x_rm = Float64[Float64(v) for v in [amount, months]]; o_rm = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_pla_ratio(x_rm, length(x_rm), 0.0, o_rm, length(o_rm)))
    rate_m = o_rm[1]   # amount / months im Kern (pla_ratio)
    function run(s, s1)
        e = _seq_date_2nd(s, hz) - Day(1)
        e_dca = _seq_date_2nd(s, mo) - Day(1)
        w = SL.rows(data, (d .>= s1) .& (d .<= e))
        ls = _sim(w, strategy, SL.RList("start_value" => amount, SL._sim_kv(sim_args)...))
        wd = SL.rows(data, (d .>= s1) .& (d .<= e_dca))
        dp = SL.dca_plan(; value = rate_m, span = 1, unit = "month", skip = true)
        # seit 1.7.0: kostet die Liquidation nichts, liquidiert das DCA-Depot nicht schon am Ende der Einstiegsphase
        dca = _sim(wd, strategy, SL.RList("start_value" => rate_m, "dca" => dp, SL._sim_kv(dargs)...))
        if cash_rate != 0
            # seit 1.7.0: Zinsen des noch nicht gezahlten Betrags (Kern pla_ls_open_interest), mit der letzten Rate angelegt
            dd = Float64[OF._days(v) for v in dca.dates]
            dp["extra"] = let x_ex = Float64[Float64(v) for v in vcat(Float64[amount, rate_m], Float64.(dca.invested), dd)],
                              o_ex = Vector{Float64}(undef, 1)
                SimLev.CAbi.check(SimLev.SLib.simlev_c_pla_ls_open_interest(x_ex, length(x_ex), Float64(length(dd)), Float64(cash_rate),
                                                                            Float64(months), o_ex, length(o_ex)))
                o_ex[1]
            end
            dca = _sim(wd, strategy, SL.RList("start_value" => rate_m, "dca" => dp, SL._sim_kv(dargs)...))
        end
        ix = SL.Withdrawal.result_index(ls)
        # Fonds-Wrapper: Anteilswert aus den inneren Spalten des Fensters (wie in simulation())
        navs = Dict{String,Tuple{Vector{Float64},Vector{Float64}}}()
        if !isempty(wraps)
            wf = SL._to_frame(w); wf.filled_attr = nothing
            sa = Dict(SL._strategy_pairs(strategy))
            for a in wraps
                nv = SL._wrapper_nav_calc(wf, SL._aget(sa[a], "wrapper"), get(sim_args, "splits", nothing),
                                          "Wrapper '$a'", "planning_lumpsum_vs_dca: Wrapper '$a'")
                navs[a] = (Float64[OF._days(v) for v in nv["date"]], Float64.(nv["nav"]))
            end
        end
        ixd = collect(Date, ix["date"]); ixv = OF._tofloat(ix["value"])
        k = findfirst(==(maximum(wd["date"])), ixd)
        assets = collect(keys(dca.report))
        rws = liq_frei && length(ixd) > k ? (k:length(ixd) - 1) : (k:length(ixd)); nd = length(dca.worth)
        # seit 1.7.0 im Kern (pla_ls_dca_end): Stückzahlen der Einmalanlage ab Zeile k konstant, dann hält das
        # DCA-Depot seine Stückzahlen (Summe über die Anlagen), sonst letzter DCA-Wert mal Indexentwicklung
        xs = Float64[]
        for a in assets
            append!(xs, Float64.(_rep_get(ls.report, a, "worth")[rws])); append!(xs, px(a, ixd[rws], navs))
        end
        for a in assets
            append!(xs, Float64[_rep_get(dca.report, a, "worth")[nd], px(a, [dca.dates[nd]], navs)[1], px(a, [ixd[end]], navs)[1],
                                _rep_get(dca.report, a, "money")[nd]])
        end
        append!(xs, Float64[dca.worth[end], ixv[end], ixv[k]])
        # seit 1.7.0: Liquidation mit Kosten (nicht frei) stets über die Näherung (die Stückzahlen der Einmalanlage
        # zeigen die Kosten am Horizont nicht; der Sparplan-Lauf liquidiert nicht)
        oe = let x_xs = Float64[Float64(v) for v in xs], o_de = Vector{Float64}(undef, 2)   # eigener Name: die Läufe teilen keine Variable
            SimLev.CAbi.check(SimLev.SLib.simlev_c_pla_ls_dca_end(x_xs, length(x_xs), Float64(length(assets)), Float64(length(rws)),
                Float64((get(sim_args, "liquidate", nothing) === true && !liq_frei) ? 1 : 0), o_de, length(o_de)))
            o_de
        end
        return (Float64(ls.worth[end]), oe[2], oe[1] == 1)
    end
    # seit 1.7.0: Hinweise und Warnungen der Läufe gesammelt, jeder Text einmal mit Anzahl (bis 1.6.6 verworfen)
    res = SL.RParallel.par_lapply(collect(zip(starts, s0)), s -> SL.DataPrep._lauf_sammeln(() -> run(s[1], s[2])), cores)
    ww = SL.DataPrep._laeufe_ausgeben(res)
    res = Any[o.v for o in res]
    lump = Float64[r[1] for r in res]; dcav = Float64[r[2] for r in res]
    # lump / dcav - 1 im Kern (pla_ratio)
    x_adv = Float64[Float64(v) for v in vcat(lump, dcav)]; adv = Vector{Float64}(undef, length(lump))
    SimLev.CAbi.check(SimLev.SLib.simlev_c_pla_ratio(x_adv, length(x_adv), 1.0, adv, length(adv)))
    tab = SL.RFrame("start" => starts, "lump_sum" => lump, "dca" => dcav, "advantage" => adv,
                    "exact" => Bool[r[3] for r in res]; class = ["SimLevLumpSum", "data.frame"])
    # seit 1.6.5: Fast-Gleichstand |advantage| <= 1e-12 (Regel _near_eq) weder vorn noch
    # hinten
    SL.attrs(tab)["summary"] = _ls_summary(adv)
    SL.attrs(tab)["settings"] = SL.RList("amount" => amount, "months" => months, "horizon" => horizon)
    ww === nothing || (SL.attrs(tab)["warnings"] = ww)
    return tab
end

"Kennzahlen von planning_lumpsum_vs_dca aus den Vorsprüngen (R `.ls_summary`; seit 1.6.5 eigene Funktion)."
function _ls_summary(adv)
    # seit 1.7.0 im Kern (kon_ls_summary; Gleichstand wie _near_eq mit 1e-12)
    adv = Float64[Float64(z) for z in adv]
    o = Vector{Float64}(undef, 6)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_kon_ls_summary(adv, length(adv), Float64(length(adv)), 1e-12, o, length(o)))
    o[6] != 0 && error("missing value where TRUE/FALSE needed")
    return SL.RVector(o[1:5]; names = ["win_rate", "mean_advantage", "median_advantage", "mlsa", "mlsd"])
end

"""
    print(x)                    # x::SimLevLumpSum

Ausgabe einer Tabelle aus `planning_lumpsum_vs_dca()`: Zahl der Starttermine, Betrag, Monatsraten und Horizont, der
Anteil der Starttermine, an denen die Einmalanlage vorn liegt, Mittel und Median des Vorsprungs sowie MLSA und MLSD
in Prozent; die Kennzahlen kommen aus den vorhandenen Zeilen.
"""
function _print_lumpsum(io::IO, x)
    # seit 1.6.5: Kennzahlen aus den vorhandenen Zeilen (bis 1.6.4 aus dem Attribut der ganzen Tabelle, auch
    # für rows(x, 1:3)); für das ungeteilte Ergebnis dieselben Werte
    s = _ls_summary(x["advantage"]); st = SL.attrs(x)["settings"]
    # seit 1.6.5: Betrag unter 1 mit %.15g
    amt = Float64(st["amount"]) < 1 ? OF._spf("%.15g", Float64(st["amount"])) :
          SL.RFmt.formatC(st["amount"]; format = "f", digits = 0, big_mark = " ")
    amt = amt isa AbstractString ? String(amt) : String(first(amt))
    print(io, OF._spf("Lump Sum vs. DCA: %d Starttermine, %s in %d Monatsraten, Horizont %g Jahre\n",
                      SL.nrow(x), amt, st["months"], Float64(st["horizon"])))
    print(io, OF._spf("  Einmalanlage vorn:          %.1f %% der Starttermine\n", 100 * s["win_rate"]))
    print(io, OF._spf("  Vorsprung Mittel / Median:  %+.2f %% / %+.2f %%\n", 100 * s["mean_advantage"], 100 * s["median_advantage"]))
    print(io, OF._spf("  MLSA (wenn vorn):           %+.2f %%\n", 100 * s["mlsa"]))
    print(io, OF._spf("  MLSD (wenn hinten):         %+.2f %%\n", 100 * s["mlsd"]))
    nothing
end
