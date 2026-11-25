"""Eigenschaften der Gruppe Bootstrap und Modelle: Startwert und Reproduzierbarkeit, Unabhängigkeit von cores und
chunk_size, Herkunft der gezogenen Renditen, Blocklänge, Verfahren reset, ms_garch, evt, Länder-Bootstrap, Studie,
Wahrscheinlichkeiten, Kindprozesse, Störungstest der GARCH-Schätzung, Rückrechnung (hybrid_weight) und Stichprobe ohne
Zurücklegen. Quellen: Hilfe der Funktionen, Kernvertrag, Strategie 5.2/5.3, Bündelplan (Abnahmen).

Drei Eigenschaften brauchen Größen, die die öffentlichen Funktionen nicht ausgeben, und lesen sie über die Hilfen des
Bootstrap-Moduls (``_prepare_ms_info``, ``_prepare_regime_info``, ``_fit_garch11``): G-07 (Modellvarianz), G-14
(rollierende Volatilität) und G-15 (geschätzte Parameter). Das ist unten an der Stelle vermerkt."""
from __future__ import annotations

import importlib
import math
import os
import pickle

import numpy as np
import pandas as pd

import simlev as sl
from gemeinsam import (EPS, eigenschaft, gleich, kappa_kette, kappa_schaetzer, mc_schranke, optimum, renditen, ruf,
                       still, stoere, toleranz)

BUCHSTABE = "G"
GRUPPE = "Bootstrap und Modelle"


# ---------------------------------------------------------------------------------------------------------------------
# Hilfen der Gruppe
# ---------------------------------------------------------------------------------------------------------------------

def _bm():
    """Das Modul simlev.bootstrap (der Name ``simlev.bootstrap`` zeigt auf die Funktion)."""
    return importlib.import_module("simlev.bootstrap")


def _daten(rng, n, namen=("a", "b"), *, mittel=3e-4, vol=0.01, korrelation=0.3):
    """Brutto-Renditen (1 + einfache Rendite) als DataFrame, eine Spalte je Index."""
    r = renditen(rng, n, len(namen), mittel=mittel, vol=vol, korrelation=korrelation)
    return pd.DataFrame(1.0 + r, columns=list(namen))


def _daten_garch(rng, n, namen=("a", "b")):
    """Brutto-Renditen mit Schwankungsclustern (GARCH(1,1) im ersten Index, die übrigen mit eigenem Rauschen
    gekoppelt), damit die GARCH-Schätzung eine innere Lösung findet."""
    e = np.empty(n)
    h = 1e-4
    for i in range(n):
        e[i] = 4e-4 + math.sqrt(h) * rng.standard_normal()
        h = 2e-6 + 0.09 * (e[i] - 4e-4) ** 2 + 0.88 * h
    out = {namen[0]: 1.0 + e}
    for x in namen[1:]:
        out[x] = (1.0 + e) * (1.0 + rng.normal(0, 0.004, n))
    return pd.DataFrame(out)


def _cfg(namen=("a", "b"), **kw):
    return sl.bootstrap_config({x: x for x in namen}, **kw)


def _boot(d, cfg, methode="raw", n=20, **kw):
    kw.setdefault("seed", 1)
    kw.setdefault("cores", 1)
    kw.setdefault("progress", False)
    r, _ = ruf(sl.bootstrap, d, cfg, method=methode, n=n, **kw)
    return r


def _pfade(b):
    """Pfade als Liste von Matrizen (Spalten in der Reihenfolge der Konfiguration)."""
    return [np.asarray(p, dtype=float) for p in b["paths"]]


def _laender(rng, namen=("de", "us", "jp"), jahre=40):
    """Länder mit jährlichen Kursniveaus (Aktien, Anleihen); je Land eigene Spanne, damit die Zeilen eindeutig sind."""
    out = {}
    for i, nm in enumerate(namen):
        out[nm] = pd.DataFrame({
            "date": pd.date_range("1950-12-31", periods=jahre, freq="YE"),
            "aktien": 100 * np.cumprod(np.exp(rng.normal(0.03 + 0.02 * i, 0.15 + 0.05 * i, jahre))),
            "anleihen": 100 * np.cumprod(np.exp(rng.normal(0.01 + 0.01 * i, 0.04 + 0.02 * i, jahre)))})
    return out


def _pooled(l, n, seed, **kw):
    r, _ = ruf(sl.bootstrap_pooled, l, ["aktien", "anleihen"], n=n, years=kw.pop("years", 10), seed=seed, **kw)
    return r


def _strategien():
    a = sl.create_strategy(a=sl.asset_config(asset_class="etf"))
    b = sl.create_strategy(a=sl.asset_config(share=0.6, asset_class="etf"), b=sl.asset_config(share=0.4,
                                                                                             asset_class="etf"))
    return a, b


def _preise(rng, n):
    d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
    d["a"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
    d["b"] = 100 * np.cumprod(1 + rng.normal(1e-4, 0.004, n))
    return d


def _studie(d, cfg, strategien, n, **kw):
    kw.setdefault("seed", 1)
    kw.setdefault("cores", 1)
    kw.setdefault("progress", False)
    kw.setdefault("path_length", 250)
    kw.setdefault("params", {"L": 30})
    r, _ = ruf(sl.bootstrap_study, d, cfg, kw.pop("method", "stationary"), n, strategies=strategien, **kw)
    return r


def _abbruch(f, *a, **kw):
    """Text der Ausnahme, mit der f(*a, **kw) abbricht; None, wenn kein Abbruch."""
    try:
        with still():
            f(*a, **kw)
    except Exception as ex:  # noqa: BLE001
        return str(ex)
    return None


def _im_kind(f):
    """f() in einem Kindprozess (fork) ausführen; Ergebnis über eine Röhre zurück (pickle)."""
    r, w = os.pipe()
    pid = os.fork()
    if pid == 0:
        try:
            os.close(r)
            try:
                with still():
                    out = f()
            except BaseException as ex:  # noqa: BLE001
                out = ("Fehler", repr(ex))
            with os.fdopen(w, "wb") as fo:
                fo.write(pickle.dumps(out))
        finally:
            os._exit(0)
    os.close(w)
    with os.fdopen(r, "rb") as fi:
        data = fi.read()
    os.waitpid(pid, 0)
    return pickle.loads(data)


# ---------------------------------------------------------------------------------------------------------------------
# Zufall und Unabhängigkeit
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "G-01", gesetz="Derselbe Startwert gibt dieselben Pfade (bootstrap und bootstrap_pooled; auch über simlev_seed "
                   "und ohne seed-Argument).",
    quelle="Kernvertrag (Zufall über seed und simlev_seed)", gilt="heute",
    felder={"paths": gleich(), "weights": gleich(), "seed": gleich(), "returns": gleich(), "countries": gleich()},
    bausteine=["bootstrap", "bootstrap_pooled", "simlev_seed", "slc_rng.cpp"])
def _(k):
    methoden = ["raw", "stationary", "garch", "ms_garch", "reset"]
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        d = _daten_garch(rng, 400)
        cfg = _cfg()
        for m in methoden:
            p = {"ms_garch_model": "sGARCH"} if m == "ms_garch" else {}
            a = _boot(d, cfg, m, 8, seed=s, params=p)
            b = _boot(d, cfg, m, 8, seed=s, params=p)
            f = f"Startwert {s}, {m}, seed"
            k.vergleiche("paths", _pfade(a), _pfade(b), fall=f)
            k.vergleiche("weights", a["weights"], b["weights"], fall=f)
            k.vergleiche("seed", a["seed"], b["seed"], fall=f)
            c = _boot(d, cfg, m, 8, seed=s + 1, params=p)
            k.pruefe(not all(np.array_equal(x, y) for x, y in zip(_pfade(a), _pfade(c))), "paths",
                     "anderer Startwert gibt dieselben Pfade (Gesetz träfe nichts)", f)
        for m in ("raw", "stationary"):
            sl.simlev_seed(s)
            a = _boot(d, cfg, m, 8, seed=None)
            sl.simlev_seed(s)
            b = _boot(d, cfg, m, 8, seed=None)
            f = f"Startwert {s}, {m}, simlev_seed"
            k.vergleiche("paths", _pfade(a), _pfade(b), fall=f)
            k.vergleiche("seed", a["seed"], b["seed"], fall=f)
        l = _laender(rng)
        a, b = _pooled(l, 12, s, L=4), _pooled(l, 12, s, L=4)
        k.vergleiche("returns", a["returns"], b["returns"], fall=f"Startwert {s}, pooled")
        k.vergleiche("countries", a["countries"], b["countries"], fall=f"Startwert {s}, pooled")
        sl.simlev_seed(s)
        a = _pooled(l, 12, None, L=4)
        sl.simlev_seed(s)
        b = _pooled(l, 12, None, L=4)
        k.vergleiche("returns", a["returns"], b["returns"], fall=f"Startwert {s}, pooled, simlev_seed")
    sl.simlev_seed(None)


@eigenschaft(
    "G-02", gesetz="Das Ergebnis hängt nicht von cores und chunk_size ab (Pfade, Gewichte, Kennzahlen der Studie).",
    quelle="Kernvertrag (Ergebnisse unabhängig von cores und der Aufteilung)", gilt="heute",
    felder={"paths": gleich(), "weights": gleich(), "results": gleich()},
    bausteine=["bootstrap", "bootstrap_study"])
def _(k):
    a_, b_ = _strategien()
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        d = _daten_garch(rng, 400)
        cfg = _cfg()
        for m, p in (("stationary", {"L": 20}), ("garch", {}), ("ms_garch", {"ms_garch_model": "sGARCH"})):
            a = _boot(d, cfg, m, 10, seed=s, cores=1, params=p)
            b = _boot(d, cfg, m, 10, seed=s, cores=2, params=p)
            f = f"Startwert {s}, {m}, cores 1 gegen 2"
            k.vergleiche("paths", _pfade(a), _pfade(b), fall=f)
            k.vergleiche("weights", a["weights"], b["weights"], fall=f)
        pr = _preise(rng, 500)
        cp = _cfg(input="prices")
        st = {"s1": a_, "s2": b_}
        x = _studie(pr, cp, st, 11, seed=s, cores=1, chunk_size=3)
        for nm, kw in (("chunk_size 7", dict(cores=1, chunk_size=7)), ("cores 2", dict(cores=2, chunk_size=3)),
                       ("cores 2, chunk_size 2", dict(cores=2, chunk_size=2))):
            y = _studie(pr, cp, st, 11, seed=s, **kw)
            k.vergleiche("results", x["results"], y["results"], fall=f"Startwert {s}, Studie, chunk_size 3 gegen {nm}")
        k.pruefe(len(x["results"]) == 22, "results", f"Studie hat {len(x['results'])} statt 22 Zeilen",
                 f"Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# Herkunft und Gestalt der Pfade
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "G-03", gesetz="Block-Bootstrap: jede gezogene Rendite (Zeile aller Indizes) stammt aus den Daten.",
    quelle="Hilfe bootstrap (Blöcke aus der Historie)", gilt="heute",
    felder={"zeile": toleranz(c=4)},
    bausteine=["bootstrap", "slc_bootpath.cpp:sl_boot_path"])
def _(k):
    # Der Pfad enthält Kursniveaus (Start 100), die Rendite ist der Quotient zweier Niveaus: höchstens zwei
    # Rundungen (Produkt, Quotient) je Zeile, also κ = 2 (kappa_kette(2)) und c = 4 (Reserve für den Zeilenvergleich).
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = 400
        d = _daten(rng, n)
        cfg = _cfg()
        R = d.to_numpy()
        o = np.argsort(R[:, 0])
        sortiert = R[o, 0]
        for m, p in (("raw", {}), ("block", {"block_length": 12}), ("circular", {"block_length": 12}),
                     ("stationary", {"L": 12})):
            b = _boot(d, cfg, m, 6, seed=s, params=p, path_length=700)
            for P in _pfade(b):
                g = P[1:, :] / P[:-1, :]
                i = np.clip(np.searchsorted(sortiert, g[:, 0]), 1, n - 1)
                nah = np.where(np.abs(sortiert[i - 1] - g[:, 0]) <= np.abs(sortiert[i] - g[:, 0]), i - 1, i)
                k.vergleiche("zeile", g, R[o[nah], :], fall=f"Startwert {s}, {m}", kappa=kappa_kette(2))


@eigenschaft(
    "G-04", gesetz="bootstrap_data: Spalten heißen wie die Pfade (Indizes, Hebelprodukte, Zusatzreihen), Zeilen folgen "
                   "dem Kalender der Daten (dates bzw. ab start die Abstände der Handelstage der Daten, ohne Datum "
                   "Montag bis Freitag), Werte sind die Pfadwerte.",
    quelle="Hilfe bootstrap_data; Antwort zu KAL-10 (Kalender der Daten)", gilt="heute",
    felder={"spalten": gleich(), "datum": gleich(), "werte": gleich()},
    bausteine=["bootstrap_data"])
def _(k):
    import datetime as dt
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = 250
        d = _daten(rng, n)
        d["zins"] = 2.0
        cfg = sl.bootstrap_config({"a": "a", "b": "b"}, letfs=[{"base": "a", "leverage": 2, "finance": "zins"}],
                                  aux={"zins": "zins"})
        b = _boot(d, cfg, "stationary", 4, seed=s, params={"L": 10}, path_length=100)
        namen = list(np.asarray(b["paths"][0].columns, dtype=object)) if hasattr(b["paths"][0], "columns") else None
        k.pruefe(namen is not None and len(namen) >= 4, "spalten", "Pfade ohne Spaltennamen")
        tage = [dt.date(2020, 1, 1) + dt.timedelta(days=int(i)) for i in np.cumsum(rng.integers(1, 4, 101))]
        for i in (1, 3):
            x, _ = ruf(sl.bootstrap_data, b, i=i, dates=tage)
            f = f"Startwert {s}, Pfad {i}, dates"
            k.vergleiche("spalten", ["date"] + namen, list(x.columns), fall=f)
            k.vergleiche("datum", [pd.Timestamp(v).date() for v in x["date"]], tage, fall=f)
            k.vergleiche("werte", x[namen].to_numpy(dtype=float), np.asarray(b["paths"][i - 1], dtype=float), fall=f)
            y, _ = ruf(sl.bootstrap_data, b, i=i, start="2030-02-27")
            # Daten ohne Datum: Montag bis Freitag ab start (seit 1.6.7; mit Datum die Abstände der Tage der Daten)
            soll, t0 = [], dt.date(2030, 2, 27)
            while len(soll) < 101:
                if t0.weekday() < 5:
                    soll.append(t0)
                t0 += dt.timedelta(days=1)
            k.vergleiche("datum", [pd.Timestamp(v).date() for v in y["date"]], soll,
                         fall=f"Startwert {s}, Pfad {i}, start")


@eigenschaft(
    "G-05", gesetz="bootstrap_block_length: Renditen mal eine Konstante ändern die Blocklänge nicht (alle "
                   "Transformationen, stationär und zirkulär).",
    quelle="Politis & White 2004 (Blocklänge aus Autokorrelationen); Strategie 5.2 (Skalierung)", gilt="heute",
    felder={"laenge": toleranz(c=16)},
    bausteine=["bootstrap_block_length"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = 2000
        e = rng.standard_normal((n, 2))
        x = np.empty((n, 2))
        x[0] = e[0]
        for t in range(1, n):
            x[t] = 0.45 * x[t - 1] + e[t]
        x = 0.01 * x
        for tr in ("none", "abs", "squared"):
            a, _ = ruf(sl.bootstrap_block_length, x, transform=tr)
            k.pruefe(float(np.max(np.asarray(a, dtype=float))) > 1.0, "laenge",
                     "Blocklänge 1: Gesetz träfe nichts", f"Startwert {s}, {tr}")
            for c in (0.001, 3.7, 1e4):
                b, _ = ruf(sl.bootstrap_block_length, x * c, transform=tr)
                k.vergleiche("laenge", a, b, fall=f"Startwert {s}, {tr}, c = {c:g}", kappa=kappa_kette(n))


# ---------------------------------------------------------------------------------------------------------------------
# Verfahren: reset, ms_garch, evt
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "G-06", gesetz="Verfahren reset: die Pfade behalten die Drift der Daten (mittleres Log-Wachstum je Schritt im "
                   "Monte-Carlo-Fehler gleich dem der Daten).",
    quelle="Bündelplan B2, Abnahme (E-RESET)",
    gilt="erwartet", verweis="bekannte Verzerrung der Pfaddrift (der Datenanfang wiegt zu schwer, je Datensatz bis etwa 8 "
                             "Standardfehler); Klärung in Phase 5",
    felder={"drift": toleranz(c=1)},
    bausteine=["bootstrap", "slc_boot.cpp:sl_boot_reset"])
def _(k):
    # Die Schranke ist der Monte-Carlo-Fehler z · sd / √n der Pfadmittel (mc_schranke, z = 5), keine feste Zahl; die
    # Feldart toleranz(c=1) mit κ = Schranke / eps nimmt sie auf.
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = 500
        d = _daten(rng, n, ("a",), mittel=2e-3, vol=0.01)
        cfg = _cfg(("a",))
        soll = float(np.mean(np.log(d["a"].to_numpy())))
        b = _boot(d, cfg, "reset", 200 if k.kurz else 400, seed=s)
        g = np.array([math.log(P[-1, 0] / P[0, 0]) / (P.shape[0] - 1) for P in _pfade(b)])
        sch = mc_schranke(float(np.std(g, ddof=1)), len(g), z=5.0)
        k.pruefe(abs(soll) > 3 * sch, "drift", "Drift nicht mindestens das Dreifache der Monte-Carlo-Schranke", f"Startwert {s}")
        k.vergleiche("drift", float(np.mean(g)), soll, fall=f"Startwert {s}, Schranke {sch:.2g}",
                     kappa=sch / EPS / max(abs(soll), abs(float(np.mean(g)))))


@eigenschaft(
    "G-07", gesetz="ms_garch: die simulierte Varianz trifft die Modellvarianz (aus der stationären Verteilung der "
                   "geschätzten Regimekette) innerhalb des Monte-Carlo-Fehlers.",
    quelle="Bündelplan B2, Abnahme (G-1)",
    felder={"varianz": toleranz(c=1)},
    bausteine=["bootstrap", "slc_msgarch.cpp", "slc_boot.cpp:sl_boot_ms_garch"])
def _(k):
    # Modellvarianz (Haas, Mittnik, Paolella 2004: Varianzpfade aller Regime laufen parallel, Mittelwert 0, Regimekette
    # exogen, z symmetrisch mit E z^2 = 1): q[j, k] = E[h_k 1(s = j)] erfüllt q[:, k] = (I − β_k P')^-1 (ω_k π + a_k P' d)
    # mit d_j = q[j, j] und a_k = α_k + γ_k / 2; mit r_k = (I − β_k P)^-1 e_k folgt d = c + A d, c_k = ω_k r_k' π,
    # A[k, :] = a_k (P r_k)', und V = E[ε²] = Σ d_j. (Die Näherung V = Σ π ω/(1 − β) / (1 − Σ π a/(1 − β)) gilt nur bei
    # unabhängigen Regimen; bei beharrenden Regimen liegt die exakte Varianz darüber, in einer unabhängigen Simulation
    # mit P(bleiben) 0,99/0,98 um 3,8 %.) π ist die stationäre Verteilung der geschätzten Übergangsmatrix. Geschätzt wird
    # mit der Hilfe des Bootstrap-Moduls (die öffentlichen Funktionen geben die Parameter nicht aus). Schranke:
    # Monte-Carlo-Fehler der Pfadmittel (z = 5), nach 300 Zeilen Einlauf.
    bm = _bm()
    modelle = ["sGARCH"] if k.kurz else ["sGARCH", "gjrGARCH"]
    for s in k.startwerte(2, 5):
        rng = k.rng(s)
        n = 1500
        h = np.where((np.arange(n) // 150) % 2 == 0, 0.006, 0.016)
        d = pd.DataFrame({"a": 1.0 + rng.standard_normal(n) * h})
        cfg = _cfg(("a",))
        for gm in modelle:
            with still():
                info = bm._prepare_ms_info(d.to_numpy(), cfg, 1, 2, gm, False, False, 1)
            P = np.asarray(info["trans"], dtype=float)
            w, v = np.linalg.eig(P.T)
            pi = np.real(v[:, np.argmax(np.real(w))])
            pi = pi / pi.sum()
            om, al, be, ga = (np.asarray(info[x], dtype=float) for x in ("omega", "alpha", "beta", "gamma"))
            a = al + ga / 2
            K = len(om)
            A = np.zeros((K, K)); c = np.zeros(K)
            for j in range(K):
                r = np.linalg.solve(np.eye(K) - be[j] * P, np.eye(K)[:, j])
                c[j] = om[j] * float(r @ pi); A[j, :] = a[j] * (P @ r)
            modell = float(np.sum(np.linalg.solve(np.eye(K) - A, c)))
            b = _boot(d, cfg, "ms_garch", 150 if k.kurz else 400, seed=s, params={"ms_garch_model": gm})
            m = []
            for Pf in _pfade(b):
                r = Pf[1:, 0] / Pf[:-1, 0] - 1.0
                m.append(float(np.mean(r[300:] ** 2)))
            m = np.array(m)
            sch = mc_schranke(float(np.std(m, ddof=1)), len(m), z=5.0)
            k.vergleiche("varianz", float(np.mean(m)), modell, fall=f"Startwert {s}, {gm}, Schranke {sch:.2g}",
                         kappa=sch / EPS / max(abs(modell), float(np.mean(m))))


@eigenschaft(
    "G-08", gesetz="GPD-Schätzung mit lauter gleichen Überschreitungen bricht ab (klar, mit Meldung).",
    quelle="Bündelplan B2, Abnahme (KON-6)",
    felder={"abbruch": gleich()},
    bausteine=["bootstrap", "slc_bst.cpp:fit_tail_"])
def _(k):
    # Zeilen unter der Schwelle (Quantil tail_prob) sind alle gleich: Überschreitungen thr − x gleich.
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        for n, nl in ((1000, 50), (500, 25)):      # ≥ 30 Überschreitungen (ML-Stufe) bzw. 20 bis 29 (Momente)
            x = np.sort(np.clip(rng.normal(3e-4, 0.008, n), -0.02, None))
            x[:nl] = -0.03
            x[nl] = -0.0165
            x = rng.permutation(x)
            d = pd.DataFrame({"a": 1.0 + x})
            thr = np.quantile(d["a"].to_numpy(), 0.05)
            exc = thr - d["a"].to_numpy()[d["a"].to_numpy() < thr]
            k.pruefe(exc.size >= 20 and np.ptp(exc) == 0, "abbruch", "Überschreitungen nicht gleich: Fall trifft nichts",
                     f"Startwert {s}, n {n}")
            k.bricht_ab("abbruch", sl.bootstrap, d, _cfg(("a",)), method="evt", n=3, seed=s, cores=1, progress=False,
                        params={"both_tails": False}, fall=f"Startwert {s}, n {n}, {exc.size} gleiche Überschreitungen")


@eigenschaft(
    "G-09", gesetz="Verfahren evt bei zu kurzer Reihe (weniger als 5 Werte jenseits der Schwelle) bricht mit Rat ab "
                   "(größeres tail_prob oder method = \"raw\").",
    quelle="Bündelplan B2, Abnahme (E-EVT)",
    felder={"abbruch": gleich()},
    bausteine=["bootstrap", "slc_boot.cpp:sl_boot_evt"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        for n in (60, 80):                        # 60 Monatsrenditen: 3 Werte je Rand bei tail_prob 0,05
            d = _daten(rng, n, ("a",), vol=0.04)
            msg = _abbruch(sl.bootstrap, d, _cfg(("a",)), method="evt", n=3, seed=s, cores=1, progress=False)
            k.pruefe(msg is not None, "abbruch", "kein Abbruch bei zu kurzer Reihe", f"Startwert {s}, n {n}")
            if msg is not None:
                k.pruefe("tail_prob" in msg or "raw" in msg, "abbruch", f"Abbruch ohne Rat: {msg[:100]}",
                         f"Startwert {s}, n {n}")
        d = _daten(rng, 400, ("a",), vol=0.04)    # lange Reihe: kein Abbruch (Gesetz greift nur bei kurzen)
        k.pruefe(_abbruch(sl.bootstrap, d, _cfg(("a",)), method="evt", n=3, seed=s, cores=1, progress=False) is None,
                 "abbruch", "Abbruch bei ausreichend langer Reihe", f"Startwert {s}, n 400")


# ---------------------------------------------------------------------------------------------------------------------
# Länder-Bootstrap, Studie, Wahrscheinlichkeiten
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "G-10", gesetz="bootstrap_pooled: jeder Block stammt aus genau einem Land (jede gezogene Periode ist eine Zeile "
                   "des angegebenen Landes; Länderwechsel nur an Blockgrenzen, Fortsetzung im selben Land).",
    quelle="Hilfe bootstrap_pooled", gilt="heute",
    felder={"zeile": toleranz(c=8)},
    bausteine=["bootstrap_pooled", "slc_sample.cpp:sl_pooled_draw"])
def _(k):
    # Periodenrendite = Quotient zweier Niveaus (eine Rundung), Zeilenvergleich mit κ = 2 und c = 8.
    # Blockgrenze je Übergang mit Wahrscheinlichkeit 1/L; neues Land mit (nc − 1)/nc, gleiches Land mit 1/nc.
    L = 5
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        l = _laender(rng)
        namen = list(l)
        nc = len(namen)
        pb = _pooled(l, 200, s, L=L, years=30)
        A, B, C = pb["assets"]["aktien"], pb["assets"]["anleihen"], np.asarray(pb["countries"])
        T, N = A.shape
        wechsel = 0
        gleichland_neu = 0
        uebergaenge = (T - 1) * N
        for nm in namen:
            lev = l[nm][["aktien", "anleihen"]].to_numpy()
            R = lev[1:] / lev[:-1]
            m = R.shape[0]
            o = np.argsort(R[:, 0])
            so = R[o, 0]
            mask = C == nm
            x0 = A[mask]
            i = np.clip(np.searchsorted(so, x0), 1, m - 1)
            nah = np.where(np.abs(so[i - 1] - x0) <= np.abs(so[i] - x0), i - 1, i)
            zeile = o[nah]
            k.vergleiche("zeile", np.column_stack([A[mask], B[mask]]), R[zeile, :], fall=f"Startwert {s}, Land {nm}",
                         kappa=kappa_kette(2))
            zi = np.full(C.shape, -1)
            zi[mask] = zeile
            for t in range(T - 1):
                bl = (C[t] == nm) & (C[t + 1] == nm)
                weiter = zi[t + 1] == (zi[t] + 1) % m
                gleichland_neu += int(np.sum(bl & ~weiter))
        wechsel = int(np.sum(C[1:] != C[:-1]))
        q1 = (1 / L) * (nc - 1) / nc
        q2 = (1 / L) * (1 / nc)
        k.pruefe(wechsel <= uebergaenge * q1 + 5 * math.sqrt(uebergaenge * q1 * (1 - q1)), "zeile",
                 f"{wechsel} Länderwechsel bei {uebergaenge} Übergängen (zu viele für Blocklänge {L})", f"Startwert {s}")
        k.pruefe(gleichland_neu <= uebergaenge * q2 + 5 * math.sqrt(uebergaenge * q2 * (1 - q2)), "zeile",
                 f"{gleichland_neu} Sprünge im selben Land bei {uebergaenge} Übergängen (Block nicht fortgesetzt)",
                 f"Startwert {s}")
        k.pruefe(wechsel > 0 and len(set(C.ravel())) == nc, "zeile", "nicht alle Länder gezogen: Fall trifft nichts",
                 f"Startwert {s}")


@eigenschaft(
    "G-11", gesetz="bootstrap_study: dieselbe Strategie unter zwei Namen gibt bitgleiche Kennzahlen (gemeinsame Pfade, "
                   "auch mit ESS-Gewichten).",
    quelle="Hilfe bootstrap_study (Common Random Numbers)", gilt="heute",
    felder={"kennzahlen": gleich(), "gewicht": gleich()},
    bausteine=["bootstrap_study"])
def _(k):
    a, b = _strategien()
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        pr = _preise(rng, 500)
        cp = _cfg(input="prices")
        for nm, kw in (("stationary", {}), ("ess", dict(ess=True, ess_grid={"L": [10, 30, 60]}))):
            x = _studie(pr, cp, {"s1": a, "s2": b, "s3": a, "s4": b}, 12, seed=s, **kw)
            R = x["results"]
            r1, r2, r3, r4 = (R[R["strategy"] == t].drop(columns=["strategy"]).reset_index(drop=True)
                              for t in ("s1", "s2", "s3", "s4"))
            f = f"Startwert {s}, {nm}"
            k.pruefe(len(r1) == 12 and np.isfinite(r1["cagr"].to_numpy(dtype=float)).all(), "kennzahlen",
                     "Studie ohne Zeilen: Gesetz träfe nichts", f)
            k.pruefe(not np.array_equal(r1["cagr"].to_numpy(dtype=float), r2["cagr"].to_numpy(dtype=float)),
                     "kennzahlen", "beide Strategien geben gleiche Zahlen: Fall trifft nichts", f)
            k.vergleiche("kennzahlen", r1, r3, fall=f + ", s1 gegen s3")
            k.vergleiche("kennzahlen", r2, r4, fall=f + ", s2 gegen s4")


@eigenschaft(
    "G-12", gesetz="bootstrap_probability: Wahrscheinlichkeiten liegen in [0, 1] und P(A) + P(nicht A) = 1 "
                   "(auch gewichtet, auch für verbundene Bedingungen).",
    quelle="Hilfe bootstrap_probability (Pfadgewichte)", gilt="heute",
    felder={"summe": toleranz(1e-12, bezug="eins")},
    bausteine=["bootstrap_probability"])
def _(k):
    a, b = _strategien()
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        pr = _preise(rng, 500)
        cp = _cfg(input="prices")
        for nm, kw in (("gleichgewichtet", {}), ("ess", dict(ess=True, ess_grid={"L": [10, 30, 60]}))):
            x = _studie(pr, cp, {"s1": a, "s2": b}, 40, seed=s, **kw)
            R = x["results"]
            tc = float(np.median(R["cagr"].to_numpy(dtype=float)))
            td = float(np.median(R["max_drawdown"].to_numpy(dtype=float)))
            bed = {"cagr": (f"cagr > {tc!r}", f"cagr <= {tc!r}"),
                   "verbunden": (f"cagr > {tc!r} & max_drawdown <= {td!r}",
                                 f"!(cagr > {tc!r} & max_drawdown <= {td!r})")}
            for bn, (pa, pn) in bed.items():
                u, _ = ruf(sl.bootstrap_probability, x, A=pa)
                v, _ = ruf(sl.bootstrap_probability, x, N=pn)
                f = f"Startwert {s}, {nm}, {bn}"
                for st in ("s1", "s2"):
                    p = float(u[u["strategy"] == st]["probability"].iloc[0])
                    q = float(v[v["strategy"] == st]["probability"].iloc[0])
                    k.pruefe(0.0 <= p <= 1.0 and 0.0 <= q <= 1.0, "summe", f"Wahrscheinlichkeit außerhalb [0, 1]: {p}, {q}", f)
                    k.pruefe(0.0 < p < 1.0, "summe", "P(A) ist 0 oder 1: Gesetz träfe nichts", f + f", {st}")
                    k.vergleiche("summe", p + q, 1.0, fall=f + f", {st}")


@eigenschaft(
    "G-13", gesetz="Kindprozesse ohne Startwert ziehen verschiedene Zahlen, mit Startwert (seed oder simlev_seed vor "
                   "dem Fork) dieselben.",
    quelle="Bündelplan B8, Abnahme (ZUF-1)", gilt="heute",
    felder={"mit_startwert": gleich()},
    bausteine=["slc_rng.cpp:sl_rng_seed_entropy"])
def _(k):
    for s in k.startwerte(2, 4):
        sl.simlev_seed(None)   # Zustand nicht aus festem Startwert (der vorige Durchgang endet mit simlev_seed(s))
        rng = k.rng(s)
        d = _daten(rng, 300, ("a",))
        cfg = _cfg(("a",))

        def lauf(**kw):
            def f():
                b = _boot(d, cfg, "raw", 3, **kw)
                return int(b["seed"]), [np.asarray(p, dtype=float) for p in b["paths"]]
            return f

        # ohne Startwert: der Zustand des Elternprozesses wird nicht gesetzt; die Kinder müssen sich unterscheiden
        kinder = [_im_kind(lauf(seed=None)) for _ in range(3)]
        for i in range(3):
            k.pruefe(not isinstance(kinder[i], tuple) or kinder[i][0] != "Fehler", "mit_startwert",
                     f"Kindprozess endet mit Fehler: {kinder[i]}", f"Startwert {s}")
        ok = all(not (isinstance(x, tuple) and x[0] == "Fehler") for x in kinder)
        if ok:
            seeds = [x[0] for x in kinder]
            k.pruefe(len(set(seeds)) == 3, "mit_startwert", f"Kindprozesse ohne Startwert ziehen denselben Startwert: "
                                                           f"{seeds}", f"Startwert {s}")
            k.pruefe(not (np.array_equal(kinder[0][1][0], kinder[1][1][0])), "mit_startwert",
                     "Kindprozesse ohne Startwert geben dieselben Pfade", f"Startwert {s}")
        # mit seed-Argument: dieselben Pfade
        a = [_im_kind(lauf(seed=s)) for _ in range(2)]
        k.vergleiche("mit_startwert", a[0], a[1], fall=f"Startwert {s}, seed-Argument")
        # mit simlev_seed vor dem Fork: dieselben Pfade (alle Kinder gleich und wiederholbar)
        sl.simlev_seed(s)
        c = [_im_kind(lauf(seed=None)) for _ in range(2)]
        k.vergleiche("mit_startwert", c[0], c[1], fall=f"Startwert {s}, simlev_seed vor dem Fork")
    sl.simlev_seed(None)


@eigenschaft(
    "G-14", gesetz="Rollierende Volatilität: ein NaN im Fenster bleibt NaN und wird nicht Volatilität 0.",
    quelle="Bündelplan B7, Abnahme (E-NUM)",
    felder={"vol": gleich(), "regime": gleich()},
    bausteine=["bootstrap", "slc_boot.cpp:sl_rolling_vol", "slc_boot.cpp:sl_assign_regimes"])
def _(k):
    # bootstrap() entfernt unvollständige Zeilen vor dem Fenster; NaN erreicht die rollierende Volatilität nur über
    # die Kernbausteine (Hilfe _lib_models.rolling_vol, Fenster in Zeilen bzw. Kalendertagen). Die Regimeeinteilung
    # der Vorberechnung des Verfahrens regime (Hilfe des Bootstrap-Moduls) meldet eine fehlende Volatilität als Fehler
    # statt sie ins höchste Regime zu legen.
    from simlev import _lib_models as LM
    bm = _bm()
    w = 10
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = 120
        x = 1.0 + rng.normal(0, 0.01, n)
        j = int(rng.integers(30, 70))
        x[j] = np.nan
        for art, v in (("Zeilen", LM.rolling_vol(x, w)), ("Kalendertage", LM.rolling_vol_days(x, np.arange(n) * 1.0, w))):
            v = np.asarray(v, dtype=float)
            # Fenster der Länge w, das auf Zeile i endet und die Lücke enthält: i = j .. j + w − 1
            k.pruefe(np.isfinite(v[:j]).any() and np.isfinite(v[j + w:]).all(), "vol",
                     "Volatilität vor und nach der Lücke fehlt: Fall trifft nichts", f"Startwert {s}, {art}")
            k.vergleiche("vol", np.isnan(v[j:j + w]), np.ones(w, dtype=bool),
                         fall=f"Startwert {s}, {art}, Lücke in Zeile {j}, Fenster {w}")
        try:
            with still():
                bm._prepare_regime_info(x, w, 2)
            fehler = ""
        except Exception as e:  # noqa: BLE001 - die Meldung ist das Ergebnis
            fehler = str(e)
        k.vergleiche("regime", "fehlt" in fehler and "Zeile" in fehler, True,
                     fall=f"Startwert {s}, Regime mit Lücke: {fehler[:60]}")


# ---------------------------------------------------------------------------------------------------------------------
# Störungstest, Rückrechnung, Stichprobe
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "G-15", gesetz="Störungstest: Kurse relativ um 1e-13 gestört ändern die geschätzten GARCH-Parameter (mu, omega, "
                   "alpha, beta) höchstens um c·κ·1e-13, κ = kappa_schaetzer (Risikoanlagen, ohne sichere Anlage).",
    quelle="Strategie 5.3 (Störungstest)", gilt="heute",
    felder={"parameter": toleranz(c=16)},
    bausteine=["bootstrap", "slc_garch.cpp:sl_garch11_estimate"])
def _(k):
    # Die Schätzung liest Renditen aus Kursen (bootstrap_config(input = "prices")); gestört werden die Kurse, κ aus
    # den Kursen im Schätzfenster (alle Zeilen, beide Anlagen sind Risikoanlagen). Die Schranke c·κ·1e-13 gilt
    # relativ; Parameter liest die Hilfe _fit_garch11 des Bootstrap-Moduls (öffentlich erscheinen sie nur gerundet in
    # den Meldungen). Die Daten haben einen Mittelwert deutlich von 0 weg, damit die relative Schranke für mu etwas
    # aussagt. Rundung: Schranke = c·κ·eps mit eps = 1e-13/EPS, das heißt c·κ·1e-13 in Einheiten von EPS.
    bm = _bm()
    for s in k.startwerte(4, 16):
        rng = k.rng(s)
        n = 1000
        P = np.empty((n + 1, 2))
        for j, (om, a, b, m) in enumerate(((2e-6, 0.08, 0.90, 1e-3), (1e-6, 0.06, 0.92, 8e-4))):
            e = np.empty(n)
            h = om / (1 - a - b)
            for i in range(n):
                e[i] = m + math.sqrt(h) * rng.standard_normal()
                h = om + a * (e[i] - m) ** 2 + b * h
            P[:, j] = 100 * np.concatenate([[1.0], np.cumprod(1 + e)])
        kap = kappa_schaetzer(P)
        Q = stoere(P, rng)
        for j in range(2):
            f = []
            for X in (P[:, j], Q[:, j]):
                br = bm._ret_paar(X[1:], X[:-1])
                with still():
                    f.append(bm._fit_garch11(br - 1.0, gjr=False, quiet=True))
            k.pruefe(f[0]["method"] == "ml" and f[0]["alpha"] > 0, "parameter",
                     f"Schätzung ohne ML-Dynamik ({f[0]['method']}, alpha {f[0]['alpha']:.3g}): Fall trifft nichts",
                     f"Startwert {s}, Anlage {j}")
            a = {x: float(f[0][x]) for x in ("mu", "omega", "alpha", "beta")}
            b = {x: float(f[1][x]) for x in ("mu", "omega", "alpha", "beta")}
            # relative Störung 1e-13: Schranke c·κ·eps mit eps = 1e-13 (Einheit der Störung), also Faktor 1e-13/EPS
            k.vergleiche("parameter", a, b, fall=f"Startwert {s}, Anlage {j}, κ = {kap:.3g}",
                         kappa=kap * 1e-13 / EPS)


@eigenschaft(
    "G-16", gesetz="backcast_fit: hybrid_weight wirkt wie ein Anteil: 0 und 1 geben die beiden reinen Ziele, "
                   "und mit dem Gewicht 1/2 liegt die Lösung im mittleren Teil zwischen den reinen Lösungen "
                   "(Lage 0,1 bis 0,9), mit dem Gewicht monoton.",
    quelle="Bündelplan B7, Abnahme (E-BACK)",
    felder={"ziel": optimum(lambda x: float(x), c=16)},
    bausteine=["backcast_fit", "slc_backcast.cpp"])
def _(k):
    # Die Enden (0 und 1) werden über den Zielwert der reinen Ziele verglichen (optimum, Zielwert = loss_value bei
    # festem drag). Die Lage t = (x_w − x_Niveau) / (x_Rendite − x_Niveau) und die Grenzen 0,1 und 0,9 sind die
    # Festlegung dieses Tests für „Anteil“ (die Hilfe sagt: Gewicht des Renditeterms als Anteil 0..1).
    for s in k.startwerte(2, 5):
        rng = k.rng(s)
        n = 1400
        d = pd.DataFrame({"date": pd.bdate_range("2010-01-01", periods=n)})
        d["idx"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        r = np.r_[0.0, np.diff(d["idx"]) / d["idx"].to_numpy()[:-1]]
        d["etf"] = 50 * np.cumprod(1 + 2 * r - 2 / 100 / 360 - 0.6 / 100 / 365 + rng.normal(0, 0.001, n) - 5e-5)
        d.loc[:399, "etf"] = np.nan

        def fit(**kw):
            x, _ = ruf(sl.backcast_fit, d, "etf", "idx", ter=0.5, leverage=2, validate=False, **kw)
            return x

        def ziel(obj):
            return lambda x: float(fit(objective=obj, fit=[], fixed={"drag": float(x)})["loss_value"])

        niv, ren = fit(objective="level"), fit(objective="return")
        xl, xr = float(niv["params"]["drag"]), float(ren["params"]["drag"])
        k.pruefe(abs(xr - xl) > 0.1, "ziel", f"reine Lösungen fast gleich ({xl:.4g}, {xr:.4g}): Fall trifft nichts",
                 f"Startwert {s}")
        nobs = int(niv["diagnostics"]["n_obs"])
        k.vergleiche("ziel", float(fit(objective="hybrid", hybrid_weight=0.0)["params"]["drag"]), xl,
                     fall=f"Startwert {s}, Gewicht 0 gegen Niveauziel", kappa=kappa_kette(nobs),
                     art=optimum(ziel("level"), c=16))
        k.vergleiche("ziel", float(fit(objective="hybrid", hybrid_weight=1.0)["params"]["drag"]), xr,
                     fall=f"Startwert {s}, Gewicht 1 gegen Renditeziel", kappa=kappa_kette(nobs),
                     art=optimum(ziel("return"), c=16))
        lage = []
        for w in (0.25, 0.5, 0.75):
            x = float(fit(objective="hybrid", hybrid_weight=w)["params"]["drag"])
            lage.append((x - xl) / (xr - xl))
        k.pruefe(0.1 <= lage[1] <= 0.9, "ziel", f"Gewicht 1/2 liegt bei {lage[1]:.3g} der Strecke zwischen den "
                                                f"reinen Lösungen (erwartet 0,1 bis 0,9)", f"Startwert {s}")
        k.pruefe(all(lage[i] <= lage[i + 1] + 1e-9 for i in range(2)), "ziel",
                 f"Lösung nicht monoton im Gewicht: {lage}", f"Startwert {s}")


@eigenschaft(
    "G-17", gesetz="Eine Stichprobe ohne Zurücklegen hat keine Dopplung (overfit_pbo mit n_splits: jede Aufteilung "
                   "höchstens einmal).",
    quelle="Bündelplan B7, Abnahme (sl_sample)", gilt="heute",
    felder={"aufteilungen": gleich()},
    bausteine=["bootstrap_pooled", "overfit_pbo", "slc_sample.cpp:sl_sample"])
def _(k):
    # Blockweise konstante Renditen 1e-4 · 2^b: Summe über jede Teilmenge von Blöcken ist verschieden, also trägt
    # is_best (Mittel im besten Punkt, metric "mean") die Aufteilung; gleiche Werte bedeuten dieselbe Aufteilung.
    # bootstrap_pooled zieht mit sl_sample nur ein Land je Aufruf (size 1); eine Dopplung gibt es dort nicht.
    for s in k.startwerte(3, 8):
        for S, nsp in ((8, 60), (10, 240)):
            bl = 5
            blk = 1e-4 * 2.0 ** np.arange(S)
            x = np.column_stack([np.repeat(blk, bl), np.full(S * bl, -5e-4)])
            r, _ = ruf(sl.overfit_pbo, x, S=S, metric="mean", n_splits=nsp, seed=s)
            isb = np.asarray(r["is_best"], dtype=float)
            f = f"Startwert {s}, S {S}, n_splits {nsp}"
            k.pruefe(isb.size == nsp and np.isfinite(isb).all(), "aufteilungen", f"{isb.size} statt {nsp} Aufteilungen", f)
            k.pruefe(np.unique(isb).size == isb.size, "aufteilungen",
                     f"{isb.size - np.unique(isb).size} doppelte Aufteilungen von {nsp}", f)


@eigenschaft(
    "G-18", gesetz="Die Auswahl der Pfade zur Prüfung zieht gleichmäßig über alle Pfade (dependence_validate mit "
                   "max_paths bei nach Blocklänge geordneten ESS-Pfaden), nicht die ersten; bootstrap_validate "
                   "behält dabei alle gültigen Pfade.",
    quelle="Bündelplan B2 (Antwort zu E-BOOTVERF: validate gleichmäßig)",
    felder={"haeufigkeit": gleich()},
    bausteine=["bootstrap_validate", "dependence_validate"])
def _(k):
    # bootstrap_validate zieht selbst nicht; die Auswahl liegt in dependence_validate(max_paths). Erste Hälfte der Pfade
    # ohne Korrelation, zweite Hälfte stark korreliert (wie ESS-Pfade nach Blocklänge geordnet); die Historie liegt
    # dazwischen. percentile = Anteil der ausgewählten Pfade mit Wert <= Historie = Anteil der ersten Hälfte.
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        d = _daten(rng, 400, korrelation=0.5)
        b = _boot(d, _cfg(), "stationary", 4, seed=s, params={"L": 10})
        N, T, m = 400, 400, 100
        pf = []
        for i in range(N):
            rho = 0.0 if i < N // 2 else 0.95
            z = renditen(rng, T, 2, korrelation=rho)
            pf.append(pd.DataFrame(100 * np.cumprod(np.vstack([np.ones((1, 2)), 1 + z]), axis=0), columns=["a", "b"]))
        b["paths"] = pf
        b["weights"] = np.ones(N)
        v, _ = ruf(sl.bootstrap_validate, b, verbose=False)
        k.pruefe(len(v["paths"]) == N, "haeufigkeit", f"bootstrap_validate behält {len(v['paths'])} von {N} Pfaden",
                 f"Startwert {s}")
        r, _ = ruf(sl.dependence_validate, b, d, agg=5, max_paths=m)
        row = r[r["metric"] == "pearson"].iloc[0]
        k.pruefe(0.2 < float(row["historical"]) < 0.8, "haeufigkeit",
                 "Historie nicht zwischen den Hälften: Fall trifft nichts", f"Startwert {s}")
        p = float(row["percentile"])
        sch = mc_schranke(0.5, m, z=5.0)
        k.pruefe(abs(p - 0.5) <= sch, "haeufigkeit",
                 f"Anteil der ersten Hälfte unter den {m} ausgewählten Pfaden {p:.3g} statt 0,5 ± {sch:.3g}: "
                 f"Auswahl nicht gleichmäßig", f"Startwert {s}")
