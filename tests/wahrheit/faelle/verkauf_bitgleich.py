"""Verkauf (SIM): Ereignispfad linear – jede Änderung der Verkaufsrechnung ist bitneutral. 180 Läufe im Gitter von
verkauf_bitgleich.R (gleiche Kurse über daten.py), Fingerabdruck des vollen Ergebnisses je Lauf gegen soll/verkauf_laeufe_py.tsv
(Stand 1.7.1). Drittes Argument "erzeugen" schreibt den Bezug neu (nur bei Freigabe einer gewollten Ergebnisänderung)."""
import csv
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein import WAHRHEIT, fingerabdruck, lies_soll, melde, simlev as s  # noqa: E402
import daten  # noqa: E402


def laeufe():
    out = []
    for seed in (11, 23, 37):
        for k in (1, 3, 10):
            for n in (700, 2520):
                df = daten.mkdaten(n, k, seed); tg = f"{seed} {k} {n}"
                w = daten.pm_folge(k, seed); sw = sum(w); w = [x / sw for x in w]

                def mk(**kw):
                    return s.create_strategy(**{f"A{j + 1}": s.asset_config(share=w[j], **kw) for j in range(k)})
                rb = s.rebalance_plan(days=list(range(1, 29))); rbm = s.rebalance_plan(span=1, unit="month")
                dc = s.dca_plan(value=300, span=1, unit="month")
                g = {
                    "none_rb28": lambda: s.simulation(df, mk(), rebalance=rb),
                    "none_rb28_fee_spread": lambda: s.simulation(df, mk(spread=0.2), rebalance=rb, costs=s.sim_costs(order_fee=1)),
                    "none_rb28_ganz": lambda: s.simulation(df, mk(), rebalance=rb, fractions=False, start_value=1e6),
                    "none_rb28_dca_ganz_fee": lambda: s.simulation(df, mk(spread=0.1), rebalance=rb, dca=dc, fractions=False, start_value=2e5,
                                                                   costs=s.sim_costs(order_fee=2, dca_fee=1, custody_fee=0.2)),
                    "fund_rb28_dca": lambda: s.simulation(df, mk(partial_exemption=30), rebalance=rb, dca=dc, tax=s.tax_profile(base_rate=2), liquidate=True),
                    "fund_rbm_dca_fee_cust": lambda: s.simulation(df, mk(partial_exemption=30, spread=0.1), rebalance=rbm, dca=dc,
                                                                  tax=s.tax_profile(base_rate=2.5), costs=s.sim_costs(order_fee=1, custody_fee=0.3), liquidate=True),
                    "fund_rb28_ganz_harvest": lambda: s.simulation(df, mk(partial_exemption=30), rebalance=rb, dca=dc, fractions=False, start_value=3e5,
                                                                   tax=s.tax_profile(base_rate=2, harvest=s.harvest_rule()), costs=s.sim_costs(custody_fee=0.5)),
                    "cg_rb28_dca_cust": lambda: s.simulation(df, mk(tax_regime="capital_gains"), rebalance=rb, dca=dc, tax=s.tax_profile(),
                                                             costs=s.sim_costs(order_fee=1, custody_fee=0.4), liquidate=True),
                    "ps_rb28_dca_cust": lambda: s.simulation(df, mk(tax_regime="private_sale"), rebalance=rb, dca=dc, tax=s.tax_profile(),
                                                             costs=s.sim_costs(custody_fee=0.4), liquidate=True),
                    "fund_dca_only_cust_ganz": lambda: s.simulation(df, mk(partial_exemption=30), dca=dc, fractions=False, start_value=5e4,
                                                                    tax=s.tax_profile(base_rate=3), costs=s.sim_costs(order_fee=5, custody_fee=1), liquidate=True),
                }
                for nm, f in g.items():
                    try:
                        r = f()
                    except Exception:
                        out.append({"lauf": f"{tg} {nm}", "abdruck": "FEHLER", "endwert": "NA", "verkaeufe": "NA", "kaeufe": "NA"}); continue
                    tr = r.trades; inhalt = dict(r); inhalt["trades"] = tr
                    out.append({"lauf": f"{tg} {nm}", "abdruck": fingerabdruck(inhalt), "endwert": repr(float(r["worth"][-1])),
                                "verkaeufe": str(sum(len(v["sells"]) for v in tr.values())), "kaeufe": str(sum(len(v["buys"]) for v in tr.values()))})
    return out


ist = laeufe()
if len(sys.argv) > 3 and sys.argv[3] == "erzeugen":
    with open(os.path.join(WAHRHEIT, "soll", "verkauf_laeufe_py.tsv"), "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(ist[0]), delimiter="\t", lineterminator="\n"); w.writeheader(); w.writerows(ist)
else:
    soll = {z["lauf"]: z for z in lies_soll("verkauf_laeufe_py.tsv")}; isd = {z["lauf"]: z for z in ist}
    abw = sum(1 for k in set(soll) | set(isd) if k not in soll or k not in isd or soll[k]["abdruck"] != isd[k]["abdruck"])
    melde("SIM-VERKAUF-1", "Läufe mit abweichendem Fingerabdruck", abw, 0, abw == 0)
    melde("SIM-VERKAUF-1", "Läufe", len(ist), len(soll), len(ist) == len(soll) == 180)
    fe = sum(1 for z in ist if z["abdruck"] == "FEHLER")
    melde("SIM-VERKAUF-1", "Läufe mit Fehler", fe, 0, fe == 0)
    sv = sum(int(z["verkaeufe"]) for z in ist if z["verkaeufe"] != "NA"); ss = sum(int(z["verkaeufe"]) for z in soll.values() if z["verkaeufe"] != "NA")
    melde("SIM-VERKAUF-1", "Verkäufe", sv, ss, sv == ss)
