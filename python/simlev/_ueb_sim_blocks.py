"""Bausteine für ``simulation()`` (Gegenstück zu ``r/R/ueb_sim_blocks.R``).

Diese Datei enthält: _SIM_TOP, _SIM_BLOCKS, _SIM_BLOCK_PARAMS, _SIM_SUB, _SIM_CLASS_CTOR, _SIM_FLAT,
  _sim_path_hint(), _sim_path_text(), _sim_path_ok(), _sim_check_names(), _CTORS, _ctor(), _sim_fields(),
  _sim_build(), _class_of(), _sim_args_set().
"""
from __future__ import annotations

import inspect
import math


from ._sim_base import _stop
from ._r.rformat import _is_num
from ._ipr_pruefen import chk_msg   # seit 1.6.5
from ._ipr_pruefen import _to_float


# ── Aufrufer von simulation(): sim_args und Pfade ────────────────
# R: Abschnitt „Aufrufer von simulation()“ in r/R/ueb_sim_blocks.R. sim_args der Aufrufer sind Argumente von
# simulation() (auch Bausteine); Raster und Suchräume sprechen Parameter der Bausteine mit Pfad an
# („dca.value“, „rebalance.thresh“, „tax.income.marginal_rate“). Alte flache Namen ergeben einen Fehler.

_SIM_TOP = ("start_value", "costs", "dca", "rebalance", "splits", "tax", "risk_free", "fractions",
            "liquidate", "details", "cash_rate")
_SIM_BLOCKS = {"costs": "sim_costs", "dca": "dca_plan", "rebalance": "rebalance_plan", "splits": "split_rule",
               "tax": "tax_profile"}
_SIM_BLOCK_PARAMS = {
    "sim_costs": ("order_fee", "dca_fee", "custody_fee"),
    "dca_plan": ("value", "span", "days", "unit", "anchor", "start", "skip", "fill_deficits", "drawdown"),
    "rebalance_plan": ("span", "days", "unit", "anchor", "start", "skip", "thresh", "thresh_type", "event_col",
                       "event_mode", "event_weight"),
    "split_rule": ("thresh",),
    "tax_profile": ("rate", "church_tax", "sparer_pauschbetrag", "private_sale_threshold", "base_rate",
                    "guenstigerpruefung", "income", "harvest"),
    "income_rate": ("marginal_rate", "soli_rate"),
    "income_tariff": ("taxable_income", "tariff"),
    "harvest_rule": ("day", "loss_pot", "cost_check")}
_SIM_SUB = {"income": ("income_rate", "income_tariff"), "harvest": ("harvest_rule",)}
_SIM_CLASS_CTOR = {"SimLevIncomeRate": "income_rate", "SimLevIncomeTariff": "income_tariff",
                   "SimLevHarvestRule": "harvest_rule"}
# alte flache Argumente: (Pfad, Hinweis); leerer Hinweis = aus dem Pfad gebildet
_SIM_FLAT = {
    "spread": ("", "den Spread je Asset (asset_config(spread = \u2026))"),
    "dca_mode": ("", "dca = dca_plan(\u2026) (NULL = ohne Sparplan)"),
    "dca_value": ("dca.value", ""), "dca_span": ("dca.span", ""), "dca_days": ("dca.days", ""),
    "dca_unit": ("dca.unit", ""), "dca_anchor": ("dca.anchor", ""), "dca_start": ("dca.start", ""),
    "dca_skip": ("dca.skip", ""), "balance_dca": ("dca.fill_deficits", ""),
    "balance_mode": ("", "rebalance = rebalance_plan(\u2026) (NULL = ohne Rebalancing)"),
    "balance_span": ("rebalance.span", ""), "balance_days": ("rebalance.days", ""),
    "balance_unit": ("rebalance.unit", ""), "balance_anchor": ("rebalance.anchor", ""),
    "balance_start": ("rebalance.start", ""), "balance_skip": ("rebalance.skip", ""),
    "balance_thresh": ("rebalance.thresh", ""), "balance_thresh_type": ("rebalance.thresh_type", ""),
    "event_col": ("rebalance.event_col", ""), "event_mode": ("rebalance.event_mode", ""),
    "event_weight": ("rebalance.event_weight", ""),
    "split_mode": ("", "splits = split_rule(\u2026) (NULL = ohne Splits)"),
    "split_thresh": ("splits.thresh", ""),
    "tax_mode": ("", "tax = tax_profile(\u2026) (NULL = ohne)"),
    "tax_rate": ("tax.rate", ""), "church_tax": ("tax.church_tax", ""),
    "sparer_pauschbetrag": ("tax.sparer_pauschbetrag", ""),
    "use_sparer_pauschbetrag": ("", "tax = tax_profile(sparer_pauschbetrag = 0) (0 = ohne Pauschbetrag)"),
    "private_sale_threshold": ("tax.private_sale_threshold", ""), "base_rate": ("tax.base_rate", ""),
    "base_rate_flex": ("", 'tax = tax_profile(base_rate = "<Spalte>")'),
    "base_rate_data": ("tax.base_rate", 'tax = tax_profile(base_rate = "<Spalte>")'),
    "use_guenstigerpruefung": ("tax.guenstigerpruefung", ""),
    "marginal_tax_rate": ("tax.income.marginal_rate", ""),
    "include_soli_on_income_tax": ("", "tax = tax_profile(income = income_rate(marginal_rate, soli_rate = \u2026))"),
    "soli_rate_income_tax": ("tax.income.soli_rate", ""),
    "taxable_income": ("tax.income.taxable_income", ""), "tax_tariff": ("tax.income.tariff", ""),
    "harvest_mode": ("", "tax = tax_profile(harvest = harvest_rule(\u2026))"),
    "harvest_day": ("tax.harvest.day", ""), "harvest_loss_pot": ("tax.harvest.loss_pot", ""),
    "order_fee": ("costs.order_fee", ""), "dca_fee": ("costs.dca_fee", "")}


def _sim_path_hint(path: str) -> str:
    s = path.split(".")
    ctor = _SIM_BLOCKS[s[0]]
    if len(s) == 2:
        return "%s = %s(%s = \u2026)" % (s[0], ctor, s[1])
    sub = [c for c in _SIM_SUB[s[1]] if s[2] in _SIM_BLOCK_PARAMS[c]][0]
    return "%s = %s(%s = %s(%s = \u2026))" % (s[0], ctor, s[1], sub, s[2])


def _sim_path_text() -> str:
    out = []
    for b, ctor in _SIM_BLOCKS.items():
        p = list(_SIM_BLOCK_PARAMS[ctor])
        sub = []
        for sname in [k for k in p if k in _SIM_SUB]:
            seen = []
            for c in _SIM_SUB[sname]:
                for q in _SIM_BLOCK_PARAMS[c]:
                    if q not in seen:
                        seen.append(q)
            sub += ["%s.%s" % (sname, q) for q in seen]
        out.append("%s (%s)" % (b, ", ".join(p + sub)))
    return "; ".join(out)


def _sim_path_ok(p: str) -> bool:
    s = p.split(".")
    if len(s) < 2 or len(s) > 3 or any(x == "" for x in s) or s[0] not in _SIM_BLOCKS:
        return False
    if s[1] not in _SIM_BLOCK_PARAMS[_SIM_BLOCKS[s[0]]]:
        return False
    return len(s) == 2 or (s[1] in _SIM_SUB and any(s[2] in _SIM_BLOCK_PARAMS[c] for c in _SIM_SUB[s[1]]))


def _sim_check_names(nms, who: str) -> None:
    """Namen von sim_args, Raster oder Suchraum prüfen (R: ``.sim_check_names``)."""
    for k in nms:
        k = str(k)
        if k in _SIM_TOP:
            continue
        if k in _SIM_FLAT:
            path, hint = _SIM_FLAT[k]
            if not hint:
                hint = _sim_path_hint(path)
            _stop(chk_msg("a.m_sim_check_names", who, k, hint, ' (Pfad "%s")' % path if path else ""))
        if "." in k:
            if not _sim_path_ok(k):
                _stop(chk_msg("a.m_sim_check_names_2", who, k, _sim_path_text()))
            continue
        _stop(chk_msg("a.m_sim_check_names_3", who, k if k else "ohne Namen", ", ".join(_SIM_TOP)))


_CTORS = None


def _ctor(name: str):
    global _CTORS
    if _CTORS is None:
        _CTORS = {"sim_costs": sim_costs, "dca_plan": dca_plan, "rebalance_plan": rebalance_plan,
                  "split_rule": split_rule, "tax_profile": tax_profile,
                  "income_rate": income_rate, "income_tariff": income_tariff, "harvest_rule": harvest_rule}
    return _CTORS[name]


def _sim_fields(obj) -> dict:
    return {} if obj is None else {str(k): obj[k] for k in obj.keys()}


def _sim_build(ctor: str, f: dict, set_: list):
    """Baustein aus Feldern neu bauen (R: ``.sim_build``)."""
    if ctor == "tax_profile" and "rate" not in set_:
        ct = f.get("church_tax")
        if ct is not None and _is_num(ct) and not math.isnan(_to_float(ct)) and ct > 0:
            # seit 1.7.0: ein gespeicherter eigener Satz ist wie im direkten Aufruf ein Fehler (bis 1.6.6 still
            # ersetzt); nur der Standardsatz entfällt
            r = f.get("rate")
            if r is not None and float(r) != float(inspect.signature(tax_profile).parameters["rate"].default):
                _stop(chk_msg("a.m_tax_profile_2"))
            f.pop("rate", None)
    if ctor == "rebalance_plan" and "event_mode" not in set_ and f.get("event_col") is None:
        f.pop("event_mode", None)
    return _ctor(ctor)(**f)


def _class_of(obj) -> str | None:
    rc = getattr(obj, "r_class", None)
    return rc[0] if rc else None


def _sim_args_set(args: dict, over, who: str) -> dict:
    """Argumente für ``simulation()`` setzen (R: ``.sim_args_set``): oberste Ebene wie ``modifyList``
    (``None`` entfernt das Argument), Pfade bauen den Baustein neu."""
    args = dict(args)
    if not over:
        return args
    over = dict(over)
    nm = [str(k) for k in over]
    _sim_check_names(nm, who)
    for k in [k for k in nm if "." not in k]:
        if over[k] is None:
            args.pop(k, None)
        else:
            args[k] = over[k]
    paths = [k for k in nm if "." in k]
    if not paths:
        return args
    parts = {p: p.split(".") for p in paths}
    blocks = []
    for p in paths:
        if parts[p][0] not in blocks:
            blocks.append(parts[p][0])
    for b in blocks:
        ctor = _SIM_BLOCKS[b]
        # seit 1.6.5: ein Wert, der kein Baustein ist, ist ein Fehler (bis 1.6.4 Rohfehler)
        cls = {"costs": SimLevSimCosts, "dca": SimLevDcaPlan, "rebalance": SimLevRebalancePlan,
               "splits": SimLevSplitRule, "tax": SimLevTaxProfile}[b]
        if args.get(b) is not None and not isinstance(args.get(b), cls):
            _stop(chk_msg("a.m_sim_args_set", who, b, ctor))
        f = _sim_fields(args.get(b))
        set_ = []
        mine = [p for p in paths if parts[p][0] == b]
        for p in [p for p in mine if len(parts[p]) == 2]:
            k = parts[p][1]
            f[k] = over[p]
            set_.append(k)
        three = [p for p in mine if len(parts[p]) == 3]
        subs = []
        for p in three:
            if parts[p][1] not in subs:
                subs.append(parts[p][1])
        for sname in subs:
            jj = [p for p in three if parts[p][1] == sname]
            keys = [parts[p][2] for p in jj]
            base = f.get(sname)
            bctor = None if base is None else _SIM_CLASS_CTOR.get(_class_of(base))
            if bctor is not None and all(k in _SIM_BLOCK_PARAMS[bctor] for k in keys):
                sctor = bctor
            else:
                cand = [c for c in _SIM_SUB[sname] if all(k in _SIM_BLOCK_PARAMS[c] for k in keys)]
                if not cand:
                    _stop(chk_msg("a.m_sim_args_set_2", who, ", ".join('"%s"' % p for p in jj), sname, ", ".join("%s()" % c for c in _SIM_SUB[sname])))
                sctor = cand[0]
            sf = _sim_fields(base) if sctor == bctor else {}
            for p in jj:
                sf[parts[p][2]] = over[p]
            f[sname] = _ctor(sctor)(**sf)
            set_.append(sname)
        args[b] = _sim_build(ctor, f, set_)
    return args


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._pla_sim_blocks import SimLevDcaPlan, dca_plan  # noqa: E402
from ._sim_blocks import (  # noqa: E402
    SimLevSimCosts, SimLevRebalancePlan, SimLevSplitRule, SimLevTaxProfile, sim_costs, rebalance_plan, split_rule,
    income_rate, income_tariff, harvest_rule, tax_profile
)
