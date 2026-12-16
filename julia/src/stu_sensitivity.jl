# Sensitivity – Gegenstück zu r/R/stu_sensitivity.R und python/simlev/_stu_sensitivity.py
#
#  sensitivity_grid()         beliebige simulation()-Argumente im Raster
#  sensitivity_rebalancing()  Rebalancing-Frequenz, Versatz und Bänder
#  planning_lumpsum_vs_dca()           Einmalanlage gegen gestreckten Einstieg
#  series_leverage()         Hebelreihe aus einem Index (MSCI-Formel)
#  sensitivity_leverage()     Kennzahlen über den Hebel, optimaler Hebel

_metrics(m) = m === nothing ? SL.Bootstrap.bootstrap_study_metrics : m

# Einheitliche Eingabeprüfung (seit 1.6.4, R: .sens_check_sim, .sens_check_common, .lev_check): data und strategy, die
# an simulation() gehen, früh mit dessen Meldungen; data nur als RFrame (vorher NamedTuple/Dict
# umgewandelt); sim_args als Liste, metrics als Funktion (nothing = Standard), cores ganze Zahl >= 1.
function _sens_check_sim(data, strategy)
    (data isa SL.RFrame || data isa SL._Frame) ||
        SL.chk_stop("a.m_sim_check_inputs", SL.chk_msg("tabelle.formen"))
    _e2_check_strategy(strategy)
    return nothing
end
"strategy wie simulation(): nicht leer, alle Assets benannt; gleiche Meldungen (R: .e2_check_strategy)."
function _e2_check_strategy(strategy)
    (strategy === nothing || (applicable(length, strategy) && length(strategy) == 0)) &&
        SL.chk_stop("a.m_sim_check_inputs_2")
    (!SL._is_mapping(strategy) || any(p -> isempty(p.first), SL._kvpairs(strategy))) &&
        SL.chk_stop("a.m_sim_check_inputs_3")
    return nothing
end
function _sens_check_common(fn, sim_args, cores; metrics = nothing, check_metrics::Bool = true)
    SL.Bootstrap._is_listlike(sim_args) || SL.chk_stop("liste", fn, "sim_args")
    check_metrics && metrics !== nothing && !(metrics isa Function) && SL.chk_stop("e2.funktion", fn, "metrics")
    return SL.chk_cores(cores, fn)   # seit 1.6.4 höchstens Zahl der Prozessoren, mit Hinweis
end

_lev_k0(data, rate) = something(findfirst(!isnan, _lev_rate(data, rate)), 1)

# Fehlgeschlagene Läufe der Studien (seit 1.6.5; R `.sens_failed`): alle fehlgeschlagen = Fehler,
# sonst Warnung mit Anzahl und Meldungen
function _sens_failed(fn, err, n)
    txt = _table_msg(err)
    length(err) == n && SL.chk_stop("b2b.alle_fehl", fn, n, txt)
    isempty(err) || @warn SL.chk_msg("b2b.teil_fehl", fn, length(err), n, txt)
    nothing
end

"`table(errs)` als Text `<msg> (<n> x); ...` (Namen sortiert wie R, Kollation `RStats.str_collate`)."
function _table_msg(errs)
    cnt = Dict{String,Int}()
    for e in errs
        OF._isna(e) && continue
        cnt[e] = get(cnt, e, 0) + 1
    end
    return join(["$k ($(cnt[k]) x)" for k in sort(collect(keys(cnt)); alg = MergeSort, lt = SimLev.RStats.r_isless)], "; ")
end

_is_listval(v) = v isa AbstractVector && !(v isa AbstractString)
"Zelle `i` einer Rasterspalte (Listen-Spalte: das Element; R: Länge 1 = Skalar)."
_cell(col, i) = (v = col[i]; v isa SL.RVector ? v.values : v)

"`expand.grid(grid)` bzw. data.frame unverändert."
function _grid_frame(grid)
    grid isa SL.RFrame && return grid
    kv = OF._kv(grid)
    return PS._expand_grid(String[p.first for p in kv], Any[_is_listval(p.second) ? collect(p.second) : [p.second] for p in kv])
end

# Bausteinspalte von sensitivity_grid() als Kurztext (seit 1.7.1; bis 1.7.0 blieb das Objekt in der Spalte): Name des
# Erzeugers und in Klammern die Felder, deren Text von dem des Standardbausteins abweicht (Erzeuger ohne Argumente;
# mit Pflichtargumenten der Erzeuger mit den Pflichtfeldern des Bausteins, die dann immer erscheinen), als
# feld=wert, mit ", " getrennt, in der Reihenfolge der Felder. Gleiche Regel in R und Python.
const _GRID_ERZEUGER = Dict("SimLevSimCosts" => "sim_costs", "SimLevDcaPlan" => "dca_plan",
                            "SimLevRebalancePlan" => "rebalance_plan", "SimLevSplitRule" => "split_rule",
                            "SimLevTaxProfile" => "tax_profile", "SimLevIncomeRate" => "income_rate",
                            "SimLevIncomeTariff" => "income_tariff", "SimLevHarvestRule" => "harvest_rule")
const _GRID_PFLICHT = Dict("dca_plan" => ["value", "span"], "split_rule" => ["thresh"], "income_rate" => ["marginal_rate"],
                           "income_tariff" => ["taxable_income"])

"Erzeuger eines Bausteins (`nothing`, wenn `x` kein Baustein ist; R: `.grid_baustein`)."
_grid_baustein(x) = x isa SL.RList && !isempty(x.class) ? get(_GRID_ERZEUGER, x.class[1], nothing) : nothing

"""Text eines Feldwerts (R: `.grid_wert`): Zahlen wie `as.character()`, Texte in doppelten Anführungszeichen (mit \\"
und \\\\), TRUE/FALSE, NA, NULL, Datum als Text "JJJJ-MM-TT", Vektoren und Listen als c(a, b) (mit Namen c(name=a)),
ein Element ohne Namen als dieses Element, ein Baustein geschachtelt, ein Tarif als tax_tariff(file="<Dateiname>")."""
function _grid_wert(v)
    @nospecialize
    v === nothing && return "NULL"
    _grid_baustein(v) === nothing || return _grid_kurztext(v)
    v isa SL.RList && SL.inherits(v, "SimLevTaxTariff") && return "tax_tariff(file=" * _grid_wert(basename(string(v["file"]))) * ")"
    ismissing(v) && return "NA"
    if v isa Dates.DateTime
        v = Dates.format(v, Dates.Time(v) == Dates.Time(0) ? "yyyy-mm-dd" : "yyyy-mm-dd HH:MM:SS")
    elseif v isa Dates.Date
        v = Dates.format(v, "yyyy-mm-dd")
    end
    v isa SL.RFrame && (v = Pair{String,Any}[k => v[k] for k in names(v)])
    v isa SL.RVector && (v = v.names === nothing ? v.values : Pair{String,Any}[v.names[i] => v.values[i] for i in eachindex(v.values)])
    if v isa Union{NamedTuple,AbstractDict,AbstractVector{<:Pair}}
        kv = v isa NamedTuple ? Pair{String,Any}[string(k) => e for (k, e) in pairs(v)] : Pair{String,Any}[string(p.first) => p.second for p in v]
        return "c(" * join([p.first * "=" * _grid_wert(p.second) for p in kv], ", ") * ")"
    end
    if v isa Union{AbstractArray,Tuple}
        length(v) == 1 && return _grid_wert(first(v))
        return "c(" * join([_grid_wert(e) for e in v], ", ") * ")"
    end
    v isa Symbol && (v = string(v))
    v isa AbstractString && return "\"" * replace(String(v), "\\" => "\\\\", "\"" => "\\\"") * "\""
    v isa Bool && return v ? "TRUE" : "FALSE"
    s = SL.RFmt.as_character(v)
    return s isa AbstractString ? String(s) : "NA"
end

"Kurztext eines Bausteins, \"\" für `nothing` (R: `.grid_kurztext`)."
function _grid_kurztext(x)
    @nospecialize
    x === nothing && return ""
    e = _grid_baustein(x)
    pf = get(_GRID_PFLICHT, e, String[])
    std = Base.CoreLogging.with_logger(Base.CoreLogging.NullLogger()) do
        getfield(SL, Symbol(e))(; (Symbol(k) => x[k] for k in pf)...)
    end
    teile = String[]
    for (k, v) in x
        w = _grid_wert(v)
        (k in pf || !haskey(std, k) || w != _grid_wert(std[k])) && push!(teile, k * "=" * w)
    end
    return e * "(" * join(teile, ", ") * ")"
end

# ═════════════════════════════════════════════════════════════════════════════
# sensitivity_grid
# ═════════════════════════════════════════════════════════════════════════════

"""
    sensitivity_grid(data, strategy, grid; sim_args = nothing, metrics = nothing,
                     keep_results = false, cores = "auto")

`simulation` über ein Parameterraster.

Ruft `simulation()` für jede Kombination von `grid` auf denselben Daten und derselben Strategie auf und
sammelt die Kennzahlen in einem Tabelle (RFrame) (eine Zeile je Lauf). Grundlage der speziellen Studien in
diesem Abschnitt (`sensitivity_rebalancing()`, `sensitivity_leverage()`).

# Argumente
- `data`, `strategy`: Wie in `simulation()`: Tabelle (RFrame) mit Spalte `date` und Kursspalten (Niveaus) bzw.
  Strategie aus `create_strategy()`.
- `grid`: Benannte Liste von Argumentwerten für `simulation()`; alle Kombinationen werden gerechnet. Parameter
  der Bausteine werden mit Pfad `"<Baustein>.<Parameter>"` angesprochen, z. B. `(rebalance.unit = ["month",
  "year"], rebalance.thresh = [5, 10])`, `"dca.value"`, `"tax.rate"`, `"tax.church_tax"`; Teilbausteine von
  `tax_profile()` mit drei Teilen (`"tax.income.marginal_rate"`, `"tax.income.taxable_income"`,
  `"tax.harvest.day"`). Ein Pfad baut den Baustein für jeden Lauf neu: Grundwerte aus dem gleichnamigen
  Baustein in `sim_args` (ohne ihn die Standardwerte des Konstruktors, z. B. `dca_plan(value, span)` braucht
  dann beide Pfade); mehrere Pfade eines Bausteins gelten zusammen. Ohne Punkt sind es Argumente von
  `simulation()` (`start_value`, `risk_free`, `fractions`, `liquidate`, `details` oder ein ganzer Baustein als
  Listen-Spalte, z. B. `["tax" => [tax_profile(), tax_profile(church_tax = 9)]]`; seit 1.7.1 auch ein einzelner
  Baustein ohne Liste, `["tax" => tax_profile()]`, ein Rasterpunkt wie die Liste mit einem Element). Unbekannte Pfade und die alten Einzelargumente (z. B. `balance_unit`) ergeben einen Fehler
  mit den möglichen Bausteinen und Parametern. Alternativ ein Tabelle (RFrame) mit einer Zeile je Lauf.
  Listen-Spalten (z. B. `splits.thresh`) sind erlaubt. `NA` lässt das Argument weg (Standardwert bzw. Wert aus
  `sim_args`).
  Seit 1.6.4 geprüft: benannte Liste oder data.frame ohne Faktorspalten.
- `sim_args`: Benannte Liste gemeinsamer Argumente für alle Läufe (Standard `()`); Werte aus `grid` haben
  Vorrang. Argumente von `simulation()` außer `data` und `strategy`, also auch Bausteine (z. B. `dca =
  dca_plan(100, 1)`, `tax = tax_profile()`) und Pfade zu Parametern der Bausteine (`"dca.value"`, siehe
  `sensitivity_grid`). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B. `dca_value`) ergeben einen
  Fehler, der den Baustein nennt.
- `metrics`: Funktion `SimLevResult -> benannter numerischer Vektor` (Standard `bootstrap_study_metrics()`).
  Seit 1.6.4 müssen die Namen der Kennzahlen eindeutig und nicht leer sein und dürfen keiner festen Spalte des
  Ergebnisses gleichen (sonst Fehler nach dem Rechnen).
- `keep_results`: Logisch (Standard `false`): Ergebnisse der Läufe zusätzlich als Attribut `results`
  zurückgeben.
  Seit 1.6.4 nur TRUE oder FALSE.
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

# Rückgabe
Tabelle (RFrame): Rasterspalten (Listen-Spalten als Text "a/b"; seit 1.7.1 eine Spalte mit Bausteinen als Kurztext,
in R, Python und Julia gleich: Name des Erzeugers und in Klammern die Felder, deren Wert vom Standardbaustein abweicht
(Erzeuger ohne Argumente; bei Pflichtargumenten stehen diese immer im Text), als `feld=wert` in der Reihenfolge der
Felder, z. B. `"tax_profile()"`, `"tax_profile(church_tax=9)"`, `"sim_costs(order_fee=5)"`,
`"split_rule(thresh=c(20, 110))"`; ohne Baustein `""`; bis 1.7.0 das Objekt), die Kennzahlen aus `metrics` (bei
`bootstrap_study_metrics()` z. B. `cagr` als Anteil; mit Sparplan geldgewichtet, XIRR) und, falls ein Lauf
fehlschlug, eine Spalte `error` (Fehlermeldung, Kennzahlen dann `NA`); schlagen alle Läufe fehl, ein Fehler
mit den Meldungen der Läufe. Bei `keep_results = true` Attribut `results` (Liste der `SimLevResult`).

Warnungen und Hinweise der einzelnen Läufe (z. B. von `simulation()`) erscheinen seit 1.7.0 nach der Studie je Text
einmal, bei mehreren Läufen mit der Anzahl (z. B. „(3-mal)“); die Warnungen stehen zusätzlich im Attribut `warnings`
(Tabelle mit `warning` und `count`, `SimLev.attrs(x)["warnings"]`; fehlt ohne Warnung).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1500
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["A"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["B"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.004 .* randn(rng, n))
st = create_strategy(A = asset_config("etf"; share = 0.6), B = asset_config("etf"; share = 0.4))
g = sensitivity_grid(d, st, ("rebalance.unit" => ["month", "year"],); sim_args = (rebalance = rebalance_plan(1),))
println(g)
```
"""
SimLev.@study function sensitivity_grid(data, strategy, grid; sim_args = nothing, metrics = nothing, keep_results = false,
                          cores = "auto")
    @nospecialize   # seit 1.6.3: ein Rumpf für alle Typen der Schlüsselwörter (Übersetzung je Aufrufform entfällt)
    _sens_check_sim(data, strategy)
    # grid: RFrame oder benannte Liste (R nannte unbenannte Elemente "Var1"); seit 1.6.4
    # seit 1.6.5: Tupel von Paaren wie im Beispiel wieder erlaubt (seit 1.6.4 abgelehnt)
    grid isa Tuple && !isempty(grid) && all(p -> p isa Pair, grid) && (grid = collect(Pair, grid))
    # seit 1.6.5: ein Dict mit mehreren Einträgen gibt eine Warnung (Reihenfolge der Hash-Tabelle)
    grid isa Base.Dict && SL.DeepAnalysis._list_items(grid; fn = "sensitivity_grid")
    gn = grid isa SL.RFrame ? names(grid) : grid isa Union{SL.RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}} ?
         SL.Bootstrap._names(grid) : nothing
    (gn !== nothing && (grid isa SL.RFrame || (!isempty(gn) && all(k -> k isa AbstractString && !isempty(k), gn)))) ||
        SL.chk_stop("e2.benannt", "sensitivity_grid", "grid")
    length(unique(gn)) == length(gn) || SL.chk_stop("e2.doppelt", "sensitivity_grid", "grid")
    if grid isa SL.RFrame
        for k in gn; SL.chk_col_nofactor(grid, k, "sensitivity_grid"); end
    else
        for (k, v) in zip(gn, SL.Bootstrap._values(grid))
            v isa SL.RFmt.RFactor && SL.chk_stop("faktor", "sensitivity_grid", "grid\$" * k)
        end
    end
    cores = _sens_check_common("sensitivity_grid", sim_args, cores; metrics = metrics)
    sim_args = SL.Bootstrap._e2_sim_args(sim_args)
    keep_results = SL.chk_bool1(keep_results, "sensitivity_grid", "keep_results")
    metrics = _metrics(metrics)
    design = _grid_frame(grid)
    SL.nrow(design) == 0 && SL.chk_stop("rs.raster_leer", "sensitivity_grid")
    SL._sim_check_names(names(design), "sensitivity_grid")   # Argumente von simulation() bzw. Pfade wie "dca.value"
    sim_args = SL._sim_args_set(SL.RList(), sim_args, "sensitivity_grid")
    function run(i)
        a = SL.RList()
        for k in names(design)
            v = _cell(design[k], i)
            _is_na_scalar(v) || (a[k] = v)
        end
        res = try
            _sim(data, strategy, SL._sim_args_set(sim_args, a, "sensitivity_grid"))
        catch e
            e isa InterruptException && rethrow()
            return (m = nothing, err = OF._cond_msg(e), res = nothing)
        end
        return (m = PS._e2_pairs(metrics(res)), err = missing, res = keep_results ? res : nothing)
    end
    out = SL.RParallel.par_lapply(1:SL.nrow(design), i -> SL.DataPrep._lauf_sammeln(() -> run(i)), cores)
    ww = SL.DataPrep._laeufe_ausgeben(out)
    out = Any[o.v for o in out]
    okm = [o.m for o in out if o.m !== nothing]
    isempty(okm) && _sens_failed("sensitivity_grid", Any[o.err for o in out], length(out))   # Fehler (Tabelle seit 1.6.5)
    # seit 1.6.4 (wie bootstrap_study): Namen der Kennzahlen eindeutig, nicht leer und keine
    # Spalte des Rasters bzw. error; geprüft nach dem Rechnen, bei jedem cores gleich (R: gleiche Prüfung)
    for m in okm
        SL.chk_kennzahlen(m[1], length(m[2]), vcat(String[string(k) for k in names(design)], "error"), "sensitivity_grid")
    end
    mnames = okm[1][1]
    tab = SL.RFrame()
    for k in names(design)
        col = design[k]
        # seit 1.7.1 eine Spalte mit Bausteinen als Kurztext (_grid_kurztext; ohne Baustein ""), bis 1.7.0 das Objekt
        if any(v -> _grid_baustein(v) !== nothing, col)
            col = Any[v === nothing || _grid_baustein(v) !== nothing ? _grid_kurztext(v) : v for v in col]
            all(v -> v isa String, col) && (col = String[v for v in col])
        elseif any(_is_listval, col)
            # ein fehlendes Element (missing) als "NA" wie in R paste()
            na_chr(e) = e === missing ? "NA" : OF._as_chr(e)
            col = String[_is_listval(v) ? join([na_chr(e) for e in v], "/") : na_chr(v) for v in col]
        end
        tab = _addcol(tab, k, col, SL.nrow(design))
    end
    for (j, k) in enumerate(mnames)
        tab = _addcol(tab, k, Float64[o.m === nothing ? NA : (p = findfirst(==(k), o.m[1]); p === nothing ? NA : o.m[2][p]) for o in out],
                      SL.nrow(design))
    end
    errs = Union{Missing,String}[o.err for o in out]
    all(ismissing, errs) || (tab["error"] = errs)
    keep_results && (SL.attrs(tab)["results"] = Any[o.res for o in out])
    ww === nothing || (SL.attrs(tab)["warnings"] = ww)
    return tab
end
_addcol(tab::SL.RFrame, k, col, n) = SL.ncol(tab) == 0 ? SL.RFrame(k => col; nrow = n) : (tab[k] = col; tab)

# ═════════════════════════════════════════════════════════════════════════════
# Rebalancing
# ═════════════════════════════════════════════════════════════════════════════

const _FREQ = ["monthly" => ("month", 1), "bimonthly" => ("month", 2), "quarterly" => ("quarter", 1),
               "four_monthly" => ("month", 4), "semiannual" => ("month", 6), "yearly" => ("year", 1)]

_num_of(x) = x isa AbstractString ? parse(Float64, x) : Float64(x)
_isna_lgl(v) = v === missing || v === nothing      # logisches NA (R: NA)

"""
    sensitivity_rebalancing(data, strategy; frequencies = (monthly … yearly), offsets = nothing,
                            bands = missing, band_type = "absolute", include_none = true,
                            sim_args = nothing, metrics = nothing, cores = "auto")

Rebalancing-Sensitivität.

Vergleicht Rebalancing-Frequenzen, Versatz vor dem Periodenende und Toleranzbänder (absolut oder relativ) für
eine Strategie, wie die Rebalancing-Sensitivity von testfol.io. Jede Kombination aus `frequencies`, `offsets`
und `bands` wird mit `simulation()` (`rebalance = rebalance_plan(...)`) gerechnet. Bänder werden an den
Kalenderterminen der jeweiligen Frequenz geprüft. Termine an Tagen ohne Handel (bei
Handelstagsdaten z. B. Wochenenden) gelten wie in `simulation()` am nächsten Handelstag (am Monatsende am vorigen);
handelt eine Anlage am Termin nicht, handelt sie an ihrem nächsten eigenen Handelstag.

# Argumente
- `data`, `strategy`: Wie in `simulation()`: Tabelle (RFrame) mit Spalte `date` und Kursspalten (Niveaus) bzw.
  Strategie aus `create_strategy()`.
- `frequencies`: Benannte Liste von `[unit, span]` mit `unit` "month", "quarter" oder "year" und `span` =
  Anzahl Einheiten zwischen den Terminen (`unit` und `span` von `rebalance_plan()`). Standard: monatlich,
  zweimonatlich, quartalsweise, viermonatlich, halbjährlich, jährlich (Namen monthly, bimonthly, quarterly,
  four_monthly, semiannual, yearly).
  Seit 1.6.4 geprüft: benannte Liste, je Eintrag Einheit und Abstand; seit 1.6.5 auch die Werte (Einheit aus
  den drei Namen, Abstand ganze Zahl ≥ 1 bis zur Obergrenze von `rebalance_plan()`).
- `offsets`: Numerischer Vektor: Kalendertage vor dem Ende des Monats, Dreimonatsblocks bzw. Jahres, in dem
  der Termin liegt (0 = letzter Tag; `rebalance_plan(anchor = "end", days = offset + 1)`). Ganze Zahlen von 0 bis 30, da `days` nur 1 bis 31 annimmt (sonst Fehler). `nothing`
  (Standard) rebalanciert am Periodenanfang.
  Seit 1.6.4 ganze Zahlen ≥ 0.
- `bands`: Toleranzbänder in Prozent (5 = 5 Prozent); `NA` (Standard) = an jedem Termin rebalancieren. Mehrere
  Werte, auch gemischt mit `NA`, sind möglich.
  Seit 1.6.4 Werte ≥ 0 oder NA.
- `band_type`: "absolute" (Standard; Prozentpunkte Abweichung vom Zielgewicht) oder "relative" (Prozent des
  Zielgewichts), siehe `thresh_type` von `rebalance_plan()`.
- `include_none`: Logisch (Standard `true`): zusätzlich einen Lauf ohne Rebalancing (Zeile `frequency =
  "none"`).
  Seit 1.6.4 nur TRUE oder FALSE.
- `sim_args`: Benannte Liste gemeinsamer Argumente für alle Läufe (Standard `()`): Argumente von
  `simulation()` außer `data` und `strategy`, also auch Bausteine (z. B. `dca = dca_plan(100, 1)`, `tax =
  tax_profile()`) und Pfade zu Parametern der Bausteine (`"dca.value"`, siehe `sensitivity_grid`). Alte
  Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B. `dca_value`) ergeben einen Fehler, der den Baustein
  nennt. Ein `rebalance = rebalance_plan(...)` in `sim_args` liefert die Grundwerte (z. B. `start`,
  `event_col`); Frequenz, Versatz und Band setzt die Funktion je Lauf über die Pfade `"rebalance.unit"`,
  `"rebalance.span"`, `"rebalance.anchor"`, `"rebalance.days"`, `"rebalance.thresh"` und
  `"rebalance.thresh_type"`; der Lauf ohne Rebalancing setzt `rebalance = nothing`.
- `metrics`: Funktion `SimLevResult -> benannter numerischer Vektor` (Standard `bootstrap_study_metrics()`).
  Seit 1.6.4 müssen die Namen der Kennzahlen eindeutig und nicht leer sein und dürfen keiner festen Spalte des
  Ergebnisses gleichen (sonst Fehler nach dem Rechnen).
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

# Rückgabe
Tabelle (RFrame) der Klasse `SimLevSensitivity` mit den Spalten `frequency`, `offset`, `band`, `band_type` und
den Kennzahlen aus `metrics`; fehlgeschlagene Läufe fehlen (seit 1.6.5 mit einer Warnung mit Anzahl und
Meldungen; schlagen alle fehl, ein Fehler). Attribut `kind = "rebalancing"`. Ausgabe und
Grafik über `print()` und `plot()`. Mit Sparplan (`sim_args`) ist `cagr` geldgewichtet (XIRR); `print()` weist
darauf hin.

Warnungen und Hinweise der einzelnen Läufe (z. B. von `simulation()`) erscheinen seit 1.7.0 nach der Studie je Text
einmal, bei mehreren Läufen mit der Anzahl (z. B. „(3-mal)“); die Warnungen stehen zusätzlich im Attribut `warnings`
(Tabelle mit `warning` und `count`, `SimLev.attrs(x)["warnings"]`; fehlt ohne Warnung).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1500
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["A"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["B"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.004 .* randn(rng, n))
st = create_strategy(A = asset_config("etf"; share = 0.6), B = asset_config("etf"; share = 0.4))
println(sensitivity_rebalancing(d, st; frequencies = (monthly = ["month", 1], yearly = ["year", 1]),
                                bands = [missing, 5]))
```
"""
SimLev.@study function sensitivity_rebalancing(data, strategy; frequencies = nothing, offsets = nothing, bands = missing,
                                 band_type = nothing, include_none = true, sim_args = nothing, metrics = nothing,
                                 cores = "auto")
    SimLev.DataPrep._e5_match_arg(band_type, ("absolute", "relative"), "sensitivity_rebalancing", "band_type")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    band_type = OF._match_arg(band_type, ("absolute", "relative"))
    fn = "sensitivity_rebalancing"
    _sens_check_sim(data, strategy)
    if frequencies !== nothing
        frequencies isa Tuple && !isempty(frequencies) && all(p -> p isa Pair, frequencies) &&
            (frequencies = collect(Pair, frequencies))   # seit 1.6.5 wie grid
        frequencies isa Base.Dict && SL.DeepAnalysis._list_items(frequencies; fn = fn)   # seit 1.6.5
        fnm = frequencies isa Union{SL.RList,NamedTuple,AbstractDict,AbstractVector{<:Pair}} ? SL.Bootstrap._names(frequencies) : nothing
        (fnm !== nothing && !isempty(fnm) && all(k -> k isa AbstractString && !isempty(k), fnm)) || SL.chk_stop("e2.benannt", fn, "frequencies")
        for (k, f) in zip(fnm, SL.Bootstrap._values(frequencies))
            (f isa Union{AbstractVector,Tuple} && length(f) == 2) || SL.chk_stop("e2.frequenz", fn, k)
        end
        # seit 1.6.5: Einheit und Abstand vorab (bis 1.6.4 fehlten solche Läufe still
        # bzw. Rohfehler "cannot parse")
        for (k, f) in zip(fnm, SL.Bootstrap._values(frequencies))
            u = collect(f)[1]; spv = collect(f)[2]
            uok = u isa AbstractString && u in ("month", "quarter", "year")
            hi = uok ? SL._blk_span_max(u) : 2147483647
            sp = spv isa Real && !(spv isa Bool) ? Float64(spv) :
                 spv isa AbstractString ? something(tryparse(Float64, strip(spv)), NaN) : NaN
            (uok && isfinite(sp) && sp == trunc(sp) && sp >= 1 && sp <= hi) || SL.chk_stop("b2b.frequenz_wert", fn, k, SL.chk_fmt(hi))
        end
    end
    if offsets !== nothing
        ov = PS._vec(offsets)
        (!isempty(ov) && all(z -> z isa Real && !(z isa Bool) && isfinite(z) && z == trunc(z) && z >= 0, ov)) ||
            SL.chk_stop("ganz_vektor", fn, "offsets", SL.chk_range_text(0))
    end
    bv = PS._vec(bands)
    (!isempty(bv) && all(z -> OF._isna(z) || (z isa Real && !(z isa Bool) && isfinite(z) && z >= 0), bv)) ||
        SL.chk_stop("e2.zahlen_na", fn, "bands", SL.chk_range_text(0))
    include_none = SL.chk_bool1(include_none, fn, "include_none")
    cores = _sens_check_common(fn, sim_args, cores; metrics = metrics)
    sim_args = SL.Bootstrap._e2_sim_args(sim_args)
    frequencies = frequencies === nothing ? _FREQ : OF._kv(frequencies)
    sim_args = SL._sim_args_set(SL.RList(), sim_args, "sensitivity_rebalancing")
    metrics = _metrics(metrics)
    offs = offsets === nothing ? Any[missing] : Any[e for e in PS._vec(offsets)]
    bnds = Any[e for e in PS._vec(bands)]
    rows = Vector{Any}()
    for (fn, f) in frequencies
        f = collect(f)
        for off in offs, b in bnds
            # Rebalancing über Pfade: weitere Angaben eines rebalance_plan() aus sim_args bleiben erhalten
            a = SL.RList("rebalance.unit" => String(string(f[1])), "rebalance.span" => _num_of(f[2]),
                         "rebalance.thresh_type" => band_type)
            if !OF._isna(off)
                a["rebalance.anchor"] = "end"; a["rebalance.days"] = off + 1
            end
            OF._isna(b) || (a["rebalance.thresh"] = b)
            push!(rows, (label = (fn, off, b, band_type), args = a))
        end
    end
    include_none && push!(rows, (label = ("none", missing, missing, missing), args = SL.RList("rebalance" => nothing)))
    function run(i)
        res = try
            _sim(data, strategy, SL._sim_args_set(sim_args, rows[i].args, "sensitivity_rebalancing"))
        catch e
            e isa InterruptException && rethrow()
            return OF._cond_msg(e)
        end
        return PS._e2_pairs(metrics(res))
    end
    out = SL.RParallel.par_lapply(1:length(rows), i -> SL.DataPrep._lauf_sammeln(() -> run(i)), cores)   # seit 1.7.0
    ww = SL.DataPrep._laeufe_ausgeben(out)
    out = Any[o.v for o in out]
    ok = [!(o isa AbstractString) for o in out]
    # seit 1.6.5 (b): einzelne fehlgeschlagene Läufe mit Warnung (bis 1.6.4 fehlten sie still)
    _sens_failed("sensitivity_rebalancing", Any[o for o in out if o isa AbstractString], length(out))
    good = out[ok]; lab = [r.label for r in rows[ok]]
    # seit 1.6.4: Namen der Kennzahlen eindeutig, nicht leer und keine feste Spalte
    for g in good
        SL.chk_kennzahlen(g[1], length(g[2]), ["frequency", "offset", "band", "band_type"], "sensitivity_rebalancing")
    end
    mnames = good[1][1]
    n = length(good)
    tab = SL.RFrame("frequency" => String[l[1] for l in lab],
                    "offset" => _lblcol([l[2] for l in lab]), "band" => _lblcol([l[3] for l in lab]),
                    "band_type" => Union{Missing,String}[l[4] for l in lab]; class = ["SimLevSensitivity", "data.frame"])
    for (j, k) in enumerate(mnames)
        tab[k] = Float64[g[2][j] for g in good]
    end
    SL.attrs(tab)["kind"] = "rebalancing"
    ww === nothing || (SL.attrs(tab)["warnings"] = ww)
    return tab
end
"Beschriftungsspalte: nur logische NA → logisch, sonst numerisch mit NA."
_lblcol(v) = all(_isna_lgl, v) ? Union{Missing,Bool}[missing for _ in v] : Float64[OF._f64(e) for e in v]

"""
    sensitivity_leverage(data, index; leverages = 0.5:0.25:4, rate = 0, expense = 0, spread = 0,
                         strategy = nothing, sim_args = nothing, metrics = nothing, cores = "auto")

Kennzahlen über den Hebel.

Erzeugt für jeden Hebel eine Reihe mit `series_leverage()`, simuliert sie als Buy-and-Hold (oder mit einer
eigenen Strategie für das Asset `"LEV"`) und bestimmt den Hebel mit der höchsten CAGR bzw. Sharpe Ratio, wie
die LETF-Analyse von testfol.io. An `simulation()` wird ein Tabelle (RFrame) mit den Spalten `date` und `LEV`
übergeben, seit 1.6.5 dazu alle übrigen Spalten von `data` (Signal- und Ereignisspalten einer eigenen Strategie).

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` und der Indexspalte.
  Seit 1.6.5 geprüft wie in `series_leverage`; eine Spalte `LEV` ist ein Fehler.
- `index`: Spaltenname des Index (Niveau, nicht Rendite; Lücken werden mit dem letzten Wert gefüllt).
- `leverages`: Numerischer Vektor der zu prüfenden Hebel (Standard `seq(0.5, 4, by = 0.25)`).
  Seit 1.6.4 endliche Zahlen.
- `rate`: Finanzierungszins in Prozent p. a. (Standard 0): Skalar, Spaltenname, Vektor der Länge `nrow(data)`,
  `data.frame(date, value)` oder benannter Vektor mit Datumsnamen.
  Seit 1.7.0 gilt der Zins erst ab seinem ersten Datum bzw. Wert (kein Rückwärtsfüllen, Hinweis); die Läufe
  beginnen in der ersten Zeile mit Zins.
- `expense`: TER in Prozent p. a. (Standard 0).
- `spread`: Spread auf den finanzierten bzw. leerverkauften Anteil m(L) in Prozent p. a. (Standard 0).
- `strategy`: Optional Strategie mit dem Asset `"LEV"`; `nothing` (Standard) = Buy-and-Hold-ETF mit 30 Prozent
  Teilfreistellung (`asset_config("etf", "bnh", partial_exemption = 30)`).
  Seit 1.6.5 muss eine eigene Strategie das Asset `"LEV"` enthalten (sonst Fehler).
- `sim_args`: Benannte Liste gemeinsamer Argumente für alle Läufe (Standard `()`): Argumente von
  `simulation()` außer `data` und `strategy`, also auch Bausteine (z. B. `dca = dca_plan(100, 1)`, `tax =
  tax_profile()`) und Pfade zu Parametern der Bausteine (`"dca.value"`, siehe `sensitivity_grid`). Alte
  Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B. `dca_value`) ergeben einen Fehler, der den Baustein
  nennt.
- `metrics`: Funktion `SimLevResult -> benannter numerischer Vektor` (Standard `bootstrap_study_metrics()`).
  Seit 1.6.4 müssen die Namen der Kennzahlen eindeutig und nicht leer sein und dürfen keiner festen Spalte des
  Ergebnisses gleichen (sonst Fehler nach dem Rechnen).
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

# Rückgabe
Tabelle (RFrame) der Klasse `SimLevSensitivity` mit `leverage` und den Kennzahlen aus `metrics`
(fehlgeschlagene Läufe fehlen; seit 1.6.5 mit Warnung und Attribut `failed`, Tabelle mit `leverage` und
`error`; schlagen alle fehl, ein Fehler); Attribut `optimal` (benannter Vektor `cagr`, `sharpe`: Hebel mit
maximaler CAGR bzw. Sharpe Ratio; seit 1.6.4 NA ohne diese Kennzahl bzw. ohne Wert; seit 1.6.5 NA mit Hinweis,
wenn mehrere Hebel mit dem besten Wert gleichauf liegen, Abstand höchstens 1e-12 mal das Größere aus 1 und den Beträgen der Werte, z. B. die Sharpe Ratio
ohne Finanzierungskosten und ohne risikolosen Zins) und `kind = "leverage"`. Mit Sparplan (`sim_args`) ist `cagr` geldgewichtet (XIRR).
Ausgabe und Grafik über `print()` und `plot()`.

Seit 1.7.0: Fällt eine Tagesrendite der Hebelreihe auf -100 % oder darunter (Knock-out), bleibt die Reihe danach bei
0. Die Spalte `knockout` ist dann wahr, `cagr` ist -1 (statt einer Rechnung mit dem Rest 1e-8), es erscheint eine
Warnung, und der Hebel kann nicht optimal sein. Der Sharpe-optimale Hebel liegt bei täglich zurückgesetztem Hebel
ohne Spread rechnerisch am Rand des Rasters: Mittel und Schwankung der Tagesrendite wachsen etwa linear mit dem Hebel L, die
Sharpe Ratio ist näherungsweise a + b / L mit b proportional zu Zins minus TER minus risikolosem Zins und damit
monoton in L (b > 0: kleinster Hebel, etwa mit `rate = 3` und ohne risikolosen Zins; b < 0: größter Hebel, etwa mit
`expense = 0.5`; b = 0: alle gleichauf, `NA`). Mit Spread gilt das je Abschnitt mit eigenem b (der Spread wirkt nur auf den finanzierten bzw. leerverkauften Anteil): die Sharpe Ratio hat bei L = 1 einen Knick, und das Optimum kann dort im Inneren des Rasters liegen. Liegt er am Rand, erscheint ein Hinweis.

Warnungen und Hinweise der einzelnen Läufe (z. B. von `simulation()`) erscheinen seit 1.7.0 nach der Studie je Text
einmal, bei mehreren Läufen mit der Anzahl (z. B. „(3-mal)“); die Warnungen stehen zusätzlich im Attribut `warnings`
(Tabelle mit `warning` und `count`, `SimLev.attrs(x)["warnings"]`; fehlt ohne Warnung).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1500
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["idx"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
lv = sensitivity_leverage(d, "idx"; leverages = [1, 1.5, 2, 3], rate = 2, expense = 0.5)
println(lv)
```
"""
SimLev.@study function sensitivity_leverage(data, index; leverages = nothing, rate = 0, expense = 0, spread = 0, strategy = nothing,
                              sim_args = nothing, metrics = nothing, cores = "auto")
    fn = "sensitivity_leverage"
    data = SimLev.DataPrep._sl_sort_date(data, fn)   # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
    index = _lev_check(fn, data, index, rate, expense, spread)   # seit 1.6.4
    if leverages !== nothing
        lv = PS._vec(leverages)
        (!isempty(lv) && all(z -> z isa Real && !(z isa Bool) && isfinite(z), lv)) || SL.chk_stop("e2.zahlen_endlich", fn, "leverages")
    end
    if strategy !== nothing
        _sens_check_sim(data, strategy)
        # seit 1.6.5: die Strategie muss das Asset LEV enthalten
        "LEV" in String[String(string(p.first)) for p in SL._strategy_pairs(strategy)] || SL.chk_stop("b2b.lev_asset", fn)
    end
    # seit 1.6.5: alle Spalten von data gehen mit an simulation(); Spalte LEV = Fehler
    "LEV" in names(data) && SL.chk_stop("b2b.lev_spalte", fn)
    cores = _sens_check_common(fn, sim_args, cores; metrics = metrics)
    sim_args = SL.Bootstrap._e2_sim_args(sim_args)
    rate, expense, spread = _lev_scalar(rate), SL.chk_scalar(expense), SL.chk_scalar(spread)
    leverages = leverages === nothing ? PS._seq_by(0.5, 4, 0.25) : OF._tofloat(PS._vec(leverages))
    sim_args = SL._sim_args_set(SL.RList(), sim_args, "sensitivity_leverage")
    metrics = _metrics(metrics)
    strategy === nothing && (strategy = SL.create_strategy("LEV" => SL.asset_config("etf", "bnh"; partial_exemption = 30)))
    dts = OF._dates(_col(data, "date"), "data\$date")
    extra = [k for k in names(data) if k != "date"]
    # seit 1.7.0: die Hebelreihe trägt die Handelstage des Index (Attribut filled an simulation(); ein Knock-out
    # ändert den Kalender nicht), Einträge von filled für die übrigen Spalten bleiben
    hd = SL.nrow(data) > 0 ? _lev_handel(fn, data, index) : Bool[]
    fnm = String["LEV"]; fcl = Any[Bool[!h for h in hd]]
    fm = data isa SL.RFrame ? get(SL.attrs(data), "filled", nothing) : nothing
    if fm isa SL.RFrame && SL.nrow(fm) == SL.nrow(data)
        for k in extra
            if k in names(fm)
                push!(fnm, k); push!(fcl, Bool[x === true for x in fm[k]])
            end
        end
    end
    # seit 1.7.0: Läufe ab der ersten Zeile mit Zins (davor hat die Hebelreihe keinen Wert)
    zr = SL.nrow(data) > 0 ? (_lev_k0(data, rate):SL.nrow(data)) : (1:0)
    fcl = Any[c[zr] for c in fcl]
    function run(L)
        lev = _lev_reihe(data, index, L, rate, expense, spread, 100, hd)[zr]
        # seit 1.7.0 im Kern (stu_lev_series): Werte <= 0 als 1e-8, dazu 1 = Knock-out (ein Wert <= 0)
        x_lv = Float64[Float64(v) for v in lev]; lo = Vector{Float64}(undef, length(lev) + 2)
        SimLev.CAbi.check(SimLev.SLib.simlev_c_stu_lev_series(x_lv, length(x_lv), lo, length(lo)))
        ko = lo[end] == 1
        lev = lo[1:end-2]
        df = SL.RFrame("date" => dts[zr], "LEV" => lev)
        for k in extra; df[k] = data[k][zr]; end
        SL.attrs(df)["filled"] = SL.RFrame(fnm, fcl; nrow = length(zr))
        res = try
            _sim(df, strategy, sim_args)
        catch e
            e isa InterruptException && rethrow()
            return OF._cond_msg(e)
        end
        # seit 1.7.0: Knock-out als drittes Element (unten Spalte knockout, cagr -1 statt der Rechnung mit dem Rest 1e-8)
        nm, vals = PS._e2_pairs(metrics(res))
        return (nm, vals, ko)
    end
    out = SL.RParallel.par_lapply(leverages, L -> SL.DataPrep._lauf_sammeln(() -> run(L)), cores)   # seit 1.7.0
    ww = SL.DataPrep._laeufe_ausgeben(out)
    out = Any[o.v for o in out]
    ok = [!(o isa AbstractString) for o in out]
    # seit 1.6.5: alle fehlgeschlagen = Fehler, einzelne = Warnung und Attribut failed (bis 1.6.4 still)
    _sens_failed(fn, Any[o for o in out if o isa AbstractString], length(out))
    good = out[ok]
    # seit 1.6.4: Namen der Kennzahlen eindeutig, nicht leer und nicht leverage
    for g in good
        SL.chk_kennzahlen(g[1], length(g[2]), ["leverage"], fn)
    end
    tab = SL.RFrame("leverage" => leverages[ok]; class = ["SimLevSensitivity", "data.frame"], nrow = count(ok))
    if !isempty(good)
        for (j, k) in enumerate(good[1][1])
            tab[k] = Float64[g[2][j] for g in good]
        end
    end
    kov = Bool[g[3] for g in good]
    haskey(tab, "cagr") && (tab["cagr"] = Float64[kov[i] ? -1.0 : Float64(tab["cagr"][i]) for i in eachindex(kov)])
    tab["knockout"] = kov
    SL.attrs(tab)["kind"] = "leverage"
    lv = tab["leverage"]
    kom = kov
    # seit 1.7.0: Hebel mit Knock-out mit Warnung, von der Wahl des optimalen Hebels ausgenommen
    any(kom) && @warn SL.chk_msg("k.lev_knockout", fn, join(_fmt_r(Float64.(lv[kom])), ", "))
    # seit 1.6.4 immer cagr und sharpe, NA ohne Spalte bzw. ohne Wert (bis dahin fehlte cagr ohne Spalte
    # oder bei lauter NA, der Druck las dann den Sharpe-Hebel als CAGR); seit 1.6.5 NA
    # mit Hinweis, wenn mehrere Hebel mit dem besten Wert gleichauf liegen (_near_eq)
    function best(k)
        haskey(tab, k) || return NA
        v = copy(OF._tofloat(tab[k]))
        v[kom] .= NA
        b = _lev_best(v)
        b[1] == 0 && return NA
        if b[2] == 1
            SL.DeepAnalysis._message(SL.chk_msg("b2b.lev_gleichauf", fn, k))
            return NA
        end
        return Float64(lv[Int(b[1])])
    end
    on = ["cagr", "sharpe"]
    ov = Float64[best("cagr"), best("sharpe")]
    SL.attrs(tab)["optimal"] = SL.RVector(ov; names = on)
    # seit 1.7.0: Hinweis, wenn der Sharpe-optimale Hebel am Rand des Rasters liegt (bei täglich zurückgesetztem
    # Hebel rechnerisch der Regelfall, siehe Hilfe)
    so = ov[2]
    lvf = Float64.(lv)
    if !isnan(so) && length(unique(lvf)) > 1 && (so == minimum(lvf) || so == maximum(lvf))
        SL.DeepAnalysis._message(SL.chk_msg("k.lev_rand", fn, _fmt_r([so])[1]))
    end
    if !all(ok)
        SL.attrs(tab)["failed"] = SL.RFrame("leverage" => Float64[Float64(z) for z in leverages[.!ok]],
                                            "error" => String[o for o in out if o isa AbstractString])
    end
    ww === nothing || (SL.attrs(tab)["warnings"] = ww)
    return tab
end

"Bester Hebel (seit 1.7.0 im Kern, stu_lev_best): which.max (0 = kein Wert) und 1 = mehrere Werte gleichauf mit dem besten (Regel `_near_eq`; NA zählt nicht)."
function _lev_best(v)
    x_lb = Float64[Float64(e) for e in Float64.(v)]; o_lb = Vector{Float64}(undef, 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_stu_lev_best(x_lb, length(x_lb), 1e-12, o_lb, length(o_lb)))
    return o_lb
end

"Zahlen wie R `format()` (gemeinsame Breite), als Vektor von Texten."
_fmt_r(v) = (r = SL.RFmt.format(v); r isa AbstractString ? [String(r)] : String[String(z) for z in r])

# ═════════════════════════════════════════════════════════════════════════════
# print / plot
# ═════════════════════════════════════════════════════════════════════════════

# Spalten einer Sensitivitätstabelle (seit 1.7.0): Varianten bzw. Hebel und Knock-out; Kennzahlen von
# bootstrap_study_metrics(); alle übrigen sind eigene Kennzahlen aus metrics
const _SENS_STRUKTUR = ("frequency", "offset", "band", "band_type", "leverage", "knockout")
const _SENS_STANDARD = ("cagr", "ttwror", "final_value", "max_drawdown", "avg_drawdown", "dd_q50", "dd_q90", "ulcer_index",
                        "longest_drawdown", "sharpe", "sortino", "calmar", "omega", "mean", "sd", "skewness", "kurtosis",
                        "lpm", "hpm", "taxes", "trades")
_sens_num(v) = v isa AbstractVector && all(e -> e === missing || e isa Real, v)

"`metric` muss eine Kennzahl-Spalte sein (seit 1.7.0; Paketmeldung mit den möglichen Namen)."
function _sens_metric_check(x, metric, fn)
    mc = [c for c in names(x) if !(c in _SENS_STRUKTUR) && _sens_num(x[c])]
    (metric isa AbstractString && metric in mc) || SL.chk_stop("b9.sens_metric", fn, string(metric), join(mc, ", "))
    return metric
end

"Optimaler Hebel einer Kennzahl aus den vorhandenen Zeilen (seit 1.7.0 auch im Druck); Gleichstand ergibt NA."
function _lev_opt1(x, k)
    haskey(x, k) || return NA
    v = copy(OF._tofloat(x[k]))
    haskey(x, "knockout") && (v[Bool.(x["knockout"])] .= NA)
    b = _lev_best(v)
    (b[1] == 0 || b[2] == 1) && return NA
    return Float64(x["leverage"][Int(b[1])])
end

"""
    print(x)                    # x::SimLevSensitivity
    plot(x; metric = "cagr")

Ausgabe und Grafik der Tabellen von `sensitivity_rebalancing()` und `sensitivity_leverage()` (Klasse
`SimLevSensitivity`). `print` zeigt die wichtigsten Kennzahlen und seit 1.7.0 auch eigene Kennzahlen aus `metrics`
(vier gültige Stellen); den optimalen Hebel rechnet es aus den vorhandenen Zeilen. `plot` zeichnet die Spalte
`metric` (eine Kennzahl-Spalte der Tabelle; ein anderer Name ist ein Fehler, der die möglichen Namen nennt): bei
Hebeltabellen als Linie mit Punkten über dem Hebel, bei Rebalancing-Tabellen als waagrechte Balken je Variante.
`cagr`, `ttwror`, `max_drawdown` und `avg_drawdown` stehen in Prozent (mal 100), alle anderen Spalten in ihrer
eigenen Einheit. Bei Hebeltabellen markiert eine gepunktete Linie den besten Wert, nur bei Kennzahlen mit Richtung
(größer besser: Maximum, z. B. `cagr`, `sharpe`; kleiner besser: Minimum, z. B. `max_drawdown`, `ulcer_index`;
beschriftet), ohne feste Richtung keine Linie.
"""
function _print_sens(io::IO, x)
    # seit 1.7.0 auch eigene Kennzahlen aus metrics (allgemeines Format, 4 gültige Stellen)
    eigen = [c for c in names(x) if !(c in _SENS_STRUKTUR) && !(c in _SENS_STANDARD)]
    keep = [[c for c in ("frequency", "offset", "band", "band_type", "leverage", "cagr", "ttwror", "max_drawdown",
                         "sharpe", "ulcer_index", "taxes", "trades") if haskey(x, c)]; eigen]
    y = SL.RFrame((c => x[c] for c in keep)...; nrow = SL.nrow(x))
    for k in eigen; _sens_num(y[k]) && (y[k] = OF._spfv("%.4g", OF._tofloat(y[k]))); end
    if haskey(y, "cagr") && haskey(y, "ttwror") && SL.RLinalg.all_equal_numeric(OF._tofloat(y["cagr"]), OF._tofloat(y["ttwror"])) === true
        y = PS._select(y, [c for c in names(y) if c != "ttwror"])
    end
    bt = String[]
    if haskey(y, "band_type")
        btv = y["band_type"]
        sel = haskey(y, "band") ? [!OF._isna(b) for b in y["band"]] : trues(length(btv))
        bt = unique([v === missing ? "NA" : v for v in btv[sel]])
    end
    if haskey(y, "band_type") && length(bt) <= 1
        y = PS._select(y, [c for c in names(y) if c != "band_type"])
        length(bt) == 1 && print(io, "Toleranzbänder: ", bt[1] == "relative" ? "relativ (% des Zielgewichts)" : "absolut (Prozentpunkte)", "\n")
    end
    if haskey(y, "band")
        b = y["band"]
        fb = OF._formatv(b)
        y["band"] = String[OF._isna(b[i]) ? "-" : fb[i] for i in eachindex(b)]
    end
    for k in ("cagr", "ttwror", "max_drawdown"); haskey(y, k) && (y[k] = OF._spfv("%.2f %%", 100 .* OF._tofloat(y[k]))); end
    for k in ("sharpe", "ulcer_index"); haskey(y, k) && (y[k] = OF._spfv("%.3f", OF._tofloat(y[k]))); end
    for k in ("taxes", "trades"); haskey(y, k) && (y[k] = OF._spfv("%.1f", OF._tofloat(y[k]))); end
    print(io, OF._print_df(y), "\n")
    haskey(y, "cagr") && print(io, "cagr: mit Sparplan geldgewichtet (XIRR), sonst CAGR des Depotwerts\n")
    # seit 1.7.0: Hebel mit Knock-out (Totalverlust, cagr -1)
    if haskey(x, "knockout") && any(Bool.(x["knockout"]))
        kx = Bool.(x["knockout"])
        print(io, OF._spf("Knock-out (Totalverlust, cagr -100 %%): Hebel %s\n", join(_fmt_r(Float64.(x["leverage"][kx])), ", ")))
    end
    if haskey(x, "leverage")
        # seit 1.7.0 aus den vorhandenen Zeilen (bis 1.6.6 der Wert beim Erzeugen, auch für eine Auswahl)
        print(io, OF._spf("Optimaler Hebel: CAGR %.2f, Sharpe %.2f\n", _lev_opt1(x, "cagr"), _lev_opt1(x, "sharpe")))
        # seit 1.6.5: Gleichstand benennen
        for k in ("cagr", "sharpe")
            haskey(x, k) || continue
            _lev_best(OF._tofloat(x[k]))[2] == 1 && print(io, SL.chk_msg("b2b.lev_gleichauf_druck", k), "\n")
        end
    end
    nothing
end

function _plot_sens(x; metric = "cagr", kw...)
    _sens_metric_check(x, metric, "plot.SimLevSensitivity")   # seit 1.7.0
    kind = get(SL.attrs(x), "kind", "grid")
    sc = metric in ("cagr", "ttwror", "max_drawdown", "avg_drawdown") ? 100 : 1
    y = sc .* OF._tofloat(x[metric])
    f = _res_fig(720, 460)
    if kind == "leverage"
        lv = OF._tofloat(x["leverage"])
        p = _res_panel(f, 70, 40, 620, 360, _res_range(lv), _res_range(y); title = "$metric nach Hebel", xlab = "Hebel", ylab = metric)
        _res_line!(f, p, lv, y); _res_points!(f, p, lv, y)
        # seit 1.7.0 nur bei Kennzahlen mit Richtung: Maximum bzw. Minimum, beschriftet (bis 1.6.6 immer Maximum)
        j, r = _sens_best_line(x[metric], metric)
        if j > 0
            _res_vline!(f, p, lv[j]; width = 1, dash = "2,3")
            SimLev._res_text!(f, SimLev._res_tx(p, lv[j]), p.y0 - 3, r == 0 ? "Maximum" : "Minimum"; size = 10, color = "#B5562B")
        end
        data = SL.RList("leverage" => SL.RFrame("leverage" => lv, "value" => OF._tofloat(x[metric])))
    else
        n = length(y)
        lab = String[]
        for i in 1:n
            b = x["band"][i]; o = x["offset"][i]
            push!(lab, join([x["frequency"][i], OF._isna(b) ? "" : "±" * OF._as_chr(b), OF._isna(o) ? "" : "-" * OF._as_chr(o) * "d"], " "))
        end
        lo, hi = _res_range(vcat(0.0, y))
        p = _res_panel(f, 160, 40, 530, 380, (lo, hi), (0.5, n + 0.5); title = "Rebalancing-Varianten: $metric", xlab = metric,
                       yticks = collect(1.0:n), yticklabels = reverse(lab), grid = false)
        for (i, v) in enumerate(reverse(y))
            isfinite(v) && _res_rect!(f, p, 0.0, i - 0.35, v, i + 0.35)
        end
        data = SL.RList("variants" => SL.RFrame("label" => lab, "value" => OF._tofloat(x[metric])))
    end
    # Werte unskaliert wie im Ergebnis (Anteile, nicht ×100)
    return (_res_finish(f), data)
end

function __init__()
    SL.register_print!("SimLevSensitivity", _print_sens)
    SL.register_plot!("SimLevSensitivity", SL._plot_method(_plot_sens, "SimLevSensitivity"))
    SL.register_print!("SimLevLumpSum", _print_lumpsum)
end
