"""Eigenschaften der Gruppe Entnahme und Planung: withdrawal_simulation, withdrawal_rule, withdrawal_perfect_rate,
withdrawal_max_rate, withdrawal_horizon, planning_goal, planning_lumpsum_vs_dca, sensitivity_leverage, series_leverage.
Quellen: Hilfe der Funktionen, Strategie 5.2 (Strategie nach Stufe 1), Abnahme des Bündels B5 im Bündelplan.

Rechenweise der Hilfen: Renditematrizen haben Zeilen = Perioden und Spalten = Pfade (Brutto-Renditen, 1.05 = +5 %);
Entnahmen und Beträge sind real in Kaufkraft des Startzeitpunkts. Eine Schranke c · κ · eps gilt je Element; κ ist die
Länge der Rundungskette (Perioden, Pfade, Tage). Gesetze, die bekannt verletzt sind, laufen als ``erwartet`` mit
Verweis auf Bündel und Frage; offene Fragen stehen in der Ablage des Auftrags (fragen.md)."""
from __future__ import annotations

import math

import numpy as np
import pandas as pd

import simlev as sl
from gemeinsam import (EPS, eigenschaft, gleich, kappa_kette, kappa_schranke, kappa_summe, kurse, optimum, ruf,
                       toleranz, _flach)

BUCHSTABE = "W"
GRUPPE = "Entnahme und Planung"


# ---------------------------------------------------------------------------------------------------------------------
# Hilfen der Gruppe
# ---------------------------------------------------------------------------------------------------------------------

def _renditen(rng, perioden, pfade, mu=0.05, vol=0.13, ppy=1):
    """Brutto-Periodenrenditen (Perioden x Pfade), logarithmisch normal; mu und vol sind Jahreswerte."""
    return np.exp(rng.normal(mu / ppy, vol / math.sqrt(ppy), (perioden, pfade)))


def _pfade(R, w=None, I=None, freq="year", base=None):
    """Renditepfade als withdrawal_paths-Objekt (mit Pfadgewichten w und Periodeninflation I, sonst keine)."""
    return sl.WithdrawalPaths([
        ("returns", np.asarray(R, dtype=float)),
        ("inflation", np.ones_like(R, dtype=float) if I is None else np.asarray(I, dtype=float)),
        ("cape", None), ("base_rate", base), ("frequency", freq), ("start_dates", None), ("historical", False),
        ("weights", None if w is None else np.asarray(w, dtype=float)), ("source", "Eigenschaftstest")])


def _konstant(rate=4.0, **kw):
    return sl.withdrawal_rule(type="constant", rate=rate, **kw)


def _sim(x, **kw):
    """withdrawal_simulation still aufrufen."""
    r, _ = ruf(sl.withdrawal_simulation, x, **kw)
    return r


def _kennzahlen(s):
    """Kennzahlen einer Simulation (summary) ohne die Regel selbst."""
    sm = s.summary()
    return {k: sm[k] for k in sm.keys() if k not in ("rule", "probs", "tax_mode", "historical")}


def _ppy(freq):
    return {"year": 1, "quarter": 4, "month": 12}[freq]


# ---------------------------------------------------------------------------------------------------------------------
# W-01 Perfect Withdrawal Rate bei Rendite 0
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-01", gesetz="withdrawal_perfect_rate mit Renditen 0 (Brutto 1) und Zielvermögen 0 ist 100/n Prozent.",
    quelle="Hilfe withdrawal_perfect_rate (Formel); Suarez, Suarez & Walz 2015", gilt="heute",
    felder={"pwr": toleranz(c=16, bezug="element")}, bausteine=["withdrawal_perfect_rate"])
def _(k):
    for s in k.startwerte(4, 16):
        rng = k.rng(s)
        n = int(rng.integers(1, 61))
        p = int(rng.integers(1, 6))
        r = sl.withdrawal_perfect_rate(np.ones((n, p)))
        k.vergleiche("pwr", np.asarray(r, dtype=float), np.full(p, 100.0 / n), fall=f"Startwert {s}, n = {n}",
                     kappa=kappa_kette(n))
        # Vektor als ein Pfad
        r1 = sl.withdrawal_perfect_rate(np.ones(n))
        k.vergleiche("pwr", np.asarray(r1, dtype=float), np.array([100.0 / n]), fall=f"Startwert {s}, Vektor n = {n}",
                     kappa=kappa_kette(n))


# ---------------------------------------------------------------------------------------------------------------------
# W-02 Bilanz je Pfad
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-02", gesetz="Bilanz je Pfad ohne Steuer und Kosten: Endvermögen = Start · Π(1 + r) minus die aufgezinsten "
                   "Entnahmen (Entnahme zu Periodenbeginn: bis zum Pfadende aufgezinst einschließlich der eigenen "
                   "Periode; zum Periodenende: ohne die eigene Periode).",
    quelle="Strategie 5.2 (Bilanz)", gilt="heute", felder={"endvermoegen": toleranz(c=16, bezug="eins")},
    bausteine=["withdrawal_simulation", "withdrawal_core_impl.h:wd_simulate"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 9)):
        rng = k.rng(s)
        freq = ("year", "quarter", "month")[i % 3]
        ppy = _ppy(freq)
        timing = ("start", "end")[(i // 3 + i) % 2]
        n = int(rng.integers(8, 26)) * ppy
        p = 6
        R = _renditen(rng, n, p, mu=0.05, vol=0.12, ppy=ppy)
        sv = 1.0
        rate = float(rng.uniform(1.5, 2.5))
        sim = _sim(R, rule=_konstant(rate), start_value=sv, frequency=freq, timing=timing)
        erfolg = sim["paths"]["success"].to_numpy(dtype=bool)
        fall = f"Startwert {s}, {freq}, Entnahme zu {timing}"
        if not k.pruefe(erfolg.sum() >= 3, "endvermoegen", "zu wenige erfolgreiche Pfade für die Bilanz", fall):
            continue
        ent = np.asarray(sim["spending"], dtype=float) / ppy        # Entnahme je Periode (Jahresbetrag / Perioden)
        links, rechts = [], []
        for j in np.flatnonzero(erfolg):
            r = R[:, j]
            ent_j = np.repeat(ent[:, j], ppy)
            if timing == "start":
                auf = [np.prod(r[t:]) for t in range(n)]
            else:
                auf = [np.prod(r[t + 1:]) for t in range(n)]
            rechts.append(sv * np.prod(r) - math.fsum(ent_j[t] * auf[t] for t in range(n)))
            links.append(float(sim["paths"]["terminal_nominal"].iloc[j]))
        k.vergleiche("endvermoegen", np.array(links), np.array(rechts), fall=fall, kappa=kappa_kette(n))


# ---------------------------------------------------------------------------------------------------------------------
# W-03 Erfolgsquote nicht steigend in der Rate
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-03", gesetz="Eine höhere konstante Entnahmerate ergibt keine höhere Erfolgsquote.",
    quelle="Hilfe withdrawal_max_rate (Bisektion über die Rate)", gilt="heute",
    felder={"erfolgsquote": gleich()}, bausteine=["withdrawal_simulation", "withdrawal_rule"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 10)):
        rng = k.rng(s)
        freq = ("year", "year", "month")[i % 3]
        ppy = _ppy(freq)
        n = int(rng.integers(15, 31)) * ppy
        R = _renditen(rng, n, 120, mu=float(rng.uniform(0.03, 0.06)), vol=0.15, ppy=ppy)
        infl = float(rng.choice([0.0, 2.0]))
        raten = np.linspace(2.0, 9.0, 15)
        q = []
        for rt in raten:
            sim = _sim(R, rule=_konstant(float(rt)), inflation=infl, frequency=freq, keep_paths=False)
            q.append(float(np.mean(sim["paths"]["success"].to_numpy(dtype=float))))
        q = np.array(q)
        fall = f"Startwert {s}, {freq}, Inflation {infl:g}"
        k.pruefe(q.max() - q.min() > 0.2, "erfolgsquote", "Erfolgsquote ändert sich über die Raten kaum (Gesetz "
                                                         "würde nicht greifen)", fall)
        k.pruefe(bool(np.all(np.diff(q) <= 0)), "erfolgsquote", f"Erfolgsquote steigt mit der Rate: {q.round(3)}", fall)


# ---------------------------------------------------------------------------------------------------------------------
# W-04 Einmalanlage gegen gestreckten Einstieg bei konstantem Kurs
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-04", gesetz="planning_lumpsum_vs_dca bei konstantem Kurs ohne Kosten: kein Unterschied zwischen Einmalanlage "
                   "und gestrecktem Einstieg.",
    quelle="Strategie 5.2 (Grenzfall); Hilfe planning_lumpsum_vs_dca", gilt="heute",
    felder={"advantage": toleranz(c=16, bezug="eins"), "endwert": toleranz(c=16, bezug="element")},
    bausteine=["planning_lumpsum_vs_dca"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 8)):
        rng = k.rng(s)
        zwei = i % 2 == 1
        anlagen = ("A", "B") if zwei else ("A",)
        d = kurse(rng, 1300, anlagen, start="2015-01-01", kalender="kalender", drift=0.0, vol=0.0,
                  niveau=[float(rng.uniform(50, 200)) for _ in anlagen])
        if zwei:
            st = sl.create_strategy(A=sl.asset_config(share=0.6), B=sl.asset_config(share=0.4))
        else:
            st = sl.create_strategy(A=sl.asset_config(share=1.0))
        monate = int(rng.integers(2, 13))
        betrag = float(rng.uniform(1000, 50000))
        r, _ = ruf(sl.planning_lumpsum_vs_dca, d, st, amount=betrag, months=monate, horizon=1, step=4, cores=1)
        fall = f"Startwert {s}, {len(anlagen)} Anlage(n), {monate} Monate"
        k.pruefe(len(r) >= 5, "advantage", "zu wenige Starttermine", fall)
        adv = r["advantage"].to_numpy(dtype=float)
        k.vergleiche("advantage", adv, np.zeros_like(adv), fall=fall, kappa=kappa_kette(monate))
        k.vergleiche("endwert", r["lump_sum"].to_numpy(dtype=float), r["dca"].to_numpy(dtype=float), fall=fall,
                     kappa=kappa_kette(monate))
        # Gegenprobe: bei schwankendem Kurs gibt es einen Unterschied (die Prüfung ist nicht leer)
        d2 = kurse(rng, 1300, anlagen, start="2015-01-01", kalender="kalender", drift=3e-4, vol=0.01)
        r2, _ = ruf(sl.planning_lumpsum_vs_dca, d2, st, amount=betrag, months=monate, horizon=1, step=4, cores=1)
        k.pruefe(float(np.max(np.abs(r2["advantage"].to_numpy(dtype=float)))) > 1e-4, "advantage",
                 "bei schwankendem Kurs kein Unterschied zwischen Einmalanlage und DCA", fall)


# ---------------------------------------------------------------------------------------------------------------------
# W-05 gleiche Pfadgewichte
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-05", gesetz="Pfadgewichte alle gleich wirken wie keine Gewichte (Kennzahlen der Zusammenfassung).",
    quelle="Hilfe withdrawal_simulation (gewichtete Kennzahlen); Strategie 5.2 (Grenzfall)", gilt="heute",
    felder={"kennzahlen": toleranz(c=16, bezug="element")}, bausteine=["withdrawal_simulation"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        p = int(rng.integers(40, 120))
        n = int(rng.integers(15, 31))
        R = _renditen(rng, n, p, mu=0.04, vol=0.16)
        # Rate so, dass etwa 70 % der Pfade gelingen (Gewichte wirken dann auf die Erfolgsquote)
        rl = _konstant(float(np.quantile(np.asarray(sl.withdrawal_perfect_rate(R), dtype=float), 0.3)))
        ohne = _kennzahlen(_sim(_pfade(R), rule=rl))
        fall = f"Startwert {s}, {p} Pfade"
        k.pruefe(0.05 < ohne["success_rate"] < 0.95, "kennzahlen", "Erfolgsquote nahe 0 oder 1, Gewichte würden "
                                                                 "kaum wirken", fall)
        for c in (0.37, 3.0, 1.0 / 3.0):
            mit = _kennzahlen(_sim(_pfade(R, w=np.full(p, c)), rule=rl))
            k.vergleiche("kennzahlen", ohne, mit, fall=fall + f", Gewicht {c:g}", kappa=kappa_kette(p))
        # Gegenprobe: ungleiche Gewichte ändern die Erfolgsquote
        w = rng.uniform(0.1, 3.0, p)
        ung = _kennzahlen(_sim(_pfade(R, w=w), rule=rl))
        k.pruefe(ung["success_rate"] != ohne["success_rate"], "kennzahlen", "ungleiche Gewichte ändern nichts", fall)


# ---------------------------------------------------------------------------------------------------------------------
# W-06 Vertauschung der Pfade
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-06", gesetz="Vertauschung der Pfade ändert die Kennzahlen nicht (und die Pfadergebnisse wandern mit).",
    quelle="Strategie 5.2 (Vertauschung)", gilt="heute",
    felder={"kennzahlen": toleranz(c=16, bezug="element"), "pfade": toleranz(c=16, bezug="element")},
    bausteine=["withdrawal_simulation"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        p = int(rng.integers(30, 100))
        n = int(rng.integers(15, 31))
        R = _renditen(rng, n, p, mu=0.04, vol=0.16)
        w = rng.uniform(0.2, 3.0, p)
        perm = rng.permutation(p)
        rl = _konstant(float(np.quantile(np.asarray(sl.withdrawal_perfect_rate(R), dtype=float), 0.3)))
        a = _sim(_pfade(R, w=w), rule=rl)
        b = _sim(_pfade(R[:, perm], w=w[perm]), rule=rl)
        fall = f"Startwert {s}, {p} Pfade"
        k.pruefe(not np.array_equal(perm, np.arange(p)), "kennzahlen", "Vertauschung ist die Identität", fall)
        k.vergleiche("kennzahlen", _kennzahlen(a), _kennzahlen(b), fall=fall, kappa=kappa_kette(p))
        pa = a["paths"].iloc[perm].reset_index(drop=True)
        k.vergleiche("pfade", pa, b["paths"], fall=fall, kappa=kappa_kette(n))
        k.vergleiche("pfade", np.asarray(a["wealth"])[:, perm], np.asarray(b["wealth"]), fall=fall + " (Vermögen)",
                     kappa=kappa_kette(n))


# ---------------------------------------------------------------------------------------------------------------------
# W-07 Skalierung mit 2^k
# ---------------------------------------------------------------------------------------------------------------------

_GELD = ("terminal_real", "terminal_nominal", "first_withdrawal", "mean_spending", "min_spending", "total_spending",
         "ce_spending", "taxes")
_QUOTE = ("success", "depletion_year", "spending_drawdown", "pwr")


@eigenschaft(
    "W-07", gesetz="Startvermögen, Entnahmen und Zielvermögen mal 2^k (ohne Steuer) skalieren alle Beträge genau mit "
                   "2^k; Quoten bleiben gleich.",
    quelle="Strategie 5.2 (Skalierung)", gilt="heute",
    felder={"betraege": gleich(), "quoten": gleich()},
    bausteine=["withdrawal_simulation", "withdrawal_core_impl.h:wd_simulate", "withdrawal_core_impl.h:wd_metrics"])
def _(k):
    for i, s in enumerate(k.startwerte(2, 6)):
        rng = k.rng(s)
        p = int(rng.integers(1500, 3000))
        n = 30
        R = _renditen(rng, n, p, mu=0.035, vol=0.17)
        kk = int(rng.choice([-1, 1])) * int(rng.integers(3, 21))
        f = 2.0 ** kk
        sv = 1.0e6
        einkommen = [{"start": 10, "end": 20, "amount": 5000.0}]
        faelle = [
            ("constant mit Einkommen", _konstant(4.5), _konstant(4.5), einkommen, 1.0),
            ("abw mit Zielvermögen", sl.withdrawal_rule(type="abw", exp_return=3, fv=2.0e5),
             sl.withdrawal_rule(type="abw", exp_return=3, fv=2.0e5 * f), None, 1.0),
            ("guyton_klinger", sl.withdrawal_rule(type="guyton_klinger", rate=6.0),
             sl.withdrawal_rule(type="guyton_klinger", rate=6.0), None, 1.0),
            ("percent mit Grenzen", sl.withdrawal_rule(type="percent", rate=4, min_real=3.0e4, max_real=8.0e4),
             sl.withdrawal_rule(type="percent", rate=4, min_real=3.0e4 * f, max_real=8.0e4 * f), None, 1.0),
        ]
        for name, ra, rb, inc, _ in faelle:
            inc_b = None if inc is None else [{"start": e["start"], "end": e["end"], "amount": e["amount"] * f}
                                                for e in inc]
            a = _sim(R, rule=ra, start_value=sv, income=inc, inflation=2)
            b = _sim(R, rule=rb, start_value=sv * f, income=inc_b, inflation=2)
            fall = f"Startwert {s}, {name}, k = {kk}"
            k.pruefe(int((~a["paths"]["success"].to_numpy(dtype=bool)).sum()) > 10 or name != "guyton_klinger",
                     "betraege", "keine gescheiterten Pfade (Sicherheitsäquivalent wäre nicht geprüft)", fall)
            ga = {c: a["paths"][c].to_numpy(dtype=float) * f for c in _GELD}
            gb = {c: b["paths"][c].to_numpy(dtype=float) for c in _GELD}
            for m in ("spending", "planned"):
                ga[m] = np.asarray(a[m], dtype=float) * f
                gb[m] = np.asarray(b[m], dtype=float)
            ga["wealth"] = np.asarray(a["wealth"], dtype=float) * f
            gb["wealth"] = np.asarray(b["wealth"], dtype=float)
            k.vergleiche("betraege", ga, gb, fall=fall)
            k.vergleiche("quoten", {c: a["paths"][c].to_numpy(dtype=float) for c in _QUOTE},
                         {c: b["paths"][c].to_numpy(dtype=float) for c in _QUOTE}, fall=fall)


# ---------------------------------------------------------------------------------------------------------------------
# W-08 withdrawal_horizon: gleicher Startwert, gleiche Laufzeiten
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-08", gesetz="withdrawal_horizon: derselbe Startwert gibt dieselben Laufzeiten (bei jedem Aufruf und "
                   "unabhängig vom Zufallszustand von SimLev).",
    quelle="Hilfe withdrawal_horizon", gilt="heute", felder={"laufzeiten": gleich()},
    bausteine=["withdrawal_horizon", "withdrawal_simulation"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        p = int(rng.integers(50, 150))
        R = _renditen(rng, 40, p, mu=0.05, vol=0.15)
        sd = int(s % 1000003)
        hs = {
            "fixed": lambda: sl.withdrawal_horizon(type="fixed", years=20, seed=sd),
            "uniform": lambda: sl.withdrawal_horizon(type="uniform", min=10, max=35, seed=sd),
            "discrete": lambda: sl.withdrawal_horizon(type="discrete", years=[25, 30, 35], prob=[0.3, 0.4, 0.3],
                                                      seed=sd),
            "normal": lambda: sl.withdrawal_horizon(type="normal", mean=25, sd=6, min=10, max=40, seed=sd),
            "triangular": lambda: sl.withdrawal_horizon(type="triangular", min=10, mode=25, max=40, seed=sd),
            "sample": lambda: sl.withdrawal_horizon(type="sample", years=[10, 20, 30, 40], seed=sd),
        }
        for name, neu in hs.items():
            h = neu()
            a = _sim(R, horizon=h)["paths"]["horizon"].to_numpy(dtype=float)
            sl.simlev_seed(int(rng.integers(1, 10 ** 9)))          # anderer Zufallszustand von SimLev
            b = _sim(R, horizon=h)["paths"]["horizon"].to_numpy(dtype=float)
            c = _sim(R, horizon=neu())["paths"]["horizon"].to_numpy(dtype=float)
            fall = f"Startwert {s}, {name}, seed {sd}"
            k.vergleiche("laufzeiten", a, b, fall=fall + " (erneuter Aufruf)")
            k.vergleiche("laufzeiten", a, c, fall=fall + " (neu erzeugtes Objekt)")
        k.pruefe(len(set(_sim(R, horizon=hs["uniform"]())["paths"]["horizon"].to_numpy())) > 5, "laufzeiten",
                 "Laufzeiten ohne Streuung (Gesetz würde nicht greifen)", f"Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# W-09 Basiszins vom Jahresanfang
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-09", gesetz="Basiszins der Entnahme: ändert sich der Basiszins nur nach der ersten Periode des Jahres, bleibt "
                   "die Steuer gleich (maßgeblich ist der Wert der ersten Periode des Jahres).",
    quelle="Bündelplan B5, Abnahme (S-6, § 18 Abs. 4 InvStG)", gilt="heute",
    felder={"steuer": gleich()}, bausteine=["withdrawal_simulation", "withdrawal_core_impl.h:wd_simulate"])
def _(k):
    for i, s in enumerate(k.startwerte(2, 8)):
        rng = k.rng(s)
        freq = ("month", "quarter")[i % 2]
        ppy = _ppy(freq)
        jahre = 10
        p = 8
        R = _renditen(rng, jahre * ppy, p, mu=0.07, vol=0.15, ppy=ppy)
        jahr = rng.uniform(1.0, 3.0, (jahre, p))
        B = np.repeat(jahr, ppy, axis=0)                       # in jedem Jahr derselbe Basiszins
        B2 = B.copy()
        for y in range(jahre):                                  # ab der zweiten Periode des Jahres anders
            B2[y * ppy + 1:(y + 1) * ppy, :] = rng.uniform(0.2, 4.0, (ppy - 1, p))
        B3 = np.repeat(rng.uniform(1.0, 3.0, (jahre, p)), ppy, axis=0)   # das ganze Jahr anders (Gegenprobe)
        tp = sl.tax_profile()
        kw = dict(rule=_konstant(3.0), frequency=freq, tax=tp)
        a = _sim(R, base_rate=B, **kw)
        b = _sim(R, base_rate=B2, **kw)
        c = _sim(R, base_rate=B3, **kw)
        fall = f"Startwert {s}, {freq}"
        ta = a["paths"]["taxes"].to_numpy(dtype=float)
        k.pruefe(int((ta > 0).sum()) >= 6, "steuer", "kaum Steuer (Gesetz würde nicht greifen)", fall)
        k.pruefe(not np.array_equal(ta, c["paths"]["taxes"].to_numpy(dtype=float)), "steuer",
                 "Basiszins des ganzen Jahres ändert die Steuer nicht (Gesetz würde nicht greifen)", fall)
        k.vergleiche("steuer", ta, b["paths"]["taxes"].to_numpy(dtype=float), fall=fall)


# ---------------------------------------------------------------------------------------------------------------------
# W-10 Sicherheitsäquivalent gescheiterter Pfade
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-10", gesetz="Gescheiterte Pfade geben ce_spending NA.",
    quelle="Bündelplan B5, Abnahme (E-CE)", gilt="heute",
    felder={"ce_spending": gleich()}, bausteine=["withdrawal_simulation", "withdrawal_core_impl.h:wd_metrics"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 8)):
        rng = k.rng(s)
        p = int(rng.integers(60, 150))
        R = _renditen(rng, 30, p, mu=0.03, vol=0.16)
        for name, kw in (("ohne Horizont", {}), ("mit Horizont", {"horizon": sl.withdrawal_horizon(
                type="uniform", min=15, max=30, seed=int(s % 99991))})):
            sim = _sim(R, rule=_konstant(float(rng.uniform(5.0, 7.0))), **kw)
            fehl = ~sim["paths"]["success"].to_numpy(dtype=bool)
            fall = f"Startwert {s}, {name}"
            if not k.pruefe(fehl.sum() >= 5, "ce_spending", "zu wenige gescheiterte Pfade", fall):
                continue
            ce = sim["paths"]["ce_spending"].to_numpy(dtype=float)[fehl]
            k.vergleiche("ce_spending", ce, np.full(ce.shape, np.nan), fall=fall)


# ---------------------------------------------------------------------------------------------------------------------
# W-11 Inflation nicht angegeben gleich 0
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-11", gesetz="Ohne Inflationsangabe sind die Zahlen dieselben wie mit Inflation 0 (und wie mit None).",
    quelle="Bündelplan B5, Abnahme (E-INFL ändert keine Zahl)", gilt="heute",
    felder={"ergebnis": gleich()}, bausteine=["withdrawal_simulation"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 9)):
        rng = k.rng(s)
        freq = ("year", "quarter", "month")[i % 3]
        ppy = _ppy(freq)
        p = 25
        R = _renditen(rng, 20 * ppy, p, mu=0.05, vol=0.15, ppy=ppy)
        for name, kw in (("ohne Steuer", {}), ("mit Steuer", {"tax": sl.tax_profile()}),
                         ("mit Einkommen", {"income": [{"start": 5, "end": 12, "amount": 8000.0}]})):
            rl = _konstant(float(rng.uniform(3.0, 5.0)))
            ohne = _sim(R, rule=rl, frequency=freq, **kw)
            fall = f"Startwert {s}, {freq}, {name}"
            for wert in (0, None, 0.0):
                mit = _sim(R, rule=rl, frequency=freq, inflation=wert, **kw)
                for feld in ("paths", "spending", "planned", "wealth"):
                    k.vergleiche("ergebnis", ohne[feld], mit[feld], fall=fall + f", inflation = {wert!r}, {feld}")
            k.pruefe(float(np.nansum(ohne["paths"]["terminal_real"].to_numpy(dtype=float))) > 0, "ergebnis",
                     "kein Endvermögen (Gesetz würde nicht greifen)", fall)


# ---------------------------------------------------------------------------------------------------------------------
# W-12 Regel hebeler im letzten Planjahr
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-12", gesetz="Regel \"hebeler\": die Entnahme im letzten Planjahr übersteigt das Vermögen zu Beginn des "
                   "Jahres nicht (sie verzehrt das Depot planmäßig).",
    quelle="Bündelplan B5, Abnahme (letztes Planjahr der Regel hebeler)", gilt="heute",
    felder={"entnahme": gleich()}, bausteine=["withdrawal_rule", "withdrawal_core_impl.h:rule_amount"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 8)):
        rng = k.rng(s)
        p = int(rng.integers(80, 200))
        R = _renditen(rng, 30, p, mu=0.04, vol=0.15)
        infl = float(rng.choice([0.0, 2.0]))
        rl = sl.withdrawal_rule(type="hebeler", exp_return=float(rng.uniform(2.0, 4.0)),
                                smoothing=float(rng.choice([50.0, 75.0])))
        sim = _sim(R, rule=rl, inflation=infl)
        plan = np.asarray(sim["planned"], dtype=float)[-1]
        verm = np.asarray(sim["wealth"], dtype=float)[-2]            # Vermögen zu Beginn des letzten Planjahres
        lebt = verm > 0
        fall = f"Startwert {s}, Inflation {infl:g}"
        if not k.pruefe(int(lebt.sum()) >= 10, "entnahme", "zu wenige Pfade mit Vermögen im letzten Planjahr", fall):
            continue
        gr = verm[lebt] * (1.0 + kappa_schranke(kappa_kette(2)))     # zwei Rundungen (Inflationsbereinigung)
        zu_viel = plan[lebt] > gr
        k.pruefe(not zu_viel.any(), "entnahme",
                 f"{int(zu_viel.sum())} von {int(lebt.sum())} Pfaden entnehmen im letzten Planjahr mehr als das "
                 f"Vermögen (größter Überhang {float(np.max(plan[lebt] / verm[lebt])):.3g}-fach)", fall)


# ---------------------------------------------------------------------------------------------------------------------
# W-13 planning_goal: Wahrscheinlichkeiten und Ziel 0
# ---------------------------------------------------------------------------------------------------------------------

def _kandidaten(rng, n_szen=200, n_kand=3):
    a = np.linspace(0.2, 1.0, n_kand)
    return np.exp(rng.normal(0.01 + 0.04 * a, 0.02 + 0.16 * a, (n_szen, n_kand)))


@eigenschaft(
    "W-13", gesetz="planning_goal: Wahrscheinlichkeiten in [0, 1]; Ziel 0 ohne Auszahlungen erreicht jeder Pfad "
                   "(Erfolgsquote 1, Standardfehler 0).",
    quelle="Hilfe planning_goal; Das et al. 2020", gilt="heute", felder={"wahrscheinlichkeit": gleich()},
    bausteine=["planning_goal", "research_core_impl.h:goal_dp"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 8)):
        rng = k.rng(s)
        R = _kandidaten(rng)
        T = int(rng.integers(4, 11))
        start = float(rng.uniform(50, 500))
        einz = [0.0, float(rng.uniform(1, 50)), rng.uniform(0, 80, T)][i % 3]
        for ziel in (0.0, float(start * rng.uniform(1.0, 2.0))):
            p, _ = ruf(sl.planning_goal, R, start, ziel, T, contributions=einz, n_grid=41, n_sim=300,
                       seed=int(s % 100003))
            fall = f"Startwert {s}, Ziel {ziel:.4g}, Einzahlung {'Vektor' if np.ndim(einz) else f'{einz:.4g}'}"
            werte = [float(p["probability"]), float(p["probability_dp"])] + [float(v) for v in p["static"]]
            for v in p["value"]:
                werte += [float(np.min(v)), float(np.max(v))]
            k.pruefe(all(0.0 <= v <= 1.0 for v in werte), "wahrscheinlichkeit",
                     f"Wahrscheinlichkeit außerhalb [0, 1]: {min(werte)!r} bis {max(werte)!r}", fall)
            k.pruefe(float(p["probability_se"]) >= 0.0, "wahrscheinlichkeit", "Standardfehler negativ", fall)
            if ziel == 0.0:
                k.vergleiche("wahrscheinlichkeit", float(p["probability"]), 1.0, fall=fall)
                k.vergleiche("wahrscheinlichkeit", float(p["probability_se"]), 0.0, fall=fall)
                k.pruefe(bool(np.all(np.asarray(p["simulation"]["success"], dtype=bool))), "wahrscheinlichkeit",
                         "nicht jeder Pfad erreicht das Ziel 0", fall)
                k.pruefe(float(p["probability_dp"]) >= 1.0 - 1e-9 and all(float(v) >= 1.0 - 1e-9 for v in p["static"]),
                         "wahrscheinlichkeit", "Wert der dynamischen Programmierung bei Ziel 0 nicht 1", fall)


# ---------------------------------------------------------------------------------------------------------------------
# W-14 planning_goal: Obergrenze des Rasters
# ---------------------------------------------------------------------------------------------------------------------

def _bester_verlauf(R, start, zahlungen):
    """Kleinstes Vermögen nach einer Zahlung unter der besten Rendite (Ruin sicher, wenn es <= 0 wird)."""
    w, rmax = start, float(np.max(R))
    for c in zahlungen:
        w = w + c
        if w <= 0:
            return w
        w *= rmax
    return w


@eigenschaft(
    "W-14", gesetz="planning_goal: liegt die Obergrenze des Vermögensrasters über Start plus allen Einzahlungen, "
                   "ändert eine höhere Grenze die Erfolgswahrscheinlichkeit nicht (die Grenze ergibt sich aus den "
                   "Zahlungen, nicht aus dem Ziel allein). Geprüft mit Plänen, deren Ausgang feststeht: Ruin sicher "
                   "bzw. Ziel sicher erreicht, bei Zielen mit niedriger und mit hoher Rasterobergrenze. Toleranz 1e-6: "
                   "die Wertfunktion ist auf dem Raster genähert (probit-lineare Interpolation); in sicher ruinierten "
                   "Plänen liegen DP-Wert und static je nach Raster zwischen 1e-12 und 4e-8.",
    quelle="Bündelplan B5, Abnahme (Obergrenze des Rasters aus den Zahlungen)", gilt="heute",
    felder={"wahrscheinlichkeit": toleranz(1e-6, bezug="eins")},
    bausteine=["planning_goal", "research_core_impl.h:goal_dp"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 8)):
        rng = k.rng(s)
        R = np.clip(_kandidaten(rng, 150, 3), 0.9, 1.15)
        start = float(rng.uniform(50, 300))
        n1, n2 = int(rng.integers(3, 6)), int(rng.integers(4, 8))
        T = n1 + n2
        sicher_ruin = i % 2 == 0
        if sicher_ruin:
            einz = float(rng.uniform(1000, 4000))
            aus = einz
            zahl = np.r_[np.full(n1, einz), np.full(n2, -aus)]
            for _ in range(60):
                if _bester_verlauf(R, start, zahl) <= 0:
                    break
                aus *= 1.4
                zahl = np.r_[np.full(n1, einz), np.full(n2, -aus)]
            art = "Ruin sicher"
        else:
            einz = float(rng.uniform(1000, 4000))
            zahl = np.full(T, einz)
            art = "Ziel sicher"
        summe = start + float(np.sum(zahl[zahl > 0]))
        fall0 = f"Startwert {s}, {art}"
        if sicher_ruin:
            if not k.pruefe(_bester_verlauf(R, start, zahl) <= 0, "wahrscheinlichkeit",
                            "Plan ist nicht sicher ruiniert", fall0):
                continue
            ziele = [0.0, 0.5 * start, start, summe / 5.0, 2.0 * summe / 5.0]
        else:
            w, rmin = start, float(np.min(R))
            for c in zahl:
                w = (w + c) * rmin
            ziele = [0.5 * start, start, 0.5 * w, 0.9 * w]
            summe = start + float(np.sum(zahl))
        ref = None
        erg = []
        for g in ziele:
            p, _ = ruf(sl.planning_goal, R, start, float(g), T, contributions=zahl, n_grid=61, n_sim=200, seed=7)
            erg.append((g, p))
        ref = erg[-1][1]
        # die Bezugsrechnung hat eine Rasterobergrenze über Start plus Einzahlungen (Voraussetzung des Gesetzes)
        k.pruefe(float(ref["grid"][-1]) > summe, "wahrscheinlichkeit",
                 "Bezugsrechnung hat keine ausreichende Rasterobergrenze", fall0)
        for g, p in erg[:-1]:
            fall = f"{fall0}, Ziel {g:.4g}, Obergrenze {float(p['grid'][-1]):.4g} (Start plus Einzahlungen {summe:.4g})"
            k.vergleiche("wahrscheinlichkeit", float(p["probability_dp"]), float(ref["probability_dp"]), fall=fall + ", dp")
            k.vergleiche("wahrscheinlichkeit", float(p["probability"]), float(ref["probability"]), fall=fall + ", Simulation")
            k.vergleiche("wahrscheinlichkeit", np.asarray(p["static"], dtype=float), np.asarray(ref["static"], dtype=float),
                         fall=fall + ", static")


# ---------------------------------------------------------------------------------------------------------------------
# W-15 withdrawal_max_rate gegen Quantil der Perfect Withdrawal Rate
# ---------------------------------------------------------------------------------------------------------------------

def _erwartete_rate(pwr, w, ziel):
    """Größte Rate r mit gewichtetem Anteil der Pfade mit PWR >= r mindestens ``ziel``."""
    o = np.argsort(-pwr, kind="stable")
    cw = np.cumsum(w[o])
    ok = np.flatnonzero(cw >= ziel * w.sum() * (1.0 - 1e-12))
    return float(pwr[o][ok[0]])


@eigenschaft(
    "W-15", gesetz="withdrawal_max_rate für die konstante Regel ohne Steuern und Einkommen gleicht dem Quantil der "
                   "Perfect Withdrawal Rate (größte Rate, bei der der Anteil der Pfade mit PWR >= Rate die "
                   "Zielquote erreicht; historisch mit Zielquote 1: Minimum über alle Kohorten) bis auf die "
                   "Genauigkeit tol der Bisektion.",
    quelle="Hilfe withdrawal_max_rate", gilt="heute",
    felder={"rate": toleranz(0.005, bezug="eins")},
    bausteine=["withdrawal_max_rate", "withdrawal_perfect_rate", "withdrawal_cohorts"])
def _(k):
    tol = 0.005                                              # Voreinstellung tol (Prozentpunkte)
    for i, s in enumerate(k.startwerte(3, 10)):
        rng = k.rng(s)
        p = int(rng.integers(60, 200))
        n = int(rng.integers(20, 36))
        R = _renditen(rng, n, p, mu=0.05, vol=0.14)
        infl = np.full((n, p), 1.0 + float(rng.choice([0.0, 0.02])))
        gew = [None, rng.uniform(0.2, 3.0, p)][i % 2]
        x = _pfade(R, w=gew, I=infl)
        pwr = np.asarray(sl.withdrawal_perfect_rate(x), dtype=float)
        w = np.ones(p) if gew is None else gew
        for ziel in (1.0, 0.95, 0.9):
            soll = _erwartete_rate(pwr, w, ziel)
            fall = f"Startwert {s}, {p} Pfade, Zielquote {ziel:g}, {'gewichtet' if gew is not None else 'ohne Gewichte'}"
            if not k.pruefe(0.5 + tol < soll < 20 - tol, "rate", f"Quantil {soll:.3g} liegt außerhalb des Suchbereichs", fall):
                continue
            r, _ = ruf(sl.withdrawal_max_rate, x, rule=_konstant(), success=ziel)
            # absolute Schranke tol in Prozentpunkten: Differenz gegen 0 mit Bezug max(1, |Differenz|)
            k.vergleiche("rate", np.array([float(r) - soll]), np.array([0.0]), fall=fall + f" (Bisektion {float(r):.4f}, "
                                                                                 f"Quantil {soll:.4f})")
    # Historische Kohorten: Zielquote 1 gibt das Minimum der PWR über alle Kohorten (SWR)
    for s in k.startwerte(2, 4):
        rng = k.rng(s + 1)
        monate = int(rng.integers(40, 60)) * 12
        d = pd.DataFrame({"date": pd.date_range("1970-01-31", periods=monate, freq="ME")})
        d["value"] = 100.0 * np.exp(np.cumsum(rng.normal(0.006, 0.04, monate)))
        c, _ = ruf(sl.withdrawal_cohorts, d, years=int(rng.integers(15, 26)), step="month")
        pwr = np.asarray(sl.withdrawal_perfect_rate(c), dtype=float)
        soll = float(np.min(pwr))
        fall = f"Startwert {s}, {len(pwr)} historische Kohorten"
        if not k.pruefe(0.5 + tol < soll < 20 - tol, "rate", f"SWR {soll:.3g} außerhalb des Suchbereichs", fall):
            continue
        r, _ = ruf(sl.withdrawal_max_rate, c, rule=_konstant(), success=1.0)
        k.vergleiche("rate", np.array([float(r) - soll]), np.array([0.0]), fall=fall + f" (Bisektion {float(r):.4f}, "
                                                                                     f"Minimum {soll:.4f})")


# ---------------------------------------------------------------------------------------------------------------------
# W-16 Entnahme mit der PWR hinterlässt das Zielvermögen
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-16", gesetz="Wer genau die Perfect Withdrawal Rate entnimmt, hinterlässt genau das Zielvermögen (reales "
                   "Endvermögen = legacy · Startvermögen; bei legacy 0 wird das Depot genau aufgebraucht).",
    quelle="Hilfe withdrawal_perfect_rate (Definition: PWR braucht das Depot genau auf bzw. hinterlässt das "
           "Zielvermögen)", gilt="heute", felder={"endvermoegen": toleranz(c=16, bezug="eins")},
    bausteine=["withdrawal_perfect_rate", "withdrawal_simulation"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 10)):
        rng = k.rng(s)
        n = int(rng.integers(8, 36))
        p = 5
        R = _renditen(rng, n, p, mu=0.05, vol=0.14)
        I = 1.0 + rng.uniform(0.0, 0.03, (n, p))
        real = R / I
        endreal = np.prod(real, axis=0)
        legacy = [0.0, 0.5 * float(endreal.min())][i % 2]
        x = _pfade(R, I=I)
        pwr = np.asarray(sl.withdrawal_perfect_rate(x, legacy=legacy), dtype=float)
        sv = 1.0
        for j in range(p):
            xj = _pfade(R[:, [j]], I=I[:, [j]])
            sim = _sim(xj, rule=_konstant(float(pwr[j])), start_value=sv)
            fall = f"Startwert {s}, Pfad {j}, legacy {legacy:.3g}, {n} Jahre"
            k.vergleiche("endvermoegen", np.array([float(sim["paths"]["terminal_real"].iloc[0])]),
                         np.array([legacy * sv]), fall=fall, kappa=kappa_kette(n))


# ---------------------------------------------------------------------------------------------------------------------
# W-17 Hebel 1
# ---------------------------------------------------------------------------------------------------------------------

def _index(rng, n):
    d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
    d["idx"] = 100.0 * np.exp(np.cumsum(rng.normal(3e-4, 0.01, n)))
    return d


@eigenschaft(
    "W-17", gesetz="sensitivity_leverage mit Hebel 1 ohne Zins und Kosten gibt die Kennzahlen des Index als "
                   "Buy-and-Hold (und series_leverage mit Hebel 1 den auf den Startwert normierten Index).",
    quelle="Hilfe sensitivity_leverage, series_leverage", gilt="heute",
    felder={"kennzahlen": toleranz(c=16, bezug="element"), "reihe": toleranz(c=16, bezug="element")},
    bausteine=["sensitivity_leverage", "series_leverage"])
def _(k):
    st = sl.create_strategy(LEV=sl.asset_config(asset_class="etf", trading="bnh", partial_exemption=30))
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        n = int(rng.integers(600, 1500))
        d = _index(rng, n)
        idx = d["idx"].to_numpy(dtype=float)
        fall = f"Startwert {s}, {n} Tage"
        L, _ = ruf(sl.series_leverage, d, "idx", leverage=1)
        k.vergleiche("reihe", np.asarray(L, dtype=float), 100.0 * idx / idx[0], fall=fall, kappa=kappa_kette(n))
        sens, _ = ruf(sl.sensitivity_leverage, d, "idx", leverages=[1.0], cores=1)
        res = sl.simulation(pd.DataFrame({"date": d["date"], "LEV": idx}), st)
        m = sl.bootstrap_study_metrics(res)
        soll = {kk: float(v) for kk, v in dict(m).items()}
        ist = {kk: float(sens[kk].iloc[0]) for kk in soll if kk in sens.columns}
        k.pruefe(len(ist) >= 10, "kennzahlen", "zu wenige Kennzahlen im Ergebnis von sensitivity_leverage", fall)
        # κ: Kette über alle Tage, bei Mittelwerten zusätzlich die Kondition der Summe der Renditen
        kap = kappa_kette(n) * max(1.0, kappa_summe(np.diff(idx) / idx[:-1]))
        k.vergleiche("kennzahlen", {kk: soll[kk] for kk in ist}, ist, fall=fall, kappa=kap)


# ---------------------------------------------------------------------------------------------------------------------
# W-18 Knock-out eines Hebels
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "W-18", gesetz="Knock-out eines Hebels (Tagesrendite des Hebelprodukts <= -100 %, die Reihe bleibt danach bei 0) "
                   "wird mit cagr −1 ausgewiesen.",
    quelle="Bündelplan B5, Abnahme (Sollwert E-SENS)", gilt="heute",
    felder={"cagr": gleich()}, bausteine=["sensitivity_leverage", "slc_idx.cpp:sl_idx_leverage"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = int(rng.integers(500, 900))
        d = _index(rng, n)
        tag = int(rng.integers(100, n - 100))
        r = rng.normal(3e-4, 0.01, n)
        r[tag] = -0.45                                     # Hebel 3 und 4: -135 % bzw. -180 % an einem Tag
        d["idx"] = 100.0 * np.cumprod(1.0 + r)
        hebel = [1.0, 2.0, 3.0, 4.0]
        sens, _ = ruf(sl.sensitivity_leverage, d, "idx", leverages=hebel, cores=1)
        fall = f"Startwert {s}, Knock-out am Tag {tag}"
        for h in (3.0, 4.0):
            reihe = np.asarray(sl.series_leverage(d, "idx", leverage=h), dtype=float)
            if not k.pruefe(float(reihe[-1]) == 0.0 and float(reihe[tag]) == 0.0, "cagr",
                            f"Hebel {h:g} wurde nicht ausgeknockt", fall):
                continue
            zeile = sens[sens["leverage"] == h]
            if not k.pruefe(len(zeile) == 1, "cagr", f"Hebel {h:g} fehlt im Ergebnis", fall):
                continue
            k.vergleiche("cagr", float(zeile["cagr"].iloc[0]), -1.0, fall=fall + f", Hebel {h:g}")
