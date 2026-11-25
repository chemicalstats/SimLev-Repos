# ─────────────────────────────────────────────────────────────────────────────
# Bausteine für simulation() (Gegenstück zu r/R/sim_blocks.R und python/simlev/_sim_blocks.py)
#
# Jeder Baustein ist ein Konstruktor mit Prüfung der Argumente (deutsche Meldungen
# wie in R), einer R-Klasse (RList mit class) und einer Druckausgabe wie die
# R-print-Methode:
#
#   sim_costs(order_fee, dca_fee)                                        → costs
#   dca_plan(value, span; days, unit, anchor, start, skip, fill_deficits, drawdown) → dca
#   rebalance_plan(span, days; unit, anchor, start, skip, thresh, thresh_type,
#                  event_col, event_mode, event_weight)                   → rebalance
#   split_rule(thresh)                                                   → splits
#   tax_profile(rate; church_tax, sparer_pauschbetrag, private_sale_threshold,
#               base_rate, guenstigerpruefung, income, harvest)          → tax
#     income_rate(marginal_rate, soli_rate), income_tariff(taxable_income, tariff),
#     harvest_rule(day, loss_pot, cost_check)
#
# `nothing` heißt aus. `_sim_from_blocks` übersetzt die Bausteine in die internen
# Werte der Engine (`_simulation_flat`), die unverändert rechnet.
# funds_costs(fee, performance_fee) ist der Kostenbaustein für den Fonds-Wrapper
# (wrapper_config()); simulation() nimmt ihn nicht an (der alte Fondsmodus ist entfernt).
# ─────────────────────────────────────────────────────────────────────────────

# ── Prüfhilfen ────────────────────────────────────────────────────────────────

_blk_one(x) = _is_num(x) && isfinite(Float64(x))

# Meldungen seit 1.6.4 ohne Eingabewert (bis 1.6.3 ", nicht <Wert>")
function _blk_num(who, x, arg, what; mn = 0.0, null_ok = false)
    @nospecialize
    x === nothing && null_ok && return nothing
    if !_blk_one(x) || (mn !== nothing && x < mn)
        chk_stop("a.m_blk_num", who, arg, what)
    end
    return nothing
end

function _blk_lgl(who, x, arg)
    @nospecialize
    x isa Bool || chk_stop("a.m_blk_lgl", who, arg)
    return nothing
end

function _blk_frac_warn(who, x, arg, hi = 1.0)
    @nospecialize
    if _blk_one(x) && 0 < x < hi
        @warn chk_msg("e.prozent_anteil", who, arg, r_format1(x), r_format1(x), r_format1(x * 100))
    end
    return nothing
end

function _blk_days(who, x)
    @nospecialize
    x === nothing && return nothing
    # seit 1.6.4 nur ein Vektor (keine Matrix, mindestens ein Tag) und die Meldung ohne Eingabewert
    flat = !(x isa AbstractMatrix || (x isa Union{AbstractVector,Tuple} && any(e -> e isa Union{AbstractArray,Tuple}, x)))
    v = flat ? _num_vec(x) : nothing
    if v === nothing || isempty(v) || any(isnan, v) || any(d -> d < 1 || d > 31 || d != r_round(d), v)
        chk_stop("a.m_blk_days", who)
    end
    u = unique(v)
    if length(u) < length(v)
        @warn chk_msg("a.m_blk_days_2", who, join([_blk_fmt(e) for e in v], ", "), r_deparse(u))
        return u
    end
    return x
end

"Bezugsdatum: Date, DateTime oder Text \"JJJJ-MM-TT\" (seit 1.6.4 wie asset_config(start): keine Zahl, Länge 1,
Meldung ohne Eingabewert)."
function _blk_start(who, x)
    @nospecialize
    x === nothing && return nothing
    d = try
        # seit 1.6.5 Text nach der Regel von .to_date() (bis 1.6.4 wie as.Date)
        _is_date_like(x) ? _start_date(chk_scalar(x), "$who: start") : nothing
    catch
        nothing
    end
    d === nothing && chk_stop("a.m_blk_start", who)
    return nothing
end

"""zvE prüfen wie `.check_taxable_income` in R (sim_base.R) für `income_tariff()` (seit 1.6.4; Fassung von
`_check_taxable_income` in engine.jl mit Meldungen ohne Eingabewert, Jahresnamen wie R (nur
ASCII-Leerraum abschneiden, Ganzzahl im R-Bereich) und leerer Tabelle als Fehler). Seit 1.6.4 die
einzige Fassung (auch für simulation() und withdrawal_simulation(); die alte in engine.jl ist gestrichen)."""
function _blk_check_taxable_income(x, years::Vector{Int}, who::String = "simulation"; plan_ok::Bool = false)
    @nospecialize
    form = "eine Zahl (zvE in EUR für alle Jahre), ein nach Kalenderjahren benannter Zahlenvektor (z. B. c(\"2024\" = 50000, \"2025\" = 52000)) oder ein data.frame mit den Spalten year und taxable_income"
    nms = nothing
    vals = nothing
    yrname(v) = _is_num(v) ? r_as_character(v) : string(v)
    if x isa RFrame
        nm = lowercase.(names(x))
        yc = something(findfirst(==("year"), nm), findfirst(==("jahr"), nm), Some(nothing))
        vc = nothing
        for c in ("taxable_income", "betrag", "amount", "zve")
            j = findfirst(==(c), nm)
            j !== nothing && (vc = j; break)
        end
        if yc === nothing || vc === nothing
            ncol(x) != 2 && chk_stop("a.m_check_taxable_income", who, join(names(x), ", "))
            yc, vc = 1, 2
        end
        kind, col = _column(x.cols[vc])
        kind != :numeric && chk_stop("a.m_check_taxable_income_2", who, names(x)[vc])
        vals = collect(Float64, col)
        # seit 1.6.5: fehlendes Jahr mit eigener Meldung, in allen drei Sprachen gleich
        iy = findfirst(_isna_val, x.cols[yc])
        iy === nothing || chk_stop("a.zve_jahr_na", who, iy, names(x)[yc])
        nms = [yrname(v) for v in x.cols[yc]]
    elseif x isa RVector
        vals = _num_vec(x.values)
        x.names !== nothing && (nms = copy(x.names))
    elseif x isa AbstractDict || x isa NamedTuple || x isa AbstractVector{<:Pair}
        ps = x isa AbstractVector{<:Pair} ? [p.first => p.second for p in x] : collect(pairs(x))
        if !isempty(ps) && all(p -> _is_num(p.second), ps)
            vals = Float64[Float64(p.second) for p in ps]
            nms = [yrname(p.first) for p in ps]
        end
    else
        vals = _num_vec(x)
    end
    vals !== nothing && isempty(vals) && (vals = nothing)
    (vals === nothing || x isa AbstractMatrix) && chk_stop("a.m_check_taxable_income_3", who, form)
    for (i, v) in enumerate(vals)
        isfinite(v) || error(chk_msg("a.m_check_taxable_income_4", who, (nms !== nothing ? " (für $(nms[i]))" : "")))
    end
    length(vals) == 1 && nms === nothing && return (all = vals[1], by_year = nothing)
    plan_ok && nms === nothing && return (all = nothing, by_year = nothing, plan = vals)
    if nms === nothing || any(isempty, nms)
        error(chk_msg("m.check_taxable_income", who, length(vals), form, (nms === nothing ? " (ein Vektor ohne Namen, ein Wert je Planjahr, gilt nur in withdrawal_simulation())" : "")))
    end
    yy = Int[]
    for nm in nms
        t = strip(nm, (' ', '\t', '\r', '\n'))
        y = occursin(r"^-?[0-9]+$", t) ? tryparse(Int, t) : nothing
        y !== nothing && abs(y) > 2147483647 && (y = nothing)
        (y === nothing || string(y) != t) && chk_stop("a.m_check_taxable_income_5", who, nm)
        push!(yy, y)
    end
    for (i, y) in enumerate(yy)
        y in yy[1:i-1] && chk_stop("m.check_taxable_income_2", who, y)
    end
    miss = [y for y in years if !(y in yy)]
    if !isempty(miss)
        error(chk_msg("m.check_taxable_income_3", who, (length(miss) == 1 ? "Simulationsjahr" : "Simulationsjahre"), join(miss, ", "), join(sort(yy), ", "), minimum(years), maximum(years)))
    end
    return (all = nothing, by_year = Dict{String,Float64}(string(y) => v for (y, v) in zip(yy, vals)))
end

"Obergrenze des Abstands: der Schritt in Monaten muss eine R-Ganzzahl sein."
_blk_span_max(unit) = unit == "quarter" ? 715827882 : 2147483647

"""Gebührenangabe vorab prüfen (seit 1.6.4; R und Python in `.fee_spec`/`_fee_spec`): je Feld eine einzelne
Zahl, nicht NA, endlich (max auch Inf). Unbekannte Felder, negative Werte und min > max meldet `_fee_spec`.
Gibt die Angabe mit ausgepackten Vektoren der Länge 1 zurück. `fn`, `arg` für Meldungen.
"""
function _blk_fee_check(x, fn, arg)
    @nospecialize
    x === nothing && return x
    x isa Union{AbstractVector,Tuple} && !(x isa AbstractVector{<:Pair}) && _is_num(chk_scalar(x)) && (x = chk_scalar(x))
    (_is_num(x) || !_is_mapping(x)) && (y = _is_num(x) ? ["fixed" => x] : nothing; y === nothing && return x)
    ps = _is_num(x) ? ["fixed" => x] : _kvpairs(x)
    any(p -> !(p.first in ("fixed", "percent", "min", "max")), ps) && return x
    changed = false
    for (k, v0) in ps
        v = chk_scalar(v0)
        v !== v0 && (changed = true)
        v === nothing && continue
        ok = _is_num(v) && !isnan(Float64(v)) && (isfinite(Float64(v)) || (k == "max" && Float64(v) == Inf))
        ok || chk_stop(k == "max" ? "e1.zahl_inf" : "zahl", fn, "$arg\$$k")
    end
    return changed ? Pair{String,Any}[k => chk_scalar(v) for (k, v) in ps] : x
end

function _blk_check(x, cls, arg, ctor)
    @nospecialize
    if x !== nothing && !inherits(x, cls)
        chk_stop("a.m_blk_check", arg, ctor)   # seit 1.6.4 ohne Klasse
    end
    return nothing
end

# ── Druckhilfen ───────────────────────────────────────────────────────────────

function _blk_print(io::IO, title, rows)
    println(io, title)
    w = maximum(length(k) for (k, _) in rows) + 1
    for (k, v) in rows
        println(io, "  ", rpad(k * ":", w), " ", v)
    end
    return nothing
end

# seit 1.6.5 fuer 0 und 1e-4 <= |x| < 1e15 ohne Exponentenschreibweise (R: scientific = FALSE)
function _blk_fmt(x)
    v = Float64(x)
    return isfinite(v) && (v == 0 || 1e-4 <= abs(v) < 1e15) ? r_format1(v; digits = 15, scientific = false) :
           r_format1(v; digits = 15)
end

"Depotgebühr (seit 1.6.5; R `.blk_custody_text`)."
function _blk_custody_text(x)
    @nospecialize
    s = _is_num(x) ? "$(_blk_fmt(x)) EUR" : replace(_blk_fee_text(x), " %" => " % des Depotwerts"; count = 1)
    return "$s je Jahr (am 31.12., im ersten und im letzten Jahr anteilig)"
end

function _blk_fee_text(x)
    @nospecialize
    x === nothing && return "keine"
    _is_num(x) && return "$(_blk_fmt(x)) EUR je Order"
    d = Dict(_kvpairs(x))
    g(k) = get(d, k, nothing)
    p = String[]
    # seit 1.6.5: Nullbeträge und max = Inf erscheinen nicht
    (g("fixed") === nothing || Float64(g("fixed")) == 0) || push!(p, "$(_blk_fmt(g("fixed"))) EUR")
    (g("percent") === nothing || Float64(g("percent")) == 0) || push!(p, "$(_blk_fmt(g("percent"))) %")
    s = isempty(p) ? "0 EUR" : join(p, " + ")
    q = String[]
    (g("min") === nothing || Float64(g("min")) == 0) || push!(q, "mindestens $(_blk_fmt(g("min"))) EUR")
    (g("max") === nothing || Float64(g("max")) == Inf) || push!(q, "höchstens $(_blk_fmt(g("max"))) EUR")
    isempty(q) || (s = "$s ($(join(q, ", ")))")
    return s
end

function _blk_sched_text(span, unit, days, anchor)
    @nospecialize
    span === nothing && (span = 1)
    per = unit == "month" ? ("jeden Monat", "Monate") : unit == "quarter" ? ("jedes Quartal", "Quartale") :
          ("jedes Jahr", "Jahre")
    s = span == 1 ? per[1] : "alle $(_blk_fmt(span)) $(per[2])"
    d = if days === nothing
        "am ersten Tag der Periode"
    else
        dv = _num_vec(days)
        "$(length(dv) == 1 ? "an Tag" : "an den Tagen") $(join((_blk_fmt(v) for v in dv), ", ")) " *
        (anchor == "end" ? "vom Periodenende gezählt" : "der Periode")
    end
    return "$s, $d"
end

_blk_start_text(x) = x === nothing ? "erster Datentag" : fmt_date(_as_date(x))

"zvE als eine Zahl ohne Namen (R: `is.numeric(ti) && length(ti) == 1L && is.null(names(ti))`)."
function _blk_scalar_income(@nospecialize(ti))
    (_is_mapping(ti) || ti isa RFrame || (ti isa RVector && ti.names !== nothing)) && return false
    v = _num_vec(ti)
    return v !== nothing && length(v) == 1
end

# ── Konstruktoren ─────────────────────────────────────────────────────────────

# Gemeinsamer Text der neun Baustein-Docstrings (seit 1.6.4 eine Fassung; bis 1.6.3 neunfach kopiert wie die
# gemeinsame Rd-Seite ?sim_costs); die Docstrings setzen ihn um ihre Argumente und ihr Beispiel.
const _BLK_DOC_KOPF = """
Bausteine für simulation: Kosten, Sparplan, Rebalancing, Splits, Steuern; Fondskosten.

Die Einstellungen von `simulation` werden als Bausteine übergeben: `costs = sim_costs()`, `dca = dca_plan()`,
`rebalance = rebalance_plan()`, `splits = split_rule()`, `tax = tax_profile()` (mit `income = income_rate()`
oder `income_tariff()` und `harvest = harvest_rule()`). `nothing` heißt aus (kein Sparplan, kein Rebalancing,
keine Splits, keine Steuern). Jeder Baustein prüft seine Argumente beim Anlegen (deutsche Fehlermeldungen und
Warnungen) und druckt eine kurze Zusammenfassung. `simulation()` prüft nur noch das Zusammenspiel mit den
Daten (z. B. ob die Spalte `event_col` in `data` steht oder ob `start` im Datenzeitraum liegt). Die Rechnung
der Engine ist dieselbe wie mit den früheren Einzelargumenten.

`funds_costs()` ist der Kostenbaustein des Fonds-Wrappers (`wrapper_config(costs = funds_costs())`);
`simulation()` nimmt ihn nicht an."""
const _BLK_DOC_SCHLUSS = """
# Rückgabe
Ein Baustein: Liste mit den Argumenten (nach der Prüfung; `unit`, `anchor`, `thresh_type` und `event_mode`
aufgelöst, `days` ohne doppelte Tage, `tariff` aus einem Dateipfad gelesen) und der Klasse `SimLevSimCosts`,
`SimLevDcaPlan`, `SimLevRebalancePlan`, `SimLevSplitRule`, `SimLevTaxProfile`, `SimLevIncomeRate`,
`SimLevIncomeTariff`, `SimLevHarvestRule` bzw. `SimLevFundsCosts`. Die `print`-Methoden geben `x` unsichtbar
zurück.

# Übersetzung in die Engine
`simulation()` übersetzt die Bausteine am Anfang in die internen Werte der Engine: `dca_plan()` schaltet den
Sparplan ein, `rebalance_plan()` das Rebalancing (auch am ersten Simulationstag und am Starttag später
startender Assets wird dann über das Rebalancing gekauft); nur mit `event_col`, `event_mode = "replace"` und
`skip = true` wird ausschließlich an Ereignistagen umgeschichtet. `tax = tax_profile()` steht für die
persönliche Besteuerung.

# Rechtsstand
Die Steuerrechnung (`tax_profile()`, `income_rate()`, `income_tariff()`, Vorabpauschale) wendet auf alle
simulierten Jahre das heutige Recht an, auch in Rückrechnungen über frühere Jahre: Investmentsteuergesetz in der
Fassung ab 2018 (Teilfreistellung, Vorabpauschale), Sparer-Pauschbetrag und Freigrenze nach § 23 EStG mit den
angegebenen Beträgen (Standard je 1000 EUR, für alle Jahre gleich) und der Einkommensteuertarif der Tarifdatei
(mitgeliefert: ab VZ 2026). Früheres Recht wird nicht nachgebildet (z. B. Sparer-Pauschbetrag 801 EUR bis 2022,
Freigrenze 600 EUR bis 2023, Investmentsteuer vor 2018). Weitere Vereinfachungen: nur thesaurierende Fonds
(keine Ausschüttungen), Erstattungen erst zum Jahreswechsel, keine Cent-Rundung der Abgeltungsteuer.

# Fondskosten
`funds_costs(fee, performance_fee)` ist der Kostenbaustein des Fonds-Wrappers: `wrapper_config(strategy, costs
= funds_costs(...))`. Die Rechnung (Verwaltungsgebühr je Kalendertag, Performancegebühr gegen die
High-Water-Mark) steht in `wrapper_nav`. `print()` zeigt die Überschrift „Fondskosten (funds_costs)“. Der
frühere Fondsmodus `simulation(funds = funds_costs())` ist entfernt; `simulation(funds = )` ergibt den Fehler
für ein unbekanntes Argument."""

"""
    sim_costs(order_fee = nothing, dca_fee = nothing; custody_fee = nothing)

$(_BLK_DOC_KOPF)

# Argumente
- `order_fee`: `sim_costs`: Ordergebühr: `nothing` (keine, Standard), eine Zahl (feste Gebühr in EUR je Order)
  oder `RList("fixed" => …, "percent" => …, "min" => …, "max" => …)` mit `fixed`, `min`, `max` in EUR und
  `percent` in Prozent des Ordervolumens, z. B. `(fixed = 4.9, percent = 0.25, max = 59)`. Gebühr = min(max(fixed + percent / 100 · Volumen, min), max): `min` und `max` begrenzen die Summe, nicht nur den Prozentteil (z. B. fixed 1, percent 0,25, min 2, max 20: 2, 20 und 20 EUR bei 100, 10 000 und 100 000 EUR). Die Gebühr erhöht
  beim Kauf den Einstandskurs (Anschaffungsnebenkosten) und mindert beim Verkauf den Erlös
  (Veräußerungskosten); steuerlich wirkt sie damit gewinnmindernd. Zusätzlich zum Spread je Asset (`spread` in
  `asset_config`; einen Spread für die ganze Simulation gibt es nicht). Unbekannte Listenfelder (z. B. `fix`
  statt `fixed`) und negative Gebühren führen zu einem Fehler; jedes Feld ist eine einzelne endliche Zahl (`max`
  auch `Inf`), NaN, Text und `true` sind ein Fehler. Bei Zwangsverkäufen für die Vorabpauschale und
  die § 23-Steuer wird so viel verkauft, dass Steuer und Gebühr gedeckt sind.
- `dca_fee`: `sim_costs`: Gebühr für die Sparplankäufe (Format wie `order_fee`): Käufe von Buy-and-Hold-Assets
  an Sparplantagen. Rebalancing-Verkäufe und -Käufe, Signal-Trades, Steuer-Zwangsverkäufe und die Liquidation
  am selben Tag kosten `order_fee`. Ist der erste Simulationstag ein Sparplantag, wird das Startkapital mit
  `order_fee` und nur die Sparrate mit `dca_fee` angelegt (zwei Orders); fällt ein Sparplantermin auf einen
  Rebalancing-Tag, wird die Rate im Rebalancing mit angelegt. Standard (`nothing`): wie `order_fee`. Viele
  Broker führen Sparpläne kostenlos aus (`dca_fee = 0`).
- `custody_fee`: `sim_costs`: seit 1.6.5 jährliche Depotgebühr: `nothing` (keine, Standard), eine Zahl (fester
  Betrag in EUR je Jahr) oder `(fixed = …, percent = …, min = …, max = …)` mit `percent` in Prozent p. a. des
  Depotwerts (Geld und Bestände zum Kurs) am 31.12. Abgerechnet wird an jedem 31.12. im Zeitraum, im ersten
  (angebrochenen) Jahr anteilig nach Kalendertagen; ein angebrochenes letztes Jahr (Ende vor dem 31.12.) wird am
  letzten Tag anteilig nach Kalendertagen abgerechnet. Der Jahresbetrag wird wie bei `order_fee` begrenzt (min(max(fixed + percent / 100 · Depotwert, min), max)) und erst danach in angebrochenen Jahren nach Kalendertagen gekürzt.
  Gezahlt wird zuerst aus den Geldbeständen der Assets (absteigend nach Wert), dann durch Verkauf wie eine
  Steuerzahlung (mit Ordergebühr und Steuer auf den Veräußerungsgewinn; die Depotgebühr selbst mindert keine
  Steuer, § 20 Abs. 9 EStG). Sie zählt in `fees_paid` und mindert Depotwert und Rendite; `details = true` zeigt
  je Jahr die Zeilen mit dem Präfix „Depotgebühr:“.

$(_BLK_DOC_SCHLUSS)

# Beispiel
```julia
using SimLev
println(sim_costs((fixed = 1, percent = 0.25, min = 2, max = 20), 0))
```
"""
function sim_costs(order_fee_pos = nothing, dca_fee_pos = nothing; order_fee = order_fee_pos, dca_fee = dca_fee_pos,
                   custody_fee = nothing)
    @nospecialize
    order_fee = _blk_fee_check(order_fee, "sim_costs", "order_fee")
    dca_fee = _blk_fee_check(dca_fee, "sim_costs", "dca_fee")
    custody_fee = _blk_fee_check(custody_fee, "sim_costs", "custody_fee")
    _fee_spec(order_fee, "sim_costs", "order_fee")
    _fee_spec(dca_fee, "sim_costs", "dca_fee")
    _fee_spec(custody_fee, "sim_costs", "custody_fee")   # seit 1.6.5
    # Feld custody_fee nur, wenn gesetzt (ohne Depotgebühr derselbe Baustein wie bis 1.6.4)
    custody_fee === nothing && return RList("order_fee" => order_fee, "dca_fee" => dca_fee; class = ["SimLevSimCosts"])
    return RList("order_fee" => order_fee, "dca_fee" => dca_fee, "custody_fee" => custody_fee; class = ["SimLevSimCosts"])
end

"""
    dca_plan(value, span; days = nothing, unit = ("month", "quarter", "year"),
             anchor = ("start", "end"), start = nothing, skip = false, fill_deficits = false,
             drawdown = ("twr_index", "worth"))

$(_BLK_DOC_KOPF)

# Argumente
- `value`: `dca_plan`: Betrag je Sparplan-Termin in EUR; Pflicht, eine einzelne endliche Zahl `> 0` (Vektor,
  `NA` oder Text: Fehler).
- `span`: `dca_plan`: Abstand zwischen zwei Terminen in Perioden von `unit` (z. B. `3` mit `"month"` = alle
  drei Monate); Pflicht, eine einzelne ganze Zahl `>= 1` (sonst Fehler). `rebalance_plan`:
  Rebalancing-Intervall in Perioden von `unit`; `nothing` (Standard) = 1, sonst eine einzelne endliche Zahl `>= 1`
  (seit 1.6.4 eine ganze Zahl; vorher lief z. B. 1.5 wie 1), höchstens 2147483647 (bei `"quarter"` 715827882).
- `days`: Integer-Vektor (keine Matrix, mindestens ein Tag) oder `nothing`. Tag(e) innerhalb jeder Periode (1--31): bei `"month"` Tag des Monats,
  bei `"quarter"` Tag im ersten Monat der Periode, bei `"year"` Tag im Januar; mit `anchor = "end"` rückwärts
  vom Periodenende gezählt (1 = letzter Tag). Nicht existierende Tage entfallen (z. B. Tag 31 im April, bei
  `"end"` Tag 31 vom Ende im Februar). Werte außerhalb von 1--31 oder nicht ganzzahlig: Fehler; doppelte Tage
  ergeben nur einen Termin (Warnung, der Baustein enthält jeden Tag einmal). Fallen bei Handelstagsdaten
  mehrere Sparplantermine auf denselben Handelstag (Verschiebung von Wochenenden), wird je Termin eine Rate
  eingezahlt. `nothing` (Standard) = erster Tag der Periode.
- `unit`: Einheit des Abstands: `"month"` (Standard), `"quarter"` oder `"year"`. Perioden beginnen am
  Monatsersten des Startmonats (`start` bzw. erster Datentag), bei `"year"` am 1. Januar; Quartale sind daher
  nicht zwingend Kalenderquartale.
- `anchor`: Bezugspunkt für `days`: `"start"` (Standard, ab Periodenbeginn) oder `"end"` (ab Periodenende).
  Ohne `days` wirkungslos.
- `start`: Date, DateTime oder `"JJJJ-MM-TT"` (keine Zahl) oder `nothing`. Bezugsdatum des Terminplans: Die Perioden beginnen am
  Monatsersten dieses Datums (bei `"year"` am 1. Januar); Termine vor dem ersten Datentag entfallen. Kein
  Datum: Fehler beim Anlegen; liegt das Datum nach dem letzten Datentag, bricht `simulation()` mit Fehler ab.
  `nothing` (Standard) = erster Tag von `data`.
- `skip`: Logisch. `dca_plan`: Sparplan-Termin am ersten Simulationstag auslassen (Termine an anderen Tagen
  bleiben). `rebalance_plan`: Rebalancing-Termin am ersten Simulationstag auslassen. Mit `event_col` und
  `event_mode = "replace"` (Rebalancing nur an Ereignistagen) heißt `skip = true`: am ersten Tag nicht
  umschichten, das Startkapital wird wie ohne Rebalancing angelegt; mit `skip = false` wird am ersten Tag (und
  am Starttag später startender Assets) über das Rebalancing nach Zielgewichten gekauft. Standard: `false`.
- `fill_deficits`: `dca_plan`: `false` (Standard): Jede Rate wird fix nach den **Strategie-Gewichten**
  (`share`) verteilt, renormiert über die aktiven Assets — 70:30 bleibt 70:30, unabhängig von der Depot-Drift.
  `true`: Die Rate wirkt als Mini-Rebalancing — sie füllt zuerst die Wert-Defizite zu den Strategie-Zielen;
  ein Rest wird nach Strategie-Gewichten verteilt.
- `drawdown`: `dca_plan`: Grundlage der Drawdowns (und von `max_drawdown`, Ulcer, Calmar, Martin, Serenity) mit
  Sparplan: `"twr_index"` (Standard) = zeitgewichteter Wertindex (Einzahlungen heben keinen Verlust auf, die
  Rendite dazu ist `ttwror`) oder `"worth"` = Depotwert mit Einzahlungen (die Rendite dazu ist `cagr`). Ohne
  Sparplan gilt immer der Depotwert. Seit 1.7.0; bis 1.6.6 hing die Grundlage vom ersten Zufluss in den Daten ab.

$(_BLK_DOC_SCHLUSS)

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 730
d = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:n-1))
d["A"] = 100 .* 1.0003 .^ (0:n-1)
r = simulation(d, create_strategy(A = asset_config("etf")); dca = dca_plan(100, 1))
println(r["worth"][end], " ", r["invested"][end])
```
"""
function dca_plan(value_pos = _UNSET, span_pos = _UNSET, days_pos = nothing; value = value_pos, span = span_pos,
                  days = days_pos, unit = ("month", "quarter", "year"), anchor = ("start", "end"), start = nothing,
                  skip = false, fill_deficits = false, drawdown = ("twr_index", "worth"))
    @nospecialize
    who = "dca_plan"
    value = chk_scalar(_val(value, nothing))   # Länge 1 wie Einzelwert
    span = chk_scalar(_val(span, nothing))
    unit, anchor, start, skip, fill_deficits, drawdown = (chk_scalar(v) for v in (unit, anchor, start, skip,
                                                                                  fill_deficits, drawdown))
    if !_blk_one(value) || value <= 0
        chk_stop("a.m_one", who)
    end
    days = _blk_days(who, days)
    unit = _match_arg(unit, ("month", "quarter", "year"); fn = "dca_plan", arg = "unit")
    anchor = _match_arg(anchor, ("start", "end"); fn = "dca_plan", arg = "anchor")
    # seit 1.6.4 Obergrenze; eine Meldung (ganz_bis) statt zweier Formen
    chk_int1(span, who, "span"; lo = 1, hi = _blk_span_max(unit))
    _blk_start(who, start)
    _blk_lgl(who, skip, "skip")
    _blk_lgl(who, fill_deficits, "fill_deficits")
    # seit 1.6.7: Grundlage der Drawdowns; Feld nur, wenn nicht der Standard (sonst derselbe Baustein wie bis 1.6.6)
    drawdown = _match_arg(drawdown, ("twr_index", "worth"); fn = "dca_plan", arg = "drawdown")
    x = RList("value" => value, "span" => span, "days" => days, "unit" => unit, "anchor" => anchor,
              "start" => start, "skip" => skip, "fill_deficits" => fill_deficits; class = ["SimLevDcaPlan"])
    drawdown != "twr_index" && (x["drawdown"] = drawdown)
    return x
end

"""
    rebalance_plan(span = nothing, days = nothing; unit = ("month", "quarter", "year"),
                   anchor = ("start", "end"), start = nothing, skip = false, thresh = nothing,
                   thresh_type = ("absolute", "relative"), event_col = nothing,
                   event_mode = ("additional", "replace"), event_weight = nothing)

$(_BLK_DOC_KOPF)

# Argumente
- `span`: `dca_plan`: Abstand zwischen zwei Terminen in Perioden von `unit` (z. B. `3` mit `"month"` = alle
  drei Monate); Pflicht, eine einzelne ganze Zahl `>= 1` (sonst Fehler). `rebalance_plan`:
  Rebalancing-Intervall in Perioden von `unit`; `nothing` (Standard) = 1, sonst eine einzelne endliche Zahl `>= 1`
  (seit 1.6.4 eine ganze Zahl; vorher lief z. B. 1.5 wie 1), höchstens 2147483647 (bei `"quarter"` 715827882).
- `days`: Integer-Vektor (keine Matrix, mindestens ein Tag) oder `nothing`. Tag(e) innerhalb jeder Periode (1--31): bei `"month"` Tag des Monats,
  bei `"quarter"` Tag im ersten Monat der Periode, bei `"year"` Tag im Januar; mit `anchor = "end"` rückwärts
  vom Periodenende gezählt (1 = letzter Tag). Nicht existierende Tage entfallen (z. B. Tag 31 im April, bei
  `"end"` Tag 31 vom Ende im Februar). Werte außerhalb von 1--31 oder nicht ganzzahlig: Fehler; doppelte Tage
  ergeben nur einen Termin (Warnung, der Baustein enthält jeden Tag einmal). Fallen bei Handelstagsdaten
  mehrere Sparplantermine auf denselben Handelstag (Verschiebung von Wochenenden), wird je Termin eine Rate
  eingezahlt. `nothing` (Standard) = erster Tag der Periode.
- `unit`: Einheit des Abstands: `"month"` (Standard), `"quarter"` oder `"year"`. Perioden beginnen am
  Monatsersten des Startmonats (`start` bzw. erster Datentag), bei `"year"` am 1. Januar; Quartale sind daher
  nicht zwingend Kalenderquartale.
- `anchor`: Bezugspunkt für `days`: `"start"` (Standard, ab Periodenbeginn) oder `"end"` (ab Periodenende).
  Ohne `days` wirkungslos.
- `start`: Date, DateTime oder `"JJJJ-MM-TT"` (keine Zahl) oder `nothing`. Bezugsdatum des Terminplans: Die Perioden beginnen am
  Monatsersten dieses Datums (bei `"year"` am 1. Januar); Termine vor dem ersten Datentag entfallen. Kein
  Datum: Fehler beim Anlegen; liegt das Datum nach dem letzten Datentag, bricht `simulation()` mit Fehler ab.
  `nothing` (Standard) = erster Tag von `data`.
- `skip`: Logisch. `dca_plan`: Sparplan-Termin am ersten Simulationstag auslassen (Termine an anderen Tagen
  bleiben). `rebalance_plan`: Rebalancing-Termin am ersten Simulationstag auslassen. Mit `event_col` und
  `event_mode = "replace"` (Rebalancing nur an Ereignistagen) heißt `skip = true`: am ersten Tag nicht
  umschichten, das Startkapital wird wie ohne Rebalancing angelegt; mit `skip = false` wird am ersten Tag (und
  am Starttag später startender Assets) über das Rebalancing nach Zielgewichten gekauft. Standard: `false`.
- `thresh`: `rebalance_plan`: Minimale Gewichtsabweichung **in Prozent** (z. B. `5` = 5 Prozentpunkte, siehe
  `thresh_type`) für einen Rebalancing-Trade; geprüft wird die größte Abweichung über alle aktiven Assets.
  `nothing` (Standard) = an jedem Termin rebalancieren. Gewichte, Abweichung und Depotwert werden an jedem
  Rebalancing-Tag zum Tageskurs vor dem Handel bestimmt (nach Sparrate und Signal-Ein-/Ausstieg des Tages),
  gehandelt wird zum selben Kurs. Werte unter 0,2 (vermutlich Anteil, z. B. `0.05` für 5 Prozentpunkte) werden
  mit Warnung als Prozent gelesen. `split_rule`: Numerischer Vektor der Länge 2 `[untere, obere]`:
  Kursschwellen in Preiseinheiten der Kursreihe. Steigt der Kurs über die obere Schwelle, folgt ein Split
  (Verhältnis Kurs/100), fällt er unter die untere, eine Zusammenlegung (100/Kurs); der Kurs wird jeweils auf
  100 gesetzt. Bestand, Lots und die gesamte Kurshistorie (auch der Jahresanfangskurs für die Vorabpauschale)
  werden umgerechnet. Erwartet wird `untere < 100 < obere`; sonst Warnung, da nach dem ersten Split (Kurs 100)
  an jedem folgenden Tag ein weiterer Split ausgelöst wird. Kein Zahlenvektor der Länge 2: Fehler. Hat ein
  Asset am Split-Tag keinen Bestand, wird seine Kursreihe trotzdem umgerechnet.
- `thresh_type`: `"absolute"` (Standard): `thresh` sind Prozentpunkte des Gewichts (5 = Ziel 40 % darf 35--45
  % sein). `"relative"`: Prozent des Zielgewichts (25 = Ziel 40 % darf 30--50 % sein).
- `event_col`: Character oder `nothing`. Name einer logischen Spalte in `data`, die ereignisbasiertes
  Rebalancing auslöst (siehe `rebalance_trigger`); fehlt die Spalte, bricht `simulation()` mit Fehler ab. Kein
  Rebalancing am ersten Tag und (mit `liquidate`) am Liquidationstag. Auslöser und Gewichte am Tag t wirken zum Kurs von t; Spalten, die den Schlusskurs von t enthalten,
  vorher um einen Tag verschieben. Standard: `nothing`.
- `event_mode`: `"additional"` (Standard: zusätzlich zu den Terminen) oder `"replace"` (nur an Ereignistagen,
  die Termine entfallen; siehe `skip`). Ohne `event_col` wirkungslos (Warnung, wenn angegeben).
- `event_weight`: Benannter Character-Vektor oder benannte Liste oder `nothing`: je Asset-Name der Name einer
  numerischen Spalte in `data` mit dem Zielgewicht. Wirkt nur an Tagen, an denen `event_col` `true` ist; die
  Werte werden auf Summe 1 normiert und nur verwendet, wenn alle aktiven Assets einen endlichen Wert haben und
  die Summe positiv ist (fehlt ein Asset, gelten mit Warnung an Event-Tagen die Strategie-Gewichte).
  Unbenannte oder doppelte Namen und Einträge, die kein einzelner Spaltenname sind, sind schon beim Anlegen ein
  Fehler; unbekannte Asset-Namen, fehlende Spalten und negative Gewichte führen in `simulation()`
  zu einem Fehler. `nothing` = Strategie-Gewichte. Ohne `event_col` wirkungslos (Warnung).

$(_BLK_DOC_SCHLUSS)

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1500
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["A"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["B"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.004 .* randn(rng, n))
st = create_strategy(A = asset_config("etf"; share = 0.6), B = asset_config("etf"; share = 0.4))
r = simulation(d, st; rebalance = rebalance_plan(; unit = "quarter", thresh = 5))
println(r["buys"], " ", r["sells"])
```
"""
function rebalance_plan(span_pos = nothing, days_pos = nothing; span = span_pos, days = days_pos,
                        unit = ("month", "quarter", "year"), anchor = ("start", "end"), start = nothing, skip = false,
                        thresh = nothing, thresh_type = ("absolute", "relative"), event_col = nothing,
                        event_mode = _UNSET, event_weight = nothing)
    @nospecialize
    who = "rebalance_plan"
    span, unit, anchor, start, skip, thresh, thresh_type, event_col = (
        chk_scalar(v) for v in (span, unit, anchor, start, skip, thresh, thresh_type, event_col))
    event_mode isa _Unset || (event_mode = chk_scalar(event_mode))
    days = _blk_days(who, days)
    unit = _match_arg(unit, ("month", "quarter", "year"); fn = "rebalance_plan", arg = "unit")
    anchor = _match_arg(anchor, ("start", "end"); fn = "rebalance_plan", arg = "anchor")
    # seit 1.6.4 (mildere Regel): nothing oder eine einzelne endliche Zahl >= 1
    # bis zur Obergrenze; gebrochene Werte wie 1.5 laufen weiter wie bisher
    # seit 1.6.4 ganze Zahl bis zur Obergrenze; eine Meldung (ganz_bis)
    chk_int1(span, who, "span"; lo = 1, hi = _blk_span_max(unit), null_ok = true)
    _blk_start(who, start)
    _blk_lgl(who, skip, "skip")
    _blk_num(who, thresh, "thresh", "NULL oder eine einzelne endliche Zahl >= 0 in Prozent (z. B. 5)"; null_ok = true)
    _blk_frac_warn(who, thresh, "thresh", 0.2)
    thresh_type = _match_arg(thresh_type, ("absolute", "relative"); fn = "rebalance_plan", arg = "thresh_type")
    event_col === nothing && !(event_mode isa _Unset) &&
        @warn chk_msg("a.m_rebalance_plan")
    event_mode = _match_arg(_val(event_mode, ("additional", "replace")), ("additional", "replace"); fn = "rebalance_plan", arg = "event_mode")
    if event_col !== nothing && !(event_col isa AbstractString && !isempty(event_col))
        chk_stop("a.m_rebalance_plan_2")
    end
    event_col === nothing && event_weight !== nothing &&
        @warn chk_msg("a.m_rebalance_plan_3")
    # seit 1.6.4: event_weight benannt, je Asset ein Spaltenname (die Spalten prüft simulation())
    if event_weight !== nothing
        items = _is_mapping(event_weight) ? [String(string(k)) => chk_scalar(v) for (k, v) in _kvpairs(event_weight)] :
                event_weight isa RVector && event_weight.names !== nothing ?
                    [String(k) => v for (k, v) in zip(event_weight.names, event_weight.values)] : nothing
        if items === nothing || isempty(items) || any(p -> isempty(p.first), items) ||
           any(p -> !(p.second isa AbstractString) || isempty(p.second), items) ||
           length(unique(first.(items))) != length(items)
            chk_stop("e1.event_weight", who)
        end
    end
    return RList("span" => span, "days" => days, "unit" => unit, "anchor" => anchor, "start" => start, "skip" => skip,
                 "thresh" => thresh, "thresh_type" => thresh_type, "event_col" => event_col,
                 "event_mode" => event_mode, "event_weight" => event_weight; class = ["SimLevRebalancePlan"])
end

"""
    split_rule(thresh)

$(_BLK_DOC_KOPF)

# Argumente
- `thresh`: `rebalance_plan`: Minimale Gewichtsabweichung **in Prozent** (z. B. `5` = 5 Prozentpunkte, siehe
  `thresh_type`) für einen Rebalancing-Trade; geprüft wird die größte Abweichung über alle aktiven Assets.
  `nothing` (Standard) = an jedem Termin rebalancieren. Gewichte, Abweichung und Depotwert werden an jedem
  Rebalancing-Tag zum Tageskurs vor dem Handel bestimmt (nach Sparrate und Signal-Ein-/Ausstieg des Tages),
  gehandelt wird zum selben Kurs. Werte unter 0,2 (vermutlich Anteil, z. B. `0.05` für 5 Prozentpunkte) werden
  mit Warnung als Prozent gelesen. `split_rule`: Numerischer Vektor der Länge 2 `[untere, obere]`:
  Kursschwellen in Preiseinheiten der Kursreihe. Steigt der Kurs über die obere Schwelle, folgt ein Split
  (Verhältnis Kurs/100), fällt er unter die untere, eine Zusammenlegung (100/Kurs); der Kurs wird jeweils auf
  100 gesetzt. Bestand, Lots und die gesamte Kurshistorie (auch der Jahresanfangskurs für die Vorabpauschale)
  werden umgerechnet. Erwartet wird `untere < 100 < obere`; sonst Warnung, da nach dem ersten Split (Kurs 100)
  an jedem folgenden Tag ein weiterer Split ausgelöst wird. Kein Zahlenvektor der Länge 2: Fehler. Hat ein
  Asset am Split-Tag keinen Bestand, wird seine Kursreihe trotzdem umgerechnet.

$(_BLK_DOC_SCHLUSS)

# Beispiel
```julia
using SimLev
println(split_rule([20, 500]))
```
"""
function split_rule(thresh_pos = _UNSET; thresh = thresh_pos)
    @nospecialize
    thresh = _val(thresh, nothing)
    # seit 1.6.5: benannte Schwellen wie R c(lo = 50, hi = 200) (NamedTuple; Reihenfolge zählt)
    thresh isa NamedTuple && (thresh = collect(values(thresh)))
    st = thresh === nothing ? nothing : _num_vec(thresh)
    if st === nothing || length(st) != 2 || any(isnan, st)
        chk_stop("a.m_split_rule")   # seit 1.6.4 ohne Eingabewert
    end
    if !(st[1] < 100 < st[2])
        @warn chk_msg("a.m_split_rule_2", r_format1(st[1]), r_format1(st[2]))
    end
    return RList("thresh" => st; class = ["SimLevSplitRule"])
end

"""
    income_rate(marginal_rate, soli_rate = 0)

$(_BLK_DOC_KOPF)

# Argumente
- `marginal_rate`: `income_rate`: Persönlicher Grenzsteuersatz **in Prozent** (z. B. `42`), zulässig 0 bis 50;
  Pflicht. Werte zwischen 0 und 1 (vermutlich Anteil) werden mit Warnung als Prozent gelesen. Die § 23-Steuer
  (Satz mal (1 + Soli-Satz + Kirchensteuersatz)) entsteht mit dem Jahresabschluss und wird am Abrechnungstag
  der Vorabpauschale aus dem Depot gezahlt.
- `soli_rate`: `income_rate`: Solidaritätszuschlag auf die Einkommensteuer **in Prozent** (z. B. `5.5`); `0`
  (Standard) heißt ohne Soli (seit 2021 zahlen wegen der Freigrenze die meisten Steuerpflichtigen keinen Soli
  auf die Einkommensteuer). Eine einzelne endliche Zahl `>= 0`.

$(_BLK_DOC_SCHLUSS)

# Beispiel
```julia
using SimLev
println(tax_profile(; church_tax = 9, guenstigerpruefung = true, income = income_rate(42)))
```
"""
function income_rate(marginal_rate_pos = _UNSET, soli_rate_pos = 0; marginal_rate = marginal_rate_pos,
                     soli_rate = soli_rate_pos)
    @nospecialize
    who = "income_rate"
    marginal_rate = chk_scalar(_val(marginal_rate, nothing))
    soli_rate = chk_scalar(soli_rate)
    _blk_num(who, marginal_rate, "marginal_rate", "eine einzelne Zahl in Prozent von 0 bis 50 (z. B. 42)")
    _blk_frac_warn(who, marginal_rate, "marginal_rate")
    if marginal_rate > 50
        chk_stop("e.grenzsteuersatz")
    end
    _blk_num(who, soli_rate, "soli_rate", "eine einzelne endliche Zahl >= 0 in Prozent (z. B. 5.5; 0 = ohne Soli)")
    _blk_frac_warn(who, soli_rate, "soli_rate")   # seit 1.6.5
    return RList("marginal_rate" => marginal_rate, "soli_rate" => soli_rate; class = ["SimLevIncomeRate"])
end

"""
    income_tariff(taxable_income, tariff = nothing)

$(_BLK_DOC_KOPF)

# Argumente
- `taxable_income`: `income_tariff`: Zu versteuerndes Einkommen (zvE) in EUR je Kalenderjahr **ohne** die
  Kapitalerträge und § 23-Gewinne der Simulation; Pflicht. Eine Zahl (gilt für alle Jahre), ein nach
  Kalenderjahren benannter Zahlenvektor (z. B. `(2024 = 50000, 2025 = 52000)`) oder ein `data.frame` mit den
  Spalten `year` und `taxable_income` (oder genau zwei Spalten Jahr, Betrag). Fehlt ein Kalenderjahr der
  Simulation, bricht `simulation()` mit Fehler ab. Die Engine rechnet dann mit dem Einkommensteuertarif
  (Abschnitt „Einkommensteuertarif“ in `simulation`). Für `withdrawal_simulation` gilt das zvE je
  **Planjahr**, nominal wie angegeben: eine Zahl für alle Planjahre oder ein Vektor **ohne** Namen mit einem
  Wert je Planjahr (in `simulation()` ein Fehler); nach Kalenderjahren benannt nur mit einem `SimLevResult`
  als `start_value`. Das `income` von `withdrawal_simulation()` zählt nicht zum zvE; einen steuerpflichtigen
  Teil (etwa einer Rente) selbst in `taxable_income` einrechnen.
- `tariff`: `income_tariff`: `nothing` (Standard: neueste mitgelieferte Datei `steuertarif_<VZ>.csv`, derzeit
  VZ 2026; siehe `tax_tariff`), ein Dateipfad (wird beim Anlegen mit
  `tax_tariff` gelesen) oder ein Objekt aus `tax_tariff`.

$(_BLK_DOC_SCHLUSS)

# Beispiel
```julia
using SimLev
println(tax_profile(; income = income_tariff(60000)))
```
"""
function income_tariff(taxable_income_pos = _UNSET, tariff_pos = nothing; taxable_income = taxable_income_pos,
                       tariff = tariff_pos)
    @nospecialize
    if taxable_income isa _Unset || taxable_income === nothing
        chk_stop("a.m_income_tariff")
    end
    _blk_check_taxable_income(taxable_income, Int[], "income_tariff"; plan_ok = true)   # auch je Planjahr
    if tariff !== nothing && !inherits(tariff, "SimLevTaxTariff")
        tariff isa AbstractString ||
            chk_stop("a.m_income_tariff_2")
        tariff = tax_tariff(tariff)
    end
    return RList("taxable_income" => taxable_income, "tariff" => tariff; class = ["SimLevIncomeTariff"])
end

"""
    harvest_rule(day = "12-15", loss_pot = true, cost_check = true)

$(_BLK_DOC_KOPF)

# Argumente
- `day`: `harvest_rule`: Termin als `"MM-TT"` (Standard `"12-15"`); genutzt wird der erste Handelstag ab
  diesem Datum, vor dem 31.12. (sonst Fehler). Nur Ziffern 0--9; seit 1.6.4 Monat 01 bis 12 und Tag 01 bis 31.
  Seit 1.7.0 je Anlage ihr erster eigener Handelstag ab dem Termin; handelt sie bis zum 30.12. nicht mehr, erntet
  sie an ihrem letzten Handelstag vor dem Termin (Hinweis; bis 1.6.6 entfiel die Ernte des Jahres).
- `loss_pot`: `harvest_rule`: Auch den Verlusttopf durch realisierte Gewinne nutzen? Standard true: realisierte
  Gewinne gehen zuerst gegen den Verlusttopf (§ 20 Abs. 6 EStG), die Ernte reicht bis Verlusttopf plus freier
  Pauschbetrag; seit 1.7.0 nur, wenn sie dabei Pauschbetrag nutzt (den Topf allein zu verbrauchen spart keine
  Steuer, er verfällt nicht). false: mit Verlusttopf keine Ernte (der Pauschbetrag bliebe ungenutzt).
- `cost_check`: `harvest_rule`: Nur ernten, wenn die Steuerersparnis (Steuersatz mal genutzter Sparer-
  Pauschbetrag) den Wertverlust durch Verkauf und Rückkauf (Spread und Ordergebühren beider Seiten, zum Kurs des
  Tages) übersteigt? Standard true (seit 1.7.0); false erntet wie bis 1.6.6 auch, wenn die Kosten höher sind.

$(_BLK_DOC_SCHLUSS)

# Beispiel
```julia
using SimLev
println(tax_profile(; harvest = harvest_rule("12-15")))
```
"""
function harvest_rule(day_pos = "12-15", loss_pot_pos = true, cost_check_pos = true; day = day_pos,
                      loss_pot = loss_pot_pos, cost_check = cost_check_pos)
    @nospecialize
    day, loss_pot, cost_check = chk_scalar(day), chk_scalar(loss_pot), chk_scalar(cost_check)
    # wie R: nur ASCII-Ziffern, kein Zeilenende (seit 1.6.4)
    # seit 1.6.4 Monat 01-12 und Tag 01-31
    if !(day isa AbstractString) || !occursin(r"^(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])\z", day) || day >= "12-31"
        chk_stop("a.m_harvest_rule")   # seit 1.6.4 mit den Bereichen (F8)
    end
    _blk_lgl("harvest_rule", loss_pot, "loss_pot")
    _blk_lgl("harvest_rule", cost_check, "cost_check")
    x = RList("day" => day, "loss_pot" => loss_pot; class = ["SimLevHarvestRule"])
    # seit 1.6.7: Prüfung der Kosten; Feld nur, wenn nicht der Standard (sonst derselbe Baustein wie bis 1.6.6)
    cost_check === true || (x["cost_check"] = false)
    return x
end

"""
    tax_profile(rate = 26.375; church_tax = 0, sparer_pauschbetrag = 1000,
                private_sale_threshold = 1000, base_rate = nothing, guenstigerpruefung = false,
                income = nothing, harvest = nothing)

$(_BLK_DOC_KOPF)

# Argumente
- `rate`: `tax_profile`: Kapitalertragsteuersatz inkl. Solidaritätszuschlag **in Prozent** (z. B. `26.375` =
  25 % KapESt + 5,5 % Soli), zulässig 0 bis 100. Werte zwischen 0 und 1 (vermutlich ein Anteil) werden mit
  Warnung als Prozent gelesen. Gilt nur ohne Kirchensteuer: `rate` zusammen mit `church_tax > 0` ergibt einen
  Fehler, seit 1.7.0 auch, wenn eine Studie `church_tax` über den Pfad `"tax.church_tax"` zu einem Profil mit
  eigenem Satz setzt (bis 1.6.6 wurde der eigene Satz dann still durch den Satz nach § 32d Abs. 1 EStG ersetzt).
  Standard: `26.375`.
- `church_tax`: `tax_profile`: Kirchensteuersatz in Prozent (`8` oder `9`; Standard `0`). Setzt den
  Abgeltungsteuersatz nach § 32d Abs. 1 EStG (25 % / (1 + 0,25 k) zuzüglich Solidaritätszuschlag und
  Kirchensteuer), z. B. 27,99 % bei 9 %. Auf die Einkommensteuer (§ 23-Steuer mit `income_rate()`,
  persönlicher Satz der Günstigerprüfung) wird die Kirchensteuer als `church_tax` Prozent der Einkommensteuer
  aufgeschlagen. Mit `income_tariff()` ist die Kirchensteuer `church_tax` Prozent der Einkommensteuer und wird
  als Sonderausgabe im Jahr ihrer Zahlung berücksichtigt. Zulässig ist eine Zahl von 0 bis 100; Werte zwischen
  0 und 1 (Anteil statt Prozent) und über 9 werden mit Warnung angenommen.
- `sparer_pauschbetrag`: `tax_profile`: Jährlicher Sparer-Pauschbetrag in EUR (Freibetrag; `2000` bei
  Zusammenveranlagung); `0` heißt ohne Pauschbetrag. Genutzt wird höchstens der positive Jahressaldo der
  Kapitalerträge nach Verlustverrechnung (§ 20 Abs. 9 Satz 4, § 43a Abs. 3 EStG), Verlusttopf vor Pauschbetrag
  (siehe `simulation`). Eine einzelne endliche Zahl `>= 0` (sonst Fehler). Standard: `1000`.
- `private_sale_threshold`: `tax_profile`: Jährliche Freigrenze nach § 23 Abs. 3 Satz 5 EStG in EUR, für alle
  Jahre gleich. Ab Erreichen der Freigrenze ist der Jahressaldo abzüglich Verlustvortrag steuerpflichtig (BFH
  IX R 27/04), darunter steuerfrei. Eine einzelne endliche Zahl `>= 0` (sonst Fehler). Standard: `1000`.
- `base_rate`: `tax_profile`: Basiszins für die Vorabpauschale: `nothing` (Standard: keine Vorabpauschale),
  eine Zahl **in Prozent** (z. B. `2.55` = 2,55 %; negativ erlaubt und wie 0 behandelt) oder der Name einer
  Spalte in `data` mit täglichen Basiszinswerten in Prozent (wie `risk_free`; seit 1.6.4 Zahlen ohne `NA`, Jahre ohne Basiszins
  als 0; für ein Jahr zählt der Wert vom ersten Handelstag, § 18 Abs. 4 InvStG). Zahlen zwischen 0 und 0,05 (vermutlich Anteil)
  werden mit Warnung als Prozent gelesen, für eine Spalte gilt dieselbe Schwelle für den Median; fehlt die
  Spalte, bricht `simulation()` mit Fehler ab. Seit 1.7.0 gibt `simulation()` mit `nothing` und mindestens einem
  Investmentfonds einen Hinweis aus: ohne Basiszins fehlt die Vorabpauschale, bis zum Verkauf erscheinen
  Depotwert zu hoch und Steuern zu niedrig (ein Basiszins gilt nicht für alle Jahre).
- `guenstigerpruefung`: `tax_profile`: Günstigerprüfung nach § 32d Abs. 6 EStG anwenden? Mit `income_rate()`
  wird statt `rate` der persönliche Satz (mit Soli und Kirchensteuer) verwendet, wenn die Belastung
  einschließlich Zuschlagsteuern niedriger ist; ohne Grenzsteuersatz warnt `simulation()` und rechnet mit der
  Abgeltungsteuer. Mit `income_tariff()` wird unterjährig die Abgeltungsteuer einbehalten und im
  Jahresabschluss mit dem Tarif verglichen; die Differenz wird erstattet. Standard: `false`.
- `income`: `tax_profile`: Einkommen für § 23 EStG und die Günstigerprüfung: `nothing` (Standard; sind §
  23-Gewinne steuerpflichtig, werden 42 % angesetzt, mit Warnung in `simulation()`), `income_rate()` (fester
  Grenzsteuersatz) oder `income_tariff()` (Einkommensteuertarif); beide Wege schließen sich aus.
- `harvest`: `tax_profile`: `nothing` (Standard) oder `harvest_rule()`: Einmal je Jahr werden bei Fonds und §
  20-Produkten Gewinne bis zum noch freien Sparer-Pauschbetrag (und mit `loss_pot` bis zur Höhe des
  Verlusttopfs) realisiert und sofort wieder angelegt („Freibetrag ausschöpfen“); Spread und Gebühren fallen
  für Verkauf und Kauf an.
  Seit 1.7.0 zählen die übrigen Verkäufe des Tages mit (Tages-Batch): reicht der freie Betrag nicht für alle
  Anlagen, erhält jede den Anteil ihres erntbaren Gewinns (bis 1.6.6 die zuerst genannte alles); geerntet wird
  nur, wenn dabei Sparer-Pauschbetrag genutzt wird, mit `cost_check` nur, wenn die Steuerersparnis Spread und
  Gebühren übersteigt, und nicht am Tag der Liquidation (alle Gewinne werden dort ohnehin realisiert).

$(_BLK_DOC_SCHLUSS)

# Beispiel
```julia
using SimLev
println(tax_profile(; church_tax = 9, base_rate = 2.29, income = income_rate(42), harvest = harvest_rule()))
```
"""
function tax_profile(rate_pos = _UNSET; rate = rate_pos, church_tax = 0, sparer_pauschbetrag = 1000,
                     private_sale_threshold = 1000, base_rate = nothing, guenstigerpruefung = false, income = nothing,
                     harvest = nothing)
    @nospecialize
    who = "tax_profile"
    rate_given = !(rate isa _Unset)
    rate = chk_scalar(_val(rate, 26.375))
    church_tax, sparer_pauschbetrag, private_sale_threshold, base_rate, guenstigerpruefung = (
        chk_scalar(v) for v in (church_tax, sparer_pauschbetrag, private_sale_threshold, base_rate, guenstigerpruefung))
    if !_is_num(rate) || isnan(Float64(rate)) || rate < 0 || rate > 100
        chk_stop("e.steuersatz")
    end
    _blk_frac_warn(who, rate, "rate")
    if church_tax !== nothing
        if !_is_num(church_tax) || isnan(Float64(church_tax)) || church_tax < 0 || church_tax > 100
            chk_stop("a.m_tax_profile")
        end
        if 0 < church_tax < 1
            @warn chk_msg("e.kirchensteuer_anteil", r_format1(church_tax), r_format1(church_tax), r_format1(church_tax * 100))
        elseif church_tax > 9
            @warn chk_msg("e.kirchensteuer_hoch", r_format1(church_tax))
        end
        if church_tax > 0 && rate_given
            chk_stop("a.m_tax_profile_2")
        end
    end
    _blk_num(who, sparer_pauschbetrag, "sparer_pauschbetrag", "eine einzelne endliche Zahl >= 0 (EUR je Jahr, z. B. 1000; 0 = ohne)")
    _blk_num(who, private_sale_threshold, "private_sale_threshold", "eine einzelne endliche Zahl >= 0 (Freigrenze in EUR, z. B. 1000)")
    msg = chk_msg("a.m_tax_profile_3")
    if base_rate isa AbstractString
        isempty(base_rate) && error(msg)
    else
        base_rate !== nothing && !_blk_one(base_rate) && error(msg)
        _blk_frac_warn(who, base_rate, "base_rate", 0.05)
    end
    _blk_lgl(who, guenstigerpruefung, "guenstigerpruefung")
    if income !== nothing && !(inherits(income, "SimLevIncomeRate") || inherits(income, "SimLevIncomeTariff"))
        chk_stop("a.m_tax_profile_4")
    end
    if harvest !== nothing && !inherits(harvest, "SimLevHarvestRule")
        chk_stop("a.m_tax_profile_5")
    end
    return RList("rate" => rate, "church_tax" => church_tax, "sparer_pauschbetrag" => sparer_pauschbetrag,
                 "private_sale_threshold" => private_sale_threshold, "base_rate" => base_rate,
                 "guenstigerpruefung" => guenstigerpruefung, "income" => income, "harvest" => harvest;
                 class = ["SimLevTaxProfile"])
end

"""
    funds_costs(fee = 0.95, performance_fee = 5)

$(_BLK_DOC_KOPF)

# Argumente
- `fee`: `funds_costs`: Jährliche Verwaltungsgebühr (Fondskostenquote) **in Prozent** (z. B. `0.95`), im
  Wrapper täglich je Kalendertag vom Anteilswert abgezogen. Zulässig 0 bis 100 (sonst Fehler). Standard:
  `0.95`.
- `performance_fee`: `funds_costs`: Performancegebühr **in Prozent** des Wertzuwachses des Anteilswerts über
  dem Höchststand (High-Water-Mark über die ganze Laufzeit); im Wrapper täglich abgegrenzt und am letzten
  Datentag jedes Kalenderjahres festgeschrieben. Zulässig 0 bis 100 (sonst Fehler). Standard: `5`.

$(_BLK_DOC_SCHLUSS)

# Beispiel
```julia
using SimLev
println(funds_costs(0.5, 10))
```
"""
function funds_costs(fee_pos = 0.95, performance_fee_pos = 5; fee = fee_pos, performance_fee = performance_fee_pos)
    @nospecialize
    fee, performance_fee = chk_scalar(fee), chk_scalar(performance_fee)
    for (a, x) in (("fee", fee), ("performance_fee", performance_fee))
        if !_is_num(x) || isnan(Float64(x)) || x < 0 || x > 100
            error(chk_msg("a.m_funds_costs", a, (a == "fee" ? "0.95 für 0,95 % p. a." : "5 für 5 %")))
        end
    end
    _blk_frac_warn("funds_costs", performance_fee, "performance_fee")   # seit 1.6.5; fee nicht (0.95 üblich)
    return RList("fee" => fee, "performance_fee" => performance_fee; class = ["SimLevFundsCosts"])
end

# ── Druckmethoden ─────────────────────────────────────────────────────────────

function _print_sim_costs(io::IO, x)
    rows = ["Ordergebühr" => _blk_fee_text(x["order_fee"]),
            "Sparplan-Gebühr" => x["dca_fee"] === nothing ? "wie Ordergebühr" : _blk_fee_text(x["dca_fee"])]
    cf = get(x, "custody_fee", nothing)   # seit 1.6.5
    cf === nothing || push!(rows, "Depotgebühr" => _blk_custody_text(cf))
    _blk_print(io, "Kosten (sim_costs)", rows)
end

function _print_dca_plan(io::IO, x)
    _blk_print(io, "Sparplan (dca_plan)",
               vcat(["Betrag" => "$(_blk_fmt(x["value"])) EUR je Termin",
                     "Termine" => _blk_sched_text(x["span"], x["unit"], x["days"], x["anchor"]),
                     "Bezugsdatum" => _blk_start_text(x["start"]),
                     "Erster Simulationstag" => _is_true(x["skip"]) ? "ausgelassen" : "mit Termin",
                     "Verteilung" => _is_true(x["fill_deficits"]) ? "zuerst Wert-Defizite auffüllen, Rest nach Strategie-Gewichten" :
                                     "nach Strategie-Gewichten"],
                    # seit 1.6.7: nur, wenn nicht der Standard (zeitgewichteter Wertindex)
                    get(x, "drawdown", nothing) == "worth" ? ["Drawdowns" => "auf dem Depotwert (mit Einzahlungen)"] :
                    Pair{String,String}[]))
end

function _print_rebalance_plan(io::IO, x)
    ev = x["event_col"] !== nothing
    repl = ev && x["event_mode"] == "replace"
    rows = Pair{String,String}[
        "Termine" => repl ? "keine (nur Ereignisse)" : _blk_sched_text(x["span"], x["unit"], x["days"], x["anchor"]),
        "Ereignisse" => !ev ? "keine" : "Spalte '$(x["event_col"])' ($(repl ? "statt der Termine" : "zusätzlich zu den Terminen"))"]
    if ev && x["event_weight"] !== nothing
        w = x["event_weight"]
        ps = w isa RVector ? [string(k) => v for (k, v) in zip(something(w.names, fill("", length(w.values))), w.values)] : _kvpairs(w)
        push!(rows, "Gewichte" => join(("$k = $(v isa AbstractString ? v : r_as_character(v))" for (k, v) in ps), ", "))
    end
    push!(rows, "Toleranzband" => x["thresh"] === nothing ? "keines (an jedem Termin)" :
                                  "$(_blk_fmt(x["thresh"])) $(x["thresh_type"] == "relative" ? "% des Zielgewichts" : "Prozentpunkte")")
    repl || push!(rows, "Bezugsdatum" => _blk_start_text(x["start"]))
    push!(rows, "Erster Simulationstag" => _is_true(x["skip"]) ? "ausgelassen" : "mit Termin")
    _blk_print(io, "Rebalancing (rebalance_plan)", rows)
end

function _print_split_rule(io::IO, x)
    t = x["thresh"]
    _blk_print(io, "Splits (split_rule)", ["Split" => "über $(_blk_fmt(t[2])) auf Kurs 100",
                                           "Zusammenlegung" => "unter $(_blk_fmt(t[1])) auf Kurs 100"])
end

function _blk_income_text(x)
    x === nothing && return "nicht angegeben"
    if inherits(x, "SimLevIncomeRate")
        return "Grenzsteuersatz $(_blk_fmt(x["marginal_rate"])) %" *
               (x["soli_rate"] != 0 ? " mit Soli $(_blk_fmt(x["soli_rate"])) %" : "")
    end
    ti = x["taxable_income"]
    return "Tarif ($(x["tariff"] === nothing ? "mitgelieferte Tarifdatei" : "eigener Tarif"), zvE " *
           (_blk_scalar_income(ti) ? "$(_blk_fmt(_num_vec(ti)[1])) EUR je Jahr" : "je Kalenderjahr") * ")"
end

_blk_harvest_text(x) = x === nothing ? "nein" :
    "jährlich ab $(x["day"]), Verlusttopf $(_is_true(x["loss_pot"]) ? "mitgenutzt" : "nicht genutzt")" *
    (get(x, "cost_check", true) === false ? ", ohne Kostenprüfung" : "")

function _print_income_rate(io::IO, x)
    _blk_print(io, "Einkommen (income_rate)",
               ["Grenzsteuersatz" => "$(_blk_fmt(x["marginal_rate"])) %",
                "Soli" => x["soli_rate"] != 0 ? "$(_blk_fmt(x["soli_rate"])) %" : "ohne"])
end

function _print_income_tariff(io::IO, x)
    ti = x["taxable_income"]
    _blk_print(io, "Einkommen (income_tariff)",
               ["zvE" => _blk_scalar_income(ti) ? "$(_blk_fmt(_num_vec(ti)[1])) EUR je Jahr" : "je Kalenderjahr",
                "Tarif" => x["tariff"] === nothing ? "mitgelieferte Tarifdatei" : "eigener Tarif"])
end

function _print_harvest_rule(io::IO, x)
    _blk_print(io, "Freibetrag nutzen (harvest_rule)",
               ["Termin" => "jährlich ab $(x["day"]) (MM-TT, nächster Handelstag)",
                "Verlusttopf" => _is_true(x["loss_pot"]) ? "mitgenutzt" : "nicht genutzt",
                "Kosten" => get(x, "cost_check", true) === false ? "ohne Prüfung" :
                            "nur ernten, wenn die Steuerersparnis Spread und Gebühren übersteigt"])
end

function _print_tax_profile(io::IO, x)
    ct = x["church_tax"] === nothing ? 0 : x["church_tax"]
    br = x["base_rate"]
    _blk_print(io, "Steuern (tax_profile)",
               ["Abgeltungsteuer" => ct > 0 ? "mit Kirchensteuer $(_blk_fmt(ct)) % (Satz nach § 32d Abs. 1 EStG)" :
                                     "$(_blk_fmt(x["rate"])) %",
                "Sparer-Pauschbetrag" => x["sparer_pauschbetrag"] == 0 ? "keiner" :
                                         "$(_blk_fmt(x["sparer_pauschbetrag"])) EUR je Jahr",
                "Freigrenze § 23" => "$(_blk_fmt(x["private_sale_threshold"])) EUR",
                "Basiszins" => br === nothing ? "keiner (keine Vorabpauschale)" :
                               br isa AbstractString ? "Spalte '$br'" : "$(_blk_fmt(br)) %",
                "Günstigerprüfung" => _is_true(x["guenstigerpruefung"]) ? "ja" : "nein",
                "Einkommen" => _blk_income_text(x["income"]),
                "Freibetrag nutzen" => _blk_harvest_text(x["harvest"])])
end

function _print_funds_costs(io::IO, x)
    _blk_print(io, "Fondskosten (funds_costs)",
               ["Fondskosten" => "$(_blk_fmt(x["fee"])) % p. a.",
                "Performancegebühr" => "$(_blk_fmt(x["performance_fee"])) % des Wertzuwachses über dem Höchststand"])
end

register_print!("SimLevSimCosts", _print_sim_costs)
register_print!("SimLevDcaPlan", _print_dca_plan)
register_print!("SimLevRebalancePlan", _print_rebalance_plan)
register_print!("SimLevSplitRule", _print_split_rule)
register_print!("SimLevIncomeRate", _print_income_rate)
register_print!("SimLevIncomeTariff", _print_income_tariff)
register_print!("SimLevHarvestRule", _print_harvest_rule)
register_print!("SimLevTaxProfile", _print_tax_profile)
register_print!("SimLevFundsCosts", _print_funds_costs)

# ── Übersetzer ────────────────────────────────────────────────────────────────

"""
Bausteine prüfen und in die Argumente der Engine übersetzen (R: `.sim_from_blocks`).

`rebalance_plan()` heißt `balance_mode = true`; nur mit `event_col`,
`event_mode = "replace"` und `skip = true` wird `balance_mode = false`.
`sparer_pauschbetrag = 0` heißt `use_sparer_pauschbetrag = false`.
Rückgabe: `Vector{Pair{Symbol,Any}}` der Schlüsselwörter von `_simulation_flat`.
"""
function _sim_from_blocks(costs, dca, rebalance, splits, tax)
    @nospecialize
    _blk_check(costs, "SimLevSimCosts", "costs", "sim_costs")
    _blk_check(dca, "SimLevDcaPlan", "dca", "dca_plan")
    _blk_check(rebalance, "SimLevRebalancePlan", "rebalance", "rebalance_plan")
    _blk_check(splits, "SimLevSplitRule", "splits", "split_rule")
    _blk_check(tax, "SimLevTaxProfile", "tax", "tax_profile")
    a = Pair{Symbol,Any}[:order_fee => costs === nothing ? nothing : costs["order_fee"],
                         :dca_fee => costs === nothing ? nothing : costs["dca_fee"]]
    # seit 1.6.5
    (costs !== nothing && get(costs, "custody_fee", nothing) !== nothing) && push!(a, :custody_fee => costs["custody_fee"])
    if dca !== nothing
        append!(a, Pair{Symbol,Any}[:dca_mode => true, :dca_value => dca["value"], :dca_span => dca["span"],
                                    :dca_days => dca["days"], :dca_unit => dca["unit"], :dca_anchor => dca["anchor"],
                                    :dca_start => dca["start"], :dca_skip => dca["skip"],
                                    :balance_dca => dca["fill_deficits"],
                                    :dca_drawdown => something(get(dca, "drawdown", nothing), "twr_index"),
                                    # extra: intern (planning_lumpsum_vs_dca, seit 1.6.7)
                                    :dca_extra => something(get(dca, "extra", nothing), 0.0)])
    end
    if rebalance !== nothing
        events_only = rebalance["event_col"] !== nothing && rebalance["event_mode"] == "replace"
        append!(a, Pair{Symbol,Any}[:balance_mode => !(events_only && _is_true(rebalance["skip"])),
                                    :balance_span => rebalance["span"], :balance_days => rebalance["days"],
                                    :balance_unit => rebalance["unit"], :balance_anchor => rebalance["anchor"],
                                    :balance_start => rebalance["start"], :balance_skip => rebalance["skip"],
                                    :balance_thresh => rebalance["thresh"], :balance_thresh_type => rebalance["thresh_type"],
                                    :event_col => rebalance["event_col"], :event_mode => rebalance["event_mode"],
                                    :event_weight => rebalance["event_weight"]])
    end
    splits === nothing || append!(a, Pair{Symbol,Any}[:split_mode => true, :split_thresh => splits["thresh"]])
    if tax !== nothing
        br = tax["base_rate"]
        chr = br isa AbstractString
        append!(a, Pair{Symbol,Any}[:tax_mode => "person", :tax_rate => tax["rate"], :church_tax => tax["church_tax"],
                                    :sparer_pauschbetrag => tax["sparer_pauschbetrag"],
                                    :use_sparer_pauschbetrag => tax["sparer_pauschbetrag"] > 0,
                                    :private_sale_threshold => tax["private_sale_threshold"],
                                    :base_rate => chr ? nothing : br, :base_rate_flex => chr,
                                    :base_rate_data => chr ? br : nothing,
                                    :use_guenstigerpruefung => tax["guenstigerpruefung"]])
        inc = tax["income"]
        if inherits(inc, "SimLevIncomeRate")
            append!(a, Pair{Symbol,Any}[:marginal_tax_rate => inc["marginal_rate"],
                                        :include_soli_on_income_tax => inc["soli_rate"] != 0,
                                        :soli_rate_income_tax => inc["soli_rate"]])
        elseif inherits(inc, "SimLevIncomeTariff")
            append!(a, Pair{Symbol,Any}[:taxable_income => inc["taxable_income"], :tax_tariff => inc["tariff"]])
        end
        h = tax["harvest"]
        h === nothing || append!(a, Pair{Symbol,Any}[:harvest_mode => true, :harvest_day => h["day"],
                                                     :harvest_loss_pot => h["loss_pot"],
                                                     :harvest_cost_check => get(h, "cost_check", true) !== false])
    end
    return a
end

# ── Aufrufer von simulation(): sim_args und Pfade ────────────────
# R: Abschnitt „Aufrufer von simulation()“ in r/R/sim_blocks.R. sim_args der Aufrufer sind Argumente von
# simulation() (auch Bausteine); Raster und Suchräume sprechen Parameter der Bausteine mit Pfad an
# („dca.value“, „rebalance.thresh“, „tax.income.marginal_rate“). Alte flache Namen ergeben einen Fehler.

const _SIM_TOP = ("start_value", "costs", "dca", "rebalance", "splits", "tax", "risk_free", "fractions",
                  "liquidate", "details", "cash_rate")
const _SIM_BLOCKS = ["costs" => "sim_costs", "dca" => "dca_plan", "rebalance" => "rebalance_plan",
                     "splits" => "split_rule", "tax" => "tax_profile"]
const _SIM_BLOCK_PARAMS = Dict{String,Vector{String}}(
    "sim_costs" => ["order_fee", "dca_fee", "custody_fee"],
    "dca_plan" => ["value", "span", "days", "unit", "anchor", "start", "skip", "fill_deficits", "drawdown"],
    "rebalance_plan" => ["span", "days", "unit", "anchor", "start", "skip", "thresh", "thresh_type", "event_col",
                         "event_mode", "event_weight"],
    "split_rule" => ["thresh"],
    "tax_profile" => ["rate", "church_tax", "sparer_pauschbetrag", "private_sale_threshold", "base_rate",
                      "guenstigerpruefung", "income", "harvest"],
    "income_rate" => ["marginal_rate", "soli_rate"],
    "income_tariff" => ["taxable_income", "tariff"],
    "harvest_rule" => ["day", "loss_pot", "cost_check"])
const _SIM_SUB = Dict{String,Vector{String}}("income" => ["income_rate", "income_tariff"], "harvest" => ["harvest_rule"])
const _SIM_CLASS_CTOR = Dict("SimLevIncomeRate" => "income_rate", "SimLevIncomeTariff" => "income_tariff",
                             "SimLevHarvestRule" => "harvest_rule")
# alte flache Argumente: Name => (Pfad, Hinweis); leerer Hinweis = aus dem Pfad gebildet
const _SIM_FLAT = Dict{String,Tuple{String,String}}(
    "spread" => ("", "den Spread je Asset (asset_config(spread = …))"),
    "dca_mode" => ("", "dca = dca_plan(…) (NULL = ohne Sparplan)"),
    "dca_value" => ("dca.value", ""), "dca_span" => ("dca.span", ""), "dca_days" => ("dca.days", ""),
    "dca_unit" => ("dca.unit", ""), "dca_anchor" => ("dca.anchor", ""), "dca_start" => ("dca.start", ""),
    "dca_skip" => ("dca.skip", ""), "balance_dca" => ("dca.fill_deficits", ""),
    "balance_mode" => ("", "rebalance = rebalance_plan(…) (NULL = ohne Rebalancing)"),
    "balance_span" => ("rebalance.span", ""), "balance_days" => ("rebalance.days", ""),
    "balance_unit" => ("rebalance.unit", ""), "balance_anchor" => ("rebalance.anchor", ""),
    "balance_start" => ("rebalance.start", ""), "balance_skip" => ("rebalance.skip", ""),
    "balance_thresh" => ("rebalance.thresh", ""), "balance_thresh_type" => ("rebalance.thresh_type", ""),
    "event_col" => ("rebalance.event_col", ""), "event_mode" => ("rebalance.event_mode", ""),
    "event_weight" => ("rebalance.event_weight", ""),
    "split_mode" => ("", "splits = split_rule(…) (NULL = ohne Splits)"),
    "split_thresh" => ("splits.thresh", ""),
    "tax_mode" => ("", "tax = tax_profile(…) (NULL = ohne)"),
    "tax_rate" => ("tax.rate", ""), "church_tax" => ("tax.church_tax", ""),
    "sparer_pauschbetrag" => ("tax.sparer_pauschbetrag", ""),
    "use_sparer_pauschbetrag" => ("", "tax = tax_profile(sparer_pauschbetrag = 0) (0 = ohne Pauschbetrag)"),
    "private_sale_threshold" => ("tax.private_sale_threshold", ""), "base_rate" => ("tax.base_rate", ""),
    "base_rate_flex" => ("", "tax = tax_profile(base_rate = \"<Spalte>\")"),
    "base_rate_data" => ("tax.base_rate", "tax = tax_profile(base_rate = \"<Spalte>\")"),
    "use_guenstigerpruefung" => ("tax.guenstigerpruefung", ""),
    "marginal_tax_rate" => ("tax.income.marginal_rate", ""),
    "include_soli_on_income_tax" => ("", "tax = tax_profile(income = income_rate(marginal_rate, soli_rate = …))"),
    "soli_rate_income_tax" => ("tax.income.soli_rate", ""),
    "taxable_income" => ("tax.income.taxable_income", ""), "tax_tariff" => ("tax.income.tariff", ""),
    "harvest_mode" => ("", "tax = tax_profile(harvest = harvest_rule(…))"),
    "harvest_day" => ("tax.harvest.day", ""), "harvest_loss_pot" => ("tax.harvest.loss_pot", ""),
    "order_fee" => ("costs.order_fee", ""), "dca_fee" => ("costs.dca_fee", ""))

_sim_block_ctor(b) = (i = findfirst(p -> p.first == b, _SIM_BLOCKS); i === nothing ? nothing : _SIM_BLOCKS[i].second)

function _sim_path_hint(path::AbstractString)
    s = split(path, ".")
    ctor = _sim_block_ctor(s[1])
    length(s) == 2 && return "$(s[1]) = $ctor($(s[2]) = …)"
    sub = first(c for c in _SIM_SUB[s[2]] if s[3] in _SIM_BLOCK_PARAMS[c])
    return "$(s[1]) = $ctor($(s[2]) = $sub($(s[3]) = …))"
end

function _sim_path_text()
    parts = String[]
    for (b, ctor) in _SIM_BLOCKS
        p = copy(_SIM_BLOCK_PARAMS[ctor])
        sub = String[]
        for sname in p
            haskey(_SIM_SUB, sname) || continue
            seen = String[]
            for c in _SIM_SUB[sname], q in _SIM_BLOCK_PARAMS[c]
                q in seen || push!(seen, q)
            end
            append!(sub, ["$sname.$q" for q in seen])
        end
        push!(parts, "$b ($(join(vcat(p, sub), ", ")))")
    end
    return join(parts, "; ")
end

function _sim_path_ok(p::AbstractString)
    s = split(p, ".")
    (length(s) < 2 || length(s) > 3 || any(isempty, s)) && return false
    ctor = _sim_block_ctor(s[1])
    ctor === nothing && return false
    s[2] in _SIM_BLOCK_PARAMS[ctor] || return false
    return length(s) == 2 || (haskey(_SIM_SUB, s[2]) && any(c -> s[3] in _SIM_BLOCK_PARAMS[c], _SIM_SUB[s[2]]))
end

"Namen von sim_args, Raster oder Suchraum prüfen (R: `.sim_check_names`)."
function _sim_check_names(nms, who)
    for k0 in nms
        k = String(string(k0))
        k in _SIM_TOP && continue
        if haskey(_SIM_FLAT, k)
            path, hint = _SIM_FLAT[k]
            isempty(hint) && (hint = _sim_path_hint(path))
            chk_stop("a.m_sim_check_names", who, k, hint, isempty(path) ? "" : " (Pfad \"$path\")")
        end
        if occursin('.', k)
            _sim_path_ok(k) ||
                chk_stop("a.m_sim_check_names_2", who, k, _sim_path_text())
            continue
        end
        error(chk_msg("a.m_sim_check_names_3", who, isempty(k) ? "ohne Namen" : k, join(_SIM_TOP, ", ")))
    end
    return nothing
end

"Schlüssel-Wert-Paare (String-Schlüssel) aus RList, NamedTuple, Dict oder Pair-Vektor."
function _sim_kv(x)
    @nospecialize
    x === nothing && return Pair{String,Any}[]
    x isa RList && return Pair{String,Any}[String(k) => v for (k, v) in x]
    x isa NamedTuple && return Pair{String,Any}[String(k) => v for (k, v) in pairs(x)]
    x isa AbstractDict && return Pair{String,Any}[String(string(k)) => v for (k, v) in x]
    x isa Pair && return Pair{String,Any}[String(string(x.first)) => x.second]
    x isa AbstractVector && all(p -> p isa Pair, x) && return Pair{String,Any}[String(string(p.first)) => p.second for p in x]
    x isa AbstractVector && isempty(x) && return Pair{String,Any}[]
    chk_stop("a.m_sim_kv")
end

const _SIM_CTORS = Dict{String,Function}("sim_costs" => sim_costs, "dca_plan" => dca_plan,
    "rebalance_plan" => rebalance_plan, "split_rule" => split_rule, "tax_profile" => tax_profile,
    "income_rate" => income_rate, "income_tariff" => income_tariff,
    "harvest_rule" => harvest_rule)

_sim_fields(obj) = obj === nothing ? Pair{String,Any}[] : Pair{String,Any}[String(k) => v for (k, v) in obj]
_sim_ctor_call(ctor, f) = _SIM_CTORS[ctor](; (Symbol(k) => v for (k, v) in f)...)
function _sim_fset!(f::Vector{Pair{String,Any}}, k, v)
    i = findfirst(p -> p.first == k, f)
    i === nothing ? push!(f, k => v) : (f[i] = k => v)
    return f
end
_sim_fget(f, k) = (i = findfirst(p -> p.first == k, f); i === nothing ? nothing : f[i].second)

"Baustein aus Feldern neu bauen (R: `.sim_build`)."
function _sim_build(ctor, f, set)
    if ctor == "tax_profile" && !("rate" in set)
        ct = _sim_fget(f, "church_tax")
        if ct isa Real && !isnan(Float64(ct)) && ct > 0
            # seit 1.6.7: ein gespeicherter eigener Satz ist wie im direkten Aufruf ein Fehler (bis 1.6.6 still
            # ersetzt); nur der Standardsatz entfällt
            r = _sim_fget(f, "rate")
            r !== nothing && Float64(r) != 26.375 && chk_stop("a.m_tax_profile_2")
            filter!(p -> p.first != "rate", f)
        end
    end
    if ctor == "rebalance_plan" && !("event_mode" in set) && _sim_fget(f, "event_col") === nothing
        filter!(p -> p.first != "event_mode", f)
    end
    return _sim_ctor_call(ctor, f)
end

_sim_class(x) = (c = r_class(x); isempty(c) ? nothing : c[1])

"""
Argumente für `simulation()` setzen (R: `.sim_args_set`): oberste Ebene wie `modifyList` (`nothing`
entfernt das Argument), Pfade bauen den Baustein neu. Ergebnis: `RList`.
"""
function _sim_args_set(args, over, who)
    @nospecialize
    out = RList(_sim_kv(args)...)
    ov = _sim_kv(over)
    isempty(ov) && return out
    nm = String[p.first for p in ov]
    _sim_check_names(nm, who)
    # seit 1.6.4: doppelte Namen sind ein Fehler (bis dahin galt still der letzte)
    for (i, k) in enumerate(nm)
        k in view(nm, 1:i-1) && chk_stop("argument_doppelt", who, k)
    end
    for (k, v) in ov
        occursin('.', k) && continue
        v === nothing ? (haskey(out, k) && delete!(out, k)) : (out[k] = v)
    end
    paths = [p for p in ov if occursin('.', p.first)]
    isempty(paths) && return out
    blocks = String[]
    for p in paths
        b = String(split(p.first, ".")[1])
        b in blocks || push!(blocks, b)
    end
    for b in blocks
        ctor = _sim_block_ctor(b)
        # seit 1.6.5: ein Wert, der kein Baustein ist, ist ein Fehler (bis 1.6.4 Rohfehler)
        cls = Dict("costs" => "SimLevSimCosts", "dca" => "SimLevDcaPlan", "rebalance" => "SimLevRebalancePlan",
                   "splits" => "SimLevSplitRule", "tax" => "SimLevTaxProfile")[b]
        bv = get(out, b, nothing)
        (bv === nothing || inherits(bv, cls)) || chk_stop("a.m_sim_args_set", who, b, ctor)
        f = _sim_fields(bv)
        set = String[]
        mine = [p for p in paths if split(p.first, ".")[1] == b]
        for p in mine
            s = split(p.first, ".")
            length(s) == 2 || continue
            _sim_fset!(f, String(s[2]), p.second); push!(set, String(s[2]))
        end
        three = [p for p in mine if length(split(p.first, ".")) == 3]
        subs = String[]
        for p in three
            sn = String(split(p.first, ".")[2]); sn in subs || push!(subs, sn)
        end
        for sname in subs
            jj = [p for p in three if split(p.first, ".")[2] == sname]
            ks = [String(split(p.first, ".")[3]) for p in jj]
            base = _sim_fget(f, sname)
            bctor = base === nothing ? nothing : get(_SIM_CLASS_CTOR, something(_sim_class(base), ""), nothing)
            sctor = if bctor !== nothing && all(k -> k in _SIM_BLOCK_PARAMS[bctor], ks)
                bctor
            else
                cand = [c for c in _SIM_SUB[sname] if all(k -> k in _SIM_BLOCK_PARAMS[c], ks)]
                isempty(cand) && error(chk_msg("a.m_sim_args_set_2", who, join(["\"$(p.first)\"" for p in jj], ", "), sname, join(["$c()" for c in _SIM_SUB[sname]], ", ")))
                cand[1]
            end
            sf = sctor == bctor ? _sim_fields(base) : Pair{String,Any}[]
            for (p, k) in zip(jj, ks)
                _sim_fset!(sf, k, p.second)
            end
            _sim_fset!(f, sname, _sim_ctor_call(sctor, sf)); push!(set, sname)
        end
        out[b] = _sim_build(ctor, f, set)
    end
    return out
end

"""`simulation()` mit aufgelösten sim_args aufrufen (R: `.sim_call`); seit 1.6.5 in einer
Studie über den Studienkern (sim_prepared.jl), bitgleich."""
_sim_call(data, strategy, args) = _STUDY_ON[] ? _sim_call_study(data, strategy, args) :
                                  simulation(data, strategy; (Symbol(k) => v for (k, v) in args)...)
