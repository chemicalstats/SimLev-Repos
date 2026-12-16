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
    # seit 1.7.0: Grundlage der Drawdowns; Feld nur, wenn nicht der Standard (sonst derselbe Baustein wie bis 1.6.6)
    drawdown = _match_arg(drawdown, ("twr_index", "worth"); fn = "dca_plan", arg = "drawdown")
    x = RList("value" => value, "span" => span, "days" => days, "unit" => unit, "anchor" => anchor,
              "start" => start, "skip" => skip, "fill_deficits" => fill_deficits; class = ["SimLevDcaPlan"])
    drawdown != "twr_index" && (x["drawdown"] = drawdown)
    return x
end

function _print_dca_plan(io::IO, x)
    _blk_print(io, "Sparplan (dca_plan)",
               vcat(["Betrag" => "$(_blk_fmt(x["value"])) EUR je Termin",
                     "Termine" => _blk_sched_text(x["span"], x["unit"], x["days"], x["anchor"]),
                     "Bezugsdatum" => _blk_start_text(x["start"]),
                     "Erster Simulationstag" => _is_true(x["skip"]) ? "ausgelassen" : "mit Termin",
                     "Verteilung" => _is_true(x["fill_deficits"]) ? "zuerst Wert-Defizite auffüllen, Rest nach Strategie-Gewichten" :
                                     "nach Strategie-Gewichten"],
                    # seit 1.7.0: nur, wenn nicht der Standard (zeitgewichteter Wertindex)
                    get(x, "drawdown", nothing) == "worth" ? ["Drawdowns" => "auf dem Depotwert (mit Einzahlungen)"] :
                    Pair{String,String}[]))
end

register_print!("SimLevDcaPlan", _print_dca_plan)
