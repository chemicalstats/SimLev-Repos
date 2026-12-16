"""Eigenschaften der Indikatoren (indicator_*, series_trading_days): Abschneiden, Skalierung, Handelstage, Grenzfälle,
Vertauschung, Störung, Wiederholung. Quellen: Hilfe der Funktionen, Strategie 5.2/5.3 (Strategie nach Stufe 1),
Bündelplan der Stufe 2 (Abnahmen von B1 und B4)."""
from __future__ import annotations

import math

import numpy as np
import pandas as pd

import simlev as sl
from gemeinsam import (EPS, ab_index, eigenschaft, gleich, kalendertage, kappa_schaetzer, kappa_stoerung, kopie, kurse,
                       ruf, skaliere, stoere_spalten, toleranz, vertausche_spalten)

BUCHSTABE = "I"
GRUPPE = "Indikatoren"

# Schranke der Toleranzfelder: c · κ · eps mit c = 16 (Vorbild _sim_simulation.py); κ je Eigenschaft aus der Aufgabe.
C = 16


# ---------------------------------------------------------------------------------------------------------------------
# Hilfen der Gruppe
# ---------------------------------------------------------------------------------------------------------------------

# Aufrufe der Indikatoren: (Funktion, feste Argumente, Fenster w, Klassen der Ausgabespalten). Klassen:
#   preis  Preiseinheit: skaliert mit dem Faktor der Kurse
#   quad   Preiseinheit zum Quadrat (Varianz, Kovarianz): skaliert mit dem Quadrat des Faktors
#   frei   ohne Preiseinheit: ändert sich nicht
#   frei_d wie frei, aber stufig (Rang, Vorzeichen, Zähler, Richtung): bei beliebigem Faktor kann Rundung die Stufe
#          kippen, daher nur für Faktoren 2^k und nicht in den Toleranztests
# Die Klasse gilt für den Teil des Spaltennamens nach dem Punkt ("A.pctb" -> "pctb"); "" für Spalten ohne Zusatz.
# w ist das Fenster in Zeilen (κ der Skalierungs- und Störungstests); y = "B" gibt die Vergleichsreihe.
_V = [
    ("ma", dict(n=10, method="sma"), 10, "preis"),
    ("ma", dict(n=10, method="wma"), 10, "preis"),
    ("ma", dict(n=10, method="ema"), 10, "preis"),
    ("ma", dict(n=10, method="wilder"), 10, "preis"),
    ("ma", dict(n=9, method="hma"), 9, "preis"),
    ("ma", dict(n=6, method="dema"), 6, "preis"),
    ("ma", dict(n=5, method="tema"), 5, "preis"),
    ("ma", dict(n=8, method="zlema"), 8, "preis"),
    ("ma", dict(n=7, method="median"), 7, "preis"),
    ("ma", dict(n=9, method="alma"), 9, "preis"),
    ("ma", dict(n=5, method="tillson"), 5, "preis"),
    ("ma", dict(n=6, method="tillson_gd"), 6, "preis"),
    ("adaptive_ma", dict(n=10, method="kama"), 10, "preis"),
    ("adaptive_ma", dict(n=16, method="frama"), 16, "preis"),
    ("rsi", dict(n=14), 14, "frei"),
    ("rsi", dict(n=14, method="cutler"), 14, "frei"),
    ("rsi", dict(n=14, method="chande"), 14, "frei"),
    ("rsi", dict(method="ehlers"), "kappa", "frei"),
    ("stochastic", dict(n=14), 14, "frei"),
    ("stochastic", dict(n=14, scale="williams"), 14, "frei"),
    ("stochastic", dict(n=10, source="rsi"), 10, "frei"),
    ("bands", dict(type="bollinger", n=20), 20, {"lower": "preis", "middle": "preis", "upper": "preis",
                                                 "pctb": "frei", "width": "frei"}),
    ("bands", dict(type="keltner", n=20), 20, {"lower": "preis", "middle": "preis", "upper": "preis",
                                               "pctb": "frei", "width": "frei"}),
    ("bands", dict(type="donchian", n=10), 10, {"lower": "preis", "middle": "preis", "upper": "preis",
                                                "pctb": "frei", "width": "frei"}),
    ("bands", dict(type="envelope", n=10, k=0.05, ma="sma"), 10, {"lower": "preis", "middle": "preis",
                                                                  "upper": "preis", "pctb": "frei", "width": "frei"}),
    ("roc", dict(n=5), 5, "frei"),
    ("roc", dict(n=5, type="log"), 5, "frei"),
    ("roc", dict(n=5, type="diff"), 5, "preis"),
    ("roc", dict(n=5, type="sign"), 5, "frei_d"),
    # seit 1.7.1: Beschleunigung (accel; Fenster n + k bzw. n + k + smooth)
    ("roc", dict(n=5, accel=5), 10, "frei"),
    ("roc", dict(n=5, type="log", accel=3, smooth=4), 12, "frei"),
    ("roc", dict(n=5, type="diff", accel=5), 10, "preis"),
    ("roc", dict(n=4, type="sign", accel=2), 6, "frei_d"),
    ("volatility", dict(n=10, ppy=252), 10, "frei"),
    ("volatility", dict(method="ewma", ppy=252), 30, "frei"),
    ("volatility", dict(method="chaikin"), 10, "frei"),
    ("volatility", dict(n=10, ppy=252, output="percentile"), 10, "frei_d"),
    ("drawdown", dict(), 30, "frei"),
    ("drawdown", dict(window=20), 20, "frei"),
    ("drawdown", dict(output="duration"), 30, "frei_d"),
    ("drawdown", dict(output="max", n=30), 30, "frei"),
    ("drawdown", dict(output="ulcer", n=30), 30, "frei"),
    ("drawdown", dict(output="vix_fix"), 22, "frei"),
    ("atr", dict(n=10), 10, "preis"),
    ("atr", dict(n=10, output="natr"), 10, "frei"),
    ("rolling", dict(n=10, stat="sum"), 10, "preis"),
    ("rolling", dict(n=10, stat="mean"), 10, "preis"),
    ("rolling", dict(n=10, stat="min"), 10, "preis"),
    ("rolling", dict(n=10, stat="max"), 10, "preis"),
    ("rolling", dict(n=10, stat="range"), 10, "preis"),
    ("rolling", dict(n=10, stat="sd"), 10, "preis"),
    ("rolling", dict(n=10, stat="var"), 10, "quad"),
    ("rolling", dict(n=10, stat="zscore", sample=True), 10, "frei"),
    ("rolling", dict(n=10, stat="wilder_sum"), 10, "preis"),
    ("quantile", dict(n=10, stat="median"), 10, "preis"),
    ("quantile", dict(n=10, stat="quantile", prob=0.3), 10, "preis"),
    ("quantile", dict(n=10, stat="mad"), 10, "preis"),
    ("quantile", dict(n=10, stat="percent_rank"), 10, "frei_d"),
    ("correlation", dict(n=10, y="B"), 10, "frei"),
    ("correlation", dict(n=10, y="B", output="cov"), 10, "quad"),
    ("cci", dict(n=10), 10, "frei"),
    ("macd", dict(), 26, "preis"),
    ("macd", dict(scale="percent"), 26, "frei"),
    ("trix", dict(n=5), 15, "frei"),
    ("adx", dict(n=10), 20, "frei"),
    ("aroon", dict(n=10), 10, "frei_d"),
    ("ichimoku", dict(), 52, "preis"),
    ("regression", dict(n=10, output="slope"), 10, "preis"),
]


def _klasse(v, spalte):
    kl = v[3]
    if isinstance(kl, dict):
        return kl[spalte.split(".", 1)[1]]
    return kl


def _name(v):
    return "indicator_" + v[0] + "".join(f", {a}={b}" for a, b in v[1].items())


def _ind(v, d, spalten=("A",), **ueber):
    """Ruft den Indikator der Tabelle d auf (Tabellenform); gibt den DataFrame ohne Meldungen zurück."""
    kw = dict(v[1])
    kw.update(ueber)
    r, _ = ruf(getattr(sl, "indicator_" + v[0]), d, columns=list(spalten), **kw)
    return r


def _positiv(v, spalte):
    """Spalten, deren Werte nicht durch 0 gehen (Mittel, Bänder, ATR, Fensterstatistik, Quantile): dort misst die
    Schranke am Element. Oszillatoren und Differenzen (RSI, Stochastik, %B, MACD, Steigung, ...) laufen durch oder nahe
    0; dort wächst die Auslöschung mit dem Kehrwert des Werts, die Schranke misst am größten Wert des Felds."""
    if _klasse(v, spalte) not in ("preis", "quad"):
        return False
    if v[0] in ("roc", "macd", "regression") or v[1].get("output") == "cov":
        return False
    return True


def _soll(x, klasse, f):
    """Erwartete Werte nach Skalierung der Kurse mit f (NA bleibt NA; die Kernrückgabe trägt NaN mit Signalbit, das
    beim Multiplizieren eine Warnung auslöst)."""
    with np.errstate(invalid="ignore"):
        return x * f if klasse == "preis" else x * f * f if klasse == "quad" else x


def _sauber(a):
    """Zahlenfeld mit gewöhnlichem NaN (die Kernrückgabe trägt NaN mit Signalbit, das in Rechnungen warnt)."""
    a = np.array(a, dtype=float)
    a[np.isnan(a)] = np.nan
    return a


def _werte(r):
    """Ergebnistabelle als {Spalte: Zahlenfeld} ohne date."""
    return {c: _sauber(r[c].to_numpy(dtype=float)) for c in r.columns if c != "date"}


def _daten(rng, n, spalten=("A", "B"), vol=0.012):
    """Kurse ohne Drift um 100 (Irrfahrt); Tabelle mit date und den Spalten."""
    return kurse(rng, n, spalten, drift=0.0, vol=vol)


def _endlich(k, w, text):
    """Voraussetzung: die Ergebnisse enthalten endliche Werte (der Test greift)."""
    return k.pruefe(any(np.isfinite(x).any() for x in w.values()), "wert", text)


def _ffill_nach(maske, werte):
    """Ergebnis der Handelstage (Länge = Zahl der True in maske) auf alle Zeilen, an den übrigen Zeilen der Vorwert."""
    n = len(maske)
    out = np.full(n, np.nan)
    out[maske] = werte
    idx = np.where(maske, np.arange(n), 0)
    np.maximum.accumulate(idx, out=idx)
    return out[idx]


def _kalender(rng, n_tage, spalten=("A", "B"), vol=0.012, feiertage=0.06):
    """Tabelle mit allen Kalendertagen (Montag beginnend): an Werktagen schwankt der Kurs, an Samstagen, Sonntagen und
    an zufälligen Feiertagen steht der Kurs des Vortags (so erkennen die Indikatoren die Handelstage). Gibt
    (Tabelle, Maske der Handelstage) zurück."""
    tage = kalendertage(n_tage, "2015-01-05")
    handel = np.array([t.weekday() < 5 for t in tage])
    frei = rng.random(n_tage) < feiertage
    frei[0] = False
    handel &= ~frei
    df = pd.DataFrame({"date": tage})
    for j, a in enumerate(spalten):
        z = rng.standard_normal(n_tage) * vol
        lr = np.where(handel, z, 0.0)
        df[a] = 100.0 * np.exp(np.cumsum(lr))
    return df, handel


def _roh(rng, n, spalten=("A", "B"), vol=0.012, feiertage=0.06):
    """Rohtabelle nur mit Werktagen: an einem eigenen Feiertag je Spalte steht NA. Gibt (Tabelle, {Spalte: Maske der
    Handelstage dieser Spalte}) zurück."""
    d = _daten(rng, n, spalten, vol)
    masken = {}
    for a in spalten:
        fr = rng.random(n) < feiertage
        fr[:3] = False
        v = d[a].to_numpy().copy()
        v[fr] = np.nan
        d[a] = v
        masken[a] = ~fr
    return d, masken


def _zeilen(r, maske):
    """Zeilen der Ergebnistabelle an den Handelstagen (maske) als {Spalte: Feld}."""
    return {c: r[c].to_numpy(dtype=float)[maske] for c in r.columns if c != "date"}


# ---------------------------------------------------------------------------------------------------------------------
# Abschneiden, Skalierung, Handelstage
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "I-01", gesetz="Abschneidetest: Indikatorwerte bis Tag t ändern sich nicht, wenn die Daten nach t entfernt oder "
                   "verändert werden (fester ppy, wo annualisiert).",
    quelle="Strategie 5.2 (Abschneidetest); erklärte Ausnahme ppy aus der ganzen Reihe (KAL-8)", gilt="heute",
    felder={"wert": gleich()}, bausteine=["indicator_*", "slk_ind_core.h"])
def _(k):
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        n = k.anzahl(260, 500)
        d = _daten(rng, n)
        for v in _V:
            voll = _werte(_ind(v, d))
            _endlich(k, voll, f"{_name(v)}: nie ein endlicher Wert (Test greift nicht)")
            for t in (int(0.55 * n), int(0.8 * n)):
                for art in ("entfernen", "aendern"):
                    d2 = ab_index(d, t, rng, ("A", "B"), art=art)
                    teil = _werte(_ind(v, d2))
                    for c, x in voll.items():
                        k.vergleiche("wert", x[:t], teil[c][:t], fall=f"{_name(v)}, {c}, {art} ab Zeile {t}, "
                                                                      f"Startwert {s}")


@eigenschaft(
    "I-02", gesetz="Kurse mal 2^k: Indikatoren ohne Preiseinheit (RSI, Stochastik, %B, ROC, Volatilität der "
                   "Log-Renditen, Drawdown-Tiefe) bleiben bitgleich, solche mit Preiseinheit (Mittel, Bänder, ATR) "
                   "skalieren genau mit 2^k (Varianz und Kovarianz mit 2^(2k)).",
    quelle="Strategie 5.2 (Skalierung)", gilt="heute", felder={"wert": gleich()},
    bausteine=["indicator_*"])
def _(k):
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        d = _daten(rng, k.anzahl(260, 500))
        for v in _V:
            a = _werte(_ind(v, d))
            _endlich(k, a, f"{_name(v)}: nie ein endlicher Wert (Test greift nicht)")
            for e in (-9, 7, 20):
                f = 2.0 ** e
                b = _werte(_ind(v, skaliere(d, ["A", "B"], f)))
                for c, x in a.items():
                    kl = _klasse(v, c)
                    soll = _soll(x, kl, f)
                    k.vergleiche("wert", soll, b[c], fall=f"{_name(v)}, {c} ({kl}), Faktor 2^{e}, Startwert {s}")


@eigenschaft(
    "I-03", gesetz="Kurse mal beliebige Konstante: wie bei 2^k bis auf Rundung (die Schranke wächst mit dem Fenster).",
    quelle="Strategie 5.2 (Skalierung)", gilt="heute",
    felder={"wert": toleranz(c=C, bezug="feld")}, bausteine=["indicator_*"])
def _(k):
    # Jeder Kurs wird beim Skalieren einmal gerundet (relativ eps/2); Differenzen und Verhältnisse benachbarter Kurse
    # verstärken das um den Kehrwert der Tagesschwankung. Die Schranke c·κ·eps (κ = Fenster) misst am größten Wert des
    # Felds. Stufige Spalten (frei_d) fehlen: dort kann Rundung eine Stufe kippen. Der RSI nach Ehlers bildet CU und CD
    # aus Differenzen von Laguerre-Stufen, die im Anlauf fast gleich sind: dort gilt κ = kappa_schaetzer und die ersten
    # fünf Werte zählen nicht (Auslöschung im Anlauf wächst mit dem Quadrat des Verhältnisses Kurs zu Änderung).
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        d = _daten(rng, k.anzahl(260, 500))
        for v in _V:
            a = _werte(_ind(v, d))
            kap = kappa_schaetzer(d, spalten=["A"]) if v[2] == "kappa" else v[2]
            for f in (rng.uniform(0.3, 40.0), rng.uniform(0.01, 0.2)):
                b = _werte(_ind(v, skaliere(d, ["A", "B"], f)))
                for c, x in a.items():
                    kl = _klasse(v, c)
                    if kl == "frei_d":
                        continue
                    soll = _soll(x, kl, f)
                    y = b[c]
                    if v[2] == "kappa":
                        ab = np.flatnonzero(np.isfinite(soll))[5:]
                        soll, y = soll[ab], y[ab]
                    k.vergleiche("wert", soll, y, kappa=kap, fall=f"{_name(v)}, {c} ({kl}), Faktor {f:.4g}, "
                                                                  f"Startwert {s}")


@eigenschaft(
    "I-04", gesetz="Rechnung nur auf Handelstagen, an den übrigen Zeilen der Vorwert: bei einer Tabelle mit allen "
                   "Kalendertagen (Wochenenden und Feiertage mit unverändertem Kurs) gibt der Indikator an den "
                   "Handelstagen dieselben Werte wie auf der Reihe nur der Handelstage und an den übrigen Zeilen "
                   "den Wert der Vorzeile; bei einem Vektor mit der Maske trading ebenso, gleichgültig, was an den "
                   "übrigen Zeilen steht.",
    quelle="Hilfe indicator_ma (Eingabe, trading)", gilt="heute", felder={"wert": gleich()},
    bausteine=["indicator_*", "series_trading_days", "slk_gka_handel.h:trading_mask"])
def _(k):
    for s in k.startwerte(2, 5):
        rng = k.rng(s)
        n_tage = k.anzahl(420, 800)
        d, handel = _kalender(rng, n_tage)
        k.pruefe(not handel.all() and handel.sum() > 200, "wert", "zu wenige oder keine Nichthandelstage")
        m, _ = ruf(sl.series_trading_days, d, "A")
        k.vergleiche("wert", handel, np.asarray(m, dtype=bool), fall=f"series_trading_days, Startwert {s}",
                     art=gleich())
        dc = d[handel].reset_index(drop=True)
        for v in _V:
            voll = _werte(_ind(v, d))
            komp = _werte(_ind(v, dc))
            _endlich(k, komp, f"{_name(v)}: nie ein endlicher Wert (Test greift nicht)")
            for c, x in voll.items():
                k.vergleiche("wert", _ffill_nach(handel, komp[c]), x, fall=f"{_name(v)}, {c}, Tabelle, Startwert {s}")
        # Vektor mit Maske: die Zeilen außerhalb der Maske tragen beliebige Werte
        x = d["A"].to_numpy().copy()
        x[~handel] = rng.uniform(1.0, 1e4, int((~handel).sum()))
        for nm, kw in (("ma", dict(n=10, method="sma")), ("ma", dict(n=10, method="ema")),
                       ("rsi", dict(n=14)), ("roc", dict(n=5)), ("volatility", dict(n=10, ppy=252)),
                       ("drawdown", dict()), ("atr", dict(n=10))):
            f = getattr(sl, "indicator_" + nm)
            r, _ = ruf(f, x, trading=handel, **kw)
            rc, _ = ruf(f, x[handel], **kw)
            k.vergleiche("wert", _ffill_nach(handel, np.asarray(rc, dtype=float)), np.asarray(r, dtype=float),
                         fall=f"indicator_{nm} {kw}, Vektor mit Maske, Startwert {s}")


@eigenschaft(
    "I-05", gesetz="Rohtabelle mit NA am eigenen Feiertag gibt an den Handelstagen dieselben Werte wie die "
                   "Handelstagsreihe (die Tabelle ohne die Feiertagszeilen).",
    quelle="Bündelplan B1, Abnahme (Tabellenform)",
    felder={"wert": gleich()}, bausteine=["indicator_*", "slk_gka_handel.h:trading_mask_gemeinsam"])
def _(k):
    for s in k.startwerte(2, 5):
        rng = k.rng(s)
        d, masken = _roh(rng, k.anzahl(300, 600))
        k.pruefe(not masken["A"].all(), "wert", "kein Feiertag in den Testdaten")
        for v in _V:
            # nur die Spalte A mit ihren Handelstagen; bei der Korrelation gilt der Schnitt beider Spalten
            maske = masken["A"] & masken["B"] if "y" in v[1] else masken["A"]
            roh = _zeilen(_ind(v, d), maske)
            reihe = d[maske].reset_index(drop=True)
            ref = _werte(_ind(v, reihe))
            _endlich(k, ref, f"{_name(v)}: nie ein endlicher Wert (Test greift nicht)")
            for c, x in ref.items():
                k.vergleiche("wert", x, roh[c], fall=f"{_name(v)}, {c}, Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# Einzelne Indikatoren: Rollierende Statistik, Korrelation, Mittel, Quantile
# ---------------------------------------------------------------------------------------------------------------------

def _mit_luecken(rng, n, anzahl=3, laenge=4):
    """Kursreihe mit einigen Abschnitten nicht endlicher Werte (NA, Inf), damit der Neuanlauf mitgeprüft wird."""
    x = _daten(rng, n, ("A",))["A"].to_numpy().copy()
    for i, p in enumerate(rng.choice(np.arange(20, n - 20), anzahl, replace=False)):
        x[p:p + laenge] = np.nan if i % 2 == 0 else np.inf
    return x


@eigenschaft(
    "I-06", gesetz="indicator_rolling: \"mean\" = \"sum\" / n Bit für Bit, \"range\" = \"max\" − \"min\".",
    quelle="Hilfe indicator_rolling", gilt="heute", felder={"wert": gleich()},
    bausteine=["indicator_rolling", "slk_ind_roll.h"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(300, 600)
        for lueck in (False, True):
            x = _mit_luecken(rng, n) if lueck else _daten(rng, n, ("A",))["A"].to_numpy()
            for w in (2, 3, 7, 10, 33):
                def st(stat):
                    r, _ = ruf(sl.indicator_rolling, x, n=w, stat=stat)
                    return _sauber(r)
                summe, mittel, hoch, tief, spanne = st("sum"), st("mean"), st("max"), st("min"), st("range")
                k.pruefe(np.isfinite(mittel).sum() > n // 2, "wert", "zu wenige endliche Werte")
                fall = f"n={w}, Lücken {lueck}, Startwert {s}"
                k.vergleiche("wert", summe / w, mittel, fall=f"mean = sum / n, {fall}")
                k.vergleiche("wert", hoch - tief, spanne, fall=f"range = max - min, {fall}")


def _flach(rng, n, hoehe, von, bis):
    x = _daten(rng, n, ("A",))["A"].to_numpy().copy()
    x[von:bis] = hoehe
    return x


@eigenschaft(
    "I-07", gesetz="indicator_correlation: Werte in [−1, 1], konstante Reihe im Fenster gibt NA, cor(x, y) = cor(y, x).",
    quelle="Hilfe indicator_correlation; Strategie 5.2 (Vertauschung)", gilt="heute",
    felder={"wert": toleranz(c=C, bezug="eins")}, bausteine=["indicator_correlation", "slk_ind_stat.h"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(300, 600)
        for w in (3, 10, 25):
            d = _daten(rng, n)
            # y fast eine Vielfaches von x: Werte bei ±1, die Begrenzung muss greifen
            d["C"] = 3.7 * d["A"].to_numpy() + 1e-9 * rng.standard_normal(n)
            d["D"] = 5.0 - 0.01 * d["A"].to_numpy() + 1e-9 * rng.standard_normal(n)
            for ya, xa in (("B", "A"), ("C", "A"), ("D", "A")):
                r, _ = ruf(sl.indicator_correlation, d, y=ya, columns=[xa], n=w)
                u = r[xa].to_numpy(dtype=float)
                f = np.isfinite(u)
                k.pruefe(f.sum() > n // 2, "wert", "zu wenige endliche Werte")
                k.pruefe(bool(np.all(np.abs(u[f]) <= 1.0)), "wert", f"Wert außerhalb [-1, 1] ({xa}, {ya}, n={w}, "
                                                                     f"größter {np.abs(u[f]).max()!r})")
                r2, _ = ruf(sl.indicator_correlation, d, y=xa, columns=[ya], n=w)
                k.vergleiche("wert", u, r2[ya].to_numpy(dtype=float), kappa=w,
                             fall=f"cor({xa},{ya}) gegen cor({ya},{xa}), n={w}, Startwert {s}")
            # konstante Reihe im Fenster: NA (x konstant, y konstant), mit verschiedenen Höhen
            for hoehe in (100.0, 123.45, 0.1, 1e5 + 0.3):
                von, bis = 100, 100 + w + 40
                for seite in ("x", "y"):
                    d2 = d.copy()
                    d2["F"] = _flach(rng, n, hoehe, von, bis)
                    if seite == "x":
                        r, _ = ruf(sl.indicator_correlation, d2, y="B", columns=["F"], n=w)
                        u = r["F"].to_numpy(dtype=float)
                    else:
                        r, _ = ruf(sl.indicator_correlation, d2, y="F", columns=["B"], n=w)
                        u = r["B"].to_numpy(dtype=float)
                    drin = np.arange(von + w - 1, bis)           # Fenster liegt ganz im flachen Abschnitt
                    k.pruefe(bool(np.all(np.isnan(u[drin]))), "wert",
                             f"konstante Reihe ({seite}, Höhe {hoehe}, n={w}) gibt nicht überall NA: erster Wert "
                             f"{u[drin][~np.isnan(u[drin])][:1]}")
                    k.pruefe(bool(np.isfinite(u[bis + w + 2:]).any()), "wert", "nach dem flachen Abschnitt kein Wert")


@eigenschaft(
    "I-08", gesetz="Wertebereiche: RSI und Stochastik %K, %D liegen in [0, 100], Williams %R in [−100, 0], CMO in "
                   "[−100, 100], die Drawdown-Tiefe ist ≤ 0 (auch auf monotonen, flachen und stark springenden Reihen).",
    quelle="Hilfe indicator_rsi, indicator_stochastic, indicator_drawdown", gilt="heute",
    felder={"wert": gleich()}, bausteine=["indicator_rsi", "indicator_stochastic", "indicator_drawdown",
                                          "slk_ind_mom.h"])
def _(k):
    def pruef(name, r, lo, hi, fall):
        for c, u in _werte(r).items():
            f = np.isfinite(u)
            k.pruefe(bool(f.any()), "wert", f"{name} {fall}: nie ein endlicher Wert (Test greift nicht)")
            if f.any():
                k.pruefe(bool(np.all((u[f] >= lo) & (u[f] <= hi))), "wert",
                         f"{name} {c} außerhalb [{lo}, {hi}]: kleinster {u[f].min()!r}, größter {u[f].max()!r}", fall)

    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = k.anzahl(260, 600)
        z = rng.standard_normal(n)
        reihen = {
            "Irrfahrt": 100 * np.exp(np.cumsum(0.01 * z)),
            "steigend": 100 * np.exp(np.cumsum(0.01 + 0.001 * np.abs(z))),
            "fallend": 100 * np.exp(-np.cumsum(0.01 + 0.001 * np.abs(z))),
            "mit flachem Stück": np.r_[100 * np.exp(np.cumsum(0.01 * z[:100])), np.full(60, 100 * np.exp(0.01 * z[:100].sum())),
                                       100 * np.exp(0.01 * z[:100].sum() + np.cumsum(0.01 * z[100:n - 160]))],
            "Sprünge": 100 * np.exp(np.cumsum(0.3 * z * (rng.random(n) < 0.05) + 0.001 * z)),
            "kleine Kurse": 1e-6 * np.exp(np.cumsum(0.02 * z)),
            "große Kurse": 1e12 * np.exp(np.cumsum(0.02 * z)),
            "gerundet": np.round(100 * np.exp(np.cumsum(0.004 * z)), 1),
        }
        for nm, x in reihen.items():
            d = pd.DataFrame({"date": pd.date_range("2015-01-05", periods=len(x), freq="B").date, "A": x})
            fall = f"Reihe {nm}, Startwert {s}"
            for w in (2, 14):
                for meth in ("wilder", "cutler"):
                    pruef(f"RSI {meth} n={w}", _ind(("rsi", dict(n=w, method=meth), w, ""), d), 0.0, 100.0, fall)
                pruef(f"CMO n={w}", _ind(("rsi", dict(n=w, method="chande"), w, ""), d), -100.0, 100.0, fall)
                pruef(f"Stochastik n={max(w, 2)}", _ind(("stochastic", dict(n=max(w, 2)), w, ""), d), 0.0, 100.0, fall)
                pruef(f"Stochastik auf RSI n={max(w, 2)}",
                      _ind(("stochastic", dict(n=max(w, 2), source="rsi"), w, ""), d), 0.0, 100.0, fall)
                pruef(f"Williams %R n={max(w, 2)}",
                      _ind(("stochastic", dict(n=max(w, 2), scale="williams"), w, ""), d), -100.0, 0.0, fall)
            pruef("RSI ehlers", _ind(("rsi", dict(method="ehlers"), 0, ""), d), 0.0, 100.0, fall)
            pruef("Drawdown-Tiefe", _ind(("drawdown", dict(), 0, ""), d), -1.0, 0.0, fall)
            pruef("Drawdown-Tiefe, Fenster 20", _ind(("drawdown", dict(window=20), 0, ""), d), -1.0, 0.0, fall)


@eigenschaft(
    "I-09", gesetz="indicator_ma \"wilder\" gleicht \"ema\" mit lambda = 1 − 1/n Bit für Bit (mit Start \"sma\" wie mit "
                   "Start \"first\", auch mit Lücken).",
    quelle="Hilfe indicator_ma", gilt="heute", felder={"wert": gleich()}, bausteine=["indicator_ma", "slk_ind_rec.h"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(300, 600)
        for lueck in (False, True):
            x = _mit_luecken(rng, n) if lueck else _daten(rng, n, ("A",))["A"].to_numpy()
            for w in (2, 5, 10, 30):
                for start in ("sma", "first"):
                    a, _ = ruf(sl.indicator_ma, x, n=w, method="wilder", start=start)
                    if start == "sma":
                        b, _ = ruf(sl.indicator_ma, x, n=w, method="ema", lambda_=1 - 1 / w, start=start)
                    else:
                        b, _ = ruf(sl.indicator_ma, x, method="ema", lambda_=1 - 1 / w, start=start)
                    a = np.asarray(a, dtype=float)
                    k.pruefe(np.isfinite(a).sum() > n // 2, "wert", "zu wenige endliche Werte")
                    k.vergleiche("wert", a, np.asarray(b, dtype=float),
                                 fall=f"n={w}, Start {start}, Lücken {lueck}, Startwert {s}")


@eigenschaft(
    "I-10", gesetz="indicator_quantile: \"median\" und \"quantile\" mit prob = 0,5 (Art 7) stimmen bis auf Rundung "
                   "überein.",
    quelle="Hilfe indicator_quantile", gilt="heute", felder={"wert": toleranz(c=C, bezug="element")},
    bausteine=["indicator_quantile"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(300, 600)
        for lueck in (False, True):
            x = _mit_luecken(rng, n) if lueck else _daten(rng, n, ("A",))["A"].to_numpy()
            for w in (1, 2, 3, 4, 10, 11, 25):
                a, _ = ruf(sl.indicator_quantile, x, n=w, stat="median")
                b, _ = ruf(sl.indicator_quantile, x, n=w, stat="quantile", prob=0.5)
                a = np.asarray(a, dtype=float)
                k.pruefe(np.isfinite(a).sum() > n // 2, "wert", "zu wenige endliche Werte")
                # das Mittel zweier Werte (gerades Fenster) rundet höchstens zweimal: κ = 2
                k.vergleiche("wert", a, np.asarray(b, dtype=float), kappa=2,
                             fall=f"n={w}, Lücken {lueck}, Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# Flache Abschnitte und Störung
# ---------------------------------------------------------------------------------------------------------------------

def _mit_flachem_stueck(rng, n=300, von=100, laenge=150, hoehe=100.0):
    """Irrfahrt, dann ein flacher Abschnitt (konstanter Kurs), dann wieder Irrfahrt."""
    x = hoehe * np.exp(np.cumsum(0.01 * rng.standard_normal(n)))
    x[von:von + laenge] = x[von]
    x[von + laenge:] = x[von] * np.exp(np.cumsum(0.01 * rng.standard_normal(n - von - laenge)))
    return x


def _tab(x):
    return pd.DataFrame({"date": pd.date_range("2015-01-05", periods=len(x), freq="B").date, "A": x})


@eigenschaft(
    "I-11", gesetz="RSI und Stochastik im flachen Abschnitt übernehmen den Vortageswert: ändert sich der Kurs an Tag "
                   "t nicht, ist der RSI (Wilder) an Tag t gleich dem von Tag t − 1; ist der Kurs über das ganze "
                   "Fenster flach, bleibt die Stochastik (auf dem Kurs und auf dem RSI) bei ihrem Vortageswert.",
    quelle="Bündelplan B4, Abnahme (Sollwert KON-5)",
    felder={"wert": gleich()}, bausteine=["indicator_rsi", "indicator_stochastic",
                                          "slk_ind_mom.h:ind_wilder_paar", "slk_ind_mom.h:ind_stoch_k"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n, von, laenge = 400, 100, 250
        for hoehe in (100.0, 1.0, 123.45, 0.1):
            x = _mit_flachem_stueck(rng, n, von, laenge, hoehe)
            d = _tab(x)
            flach = np.r_[False, x[1:] == x[:-1]]                 # Kurs unverändert gegen den Vortag
            k.pruefe(flach.sum() >= laenge - 1, "wert", "flacher Abschnitt fehlt")
            for w in (5, 14):
                r = _ind(("rsi", dict(n=w), w, ""), d)["A"].to_numpy(dtype=float)
                t = np.flatnonzero(flach)
                t = t[np.isfinite(r[t - 1])]
                k.pruefe(len(t) > 10, "wert", "keine Vergleichstage")
                k.vergleiche("wert", r[t - 1], r[t], fall=f"RSI n={w}, Höhe {hoehe}, Startwert {s}")
                # Stochastik: ab Tag t − 1 liegt das ganze Fenster (n Kurse, dazu die Glättungen) im flachen Abschnitt
                for quelle in ("price", "rsi"):
                    st = _ind(("stochastic", dict(n=w, source=quelle), w, ""), d)
                    for c in ("A.k", "A.d"):
                        u = st[c].to_numpy(dtype=float)
                        # Quelle "rsi": der RSI ist ab von konstant, das Fenster der Stochastik liegt danach ganz
                        # im konstanten Stück (n RSI-Werte, dazu die beiden Glättungen von je 3)
                        ab = von + (w + 6 if quelle == "price" else 2 * w + 8)
                        t2 = np.arange(ab, von + laenge)
                        k.pruefe(len(t2) > 10, "wert", "keine Vergleichstage")
                        k.vergleiche("wert", u[t2 - 1], u[t2],
                                     fall=f"Stochastik {c} auf {quelle}, n={w}, Höhe {hoehe}, Startwert {s}")


@eigenschaft(
    "I-12", gesetz="Störungstest auf konstantem Kurs: RSI, Stochastik und %B hängen nicht an der Rundung; auf einem "
                   "konstanten Kurs und auf einem Kurs mit flachem Abschnitt gleich, wie hoch der Kurs liegt "
                   "(Höhe 1, 64, 0,1, 50, 100, 123,45, 1000,7). Der RSI nach Ehlers auf dem Kurs mit flachem "
                   "Abschnitt bis auf die Kondition der Eingabe: die skalierten Kurse x · h sind gerundet (relativ "
                   "eps / 2), Schranke C · κ · eps über das Feld (κ = kappa_schaetzer der Kurse; exakte Rechnung in "
                   "Brüchen zeigt den Unterschied schon zwischen den gerundeten Eingaben).",
    quelle="Bündelplan B4, Abnahme (Störungstest)",
    felder={"wert": toleranz(1e-12, bezug="eins"), "wert_ehlers": toleranz(c=C, bezug="feld")},
    bausteine=["indicator_rsi", "indicator_stochastic", "indicator_bands"])
def _(k):
    hoehen = [1.0, 64.0, 0.1, 50.0, 100.0, 123.45, 1000.7]

    def alle(d):
        out = {}
        for w in (14, 20):
            out[f"RSI n={w}"] = _ind(("rsi", dict(n=w), w, ""), d)["A"].to_numpy(dtype=float)
            st = _ind(("stochastic", dict(n=w), w, ""), d)
            out[f"Stochastik k n={w}"], out[f"Stochastik d n={w}"] = st["A.k"].to_numpy(float), st["A.d"].to_numpy(float)
            st = _ind(("stochastic", dict(n=w, source="rsi"), w, ""), d)
            out[f"Stochastik auf RSI k n={w}"], out[f"Stochastik auf RSI d n={w}"] = (
                st["A.k"].to_numpy(float), st["A.d"].to_numpy(float))
            out[f"RSI ehlers (n={w} ohne Wirkung)"] = _ind(("rsi", dict(method="ehlers"), w, ""), d)["A"].to_numpy(float)
            for bd in (dict(type="bollinger"), dict(type="bollinger", ma="ema"), dict(type="keltner"),
                       dict(type="donchian")):
                out[f"%B {bd['type']}{' ' + bd['ma'] if 'ma' in bd else ''} n={w}"] = _ind(
                    ("bands", dict(n=w, **bd), w, ""), d)["A.pctb"].to_numpy(dtype=float)
        return out

    # konstanter Kurs
    ref = None
    for h in hoehen:
        r = alle(_tab(np.full(600, h)))
        if ref is None:
            ref = r
            # der RSI nach Ehlers ist auf konstantem Kurs überall NA (Hilfe: Spanne 0), die übrigen geben Werte
            k.pruefe(all(np.isfinite(v).any() for nm, v in r.items() if "ehlers" not in nm), "wert",
                     "nie ein endlicher Wert (Test greift nicht)")
            continue
        for nm in ref:
            k.vergleiche("wert", ref[nm], r[nm], fall=f"{nm}, konstanter Kurs {h} gegen {hoehen[0]}")
    # Kurs mit flachem Abschnitt: dieselbe Reihe, nur in der Höhe skaliert (bis auf Rundung gleich)
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        x = _mit_flachem_stueck(rng, 500, 100, 300, 1.0)
        ref = alle(_tab(x))
        for h in hoehen[1:]:
            d = _tab(x * h)
            kap = kappa_schaetzer(d, spalten=["A"])
            r = alle(d)
            for nm in ref:
                fall = f"{nm}, Reihe mit flachem Abschnitt, Höhe {h} gegen 1, Startwert {s}"
                if "ehlers" in nm:
                    k.vergleiche("wert_ehlers", ref[nm], r[nm], kappa=kap, fall=f"{fall}, κ={kap:.3g}")
                else:
                    k.vergleiche("wert", ref[nm], r[nm], fall=fall)


@eigenschaft(
    "I-13", gesetz="Störungstest: Kurse relativ um 1e-13 gestört ändern die Indikatoren höchstens um c·κ·1e-13, "
                   "κ = kappa_schaetzer im Fenster (mindestens die Stabilitätsgrenze 1e-12).",
    quelle="Strategie 5.3 (Störungstest)", gilt="heute",
    felder={"wert": toleranz(c=C, bezug="element"), "wert_feld": toleranz(c=C, bezug="feld")},
    bausteine=["indicator_*"])
def _(k):
    # Schranke: kappa_stoerung(κ, C) = max(1e-12, C·κ·1e-13); die Feldart rechnet mit C·kappa·eps, daher wird
    # kappa = Schranke / (C · eps) übergeben. κ aus den Kursen der Spalten, die der Indikator liest (A, bei y auch B).
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        d = _daten(rng, k.anzahl(260, 500))
        for v in _V:
            kap = kappa_schaetzer(d, spalten=["A", "B"] if "y" in v[1] else ["A"])
            kk = kappa_stoerung(kap, C) / (C * EPS)
            a = _werte(_ind(v, d))
            b = _werte(_ind(v, stoere_spalten(d, ["A", "B"], rng)))
            for c, x in a.items():
                if _klasse(v, c) == "frei_d":
                    continue
                feld = "wert" if _positiv(v, c) else "wert_feld"
                k.vergleiche(feld, x, b[c], kappa=kk, fall=f"{_name(v)}, {c}, κ={kap:.3g}, Startwert {s}")


@eigenschaft(
    "I-14", gesetz="Vertauschung: bei mehreren Kursspalten hängt das Ergebnis je Spalte nicht von der "
                   "Spaltenreihenfolge ab.",
    quelle="Strategie 5.2 (Vertauschung)", gilt="heute", felder={"wert": gleich()}, bausteine=["indicator_*"])
def _(k):
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        d = _daten(rng, k.anzahl(260, 500), ("A", "B", "C", "D"))
        for v in _V:
            kw = dict(v[1])
            if "y" in kw:
                kw["y"] = "D"
            for ordnung in (("A", "B", "C"), ("C", "A", "B"), ("B", "C", "A")):
                r, _ = ruf(getattr(sl, "indicator_" + v[0]), d, columns=list(ordnung), **kw)
                if ordnung == ("A", "B", "C"):
                    ref = _werte(r)
                    _endlich(k, ref, f"{_name(v)}: nie ein endlicher Wert (Test greift nicht)")
                    continue
                dv = vertausche_spalten(d, ["date", "D"] + list(reversed(ordnung)))
                r2, _ = ruf(getattr(sl, "indicator_" + v[0]), dv, columns=list(ordnung), **kw)
                for nm, x in (("Spaltenliste", _werte(r)), ("Tabelle", _werte(r2))):
                    for c, u in ref.items():
                        k.vergleiche("wert", u, x[c], fall=f"{_name(v)}, {c}, Reihenfolge {ordnung} ({nm}), "
                                                           f"Startwert {s}")


@eigenschaft(
    "I-15", gesetz="Wiederholung: derselbe Aufruf zweimal gibt bitgleiche Werte (auch über die Vorkompilierung der "
                   "Indikatortabelle: jeder Aufruf mit unveränderter Eingabe, auch nach anderen Aufrufen dazwischen).",
    quelle="Strategie 5.1 (Reliabilität)", gilt="heute", felder={"wert": gleich()},
    bausteine=["indicator_*", "core/indikatoren.tsv"])
def _(k):
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        d = _daten(rng, k.anzahl(260, 500))
        d0 = kopie(d)
        erste = [_werte(_ind(v, d)) for v in _V]
        for v, e in zip(_V, erste):
            _endlich(k, e, f"{_name(v)}: nie ein endlicher Wert (Test greift nicht)")
        # zweiter Durchgang in anderer Reihenfolge (die Aufrufe dazwischen dürfen nichts ändern)
        for i in reversed(range(len(_V))):
            z = _werte(_ind(_V[i], d))
            for c, x in erste[i].items():
                k.vergleiche("wert", x, z[c], fall=f"{_name(_V[i])}, {c}, Startwert {s}")
        k.vergleiche("wert", d0["A"].to_numpy(), d["A"].to_numpy(), fall="Eingabe verändert")


@eigenschaft(
    "I-16", gesetz="Perioden je Jahr aus den Handelstagen: ppy = (N − 1) / (Spanne in Jahren zu 365,25 Tagen); liegen "
                   "alle N ≥ 2 gezählten Tage auf demselben Datum (Spanne 0) oder gibt es weniger als zwei, ist ppy "
                   "nicht bestimmbar (NaN, nicht Inf).",
    quelle="Hilfe indicator_volatility (ppy aus den Daten); Skizze §2.3 und Sonderfallliste 4.7 (NaN bei Spanne 0)",
    felder={"ppy": toleranz(4 * EPS)}, bausteine=["slk_gka_handel.h:ppy_aus_tagen", "slc_gka_kal.cpp:sl_kal_ppy"])
def _(k):
    from simlev._pz_ind import _ind_mask
    for s in k.startwerte(4, 20):
        rng = k.rng(s)
        n = int(rng.integers(2, 40))
        t0 = float(rng.integers(0, 20000))
        x = 100.0 + rng.normal(0.0, 1.0, n)
        # alle Tage gleich: Spanne 0
        r = _ind_mask(x, day=np.full(n, t0), mode="all")
        k.pruefe(math.isnan(r["ppy"]), "ppy", f"Spanne 0: ppy {r['ppy']} statt NaN", f"Startwert {s}, N = {n}")
        # ein gezählter Tag: NaN
        r = _ind_mask(np.r_[x[:1], np.full(n - 1, np.nan)], day=t0 + np.arange(n, dtype=float), mode="all",
                      regel="wert")
        k.pruefe(math.isnan(r["ppy"]), "ppy", f"ein Tag: ppy {r['ppy']} statt NaN", f"Startwert {s}, N = {n}")
        # aufsteigende Tage: Formel
        day = t0 + np.cumsum(rng.integers(1, 5, n)).astype(float)
        r = _ind_mask(x, day=day, mode="all")
        soll = (n - 1) / ((day[-1] - day[0]) / 365.25)
        k.vergleiche("ppy", np.array([soll]), np.array([r["ppy"]]), fall=f"Startwert {s}, N = {n}")


@eigenschaft(
    "I-17", gesetz="indicator_roc mit accel = k (Zeilen): accel = None ändert nichts (bitgleich zum Aufruf ohne accel), "
                   "und A = M − M(t − k) Bit für Bit mit M ohne accel, um k Zeilen verschoben (NA, solange M(t − k) "
                   "fehlt), auf Reihen ohne Lücken; mit smooth = s ist der erste Wert in Zeile n + k + s.",
    quelle="Hilfe indicator_roc (Beschleunigung: A(t) = M(t) − M(t − k), Anlauf)", gilt="heute",
    felder={"wert": gleich(), "anlauf": gleich()}, bausteine=["indicator_roc", "slk_ind_mom.h:ind_roc_accel"])
def _(k):
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        x = _daten(rng, k.anzahl(200, 400), spalten=("A",))["A"].to_numpy()
        for typ in ("return", "log", "diff", "sign"):
            for n, skip, kk in ((5, 0, 5), (12, 1, 3), (3, 0, 8)):
                m, _ = ruf(sl.indicator_roc, x, n=n, skip=skip or None, type=typ)
                m0, _ = ruf(sl.indicator_roc, x, n=n, skip=skip or None, type=typ, accel=None)
                a, _ = ruf(sl.indicator_roc, x, n=n, skip=skip or None, type=typ, accel=kk)
                soll = np.full(len(x), np.nan)
                soll[kk:] = _sauber(m)[kk:] - _sauber(m)[:-kk]
                fall = f"type {typ}, n {n}, skip {skip}, accel {kk}, Startwert {s}"
                k.vergleiche("wert", _sauber(m), _sauber(m0), fall="accel = None, " + fall)
                k.vergleiche("wert", soll, _sauber(a), fall=fall)
                g, _ = ruf(sl.indicator_roc, x, n=n, skip=skip or None, type=typ, accel=kk, smooth=4)
                erst = int(np.flatnonzero(np.isfinite(_sauber(g)))[0]) + 1
                k.vergleiche("anlauf", np.array([n + kk + 4.0]), np.array([float(erst)]), fall="smooth 4, " + fall)
