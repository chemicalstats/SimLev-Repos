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
            # seit 1.7.0: ein gespeicherter eigener Satz ist wie im direkten Aufruf ein Fehler (bis 1.6.6 still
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
