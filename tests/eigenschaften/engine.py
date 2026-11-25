"""Eigenschaften der Engine (simulation): Abschneiden, Skalierung, Grenzfälle, Vertauschung, Bilanz, Zielerreichung,
Störung. Quellen: Strategie 5.2/5.3 (Strategie nach Stufe 1), Hilfe von simulation() und der Bausteine."""
from __future__ import annotations

import numpy as np
import pandas as pd

import simlev as sl
from gemeinsam import (EPS, abschneiden, ab_index, eigenschaft, gleich, kappa_stoerung, kopie, kurse,
                       ruf, signale, skaliere, stoere_spalten, summe, toleranz, vertausche_spalten)

BUCHSTABE = "E"
GRUPPE = "Engine"

ANL = ("A", "B", "C")


# ---------------------------------------------------------------------------------------------------------------------
# Hilfen der Gruppe
# ---------------------------------------------------------------------------------------------------------------------

def _sim(df, st, **kw):
    r, _ = ruf(sl.simulation, df, st, **kw)
    return r


def _strat(spreads=(0.2, 0.1, 0.0), shares=(0.5, 0.3, 0.2), pe=(0.0, 0.0, 0.0), namen=ANL, **extra):
    a = {}
    for i, n in enumerate(namen):
        a[n] = sl.asset_config(share=shares[i], spread=spreads[i], partial_exemption=pe[i], **extra.get(n, {}))
    return sl.create_strategy(**a)


def _daten(rng, n, namen=ANL, **kw):
    return kurse(rng, n, namen, drift=kw.pop("drift", (6e-4, 3e-4, 1e-4)[:len(namen)]),
                 vol=kw.pop("vol", (0.012, 0.008, 0.004)[:len(namen)]), **kw)


def _tage(r, t):
    """Zeitreihen des Ergebnisses bis Zeile t (ohne t) als dict, report je Anlage."""
    out = {f: np.asarray(r[f])[:t] for f in ("worth", "twr_index", "invested", "drawdowns")}
    out["report"] = {a: {k: np.asarray(v)[:t] for k, v in rep.items()} for a, rep in r["report"].items()}
    return out


def _aufbauten(rng, n):
    """Mehrere Aufbauten der Engine (Name, Strategie, Argumente) für dieselben Daten."""
    st = _strat()
    sig = {"A": dict(trading="signal", signal_buy="kauf", signal_sell="verkauf")}
    stsig = _strat(**sig)
    ev = np.zeros(n, dtype=bool)
    ev[rng.choice(np.arange(5, n - 5), 6, replace=False)] = True
    return [
        ("bnh", st, {}),
        ("rebalancing", st, dict(rebalance=sl.rebalance_plan(span=3))),
        ("sparplan", st, dict(dca=sl.dca_plan(150, 1), rebalance=sl.rebalance_plan(span=6, thresh=2))),
        ("signal", stsig, dict(dca=sl.dca_plan(100, 1))),
        ("steuer", _strat(pe=(30, 15, 0)), dict(dca=sl.dca_plan(150, 1), rebalance=sl.rebalance_plan(span=3),
                                                 tax=sl.tax_profile(base_rate=2.5, sparer_pauschbetrag=500))),
        ("kosten", st, dict(dca=sl.dca_plan(150, 1), rebalance=sl.rebalance_plan(span=3),
                            costs=sl.sim_costs(order_fee={"fixed": 1.5, "percent": 0.1, "max": 30}, dca_fee=0.5,
                                               custody_fee={"fixed": 5, "percent": 0.1}))),
        ("ereignis", st, dict(rebalance=sl.rebalance_plan(event_col="ev"))),
    ], ev


def _mit_spalten(df, rng, ev):
    s = signale(rng, len(df), 0.6)
    out = kopie(df)
    out["kauf"] = s
    out["verkauf"] = ~s
    out["ev"] = ev
    return out


# ---------------------------------------------------------------------------------------------------------------------
# Abschneiden
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "E-01", gesetz="Die Drawdowns bis Tag t ändern sich nicht, wenn die Daten nach t entfernt werden, auch wenn der "
                   "erste Sparplan-Zufluss erst nach t kommt.",
    quelle="Strategie 5.2 (Abschneidetest); Hilfe simulation(), Feld drawdowns",
    gilt="heute",
    felder={"drawdowns": gleich()}, bausteine=["evaluate_core_impl.h:evaluate"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        df = _daten(rng, 300, ("A", "B"))
        st = _strat(namen=("A", "B"), shares=(0.6, 0.4))
        voll = _sim(df, st, dca=sl.dca_plan(100, 1))
        t = 15                                   # vor der ersten Rate (Monatstermin nach dem Start)
        kurz = _sim(abschneiden(df, t), st, dca=sl.dca_plan(100, 1))
        k.vergleiche("drawdowns", np.asarray(voll["drawdowns"])[:t - 1], np.asarray(kurz["drawdowns"])[:t - 1],
                     fall=f"Startwert {s}, t = {t}")


@eigenschaft(
    "E-02", gesetz="Werden die Daten nach Tag t entfernt, bleiben worth, twr_index, invested, drawdowns und report "
                   "bis zum Vortag von t bitgleich (Termine, Signale, Steuer, Kosten, Ereignisse).",
    quelle="Strategie 5.2 (Abschneidetest)",
    felder={"reihen": gleich()},
    bausteine=["engine_core_impl.h:Engine::run_days", "prepare_core_impl.h:prepare", "prepare_core_impl.h:sched_of",
               "evaluate_core_impl.h:evaluate"])
def _(k):
    for s in k.startwerte(4, 16):
        rng = k.rng(s)
        n = k.anzahl(500, 900)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        t = int(rng.integers(n // 3, 2 * n // 3))
        for name, st, kw in auf:
            a = _sim(df, st, **kw)
            b = _sim(abschneiden(df, t), st, **kw)
            k.vergleiche("reihen", _tage(a, t - 1), _tage(b, t - 1), fall=f"{name}, Startwert {s}, t = {t}")


@eigenschaft(
    "E-03", gesetz="Werden die Kurse nach Tag t geändert, bleiben worth, twr_index, invested, drawdowns und report "
                   "bis zum Vortag von t bitgleich.",
    quelle="Strategie 5.2 (Abschneidetest: Daten nach t geändert)",
    felder={"reihen": gleich()},
    bausteine=["engine_core_impl.h:Engine::run_days", "evaluate_core_impl.h:evaluate"])
def _(k):
    for s in k.startwerte(4, 16):
        rng = k.rng(s)
        n = k.anzahl(500, 900)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        t = int(rng.integers(n // 3, 2 * n // 3))
        df2 = ab_index(df, t, rng, ANL)
        for name, st, kw in auf:
            a = _sim(df, st, **kw)
            b = _sim(df2, st, **kw)
            k.vergleiche("reihen", _tage(a, t - 1), _tage(b, t - 1), fall=f"{name}, Startwert {s}, t = {t}")


# ---------------------------------------------------------------------------------------------------------------------
# Skalierung
# ---------------------------------------------------------------------------------------------------------------------

def _betraege(c, steuer=True, depot=True):
    kosten = dict(order_fee={"fixed": 1.5 * c, "percent": 0.1, "min": 2 * c, "max": 40 * c}, dca_fee=0.5 * c)
    if depot:
        kosten["custody_fee"] = {"fixed": 3 * c, "percent": 0.1, "min": 4 * c, "max": 60 * c}
    kw = dict(start_value=10000 * c, dca=sl.dca_plan(150 * c, 1), rebalance=sl.rebalance_plan(span=3),
              costs=sl.sim_costs(**kosten))
    if steuer:
        kw["tax"] = sl.tax_profile(base_rate=2.5, sparer_pauschbetrag=800 * c, private_sale_threshold=1000 * c)
    return kw


def _skal_felder(r, c):
    return {"worth": np.asarray(r["worth"]) / c, "invested": np.asarray(r["invested"]) / c,
            "twr_index": np.asarray(r["twr_index"]), "drawdowns": np.asarray(r["drawdowns"]),
            "cagr": r["cagr"], "steuer": r["tax_report"]["total_taxes_paid"] / c,
            "report": {a: {"worth": np.asarray(v["worth"]) / c, "money": np.asarray(v["money"]) / c}
                       for a, v in r["report"].items()}}


def _strat_steuer():
    return sl.create_strategy(
        A=sl.asset_config(share=0.5, spread=0.2, partial_exemption=30),
        B=sl.asset_config(share=0.3, spread=0.1),
        C=sl.asset_config(share=0.2, asset_class="certificate", tax_regime="private_sale"))


@eigenschaft(
    "E-04", gesetz="Alle Geldbeträge (Startwert, Sparrate, Gebühren einschließlich Depotgebühr, Freibeträge) mal 2^k "
                   "skalieren worth, invested und Steuern genau mit 2^k; Renditen und Drawdowns bleiben bitgleich.",
    quelle="Strategie 5.2 (Skalierung: Beträge mal Konstante, feste Beträge mitskaliert)",
    gilt="erwartet", verweis="Phase 2a (feste Schwelle 0,005 EUR bei Zahlung der Depotgebühr; Kernvertrag "
                             "Regel 7, benannte relative Schwellen)",
    felder={"skaliert": gleich()}, bausteine=["engine_core_impl.h:Engine::day_custody",
                                              "engine_core_impl.h:Engine::pay_one"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        df = _daten(rng, k.anzahl(800, 1500), drift=(8e-4, 4e-4, 2e-4))
        st = _strat_steuer()
        a = _sim(df, st, **_betraege(1.0))
        for c in (2.0 ** -12, 2.0 ** 10):
            b = _sim(df, st, **_betraege(c))
            k.vergleiche("skaliert", _skal_felder(a, 1.0), _skal_felder(b, c), fall=f"Startwert {s}, Faktor {c:g}")


@eigenschaft(
    "E-05", gesetz="Ohne Depotgebühr skalieren alle Geldbeträge (Startwert, Sparrate, Order- und Sparplangebühr, "
                   "Sparer-Pauschbetrag, Freigrenze) mal 2^k worth, invested und Steuern genau mit 2^k; Renditen "
                   "und Drawdowns bleiben bitgleich.",
    quelle="Strategie 5.2 (Skalierung); Hilfe Bausteine: keine Cent-Rundung der Abgeltungsteuer",
    felder={"skaliert": gleich()},
    bausteine=["engine_core_impl.h:Engine", "evaluate_core_impl.h:evaluate"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        df = _daten(rng, k.anzahl(800, 1500), drift=(8e-4, 4e-4, 2e-4))
        st = _strat_steuer()
        a = _sim(df, st, **_betraege(1.0, depot=False))
        for c in (2.0 ** -12, 4.0, 2.0 ** 10):
            b = _sim(df, st, **_betraege(c, depot=False))
            k.vergleiche("skaliert", _skal_felder(a, 1.0), _skal_felder(b, c), fall=f"Startwert {s}, Faktor {c:g}")


@eigenschaft(
    "E-06", gesetz="Alle Geldbeträge mal 3 (keine Zweierpotenz) skalieren worth und invested mit 3 bis auf Rundung "
                   "(Schranke c·κ·eps, κ = Zahl der Tage).",
    quelle="Strategie 5.2 (Skalierung)",
    felder={"skaliert": toleranz(c=8, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine", "evaluate_core_impl.h:evaluate"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(800, 1500)
        df = _daten(rng, n, drift=(8e-4, 4e-4, 2e-4))
        st = _strat_steuer()
        for depot in (False, True):
            a = _sim(df, st, **_betraege(1.0, depot=depot))
            b = _sim(df, st, **_betraege(3.0, depot=depot))
            for f in ("worth", "invested"):
                k.vergleiche("skaliert", np.asarray(a[f]), np.asarray(b[f]) / 3.0,
                             fall=f"{f}, Startwert {s}, Depotgebühr {depot}", kappa=n)
            for an in ANL:
                k.vergleiche("skaliert", np.asarray(a["report"][an]["total"]), np.asarray(b["report"][an]["total"]) / 3,
                             fall=f"report {an}, Startwert {s}, Depotgebühr {depot}", kappa=n)


@eigenschaft(
    "E-07", gesetz="Kurse je Anlage mal 2^k (Bruchteile erlaubt, ohne Splits) lassen worth, twr_index, drawdowns, "
                   "report und Steuern bitgleich.",
    quelle="Strategie 5.2 (Skalierung: Kurse mal Konstante lassen Renditen und Gewichte gleich)",
    felder={"werte": gleich()}, bausteine=["engine_core_impl.h:Engine::market_update",
                                           "engine_core_impl.h:Engine::perform_buy"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(600, 1200)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        df2 = skaliere(df, ANL, (2.0 ** 5, 2.0 ** -7, 2.0 ** 20))
        for name, st, kw in auf:
            a = _sim(df, st, **kw)
            b = _sim(df2, st, **kw)
            fa = _tage(a, len(a["worth"]))
            fb = _tage(b, len(b["worth"]))
            fa["steuer"], fb["steuer"] = a["tax_report"]["total_taxes_paid"], b["tax_report"]["total_taxes_paid"]
            k.vergleiche("werte", fa, fb, fall=f"{name}, Startwert {s}")


@eigenschaft(
    "E-08", gesetz="Kurse je Anlage mal beliebige Konstante lassen worth, twr_index und report bis auf Rundung gleich "
                   "(Schranke c·κ·eps, κ = Zahl der Tage).",
    quelle="Strategie 5.2 (Skalierung)",
    felder={"werte": toleranz(c=8, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine::market_update", "engine_core_impl.h:Engine::perform_buy"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(600, 1200)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        df2 = skaliere(df, ANL, (3.7, 0.013, 1234.5))
        for name, st, kw in auf:
            if name == "steuer":
                continue                       # Steuer: Freigrenzen-Sprünge können kippen; siehe T-Gruppe
            a = _sim(df, st, **kw)
            b = _sim(df2, st, **kw)
            for f in ("worth", "twr_index"):
                k.vergleiche("werte", np.asarray(a[f]), np.asarray(b[f]), fall=f"{f}, {name}, Startwert {s}",
                             kappa=n)
            for an in ANL:
                k.vergleiche("werte", np.asarray(a["report"][an]["total"]), np.asarray(b["report"][an]["total"]),
                             fall=f"report {an}, {name}, Startwert {s}", kappa=n)


@eigenschaft(
    "E-09", gesetz="Automatische Splits ändern keinen Wert: worth und twr_index mit split_rule gleich ohne, bis auf "
                   "Rundung (Bruchteile erlaubt).",
    quelle="Hilfe split_rule (Bestand, Lots und Kurshistorie werden umgerechnet)",
    felder={"werte": toleranz(c=16, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine::day_split", "engine_core_impl.h:Engine::asset_split"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(800, 1500)
        df = _daten(rng, n, drift=(1.5e-3, -1.2e-3, 2e-4), vol=(0.02, 0.02, 0.005))
        st = _strat()
        for kw in (dict(rebalance=sl.rebalance_plan(span=3)), dict(dca=sl.dca_plan(150, 1))):
            a = _sim(df, st, **kw)
            b = _sim(df, st, splits=sl.split_rule([60, 160]), **kw)
            for f in ("worth", "twr_index"):
                k.vergleiche("werte", np.asarray(a[f]), np.asarray(b[f]), fall=f"{f}, Startwert {s}", kappa=n)


# ---------------------------------------------------------------------------------------------------------------------
# Grenzfälle
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "E-10", gesetz="Ohne Kosten, Steuer und Sparplan folgt eine einzelne Anlage dem Kurs: worth = start_value · "
                   "P_t / P_0 und twr_index = P_t / P_0 (reine Verzinsung).",
    quelle="Strategie 5.2 (Grenzfälle: Kosten und Steuer null ergibt reine Verzinsung)",
    felder={"verlauf": toleranz(c=4, bezug="element")},
    bausteine=["engine_core_impl.h:Engine::market_update", "evaluate_core_impl.h:evaluate"])
def _(k):
    for s in k.startwerte(5, 20):
        rng = k.rng(s)
        n = k.anzahl(600, 1500)
        df = _daten(rng, n, ("A",))
        st = sl.create_strategy(A=sl.asset_config(share=1))
        r = _sim(df, st, start_value=12345.0)
        d = pd.to_datetime(pd.Series(r["dates"])).dt.date.to_numpy()
        p = pd.Series(df["A"].to_numpy(), index=df["date"]).reindex(d).ffill().to_numpy()
        k.vergleiche("verlauf", np.asarray(r["worth"]), 12345.0 * p / p[0], fall=f"worth, Startwert {s}", kappa=2)
        k.vergleiche("verlauf", np.asarray(r["twr_index"]), p / p[0], fall=f"twr_index, Startwert {s}", kappa=n)


@eigenschaft(
    "E-11", gesetz="Eine zusätzliche Kursspalte in data, die keine Anlage der Strategie ist, ändert nichts.",
    quelle="Strategie 5.2 (Grenzfälle: eine Anlage mit Gewicht null ändert nichts; Gewicht 0 lehnt asset_config ab, "
           "geprüft wird daher die ungenutzte Spalte)",
    felder={"reihen": gleich()},
    bausteine=["prepare_core_impl.h:prepare", "engine_core_impl.h:Engine::run_days"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(500, 1000)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        df2 = kopie(df)
        df2["Z"] = _daten(rng, n, ("Z",))["Z"].to_numpy()
        for name, st, kw in auf:
            a = _sim(df, st, **kw)
            b = _sim(df2, st, **kw)
            k.vergleiche("reihen", _tage(a, len(a["worth"])), _tage(b, len(b["worth"])), fall=f"{name}, {s}")


@eigenschaft(
    "E-12", gesetz="Kosten null wirken wie keine Kosten: sim_costs(order_fee = 0, dca_fee = 0, custody_fee = 0) "
                   "gibt dasselbe Ergebnis wie costs = None.",
    quelle="Strategie 5.2 (Grenzfälle); Hilfe simulation(costs = None: keine Kosten)",
    felder={"ergebnis": gleich()}, bausteine=["engine_core_impl.h:Engine::fee_amount"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(500, 1000)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        for name, st, kw in auf:
            if "costs" in kw:
                continue
            a = _sim(df, st, costs=None, **kw)
            b = _sim(df, st, costs=sl.sim_costs(order_fee=0, dca_fee=0, custody_fee=0), **kw)
            fa, fb = _tage(a, len(a["worth"])), _tage(b, len(b["worth"]))
            fa["cagr"], fb["cagr"] = a["cagr"], b["cagr"]
            k.vergleiche("ergebnis", fa, fb, fall=f"{name}, Startwert {s}")


@eigenschaft(
    "E-13", gesetz="Steuer null wirkt wie keine Steuer: tax_profile(rate = 0) gibt dieselben Werte wie tax = None "
                   "(bis auf Rundung).",
    quelle="Strategie 5.2 (Grenzfälle: Kosten und Steuer gleich null)",
    felder={"ergebnis": toleranz(c=4, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine::pay_tax", "engine_core_impl.h:Engine::settle_vp"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(600, 1200)
        df = _daten(rng, n, drift=(8e-4, 4e-4, 2e-4))
        st = _strat_steuer()
        for kw in (dict(rebalance=sl.rebalance_plan(span=3)), dict(dca=sl.dca_plan(150, 1))):
            a = _sim(df, st, tax=None, **kw)
            b = _sim(df, st, tax=sl.tax_profile(rate=0, base_rate=2.5), **kw)
            for f in ("worth", "twr_index"):
                k.vergleiche("ergebnis", np.asarray(a[f]), np.asarray(b[f]), fall=f"{f}, Startwert {s}", kappa=n)


# ---------------------------------------------------------------------------------------------------------------------
# Vertauschung
# ---------------------------------------------------------------------------------------------------------------------

def _vertauscht(k, nur_steuer):
    for s in (k.startwerte(12, 30) if nur_steuer else k.startwerte(4, 12)):
        rng = k.rng(s)
        n = k.anzahl(600, 1200)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        neu = ["C", "A", "B"]
        df2 = vertausche_spalten(df, ["date"] + neu + ["kauf", "verkauf", "ev"])
        for name, st, kw in auf:
            if (name == "steuer") != nur_steuer:
                continue
            st2 = sl.create_strategy(**{a: st[a] for a in neu})
            a = _sim(df, st, **kw)
            b = _sim(df2, st2, **kw)
            for f in ("worth", "twr_index"):
                k.vergleiche("werte", np.asarray(a[f]), np.asarray(b[f]), fall=f"{f}, {name}, Startwert {s}", kappa=n)
            k.vergleiche("werte", a["tax_report"]["total_taxes_paid"], b["tax_report"]["total_taxes_paid"],
                         fall=f"Steuern, {name}, Startwert {s}", kappa=n)
            for an in ANL:
                k.vergleiche("werte", np.asarray(a["report"][an]["total"]), np.asarray(b["report"][an]["total"]),
                             fall=f"report {an}, {name}, Startwert {s}", kappa=n)


@eigenschaft(
    "E-14", gesetz="Die Reihenfolge der Anlagen in strategy und data ändert nur die Reihenfolge der Ausgabe: worth, "
                   "twr_index und report je Anlage bleiben bis auf Rundung gleich (ohne Steuer).",
    quelle="Strategie 5.2 (Vertauschung)",
    felder={"werte": toleranz(c=8, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine::pay_order", "engine_core_impl.h:Engine::day_rebalance"])
def _(k):
    _vertauscht(k, False)


@eigenschaft(
    "E-29", gesetz="Die Reihenfolge der Anlagen ändert auch mit Steuer (Rebalancing, Sparer-Pauschbetrag, "
                   "Teilfreistellung) weder worth noch die Steuern.",
    quelle="Strategie 5.2 (Vertauschung); Hilfe simulation() (Verteilung der Vorabpauschale unabhängig von der "
           "Reihenfolge in strategy)",
    gilt="heute",
    felder={"werte": toleranz(c=8, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine::day_rebalance", "engine_core_impl.h:Engine::reb_fixpoint",
               "engine_core_impl.h:Engine::bt_add"])
def _(k):
    _vertauscht(k, True)


def _luecken(rng, df, namen, anteil=0.06):
    """Je Anlage eigene Tage ohne Kurs (NA an zufälligen Zeilen ab der zweiten, nie alle Anlagen zugleich):
    verschiedene Handelstage je Anlage."""
    out = kopie(df)
    n = len(df)
    frei = np.arange(1, n)
    belegt = np.zeros(n, dtype=bool)
    for a in namen:
        k = max(1, int(anteil * n))
        w = rng.choice(frei[~belegt[frei]], k, replace=False)
        belegt[w] = True
        v = out[a].to_numpy(dtype=float).copy()
        v[w] = np.nan
        out[a] = v
    return out


@eigenschaft(
    "E-30", gesetz="Auch wenn Anlagen an verschiedenen Tagen handeln (wartendes Geld bis zum eigenen Handelstag) geht "
                   "die Bilanz auf: bei konstanten Kursen Endwert + Gebühren + Steuern = Startwert + Einzahlungen, "
                   "worth = Σ report.total, report.total = report.worth + report.money.",
    quelle="Bündelplan B3, Abnahme (Bilanz geht auf, auch mit wartendem Geld)",
    felder={"bilanz": toleranz(c=8, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine::day_pending", "engine_core_impl.h:Engine::day_rebalance",
               "engine_core_impl.h:Engine::day_trade", "prepare_core_impl.h:prepare"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(500, 1000)
        df = pd.DataFrame({"date": _daten(rng, n)["date"], "A": 101.5, "B": 47.25, "C": 1000.0})
        dl = _luecken(rng, df, ANL)
        st = _strat(spreads=(0, 0, 0))
        kosten = sl.sim_costs(order_fee={"fixed": 1.5, "percent": 0.1}, dca_fee=0.75)
        for kw in (dict(dca=sl.dca_plan(150, 1)), dict(dca=sl.dca_plan(150, 1), rebalance=sl.rebalance_plan(span=1)),
                   dict(dca=sl.dca_plan(150, 1), rebalance=sl.rebalance_plan(span=2), costs=kosten),
                   dict(dca=sl.dca_plan(150, 1), tax=sl.tax_profile(base_rate=2.0), rebalance=sl.rebalance_plan(span=3))):
            r = _sim(dl, st, **kw)
            links = [r["worth"][-1], r.get("fees_paid", 0.0) or 0.0, r["tax_report"]["total_taxes_paid"]]
            k.vergleiche("bilanz", summe(links), float(r["invested"][-1]), fall=f"Endwert, {sorted(kw)}, {s}",
                         kappa=n)
        dk = _luecken(rng, _daten(rng, n), ANL)
        auf, ev = _aufbauten(rng, n)
        dk = _mit_spalten(dk, rng, ev)
        for name, st2, kw in auf:
            r = _sim(dk, st2, start_value=10000.0, **kw)
            rep = r["report"]
            tot = np.sum([np.asarray(v["total"]) for v in rep.values()], axis=0)
            k.vergleiche("bilanz", np.asarray(r["worth"]), tot, fall=f"worth, {name}, {s}", kappa=len(rep))
            for an, v in rep.items():
                k.vergleiche("bilanz", np.asarray(v["total"]), np.asarray(v["worth"]) + np.asarray(v["money"]),
                             fall=f"total {an}, {name}, {s}", kappa=2)


@eigenschaft(
    "E-31", gesetz="Handeln alle Anlagen an denselben Tagen, ändert die Verschiebung je Anlage nichts: Zeilen, an denen "
                   "alle Kurse fehlen (gemeinsame Feiertage), geben dasselbe Ergebnis wie dieselben Daten ohne diese "
                   "Zeilen.",
    quelle="Bündelplan B3, Abnahme (bei gleichen Kalendern ändert KAL-3 nichts)",
    felder={"ergebnis": gleich()},
    bausteine=["prepare_core_impl.h:prepare", "engine_core_impl.h:Engine::day_pending"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(500, 1000)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        w = rng.choice(np.arange(1, n - 1), max(1, n // 25), replace=False)
        mit = kopie(df)
        for a in ANL:
            v = mit[a].to_numpy(dtype=float).copy()
            v[w] = np.nan
            mit[a] = v
        mit["ev"] = df["ev"].to_numpy() & ~np.isin(np.arange(n), w)
        ohne = mit.drop(index=w).reset_index(drop=True)
        for name, st, kw in auf:
            a = _sim(mit, st, **kw)
            b = _sim(ohne, st, **kw)
            k.vergleiche("ergebnis", np.asarray(a["worth"])[-1], np.asarray(b["worth"])[-1], fall=f"{name}, {s}")
            k.vergleiche("ergebnis", dict(a["statistics"]), dict(b["statistics"]), fall=f"statistics, {name}, {s}")


@eigenschaft(
    "E-32", gesetz="Geldzins 0 wirkt wie kein Geldzins: simulation(cash_rate = 0) gibt dieselben Werte wie ohne "
                   "Angabe, auch mit verschiedenen Handelstagen je Anlage.",
    quelle="Bündelplan B3, Abnahme (E-CASH mit Standard 0 ändert nichts)",
    felder={"ergebnis": gleich()},
    bausteine=["engine_core_impl.h:Engine::accrue", "engine_core_impl.h:Engine::batch_market_update"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = k.anzahl(400, 800)
        auf, ev = _aufbauten(rng, n)
        for daten in (_daten(rng, n), _luecken(rng, _daten(rng, n), ANL)):
            df = _mit_spalten(daten, rng, ev)
            for name, st, kw in auf:
                a = _sim(df, st, **kw)
                b = _sim(df, st, cash_rate=0, **kw)
                fa, fb = _tage(a, n * 2), _tage(b, n * 2)
                fa["statistics"], fb["statistics"] = dict(a["statistics"]), dict(b["statistics"])
                k.vergleiche("ergebnis", fa, fb, fall=f"{name}, {s}")


@eigenschaft(
    "E-15", gesetz="Die Reihenfolge der Spalten in data (bei gleicher strategy) ändert nichts; Kursspalten werden "
                   "über den Namen gefunden.",
    quelle="Hilfe simulation(data: je eine Kursspalte pro Asset, Name wie in strategy)",
    felder={"ergebnis": gleich()}, bausteine=["prepare_core_impl.h:prepare"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(500, 1000)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        df2 = vertausche_spalten(df, ["ev", "B", "verkauf", "C", "date", "kauf", "A"])
        for name, st, kw in auf:
            a = _sim(df, st, **kw)
            b = _sim(df2, st, **kw)
            k.vergleiche("ergebnis", _tage(a, len(a["worth"])), _tage(b, len(b["worth"])), fall=f"{name}, {s}")


# ---------------------------------------------------------------------------------------------------------------------
# Bilanz
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "E-16", gesetz="Bei konstanten Kursen geht kein Geld verloren: Endwert + gezahlte Gebühren = Startwert + "
                   "Einzahlungen (Order-, Sparplan- und Depotgebühr, Steuer ohne Gewinn null).",
    quelle="Strategie 5.2 (Bilanz: Einzahlungen, Kosten, Steuern und Endwert gehen auf); Hilfe simulation(fees_paid)",
    felder={"bilanz": toleranz(c=8, bezug="element")},
    bausteine=["engine_core_impl.h:Engine::fee_amount", "engine_core_impl.h:Engine::day_custody",
               "engine_core_impl.h:Engine::dca_flows"])
def _(k):
    for s in k.startwerte(5, 20):
        rng = k.rng(s)
        n = k.anzahl(800, 1600)
        df = pd.DataFrame({"date": _daten(rng, n)["date"], "A": 101.5, "B": 47.25, "C": 1000.0})
        st = _strat(spreads=(0, 0, 0))
        kosten = sl.sim_costs(order_fee={"fixed": 1.5, "percent": 0.1}, dca_fee=0.75,
                              custody_fee={"fixed": 4, "percent": 0.12})
        for kw in (dict(dca=sl.dca_plan(150, 1)), dict(dca=sl.dca_plan(150, 1), rebalance=sl.rebalance_plan(span=3)),
                   dict(dca=sl.dca_plan(150, 1), tax=sl.tax_profile(base_rate=2.0))):
            r = _sim(df, st, costs=kosten, **kw)
            links = [r["worth"][-1], r["fees_paid"], r["tax_report"]["total_taxes_paid"]]
            k.vergleiche("bilanz", summe(links), float(r["invested"][-1]), fall=f"{sorted(kw)}, Startwert {s}",
                         kappa=n)


@eigenschaft(
    "E-17", gesetz="Der Depotwert ist die Summe der Anlagen: worth = Σ report.total, report.total = report.worth + "
                   "report.money, invested = start_value + kumulierte Zuflüsse aus report.flows.",
    quelle="Hilfe simulation() (Felder worth, invested, report)",
    felder={"bilanz": toleranz(c=8, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine::total_report", "engine_core_impl.h:Engine::dca_flows"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(500, 1000)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        for name, st, kw in auf:
            r = _sim(df, st, start_value=10000.0, **kw)
            rep = r["report"]
            tot = np.sum([np.asarray(v["total"]) for v in rep.values()], axis=0)
            k.vergleiche("bilanz", np.asarray(r["worth"]), tot, fall=f"worth, {name}, {s}", kappa=len(rep))
            for an, v in rep.items():
                k.vergleiche("bilanz", np.asarray(v["total"]), np.asarray(v["worth"]) + np.asarray(v["money"]),
                             fall=f"total {an}, {name}, {s}", kappa=2)
            fl = np.cumsum(np.sum([np.asarray(v["flows"]) for v in rep.values()], axis=0))
            k.vergleiche("bilanz", np.asarray(r["invested"]), 10000.0 + fl, fall=f"invested, {name}, {s}", kappa=n)


@eigenschaft(
    "E-18", gesetz="Mit Sparplan erfüllt cagr die XIRR-Gleichung S(1+r)^T + Σ F_i (1+r)^(T−t_i) = W_n (Jahre = "
                   "Kalendertage/365,25, S = start_value plus Rate am Starttag).",
    quelle="Hilfe simulation(), Feld cagr",
    felder={"xirr": toleranz(c=64, bezug="element")}, bausteine=["evaluate_core_impl.h:xirr"])
def _(k):
    for s in k.startwerte(5, 20):
        rng = k.rng(s)
        n = k.anzahl(600, 1500)
        df = _daten(rng, n)
        st = _strat()
        for kw in (dict(dca=sl.dca_plan(150, 1)), dict(dca=sl.dca_plan(400, 3), costs=sl.sim_costs(order_fee=2))):
            r = _sim(df, st, start_value=10000.0, **kw)
            rr = float(r["cagr"])
            d = pd.to_datetime(pd.Series(r["dates"])).dt.date.to_numpy()
            fl = np.sum([np.asarray(v["flows"]) for v in r["report"].values()], axis=0)
            S = 10000.0 + fl[0]
            T = (d[-1] - d[0]).days / 365.25
            terme = [S * (1 + rr) ** T] + [fl[i] * (1 + rr) ** (T - (d[i] - d[0]).days / 365.25)
                                           for i in range(1, len(d)) if fl[i] != 0]
            kap = summe(np.abs(terme)) / abs(float(r["worth"][-1])) * 1e3   # Nullstelle nach Brent, Schritt ~1e-12
            k.vergleiche("xirr", summe(terme), float(r["worth"][-1]), fall=f"{sorted(kw)}, Startwert {s}",
                         kappa=kap)


@eigenschaft(
    "E-19", gesetz="Kennzahlen passen zu den Reihen: max_drawdown = größter Drawdown der echten Handelstage, "
                   "ohne Zuflüsse cagr = (W_n/S)^(1/T) − 1 und ulcer_index = Wurzel des mittleren quadrierten "
                   "Drawdowns.",
    quelle="Hilfe simulation(), Felder cagr, drawdowns, statistics",
    felder={"kennzahl": toleranz(c=64, bezug="element")}, bausteine=["evaluate_core_impl.h:evaluate"])
def _(k):
    for s in k.startwerte(5, 20):
        rng = k.rng(s)
        n = k.anzahl(600, 1500)
        df = _daten(rng, n)
        st = _strat()
        r = _sim(df, st, start_value=10000.0, rebalance=sl.rebalance_plan(span=3))
        dd = np.asarray(r["drawdowns"])
        echt = ~np.asarray(r["filled"], dtype=bool)
        k.vergleiche("kennzahl", r["statistics"]["max_drawdown"], float(np.max(dd[echt])), fall=f"max_dd {s}",
                     kappa=1)
        d = pd.to_datetime(pd.Series(r["dates"])).dt.date.to_numpy()
        T = (d[-1] - d[0]).days / 365.25
        k.vergleiche("kennzahl", r["cagr"], (float(r["worth"][-1]) / 10000.0) ** (1 / T) - 1, fall=f"cagr {s}",
                     kappa=n)
        k.vergleiche("kennzahl", r["statistics"]["ulcer_index"], float(np.sqrt(np.mean(dd[echt] ** 2))),
                     fall=f"ulcer {s}", kappa=n)


@eigenschaft(
    "E-20", gesetz="Mit liquidate = TRUE hält am letzten Tag keine Anlage mehr Bestand (report.worth = 0).",
    quelle="Hilfe simulation(liquidate)",
    felder={"bestand": gleich()}, bausteine=["engine_core_impl.h:Engine::day_liquidate"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(500, 1000)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        for name, st, kw in auf:
            r = _sim(df, st, liquidate=True, **kw)
            k.vergleiche("bestand", np.array([float(np.asarray(v["worth"])[-1]) for v in r["report"].values()]),
                         np.zeros(len(r["report"])), fall=f"{name}, {s}")


@eigenschaft(
    "E-21", gesetz="Ohne Bruchteile (fractions = FALSE) hält jede Anlage nur ganze Stücke (offene Lots).",
    quelle="Hilfe simulation(fractions)",
    felder={"stuecke": gleich()}, bausteine=["engine_core_impl.h:Engine::calculate_sell_count",
                                             "engine_core_impl.h:Engine::pay_one"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(600, 1200)
        df = _daten(rng, n, drift=(8e-4, 4e-4, 2e-4))
        st = _strat_steuer()
        r = _sim(df, st, fractions=False, dca=sl.dca_plan(250, 1), rebalance=sl.rebalance_plan(span=3),
                 tax=sl.tax_profile(base_rate=2.5, sparer_pauschbetrag=0), costs=sl.sim_costs(order_fee=1))
        for an, ol in r["open_lots"].items():
            u = np.asarray(ol["lots"]["units"], dtype=float)
            k.vergleiche("stuecke", u, np.floor(u), fall=f"{an}, Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# Zielerreichung
# ---------------------------------------------------------------------------------------------------------------------

def _ziel_lauf(rng, n, steuer):
    df = _daten(rng, n, drift=(1e-3, 3e-4, 1e-4), vol=(0.015, 0.008, 0.004))
    ev = np.zeros(n, dtype=bool)
    tage = np.sort(rng.choice(np.arange(30, n - 1), 5, replace=False))
    ev[tage] = True
    df["ev"] = ev
    st = _strat(spreads=(0, 0, 0), pe=(30, 0, 0)) if steuer else _strat(spreads=(0, 0, 0))
    kw = dict(rebalance=sl.rebalance_plan(event_col="ev", event_mode="replace", skip=True))
    if steuer:
        kw["tax"] = sl.tax_profile(sparer_pauschbetrag=0)
    r = _sim(df, st, **kw)
    d = pd.to_datetime(pd.Series(r["dates"])).dt.date.to_numpy()
    zeilen = [int(np.flatnonzero(d == df["date"][t])[0]) for t in tage]
    ist = np.array([[float(np.asarray(r["report"][a]["share"])[z]) for a in ANL] for z in zeilen])
    return ist, np.tile([0.5, 0.3, 0.2], (len(zeilen), 1))


@eigenschaft(
    "E-22", gesetz="Nach einem Rebalancing ohne Steuer und Kosten stimmen die Ist-Gewichte am Rebalancing-Tag mit "
                   "den Zielgewichten überein.",
    quelle="Strategie 5.2 (Zielerreichung)",
    felder={"gewicht": toleranz(c=16, bezug="eins")}, bausteine=["engine_core_impl.h:Engine::day_rebalance"])
def _(k):
    for s in k.startwerte(5, 20):
        ist, ziel = _ziel_lauf(k.rng(s), k.anzahl(500, 1000), False)
        k.vergleiche("gewicht", ist, ziel, fall=f"Startwert {s}", kappa=1)


@eigenschaft(
    "E-23", gesetz="Nach einem Rebalancing mit Steuer (Gewinne, Teilfreistellung) stimmen die Ist-Gewichte am "
                   "Rebalancing-Tag mit den Zielgewichten überein.",
    quelle="Strategie 5.2 (Zielerreichung, Abnahme für S-3)",
    gilt="heute",
    felder={"gewicht": toleranz(c=16, bezug="eins")},
    bausteine=["engine_core_impl.h:Engine::day_rebalance", "engine_core_impl.h:Engine::reb_fixpoint",
               "engine_core_impl.h:Engine::bt_add"])
def _(k):
    for s in k.startwerte(5, 20):
        ist, ziel = _ziel_lauf(k.rng(s), k.anzahl(500, 1000), True)
        k.vergleiche("gewicht", ist, ziel, fall=f"Startwert {s}", kappa=1)


# ---------------------------------------------------------------------------------------------------------------------
# Tabellenform, Signale, Störung, Wiederholung
# ---------------------------------------------------------------------------------------------------------------------

def _kalender(df, namen=("A", "B")):
    """Kalendertabelle aus Handelstagsdaten über series_align (mit Attribut filled)."""
    src = {a: pd.DataFrame({"date": df["date"], "value": df[a]}) for a in namen}
    r, _ = ruf(sl.series_align, **src)
    return r


@eigenschaft(
    "E-24", gesetz="Handelstagsdaten und dieselben Daten als Kalendertabelle aus series_align() (mit filled) geben "
                   "dasselbe Ergebnis an den echten Handelstagen und dieselben Kennzahlen.",
    quelle="Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform)",
    felder={"ergebnis": toleranz(c=8, bezug="feld")},
    bausteine=["prepare_core_impl.h:dates_flags", "prepare_core_impl.h:sched_of", "evaluate_core_impl.h:evaluate"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(500, 1000)
        df = _daten(rng, n, ("A", "B"))
        kal = _kalender(df)
        st = _strat(namen=("A", "B"), shares=(0.6, 0.4))
        for kw in (dict(rebalance=sl.rebalance_plan(span=3)), dict(dca=sl.dca_plan(150, 1))):
            a = _sim(df, st, **kw)
            b = _sim(kal, st, **kw)
            da = pd.Series(np.asarray(a["worth"]), index=pd.to_datetime(pd.Series(a["dates"])).dt.date)
            db = pd.Series(np.asarray(b["worth"]), index=pd.to_datetime(pd.Series(b["dates"])).dt.date)
            tage = list(df["date"])
            k.vergleiche("ergebnis", da.reindex(tage).to_numpy(), db.reindex(tage).to_numpy(),
                         fall=f"worth, {sorted(kw)}, Startwert {s}", kappa=n)
            for f in ("sd", "sharpe", "max_drawdown"):
                k.vergleiche("ergebnis", a["statistics"][f], b["statistics"][f], fall=f"{f}, {sorted(kw)}, {s}",
                             kappa=n)


@eigenschaft(
    "E-25", gesetz="Eine Kalendertabelle ohne Attribut filled gibt dasselbe Ergebnis wie mit filled (Wochenenden und "
                   "Feiertage werden erkannt).",
    quelle="Bündelplan B1, Abnahme (gleiches Ergebnis für Kalendertabelle mit und ohne filled)",
    felder={"kennzahl": toleranz(c=8, bezug="element")}, bausteine=["prepare_core_impl.h:dates_flags"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(500, 1000)
        kal = _kalender(_daten(rng, n, ("A", "B")))
        ohne = kopie(kal)
        ohne.attrs = {}
        st = _strat(namen=("A", "B"), shares=(0.6, 0.4))
        a = _sim(kal, st)
        b = _sim(ohne, st)
        for f in ("sd", "sharpe", "max_drawdown"):
            k.vergleiche("kennzahl", a["statistics"][f], b["statistics"][f], fall=f"{f}, Startwert {s}", kappa=n)


@eigenschaft(
    "E-26", gesetz="Ein Tag mit Kauf- und Verkaufssignal zugleich ändert den Signalzustand nicht (wirkt wie ein Tag "
                   "ohne Signal).",
    quelle="Hilfe signal_state (beide TRUE ändern den Zustand nicht); Bündelplan B3, Abnahme",
    gilt="heute",
    felder={"ergebnis": gleich()}, bausteine=["engine_core_impl.h:Engine::buy_signal",
                                              "engine_core_impl.h:Engine::sell_signal",
                                              "engine_core_impl.h:Engine::day_trade"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(400, 800)
        df = _daten(rng, n, ("A", "B"))
        z = signale(rng, n, 0.6)
        kauf = z & ~np.r_[False, z[:-1]]
        verk = ~z & np.r_[False, z[:-1]]
        frei = np.flatnonzero(~kauf & ~verk)
        beide = rng.choice(frei[frei > 2], 8, replace=False)
        a_df, b_df = kopie(df), kopie(df)
        a_df["kauf"], a_df["verkauf"] = kauf, verk
        kb, vb = kauf.copy(), verk.copy()
        kb[beide] = True
        vb[beide] = True
        b_df["kauf"], b_df["verkauf"] = kb, vb
        st = sl.create_strategy(A=sl.asset_config(share=0.7, spread=0.2, trading="signal", signal_buy="kauf",
                                                  signal_sell="verkauf"), B=sl.asset_config(share=0.3))
        a = _sim(a_df, st)
        b = _sim(b_df, st)
        k.vergleiche("ergebnis", np.asarray(a["worth"]), np.asarray(b["worth"]), fall=f"Startwert {s}")


@eigenschaft(
    "E-27", gesetz="Störungstest: Kurse relativ um 1e-13 gestört ändern worth, twr_index und die Kennzahlen nur im "
                   "Rahmen der Störung (Schranke c·κ·1e-13, mindestens 1e-12).",
    quelle="Strategie 5.3 (Störungstest)",
    felder={"streuung": toleranz(c=1, bezug="feld")},
    bausteine=["engine_core_impl.h:Engine", "evaluate_core_impl.h:evaluate"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(500, 1000)
        auf, ev = _aufbauten(rng, n)
        df = _mit_spalten(_daten(rng, n), rng, ev)
        df2 = stoere_spalten(df, ANL, rng)
        for name, st, kw in auf:
            if name in ("steuer", "sparplan"):
                continue                     # Freigrenze und Schwelle (thresh) sind Sprungstellen
            a = _sim(df, st, **kw)
            b = _sim(df2, st, **kw)
            kap = kappa_stoerung(kappa=4, c=16) / EPS        # Schranke als c·κ·eps mit c = 1
            for f in ("worth", "twr_index"):
                k.vergleiche("streuung", np.asarray(a[f]), np.asarray(b[f]), fall=f"{f}, {name}, {s}", kappa=kap)
            for f in ("mean", "sd", "max_drawdown"):
                k.vergleiche("streuung", a["statistics"][f], b["statistics"][f], fall=f"{f}, {name}, {s}",
                             kappa=kap)


@eigenschaft(
    "E-28", gesetz="Derselbe Aufruf zweimal gibt bitgleiche Ergebnisse.",
    quelle="Strategie 5.1 (Reliabilität: bei gleicher Lage dasselbe Ergebnis)",
    felder={"ergebnis": gleich()}, bausteine=["engine_core_impl.h:Engine"])
def _(k):
    rng = k.rng(k.startwerte(1, 1)[0])
    n = 400
    auf, ev = _aufbauten(rng, n)
    df = _mit_spalten(_daten(rng, n), rng, ev)
    for name, st, kw in auf:
        a = _sim(df, st, **kw)
        b = _sim(df, st, **kw)
        fa, fb = _tage(a, n * 2), _tage(b, n * 2)
        fa["statistics"], fb["statistics"] = dict(a["statistics"]), dict(b["statistics"])
        k.vergleiche("ergebnis", fa, fb, fall=name)
