"""Eigenschaften von Signalen und Taktik: die Signalbausteine (signal_*), momentum_score, die taktischen
Gewichtsreihen (tactical_*), tactical_simulation und rebalance_trigger. Quellen: Hilfe der Funktionen, Strategie 5.2/5.3
(Strategie nach Stufe 1), Bündelplan der Stufe 2 (Abnahme von B4)."""
from __future__ import annotations

import numpy as np
import pandas as pd

import simlev as sl
from gemeinsam import (EPS, ab_index, abschneiden, eigenschaft, gleich, kappa_kette, kappa_summe, kurse, ruf, signale,
                       toleranz)

BUCHSTABE = "S"
GRUPPE = "Signale und Taktik"

# Schranken der Toleranzfelder: c · κ · eps mit c = 16 (Vorbild _sim_simulation.py), κ je Eigenschaft aus der Aufgabe.
C = 16


# ---------------------------------------------------------------------------------------------------------------------
# Hilfen der Gruppe
# ---------------------------------------------------------------------------------------------------------------------

def _preise(rng, n, vol=0.012):
    """Kurs ohne Drift um 100 (Irrfahrt), damit Schwellen um 95 und 105 und Durchschnitte oft gekreuzt werden."""
    return kurse(rng, n, ("A",), drift=0.0, vol=vol)["A"].to_numpy(dtype=float)


# Aufrufe der Signalbausteine: (Name, Bestandteil, feste Argumente). Schwellen der Signale mit Schwelle liegen in der
# Einheit der Kurse (Niveau 100) und werden bei der Skalierung mit skaliert.
_VARIANTEN = [
    ("sma", dict(n=15)),
    ("sma", dict(n=15, band=1.5, lag=2)),
    ("ema", dict(n=12, band=0.5)),
    ("momentum", dict(n=10, threshold=1.0, band=0.5, lag=1)),
    ("drawdown", dict(sell_dd=4.0, buy_dd=2.0)),
    ("drawdown", dict(sell_dd=6.0, buy_dd=3.0, window=30, lag=1)),
    ("volatility", dict(n=15, threshold=14.0, band=2.0, ppy=252)),
    ("crossover", dict(fast=5, slow=20, type="ema", band=0.3)),
    ("crossover", dict(fast=5, slow=20, type="sma")),
    ("cross", dict(band=0.5)),
    ("threshold", dict(buy=95.0, sell=105.0, band=0.5)),
    ("threshold", dict(buy=105.0, sell=95.0, band=0.5, lag=1)),
]
_FUNKTION = {
    "sma": sl.signal_sma, "ema": sl.signal_ema, "momentum": sl.signal_momentum, "drawdown": sl.signal_drawdown,
    "volatility": sl.signal_volatility, "crossover": sl.signal_crossover, "cross": sl.signal_cross,
    "threshold": sl.signal_threshold,
}


def _name(v):
    return v[0] + "".join(f", {a}={b}" for a, b in v[1].items())


def _sig(name, x, y, par, faktor=1.0):
    """Ruft den Baustein auf; y (nur signal_cross) und die Schwellen von signal_threshold werden mit ``faktor``
    skaliert. Gibt {"buy", "sell"} als Wahrheitsfelder zurück."""
    par = dict(par)
    if name == "threshold":
        par["buy"] = par["buy"] * faktor
        par["sell"] = par["sell"] * faktor
        par["band"] = par.get("band", 0.0) * faktor          # band in Einheiten von x
    if name == "cross":
        par["y"] = np.asarray(y, dtype=float) * faktor
    r, _ = ruf(_FUNKTION[name], np.asarray(x, dtype=float), **par)
    return {"buy": np.asarray(r["buy"], dtype=bool), "sell": np.asarray(r["sell"], dtype=bool)}


def _zweite_reihe(rng, n):
    """Vergleichsreihe für signal_cross (y > 0): gleitend verschobene zweite Irrfahrt."""
    return _preise(rng, n, vol=0.006)


def _ende(daten, every):
    """Wahrheitsfeld: Zeile ist die letzte ihrer Periode (Jahr, Quartal, Monat, ISO-Woche; "day" = jede Zeile)."""
    dt = pd.to_datetime(pd.Series(list(daten)))
    if every == "year":
        key = dt.dt.year.to_numpy()
    elif every == "quarter":
        key = (dt.dt.year * 10 + dt.dt.quarter).to_numpy()
    elif every == "month":
        key = (dt.dt.year * 100 + dt.dt.month).to_numpy()
    elif every == "week":
        iso = dt.dt.isocalendar()
        key = (iso["year"].astype(int) * 100 + iso["week"].astype(int)).to_numpy()
    else:
        key = np.arange(len(dt))
    return np.r_[key[1:] != key[:-1], True]


def _tage(daten):
    return pd.to_datetime(pd.Series(list(daten))).to_numpy().astype("datetime64[D]").astype(np.int64).astype(float)


def _gew(w):
    """Gewichte einer SimLevWeights als {Anlage: Reihe}."""
    return {str(c): np.asarray(w[c], dtype=float) for c in list(w.columns)[1:]}


def _matrix(w, namen):
    g = _gew(w)
    n = len(w)
    return np.column_stack([g.get(a, np.zeros(n)) for a in namen]) if namen else np.zeros((n, 0))


def _vier(rng, n, **kw):
    """Vier Anlagen A, B, C (Risiko) und G (sicher, kaum Schwankung) als Handelstage."""
    return kurse(rng, n, ("A", "B", "C", "G"), drift=kw.pop("drift", (6e-4, 2e-4, -3e-4, 1e-4)),
                 vol=kw.pop("vol", (0.012, 0.007, 0.010, 0.0005)), **kw)


# ---------------------------------------------------------------------------------------------------------------------
# Signalbausteine
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "S-01", gesetz="Abschneidetest: buy und sell bis Tag t ändern sich nicht, wenn die Daten nach t entfernt oder "
                   "verändert werden (signal_sma, signal_ema, signal_momentum, signal_drawdown, signal_crossover, "
                   "signal_cross, signal_threshold; signal_volatility mit festem ppy).",
    quelle="Strategie 5.2 (Abschneidetest)",
    felder={"signal": gleich()}, bausteine=["signal_*", "slc_ind_sig.cpp:sl_sig_*"])
def _(k):
    treffer = {}
    for s in k.startwerte(3, 12):
        rng = k.rng(s)
        n = k.anzahl(300, 600)
        x, y = _preise(rng, n), _zweite_reihe(rng, n)
        for t in sorted(int(i) for i in rng.integers(n // 3, n - 20, k.anzahl(6, 10))):
            # Daten nach t verändert: ein Sprung bei t und eine andere Irrfahrt danach
            spaeter = rng.uniform(0.6, 1.6) * np.exp(np.cumsum(rng.uniform(-0.5, 0.5, n - t) * 0.05))
            x2, y2 = x.copy(), y.copy()
            x2[t:] = x2[t:] * spaeter
            y2[t:] = y2[t:] / spaeter
            for v in _VARIANTEN:
                name, par = v
                voll = _sig(name, x, y, par)
                abg = _sig(name, x[:t], y[:t], par)
                geaendert = _sig(name, x2, y2, par)
                treffer[_name(v)] = treffer.get(_name(v), 0) + int(voll["buy"][:t].sum()) + int(voll["sell"][:t].sum())
                for f in ("buy", "sell"):
                    k.vergleiche("signal", voll[f][:t], abg[f],
                                 fall=f"{_name(v)}, {f}, abgeschnitten bei {t}, Startwert {s}")
                    k.vergleiche("signal", voll[f][:t], geaendert[f][:t],
                                 fall=f"{_name(v)}, {f}, Daten ab {t} geändert, Startwert {s}")
    for nm, c in treffer.items():
        k.pruefe(c > 0, "signal", f"{nm}: in den Testdaten nie ein Signal (Test greift nicht)")
    # mit Handelstagen (trading): die Maske wird mit abgeschnitten
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        n = k.anzahl(300, 600)
        x = _preise(rng, n)
        tr = rng.random(n) < 0.8
        tr[0] = True
        t = int(rng.integers(n // 3, n - 20))
        a, _ = ruf(sl.signal_sma, x, n=15, band=1.0, lag=1, trading=tr)
        b, _ = ruf(sl.signal_sma, x[:t], n=15, band=1.0, lag=1, trading=tr[:t])
        for f in ("buy", "sell"):
            k.vergleiche("signal", np.asarray(a[f])[:t], np.asarray(b[f]), fall=f"signal_sma mit trading, {f}, "
                                                                              f"abgeschnitten bei {t}, Startwert {s}")


@eigenschaft(
    "S-02", gesetz="Kurse mal 2^k lassen die Signale bitgleich (Signale ohne Preiseinheit im Ergebnis; bei "
                   "signal_cross wird y, bei signal_threshold werden die Schwellen mit skaliert).",
    quelle="Bündelplan B4, Abnahme (Kurse mal Konstante lassen Signale gleich); Strategie 5.2 (Skalierung)",
    felder={"signal": gleich()}, bausteine=["signal_*", "slc_ind_sig.cpp"])
def _(k):
    treffer = {}
    for s in k.startwerte(3, 12):
        rng = k.rng(s)
        n = k.anzahl(300, 600)
        x, y = _preise(rng, n), _zweite_reihe(rng, n)
        for v in _VARIANTEN:
            name, par = v
            a = _sig(name, x, y, par)
            treffer[_name(v)] = treffer.get(_name(v), 0) + int(a["buy"].sum()) + int(a["sell"].sum())
            for e in (-10, -3, 5, 20):
                f = 2.0 ** e
                b = _sig(name, x * f, y, par, faktor=f)
                for g in ("buy", "sell"):
                    k.vergleiche("signal", a[g], b[g], fall=f"{_name(v)}, {g}, Faktor 2^{e}, Startwert {s}")
    for nm, c in treffer.items():
        k.pruefe(c > 0, "signal", f"{nm}: in den Testdaten nie ein Signal (Test greift nicht)")


@eigenschaft(
    "S-03", gesetz="Störungstest auf konstantem Kurs: Signale hängen nicht von der Rundung ab; auf einer Reihe ohne "
                   "Kursänderung sind die Signale für jede Höhe des Kurses gleich, und bei signal_cross ändert ein "
                   "Unterschied von wenigen letzten Bits zwischen x und y die Signale nicht (Gleichstand innerhalb "
                   "der Toleranz hält den Zustand).",
    quelle="Bündelplan B4, Abnahme (Störungstest, KON-2)",
    felder={"signal": gleich()}, bausteine=["signal_sma", "signal_ema", "signal_cross", "slc_ind_sig.cpp"])
def _(k):
    hoehen = [1.0, 64.0, 0.1, 50.0, 100.0, 123.45, 1000.7]
    for nm, f, par in (("signal_sma", sl.signal_sma, dict(n=200)), ("signal_ema", sl.signal_ema, dict(n=200)),
                       ("signal_ema", sl.signal_ema, dict(n=50)), ("signal_sma", sl.signal_sma, dict(n=50))):
        ref = None
        for h in hoehen:
            r, _ = ruf(f, np.full(600, h), **par)
            r = {g: np.asarray(r[g], dtype=bool) for g in ("buy", "sell")}
            if ref is None:
                ref = r
                continue
            for g in ("buy", "sell"):
                k.vergleiche("signal", ref[g], r[g], fall=f"{nm} {par}, {g}, Kurs {h} gegen {hoehen[0]}")
    # signal_cross: y um wenige Einheiten der letzten Stelle neben x (gleiche Rechnung bis auf Rundung)
    for h in (1.0, 100.0, 123.45):
        x = np.full(50, h)
        ref = None
        for j in (-2, -1, 0, 1, 2):
            r, _ = ruf(sl.signal_cross, x, y=x * (1.0 + j * EPS))
            r = {g: np.asarray(r[g], dtype=bool) for g in ("buy", "sell")}
            if ref is None:
                ref = r
                continue
            for g in ("buy", "sell"):
                k.vergleiche("signal", ref[g], r[g], fall=f"signal_cross, {g}, Kurs {h}, y um {j} Einheiten der "
                                                          f"letzten Stelle gegen {-2}")


def _zustand(buy, sell, start):
    z, out = bool(start), np.zeros(len(buy), dtype=bool)
    for i in range(len(buy)):
        if buy[i] and not sell[i]:
            z = True
        elif sell[i] and not buy[i]:
            z = False
        out[i] = z
    return out


@eigenschaft(
    "S-04", gesetz="signal_state: Zeilen mit beiden Signalen FALSE oder beiden TRUE ändern den Zustand nicht (der "
                   "Zustand wechselt nur bei genau einem Signal; Ersetzen dieser Zeilen durch FALSE/FALSE oder "
                   "TRUE/TRUE gibt denselben Zustand).",
    quelle="Hilfe signal_state", felder={"zustand": gleich()}, bausteine=["signal_state"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(300, 800)
        buy, sell = signale(rng, n, 0.5, lauf=6), signale(rng, n, 0.5, lauf=6)
        beide = buy & sell
        keine = ~buy & ~sell
        k.pruefe(beide.sum() > 5 and keine.sum() > 5, "zustand", "zu wenige Zeilen mit beiden oder keinem Signal")
        for start in (False, True):
            a, _ = ruf(sl.signal_state, {"buy": buy, "sell": sell}, initial=start)
            a = np.asarray(a, dtype=bool)
            k.vergleiche("zustand", _zustand(buy, sell, start), a, fall=f"Regel, initial {start}, Startwert {s}")
            b1, s1 = buy.copy(), sell.copy()
            b1[beide], s1[beide] = False, False
            b2, s2 = buy.copy(), sell.copy()
            b2[keine], s2[keine] = True, True
            for nm, (bb, ss) in (("beide durch keines ersetzt", (b1, s1)), ("keine durch beide ersetzt", (b2, s2))):
                b, _ = ruf(sl.signal_state, {"buy": bb, "sell": ss}, initial=start)
                k.vergleiche("zustand", a, np.asarray(b, dtype=bool), fall=f"{nm}, initial {start}, Startwert {s}")
            # ohne diese Zeilen gerechnet: an den übrigen Zeilen derselbe Zustand
            rest = ~(beide | keine)
            c, _ = ruf(sl.signal_state, {"buy": buy[rest], "sell": sell[rest]}, initial=start)
            k.vergleiche("zustand", a[rest], np.asarray(c, dtype=bool), fall=f"Zeilen entfernt, initial {start}, "
                                                                            f"Startwert {s}")


def _mehrere(rng, m, n):
    return [{"buy": signale(rng, n, 0.4, lauf=7), "sell": signale(rng, n, 0.4, lauf=9)} for _ in range(m)]


@eigenschaft(
    "S-05", gesetz="signal_combine: \"and\" kauft nur, wenn alle kaufen, und verkauft, sobald eines verkauft; \"or\" "
                   "kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.",
    quelle="Hilfe signal_combine", felder={"signal": gleich()}, bausteine=["signal_combine"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(300, 800)
        for m in (2, 3, 4):
            sg = _mehrere(rng, m, n)
            B = np.array([g["buy"] for g in sg])
            S = np.array([g["sell"] for g in sg])
            erw = {"and": (B.all(axis=0), S.any(axis=0)), "or": (B.any(axis=0), S.all(axis=0))}
            for op, (eb, es) in erw.items():
                r, _ = ruf(sl.signal_combine, *sg, op=op)
                k.pruefe(eb.any() and es.any() and not eb.all() and not es.all(), "signal",
                         f"Testdaten ohne Wirkung ({op}, {m} Signale)")
                k.vergleiche("signal", eb, np.asarray(r["buy"], dtype=bool), fall=f"{op}, {m} Signale, buy, Startwert {s}")
                k.vergleiche("signal", es, np.asarray(r["sell"], dtype=bool),
                             fall=f"{op}, {m} Signale, sell, Startwert {s}")


@eigenschaft(
    "S-06", gesetz="signal_combine: die Reihenfolge der Signale ändert das Ergebnis nicht.",
    quelle="Strategie 5.2 (Vertauschung); Hilfe signal_combine", felder={"signal": gleich()},
    bausteine=["signal_combine"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(300, 800)
        for m in (3, 4):
            sg = _mehrere(rng, m, n)
            for op in ("and", "or"):
                a, _ = ruf(sl.signal_combine, *sg, op=op)
                for _i in range(3):
                    p = rng.permutation(m)
                    b, _ = ruf(sl.signal_combine, *[sg[i] for i in p], op=op)
                    for g in ("buy", "sell"):
                        k.vergleiche("signal", np.asarray(a[g], dtype=bool), np.asarray(b[g], dtype=bool),
                                     fall=f"{op}, {m} Signale, {g}, Reihenfolge {list(p)}, Startwert {s}")


@eigenschaft(
    "S-07", gesetz="signal_threshold: Gleichheit mit der Kaufschwelle kauft, Gleichheit mit der Verkaufsschwelle "
                   "verkauft nicht (buy < sell: Kauf bei x <= buy - band, Verkauf bei x > sell + band; buy > sell: "
                   "Kauf bei x >= buy + band, Verkauf bei x < sell - band).",
    quelle="Hilfe signal_threshold", felder={"signal": gleich()},
    bausteine=["signal_threshold", "slk_ind_signal.h"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        for buy, sell in ((30.0, 70.0), (70.0, 30.0), (-1.5, 2.5), (2.5, -1.5)):
            for band in (0.0, 2.0, 0.5):
                # Werte auf einem Raster mit Schritt 0,25 (alle Rechnungen exakt), Kanten mehrfach
                kanten = [buy, sell, buy - band, buy + band, sell - band, sell + band]
                nahe = [e + d for e in kanten for d in (-0.25, 0.0, 0.25)]
                zufall = rng.integers(-40, 400, 200) * 0.25 + min(buy, sell) - 5
                x = np.array(nahe * 3 + list(zufall))
                rng.shuffle(x)
                if buy < sell:
                    eb, es = x <= buy - band, x > sell + band
                else:
                    eb, es = x >= buy + band, x < sell - band
                r, _ = ruf(sl.signal_threshold, x, buy=buy, sell=sell, band=band)
                fall = f"buy {buy}, sell {sell}, band {band}, Startwert {s}"
                k.pruefe(bool(eb.any() and es.any()), "signal", "Testdaten ohne Kauf oder Verkauf", fall)
                k.vergleiche("signal", eb, np.asarray(r["buy"], dtype=bool), fall=fall + ", buy")
                k.vergleiche("signal", es, np.asarray(r["sell"], dtype=bool), fall=fall + ", sell")


@eigenschaft(
    "S-08", gesetz="signal_cross mit y >= 0 rechnet wie signal_crossover (y · (1 ± band/100)): mit den beiden "
                   "Durchschnitten von signal_crossover als x und y gibt signal_cross dieselben Signale.",
    quelle="Hilfe signal_cross", felder={"signal": gleich()}, bausteine=["signal_cross", "signal_crossover"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(400, 800)
        x = _preise(rng, n)
        for art in ("sma", "ema"):
            for band, lag in ((0.0, 0), (0.5, 0), (1.0, 2)):
                a, _ = ruf(sl.signal_crossover, x, fast=10, slow=40, type=art, band=band, lag=lag)
                schnell, _ = ruf(sl.indicator_ma, x, n=10, method=art)
                langsam, _ = ruf(sl.indicator_ma, x, n=40, method=art)
                b, _ = ruf(sl.signal_cross, np.asarray(schnell, dtype=float), y=np.asarray(langsam, dtype=float),
                           band=band, lag=lag)
                fall = f"{art}, band {band}, lag {lag}, Startwert {s}"
                k.pruefe(bool(np.asarray(a["buy"]).any() and np.asarray(a["sell"]).any()), "signal",
                         "Testdaten ohne Kauf oder Verkauf", fall)
                for g in ("buy", "sell"):
                    k.vergleiche("signal", np.asarray(a[g], dtype=bool), np.asarray(b[g], dtype=bool),
                                 fall=f"{fall}, {g}")


# ---------------------------------------------------------------------------------------------------------------------
# Taktische Gewichtsreihen
# ---------------------------------------------------------------------------------------------------------------------

def _reihen(rng, df):
    """Drei Gewichtsreihen zu denselben Daten (Glidepath, Rotation mit inverser Schwankung, Regeln)."""
    z = signale(rng, len(df), 0.5, lauf=40)
    gp = sl.tactical_glidepath(df, {"A": 0.8, "B": 0.2}, {"B": 0.5, "C": 0.5}, every="month")
    rot = sl.tactical_rotation(df, ["A", "B", "C"], top=2, safe="G", weighting="inverse_vol", vol_window=30)
    reg = sl.tactical_rules(df, [{"when": z, "weights": {"A": 0.5, "C": 0.25, "G": 0.25}}], {"B": 0.75, "G": 0.25})
    return [gp, rot, reg]


@eigenschaft(
    "S-09", gesetz="tactical_blend: Gewichte je Zeile nicht negativ mit Summe 1; die Reihenfolge der Gewichtsreihen "
                   "(mit ihren Anteilen) ändert nichts.",
    quelle="Hilfe tactical_blend (Σ shares_k w_k, normiert); Strategie 5.2 (Vertauschung)",
    felder={"gewicht": toleranz(c=C, bezug="eins")}, bausteine=["tactical_blend"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = k.anzahl(400, 700)
        df = _vier(rng, n)
        ws = _reihen(rng, df)
        m = len(ws)
        for _i in range(3):
            sh = rng.uniform(0.1, 1.0, m)
            sh[int(rng.integers(0, m))] = 0.0 if _i == 2 else sh[0]
            b, _ = ruf(sl.tactical_blend, *ws, shares=list(sh))
            M = _matrix(b, list(b.columns)[1:])
            fall = f"Anteile {np.round(sh, 3).tolist()}, Startwert {s}"
            k.pruefe(bool((M >= 0).all()), "gewicht", f"negatives Gewicht {M.min():.3g}", fall)
            k.vergleiche("gewicht", M.sum(axis=1), np.ones(n), fall=fall + ", Zeilensumme", kappa=kappa_kette(m))
            k.pruefe(len(np.unique(np.round(M[:, 0], 9))) > 5, "gewicht", "Testdaten ohne Bewegung", fall)
            p = [int(i) for i in rng.permutation(m)]
            c, _ = ruf(sl.tactical_blend, *[ws[i] for i in p], shares=[sh[i] for i in p])
            ga, gc = _gew(b), _gew(c)
            k.vergleiche("gewicht", {a: ga[a] for a in sorted(ga)}, {a: gc[a] for a in sorted(gc)},
                         fall=fall + f", Reihenfolge {p}", kappa=kappa_kette(m))


def _glide_erwartet(daten, every, f, t, s, e):
    """Zielgewichte nach der Hilfe: Stufen in der ersten Zeile und in der letzten Zeile jeder Periode, Gewicht
    (1 - p) · von + p · nach mit p aus dem Datum der Stufe, begrenzt auf 0 bis 1; zwischen den Stufen gilt die letzte."""
    d = _tage(daten)
    stufe = _ende(daten, every)
    stufe[0] = True
    if e > s:
        p = np.clip((d - s) / (e - s), 0.0, 1.0)
    else:
        p = (d >= s).astype(float)
    M = np.outer(1 - p, f) + np.outer(p, t)
    idx = np.maximum.accumulate(np.where(stufe, np.arange(len(d)), 0))
    return M[idx], np.where(stufe, p, np.nan)[idx]


@eigenschaft(
    "S-10", gesetz="tactical_glidepath: vor start gilt from, nach end gilt to, dazwischen (1 − p) · from + p · to "
                   "(p = Zeitanteil des Datums der Stufe zwischen start und end).",
    quelle="Hilfe tactical_glidepath", felder={"gewicht": toleranz(c=C, bezug="eins")},
    bausteine=["tactical_glidepath"])
def _(k):
    von = {"A": 0.8, "B": 0.2}
    nach = {"B": 0.5, "C": 0.5}
    namen = ["A", "B", "C"]
    f = np.array([von.get(a, 0.0) for a in namen])
    t = np.array([nach.get(a, 0.0) for a in namen])
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(800, 1200)
        df = kurse(rng, n, ("A",))
        daten = list(df["date"])
        tage = _tage(daten)
        for every in ("year", "quarter", "month"):
            ende = np.flatnonzero(_ende(daten, every))
            ende = ende[(ende > n // 8) & (ende < n - n // 8)]
            a, b = sorted(int(i) for i in rng.choice(ende, 2, replace=False))
            beliebig = sorted(int(i) for i in rng.choice(np.arange(n // 8, n - n // 8), 2, replace=False))
            faelle = [("Termine am Periodenende", a, b), ("beliebige Termine", beliebig[0], beliebig[1]),
                      ("start = end", beliebig[0], beliebig[0]), ("ohne start und end", None, None)]
            for text, i, j in faelle:
                st = None if i is None else str(daten[i])
                en = None if j is None else str(daten[j])
                w, _ = ruf(sl.tactical_glidepath, df, von, nach, start=st, end=en, every=every)
                sv = tage[0] if i is None else tage[i]
                ev = tage[-1] if j is None else tage[j]
                erw, p = _glide_erwartet(daten, every, f, t, sv, ev)
                fall = f"{every}, {text}, Startwert {s}"
                k.vergleiche("gewicht", erw, _matrix(w, namen), fall=fall, kappa=4)
                k.pruefe(len(np.unique(np.round(erw[:, 0], 9))) >= 2, "gewicht", "Testdaten ohne Übergang", fall)
                if text == "Termine am Periodenende":
                    M = _matrix(w, namen)
                    k.vergleiche("gewicht", M[tage < sv], np.tile(f, (int((tage < sv).sum()), 1)),
                                 fall=fall + ", vor start gilt from", kappa=4)
                    k.vergleiche("gewicht", M[tage > ev], np.tile(t, (int((tage > ev).sum()), 1)),
                                 fall=fall + ", nach end gilt to", kappa=4)


_ROTATIONEN = [
    dict(assets=["A", "B"], top=1, safe="G"),
    dict(assets=["A", "B", "C"], top=2, safe="G", weighting="inverse_vol", vol_window=30),
    dict(assets=["A", "B", "C"], top=2, safe="G", every="week", lookbacks=[1, 3]),
    dict(assets=["A", "B"], top=1, safe="G", canary=["C"], breadth=1),
]


def _rot(df, par):
    r, _ = ruf(sl.tactical_rotation, df, **par)
    return r


@eigenschaft(
    "S-11", gesetz="tactical_rotation: Gewichte nicht negativ mit Summe 1; Abschneidetest: die Gewichte bis zu einem "
                   "Termin hängen nicht von späteren Daten ab (Daten danach ändern oder nach einem Periodenende "
                   "abschneiden).",
    quelle="Hilfe tactical_rotation (Entscheidung am Periodenende); Strategie 5.2 (Abschneidetest)",
    felder={"gewicht": gleich(), "summe": toleranz(c=C, bezug="eins")},
    bausteine=["tactical_rotation", "momentum_score", "slc_tak_tac.cpp:sl_tac_weights"])
def _(k):
    wechsel = {}
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(500, 800)
        df = _vier(rng, n)
        daten = list(df["date"])
        for par in _ROTATIONEN:
            nm = ", ".join(f"{a}={b}" for a, b in par.items())
            w = _rot(df, par)
            namen = list(w.columns)[1:]
            M = _matrix(w, namen)
            fall = f"{nm}, Startwert {s}"
            k.pruefe(bool((M >= 0).all()), "gewicht", f"negatives Gewicht {M.min():.3g}", fall)
            k.vergleiche("summe", M.sum(axis=1), np.ones(n), fall=fall + ", Zeilensumme", kappa=kappa_kette(len(namen)))
            wechsel[nm] = wechsel.get(nm, 0) + int((np.abs(np.diff(M, axis=0)).sum(axis=1) > 0).sum())
            # Daten nach der Zeile bis ändern
            bis = int(rng.integers(n // 2, n - 30))
            w2 = _rot(ab_index(df, bis, rng, ["A", "B", "C", "G"]), par)
            k.vergleiche("gewicht", M[:bis], _matrix(w2, namen)[:bis], fall=fall + f", Daten ab Zeile {bis} geändert")
            # Daten nach einem Periodenende entfernen (das Ende der gekürzten Daten ist dann ein Termin wie vorher)
            ende = np.flatnonzero(_ende(daten, par.get("every", "month")))
            ende = ende[(ende > n * 3 // 5) & (ende < n - 30)]
            if len(ende):
                bis2 = int(rng.choice(ende)) + 1
                w3 = _rot(abschneiden(df, bis2), par)
                k.vergleiche("gewicht", M[:bis2], _matrix(w3, namen), fall=fall + f", Daten ab Zeile {bis2} entfernt")
    for nm, c in wechsel.items():
        k.pruefe(c > 0, "gewicht", f"{nm}: Gewichte wechseln nie (Test greift nicht)")


def _tv_erwartet(daten, every, vol, ziel, hoechst):
    """Risikoanteil nach der Hilfe: an den Terminen von every min(max_exposure, ziel / vol), dazwischen gehalten,
    vor dem ersten Termin mit vollem Fenster 0."""
    f = np.full(len(vol), np.nan)
    ok = np.isfinite(vol) & (vol > 0)
    f[ok] = np.minimum(hoechst, ziel / vol[ok])
    ende = _ende(daten, every)
    out, cur = np.zeros(len(vol)), 0.0
    for i in range(len(vol)):
        if ende[i] and np.isfinite(f[i]):
            cur = f[i]
        out[i] = cur
    return out


@eigenschaft(
    "S-12", gesetz="tactical_target_volatility: der Risikoanteil ist min(max_exposure, (target/100)/vol) und nie "
                   "größer als max_exposure.",
    quelle="Hilfe tactical_target_volatility", felder={"anteil": toleranz(c=C, bezug="eins")},
    bausteine=["tactical_target_volatility", "slc_tak_tac.cpp:sl_tac_risk_vol"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(500, 900)
        df = _vier(rng, n)
        daten = list(df["date"])
        for every in ("day", "week", "month", "quarter"):
            for ziel, fenster, hoechst in ((8.0, 30, 0.8), (12.0, 60, 1.0), (5.0, 20, 0.5)):
                tv, _ = ruf(sl.tactical_target_volatility, df, {"A": 0.6, "B": 0.4}, "G", target=ziel, window=fenster,
                            max_exposure=hoechst, every=every)
                e = np.asarray(tv.attrs["exposure"], dtype=float)
                vol = np.asarray(tv.attrs["volatility"], dtype=float)
                fall = f"{every}, target {ziel}, window {fenster}, max_exposure {hoechst}, Startwert {s}"
                k.pruefe(bool((e <= hoechst).all()), "anteil", f"Risikoanteil {e.max():.6g} über max_exposure", fall)
                k.vergleiche("anteil", _tv_erwartet(daten, every, vol, ziel / 100.0, hoechst), e, fall=fall,
                             kappa=fenster)
                if every in ("day", "week"):
                    k.pruefe(bool((e == hoechst).any() and (e < hoechst).any()), "anteil",
                             "Testdaten ohne Wirkung der Obergrenze", fall)


@eigenschaft(
    "S-13", gesetz="Zielvolatilität mit sicherer Anlage: ppy und Volatilität kommen aus den Handelstagen der "
                   "Risikoanlagen, unabhängig davon, wie lange das Depot ganz in der sicheren Anlage liegt (die "
                   "geschätzte Volatilität und der Risikoanteil nach dem Aufenthalt in der sicheren Anlage hängen "
                   "nicht von dessen Länge ab).",
    quelle="Bündelplan B4, Abnahme (E-TAKT); Antwort zu KAL-8 (Tage aus den Risikoanlagen)",
    felder={"volatilitaet": toleranz(c=C, bezug="element"), "anteil": toleranz(c=C, bezug="element")},
    bausteine=["tactical_target_volatility", "slc_tak_tac.cpp:sl_tac_exposure_tv"])
def _(k):
    fenster = 30
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(600, 900)
        df = _vier(rng, n)
        laengen = [0, n // 8, n // 4]
        erg = []
        for L in laengen:
            w, _ = ruf(sl.tactical_rules, df, [{"when": np.arange(n) < L, "weights": {"G": 1.0}}],
                       {"A": 0.6, "B": 0.4})
            tv, _ = ruf(sl.tactical_target_volatility, df, w, "G", target=8.0, window=fenster, every="week")
            erg.append((np.asarray(tv.attrs["volatility"], dtype=float), np.asarray(tv.attrs["exposure"], dtype=float)))
        ab = max(laengen) + fenster + 5
        for L, (v, e) in zip(laengen[1:], erg[1:]):
            fall = f"Aufenthalt in der sicheren Anlage {L} statt {laengen[0]} Zeilen, Startwert {s}"
            k.pruefe(bool(np.isfinite(v[ab:]).all() and (e[ab:] > 0).all()), "volatilitaet", "Testdaten ohne Schätzung",
                     fall)
            k.vergleiche("volatilitaet", erg[0][0][ab:], v[ab:], fall=fall, kappa=fenster)
            k.vergleiche("anteil", erg[0][1][ab:], e[ab:], fall=fall, kappa=fenster)


@eigenschaft(
    "S-19", gesetz="Zielvolatilität mit scope = \"portfolio\": der Risikoteil des Depots ist gleich dem Risikoanteil "
                   "(exposure), an den Terminen mit exposure unter max_exposure gilt exposure · vol = target/100 (das "
                   "Ziel gilt für das Depot); der Standard scope = \"risky\" bleibt bitgleich und hält den Risikoteil "
                   "exposure · (Summe der Risikogewichte).",
    quelle="Bündelplan B4, Abnahme (Schalter aus E-TAKT trifft das Ziel im Depot, der Standard bleibt gleich); Hilfe "
           "tactical_target_volatility",
    felder={"anteil": toleranz(c=C, bezug="eins"), "standard": gleich()},
    bausteine=["tactical_target_volatility", "slc_tak_tac.cpp:sl_tac_risk_weights"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(600, 900)
        df = _vier(rng, n)
        rot = sl.tactical_rotation(df, ["A", "B", "C"], top=2, safe="G")
        for gw, wer in (({"A": 0.5, "B": 0.2, "G": 0.3}, "fest mit 30 % G"), (rot, "Rotation mit Plätzen in G")):
            for ziel, hoechst in ((8.0, 1.0), (5.0, 0.9)):
                a, _ = ruf(sl.tactical_target_volatility, df, gw, "G", target=ziel, window=30, max_exposure=hoechst,
                           every="week")
                b, _ = ruf(sl.tactical_target_volatility, df, gw, "G", target=ziel, window=30, max_exposure=hoechst,
                           every="week", scope="risky")
                c, _ = ruf(sl.tactical_target_volatility, df, gw, "G", target=ziel, window=30, max_exposure=hoechst,
                           every="week", scope="portfolio")
                fall = f"{wer}, target {ziel}, max_exposure {hoechst}, Startwert {s}"
                risk = [x for x in ("A", "B", "C") if x in a.columns]
                k.vergleiche("standard", a[risk].to_numpy(dtype=float), b[risk].to_numpy(dtype=float), fall=fall)
                e = np.asarray(c.attrs["exposure"], dtype=float)
                vol = np.asarray(c.attrs["volatility"], dtype=float)
                anteil = c[risk].to_numpy(dtype=float).sum(axis=1)
                # Zeilen, an denen das Risikoportfolio Gewichte hat (Rotation ganz in G: kein Risikoteil)
                rw = (gw[risk].to_numpy(dtype=float).sum(axis=1) if wer.startswith("Rotation")
                      else np.full(n, 0.7))
                m = (e > 0) & (rw > 0)
                k.pruefe(bool(m.sum() > n // 3), "anteil", "Testdaten ohne Risikoanteil", fall)
                k.vergleiche("anteil", e[m], anteil[m], fall=fall + ", Risikoteil des Depots = exposure", kappa=4)
                t = m & (e < hoechst) & np.r_[True, np.diff(e) != 0] & np.isfinite(vol)
                k.pruefe(bool(t.sum() > 5), "anteil", "Testdaten ohne Termine unter max_exposure", fall)
                k.vergleiche("anteil", np.full(int(t.sum()), ziel / 100.0), anteil[t] * vol[t],
                             fall=fall + ", Depotvolatilität exposure · vol = Ziel", kappa=4)
                ea = np.asarray(a.attrs["exposure"], dtype=float)
                k.vergleiche("anteil", (ea * rw)[m], a[risk].to_numpy(dtype=float).sum(axis=1)[m],
                             fall=fall + ", Standard: Risikoteil exposure · Summe der Risikogewichte", kappa=4)


@eigenschaft(
    "S-14", gesetz="tactical_simulation ohne Steuer und Kosten: nach jedem Wechseltermin stimmen die Ist-Gewichte "
                   "mit den Zielgewichten überein.",
    quelle="Strategie 5.2 (Zielerreichung); Hilfe tactical_simulation",
    felder={"gewicht": toleranz(c=C, bezug="eins")},
    bausteine=["tactical_simulation", "simulation", "slk_sim_engine.h:Engine::day_rebalance"])
def _(k):
    namen = ["A", "B", "C", "G"]
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(500, 800)
        df = _vier(rng, n)
        gp = sl.tactical_glidepath(df, {"A": 0.8, "B": 0.2}, {"A": 0.3, "B": 0.3, "C": 0.4}, every="month")
        rot = sl.tactical_rotation(df, ["A", "B", "C"], top=2, safe="G", weighting="inverse_vol", vol_window=30)
        w, _ = ruf(sl.tactical_blend, gp, rot, shares=[0.6, 0.4])
        for lag in (0, 1, 3):
            r, _ = ruf(sl.tactical_simulation, df, w, lag=lag)
            ev = pd.to_datetime(np.asarray(r["tactical"]["events"]))
            dat = pd.to_datetime(np.asarray(r["dates"]))
            ziel = r["tactical"]["weights"]
            zd = pd.to_datetime(ziel["date"]).to_numpy()
            gesamt = np.asarray(r["worth"], dtype=float)
            fall = f"lag {lag}, Startwert {s}"
            k.pruefe(len(ev) >= 6, "gewicht", f"nur {len(ev)} Wechseltermine", fall)
            ist, soll = [], []
            for e in ev:
                i = int(np.flatnonzero(dat == e)[0])
                j = int(np.searchsorted(zd, e.to_datetime64(), side="right") - 1)
                ist.append([float(np.asarray(r["report"][a]["worth"])[i]) / gesamt[i] for a in namen])
                soll.append([float(ziel[a].iloc[j]) for a in namen])
            ist, soll = np.array(ist), np.array(soll)
            k.pruefe(bool(((soll > 0.01) & (soll < 0.99)).any()), "gewicht", "Zielgewichte nur 0 oder 1", fall)
            k.vergleiche("gewicht", soll, ist, fall=fall, kappa=1)


@eigenschaft(
    "S-15", gesetz="tactical_rules: die erste zutreffende Regel gewinnt (sonst default); zwei Regeln, die sich "
                   "ausschließen, dürfen getauscht werden.",
    quelle="Hilfe tactical_rules", felder={"gewicht": gleich()}, bausteine=["tactical_rules"])
def _(k):
    namen = ["A", "B", "C"]
    wgt = [{"A": 0.5, "B": 0.5}, {"A": 0.25, "B": 0.5, "C": 0.25}, {"C": 1.0}]
    vor = {"B": 0.25, "C": 0.75}
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(300, 700)
        df = kurse(rng, n, ("A", "B", "C"))
        z1 = signale(rng, n, 0.3, lauf=15)
        z2 = signale(rng, n, 0.5, lauf=15) & ~z1
        sig = {"buy": signale(rng, n, 0.5, lauf=12), "sell": signale(rng, n, 0.5, lauf=12)}
        zs = np.asarray(sl.signal_state(sig), dtype=bool)
        df["x2"] = z2.astype(float)
        # Regeln mit Wahrheitsfeld, Ausdruck (über Spalten) und Signal; die Regeln dürfen sich überschneiden
        regeln = [{"when": z1, "weights": wgt[0]}, {"when": "x2 > 0.5", "weights": wgt[1]}, {"when": sig, "weights": wgt[2]}]
        bed = [z1, z2, zs]
        erw = np.tile([vor.get(a, 0.0) for a in namen], (n, 1))
        gewaehlt = np.full(n, -1)
        for i in (2, 1, 0):
            erw[bed[i]] = [wgt[i].get(a, 0.0) for a in namen]
            gewaehlt[bed[i]] = i
        r, _ = ruf(sl.tactical_rules, df, regeln, vor)
        fall = f"Startwert {s}"
        k.pruefe(bool((gewaehlt == 0).any() and (gewaehlt == 1).any() and (gewaehlt == 2).any() and
                      (gewaehlt == -1).any() and (z1 & zs).any()), "gewicht", "Testdaten ohne Überschneidung", fall)
        k.vergleiche("gewicht", erw, _matrix(r, namen), fall=fall + ", erste zutreffende Regel")
        # sich ausschließende Regeln: Reihenfolge tauschen
        ausg = [{"when": z1, "weights": wgt[0]}, {"when": z2, "weights": wgt[1]},
                {"when": ~z1 & ~z2 & (rng.random(n) < 0.4), "weights": wgt[2]}]
        for p in ([0, 1, 2], [2, 1, 0], [1, 2, 0]):
            a, _ = ruf(sl.tactical_rules, df, [ausg[i] for i in p], vor)
            if p == [0, 1, 2]:
                ref = _matrix(a, namen)
            k.vergleiche("gewicht", ref, _matrix(a, namen), fall=fall + f", Reihenfolge {p}")


# ---------------------------------------------------------------------------------------------------------------------
# Auslöser, Momentum-Score, lag
# ---------------------------------------------------------------------------------------------------------------------

def _ausloeser_erwartet(lev, schwelle):
    """|Hebel − zuletzt gehaltener Hebel| > Schwelle (Prozent des Hebels); Bezug: erster Wert ohne NA, danach der
    Hebel am letzten Auslösetag; fehlende Werte lösen nicht aus."""
    out = np.zeros(len(lev), dtype=bool)
    ref = np.nan
    for i, v in enumerate(lev):
        if np.isnan(v):
            continue
        if np.isnan(ref):
            ref = v
            continue
        if abs(v - ref) > schwelle / 100.0:
            out[i] = True
            ref = v
    return out


def _hebel(rng, n):
    """Hebelreihe auf einem Raster von 1/64 (alle Differenzen exakt), mit fehlenden Werten am Anfang und in der Mitte."""
    v = np.cumsum(rng.integers(-3, 4, n)) / 64.0 + 1.0
    v[: int(rng.integers(0, 4))] = np.nan
    v[rng.integers(5, n, 4)] = np.nan
    return v


@eigenschaft(
    "S-16", gesetz="rebalance_trigger \"abs_leverage\": Auslöser genau dann, wenn |Zielhebel − zuletzt gehaltener "
                   "Hebel| > threshold (threshold in Prozentpunkten des Hebels; Gleichheit löst nicht aus; der "
                   "zuletzt gehaltene Hebel ist der Hebel am letzten Auslösetag, auch bei type = \"combined\" mit "
                   "mehreren abs_leverage-Teilauslösern).",
    quelle="Hilfe rebalance_trigger; Bündelplan B4, Abnahme (Auslöser nach der Regel)",
    felder={"ausloeser": gleich()}, bausteine=["rebalance_trigger", "slc_sim_chk.cpp:sl_trig_run"])
def _(k):
    for s in k.startwerte(4, 12):
        rng = k.rng(s)
        n = k.anzahl(300, 800)
        lev = _hebel(rng, n)
        for schwelle in (12.5, 6.25, 3.125):         # Vielfache des Rasters: Gleichheit kommt oft vor
            d = pd.DataFrame({"target_leverage": lev})
            r, _ = ruf(sl.rebalance_trigger, d, "abs_leverage", threshold=schwelle)
            erw = _ausloeser_erwartet(lev, schwelle)
            fall = f"threshold {schwelle}, Startwert {s}"
            k.pruefe(bool(erw.sum() > 5), "ausloeser", "Testdaten ohne Auslöser", fall)
            k.vergleiche("ausloeser", erw, np.asarray(r["rebal_trigger"], dtype=bool), fall=fall)
        # zwei Teilauslöser (oder-verknüpft): gemeinsamer gehaltener Hebel, ausgelöst bei der kleineren Schwelle
        d = pd.DataFrame({"hebel": lev})
        sub = [dict(type="abs_leverage", threshold=6.25, lev_col="hebel"),
               dict(type="abs_leverage", threshold=25.0, lev_col="hebel")]
        r, _ = ruf(sl.rebalance_trigger, d, "combined", triggers=sub, combine="or")
        erw = _ausloeser_erwartet(lev, 6.25)
        k.vergleiche("ausloeser", erw, np.asarray(r["rebal_trigger"], dtype=bool),
                     fall=f"combined (or) aus abs_leverage 6,25 und 25, Startwert {s}")


@eigenschaft(
    "S-17", gesetz="momentum_score mit weights = (3, 1, 0,5, 0,25) zu lookbacks (1, 3, 6, 12) gleicht \"13612w\" bis "
                   "auf Rundung.",
    quelle="Hilfe momentum_score", felder={"score": toleranz(c=C, bezug="element")}, bausteine=["momentum_score"])
def _(k):
    wg = [3.0, 1.0, 0.5, 0.25]
    lb = [1, 3, 6, 12]
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = k.anzahl(700, 1100)
        df = pd.DataFrame({"date": pd.date_range("2016-01-01", periods=n).date})
        for a in ("A", "B"):
            df[a] = 100.0 * np.cumprod(1.0 + rng.normal(3e-4, 0.012, n))
        a, _ = ruf(sl.momentum_score, df, ["A", "B"], type="13612w")
        b, _ = ruf(sl.momentum_score, df, ["A", "B"], lookbacks=lb, weights=wg)
        a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
        # Kondition der gewichteten Summe: Σ|w r| / |Σ w r| je Element (Summen mit Wert 0 sind ausgenommen)
        r = [np.asarray(ruf(sl.momentum_score, df, ["A", "B"], lookbacks=[m], type="average")[0], dtype=float)
             for m in lb]
        T = np.stack([w * x for w, x in zip(wg, r)])
        kap = 4.0
        for i, j in zip(*np.where(np.isfinite(T).all(axis=0))):
            kk = kappa_summe(T[:, i, j])
            if np.isfinite(kk):
                kap = max(kap, kk)
        fall = f"Startwert {s}"
        k.pruefe(bool(np.isfinite(a).sum() > n // 2 and np.nanstd(a) > 0), "score", "Testdaten ohne Score", fall)
        k.vergleiche("score", a, b, fall=fall, kappa=kap)


_LAG_BAUSTEINE = [v for v in _VARIANTEN if "lag" not in v[1]]


@eigenschaft(
    "S-18", gesetz="lag = 0 gibt einen Hinweis und dieselben Zahlen wie heute (lag = 0 gleicht dem Standard, und lag = "
                   "m verschiebt die Signale um m Zeilen: die ersten m Zeilen sind FALSE).",
    quelle="Bündelplan B4, Abnahme (E-LAG)",
    felder={"signal": gleich()}, bausteine=["signal_*"])
def _(k):
    meldungen = 0
    for s in k.startwerte(2, 4):
        rng = k.rng(s)
        n = k.anzahl(300, 500)
        x, y = _preise(rng, n), _zweite_reihe(rng, n)
        for v in _LAG_BAUSTEINE:
            name, par = v
            par = dict(par)
            if name == "cross":
                par["y"] = y
            f = _FUNKTION[name]
            # Standard (ohne lag) und lag = 0 ausdrücklich: gleiche Zahlen; Hinweise zählen
            a, ma = ruf(f, x, **par)
            b, mb = ruf(f, x, lag=0, **par)
            meldungen += int(bool(ma)) + int(bool(mb))
            for g in ("buy", "sell"):
                k.vergleiche("signal", np.asarray(a[g], dtype=bool), np.asarray(b[g], dtype=bool),
                             fall=f"{_name(v)}, {g}, Standard gegen lag = 0, Startwert {s}")
            for m in (1, 3):
                c, _ = ruf(f, x, lag=m, **par)
                for g in ("buy", "sell"):
                    erw = np.r_[np.zeros(m, dtype=bool), np.asarray(b[g], dtype=bool)[:-m]]
                    k.vergleiche("signal", erw, np.asarray(c[g], dtype=bool),
                                 fall=f"{_name(v)}, {g}, lag {m} gegen lag = 0 verschoben, Startwert {s}")
    # Der Hinweis darf einmal je Sitzung kommen: es genügt, dass lag = 0 irgendwo einen Hinweis gab.
    k.pruefe(meldungen > 0, "signal", "lag = 0 ergab nie einen Hinweis")
