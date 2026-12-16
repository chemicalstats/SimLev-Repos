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
