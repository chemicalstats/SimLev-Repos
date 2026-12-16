"""Eigenschaften der Gruppe Portfolio: portfolio_optimize, portfolio_frontier, portfolio_risk_contributions,
portfolio_returns, portfolio_rolling, portfolio_cpcv. Quellen: Hilfe der Funktionen, Strategie 5.2/5.3 (Strategie nach
Stufe 1), Lopez de Prado (2018).

Rechenweise der Hilfen: Eine Renditematrix (Zeilen = Wochen) hat 52 Perioden je Jahr; erwartete Rendite mu = 52 · Mittel,
Kovarianz S = 52 · Stichprobenkovarianz (Teiler T - 1). Zielwerte der Optimierer werden mit ``optimum`` verglichen
(Zielfunktionswert statt Gewichte), auf Größenordnung 1 normiert, damit die Schranke c · κ · eps nicht durch den Bezug
max(1, |f|) aufgeweicht wird."""
from __future__ import annotations

import math

import numpy as np
import pandas as pd

import simlev as sl
from gemeinsam import (abschneiden, ab_index, eigenschaft, gleich, kappa_stoerung, kappa_summe,
                       kappa_schaetzer, kurse, optimum, renditen, ruf, skaliere, stoere, toleranz,
                       vertausche_dict, vertausche_spalten)

BUCHSTABE = "P"
GRUPPE = "Portfolio"

PPY = 52                                   # Perioden je Jahr einer Renditematrix (frequency = "week")
QP_VERFAHREN = ("min_variance", "max_sharpe", "mean_variance", "max_diversification")   # lösen ein quadratisches Programm
MIT_MU = ("max_sharpe", "mean_variance")   # Verfahren, deren Ziel die erwartete Rendite enthält
GRENZEN_BEACHTET = ("min_variance", "max_sharpe", "mean_variance", "max_diversification", "min_cvar", "min_cdar")
GRENZEN_UNBEACHTET = ("risk_parity", "hrp", "inverse_vol", "equal")


# ---------------------------------------------------------------------------------------------------------------------
# Hilfen der Gruppe
# ---------------------------------------------------------------------------------------------------------------------

def _namen(n):
    return [chr(ord("A") + i) for i in range(n)]


def _matrix(rng, n=260, k=4, vol=(0.006, 0.02), korrelation=(0.2, 0.6), prem=(1e-4, 6e-4)):
    """Wochenrenditen als DataFrame: zufällige Mittel (positiv), Schwankung und gleiche Korrelation."""
    mittel = rng.uniform(*prem, k)
    v = rng.uniform(*vol, k)
    return pd.DataFrame(renditen(rng, n, k, mittel=mittel, vol=v, korrelation=float(rng.uniform(*korrelation))),
                        columns=_namen(k))


def _grenzen(rng, namen, hart=True):
    """Zulässige Grenzen als benannte Vektoren (lower, upper): sum(lower) <= 1 <= sum(upper), lower < upper."""
    k = len(namen)
    lo = rng.uniform(0.0, 0.6 / k, k)
    up = rng.uniform(0.35, 0.8, k) if hart else np.ones(k)
    up = np.maximum(up, lo + 0.1)
    if up.sum() < 1.0:
        up = up + (1.0 - up.sum()) / k + 0.05
    return dict(zip(namen, lo)), dict(zip(namen, np.minimum(up, 1.0)))


def _opt(R, **kw):
    """portfolio_optimize still aufrufen: (Ergebnis, Meldungen)."""
    return ruf(sl.portfolio_optimize, R, **kw)


def _ms(R):
    """Erwartete Rendite und Kovarianz wie die Hilfe von portfolio_optimize (annualisiert, Stichprobe)."""
    A = np.asarray(R, dtype=float)
    return PPY * A.mean(axis=0), PPY * np.cov(A, rowvar=False, ddof=1)


def _ziel(methode, mu, S, gamma=4.0, rf=0.0):
    """Zielfunktion der Verfahren mit quadratischem Programm, auf Größenordnung 1 normiert."""
    n = len(mu)
    sig = np.sqrt(np.diag(S))
    if methode == "min_variance":
        norm = float(np.ones(n) @ S @ np.ones(n)) / n ** 2          # Varianz des gleichgewichteten Portfolios

        def f(w):
            w = np.asarray(w, dtype=float)
            return float(w @ S @ w) / norm
    elif methode == "mean_variance":
        norm = float(np.max(np.abs(mu)))

        def f(w):
            w = np.asarray(w, dtype=float)
            return (float(mu @ w) - gamma / 2.0 * float(w @ S @ w)) / norm
    elif methode == "max_sharpe":
        def f(w):
            w = np.asarray(w, dtype=float)
            return float((mu - rf) @ w) / math.sqrt(float(w @ S @ w))
    elif methode == "max_diversification":
        def f(w):
            w = np.asarray(w, dtype=float)
            return float(sig @ w) / math.sqrt(float(w @ S @ w))
    else:
        raise ValueError(methode)
    return f


def _kappa_opt(methode, R, S):
    """Kondition einer Optimierung: Kondition der Kovarianz, bei Verfahren mit erwarteter Rendite mal Kondition des
    Mittels (Σ|r| / |Σr|, größte Spalte)."""
    kap = float(np.linalg.cond(S))
    if methode in MIT_MU:
        A = np.asarray(R, dtype=float)
        kap *= max(kappa_summe(A[:, j]) for j in range(A.shape[1]))
    return max(1.0, kap)


def _ausrichten(w, namen):
    """Gewichte als Feld in der Reihenfolge ``namen``."""
    return np.asarray(w[namen].to_numpy() if hasattr(w, "to_numpy") else [w[n] for n in namen], dtype=float)


# ---------------------------------------------------------------------------------------------------------------------
# P-01 Nebenbedingungen
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "P-01", gesetz="portfolio_optimize: Gewichte nicht negativ, Summe 1, innerhalb der Grenzen je Anlage (lower, "
                   "upper; bei Verfahren ohne Grenzen nur nicht negativ und Summe 1).",
    quelle="Hilfe portfolio_optimize (Long-only, Summe 1, Grenzen)", gilt="heute",
    felder={"gewichte": toleranz(1e-12, bezug="eins"), "summe": toleranz(1e-12, bezug="eins")},
    bausteine=["portfolio_optimize", "slc_por_pf.cpp", "slc_gop_opt.cpp"])
def _(k):
    # 1e-12: Schranke der Hilfe für die Nebenbedingungen (Summe 1 und Grenzen sind Gleichungen/Ungleichungen des
    # Programms, keine Rechenkette über Daten).
    kov = ("sample", "ledoit_wolf", "ewma")
    for i, s in enumerate(k.startwerte(3, 8)):
        rng = k.rng(s)
        n_anl = int(rng.integers(3, 6))
        R = _matrix(rng, n=int(rng.integers(120, 260)), k=n_anl)
        namen = list(R.columns)
        lo, up = _grenzen(rng, namen)
        lo_a, up_a = np.array([lo[n] for n in namen]), np.array([up[n] for n in namen])
        for m in GRENZEN_BEACHTET:
            o, _ = _opt(R, method=m, lower=lo, upper=up, cov=kov[i % 3])
            w = _ausrichten(o["weights"], namen)
            fall = f"Startwert {s}, {m}, cov {kov[i % 3]}"
            k.pruefe(bool(np.all(np.isfinite(w))), "gewichte", "Gewichte nicht endlich", fall)
            k.vergleiche("gewichte", w, np.clip(w, lo_a, up_a), fall=fall + " (Grenzen)")
            k.vergleiche("gewichte", w, np.maximum(w, 0.0), fall=fall + " (nicht negativ)")
            k.vergleiche("summe", float(np.sum(w)), 1.0, fall=fall + " (Summe)")
        for m in GRENZEN_UNBEACHTET:
            o, _ = _opt(R, method=m)
            w = _ausrichten(o["weights"], namen)
            fall = f"Startwert {s}, {m}"
            k.vergleiche("gewichte", w, np.maximum(w, 0.0), fall=fall + " (nicht negativ)")
            k.vergleiche("summe", float(np.sum(w)), 1.0, fall=fall + " (Summe)")
        # Grenzen, die aktiv werden: obere Grenze unter dem Optimum der freien Lösung
        o0, _ = _opt(R, method="min_variance")
        w0 = _ausrichten(o0["weights"], namen)
        j = int(np.argmax(w0))
        up2 = dict(up)
        up2[namen[j]] = max(lo[namen[j]] + 0.05, 0.5 * w0[j])
        if sum(up2.values()) >= 1.0:
            o1, _ = _opt(R, method="min_variance", lower=lo, upper=up2)
            w1 = _ausrichten(o1["weights"], namen)
            k.pruefe(bool(w1[j] < w0[j] - 1e-6), "gewichte", "Obergrenze wirkt nicht (Voraussetzung)", f"Startwert {s}")
            k.vergleiche("gewichte", w1[j], min(w1[j], up2[namen[j]]), fall=f"Startwert {s}, aktive Obergrenze")


# ---------------------------------------------------------------------------------------------------------------------
# P-02 Vertauschung
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "P-02", gesetz="Vertauschung der Anlagen: Gewichte werden mit vertauscht, der Zielwert bleibt (Gleichstand "
                   "zulässig).",
    quelle="Strategie 5.2 (Vertauschung)", gilt="heute",
    felder={"zielwert": optimum(lambda f: float(f), c=16)}, bausteine=["portfolio_optimize"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        R = _matrix(rng, n=int(rng.integers(120, 260)), k=int(rng.integers(3, 6)))
        namen = list(R.columns)
        lo, up = _grenzen(rng, namen)
        neu = list(rng.permutation(namen))
        if neu == namen:
            neu = namen[1:] + namen[:1]
        R2 = vertausche_spalten(R, neu)
        mu, S = _ms(R)
        for m in QP_VERFAHREN:
            f = _ziel(m, mu, S)
            kap = _kappa_opt(m, R, S)
            for grenzen in (False, True):
                kw = dict(lower=lo, upper=up) if grenzen else {}
                kw2 = dict(lower=vertausche_dict(lo, neu), upper=vertausche_dict(up, neu)) if grenzen else {}
                a, _ = _opt(R, method=m, **kw)
                b, _ = _opt(R2, method=m, **kw2)
                wa, wb = _ausrichten(a["weights"], namen), _ausrichten(b["weights"], namen)   # b nach Namen zurück
                k.vergleiche("zielwert", f(wa), f(wb), kappa=kap,
                             fall=f"Startwert {s}, {m}, {'mit' if grenzen else 'ohne'} Grenzen")


# ---------------------------------------------------------------------------------------------------------------------
# P-03 Skalierung
# ---------------------------------------------------------------------------------------------------------------------

def _wochenkurse(rng, n_wochen, namen):
    """Kurse an Handelstagen von Montag bis Freitag, ganze Wochen (kein angebrochene Periode am Ende)."""
    return kurse(rng, 5 * n_wochen, tuple(namen), start="2015-01-05", drift=2e-4, vol=rng.uniform(0.004, 0.012, len(namen)))


def _wochenrenditen(df, namen):
    d = pd.to_datetime(df["date"])
    iso = d.dt.isocalendar()
    schl = iso["year"].astype(int) * 100 + iso["week"].astype(int)
    ende = df[namen].groupby(schl.to_numpy()).last()
    return (ende / ende.shift(1) - 1.0).dropna().to_numpy()


@eigenschaft(
    "P-03", gesetz="Kurse je Anlage mal Konstante ändern die Renditen nicht und damit auch nicht den Zielwert.",
    quelle="Strategie 5.2 (Skalierung)", gilt="heute",
    felder={"zielwert": optimum(lambda f: float(f), c=16), "grenze": toleranz(c=16, bezug="eins")},
    bausteine=["portfolio_optimize", "portfolio_frontier"])
def _(k):
    # κ: Kondition der Kovarianz (und des Mittels) mal die Kondition der Renditebildung P_t / P_t-1 - 1 aus Kursen
    # (kappa_schaetzer: 2 · max|P| / sd(ΔP)); die Konstante ändert die Quotienten nur um Rundung.
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        nz = int(rng.integers(3, 5))
        namen = _namen(nz)
        d = _wochenkurse(rng, int(rng.integers(80, 160)), namen)
        faktor = np.exp(rng.uniform(np.log(1e-2), np.log(1e3), nz))          # ungleichmäßige Konstanten, keine 2er-Potenz
        d2 = skaliere(d, namen, faktor)
        Rw, Rw2 = _wochenrenditen(d, namen), _wochenrenditen(d2, namen)
        mu, S = _ms(Rw)
        mu2, S2 = _ms(Rw2)                                   # Schätzungen aus den skalierten Kursen
        kin = kappa_schaetzer(d, spalten=namen)
        for m in QP_VERFAHREN:
            f, f2 = _ziel(m, mu, S), _ziel(m, mu2, S2)
            kap = _kappa_opt(m, Rw, S) * kin
            a, _ = _opt(d, method=m)
            b, _ = _opt(d2, method=m)
            k.vergleiche("zielwert", f(_ausrichten(a["weights"], namen)), f2(_ausrichten(b["weights"], namen)),
                         kappa=kap, fall=f"Startwert {s}, {m}")
        fa, _ = ruf(sl.portfolio_frontier, d, n=15)
        fb, _ = ruf(sl.portfolio_frontier, d2, n=15)
        ta, tb = fa["frontier"], fb["frontier"]
        if k.pruefe(len(ta) == len(tb) and len(ta) >= 3, "grenze", f"Zeilen {len(ta)} gegen {len(tb)}", f"Startwert {s}"):
            kap = _kappa_opt("max_sharpe", Rw, S) * kin
            for c in ("expected_return", "volatility"):
                k.vergleiche("grenze", ta[c].to_numpy(), tb[c].to_numpy(), kappa=kap, fall=f"Startwert {s}, Grenze {c}")


# ---------------------------------------------------------------------------------------------------------------------
# P-04 / P-04g Risikobeiträge
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "P-04", gesetz="portfolio_risk_contributions: die Beiträge summieren sich zum Risiko, Σ RC_i = ρ (Volatilität "
                   "und CVaR).",
    quelle="Hilfe portfolio_risk_contributions (Euler-Zerlegung)", gilt="heute",
    felder={"summe": toleranz(c=16, bezug="eins")}, bausteine=["portfolio_risk_contributions"])
def _(k):
    # κ = kappa_summe der Beiträge (Σ|RC| / |ΣRC|); c = 16 deckt die Kette aus Quadratwurzel und Quotient je Beitrag.
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        R = _matrix(rng, n=int(rng.integers(100, 260)), k=int(rng.integers(3, 6)))
        namen = list(R.columns)
        w = rng.uniform(0.0, 1.0, len(namen))
        w[int(rng.integers(len(namen)))] = 0.0                       # eine Anlage ohne Gewicht
        w = w / w.sum() * float(rng.choice([1.0, 0.6]))              # auch Gewichte mit Summe unter 1 (nicht normiert)
        wd = dict(zip(namen, w))
        for ma in ("volatility", "cvar"):
            for cv in ("sample", "ledoit_wolf", "ewma"):
                if ma == "cvar" and cv != "sample":
                    continue
                kw = dict(cov=cv) if ma == "volatility" else {}
                rc, _ = ruf(sl.portfolio_risk_contributions, R, wd, measure=ma, **kw)
                c = rc["contribution"].to_numpy(dtype=float)
                total = float(rc.attrs["total"])
                k.pruefe(total > 0 and bool(np.any(np.abs(c) > 0)), "summe", "Gesamtrisiko nicht positiv", f"Startwert {s}")
                k.vergleiche("summe", float(math.fsum(c)), total, kappa=kappa_summe(c),
                             fall=f"Startwert {s}, {ma}, cov {cv}")


@eigenschaft(
    "P-04g", gesetz="ewma, denoise und gerber_a1 heben Eigenwerte unter 1e-12 mal dem größten Eigenwert auf diesen "
                    "Wert an (ist der größte Eigenwert nicht positiv, auf 1e-12): Renditen mal 1e-4 ändern den "
                    "Zielwert der Minimum-Varianz-Lösung nicht.",
    quelle="Hilfe portfolio_optimize (cov); Kernvertrag Regel 7", gilt="heute",
    felder={"zielwert": optimum(lambda f: float(f), c=64)}, bausteine=["portfolio_optimize", "slc_por_pf.cpp"])
def _(k):
    # Zielwert: die ausgewiesene Volatilität der Minimum-Varianz-Lösung (Wurzel des optimierten w'Σw mit der geprüften
    # Kovarianz), skaliert mit 1/1e-4 und auf die der Ausgangsdaten bezogen. κ: Kondition der Stichprobenkovarianz der
    # Ausgangsdaten (die Schätzer ändern die Eigenwerte nur wenig); c = 64 deckt die Eigenzerlegung der Schätzer.
    # Voraussetzung: nach der Skalierung liegen die kleinsten Eigenwerte unter 1e-12, die größten darüber. Eine feste
    # Untergrenze 1e-12 hübe sie an und änderte den Zielwert; die relative Untergrenze (1e-12 mal dem größten
    # Eigenwert) skaliert mit und lässt ihn gleich. Daten, die die Voraussetzung nicht erfüllen (kleine Renditeneinheit,
    # aber geringe Korrelation), werden mit demselben Zufallsstrom neu gezogen.
    skala = 1e-4
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        for _ in range(8):
            R = pd.DataFrame(renditen(rng, int(rng.integers(150, 260)), 4, mittel=2e-4,
                                      vol=rng.uniform(0.002, 0.004, 4), korrelation=float(rng.uniform(0.6, 0.9))),
                             columns=_namen(4))
            ev = np.linalg.eigvalsh(PPY * np.cov(np.asarray(R) * skala, rowvar=False, ddof=1))
            if ev.min() < 1e-12 < ev.max():
                break
        _, S = _ms(R)
        kap = float(np.linalg.cond(S))
        k.pruefe(bool(ev.min() < 1e-12 < ev.max()), "zielwert", f"kleinster Eigenwert {ev.min():.3g} nicht unter 1e-12",
                 f"Startwert {s}")
        for cv in ("ewma", "denoise", "gerber_a1"):
            a, _ = _opt(R, method="min_variance", cov=cv)
            b, _ = _opt(R * skala, method="min_variance", cov=cv)
            va = float(a["stats"]["volatility"])
            vb = float(b["stats"]["volatility"]) / skala
            k.vergleiche("zielwert", 1.0, vb / va, kappa=kap, fall=f"Startwert {s}, cov {cv}")


# ---------------------------------------------------------------------------------------------------------------------
# P-05 Effizienzgrenze
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "P-05", gesetz="portfolio_frontier: mit fallender Risikoaversion steigen erwartete Rendite und Risiko nicht ab.",
    quelle="Hilfe portfolio_frontier (Problem max μ'w − γ/2 w'Σw; folgt aus der Definition)", gilt="heute",
    felder={"rendite": toleranz(1e-10, bezug="eins"), "risiko": toleranz(1e-10, bezug="eins")},
    bausteine=["portfolio_frontier"])
def _(k):
    # 1e-10: die Lösung des quadratischen Programms ist je Risikoaversion nur auf diese Genauigkeit festgelegt
    # (Schranke der Eigenschaft im Katalog).
    kov = ("sample", "ledoit_wolf")
    for i, s in enumerate(k.startwerte(4, 12)):
        rng = k.rng(s)
        for _ in range(8):                                        # Daten, deren Grenze mehr als einen Punkt hat
            R = _matrix(rng, n=int(rng.integers(100, 260)), k=int(rng.integers(3, 6)), prem=(-2e-4, 6e-4))
            namen = list(R.columns)
            kw = {}
            if i % 2 == 1:
                lo, up = _grenzen(rng, namen)
                kw = dict(lower=lo, upper=up)
            f, _ = ruf(sl.portfolio_frontier, R, n=int(rng.integers(20, 50)), cov=kov[(i // 2) % 2], **kw)
            t = f["frontier"]
            if len(t) >= 3:
                break
        r, v = t["expected_return"].to_numpy(dtype=float), t["volatility"].to_numpy(dtype=float)
        fall = f"Startwert {s}, {'mit' if kw else 'ohne'} Grenzen, cov {kov[(i // 2) % 2]}"
        if k.pruefe(len(t) >= 3 and float(r.max() - r.min()) > 1e-6 and float(v.max() - v.min()) > 1e-6, "rendite",
                    f"Grenze ohne Ausdehnung ({len(t)} Punkte)", fall):
            # Zeilen laufen von Risikoaversion 1e4 bis 0.02: nie unter das bisherige Maximum fallen
            k.vergleiche("rendite", r, np.maximum.accumulate(r), fall=fall)
            k.vergleiche("risiko", v, np.maximum.accumulate(v), fall=fall)


# ---------------------------------------------------------------------------------------------------------------------
# P-06 Periodenrendite des Portfolios
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "P-06", gesetz="portfolio_returns: die Periodenrendite ist Σ w_i r_i der Anlagen (Rebalancing zu Beginn jeder "
                   "Periode; Gewichte auf Summe 1 normiert, Brutto-Rendite).",
    quelle="Hilfe portfolio_returns", gilt="heute",
    felder={"rendite": toleranz(c=16, bezug="eins")}, bausteine=["portfolio_returns"])
def _(k):
    # κ: kappa_summe der Summanden w_i r_i je Periode (größte Periode); c = 16 für die Summenkette.
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        nz = int(rng.integers(2, 5))
        namen = _namen(nz)
        d = kurse(rng, int(rng.integers(700, 1500)), tuple(namen), start="2015-03-15", kalender="kalender",
                  drift=rng.uniform(-1e-4, 5e-4, nz), vol=rng.uniform(0.004, 0.015, nz))
        cand = {}
        for j in range(3):
            w = rng.uniform(0.0, 3.0, nz)
            if j == 2 and nz > 2:
                w[0] = -0.3 * w[1:].sum()                              # ein negatives Gewicht (erlaubt), Summe > 0
            cand[f"p{j}"] = dict(zip(namen, w))
        P = d.copy()
        P["date"] = pd.to_datetime(P["date"])
        for fr in ("year", "quarter", "month"):
            r, _ = ruf(sl.portfolio_returns, d, cand, frequency=fr)
            schl = {"year": P["date"].dt.year, "quarter": P["date"].dt.year * 10 + P["date"].dt.quarter,
                    "month": P["date"].dt.year * 100 + P["date"].dt.month}[fr]
            E = P[namen].groupby(schl.to_numpy()).last()
            q = (E / E.shift(1)).dropna().to_numpy()                   # Anlagenrenditen je Periode (brutto)
            fall = f"Startwert {s}, {fr}"
            if not k.pruefe(r.shape == (len(q), len(cand)), "rendite", f"Form {r.shape} gegen {(len(q), len(cand))}", fall):
                continue
            for j, (nm, w) in enumerate(cand.items()):
                wn = np.array([w[n] for n in namen]) / sum(w.values())
                erw = q @ wn
                kap = max(kappa_summe(q[p] * wn) for p in range(len(q)))
                k.vergleiche("rendite", r[nm].to_numpy(dtype=float), erw, kappa=kap, fall=fall + f", {nm}")


# ---------------------------------------------------------------------------------------------------------------------
# P-07 Abschneidetest der rollierenden Optimierung
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "P-07", gesetz="portfolio_rolling: Abschneidetest, jede Entscheidung nutzt nur Daten bis zum Entscheidungstag "
                   "(Daten danach entfernen oder ändern ändert die Gewichte davor nicht).",
    quelle="Hilfe portfolio_rolling; Strategie 5.2 (Abschneidetest)", gilt="heute",
    felder={"gewichte": gleich()}, bausteine=["portfolio_rolling"])
def _(k):
    verfahren = ("min_variance", "inverse_vol", "max_sharpe")
    for i, s in enumerate(k.startwerte(3, 8)):
        rng = k.rng(s)
        nz = int(rng.integers(2, 4))
        namen = _namen(nz)
        n = int(rng.integers(700, 1000))
        d = kurse(rng, n, tuple(namen), drift=rng.uniform(0, 4e-4, nz), vol=rng.uniform(0.006, 0.015, nz))
        m = verfahren[i % 3]
        every = ("month", "quarter")[i % 2]
        w, _ = ruf(sl.portfolio_rolling, d, namen, method=m, window=1, every=every)
        W = w[namen].to_numpy()
        dec = np.asarray(w.attrs["decision_rows"], dtype=int) - 1        # 0-basiert
        for bis in sorted(rng.choice(np.arange(int(0.45 * n), n - 20), 4, replace=False)):
            bis = int(bis)
            vor = int(np.sum(dec < bis - 1))
            fall = f"Startwert {s}, {m}, {every}, bis Zeile {bis}"
            k.pruefe(vor >= 2, "gewichte", f"nur {vor} Entscheidungen vor der Schnittstelle (Voraussetzung)", fall)
            # Form 1: Zeilen ab ``bis`` entfernen; die letzte verbleibende Zeile wird dort selbst Termin, davor gleich
            wa, _ = ruf(sl.portfolio_rolling, abschneiden(d, bis), namen, method=m, window=1, every=every)
            k.vergleiche("gewichte", wa[namen].to_numpy()[:bis - 1], W[:bis - 1], fall=fall + " (entfernt)")
            # Form 2: Kurse ab ``bis`` ändern; Gewichte bis einschließlich Zeile bis - 1 bleiben
            wb, _ = ruf(sl.portfolio_rolling, ab_index(d, bis, rng, namen), namen, method=m, window=1, every=every)
            k.vergleiche("gewichte", wb[namen].to_numpy()[:bis], W[:bis], fall=fall + " (geändert)")


# ---------------------------------------------------------------------------------------------------------------------
# P-08 Aufteilung der kombinatorischen Kreuzvalidierung
# ---------------------------------------------------------------------------------------------------------------------

def _cpcv(R, ng, tg, pu, em, methoden):
    r, _ = ruf(sl.portfolio_cpcv, R, methods=list(methoden), n_groups=ng, test_groups=tg, purge=pu, embargo=em)
    return r


def _rendite_je_aufteilung(res, methode, n):
    sp = res["splits"]
    t = sp[sp["method"] == methode].sort_values("split")
    return t["return"].to_numpy(dtype=float)


@eigenschaft(
    "P-08", gesetz="portfolio_cpcv: Trainings- und Testperioden überschneiden sich nicht, Sperrzone (purge) und "
                   "Embargo liegen dazwischen: vor jeder Testgruppe purge, danach max(purge, embargo) Perioden fehlen "
                   "im Training.",
    quelle="Hilfe portfolio_cpcv; Lopez de Prado 2018", gilt="heute",
    felder={"mengen": gleich(), "rendite": toleranz(c=16, bezug="eins")}, bausteine=["portfolio_cpcv"])
def _(k):
    # Prüfung nur über die öffentlichen Ergebnisse. Testzeilen einer Aufteilung: die Zeilen, deren Änderung die Rendite
    # des Verfahrens "equal" (Gewichte unabhängig von den Daten) in dieser Aufteilung ändert. Trainingszeilen nach der
    # Vorschrift der Hilfe: nicht Test, nicht in den purge Zeilen vor einem Testblock, nicht in den max(purge, embargo)
    # Zeilen danach. Mit diesen Zeilen gerechnete Gewichte (portfolio_optimize) müssen die Testrendite von
    # "inverse_vol" und "min_variance" in jeder Aufteilung wiedergeben (jede Zeile mehr oder weniger im Training ändert
    # die Gewichte und damit die Rendite weit über die Schranke).
    ng, tg, T = 5, 2, 60
    zonen = [(2, 3), (3, 1), (0, 2), (2, 0), (0, 0), (4, 4)]
    for i, s in enumerate(k.startwerte(3, 8)):
        rng = k.rng(s)
        pu, em = zonen[i % len(zonen)]
        R = pd.DataFrame(renditen(rng, T, 2, mittel=[4e-4, 2e-4], vol=[0.010, 0.004], korrelation=0.3),
                         columns=["A", "B"])
        meth = ("equal", "inverse_vol", "min_variance")
        res = _cpcv(R, ng, tg, pu, em, meth)
        nsp = int(res["n_splits"])
        eq = _rendite_je_aufteilung(res, "equal", T)
        test = np.zeros((nsp, T), dtype=bool)
        for r in range(T):
            R2 = R.copy()
            R2.iloc[r, 0] += 0.05
            test[:, r] = _rendite_je_aufteilung(_cpcv(R2, ng, tg, pu, em, ("equal",)), "equal", T) != eq
        fall = f"Startwert {s}, purge {pu}, embargo {em}"
        k.pruefe(nsp == math.comb(ng, tg) and len(eq) == nsp, "mengen", f"{len(eq)} Aufteilungen, erwartet "
                 f"{math.comb(ng, tg)}", fall)
        # jede Zeile liegt in genau choose(ng - 1, tg - 1) Aufteilungen im Test
        k.vergleiche("mengen", test.sum(axis=0), np.full(T, math.comb(ng - 1, tg - 1)), fall=fall + " (Testhäufigkeit)")
        for sp in range(nsp):
            te = test[sp]
            tr = ~te
            for j in np.flatnonzero(te):
                tr[max(0, j - pu):j] = False
                tr[j + 1:j + 1 + max(pu, em)] = False
            if not k.pruefe(int(tr.sum()) >= 10, "mengen", "zu wenige Trainingszeilen (Voraussetzung)", fall):
                continue
            A = R.to_numpy()
            for m in ("inverse_vol", "min_variance"):
                w, _ = _opt(R[tr].reset_index(drop=True), method=m)
                r_te = A[te] @ w["weights"].to_numpy(dtype=float)
                erw = PPY * float(np.mean(r_te))
                ist = _rendite_je_aufteilung(res, m, T)[sp]
                k.vergleiche("rendite", ist, erw, kappa=kappa_summe(r_te), fall=fall + f", Aufteilung {sp + 1}, {m}")


# ---------------------------------------------------------------------------------------------------------------------
# P-09 Anlage ohne Schwankung
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "P-09", gesetz="max_sharpe und max_diversification brechen bei einer Anlage ohne Schwankung mit dem Spaltennamen "
                   "ab.",
    quelle="Bündelplan B4 (Antwort zu KON-3)",
    felder={"abbruch": gleich()}, bausteine=["portfolio_optimize", "slk_por_research.h:opt_weights"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        R = _matrix(rng, n=int(rng.integers(100, 200)), k=3)
        name = "Geldmarkt"
        R[name] = float(rng.integers(1, 6)) * 2.0 ** -13             # feste Rendite (Zweierpotenz), Volatilität genau 0
        k.pruefe(float(R[name].std()) == 0.0, "abbruch", "Voraussetzung: Anlage ohne Schwankung", f"Startwert {s}")
        for m in ("max_sharpe", "max_diversification"):
            k.bricht_ab("abbruch", sl.portfolio_optimize, R, method=m, enthaelt=name, fall=f"Startwert {s}, {m}")


# ---------------------------------------------------------------------------------------------------------------------
# P-10 max_sharpe ohne Anlage über dem risikolosen Zins
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "P-10", gesetz="max_sharpe ohne Anlage über dem risikolosen Zins warnt und gibt die Minimum-Varianz-Lösung.",
    quelle="Bündelplan B4 (Antwort zu E-OPT)",
    felder={"zielwert": optimum(lambda f: float(f), c=16), "warnung": gleich()}, bausteine=["portfolio_optimize"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 8)):
        rng = k.rng(s)
        R = _matrix(rng, n=int(rng.integers(100, 260)), k=int(rng.integers(3, 6)))
        namen = list(R.columns)
        mu, S = _ms(R)
        rf = 100.0 * (float(mu.max()) + rng.uniform(0.01, 0.05))          # Prozent p. a., über jeder erwarteten Rendite
        kw = {}
        if i % 2 == 1:
            lo, up = _grenzen(rng, namen)
            kw = dict(lower=lo, upper=up)
        a, meld = _opt(R, method="max_sharpe", risk_free=rf, **kw)
        ref, _ = _opt(R, method="min_variance", **kw)
        fall = f"Startwert {s}, {'mit' if kw else 'ohne'} Grenzen"
        k.pruefe(len(meld) > 0, "warnung", "keine Warnung", fall)
        f = _ziel("min_variance", mu, S)
        k.vergleiche("zielwert", f(_ausrichten(ref["weights"], namen)), f(_ausrichten(a["weights"], namen)),
                     kappa=_kappa_opt("min_variance", R, S), fall=fall)


# ---------------------------------------------------------------------------------------------------------------------
# P-11 Störungstest
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "P-11", gesetz="Störungstest: Renditen relativ um 1e-13 gestört ändern den Zielwert höchstens um c·κ·1e-13 "
                   "(κ: Kondition der Kovarianz).",
    quelle="Strategie 5.3 (Störungstest)", gilt="heute",
    felder={"zielwert": optimum(lambda f: float(f), 1e-12, bezug="element")}, bausteine=["portfolio_optimize"])
def _(k):
    # Schranke je Fall: kappa_stoerung(κ, c = 16) = max(1e-12, 16 · κ · 1e-13) mit κ aus _kappa_opt (Kondition der
    # Kovarianz; bei Verfahren mit erwarteter Rendite mal Kondition des Mittels, weil die Störung das Mittel relativ
    # um Σ|r| / |Σr| mal stärker trifft). Die Störung ist 1e-13 relativ (nicht eps): daher kappa_stoerung statt
    # c·κ·eps. Bezug ist der Zielwert selbst (element), nicht max(1, |f|): Zielwerte nahe 0 (max_sharpe, mean_variance)
    # wären sonst nur absolut geprüft. Gemessen (30 Fälle): Verstärkung / κ höchstens 0,3.
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        R = _matrix(rng, n=int(rng.integers(100, 260)), k=int(rng.integers(3, 6)))
        namen = list(R.columns)
        lo, up = _grenzen(rng, namen)
        R2 = pd.DataFrame(stoere(R.to_numpy(), rng), columns=namen)
        mu, S = _ms(R)
        mu2, S2 = _ms(R2)
        for m in QP_VERFAHREN:
            f, f2 = _ziel(m, mu, S), _ziel(m, mu2, S2)          # Zielwert je Lauf mit den Schätzungen der eigenen Daten
            schr = kappa_stoerung(_kappa_opt(m, R, S), c=16)
            for grenzen in (False, True):
                kw = dict(lower=lo, upper=up) if grenzen else {}
                a, _ = _opt(R, method=m, **kw)
                b, _ = _opt(R2, method=m, **kw)
                k.vergleiche("zielwert", f(_ausrichten(a["weights"], namen)), f2(_ausrichten(b["weights"], namen)),
                             art=optimum(lambda v: float(v), schr, bezug="element"),
                             fall=f"Startwert {s}, {m}, {'mit' if grenzen else 'ohne'} Grenzen")
