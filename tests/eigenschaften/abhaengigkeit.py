"""Eigenschaften von Abhängigkeit und Szenarien: Randabhängigkeit, Copulas, Regime (HMM), DCC, Quantilsregression,
Vine, Krisenszenarien und Entropy Pooling. Quellen: Hilfe der Funktionen, Strategie 5.2/5.3 (Strategie nach Stufe 1)."""
from __future__ import annotations

import contextlib
import copy
import math
import os

import numpy as np
import pandas as pd

import simlev as sl
from gemeinsam import (EPS, eigenschaft, gleich, handelstage, kappa_kette, kappa_schaetzer, kappa_stoerung,
                       kappa_summe, kurse, optimum, renditen, ruf, stoere_spalten, toleranz)

BUCHSTABE = "D"
GRUPPE = "Abhängigkeit und Szenarien"

C = 16.0                       # Vorfaktor c der Schranken c · κ · eps


# ---------------------------------------------------------------------------------------------------------------------
# Hilfen der Gruppe
# ---------------------------------------------------------------------------------------------------------------------

@contextlib.contextmanager
def _threads(n):
    """SIMLEV_THREADS für die Dauer des Blocks setzen (die Kerne lesen die Variable bei jedem Aufruf)."""
    alt = os.environ.get("SIMLEV_THREADS")
    os.environ["SIMLEV_THREADS"] = str(n)
    try:
        yield
    finally:
        if alt is None:
            os.environ.pop("SIMLEV_THREADS", None)
        else:
            os.environ["SIMLEV_THREADS"] = alt


def _namen(d):
    return [chr(ord("A") + i) for i in range(d)]


def _preise(rng, n, d=3, *, korrelation=0.4, vol=0.01, drift=2e-4):
    """Kurstabelle mit ``date`` (Handelstage) und d korrelierten Kursreihen A, B, ..."""
    r = renditen(rng, n, d, mittel=drift, vol=vol, korrelation=korrelation)
    df = pd.DataFrame({"date": handelstage(n)})
    for j, a in enumerate(_namen(d)):
        df[a] = 100.0 * np.exp(np.cumsum(r[:, j]))
    return df


def _tabelle(rng, n, d=3, *, korrelation=0.4, nu=None, mittel=0.1):
    """Szenario-/Renditetabelle ohne ``date`` (Prozent je Periode), normal oder t-verteilt (nu Freiheitsgrade)."""
    z = renditen(rng, n, d, mittel=0.0, vol=1.0, korrelation=korrelation)
    if nu is not None:
        w = np.sqrt(rng.chisquare(nu, n) / nu)
        z = z / w[:, None]
    return pd.DataFrame(z + mittel, columns=_namen(d))


def _regime_preise(rng, n, d=2, *, ruhig=0.006, wild=0.02, lauf=(300, 150)):
    """Kurstabelle mit zwei Volatilitätsregimen (Wechsel nach festen Längen)."""
    vol = np.resize(np.repeat([ruhig, wild], list(lauf)), n)
    df = pd.DataFrame({"date": handelstage(n)})
    z = renditen(rng, n, d, mittel=0.0, vol=1.0, korrelation=0.5)
    for j, a in enumerate(_namen(d)):
        df[a] = 100.0 * np.exp(np.cumsum(2e-4 + vol * z[:, j] * (1.0 - 0.3 * j)))
    return df


def _dcc_daten(rng, n, d, a, b, rho):
    """Renditen aus einem DCC(1,1)-Prozess mit GARCH(1,1)-Rändern (Parameter a, b, mittlere Korrelation rho)."""
    Qb = np.full((d, d), rho)
    np.fill_diagonal(Qb, 1.0)
    L0 = np.linalg.cholesky(Qb)
    Q = Qb.copy()
    h = np.full(d, 1e-4)
    r = np.zeros((n, d))
    z = np.zeros(d)
    e0 = np.zeros(d)
    for t in range(n):
        if t > 0:
            Q = (1 - a - b) * Qb + a * np.outer(z, z) + b * Q
        s = 1.0 / np.sqrt(np.diag(Q))
        Rt = Q * np.outer(s, s)
        z = np.linalg.cholesky(Rt) @ rng.standard_normal(d)
        h = 1e-6 + 0.08 * e0 ** 2 + 0.9 * h if t > 0 else h
        r[t] = np.sqrt(h) * z
        e0 = r[t]
    return r


def _paar(df, a, b):
    return f"{a} ~ {b}"


def _tau_matrix(R):
    return R.corr(method="kendall").to_numpy()


# ---------------------------------------------------------------------------------------------------------------------
# Randabhängigkeit und Copulas
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "D-01", gesetz="tail_dependence: vollständige Abhängigkeit y = x gibt Randabhängigkeit genau 1 (unten und oben, "
                   "für jedes q mit mindestens einer Randbeobachtung, q (n + 1) >= 1).",
    quelle="Bündelplan B6, Abnahme (Sollwert E-TAIL)",
    felder={"rand": gleich()}, bausteine=["tail_dependence", "slc_abh_dep.cpp:sl_dep_tail"])
def _(k):
    qs = (0.01, 0.025, 0.03, 0.05, 0.07, 0.1, 0.2)
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        for n in (100, 250, 333, 500, 997, 1500)[: k.anzahl(4, 6)]:
            x = rng.normal(size=n)
            q = [v for v in qs if v * (n + 1) >= 1.0]
            t = sl.tail_dependence(x, x, q=q)
            eins = np.ones(len(q))
            k.vergleiche("rand", np.asarray(t["lower"], dtype=float), eins, fall=f"unten, n = {n}, Startwert {s}")
            k.vergleiche("rand", np.asarray(t["upper"], dtype=float), eins, fall=f"oben, n = {n}, Startwert {s}")


@eigenschaft(
    "D-02", gesetz="copula_fit auf Rängen: eine streng monoton wachsende Transformation der Reihen ändert das "
                   "Ergebnis (alle Familien, alle Spalten der Tabelle) nicht.",
    quelle="Hilfe copula_fit (Pseudo-ML auf Rängen); Genest, Ghoudi & Rivest 1995",
    felder={"tabelle": gleich()}, bausteine=["copula_fit", "slc_abh_cop.cpp"])
def _(k):
    trafos = [("exp, hoch 3", np.exp, lambda v: v ** 3), ("affin, arctan", lambda v: 1000.0 * v + 5.0, np.arctan),
              ("sinh, expm1", np.sinh, np.expm1)]
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        for rho, nu in ((0.6, None), (-0.5, 4), (0.2, 3)):
            n = int(rng.integers(150, 400))
            R = _tabelle(rng, n, 2, korrelation=rho, nu=nu, mittel=0.0)
            x, y = R["A"].to_numpy(), R["B"].to_numpy()
            ref = sl.copula_fit(x, y)
            for name, f, g in trafos[: k.anzahl(2, 3)]:
                k.vergleiche("tabelle", ref, sl.copula_fit(f(x), g(y)),
                             fall=f"{name}, Korrelation {rho}, n = {n}, Startwert {s}")


@eigenschaft(
    "D-03", gesetz="dependence_analysis: Rangkorrelationen (Spearman, Kendall) sind symmetrisch, "
                   "(x, y) und (y, x) geben denselben Wert (Matrix und Paartabelle, Vertauschung der Anlagen).",
    quelle="Strategie 5.2 (Vertauschung)",
    felder={"rang": toleranz(c=C, bezug="eins")}, bausteine=["dependence_analysis"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = int(rng.integers(500, 900))
        d = _preise(rng, n, 3, korrelation=0.35)
        a1, a2 = ["A", "B", "C"], ["C", "A", "B"]
        r1 = sl.dependence_analysis(d, a1, dcc=False, copulas=False, B=0, frequency="day", seed=1)
        r2 = sl.dependence_analysis(d, a2, dcc=False, copulas=False, B=0, frequency="day", seed=1)
        kap = kappa_kette(len(r1["returns"]))
        for m in ("spearman", "kendall"):
            M1, M2 = r1["correlation"][m], r2["correlation"][m]
            k.vergleiche("rang", M1.to_numpy(), M1.to_numpy().T, kappa=kap, fall=f"{m}, Matrix gegen Transponierte, "
                                                                              f"Startwert {s}")
            k.vergleiche("rang", M1.to_numpy(), M2.loc[M1.index, M1.columns].to_numpy(), kappa=kap,
                         fall=f"{m}, Matrix, Reihenfolge {a2}, Startwert {s}")
            p1 = r1["pairs"].set_index("pair")[m]
            p2 = r2["pairs"].set_index("pair")[m]
            for pa in p1.index:
                a, b = pa.split(" ~ ")
                gegen = f"{b} ~ {a}" if f"{b} ~ {a}" in p2.index else pa      # Paar mit vertauschten Anlagen
                k.vergleiche("rang", float(p1[pa]), float(p2[gegen]), kappa=kap, fall=f"{m}, Paar {pa}, Startwert {s}")


@eigenschaft(
    "D-04", gesetz="scenario_copula: die Korrelationsmatrix aus Kendalls τ (ρ = sin(πτ/2)) ist symmetrisch mit Einsen "
                   "auf der Diagonale und stimmt mit sin(πτ/2) der Renditen überein.",
    quelle="Hilfe scenario_copula",
    felder={"korrelation": toleranz(1e-12, bezug="eins")}, bausteine=["scenario_copula", "slc_abh_tcop.cpp"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        for fam in ("t", "gaussian"):
            d = int(rng.integers(2, 5))
            R = _tabelle(rng, int(rng.integers(300, 600)), d, korrelation=float(rng.uniform(0.1, 0.7)), nu=5)
            cs = sl.scenario_copula(R, _namen(d), n=500, family=fam, seed=1)
            M = cs["copula"]["correlation"].to_numpy()
            fall = f"{fam}, {d} Reihen, Startwert {s}"
            k.vergleiche("korrelation", M, M.T, fall=f"Symmetrie, {fall}")
            k.vergleiche("korrelation", np.diag(M), np.ones(d), fall=f"Diagonale, {fall}")
            k.vergleiche("korrelation", M, np.sin(np.pi * _tau_matrix(R) / 2.0), fall=f"sin(πτ/2), {fall}")


@eigenschaft(
    "D-05", gesetz="scenario_copula: derselbe Startwert gibt dieselben Szenarien, unabhängig von cores "
                   "(Zahl der Kern-Threads) und bei Wiederholung.",
    quelle="Kernvertrag (Zufall)",
    felder={"szenarien": gleich()}, bausteine=["scenario_copula", "slc_gzu_rng.cpp"])
def _(k):
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        R = _tabelle(rng, 400, 3, korrelation=0.4, nu=4)
        faelle = [("t", None), ("gaussian", None), ("t", {"A": [0.0, 0.05]}),
                  ("t", {"A": [0.0, 0.3], "B": [0.0, 0.5]})]
        for fam, st in faelle[: k.anzahl(3, 4)]:
            with _threads(1):
                ref, _ = ruf(sl.scenario_copula, R, ["A", "B", "C"], n=3000, family=fam, stress=st, seed=s)
                wied, _ = ruf(sl.scenario_copula, R, ["A", "B", "C"], n=3000, family=fam, stress=st, seed=s)
            k.vergleiche("szenarien", ref["scenarios"], wied["scenarios"], fall=f"Wiederholung, {fam}, stress "
                                                                               f"{st}, Startwert {s}")
            for th in (2, 3):
                with _threads(th):
                    r, _ = ruf(sl.scenario_copula, R, ["A", "B", "C"], n=3000, family=fam, stress=st, seed=s)
                k.vergleiche("szenarien", ref["scenarios"], r["scenarios"], fall=f"{th} Threads gegen 1, {fam}, "
                                                                                 f"stress {st}, Startwert {s}")
        if not k.kurz:
            with _threads(1):
                ref, _ = ruf(sl.scenario_copula, R, ["A", "B", "C"], n=2000, families=["gaussian", "clayton", "frank"],
                             seed=s)
            with _threads(2):
                r, _ = ruf(sl.scenario_copula, R, ["A", "B", "C"], n=2000, families=["gaussian", "clayton", "frank"],
                           seed=s)
            k.vergleiche("szenarien", ref["scenarios"], r["scenarios"], fall=f"Vine, 2 Threads gegen 1, Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# Regime (HMM)
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "D-06", gesetz="regime_hmm: die Zeilen der Übergangsmatrix und die Zustandswahrscheinlichkeiten je Periode "
                   "(gefiltert und geglättet) summieren sich zu 1.",
    quelle="Hilfe regime_hmm (Gauß'sches HMM)",
    felder={"summe": toleranz(1e-12, bezug="eins")}, bausteine=["regime_hmm", "slk_reg_research.h:hmm_em"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        for d, kz in ((1, 2), (2, 2), (2, 3)):
            n = 2000 if kz == 2 else 3000
            df = _regime_preise(rng, n, d, lauf=(int(rng.integers(200, 400)), int(rng.integers(100, 200))))
            h = sl.regime_hmm(df, _namen(d), k=kz, seed=s)
            fall = f"{d} Reihen, k = {kz}, Startwert {s}"
            P = np.asarray(h["transition"], dtype=float)
            k.pruefe(P.shape == (kz, kz), "summe", f"Übergangsmatrix {P.shape}", fall)
            k.vergleiche("summe", P.sum(axis=1), np.ones(kz), fall=f"Übergangsmatrix, {fall}")
            for nm in ("filtered", "smoothed"):
                F = np.asarray(h[nm], dtype=float)
                k.vergleiche("summe", F.sum(axis=1), np.ones(F.shape[0]), fall=f"{nm}, {fall}")


@eigenschaft(
    "D-07", gesetz="regime_states mit type = \"filtered\": Abschneidetest, kein Wert hängt von Perioden nach seinem Tag "
                   "ab (Werte vor dem Tag einer geänderten späteren Periode bleiben bitgleich; gekürzte Zieldaten "
                   "geben die gekürzten Werte).",
    quelle="Hilfe regime_states (filtered enthält keine Zukunftsinformation)",
    felder={"zustand": gleich()}, bausteine=["regime_states"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        df = _regime_preise(rng, 2000, 2)
        h = sl.regime_hmm(df, ["A", "B"], k=2, seed=1)
        ende = pd.to_datetime(np.asarray(h["dates"]))
        tage = pd.to_datetime(df["date"])
        F = np.asarray(h["filtered"], dtype=float)
        for lag in (0, 1, 3):
            for ausgabe in ("state", "probability"):
                ref, _ = ruf(sl.regime_states, h, df, type="filtered", output=ausgabe, lag=lag)
                fall0 = f"lag {lag}, {ausgabe}, Startwert {s}"
                m = int(rng.integers(len(ende) // 4, 3 * len(ende) // 4))      # ab Periode m werden Werte geändert
                h2 = copy.deepcopy(h)
                F2 = F.copy()
                F2[m:] = rng.dirichlet(np.ones(F.shape[1]), size=F.shape[0] - m)
                h2["filtered"] = F2
                neu, _ = ruf(sl.regime_states, h2, df, type="filtered", output=ausgabe, lag=lag)
                grenze = ende[m] + pd.Timedelta(days=lag)
                vor = (tage < grenze).to_numpy()
                k.pruefe(vor.sum() > 50 and (~vor).sum() > 50, "zustand", "zu wenige Tage vor/nach der Grenze", fall0)
                k.pruefe(not np.array_equal(np.asarray(ref, dtype=float)[~vor], np.asarray(neu, dtype=float)[~vor],
                                            equal_nan=True), "zustand", "Änderung wirkt gar nicht (leerer Test)", fall0)
                k.vergleiche("zustand", np.asarray(ref, dtype=float)[vor], np.asarray(neu, dtype=float)[vor],
                             fall=f"Änderung ab Periode {m}, {fall0}")
                j = int(rng.integers(len(df) // 3, 2 * len(df) // 3))
                kurz, _ = ruf(sl.regime_states, h, df.iloc[:j], type="filtered", output=ausgabe, lag=lag)
                k.vergleiche("zustand", np.asarray(ref, dtype=float)[:j], np.asarray(kurz, dtype=float),
                             fall=f"Zieldaten bis Tag {j}, {fall0}")


@eigenschaft(
    "D-08", gesetz="regime_hmm unter der Mindestzahl der Beobachtungen bricht ab (Mindestzahl k · max(50, 5 · Spalten) "
                   "Perioden; auch bei vielen Spalten, nicht nur unter 50 · k).",
    quelle="Bündelplan B6, Abnahme (E-HMM)",
    felder={"abbruch": gleich()}, bausteine=["regime_hmm"])
def _(k):
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        for sp, kz, n in ((1, 2, 80), (14, 2, 120), (20, 2, 160), (30, 3, 400)):
            df = pd.DataFrame({"date": handelstage(n)})
            for j in range(sp):
                df[f"X{j}"] = 100.0 * np.exp(np.cumsum(rng.normal(0.0, 0.01, n)))
            k.bricht_ab("abbruch", sl.regime_hmm, df,
                        [f"X{j}" for j in range(sp)], k=kz, frequency="day",
                        fall=f"{sp} Spalten, k = {kz}, {n - 1} Perioden (Mindestzahl {kz * max(50, 5 * sp)}), "
                             f"Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# DCC
# ---------------------------------------------------------------------------------------------------------------------

def _dcc_matrizen(fit, namen):
    """Korrelationsmatrizen R_t (T x d x d) aus der Paartabelle des DCC."""
    Cm = np.asarray(fit["correlation"], dtype=float)
    d = len(namen)
    out = np.zeros((Cm.shape[0], d, d))
    for i in range(d):
        out[:, i, i] = 1.0
    for j, p in enumerate(fit["pairs"]):
        a, b = p.split(" ~ ")
        i1, i2 = namen.index(a), namen.index(b)
        out[:, i1, i2] = Cm[:, j]
        out[:, i2, i1] = Cm[:, j]
    return out


@eigenschaft(
    "D-09", gesetz="dependence_dcc: alle bedingten Korrelationen liegen in [−1, 1] und jede Korrelationsmatrix R_t ist "
                   "positiv semidefinit (kleinster Eigenwert >= 0).",
    quelle="Hilfe dependence_dcc; Engle 2002",
    felder={"korrelation": toleranz(1e-12, bezug="eins")}, bausteine=["dependence_dcc", "slc_abh_dcc.cpp"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        for d, rho, a, b in ((2, 0.5, 0.05, 0.9), (3, 0.9, 0.1, 0.85), (4, 0.3, 0.03, 0.95), (3, 0.97, 0.05, 0.9)):
            R = pd.DataFrame(_dcc_daten(rng, int(rng.integers(300, 700)), d, a, b, rho), columns=_namen(d))
            fit = sl.dependence_dcc(R)
            Rt = _dcc_matrizen(fit, _namen(d))
            fall = f"{d} Reihen, ρ = {rho}, Startwert {s}"
            k.vergleiche("korrelation", max(0.0, float(np.max(np.abs(Rt))) - 1.0), 0.0, fall=f"Betrag, {fall}")
            lam = float(np.min(np.linalg.eigvalsh(Rt)))
            k.vergleiche("korrelation", max(0.0, -lam), 0.0, fall=f"kleinster Eigenwert {lam:.3g}, {fall}")


def _dcc_loglik(z, Qb, a, b):
    """Korrelationsteil der Quasi-Log-Likelihood des DCC(1,1) (-1/2 Σ (log|R_t| + z' R_t^-1 z - z'z)) für Parameter
    a, b (Vektoren gleicher Länge: ein Wert je Rasterpunkt)."""
    a = np.atleast_1d(np.asarray(a, dtype=float))
    b = np.atleast_1d(np.asarray(b, dtype=float))
    g = a.size
    T, d = z.shape
    Q = np.broadcast_to(Qb, (g, d, d)).copy()
    tot = np.zeros(g)
    for t in range(T):
        if t > 0:
            Q = ((1 - a - b)[:, None, None] * Qb + a[:, None, None] * np.outer(z[t - 1], z[t - 1])
                 + b[:, None, None] * Q)
        s = 1.0 / np.sqrt(np.diagonal(Q, axis1=1, axis2=2))
        Rt = Q * s[:, :, None] * s[:, None, :]
        ld = np.linalg.slogdet(Rt)[1]
        zz = np.linalg.solve(Rt, np.broadcast_to(z[t][:, None], (g, d, 1)))[:, :, 0]
        tot += -0.5 * (ld + zz @ z[t] - z[t] @ z[t])
    return tot


_DCC_PAARE = ((0.02, 0.7), (0.05, 0.85), (0.1, 0.85), (0.2, 0.7), (0.05, 0.93), (0.03, 0.9), (0.15, 0.8))
_RASTER_A = (0.003, 0.006, 0.01, 0.03, 0.05, 0.1, 0.2, 0.3)
_RASTER_B = (1e-6, 0.1, 0.2, 0.3, 0.4, 0.5, 0.7, 0.8, 0.9, 0.95, 0.97)


@eigenschaft(
    "D-16", gesetz="dependence_dcc: die geschätzte Likelihood ist nicht kleiner als die jedes Startpunkts des Rasters "
                   "(a in 0,003 bis 0,3, b in 1e-6 bis 0,97, a + b < 0,999).",
    quelle="Bündelplan B6 (Antwort zu E-DCC: Startraster)",
    felder={"loglik": optimum(lambda v: float(v), c=C)}, bausteine=["dependence_dcc", "slc_abh_dcc.cpp:sl_dcc_fit"])
def _(k):
    punkte = [(a, b) for a in _RASTER_A for b in _RASTER_B if a + b < 0.999]
    pa = np.array([p[0] for p in punkte])
    pb = np.array([p[1] for p in punkte])
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        for nr in range(k.anzahl(30, 60)):       # die Schätzung verfehlt das Maximum selten: viele Reihen je Startwert
            d = int(rng.integers(2, 4))
            a, b = _DCC_PAARE[int(rng.integers(len(_DCC_PAARE)))]
            n = int(rng.integers(300, 600))
            R = pd.DataFrame(_dcc_daten(rng, n, d, a, b, float(rng.uniform(0.2, 0.7))), columns=_namen(d))
            fit = sl.dependence_dcc(R)
            z, Qb = np.asarray(fit["z"], dtype=float), np.asarray(fit["Qbar"], dtype=float)
            ll_fit = float(_dcc_loglik(z, Qb, fit["a"], fit["b"])[0])
            ll_grid = _dcc_loglik(z, Qb, pa, pb)
            i = int(np.argmax(ll_grid))
            # einseitig: verletzt nur, wenn ein Rasterpunkt besser ist als die Schätzung
            k.vergleiche("loglik", ll_fit, max(ll_fit, float(ll_grid[i])), kappa=kappa_kette(n),
                         fall=f"Startwert {s}, Reihe {nr}, a = {a}, b = {b}, n = {n}, bester Rasterpunkt "
                              f"({pa[i]}, {pb[i]}), Schätzung a = {fit['a']:.4g}, b = {fit['b']:.4g}")


# ---------------------------------------------------------------------------------------------------------------------
# Quantilsregression
# ---------------------------------------------------------------------------------------------------------------------

def _rho_summe(beta, y, X, tau):
    r = y - X @ np.asarray(beta, dtype=float)
    return float(np.sum(r * (tau - (r < 0))))


def _qr_daten(rng, n, p):
    X = rng.normal(size=(n, p))
    X[:, 0] = X[:, 0] * rng.uniform(0.5, 50.0) + rng.uniform(-10, 100)        # Einheit und Niveau verschieden
    y = 1.0 + X @ rng.normal(size=p) + rng.standard_t(4, n) * (1.0 + np.abs(X[:, 0]) / 30.0)
    return y, pd.DataFrame(X, columns=[f"x{i + 1}" for i in range(p)])


@eigenschaft(
    "D-10", gesetz="quantile_regression: die Lösung ist optimal, keine Störung der Koeffizienten senkt "
                   "Σ ρ_τ(y − Xβ) (und die Lösung ist nicht schlechter als die eines unabhängigen linearen "
                   "Programms).",
    quelle="Hilfe quantile_regression (exakte Lösung mit Optimalitätsnachweis); Koenker & Bassett 1978",
    felder={"zielwert": optimum(lambda v: float(v), c=C)},
    bausteine=["quantile_regression", "slk_abh_research.h:quantile_reg_core"])
def _(k):
    try:
        from scipy.optimize import linprog
    except Exception:  # noqa: BLE001
        linprog = None
    for s in k.startwerte(4, 16):
        rng = k.rng(s)
        for tau in (0.05, 0.25, 0.5, 0.9, 0.99):
            n, p = int(rng.integers(80, 400)), int(rng.integers(1, 4))
            y, X = _qr_daten(rng, n, p)
            b, _ = ruf(sl.quantile_regression, y, X=X, tau=tau)
            beta = np.asarray(b, dtype=float)
            XX = np.column_stack([np.ones(n), X.to_numpy()])
            f0 = _rho_summe(beta, y, XX, tau)
            fall = f"τ = {tau}, n = {n}, p = {p}, Startwert {s}"
            sk = np.abs(beta) + 1.0
            st = [beta + h * sk[i] * e for i in range(len(beta)) for h in (1e-9, 1e-6, 1e-3, 1e-1) for e in
                  (np.eye(len(beta))[i], -np.eye(len(beta))[i])]
            st += [beta + h * sk * rng.normal(size=len(beta)) for h in (1e-8, 1e-5, 1e-3, 1e-1) for _ in range(5)]
            fmin = min(_rho_summe(v, y, XX, tau) for v in st)
            k.vergleiche("zielwert", f0, min(f0, fmin), kappa=kappa_kette(n), fall=f"Störungen, {fall}")
            if linprog is not None:
                A = np.hstack([XX, np.eye(n), -np.eye(n)])
                c = np.concatenate([np.zeros(XX.shape[1]), tau * np.ones(n), (1 - tau) * np.ones(n)])
                res = linprog(c, A_eq=A, b_eq=y, bounds=[(None, None)] * XX.shape[1] + [(0, None)] * (2 * n),
                              method="highs")
                if res.status == 0:
                    fl = _rho_summe(res.x[:XX.shape[1]], y, XX, tau)
                    k.vergleiche("zielwert", f0, min(f0, fl), kappa=kappa_kette(n), fall=f"Vergleich mit LP, {fall}")


@eigenschaft(
    "D-11", gesetz="quantile_regression: y mal c > 0 gibt Koeffizienten mal c (Zielwert mal c, bei beliebiger "
                   "Einheit der Regressoren).",
    quelle="Koenker & Bassett 1978 (Äquivarianz)",
    felder={"zielwert": optimum(lambda v: float(v), c=C)}, bausteine=["quantile_regression"])
def _(k):
    for s in k.startwerte(4, 16):
        rng = k.rng(s)
        for tau in (0.1, 0.5, 0.95):
            n, p = int(rng.integers(80, 400)), int(rng.integers(1, 4))
            y, X = _qr_daten(rng, n, p)
            XX = np.column_stack([np.ones(n), X.to_numpy()])
            b1, _ = ruf(sl.quantile_regression, y, X=X, tau=tau)
            f1 = _rho_summe(np.asarray(b1, dtype=float), y, XX, tau)
            for c in (1e-3, 0.37, 7.0, 1e4):
                b2, _ = ruf(sl.quantile_regression, c * y, X=X, tau=tau)
                f2 = _rho_summe(np.asarray(b2, dtype=float), c * y, XX, tau)
                k.vergleiche("zielwert", c * f1, f2, kappa=kappa_kette(n),
                             fall=f"c = {c:g}, τ = {tau}, n = {n}, p = {p}, Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# Vine
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "D-12", gesetz="copula_vine_fit: d (d − 1) / 2 Paar-Copulas in d − 1 Bäumen (im Baum t genau d − t Paare), "
                   "auch mit Kürzung.",
    quelle="Hilfe copula_vine_fit",
    felder={"struktur": gleich()}, bausteine=["copula_vine_fit", "slc_abh_vine.cpp"])
def _(k):
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        for d in (2, 3, 4, 5, 6)[: k.anzahl(4, 5)]:
            R = _tabelle(rng, int(rng.integers(150, 300)), d, korrelation=float(rng.uniform(0.1, 0.6)), nu=5)
            for stru in (("rvine", "cvine", "dvine") if d > 2 else ("rvine",)):
                for trunc in (None, 1):
                    if trunc is not None and d < 3:
                        continue
                    v, _ = ruf(sl.copula_vine_fit, R, families=["gaussian", "clayton", "frank"], structure=stru,
                               truncation=trunc)
                    baum = np.asarray(v["pairs"]["tree"], dtype=int)
                    erg = np.array([len(baum), baum.max()] + [int((baum == t).sum()) for t in range(1, d)])
                    soll = np.array([d * (d - 1) // 2, d - 1] + [d - t for t in range(1, d)])
                    k.vergleiche("struktur", erg, soll, fall=f"d = {d}, {stru}, Kürzung {trunc}, Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# Krisenszenarien
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "D-13", gesetz="scenario_crisis: die Rendite je Anlage im Fenster ist Kurs am Ende / Kurs am Anfang − 1 "
                   "(in Prozent; Fenster = erste Zeile ab start bis letzte Zeile bis end), mit und ohne rebalance.",
    quelle="Hilfe scenario_crisis",
    felder={"rendite": toleranz(c=C, bezug="element")}, bausteine=["scenario_crisis"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = 900
        anl = ("A", "B", "C")
        df = kurse(rng, n, anl, drift=(-2e-3, 1.5e-3, 5e-4), vol=(0.02, 0.012, 0.008))
        tage = pd.to_datetime(df["date"])
        fenster = [(60, 200), (250, 330), (400, 640), (700, 860)]
        kr = pd.DataFrame({"crisis": [f"K{i}" for i in range(len(fenster))],
                           "start": [tage[a] for a, _ in fenster], "end": [tage[b] for _, b in fenster]})
        gepr = 0
        for reb in (False, True):
            r, _ = ruf(sl.scenario_crisis, df, {"A": 0.5, "B": 0.3, "C": 0.2}, crises=kr, rebalance=reb)
            k.pruefe(len(r) == len(fenster), "rendite", f"{len(r)} statt {len(fenster)} Krisen", f"Startwert {s}")
            for i, (a, b) in enumerate(fenster):
                for an in anl:
                    P = df[an].to_numpy(dtype=float)
                    soll = 100.0 * (P[b] / P[a] - 1.0)
                    if abs(soll) < 5.0:                 # Rendite nahe 0: relative Schranke ohne Aussage, nicht prüfen
                        continue
                    gepr += 1
                    k.vergleiche("rendite", float(r[an].iloc[i]), soll, kappa=2.0,
                                 fall=f"{an}, Fenster {i}, rebalance {reb}, Startwert {s}")
        k.pruefe(gepr >= 12, "rendite", f"nur {gepr} Renditen geprüft (Daten ohne große Bewegung)", f"Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# Störungstest und p-Wert
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "D-14", gesetz="Störungstest: Kurse relativ um 1e-13 gestört ändern Korrelationen und Abhängigkeitsmaße "
                   "(dependence_analysis, tail_dependence) höchstens um c·κ·1e-13, κ = kappa_schaetzer (mindestens "
                   "die Stabilitätsgrenze 1e-12).",
    quelle="Strategie 5.3 (Störungstest)",
    felder={"mass": toleranz(c=C, bezug="eins")}, bausteine=["dependence_analysis", "tail_dependence"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = int(rng.integers(600, 1000))
        d = _preise(rng, n, 3, korrelation=0.4)
        d2 = stoere_spalten(d, ["A", "B", "C"], rng)
        kap = kappa_schaetzer(d, spalten=["A", "B", "C"])
        kk = kappa_stoerung(kap, C) / (C * EPS)          # Schranke max(1e-12, C·κ·1e-13) als C·kk·eps
        for fr in ("day", "week"):
            a = sl.dependence_analysis(d, ["A", "B", "C"], dcc=False, copulas=False, B=0, frequency=fr, seed=1)
            b = sl.dependence_analysis(d2, ["A", "B", "C"], dcc=False, copulas=False, B=0, frequency=fr, seed=1)
            fall = f"{fr}, κ = {kap:.3g}, Startwert {s}"
            for nm in ("pearson", "spearman", "kendall"):
                k.vergleiche("mass", a["correlation"][nm], b["correlation"][nm], kappa=kk, fall=f"{nm}, {fall}")
            zahl = [c for c in a["pairs"].columns if c != "pair"]
            k.vergleiche("mass", a["pairs"][zahl], b["pairs"][zahl], kappa=kk, fall=f"Paartabelle, {fall}")
            zahl = [c for c in a["tail"].columns if c not in ("pair",)]
            k.vergleiche("mass", a["tail"][zahl], b["tail"][zahl], kappa=kk, fall=f"Tail-Tabelle, {fall}")
        for x, y in (("A", "B"), ("B", "C")):
            e1 = d[x].pct_change().to_numpy()[1:], d[y].pct_change().to_numpy()[1:]
            e2 = d2[x].pct_change().to_numpy()[1:], d2[y].pct_change().to_numpy()[1:]
            ta = sl.tail_dependence(*e1, q=(0.05, 0.1, 0.2))
            tb = sl.tail_dependence(*e2, q=(0.05, 0.1, 0.2))
            k.vergleiche("mass", ta, tb, kappa=kk, fall=f"tail_dependence {x}/{y}, κ = {kap:.3g}, Startwert {s}")


@eigenschaft(
    "D-15", gesetz="dependence_analysis: p = min(1, 2 (Anzahl + 1)/(B + 1)) (also nie 0 und ein ganzzahliges "
                   "Vielfaches von 2/(B + 1), höchstens 1).",
    quelle="Bündelplan B6, Abnahme (Sollwert E-DEP)",
    felder={"p": toleranz(1e-12, bezug="eins")}, bausteine=["dependence_analysis"])
def _(k):
    for s in k.startwerte(3, 12):
        rng = k.rng(s)
        n = 1500
        d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
        infl = 2 + np.cumsum(rng.normal(0, 0.05, n))
        e1, e2 = rng.normal(size=n), rng.normal(size=n)
        hoch, tief = float(rng.uniform(0.5, 0.95)), float(rng.uniform(-0.6, 0.2))
        rho = np.where(infl > np.median(infl), hoch, tief)
        d["stocks"] = 100 * np.exp(np.cumsum(0.01 * e1))
        d["bonds"] = 100 * np.exp(np.cumsum(0.005 * (rho * e1 + np.sqrt(1 - rho ** 2) * e2)))
        d["inflation"] = infl
        for B in (19, 49):
            da = sl.dependence_analysis(d, ["stocks", "bonds"], conditions="inflation", B=B, seed=s, dcc=False,
                                        copulas=False, frequency="day", n_regimes=2)
            df = da["differences"]
            for nm in ("p_pearson", "p_spearman"):
                for p in df[nm]:
                    p = float(p)
                    j = max(1.0, round(p * (B + 1) / 2.0))
                    k.vergleiche("p", p, min(1.0, 2.0 * j / (B + 1)), fall=f"{nm}, B = {B}, p = {p:.4g}, Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# Entropy Pooling und Szenario-Kennzahlen
# ---------------------------------------------------------------------------------------------------------------------

def _views(rng, R):
    """Machbare Annahmen auf der Tabelle R (Spalten A, B, C): Liste der Annahmen und, je Annahme, eine Prüffunktion
    q -> (Abweichung über der Erlaubnis, Bezugsgröße)."""
    mu, sd = R.mean(), R.std()
    mA = float(mu["A"] - rng.uniform(0.1, 0.5) * sd["A"])
    mB = float(mu["B"] + rng.uniform(0.0, 0.3) * sd["B"])
    vB = float(sd["B"] * rng.uniform(1.1, 1.4))
    thr = float(R["A"].quantile(0.15))
    pA = float(rng.uniform(0.2, 0.3))
    mC = float(mu["C"] + rng.uniform(0.1, 0.4) * sd["C"])
    X = R.to_numpy()
    a, b, c = X[:, 0], X[:, 1], X[:, 2]
    ind = (a < thr).astype(float)
    views = [sl.view_mean("A", mA), sl.view_mean("B", mB), sl.view_vol("B", vB),
             sl.view_prob(f"A < {thr!r}", pA), sl.view_mean("C", mC, op="<=")]
    pruef = [("Mittel A", lambda q: (abs(q @ a - mA), max(1.0, abs(mA)))),
             ("Mittel B", lambda q: (abs(q @ b - mB), max(1.0, abs(mB)))),
             ("Streuung B", lambda q: (abs(q @ (b - mB) ** 2 - vB ** 2), max(1.0, vB ** 2))),
             ("Wahrscheinlichkeit A", lambda q: (abs(q @ ind - pA), max(1.0, pA))),
             ("Mittel C höchstens", lambda q: (max(0.0, q @ c - mC), max(1.0, abs(mC))))]
    return views, pruef


@eigenschaft(
    "D-17", gesetz="scenario_entropy_pooling: q >= 0, Σ q = 1 und alle Annahmen (=, <=; Mittel, Streuung um das "
                   "festgesetzte Mittel, Wahrscheinlichkeit) sind innerhalb der Toleranz erfüllt.",
    quelle="Hilfe scenario_entropy_pooling (Genauigkeit 1e-8 bis 4e-8); Meucci 2008",
    felder={"q": toleranz(4e-8, bezug="eins")},
    bausteine=["scenario_entropy_pooling", "view_mean", "view_vol", "view_prob", "slc_por_scen.cpp"])
def _(k):
    for s in k.startwerte(4, 14):
        rng = k.rng(s)
        n = int(rng.integers(200, 600))
        R = _tabelle(rng, n, 3, korrelation=0.3, nu=6)
        views, pruef = _views(rng, R)
        ep, meld = ruf(sl.scenario_entropy_pooling, R, ["A", "B", "C"], views)
        q = np.asarray(ep["prob"], dtype=float)
        fall = f"n = {n}, Startwert {s}"
        k.pruefe(not meld, "q", f"Warnung: {meld[:1]}", fall)
        k.pruefe(float(q.min()) >= 0.0, "q", f"kleinstes q = {q.min():.3g}", fall)
        k.vergleiche("q", float(np.sum(q)), 1.0, fall=f"Summe, {fall}")
        for nm, f in pruef:
            ab, ref = f(q)
            k.vergleiche("q", ab / ref, 0.0, fall=f"{nm}, {fall}")


@eigenschaft(
    "D-18", gesetz="scenario_entropy_pooling ohne Annahmen gibt die Ausgangsverteilung q = p zurück (gleichverteilt "
                   "oder mit vorgegebenem prior, normiert).",
    quelle="Hilfe scenario_entropy_pooling (min KL-Abstand zu p)",
    felder={"q": toleranz(1e-12, bezug="eins")}, bausteine=["scenario_entropy_pooling"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = int(rng.integers(100, 700))
        R = _tabelle(rng, n, 3)
        ep, _ = ruf(sl.scenario_entropy_pooling, R, ["A", "B", "C"], [])
        k.vergleiche("q", np.asarray(ep["prob"], dtype=float), np.full(n, 1.0 / n), fall=f"gleich, n = {n}, "
                                                                                       f"Startwert {s}")
        p = rng.uniform(0.1, 5.0, n)
        ep, _ = ruf(sl.scenario_entropy_pooling, R, ["A", "B", "C"], [], prior=p)
        k.vergleiche("q", np.asarray(ep["prob"], dtype=float), p / p.sum(), fall=f"prior, n = {n}, Startwert {s}")


@eigenschaft(
    "D-19", gesetz="scenario_entropy_pooling: Vertauschung der Szenarien vertauscht q mit (auch mit ungleichem prior).",
    quelle="Strategie 5.2 (Vertauschung); Hilfe scenario_entropy_pooling (Genauigkeit)",
    felder={"q": toleranz(1e-10, bezug="eins")}, bausteine=["scenario_entropy_pooling"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = int(rng.integers(200, 500))
        R = _tabelle(rng, n, 3, korrelation=0.3, nu=6)
        views, _ = _views(rng, R)
        perm = rng.permutation(n)
        prior = rng.uniform(0.5, 2.0, n)
        for pr in (None, prior):
            a, _ = ruf(sl.scenario_entropy_pooling, R, ["A", "B", "C"], views, prior=pr)
            b, _ = ruf(sl.scenario_entropy_pooling, R.iloc[perm].reset_index(drop=True), ["A", "B", "C"], views,
                       prior=None if pr is None else pr[perm])
            k.vergleiche("q", np.asarray(a["prob"], dtype=float)[perm], np.asarray(b["prob"], dtype=float),
                         fall=f"{'gleicher' if pr is None else 'ungleicher'} prior, n = {n}, Startwert {s}")


@eigenschaft(
    "D-20", gesetz="scenario_risk: mit gleichen Wahrscheinlichkeiten ist die mittlere Portfoliorendite das Mittel "
                   "von Σ_i w_i X_ji.",
    quelle="Hilfe scenario_risk",
    felder={"mittel": toleranz(c=C, bezug="eins")}, bausteine=["scenario_risk"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = int(rng.integers(200, 800))
        d = int(rng.integers(2, 5))
        R = _tabelle(rng, n, d, korrelation=0.3, nu=6, mittel=float(rng.uniform(-0.3, 0.3)))
        w = {a: float(v) for a, v in zip(_namen(d), rng.uniform(0.1, 1.0, d))}
        quellen = [("Entropy Pooling ohne Annahmen", sl.scenario_entropy_pooling(R, _namen(d), [])),
                   ("scenario_copula", ruf(sl.scenario_copula, R, _namen(d), n=n, seed=s)[0])]
        for name, sc in quellen:
            p = np.asarray(sc["prob"], dtype=float)
            X = sc["scenarios"][_namen(d)].to_numpy(dtype=float)
            if not k.pruefe(bool(np.all(p == p[0])), "mittel", "Wahrscheinlichkeiten nicht gleich", name):
                continue
            terme = X * np.array([w[a] for a in _namen(d)])
            soll = math.fsum(terme.ravel().tolist()) / terme.shape[0]
            r, _ = ruf(sl.scenario_risk, sc, w)
            k.vergleiche("mittel", float(r["mean"]), soll, kappa=kappa_summe(terme.ravel()),
                         fall=f"{name}, n = {n}, d = {d}, Startwert {s}")
