"""Steuer (SIM): Handrechnung je Buchung für Mehranlagenfälle – Gegenstück zu steuer_hand.R (gleiche Fälle, Herleitung dort).
Satz r = 26,375 %; Fonds mit Teilfreistellung 0; Schranke absolut ≤ 1e-12 × Depotwert."""
import datetime as dt
import itertools
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein import melde, zahl, simlev as s  # noqa: E402
import pandas as pd  # noqa: E402

R = 0.26375


def werktage(von, bis):
    d = pd.date_range(von, bis, freq="D"); return d[d.weekday < 5]


def fonds(**kw):
    return s.asset_config(partial_exemption=0, **kw)


def pruef(id_, was, ist, soll, sk):
    ist = float(ist); melde(id_, was, zahl(ist), zahl(soll), abs(ist - soll) <= 1e-12 * sk)


def tag(r, datum):
    ds = [pd.Timestamp(x).date() for x in r["dates"]]; return ds.index(dt.date.fromisoformat(datum))


def datum(v):
    e = v["event_date"]   # Tage seit 1970-01-01 (ganze Zahl) oder Datum
    return str(dt.date(1970, 1, 1) + dt.timedelta(days=int(e))) if isinstance(e, (int, float)) else str(pd.Timestamp(e).date())


# (1) Reihenfolge und Tages-Batch
d = werktage("2021-03-01", "2021-03-08"); n = len(d)
D = pd.DataFrame({"date": d, "A": [100.0] * (n - 1) + [150.0], "B": [100.0] * (n - 1) + [80.0], "C": [100.0] * (n - 1) + [120.0]})
for o in itertools.permutations("ABC"):
    r = s.simulation(D[["date", *o]], s.create_strategy(**{a: fonds(share=1 / 3) for a in o}), start_value=30000, tax=s.tax_profile(base_rate=0), liquidate=True)
    t = "".join(o)
    pruef("SIM-STEUER-1", f"{t} Steuer gesamt", r["tax_report"]["total_taxes_paid"], 4000 * R, 3e4)
    pruef("SIM-STEUER-1", f"{t} Endwert", r["worth"][-1], 35000 - 4000 * R, 3e4)
    for a, g, sa in (("A", 5000, 5 / 7), ("B", -2000, 0), ("C", 2000, 2 / 7)):
        v = r.trades[a]["sells"][0]
        pruef("SIM-STEUER-1", f"{t} {a} Gewinn", v["event_gain"], g, 3e4); pruef("SIM-STEUER-1", f"{t} {a} Steuer", v["event_taxes"], sa * 4000 * R, 3e4)

# (2) Vorabpauschale zweier Fonds ohne Geld = gemeinsame Zahlung
d = werktage("2021-01-04", "2022-01-14"); D = pd.DataFrame({"date": d, "A": [110.0 if x >= pd.Timestamp("2021-07-01") else 100.0 for x in d]}); D["B"] = D["A"]
S = 140 * R / (1 - R * 8.6 / 110)
for o in (("A", "B"), ("B", "A")):
    r = s.simulation(D[["date", *o]], s.create_strategy(**{a: fonds(share=0.5) for a in o}), start_value=20000, tax=s.tax_profile(base_rate=2, sparer_pauschbetrag=0))
    t = "".join(o)
    pruef("SIM-STEUER-2", f"{t} Steuer gesamt", r["tax_report"]["total_taxes_paid"], 2 * S, 2e4)
    for a in "AB":
        v = r.trades[a]["sells"]
        melde("SIM-STEUER-2", f"{t} {a} Verkäufe und Tag", f"{len(v)}, {datum(v[0]) if v else '–'}", "1, 2022-01-03", len(v) == 1 and datum(v[0]) == "2022-01-03")
        if v:
            pruef("SIM-STEUER-2", f"{t} {a} Stückzahl", v[0]["asset_count"], S / 110, 2e4)
            pruef("SIM-STEUER-2", f"{t} {a} Gewinn (nach angerechneter Vorabpauschale)", v[0]["event_gain"], S / 110 * 8.6, 2e4)
            pruef("SIM-STEUER-2", f"{t} {a} Steuer auf den Verkaufsgewinn", v[0]["event_taxes"], R * S / 110 * 8.6, 2e4)

# (3) Geldzinsen als Kapitalertrag
d = werktage("2021-01-04", "2022-06-30"); D = pd.DataFrame({"date": d, "A": 100.0, "kb": False, "ks": False, "B": 100.0})
st = s.create_strategy(A=fonds(share=0.5), B=s.asset_config(share=0.5, trading="signal", signal_buy="kb", signal_sell="ks"))
r = s.simulation(D, st, start_value=20000, cash_rate=3, tax=s.tax_profile(base_rate=0, sparer_pauschbetrag=100))
f = 1.03 ** (1 / 365.25); Z1 = 10000 * (f ** 361 - 1); T1 = R * max(0.0, Z1 - 100); M1 = 10000 + Z1 - T1
Z2 = M1 * (f ** 181 - 1); T2 = R * max(0.0, Z2 - 100); M2 = M1 + Z2 - T2
pruef("SIM-STEUER-3", "Geld B am 31.12.2021 nach Steuer", r["report"]["B"]["money"][tag(r, "2021-12-31")], M1, 2e4)
pruef("SIM-STEUER-3", "Geld B am 30.6.2022 nach Steuer", r["report"]["B"]["money"][-1], M2, 2e4)
pruef("SIM-STEUER-3", "Steuer gesamt", r["tax_report"]["total_taxes_paid"], T1 + T2, 2e4)
pruef("SIM-STEUER-3", "Endwert", r["worth"][-1], 10000 + M2, 2e4)

# (4) Depotgebühr aus Geld und durch Verkauf
d = werktage("2019-01-01", "2021-06-30"); D = pd.DataFrame({"date": d, "A": 100.0, "B": 100.0, "kb": False, "ks": False})
st = s.create_strategy(A=fonds(share=0.75), B=s.asset_config(share=0.25, trading="signal", signal_buy="kb", signal_sell="ks"))
r = s.simulation(D, st, start_value=20000, costs=s.sim_costs(custody_fee=50), tax=s.tax_profile(base_rate=0))
for z, w in (("2019-12-31", 4950.0), ("2020-12-31", 4900.0)):
    pruef("SIM-STEUER-4", f"Geld B am {z}", r["report"]["B"]["money"][tag(r, z)], w, 2e4)
pruef("SIM-STEUER-4", "Geld B am 30.6.2021 (anteilig 181/365)", r["report"]["B"]["money"][-1], 4900 - 50 * 181 / 365, 2e4)
pruef("SIM-STEUER-4", "Steuer gesamt (Gebühr mindert nichts)", r["tax_report"]["total_taxes_paid"], 0.0, 2e4)
d = werktage("2019-01-01", "2019-12-31")
D = pd.DataFrame({"date": d, "A": [120.0 if x >= pd.Timestamp("2019-07-01") else 100.0 for x in d], "B": 100.0, "kb": False, "ks": False})
st = s.create_strategy(A=fonds(share=0.997), B=s.asset_config(share=0.003, trading="signal", signal_buy="kb", signal_sell="ks"))
r = s.simulation(D, st, start_value=10000, costs=s.sim_costs(custody_fee=50), tax=s.tax_profile(base_rate=0, sparer_pauschbetrag=0))
qa = 20 / (120 - 20 * R); v = r.trades["A"]["sells"]
melde("SIM-STEUER-4", "Verkäufe A und Tag", f"{len(v)}, {datum(v[0]) if v else '–'}", "1, 2019-12-31", len(v) == 1 and datum(v[0]) == "2019-12-31")
if v:
    pruef("SIM-STEUER-4", "Stückzahl A", v[0]["asset_count"], qa, 1e4); pruef("SIM-STEUER-4", "Gewinn A", v[0]["event_gain"], 20 * qa, 1e4)
pruef("SIM-STEUER-4", "Steuer gesamt", r["tax_report"]["total_taxes_paid"], R * 20 * qa, 1e4)
pruef("SIM-STEUER-4", "Geld B nach der Gebühr", r["report"]["B"]["money"][tag(r, "2019-12-31")], 0.0, 1e4)

# (5) Rebalancing mit Steuer als Fixpunkt, drei Fonds
d = werktage("2021-01-04", "2021-03-12"); n = len(d)
D = pd.DataFrame({"date": d, "A": [100.0] * 20 + [200.0] * (n - 20), "B": 100.0, "C": 100.0, "ev": [i == 30 for i in range(n)]})
k = R / 2; V = (40000 - k * 20000) / (1 - k / 3)
for o in itertools.permutations("ABC"):
    t = "".join(o)
    r = s.simulation(D[["date", *o, "ev"]], s.create_strategy(**{a: fonds(share=1 / 3) for a in o}), start_value=30000,
                     rebalance=s.rebalance_plan(event_col="ev", event_mode="replace", skip=True), tax=s.tax_profile(sparer_pauschbetrag=0, base_rate=0))
    z = tag(r, str(d[30].date()))
    for a in "ABC":
        pruef("SIM-STEUER-5", f"{t} {a} Wert nach dem Rebalancing", r["report"][a]["total"][z], V / 3, 4e4)
    pruef("SIM-STEUER-5", f"{t} Steuer", r["tax_report"]["total_taxes_paid"], 40000 - V, 4e4)
    v = r.trades["A"]["sells"]
    if v: pruef("SIM-STEUER-5", f"{t} Verkauf A Gewinn", v[0]["event_gain"], (20000 - V / 3) / 2, 4e4)
