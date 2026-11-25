"""Eigenschaften von Steuer und Tarif: Einkommensteuertarif (tax_tariff, tax_tariff_compare) und die Steuerrechnung
der Engine (tax_profile in simulation). Quellen: Hilfe von tax_tariff, tax_profile, simulation; Strategie 5.2."""
from __future__ import annotations

import math

import numpy as np
import pandas as pd

import simlev as sl
from gemeinsam import (EPS, eigenschaft, gleich, kappa_stoerung, kurse, ruf, stoere_spalten, toleranz,
                       vertausche_spalten)

BUCHSTABE = "T"
GRUPPE = "Steuer und Tarif"

JAHRE = list(range(2000, 2027))


# ---------------------------------------------------------------------------------------------------------------------
# Tarif
# ---------------------------------------------------------------------------------------------------------------------

_TARIFE: dict = {}


def _tarif(jahr):
    if jahr not in _TARIFE:
        _TARIFE[jahr] = ruf(sl.tax_tariff, year=jahr)[0]
    return _TARIFE[jahr]


def _tabelle(t, x):
    """ESt, Soli, Sätze für die Einkommen x über tax_tariff_compare(t, t)."""
    c, _ = ruf(sl.tax_tariff_compare, t, t, income=[float(v) for v in x])
    return c["table"]


def _raster(k, t, rng):
    """Einkommen: Zonengrenzen ±2, Zufall bis 400 000, Bruchteile."""
    ab = np.asarray(t["zones"]["ab"], dtype=float)
    kurs = 1.0
    w = [b / kurs + d for b in ab[1:] for d in (-2, -1, 0, 1, 2)]
    w += list(rng.uniform(0, 400000, k.anzahl(400, 4000)))
    w += [math.floor(v) + 0.5 for v in rng.uniform(0, 300000, k.anzahl(50, 500))]
    return np.sort(np.array([v for v in w if v >= 0]))


def _waehrung(t):
    return "Mark" in str(t["geltung"])


def _jahre(k):
    return JAHRE if not k.kurz else [2000, 2003, 2004, 2010, 2019, 2024, 2025, 2026]


@eigenschaft(
    "T-01", gesetz="Die Einkommensteuer ist 0 bis unter den Beginn der zweiten Tarifzone (Grundfreibetrag), in "
                   "jedem mitgelieferten Tarif 2000–2026.",
    quelle="Hilfe tax_tariff (Zonen, erste Zone ab 0); § 32a Abs. 1 EStG",
    felder={"est": gleich()}, bausteine=["tariff_core_impl.h", "research_vec:tariff"])
def _(k):
    rng = k.rng(k.startwerte(1, 1)[0])
    for j in _jahre(k):
        t = _tarif(j)
        g = float(t["zones"]["ab"][1])
        if _waehrung(t):
            g = g / 1.95583
        x = np.unique(np.r_[0.0, rng.uniform(0, g - 1, 200), max(0.0, math.floor(g) - 1)])
        x = x[x < g - 1]
        tb = _tabelle(t, x)
        k.vergleiche("est", tb["tax_1"].to_numpy(), np.zeros(len(x)), fall=f"VZ {j}")


@eigenschaft(
    "T-02", gesetz="Die Einkommensteuer hängt nur vom auf volle Euro abgerundeten zvE ab und ist ein ganzer "
                   "Eurobetrag: T(x) = T(⌊x⌋) (Tarife ohne Fremdwährung).",
    quelle="Hilfe tax_tariff (Rechenregeln: x und Ergebnis auf volle Euro abrunden); § 32a Abs. 1 EStG",
    felder={"est": gleich()}, bausteine=["tariff_core_impl.h"])
def _(k):
    rng = k.rng(k.startwerte(1, 1)[0])
    for j in _jahre(k):
        t = _tarif(j)
        if _waehrung(t):
            continue
        x = _raster(k, t, rng)
        a = _tabelle(t, x)["tax_1"].to_numpy()
        b = _tabelle(t, np.floor(x))["tax_1"].to_numpy()
        k.vergleiche("est", a, b, fall=f"VZ {j}, T(x) = T(⌊x⌋)")
        k.vergleiche("est", a, np.floor(a), fall=f"VZ {j}, ganze Euro")


@eigenschaft(
    "T-03", gesetz="Die Einkommensteuer steigt mit dem zvE: innerhalb jeder Zone nie fallend, an Zonengrenzen "
                   "höchstens 1 EUR Sprung nach unten (mitgelieferte Tarife).",
    quelle="Hilfe tax_tariff (Plausibilität: Grenzsteuersatz jeder Zone zwischen 0 und 1; Sprungwarnung über 1 EUR)",
    felder={"anstieg": gleich()}, bausteine=["tariff_core_impl.h"])
def _(k):
    for j in _jahre(k):
        t = _tarif(j)
        x = np.arange(0.0, k.anzahl(320000, 400000), k.anzahl(7.0, 1.0))
        e = _tabelle(t, x)["tax_1"].to_numpy()
        d = np.diff(e)
        k.pruefe(bool(np.all(d >= -1.0)), "anstieg", f"VZ {j}: kleinster Schritt {d.min():.2f} EUR", f"VZ {j}")
        ab = np.asarray(t["zones"]["ab"], dtype=float) / (1.95583 if _waehrung(t) else 1.0)
        zone = np.searchsorted(ab, x, side="right")
        innen = zone[1:] == zone[:-1]
        k.pruefe(bool(np.all(d[innen] >= 0)), "anstieg", f"VZ {j}: fällt innerhalb einer Zone", f"VZ {j}")


@eigenschaft(
    "T-04", gesetz="Die Einkommensteuer übersteigt weder das zvE noch Spitzensteuersatz mal zvE: 0 ≤ T(x) ≤ "
                   "s_max · x.",
    quelle="Hilfe tax_tariff (Plausibilität T(x) ≤ x; Grenzsteuersatz höchstens der der letzten Zone)",
    felder={"grenze": gleich()}, bausteine=["tariff_core_impl.h"])
def _(k):
    rng = k.rng(k.startwerte(1, 1)[0])
    for j in _jahre(k):
        t = _tarif(j)
        x = _raster(k, t, rng)
        e = _tabelle(t, x)["tax_1"].to_numpy()
        smax = float(t["zones"]["b"].iloc[-1])
        k.pruefe(bool(np.all(e >= 0) and np.all(e <= smax * x + 1e-9)), "grenze",
                 f"VZ {j}: max T/x = {np.max(e / np.maximum(x, 1)):.4f}, Spitzensatz {smax}", f"VZ {j}")


@eigenschaft(
    "T-05", gesetz="Soli: 0 bis zur Freigrenze, sonst min(Satz·E, Milderungssatz·(E − Freigrenze)) auf Cent "
                   "abgerundet; nie über Satz·E.",
    quelle="Hilfe tax_tariff (Rechenregeln Soli S(E)); §§ 3, 4 SolZG",
    felder={"soli": toleranz(1e-9, bezug="eins")}, bausteine=["tariff_core_impl.h"])
def _(k):
    rng = k.rng(k.startwerte(1, 1)[0])
    for j in _jahre(k):
        t = _tarif(j)
        if _waehrung(t):
            continue
        x = _raster(k, t, rng)
        tb = _tabelle(t, x)
        e = tb["tax_1"].to_numpy()
        s = tb["soli_1"].to_numpy()
        so = t["soli"]
        F, a, b = float(so["freigrenze"]), float(so["satz"]), float(so["milderung"])
        soll = np.where(e <= F, 0.0, np.floor(np.round(100 * np.minimum(a / 100 * e, b / 100 * (e - F)), 6)) / 100)
        k.vergleiche("soli", s, soll, fall=f"VZ {j}")
        k.pruefe(bool(np.all(s <= a / 100 * e + 1e-9)), "soli", f"VZ {j}: Soli über Satz·E", f"VZ {j}")


@eigenschaft(
    "T-06", gesetz="Durchschnittssteuersatz = ESt / zvE und Grenzsteuersatz zwischen 0 und 100 %.",
    quelle="Hilfe tax_tariff_compare (Spalten avg_rate, marginal_rate); Hilfe tax_tariff (print)",
    felder={"satz": toleranz(1e-12, bezug="eins")}, bausteine=["research_vec:tariff"])
def _(k):
    rng = k.rng(k.startwerte(1, 1)[0])
    for j in _jahre(k):
        t = _tarif(j)
        x = _raster(k, t, rng)
        x = x[x >= 1]
        tb = _tabelle(t, x)
        k.vergleiche("satz", tb["avg_rate_1"].to_numpy(), 100 * tb["tax_1"].to_numpy() / x, fall=f"VZ {j}")
        m = tb["marginal_rate_1"].to_numpy()
        k.pruefe(bool(np.all((m >= 0) & (m <= 100))), "satz", f"VZ {j}: Grenzsteuersatz außerhalb [0, 100]",
                 f"VZ {j}")


@eigenschaft(
    "T-07", gesetz="Vertauschung: tax_tariff_compare(y, x) tauscht Spalte 1 und 2 von tax_tariff_compare(x, y) "
                   "und kehrt das Vorzeichen der Differenz um.",
    quelle="Strategie 5.2 (Vertauschung); Hilfe tax_tariff_compare (tax_diff = tax_2 − tax_1)",
    felder={"tabelle": gleich()}, bausteine=["research_vec:tariff"])
def _(k):
    rng = k.rng(k.startwerte(1, 1)[0])
    paare = [(2025, 2026), (2004, 2019), (2000, 2026)] if k.kurz else [(a, b) for a in JAHRE[::3] for b in JAHRE[1::5]]
    x = np.sort(rng.uniform(0, 350000, 200))
    for a, b in paare:
        p = ruf(sl.tax_tariff_compare, _tarif(a), _tarif(b), income=list(x))[0]["table"]
        q = ruf(sl.tax_tariff_compare, _tarif(b), _tarif(a), income=list(x))[0]["table"]
        for c1, c2 in (("tax_1", "tax_2"), ("soli_1", "soli_2"), ("avg_rate_1", "avg_rate_2"),
                       ("marginal_rate_1", "marginal_rate_2")):
            k.vergleiche("tabelle", p[c1].to_numpy(), q[c2].to_numpy(), fall=f"{a}/{b} {c1}")
        k.vergleiche("tabelle", p["tax_diff"].to_numpy(), -q["tax_diff"].to_numpy(), fall=f"{a}/{b} tax_diff")


# ---------------------------------------------------------------------------------------------------------------------
# Steuer in der Engine
# ---------------------------------------------------------------------------------------------------------------------

def _sim(df, st, **kw):
    return ruf(sl.simulation, df, st, **kw)[0]


def _eine(rng, n, drift=6e-4, vol=0.01):
    return kurse(rng, n, ("A",), drift=drift, vol=vol)


def _fonds(pe=0.0, spread=0.0, **kw):
    return sl.create_strategy(A=sl.asset_config(share=1, spread=spread, partial_exemption=pe, **kw))


def _zwei_fonds():
    return sl.create_strategy(A=sl.asset_config(share=0.4, spread=0.1, partial_exemption=30),
                              B=sl.asset_config(share=0.35, spread=0.2, partial_exemption=15),
                              C=sl.asset_config(share=0.25, spread=0.0))


@eigenschaft(
    "T-08", gesetz="Bilanz: Wird nur am letzten Tag liquidiert (keine Vorabpauschale), ist Endwert ohne Steuer − "
                   "Endwert mit Steuer = gezahlte Steuer (Abgeltungsteuer und § 23).",
    quelle="Strategie 5.2 (Bilanz); Hilfe simulation(liquidate, tax_report$total_taxes_paid)",
    felder={"bilanz": toleranz(c=16, bezug="eins")},
    bausteine=["engine_core_impl.h:Engine::day_liquidate", "engine_core_impl.h:Engine::pay_tax",
               "engine_core_impl.h:Engine::settle_p23"])
def _(k):
    for s in k.startwerte(5, 20):
        rng = k.rng(s)
        df = _eine(rng, k.anzahl(400, 900), drift=1.5e-3, vol=0.006)
        for st, prof, d in ((_fonds(pe=30, spread=0.2), sl.tax_profile(sparer_pauschbetrag=300), df),
                            (_fonds(spread=0.1, asset_class="certificate", tax_regime="private_sale"),
                             sl.tax_profile(income=sl.income_rate(35, soli_rate=5.5), private_sale_threshold=600),
                             df.iloc[:200].reset_index(drop=True))):          # innerhalb der Haltefrist
            a = _sim(d, st, liquidate=True, costs=sl.sim_costs(order_fee=2))
            b = _sim(d, st, liquidate=True, costs=sl.sim_costs(order_fee=2), tax=prof)
            k.pruefe(float(b["tax_report"]["total_taxes_paid"]) > 0, "bilanz", "Fall ohne Steuer (Daten)", f"{s}")
            k.vergleiche("bilanz", float(a["worth"][-1]) - float(b["worth"][-1]),
                         float(b["tax_report"]["total_taxes_paid"]), fall=f"Startwert {s}", kappa=4)


def _lauf_liq(df, pe=0.0, rate=26.375, spb=0.0, church=0.0):
    prof = sl.tax_profile(rate=rate, sparer_pauschbetrag=spb) if church == 0 else \
        sl.tax_profile(church_tax=church, sparer_pauschbetrag=spb)
    return _sim(df, _fonds(pe=pe, spread=0.1), liquidate=True, tax=prof)


@eigenschaft(
    "T-09", gesetz="Die Abgeltungsteuer eines Verkaufsgewinns ist linear im Satz: Satz 2r gibt die doppelte Steuer "
                   "von Satz r (ohne Pauschbetrag).",
    quelle="Hilfe simulation(open_lots: steuerpflichtiger Gewinn, danach Abgeltungsteuer); Hilfe tax_profile(rate)",
    felder={"steuer": toleranz(c=8, bezug="eins")}, bausteine=["engine_core_impl.h:Engine::pay_tax"])
def _(k):
    for s in k.startwerte(5, 20):
        df = _eine(k.rng(s), k.anzahl(300, 700), drift=2e-3, vol=0.005)
        a = _lauf_liq(df, rate=13.1875)
        b = _lauf_liq(df, rate=26.375)
        k.pruefe(float(b["tax_report"]["total_taxes_paid"]) > 0, "steuer", "Fall ohne Steuer (Daten)", f"{s}")
        k.vergleiche("steuer", 2 * float(a["tax_report"]["total_taxes_paid"]),
                     float(b["tax_report"]["total_taxes_paid"]), fall=f"Startwert {s}", kappa=4)


@eigenschaft(
    "T-10", gesetz="Teilfreistellung f mindert die Steuer eines Fondsgewinns auf (1 − f/100) der Steuer ohne "
                   "Teilfreistellung (ohne Pauschbetrag und Vorabpauschale).",
    quelle="Hilfe simulation(open_lots: steuerpflichtig (G − VP) · (1 − asset_bonus/100)); § 20 InvStG",
    felder={"steuer": toleranz(c=8, bezug="eins")}, bausteine=["engine_core_impl.h:Engine::pay_tax"])
def _(k):
    for s in k.startwerte(5, 20):
        df = _eine(k.rng(s), k.anzahl(300, 700), drift=2e-3, vol=0.005)
        a = _lauf_liq(df, pe=0)
        k.pruefe(float(a["tax_report"]["total_taxes_paid"]) > 0, "steuer", "Fall ohne Steuer (Daten)", f"{s}")
        for f in (15, 30, 60):
            b = _lauf_liq(df, pe=f)
            k.vergleiche("steuer", (1 - f / 100) * float(a["tax_report"]["total_taxes_paid"]),
                         float(b["tax_report"]["total_taxes_paid"]), fall=f"Startwert {s}, f = {f}", kappa=4)


@eigenschaft(
    "T-11", gesetz="Sparer-Pauschbetrag: genutzt wird höchstens der jährliche Betrag je Jahr, und die Ersparnis ist "
                   "genutzter Pauschbetrag mal Steuersatz.",
    quelle="Hilfe simulation(tax_report: sparer_pauschbetrag_used, sparer_pauschbetrag_tax_saved); Hilfe "
           "tax_profile(sparer_pauschbetrag)",
    felder={"pauschbetrag": toleranz(c=16, bezug="eins")},
    bausteine=["engine_core_impl.h:Engine::pay_tax", "engine_core_impl.h:Engine::year_change"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(800, 1500)
        df = kurse(rng, n, ("A", "B", "C"), drift=(9e-4, 4e-4, 2e-4))
        r = _sim(df, _zwei_fonds(), rebalance=sl.rebalance_plan(span=3), dca=sl.dca_plan(200, 1),
                 tax=sl.tax_profile(base_rate=2.0, sparer_pauschbetrag=700))
        tr = r["tax_report"]
        jahre = len({d.year for d in pd.to_datetime(pd.Series(r["dates"])).dt.date})
        k.pruefe(float(tr["sparer_pauschbetrag_used"]) <= 700 * jahre + 1e-9, "pauschbetrag",
                 f"genutzt {tr['sparer_pauschbetrag_used']:.2f} > {700 * jahre}", f"Startwert {s}")
        k.vergleiche("pauschbetrag", float(tr["sparer_pauschbetrag_tax_saved"]),
                     float(tr["sparer_pauschbetrag_used"]) * 0.26375, fall=f"Startwert {s}", kappa=1)


@eigenschaft(
    "T-12", gesetz="Basiszins 0 oder negativ wirkt wie kein Basiszins (keine Vorabpauschale).",
    quelle="Hilfe tax_profile(base_rate: negativ erlaubt und wie 0 behandelt); Hilfe simulation(Vorabpauschale "
           "VP = Bestand · max(0, min(P_A · 0,7 · Basiszins, P_E − P_A)))",
    felder={"ergebnis": gleich()}, bausteine=["engine_core_impl.h:Engine::day_assess_vp",
                                              "engine_core_impl.h:Engine::settle_vp"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        df = kurse(rng, k.anzahl(800, 1500), ("A", "B", "C"))
        kw = dict(dca=sl.dca_plan(200, 1), rebalance=sl.rebalance_plan(span=6))
        a = _sim(df, _zwei_fonds(), tax=sl.tax_profile(sparer_pauschbetrag=100), **kw)
        for br in (0, -0.5):
            b = _sim(df, _zwei_fonds(), tax=sl.tax_profile(sparer_pauschbetrag=100, base_rate=br), **kw)
            k.vergleiche("ergebnis", {"worth": np.asarray(a["worth"]), "steuer": a["tax_report"]["total_taxes_paid"]},
                         {"worth": np.asarray(b["worth"]), "steuer": b["tax_report"]["total_taxes_paid"]},
                         fall=f"Startwert {s}, Basiszins {br}")


@eigenschaft(
    "T-13", gesetz="Ohne Wertzuwachs im Kalenderjahr keine Vorabpauschale: bei in jedem Jahr fallendem Kurs zahlt "
                   "Buy-and-Hold keine Steuer.",
    quelle="Hilfe simulation(Vorabpauschale: max(0, min(…, P_E − P_A)))",
    felder={"steuer": gleich()}, bausteine=["engine_core_impl.h:Engine::day_assess_vp"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        df = _eine(rng, k.anzahl(800, 1500), drift=-1.5e-3, vol=0.004)
        jahr = pd.to_datetime(df["date"]).dt.year
        anf = df.groupby(jahr)["A"].transform("first")
        ende = df.groupby(jahr)["A"].transform("last")
        if not bool(np.all(ende <= anf)):
            k.notiz(f"Startwert {s}: ein Jahr ohne Kursverlust, übersprungen")
            continue
        r = _sim(df, _fonds(pe=30), tax=sl.tax_profile(base_rate=3.0, sparer_pauschbetrag=0))
        k.vergleiche("steuer", float(r["tax_report"]["total_taxes_paid"]), 0.0, fall=f"Startwert {s}")


@eigenschaft(
    "T-14", gesetz="§ 23: Ein Gewinn aus einem Verkauf mehr als ein Jahr nach dem Kauf ist steuerfrei; unter der "
                   "Freigrenze ist der Jahressaldo steuerfrei.",
    quelle="Hilfe simulation(open_lots: private_sale nur innerhalb eines Jahres); Hilfe "
           "tax_profile(private_sale_threshold: Freigrenze § 23 Abs. 3 Satz 5 EStG)",
    felder={"steuer": gleich()}, bausteine=["engine_core_impl.h:Engine::settle_p23"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        st = _fonds(spread=0.1, asset_class="certificate", tax_regime="private_sale")
        prof = sl.tax_profile(income=sl.income_rate(40))
        df = _eine(rng, k.anzahl(500, 900), drift=1e-3)
        r = _sim(df, st, liquidate=True, tax=prof)
        k.vergleiche("steuer", float(r["tax_report"]["total_taxes_paid"]), 0.0, fall=f"Haltefrist, Startwert {s}")
        kurz = df.iloc[:120].reset_index(drop=True)
        kurz["A"] = np.linspace(100.0, 100.0 + float(rng.uniform(1, 9)), len(kurz))
        r2 = _sim(kurz, st, start_value=10000.0, liquidate=True, tax=prof)       # Gewinn unter 1000 EUR
        k.vergleiche("steuer", float(r2["tax_report"]["total_taxes_paid"]), 0.0, fall=f"Freigrenze, Startwert {s}")


@eigenschaft(
    "T-15", gesetz="Günstigerprüfung: je Jahr ist guenstiger genau dann wahr, wenn die Belastung mit Prüfung "
                   "kleiner ist, und die Abrechnung trägt die kleinere Belastung (settlement + abgeltung_burden).",
    quelle="Hilfe simulation(Einkommensteuertarif, § 32d Abs. 6 EStG; tariff_years)",
    felder={"pruefung": gleich(), "belastung": toleranz(1e-9, bezug="eins")},
    bausteine=["engine_core_impl.h:Engine::settle_gp", "engine_core_impl.h:Engine::tariff_book"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(800, 1500)
        df = kurse(rng, n, ("A", "B", "C"), drift=(9e-4, 4e-4, 2e-4))
        for zve in (12000.0, 25000.0, 90000.0):
            r = _sim(df, _zwei_fonds(), start_value=60000.0, rebalance=sl.rebalance_plan(span=3),
                     tax=sl.tax_profile(base_rate=2.0, guenstigerpruefung=True, sparer_pauschbetrag=500,
                                        income=sl.income_tariff(zve)))
            ty = r["tax_report"]["tariff_years"]
            m = ty["burden_with_gp"].notna().to_numpy() & ty["burden_without_gp"].notna().to_numpy()
            if not m.any():
                continue
            w, o = ty["burden_with_gp"].to_numpy()[m], ty["burden_without_gp"].to_numpy()[m]
            k.vergleiche("pruefung", ty["guenstiger"].to_numpy()[m].astype(bool), w < o, fall=f"zvE {zve}, {s}")
            k.vergleiche("belastung", (ty["settlement"] + ty["abgeltung_burden"]).to_numpy()[m], np.minimum(w, o),
                         fall=f"zvE {zve}, {s}")


def _vp_reihenfolge(k, ohne_verlust):
    for s in k.startwerte(4, 12) if ohne_verlust else k.startwerte(8, 24):
        rng = k.rng(s)
        n = k.anzahl(800, 1500)
        if ohne_verlust:
            df = kurse(rng, n, ("A", "B", "C"), drift=(9e-4, 6e-4, 3e-4), vol=0.002)
            prof = sl.tax_profile(base_rate=2.5, sparer_pauschbetrag=0)
        else:
            df = kurse(rng, n, ("A", "B", "C"), drift=(9e-4, 6e-4, 3e-4))
            prof = sl.tax_profile(base_rate=2.5, sparer_pauschbetrag=150)
        a = _sim(df, _zwei_fonds(), tax=prof)
        st2 = sl.create_strategy(**{x: _zwei_fonds()[x] for x in ("C", "B", "A")})
        b = _sim(vertausche_spalten(df, ["date", "C", "B", "A"]), st2, tax=prof)
        k.vergleiche("werte", np.asarray(a["worth"]), np.asarray(b["worth"]), fall=f"worth, {s}", kappa=n)
        k.vergleiche("werte", a["tax_report"]["total_taxes_paid"], b["tax_report"]["total_taxes_paid"],
                     fall=f"Steuer, {s}", kappa=n)
        for x in ("A", "B", "C"):
            k.vergleiche("werte", np.asarray(a["report"][x]["total"]), np.asarray(b["report"][x]["total"]),
                         fall=f"report {x}, {s}", kappa=n)


@eigenschaft(
    "T-16", gesetz="Die Vorabpauschale mehrerer Fonds am selben Tag wird unabhängig von der Reihenfolge der Anlagen "
                   "verrechnet (Buy-and-Hold, Zwangsverkäufe ohne Verlust und ohne Pauschbetrag).",
    quelle="Hilfe simulation(Steuer und Pauschbetrag anteilig, unabhängig von ihrer Reihenfolge in strategy)",
    felder={"werte": toleranz(c=8, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine::settle_vp", "engine_core_impl.h:Engine::vp_taxes"])
def _(k):
    _vp_reihenfolge(k, True)


@eigenschaft(
    "T-23", gesetz="Auch mit Sparer-Pauschbetrag und Verlusten hängen Steuern und Endwert nicht von der Reihenfolge "
                   "der Anlagen ab, wenn mehrere Zwangsverkäufe für die Vorabpauschale am selben Tag anfallen.",
    quelle="Strategie 5.2 (Vertauschung); Hilfe simulation(Verteilung unabhängig von der Reihenfolge in strategy)",
    gilt="heute",
    felder={"werte": toleranz(c=8, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine::pay_vp", "engine_core_impl.h:Engine::pay_group",
               "engine_core_impl.h:Engine::bt_add"])
def _(k):
    _vp_reihenfolge(k, False)


@eigenschaft(
    "T-17", gesetz="Alle Geldbeträge einschließlich Sparer-Pauschbetrag und § 23-Freigrenze mal 2^k skalieren "
                   "Steuern, genutzten Pauschbetrag und Verlustvorträge genau mit 2^k.",
    quelle="Strategie 5.2 (Skalierung, feste Beträge mitskaliert); Hilfe Bausteine (keine Cent-Rundung der "
           "Abgeltungsteuer)",
    felder={"skaliert": gleich()}, bausteine=["engine_core_impl.h:Engine::pay_tax",
                                              "engine_core_impl.h:Engine::settle_p23"])
def _(k):
    st = sl.create_strategy(A=sl.asset_config(share=0.5, spread=0.2, partial_exemption=30),
                            B=sl.asset_config(share=0.3, spread=0.1),
                            C=sl.asset_config(share=0.2, asset_class="certificate", tax_regime="private_sale"))
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        df = kurse(rng, k.anzahl(800, 1500), ("A", "B", "C"), drift=(9e-4, -3e-4, 5e-4), vol=(0.012, 0.015, 0.02))
        out = []
        for c in (1.0, 2.0 ** -9, 2.0 ** 7):
            r = _sim(df, st, start_value=20000 * c, dca=sl.dca_plan(300 * c, 1), rebalance=sl.rebalance_plan(span=2),
                     tax=sl.tax_profile(base_rate=2.0, sparer_pauschbetrag=600 * c, private_sale_threshold=1000 * c,
                                        income=sl.income_rate(38)))
            tr = r["tax_report"]
            out.append({f: float(tr[f]) / c for f in ("total_taxes_paid", "sparer_pauschbetrag_used",
                                                        "loss_carryforward_capital", "loss_carryforward_private")})
        k.vergleiche("skaliert", out[0], out[1], fall=f"Startwert {s}, 2^-9")
        k.vergleiche("skaliert", out[0], out[2], fall=f"Startwert {s}, 2^7")


@eigenschaft(
    "T-18", gesetz="Die gezahlten Steuern abzüglich Erstattungen sind nie negativ (Erstattung nur für zuvor im Jahr "
                   "versteuerte Gewinne), auch bei Verlusten.",
    quelle="Hilfe simulation(tax_report$total_taxes_paid; § 20-Erstattung bei Verlust nach versteuerten Gewinnen)",
    felder={"steuer": gleich()}, bausteine=["engine_core_impl.h:Engine::year_change",
                                            "engine_core_impl.h:Engine::refund_weights"])
def _(k):
    for s in k.startwerte(5, 20):
        rng = k.rng(s)
        df = kurse(rng, k.anzahl(800, 1500), ("A", "B", "C"), drift=(-4e-4, 2e-4, -1e-4), vol=(0.02, 0.015, 0.01))
        r = _sim(df, _zwei_fonds(), rebalance=sl.rebalance_plan(span=1), liquidate=True,
                 tax=sl.tax_profile(base_rate=1.0, sparer_pauschbetrag=0))
        v = float(r["tax_report"]["total_taxes_paid"])
        k.pruefe(v >= 0, "steuer", f"total_taxes_paid = {v}", f"Startwert {s}")


@eigenschaft(
    "T-19", gesetz="Mit Ernte (harvest_rule) wird der Sparer-Pauschbetrag mindestens so weit genutzt wie ohne "
                   "(ohne Kosten).",
    quelle="Hilfe tax_profile(harvest: Gewinne bis zum freien Sparer-Pauschbetrag realisieren und wieder anlegen)",
    felder={"pauschbetrag": gleich()},
    bausteine=["engine_core_impl.h:Engine::harvest_group", "engine_core_impl.h:Engine::day_harvest"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        df = kurse(rng, k.anzahl(800, 1500), ("A", "B", "C"), drift=(9e-4, 4e-4, 2e-4))
        st = sl.create_strategy(A=sl.asset_config(share=0.5, partial_exemption=30), B=sl.asset_config(share=0.3),
                                C=sl.asset_config(share=0.2))
        a = _sim(df, st, tax=sl.tax_profile(sparer_pauschbetrag=800))
        b = _sim(df, st, tax=sl.tax_profile(sparer_pauschbetrag=800, harvest=sl.harvest_rule()))
        ua, ub = float(a["tax_report"]["sparer_pauschbetrag_used"]), float(b["tax_report"]["sparer_pauschbetrag_used"])
        k.pruefe(ub >= ua - 1e-9, "pauschbetrag", f"mit Ernte {ub:.2f} < ohne {ua:.2f}", f"Startwert {s}")


@eigenschaft(
    "T-20", gesetz="Übersteigen schon die Ordergebühren von Verkauf und Rückkauf die größtmögliche Ersparnis "
                   "(Steuersatz × Sparer-Pauschbetrag), wird nicht geerntet: Ergebnis gleich wie ohne harvest_rule.",
    quelle="Bündelplan B3, Abnahme (Ernteregel Steuersatz × Gewinn > Spread + Gebühren)",
    felder={"ergebnis": gleich()}, bausteine=["engine_core_impl.h:Engine::harvest_group"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        df = _eine(rng, k.anzahl(800, 1200), drift=8e-4, vol=0.008)
        st = _fonds(spread=0.5)
        kosten = sl.sim_costs(order_fee=300)          # 2 · 300 EUR > 26,375 % · 1000 EUR = 263,75 EUR
        a = _sim(df, st, start_value=50000.0, costs=kosten, tax=sl.tax_profile(sparer_pauschbetrag=1000))
        b = _sim(df, st, start_value=50000.0, costs=kosten,
                 tax=sl.tax_profile(sparer_pauschbetrag=1000, harvest=sl.harvest_rule()))
        k.vergleiche("ergebnis", np.asarray(a["worth"]), np.asarray(b["worth"]), fall=f"Startwert {s}")


@eigenschaft(
    "T-24", gesetz="Mit Ernte (harvest_rule) mehrerer Anlagen am selben Tag hängen Steuern, genutzter Pauschbetrag und "
                   "Endwert nicht von der Reihenfolge der Anlagen ab (Tages-Batch: Raum anteilig nach erntbarem Gewinn).",
    quelle="Entscheidung 287 (Tax Harvesting gegen den übrigen Tages-Batch); Hilfe tax_profile(harvest)",
    felder={"werte": toleranz(c=8, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine::harvest_group", "engine_core_impl.h:Engine::bt_eval"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(800, 1500)
        df = kurse(rng, n, ("A", "B", "C"), drift=(9e-4, 6e-4, 3e-4))
        st = {"A": sl.asset_config(share=0.4, spread=0.1, partial_exemption=30),
              "B": sl.asset_config(share=0.35, asset_class="certificate"),
              "C": sl.asset_config(share=0.25, spread=0.2, asset_class="certificate")}
        prof = sl.tax_profile(sparer_pauschbetrag=800, harvest=sl.harvest_rule(day="11-15"))
        a = _sim(df, sl.create_strategy(**st), costs=sl.sim_costs(order_fee=1), tax=prof)
        b = _sim(vertausche_spalten(df, ["date", "C", "B", "A"]), sl.create_strategy(**{x: st[x] for x in ("C", "B", "A")}),
                 costs=sl.sim_costs(order_fee=1), tax=prof)
        k.vergleiche("werte", np.asarray(a["worth"]), np.asarray(b["worth"]), fall=f"worth, {s}", kappa=n)
        for f in ("total_taxes_paid", "sparer_pauschbetrag_used"):
            k.vergleiche("werte", a["tax_report"][f], b["tax_report"][f], fall=f"{f}, {s}", kappa=n)


@eigenschaft(
    "T-21", gesetz="Kirchensteuer 0 wirkt wie der Standard; mit Kirchensteuer k ist der Satz der Abgeltungsteuer "
                   "25 %/(1 + 0,25 k) mal (1 + 5,5 % + k) und die Steuer eines Gewinns entsprechend.",
    quelle="Hilfe tax_profile(church_tax: § 32d Abs. 1 EStG, z. B. 27,99 % bei 9 %)",
    felder={"steuer": toleranz(c=16, bezug="eins")}, bausteine=["engine_core_impl.h:Engine::pay_tax"])
def _(k):
    for s in k.startwerte(4, 12):
        df = _eine(k.rng(s), k.anzahl(300, 700), drift=2e-3, vol=0.005)
        a = _lauf_liq(df)
        b = _sim(df, _fonds(spread=0.1), liquidate=True, tax=sl.tax_profile(church_tax=0, sparer_pauschbetrag=0))
        k.vergleiche("steuer", float(a["tax_report"]["total_taxes_paid"]), float(b["tax_report"]["total_taxes_paid"]),
                     fall=f"k = 0, Startwert {s}", kappa=1)
        for kk in (8.0, 9.0):
            c = _lauf_liq(df, church=kk)
            q = 0.25 / (1 + 0.25 * kk / 100) * (1 + 0.055 + kk / 100) / 0.26375
            k.vergleiche("steuer", q * float(a["tax_report"]["total_taxes_paid"]),
                         float(c["tax_report"]["total_taxes_paid"]), fall=f"k = {kk}, Startwert {s}", kappa=4)


@eigenschaft(
    "T-22", gesetz="Störungstest: Kurse relativ um 1e-13 gestört ändern Steuern und Endwert nur im Rahmen der "
                   "Störung (abseits der Freigrenze).",
    quelle="Strategie 5.3 (Störungstest)",
    felder={"streuung": toleranz(c=1, bezug="element")},
    bausteine=["engine_core_impl.h:Engine::pay_tax", "engine_core_impl.h:Engine::settle_vp"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(800, 1500)
        df = kurse(rng, n, ("A", "B", "C"), drift=(9e-4, 4e-4, 2e-4))
        df2 = stoere_spalten(df, ["A", "B", "C"], rng)
        kw = dict(dca=sl.dca_plan(200, 1), rebalance=sl.rebalance_plan(span=3),
                  tax=sl.tax_profile(base_rate=2.0, sparer_pauschbetrag=600))
        a = _sim(df, _zwei_fonds(), **kw)
        b = _sim(df2, _zwei_fonds(), **kw)
        kap = kappa_stoerung(kappa=4, c=16) / EPS
        sa, sb = float(a["tax_report"]["total_taxes_paid"]), float(b["tax_report"]["total_taxes_paid"])
        verst = max(1.0, float(a["worth"][-1]) / max(sa, 1.0))      # Steuer hängt am Gewinn: κ ~ Depotwert / Steuer
        k.vergleiche("streuung", sa, sb, fall=f"Steuer, {s}", kappa=kap * verst)
        k.vergleiche("streuung", float(a["worth"][-1]), float(b["worth"][-1]), fall=f"Endwert, {s}", kappa=kap)
