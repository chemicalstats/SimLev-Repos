"""Eigenschaften von Forschung und Überanpassung: Probability of Backtest Overfitting, Sharpe-Funktionen (PSR, DSR,
MinTRL, Haircut, Test auf gleiche Sharpe Ratios), Parametersuche (Raster, Zufall, Plateau), Walk-Forward,
Reality Check und Signal-Analyse. Quellen: Hilfe der Funktionen, Strategie 5.2, Bündelplan (Abnahmen)."""
from __future__ import annotations

import copy
import itertools
import math
from collections import Counter

import numpy as np
import pandas as pd

import simlev as sl
from gemeinsam import (eigenschaft, gleich, gleichverteilt, handelstage, kurse, renditen, ruf, toleranz)

BUCHSTABE = "O"
GRUPPE = "Forschung und Überanpassung"

KAPPA_C = 16.0          # Vorfaktor c der Schranke c·κ·eps (Kette von Rundungen, Strategie 5.3)
P_KLEIN = 1e-6          # Chi-Quadrat-p-Wert, unter dem „gleichmäßig gezogen“ als verletzt gilt (gemeinsam.gleichverteilt)


# ---------------------------------------------------------------------------------------------------------------------
# Hilfen der Gruppe
# ---------------------------------------------------------------------------------------------------------------------

def _stuecke(rng, n, art):
    """Renditereihe der Länge n: normal, schief (Exponentialtöne) oder dickrandig (t mit 4 Freiheitsgraden)."""
    mu = rng.uniform(-0.0005, 0.002)
    if art == 0:
        return mu + 0.01 * rng.standard_normal(n)
    if art == 1:
        return mu + 0.01 * (rng.exponential(1.0, n) - 1.0)
    return mu + 0.006 * rng.standard_t(4, n)


_SUCHE: dict = {}


def _suche_vorlage():
    """Kleine echte Parametersuche (8 Punkte, Raster n x band); dient als Hülle, deren Renditen ersetzt werden."""
    if "ps" not in _SUCHE:
        rng = np.random.default_rng(20240617)
        d = kurse(rng, 400, ("A",))
        st = sl.create_strategy(A=sl.asset_config(asset_class="etf", trading="signal", signal_buy="buy",
                                                  signal_sell="sell"))
        ps, _ = ruf(sl.param_search, d, _builder(st), sl.param_space(n=[10, 20, 40, 80], band=[0, 1]),
                    burn_in=50, cores=1)
        _SUCHE["ps"] = ps
    return _SUCHE["ps"]


def _builder(st, n_fest=None):
    def b(p):
        n = n_fest if n_fest is not None else int(p["n"])
        return {"strategy": st, "signal": lambda df: sl.signal_sma(df["A"], n=n, band=p.get("band", 0))}
    return b


def _strategie():
    return sl.create_strategy(A=sl.asset_config(asset_class="etf", trading="signal", signal_buy="buy",
                                                signal_sell="sell"))


def _suche_mit(R, tage):
    """Hülle mit den Renditen R (Tage x 8) und den Handelstagen ``tage``."""
    ps = _suche_vorlage()
    q = copy.copy(ps)
    q["returns"] = pd.DataFrame(R, columns=[f"p{i + 1}" for i in range(R.shape[1])])
    q["dates"] = np.array(tage, dtype="datetime64[D]").astype(ps["dates"].dtype)
    return q


# ---------------------------------------------------------------------------------------------------------------------
# PBO
# ---------------------------------------------------------------------------------------------------------------------

_METRIKEN = ("sharpe", "sortino", "geometric", "mean")


def _pbo_daten(rng, S, kspalten, i):
    n = S * int(rng.integers(8, 20))
    R = renditen(rng, n, kspalten, mittel=rng.uniform(-1e-4, 5e-4, kspalten), vol=0.01, korrelation=0.2)
    if i % 3 == 2:                                     # identische Spalten: Gleichstand mit mittleren Rängen
        R[:, 1] = R[:, 0]
    return R


@eigenschaft(
    "O-01", gesetz="overfit_pbo: PBO liegt in [0, 1] und ist der Anteil der Aufteilungen mit λ ≤ 0; die Zahl der "
                   "Aufteilungen ist binom(S, S/2) (so viele Werte λ).",
    quelle="Hilfe overfit_pbo (CSCV); Bailey u. a. 2017",
    felder={"pbo": gleich(), "aufteilungen": gleich()}, bausteine=["overfit_pbo", "slk_ueb_research.h:pbo_cscv"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 12)):
        rng = k.rng(s)
        for S in (4, 6, 8) if k.kurz else (4, 6, 8, 10, 12):
            R = _pbo_daten(rng, S, int(rng.integers(3, 7)), i)
            m = _METRIKEN[(i + S) % 4]
            p, _ = ruf(sl.overfit_pbo, R, S=S, metric=m, frequency="day")
            fall = f"Startwert {s}, S = {S}, {m}, {R.shape[1]} Spalten"
            k.pruefe(0.0 <= p["pbo"] <= 1.0, "pbo", f"PBO {p['pbo']!r} außerhalb [0, 1]", fall)
            lam = np.asarray(p["lambda"], dtype=float)
            k.vergleiche("aufteilungen", [int(p["n_combos"]), len(lam)], [math.comb(S, S // 2)] * 2, fall=fall)
            k.vergleiche("pbo", float(p["pbo"]), float(np.mean(lam <= 0)), fall=fall + ", Anteil λ ≤ 0")


@eigenschaft(
    "O-02", gesetz="overfit_pbo: die Reihenfolge der Strategien (Spalten) ändert die PBO nicht.",
    quelle="Strategie 5.2 (Vertauschung)", felder={"pbo": gleich()}, bausteine=["overfit_pbo"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 12)):
        rng = k.rng(s)
        for S in (4, 6, 8):
            R = _pbo_daten(rng, S, int(rng.integers(3, 7)), i)
            m = _METRIKEN[(i + S) % 4]
            perm = rng.permutation(R.shape[1])
            a, _ = ruf(sl.overfit_pbo, R, S=S, metric=m, frequency="day")
            b, _ = ruf(sl.overfit_pbo, R[:, perm], S=S, metric=m, frequency="day")
            k.vergleiche("pbo", float(a["pbo"]), float(b["pbo"]), fall=f"Startwert {s}, S = {S}, {m}, Reihenfolge {perm.tolist()}")


# ---------------------------------------------------------------------------------------------------------------------
# Sharpe-Funktionen
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "O-03", gesetz="sharpe_probabilistic: Werte in [0, 1] und nicht steigend im Vergleichswert benchmark.",
    quelle="Hilfe sharpe_probabilistic (PSR = Φ(…))", felder={"psr": gleich()}, bausteine=["sharpe_probabilistic"])
def _(k):
    bm = np.arange(-3.0, 5.01, 0.25)
    for i, s in enumerate(k.startwerte(3, 12)):
        rng = k.rng(s)
        for art in (0, 1, 2):
            n = int(rng.integers(60, 600))
            r = _stuecke(rng, n, art)
            ppy = (12, 52, 252)[(i + art) % 3]
            v = np.array([ruf(sl.sharpe_probabilistic, r, benchmark=b, ppy=ppy)[0] for b in bm], dtype=float)
            fall = f"Startwert {s}, Verteilung {art}, n = {n}, ppy = {ppy}"
            k.pruefe(bool(np.all((v >= 0) & (v <= 1))), "psr", f"Wert außerhalb [0, 1]: {v.min()!r} .. {v.max()!r}", fall)
            bad = np.flatnonzero(np.diff(v) > 0)
            k.pruefe(bad.size == 0, "psr", f"steigt im Vergleichswert von {bm[bad[0]] if bad.size else 0} auf "
                     f"{bm[bad[0] + 1] if bad.size else 0}: {v[bad[0]] if bad.size else 0!r} -> "
                     f"{v[bad[0] + 1] if bad.size else 0!r}", fall)


@eigenschaft(
    "O-04", gesetz="sharpe_deflated: die DSR ist nicht größer als die PSR zum Vergleichswert 0 (das erwartete Maximum "
                   "ohne Können SR_0 ist nicht negativ).",
    quelle="Hilfe sharpe_deflated; Bailey & López de Prado 2014", felder={"dsr": gleich()},
    bausteine=["sharpe_deflated"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 12)):
        rng = k.rng(s)
        for j in range(4):
            kk = int(rng.integers(1, 9))
            n = int(rng.integers(120, 500))
            R = renditen(rng, n, kk, mittel=rng.uniform(-1e-4, 8e-4, kk), vol=0.01, korrelation=rng.uniform(0, 0.8))
            kw = dict(effective=bool(j % 2), expected_max=("exact", "bailey")[(j // 2) % 2], frequency="day")
            if j == 3:
                kw["n_trials"] = float(rng.integers(2, 200))
            d, _ = ruf(sl.sharpe_deflated, R, **kw)
            fall = f"Startwert {s}, {kk} Spalten, n = {n}, {kw}"
            k.pruefe(d["sr0"] >= 0, "dsr", f"SR_0 = {d['sr0']!r} ist negativ", fall)
            k.pruefe(d["dsr"] <= d["psr"], "dsr", f"DSR {d['dsr']!r} größer als PSR {d['psr']!r}", fall)


@eigenschaft(
    "O-05", gesetz="sharpe_min_track_record: eine höhere geforderte Wahrscheinlichkeit prob verlangt keine kürzere "
                   "Historie (needed_periods nicht fallend in prob).",
    quelle="Hilfe sharpe_min_track_record (MinTRL-Formel)", felder={"needed_periods": gleich()},
    bausteine=["sharpe_min_track_record"])
def _(k):
    probs = [0.5, 0.6, 0.75, 0.9, 0.95, 0.99, 0.999]
    for s in k.startwerte(3, 12):
        rng = k.rng(s)
        for art in (0, 1, 2):
            r = _stuecke(rng, int(rng.integers(100, 600)), art)
            for target in (0.0, float(rng.uniform(0, 1.5))):
                v = []
                for pr in probs:
                    out, _ = ruf(sl.sharpe_min_track_record, r, target=target, prob=pr, ppy=52)
                    v.append(float(out["needed_periods"]))
                bad = [j for j in range(len(v) - 1) if not v[j] <= v[j + 1]]
                k.pruefe(not bad, "needed_periods",
                         f"fällt von prob {probs[bad[0]] if bad else 0} auf {probs[bad[0] + 1] if bad else 0}: "
                         f"{v[bad[0]] if bad else 0!r} -> {v[bad[0] + 1] if bad else 0!r}",
                         f"Startwert {s}, Verteilung {art}, target {target:.3g}")


@eigenschaft(
    "O-06", gesetz="sharpe_haircut: die korrigierten p-Werte (Bonferroni, Holm, BHY) sind nicht kleiner als die rohen.",
    quelle="Hilfe sharpe_haircut; Harvey & Liu 2015", felder={"p_korrigiert": gleich()}, bausteine=["sharpe_haircut"])
def _(k):
    for i, s in enumerate(k.startwerte(3, 12)):
        rng = k.rng(s)
        for j in range(4):
            dist = ("t", "normal")[j % 2]
            kk = int(rng.integers(2, 13))
            if j < 2:
                n = int(rng.integers(150, 500))
                R = renditen(rng, n, kk, mittel=rng.uniform(-1e-4, 1e-3, kk), vol=0.01)
                nt = None if j == 0 else kk + int(rng.integers(1, 100))
                h, _ = ruf(sl.sharpe_haircut, R, n_tests=nt, frequency="day", distribution=dist)
                fall = f"Startwert {s}, Matrix {n} x {kk}, n_tests {nt}, {dist}"
            else:
                sr = rng.uniform(-0.5, 2.5, kk)
                nt = kk + int(rng.integers(0, 50))
                h, _ = ruf(sl.sharpe_haircut, list(sr), n_obs=int(rng.integers(60, 600)), n_tests=nt, ppy=52,
                           distribution=dist)
                fall = f"Startwert {s}, Vektor {kk} Sharpe Ratios, n_tests {nt}, {dist}"
            p = h["p"].to_numpy(dtype=float)
            for v in ("p_bonferroni", "p_holm", "p_bhy"):
                q = h[v].to_numpy(dtype=float)
                m = np.isfinite(p) & np.isfinite(q)
                bad = np.flatnonzero(m & (q < p))
                k.pruefe(bad.size == 0, "p_korrigiert",
                         f"{v} kleiner als der rohe p-Wert an Stelle {bad[0] if bad.size else 0}: "
                         f"{q[bad[0]] if bad.size else 0!r} gegen {p[bad[0]] if bad.size else 0!r}", fall)


@eigenschaft(
    "O-07", gesetz="sharpe_test: Vertauschung der beiden Strategien kehrt das Vorzeichen der Differenz um, der p-Wert "
                   "bleibt.",
    quelle="Strategie 5.2 (Vertauschung); Hilfe sharpe_test",
    felder={"differenz": toleranz(c=KAPPA_C, bezug="eins"), "p": toleranz(c=KAPPA_C, bezug="eins")},
    bausteine=["sharpe_test", "slk_ueb_research.h:sharpe_delta"])
def _(k):
    # Schranke c·κ·eps mit κ = Zahl der Perioden (Kette von Summen über die Perioden)
    for i, s in enumerate(k.startwerte(3, 12)):
        rng = k.rng(s)
        n = int(rng.integers(150, 700))
        R = renditen(rng, n, 2, mittel=rng.uniform(-1e-4, 8e-4, 2), vol=(0.01, 0.014), korrelation=0.4)
        x, y = R[:, 0], R[:, 1]
        for kw in ({}, {"kernel": "qs", "prewhiten": True}):
            a, _ = ruf(sl.sharpe_test, x, y, frequency="day", **kw)
            b, _ = ruf(sl.sharpe_test, y, x, frequency="day", **kw)
            fall = f"Startwert {s}, n = {n}, {kw}"
            k.vergleiche("differenz", float(a["difference"]), -float(b["difference"]), fall=fall, kappa=n)
            k.vergleiche("p", float(a["p_value"]), float(b["p_value"]), fall=fall, kappa=n)


@eigenschaft(
    "O-08", gesetz="sharpe_test: proportionale Reihen (y = c·x mit c > 0) geben den p-Wert 1.",
    quelle="Bündelplan B4, Abnahme (Sollwert E-SHARPE)",
    felder={"p": gleich()}, bausteine=["sharpe_test"])
def _(k):
    for s in k.startwerte(3, 12):
        rng = k.rng(s)
        x = renditen(rng, int(rng.integers(100, 400)), 1, mittel=5e-4, vol=0.01)[:, 0]
        for c in (2.0, 0.5, float(rng.uniform(0.1, 9))):
            for a_, b_, wer in ((x, c * x, "x, c·x"), (c * x, x, "c·x, x")):
                try:
                    r, _ = ruf(sl.sharpe_test, a_, b_, frequency="day")
                except Exception as ex:  # noqa: BLE001
                    k.verletzt("p", f"Abbruch statt p = 1: {str(ex)[:100]}", f"Startwert {s}, c = {c:.3g}, {wer}")
                    continue
                k.vergleiche("p", float(r["p_value"]), 1.0, fall=f"Startwert {s}, c = {c:.3g}, {wer}")


@eigenschaft(
    "O-09", gesetz="Die Sharpe-Funktionen (sharpe_probabilistic, sharpe_min_track_record, sharpe_test, sharpe_deflated, "
                   "sharpe_haircut) brechen bei einer Reihe mit Standardabweichung ≤ 1e-10 je Periode ab, bei Matrizen "
                   "ohne eine Spalte mit Schwankung.",
    quelle="Bündelplan B4 (Antwort zu KON-3: eine Schwelle für alle Sharpe-Funktionen)",
    felder={"abbruch": gleich()}, bausteine=["sharpe_*"])
def _(k):
    for s in k.startwerte(3, 12):
        rng = k.rng(s)
        n = int(rng.integers(100, 400))
        z = rng.standard_normal(n)
        z = (z - z.mean()) / z.std(ddof=1)
        normal = 0.01 * rng.standard_normal(n)
        for sd in (1e-11, 1e-14):
            r = 1e-3 + sd * z                                 # Geldmarkt mit fast festem Zins
            fall = f"Startwert {s}, sd = {sd:g}"
            k.bricht_ab("abbruch", sl.sharpe_probabilistic, r, fall=fall + ", sharpe_probabilistic")
            k.bricht_ab("abbruch", sl.sharpe_min_track_record, r, fall=fall + ", sharpe_min_track_record")
            k.bricht_ab("abbruch", sl.sharpe_test, r, normal, frequency="day", fall=fall + ", sharpe_test (x)")
            k.bricht_ab("abbruch", sl.sharpe_test, normal, r, frequency="day", fall=fall + ", sharpe_test (y)")
            M = np.column_stack([r, 1e-3 + sd * z[::-1]])
            k.bricht_ab("abbruch", sl.sharpe_deflated, M, frequency="day", fall=fall + ", sharpe_deflated (alle Spalten)")
            k.bricht_ab("abbruch", sl.sharpe_haircut, M, frequency="day", fall=fall + ", sharpe_haircut (alle Spalten)")


# ---------------------------------------------------------------------------------------------------------------------
# Parametersuche
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "O-10", gesetz="param_search mit Raster: jede Kombination der Rasterwerte kommt genau einmal vor, keine fehlt und "
                   "keine ist doppelt.",
    quelle="Hilfe param_search, param_space", felder={"punkte": gleich()}, bausteine=["param_search", "param_space"])
def _(k):
    st = _strategie()
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        d = kurse(rng, 260, ("A",))
        ns = sorted(int(v) for v in rng.choice(np.arange(5, 60), size=3, replace=False))
        sp = sl.param_space(n=ns, band=sl.param_range(0, 2, step=1), art=["a", "b"])
        ps, _ = ruf(sl.param_search, d, _builder(st), sp, burn_in=40, cores=1, keep_returns="none")
        r = ps["results"]
        ist = list(zip((int(v) for v in r["n"]), (float(v) for v in r["band"]), (str(v) for v in r["art"])))
        soll = list(itertools.product(ns, (0.0, 1.0, 2.0), ("a", "b")))
        fall = f"Startwert {s}, n = {ns}"
        k.vergleiche("punkte", [len(ist), len(set(ist))], [len(soll)] * 2, fall=fall + ", Anzahl und verschiedene")
        zaehl = Counter(ist)
        fehlt = [p for p in soll if zaehl[p] == 0]
        zuviel = [p for p, c in zaehl.items() if c > 1 or p not in set(soll)]
        k.pruefe(not fehlt and not zuviel, "punkte", f"fehlend {fehlt[:3]}, doppelt oder fremd {zuviel[:3]}", fall)


def _zufallsplan(ps):
    r = ps["results"]
    return r.drop(columns=[c for c in ("elapsed",) if c in r.columns])


@eigenschaft(
    "O-11", gesetz="param_search mit Zufallssuche (random und lhs): derselbe Startwert gibt dieselben Punkte und "
                   "Kennzahlen, unabhängig von cores und bei Wiederholung.",
    quelle="Kernvertrag (Zufall: Ergebnisse unabhängig von cores und Aufteilung)",
    felder={"ergebnisse": gleich(), "renditen": gleich()}, bausteine=["param_search", "slc_gzu_rng.cpp"])
def _(k):
    st = _strategie()
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        d = kurse(rng, 300, ("A",))
        sp = sl.param_space(n=sl.param_range(5, 80, integer=True), band=sl.param_range(0, 2))
        for m in ("random", "lhs"):
            def lauf(cores):
                return ruf(sl.param_search, d, _builder(st), sp, method=m, n=14, burn_in=40, seed=s, cores=cores)[0]
            a, b, c = lauf(1), lauf(2), lauf(1)
            fall = f"Startwert {s}, {m}"
            k.vergleiche("ergebnisse", _zufallsplan(a), _zufallsplan(b), fall=fall + ", cores 1 gegen 2")
            k.vergleiche("renditen", a["returns"], b["returns"], fall=fall + ", cores 1 gegen 2")
            k.vergleiche("ergebnisse", _zufallsplan(a), _zufallsplan(c), fall=fall + ", Wiederholung")


def _tabellenzeile_plateau(ps):
    """summary(ps)["best_plateau"] mit Kennzahlwert der Zielgröße."""
    return ps.summary()["best_plateau"]


@eigenschaft(
    "O-12", gesetz="Die Rangordnung der Plateaus (bestes Plateau in summary, param_plateau-Reihenfolge) ordnet bei "
                   "Gleichstand des Plateauwerts nach dem eigenen Wert des Punkts, auch wenn Werte unendlich sind.",
    quelle="Bündelplan B6, Abnahme (E-PARAM)",
    felder={"eigener_wert": gleich()}, bausteine=["param_plateau", "param_search", "slc_ueb_ps.cpp"])
def _(k):
    st = _strategie()
    for s in k.startwerte(3, 12):
        rng = k.rng(s)
        d = kurse(rng, 300, ("A",))
        # 2 x 2 Raster: jeder Punkt hat mit radius 1 alle vier Punkte als Nachbarn, alle Plateauwerte sind gleich
        ns = sorted(int(v) for v in rng.choice(np.arange(5, 60), size=2, replace=False))
        ps, _ = ruf(sl.param_search, d, _builder(st), sl.param_space(n=ns, band=[0, 1]), burn_in=40, cores=1)
        for variante in ("endlich", "unendlich", "minimieren"):
            q = copy.copy(ps)
            res = ps["results"].copy()
            obj = ps["objective"]
            i_gut = int(rng.integers(1, 4))                      # nicht die Zeile mit der kleinsten Nummer
            if variante == "endlich":
                res[obj] = rng.permutation([0.1, 0.2, 0.3, 0.4]).astype(float)
                res.loc[res.index[i_gut], obj] = 0.9
            elif variante == "unendlich":
                res[obj] = 0.5
                res.loc[res.index[i_gut], obj] = np.inf
            else:
                res[obj] = rng.permutation([0.1, 0.2, 0.3, 0.4]).astype(float)
                res.loc[res.index[i_gut], obj] = -0.9
                q["maximize"] = False
            q["results"] = res
            pl, _ = ruf(sl.param_plateau, q)
            pm = pl["plateau_mean"].to_numpy(dtype=float)
            kopf = np.flatnonzero(pm == np.max(pm)) if variante != "minimieren" else np.flatnonzero(pm == np.min(pm))
            if len(kopf) < 2:
                k.mangel("Plateauwerte nicht gleich: Voraussetzung des Falls fehlt")
            v = res[obj].to_numpy(dtype=float)
            soll = float(np.max(v[kopf]) if variante != "minimieren" else np.min(v[kopf]))
            best, _ = ruf(_tabellenzeile_plateau, q)
            with np.errstate(all="ignore"):
                k.vergleiche("eigener_wert", float(best[obj].iloc[0]), soll, fall=f"Startwert {s}, {variante}")


@eigenschaft(
    "O-13", gesetz="Ganzzahlige Dimensionen (param_range mit integer = TRUE) werden bei Zufallssuche und Latin "
                   "Hypercube gleichmäßig über ihre Werte gezogen, auch die Randwerte.",
    quelle="Bündelplan B6, Abnahme (E-PARAM)",
    felder={"haeufigkeit": gleich()}, bausteine=["param_range", "param_search"])
def _(k):
    # Die Rechnung gelingt nur in jedem 8. Punkt (nach dem Wert der stetigen Dimension): so bleibt der Lauf kurz, die
    # Versuchspläne (Spalten von results) sind davon unabhängig. Die stetige Dimension verhindert, dass doppelte Punkte
    # entfallen und die Ziehung dadurch gleichmäßiger wird.
    st = _strategie()
    d = kurse(np.random.default_rng(5), 150, ("A",))

    def b(p):
        if int(p["x"] * 1000) % 8 != 0:
            raise ValueError("nicht gerechnet")
        return _builder(st, 5)(p)

    stufen = {"a": 8, "e": 5}
    sp = sl.param_space(a=sl.param_range(1, 8, integer=True), e=sl.param_range(1, 5, integer=True),
                        x=sl.param_range(0, 1))
    zaehl = {(m, dim): np.zeros(w) for m in ("random", "lhs") for dim, w in stufen.items()}
    for s in k.startwerte(4, 12):
        for m in ("random", "lhs"):
            ps, _ = ruf(sl.param_search, d, b, sp, method=m, n=300, seed=s, cores=1, keep_returns="none")
            for dim, w in stufen.items():
                zaehl[(m, dim)] += np.bincount(ps["results"][dim].astype(int), minlength=w + 1)[1:w + 1]
    for (m, dim), z in zaehl.items():
        p = gleichverteilt(z)
        k.pruefe(p >= P_KLEIN, "haeufigkeit", f"Häufigkeit der Werte 1..{len(z)} nicht gleichmäßig (Chi-Quadrat p = "
                 f"{p:.2g}): {z.astype(int).tolist()}", f"{m}, Dimension {dim}")


@eigenschaft(
    "O-14", gesetz="param_plateau mit radius 0 gibt für jeden Punkt den Wert des Punkts selbst (Mittel und ungünstigster "
                   "Wert der Nachbarschaft gleich dem eigenen Wert).",
    quelle="Hilfe param_plateau (Nachbarn im Radius)", felder={"plateau": gleich()},
    bausteine=["param_plateau", "slc_ueb_ps.cpp:sl_ps_neighbours_grid"])
def _(k):
    st = _strategie()
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        d = kurse(rng, 260, ("A",))
        ns = sorted(int(v) for v in rng.choice(np.arange(5, 60), size=3, replace=False))
        ps, _ = ruf(sl.param_search, d, _builder(st), sl.param_space(n=ns, band=sl.param_range(0, 2, step=1)),
                    burn_in=40, cores=1)
        for metrik in (None, "cagr"):
            pl, _ = ruf(sl.param_plateau, ps, metric=metrik, radius=0)
            w = ps["results"][metrik or ps["objective"]].to_numpy(dtype=float)
            fall = f"Startwert {s}, Kennzahl {metrik or ps['objective']}"
            k.vergleiche("plateau", pl["plateau_mean"].to_numpy(dtype=float), w, fall=fall + ", Mittel")
            k.vergleiche("plateau", pl["plateau_min"].to_numpy(dtype=float), w, fall=fall + ", ungünstigster Wert")
            k.vergleiche("plateau", pl["value"].to_numpy(dtype=float), w, fall=fall + ", value")


# ---------------------------------------------------------------------------------------------------------------------
# Walk-Forward, Reality Check, Signal-Analyse
# ---------------------------------------------------------------------------------------------------------------------

_WF_FELDER = ("id", "is_metric", "oos_metric", "oos_rank", "oos_return", "oos_average")


@eigenschaft(
    "O-15", gesetz="overfit_walk_forward (Abschneidetest): Auswahl und Out-of-Sample-Rendite eines Testfensters, das "
                   "vor dem Ende der Daten endet, hängen nicht von späteren Daten ab (Daten danach weglassen oder "
                   "ändern gibt für dieses Fenster dieselben Werte).",
    quelle="Hilfe overfit_walk_forward; Strategie 5.2 (Abschneidetest)",
    felder={"fenster": gleich()}, bausteine=["overfit_walk_forward"])
def _(k):
    n = 2600
    tage = handelstage(n)
    for i, s in enumerate(k.startwerte(3, 12)):
        rng = k.rng(s)
        R = renditen(rng, n, 8, mittel=rng.uniform(-1e-4, 6e-4, 8), vol=0.01, korrelation=0.3)
        cut = int(rng.integers(int(0.6 * n), int(0.85 * n)))
        kw = dict(train=(2, 3)[i % 2], test=1, anchored=bool(i % 3 == 1), metric=_METRIKEN[i % 4],
                  select=("best", "plateau")[(i // 2) % 2])
        ganz, _ = ruf(sl.overfit_walk_forward, _suche_mit(R, tage), **kw)
        kurz, _ = ruf(sl.overfit_walk_forward, _suche_mit(R[:cut], tage[:cut]), **kw)
        R2 = R.copy()
        R2[cut:] = renditen(rng, n - cut, 8, mittel=rng.uniform(-1e-3, 1e-3, 8), vol=0.03, korrelation=0.6)
        geaendert, _ = ruf(sl.overfit_walk_forward, _suche_mit(R2, tage), **kw)
        fall = f"Startwert {s}, Schnitt Zeile {cut}, {kw}"
        wg, wk, wc = ganz["windows"], kurz["windows"], geaendert["windows"]
        letzter_tag = pd.Timestamp(tage[cut - 1])
        voll = wg[pd.to_datetime(wg["test_end"]) < letzter_tag]
        k.pruefe(len(voll) >= 2, "fenster", f"weniger als zwei vollständige Testfenster vor dem Schnitt ({len(voll)})", fall)
        for name, w in (("abgeschnitten", wk), ("geändert", wc)):
            m = voll.merge(w, on=["test_start", "test_end"], suffixes=("", "_b"))
            k.pruefe(len(m) == len(voll), "fenster", f"{name}: {len(voll) - len(m)} Fenster fehlen", fall)
            for f in _WF_FELDER:
                k.vergleiche("fenster", m[f].to_numpy(dtype=float), m[f + "_b"].to_numpy(dtype=float),
                             fall=f"{fall}, {name}, Feld {f}")


@eigenschaft(
    "O-16", gesetz="overfit_reality_check: alle p-Werte (Reality Check, SPA konsistent, untere und obere Variante) "
                   "liegen in [0, 1]; derselbe Startwert gibt dieselben p-Werte.",
    quelle="Hilfe overfit_reality_check; Kernvertrag (Zufall)", felder={"p": gleich()},
    bausteine=["overfit_reality_check"])
def _(k):
    namen = ("p_rc", "p_spa", "p_spa_lower", "p_spa_upper")
    for i, s in enumerate(k.startwerte(3, 12)):
        rng = k.rng(s)
        n = int(rng.integers(150, 500))
        kk = int(rng.integers(3, 9))
        R = renditen(rng, n, kk, mittel=0.0, vol=0.01, korrelation=0.2)
        R[:, int(rng.integers(0, kk))] += rng.choice([0.0, 0.002])
        bm = (None, 0.0001 * rng.standard_normal(n))[i % 2]
        a, _ = ruf(sl.overfit_reality_check, R, benchmark=bm, B=199, frequency="day", seed=s)
        b, _ = ruf(sl.overfit_reality_check, R, benchmark=bm, B=199, frequency="day", seed=s)
        fall = f"Startwert {s}, {n} x {kk}, benchmark {'Reihe' if bm is not None else None}"
        for nm in namen:
            k.pruefe(0.0 <= a[nm] <= 1.0, "p", f"{nm} = {a[nm]!r} außerhalb [0, 1]", fall)
        k.vergleiche("p", [float(a[nm]) for nm in namen], [float(b[nm]) for nm in namen], fall=fall + ", Wiederholung")


def _welch(x, y):
    nx, ny = len(x), len(y)
    vx, vy = np.var(x, ddof=1) / nx, np.var(y, ddof=1) / ny
    return (np.mean(x) - np.mean(y)) / math.sqrt(vx + vy)


def _tagesrenditen_t(x, zx, y, zy, alle, P, h):
    """t der Differenz der Mittel zweier Bereiche mit der Varianz der Differenz aus den Tagesrenditen (seit 1.7.1):
    Differenz = Summe der Tagesrenditen r_j mal W_j (einfache Renditen bis auf den Zinseszins), W_j = Summe der
    Gewichte 1 / n_x (Stichtage von x) und -1 / n_y (Stichtage von y), deren Horizont (Tage z + 1 ... z + h, z
    0-basierte Zeile des Stichtags; alle: Zeilen aller Stichtage) den Tag j enthält; Varianz = Summe W_j^2 (r_j - rq)^2 über die Tage in einem
    Horizont, rq deren mittlere Tagesrendite (Standardfehler 1B nach Hodrick 1992, auf die Differenz übertragen)."""
    r = np.r_[np.nan, P[1:] / P[:-1] - 1]
    W = np.zeros(len(P))
    drin = np.zeros(len(P), dtype=bool)
    for z0, g in [(a, 1.0 / len(x)) for a in zx] + [(a, -1.0 / len(y)) for a in zy]:
        W[z0 + 1:z0 + h + 1] += g
    for z0 in alle:
        drin[z0 + 1:z0 + h + 1] = True
    rq = r[drin].mean()
    return (x.mean() - y.mean()) / math.sqrt(float(np.sum(W[drin] ** 2 * (r[drin] - rq) ** 2)))



@eigenschaft(
    "O-17", gesetz="signal_analysis: der t-Wert des Spreads (oberster gegen unterster Bereich) ist bei nicht "
                   "überlappenden Vorwärtsrenditen (step ≥ horizon) der Welch-t-Wert und bei überlappenden "
                   "(step < horizon) seit 1.7.1 der t-Wert mit der Varianz der Differenz aus den Tagesrenditen: "
                   "Summe W_j^2 (r_j - Mittel)^2 über die Tage in einem Horizont, W_j = Summe der Gewichte 1/n "
                   "(oberster Bereich) bzw. -1/n (unterster) der Stichtage, deren Horizont den Tag j enthält "
                   "(Hodrick 1992, Form 1B, auf die Differenz übertragen).",
    quelle="Bündelplan B6, Abnahme (Sollwert E-SIGAN)",
    felder={"t": toleranz(1e-10, bezug="eins")}, bausteine=["signal_analysis", "slc_ind_ana.cpp"])
def _(k):
    for s in k.startwerte(3, 12):
        rng = k.rng(s)
        n = int(rng.integers(500, 900))
        d = kurse(rng, n, ("A",), drift=3e-4)
        P = d["A"].to_numpy()
        h = 10
        fwd = np.full(n, np.nan)
        fwd[:-h] = P[h:] / P[:-h] - 1
        d["s"] = rng.standard_normal(n) + 40.0 * np.nan_to_num(fwd)    # Signal mit Vorwissen: Spread ungleich 0
        for step in (h, 5, 1):
            a, _ = ruf(sl.signal_analysis, d, "s", "A", horizon=h, step=step, bins=3)
            dat = a["data"]
            b = dat["bin"].cat.codes.to_numpy() if hasattr(dat["bin"], "cat") else pd.factorize(dat["bin"])[0]
            f = dat["forward"].to_numpy(dtype=float)
            lo, hi = b.min(), b.max()
            x, y = f[b == hi], f[b == lo]
            zeile = pd.Index(d["date"]).get_indexer(dat["date"])          # 0-basierte Zeile des Stichtags
            fall = f"Startwert {s}, n = {n}, horizon {h}, step {step}"
            if step >= h:
                soll = _welch(x, y)
            else:
                soll = _tagesrenditen_t(x, zeile[b == hi], y, zeile[b == lo], zeile, P, h)
            k.vergleiche("t", float(a["spread"]["t"]), float(soll), fall=fall)
