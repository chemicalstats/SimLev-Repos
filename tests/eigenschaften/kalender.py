"""Eigenschaften von Kalender und Datenaufbereitung: series_align, series_align_macro, series_deflate,
series_convert_currency, series_splice, series_shift_return, series_trading_days, index_money_market,
index_total_return, index_bond, index_currency_hedged, series_leverage und die Tabellenform bei Indikatoren und
Signalen. Quellen: Hilfe der Funktionen, Strategie 5.2, Bündelplan B1 (Abnahme)."""
from __future__ import annotations

import math

import numpy as np
import pandas as pd

import simlev as sl
import gemeinsam as G
from gemeinsam import (EPS, eigenschaft, gleich, kappa_kette, ruf, toleranz)

BUCHSTABE = "K"
GRUPPE = "Kalender und Datenaufbereitung"

# Schranken für Ketten: zwei unabhängig gerechnete Ketten aus n Gliedern unterscheiden sich um höchstens
# 2 · n · eps (eine Rundung je Glied und Kette); c = 2 steht für diese beiden Ketten.
C_KETTE = 2.0


# ---------------------------------------------------------------------------------------------------------------------
# Daten
# ---------------------------------------------------------------------------------------------------------------------

def _zeit(df):
    """Spalte date als datetime64 (Tabellen der Rahmenhilfen tragen datetime.date)."""
    out = G.kopie(df)
    out["date"] = pd.to_datetime(out["date"])
    return out.reset_index(drop=True)


def _reihe(rng, n, start, kalender, luecken=0, niveau=100.0):
    """Kursreihe (date, value) mit zufälligen Lücken im Inneren (erste und letzte Zeile bleiben)."""
    d = G.kurse(rng, n, ("value",), start=start, kalender=kalender, niveau=niveau)
    d = _zeit(d)
    if luecken:
        weg = rng.choice(np.arange(2, n - 2), size=luecken, replace=False)
        d = d.drop(index=weg).reset_index(drop=True)
    return d


def _quellen(rng, start_a="2015-01-02"):
    """Drei Quellen mit verschiedenem Beginn und Ende: Handelstage mit Feiertagen, Kalendertage, früh endende Reihe."""
    return {"a": _reihe(rng, 120, start_a, "handelstage", 6),
            "b": _reihe(rng, 70, "2015-02-10", "kalender", 3),
            "c": _reihe(rng, 50, "2014-12-01", "handelstage", 2)}


def _ausrichten(q, **kw):
    res, _ = ruf(sl.series_align, **q, **kw)
    return res


def _lauf(res_datum, q):
    """Je Quelle: Maske 'echter Wert an diesem Datum' und Maske 'innerhalb der Laufzeit' über den Zeilen von res."""
    dd = pd.DatetimeIndex(res_datum)
    echt, innen = {}, {}
    for n, d in q.items():
        dates = pd.DatetimeIndex(d["date"])
        echt[n] = dd.isin(dates)
        innen[n] = (dd >= dates.min()) & (dd <= dates.max())
    return echt, innen


_ALIGN = (
    ("day-locf", dict(calendar="day", fill="locf", range="all")),
    ("union-locf", dict(calendar="union", fill="locf", range="all")),
    ("day-linear", dict(calendar="day", fill="linear", range="all")),
    ("union-linear", dict(calendar="union", fill="linear", range="all")),
    ("day-none", dict(calendar="day", fill="none", range="all")),
    ("day-locf-max3", dict(calendar="day", fill="locf", range="all", max_gap=3)),
)


# ---------------------------------------------------------------------------------------------------------------------
# series_align
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "K-01", gesetz="series_align füllt nur innerhalb der Laufzeit einer Reihe: vor ihrem ersten und nach ihrem "
                   "letzten vorhandenen Datum bleibt sie NA (range = \"all\"), bei jeder Füllung (locf, linear, none) "
                   "und jedem Kalender (day, union).",
    quelle="Hilfe series_align (fill: gefüllt wird nur innerhalb der Laufzeit)",
    felder={"na_lage": gleich()}, bausteine=["series_align", "slc_gka_prep.cpp:sl_cal_fill_real"])
def _(k):
    for s in k.startwerte(3, 10):
        q = _quellen(k.rng(s))
        for name, kw in _ALIGN:
            res = _ausrichten(q, **kw)
            echt, innen = _lauf(res["date"], q)
            for n in q:
                aussen = ~innen[n]
                if not k.pruefe(aussen.sum() > 0 and innen[n].sum() > 0, "na_lage",
                                f"Spalte {n}: keine Zeilen außerhalb oder innerhalb der Laufzeit", f"Startwert {s}, {name}"):
                    continue
                v = res[n].to_numpy(dtype=float)
                k.vergleiche("na_lage", np.full(int(aussen.sum()), np.nan), v[aussen],
                             fall=f"Startwert {s}, {name}, Spalte {n}")


@eigenschaft(
    "K-02", gesetz="series_align lässt echte Werte unverändert, und das Attribut filled ist genau an den Zeilen ohne "
                   "echten Wert der Quelle wahr, an denen ein Wert steht (gefüllter Wert); außerhalb der Laufzeit und "
                   "bei nicht gefüllten Lücken ist filled falsch und der Wert NA.",
    quelle="Hilfe series_align (Returns: filled, True = gefüllter Wert)",
    felder={"werte": gleich(), "filled": gleich()}, bausteine=["series_align", "slc_gka_prep.cpp"])
def _(k):
    for s in k.startwerte(3, 10):
        q = _quellen(k.rng(s))
        for name, kw in _ALIGN + (("common-locf", dict(calendar="day", fill="locf", range="common")),
                                  ("common-union-linear", dict(calendar="union", fill="linear", range="common"))):
            kw = dict(kw)
            if kw["range"] == "common":
                # gemeinsamer Zeitraum nur, wenn die Quellen sich überlappen: Reihe c endet zu früh
                q2 = {n: d for n, d in q.items() if n != "c"}
            else:
                q2 = q
            res = _ausrichten(q2, **kw)
            fi = res.attrs["filled"]
            echt, _ = _lauf(res["date"], q2)
            for n, d in q2.items():
                v = res[n].to_numpy(dtype=float)
                e = echt[n]
                k.pruefe(e.sum() > 0 and (~e).sum() > 0, "werte", f"Spalte {n}: keine echten oder keine gefüllten Zeilen",
                         f"Startwert {s}, {name}")
                quelle = pd.Series(d["value"].to_numpy(dtype=float), index=pd.DatetimeIndex(d["date"]))
                soll = quelle.reindex(pd.DatetimeIndex(res["date"])).to_numpy(dtype=float)
                k.vergleiche("werte", soll[e], v[e], fall=f"Startwert {s}, {name}, Spalte {n}, echte Zeilen")
                erwartet = (~e) & ~np.isnan(v)
                k.vergleiche("filled", erwartet, np.asarray(fi[n], dtype=bool),
                             fall=f"Startwert {s}, {name}, Spalte {n}")


@eigenschaft(
    "K-03", gesetz="Nie rückwärts füllen: series_align und series_deflate geben keiner Zeile einen Wert, der erst an "
                   "einem späteren Datum bekannt ist (vor dem ersten bekannten Wert NA); Werte bis Tag t ändern sich "
                   "nicht, wenn die Quellen nach t entfernt werden.",
    quelle="Bündelplan B1, Abnahme (nie rückwärts füllen); Hilfe series_deflate (vor dem ersten bekannten Wert nicht "
           "zurückgefüllt)",
    felder={"wert": gleich(), "abschneiden": gleich(), "real": gleich(), "real_abschneiden": gleich()},
    bausteine=["series_align", "series_deflate", "slc_gka_prep.cpp"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        q = _quellen(rng)
        res = _ausrichten(q, calendar="day", fill="locf", range="all")
        dd = pd.DatetimeIndex(res["date"])
        _, innen = _lauf(res["date"], q)
        for n, d in q.items():
            quelle = pd.Series(d["value"].to_numpy(dtype=float), index=pd.DatetimeIndex(d["date"]))
            soll = quelle.reindex(dd, method="ffill").to_numpy(dtype=float).copy()
            soll[~innen[n]] = np.nan
            k.vergleiche("wert", soll, res[n].to_numpy(dtype=float), fall=f"Startwert {s}, Spalte {n}")
        # Abschneiden: Quellen nach dem Tag t entfernen (a und b laufen über t hinaus)
        for t in (pd.Timestamp("2015-02-25"), pd.Timestamp("2015-03-20")):
            qc = {n: d[d["date"] <= t].reset_index(drop=True) for n, d in q.items()}
            rc = _ausrichten(qc, calendar="day", fill="locf", range="all")
            m = int((dd <= t).sum())
            k.pruefe(len(rc) == m, "abschneiden", f"Zeilenzahl {len(rc)} statt {m}", f"Startwert {s}, t {t.date()}")
            if len(rc) == m:
                k.vergleiche("abschneiden", res.iloc[:m].reset_index(drop=True), rc,
                             fall=f"Startwert {s}, series_align bis {t.date()}")
                k.vergleiche("abschneiden", res.attrs["filled"].iloc[:m].reset_index(drop=True),
                             rc.attrs["filled"].reset_index(drop=True), fall=f"Startwert {s}, filled bis {t.date()}")
        # series_deflate: Stufentabelle und Spalte mit NA; vor dem ersten bekannten Preisindex NA, nichts von später
        n_z = 140
        d0 = _zeit(G.kurse(rng, n_z, ("X",), start="2015-01-02"))
        monate = pd.date_range("2015-02-01", periods=8, freq="MS")
        cpi = pd.DataFrame({"date": monate, "value": 100 * np.cumprod(1 + rng.uniform(0.0, 0.01, len(monate)))})
        r, _ = ruf(sl.series_deflate, d0, "X", cpi)
        erste = int(np.searchsorted(d0["date"].to_numpy(), cpi["date"].iloc[0].to_datetime64()))
        k.pruefe(erste > 0, "real", "Preisindex beginnt nicht nach der ersten Zeile", f"Startwert {s}")
        k.vergleiche("real", np.isnan(r["X_real"].to_numpy(dtype=float)).astype(float),
                     (np.arange(n_z) < erste).astype(float), fall=f"Startwert {s}, NA vor dem ersten Preisindex")
        for t in (pd.Timestamp("2015-03-20"), pd.Timestamp("2015-04-25")):
            m = int((d0["date"] <= t).sum())
            cpi_c = cpi[cpi["date"] <= t].reset_index(drop=True)
            rc, _ = ruf(sl.series_deflate, d0.iloc[:m].reset_index(drop=True), "X", cpi_c)
            k.vergleiche("real_abschneiden", r["X_real"].to_numpy(dtype=float)[:m], rc["X_real"].to_numpy(dtype=float),
                         fall=f"Startwert {s}, Stufentabelle bis {t.date()}")
        # Preisindex als Spalte mit NA vorn und in der Mitte
        d1 = d0.copy()
        pc = np.full(n_z, np.nan)
        pc[erste::7] = cpi_vec = 100 * np.cumprod(1 + rng.uniform(0.0, 0.01, len(pc[erste::7])))
        d1["p"] = pc
        r1, _ = ruf(sl.series_deflate, d1, "X", "p")
        k.vergleiche("real", np.isnan(r1["X_real"].to_numpy(dtype=float)).astype(float),
                     (np.arange(n_z) < erste).astype(float), fall=f"Startwert {s}, Spalte mit NA vorn")
        m = erste + 40
        rc, _ = ruf(sl.series_deflate, d1.iloc[:m].reset_index(drop=True), "X", "p")
        k.vergleiche("real_abschneiden", r1["X_real"].to_numpy(dtype=float)[:m], rc["X_real"].to_numpy(dtype=float),
                     fall=f"Startwert {s}, Spalte bis Zeile {m}")


@eigenschaft(
    "K-04", gesetz="Auch Stufentabellen (fx, rate, yield) wirken nicht vor ihrem ersten Datum: Ergebniswerte, die nur "
                   "Zeilen vor dem ersten Datum der Tabelle benutzen, hängen nicht vom Wert der Tabelle ab.",
    quelle="Bündelplan B1, Abnahme (nie rückwärts füllen)",
    felder={"vor_beginn": gleich()},
    bausteine=["series_convert_currency", "index_money_market", "index_bond", "index_currency_hedged"])
def _(k):
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        n, f = 60, 15
        d = _zeit(G.kurse(rng, n, ("X",), start="2015-01-02"))
        beginn = d["date"].iloc[f]

        def tab(v0):
            return pd.DataFrame({"date": [beginn, beginn + pd.Timedelta(days=20)], "value": [v0, v0 + 0.5]})

        a_, b_ = tab(1.10), tab(1.60)
        # series_convert_currency: Zeile t benutzt den Kurs von t, bis Zeile f-1 vor der Tabelle
        ra, _ = ruf(sl.series_convert_currency, d, "X", a_, suffix="_e")
        rb, _ = ruf(sl.series_convert_currency, d, "X", b_, suffix="_e")
        k.vergleiche("vor_beginn", ra["X_e"].to_numpy(dtype=float)[:f], rb["X_e"].to_numpy(dtype=float)[:f],
                     fall=f"Startwert {s}, series_convert_currency")
        k.pruefe(not np.array_equal(ra["X_e"].to_numpy()[f:], rb["X_e"].to_numpy()[f:]), "vor_beginn",
                 "Ergebnis ab dem Beginn hängt nicht von der Tabelle ab", f"Startwert {s}, series_convert_currency")
        # index_money_market: Zeile t benutzt den Zins von t-1, bis Zeile f vor der Tabelle
        ma, _ = ruf(sl.index_money_market, d, a_ if False else tab(2.0))
        mb, _ = ruf(sl.index_money_market, d, tab(4.0))
        k.vergleiche("vor_beginn", np.asarray(ma, dtype=float)[:f + 1], np.asarray(mb, dtype=float)[:f + 1],
                     fall=f"Startwert {s}, index_money_market")
        k.pruefe(not np.array_equal(np.asarray(ma)[f + 1:], np.asarray(mb)[f + 1:]), "vor_beginn",
                 "Ergebnis nach dem Beginn hängt nicht von der Tabelle ab", f"Startwert {s}, index_money_market")
        # index_bond: Zeile t benutzt die Rendite von t und t-1, bis Zeile f-1 vor der Tabelle
        ba, _ = ruf(sl.index_bond, d, yield_=tab(2.0))
        bb, _ = ruf(sl.index_bond, d, yield_=tab(4.0))
        k.vergleiche("vor_beginn", np.asarray(ba, dtype=float)[:f], np.asarray(bb, dtype=float)[:f],
                     fall=f"Startwert {s}, index_bond")
        k.pruefe(not np.array_equal(np.asarray(ba)[f:], np.asarray(bb)[f:]), "vor_beginn",
                 "Ergebnis nach dem Beginn hängt nicht von der Tabelle ab", f"Startwert {s}, index_bond")
        # index_currency_hedged: Zeile t benutzt die Zinsen von t-1, bis Zeile f vor der Tabelle
        ha, _ = ruf(sl.index_currency_hedged, d, "X", tab(2.0), 1.0)
        hb, _ = ruf(sl.index_currency_hedged, d, "X", tab(4.0), 1.0)
        k.vergleiche("vor_beginn", np.asarray(ha, dtype=float)[:f + 1], np.asarray(hb, dtype=float)[:f + 1],
                     fall=f"Startwert {s}, index_currency_hedged (Zins der Heimat)")
        k.pruefe(not np.array_equal(np.asarray(ha)[f + 1:], np.asarray(hb)[f + 1:]), "vor_beginn",
                 "Ergebnis nach dem Beginn hängt nicht von der Tabelle ab", f"Startwert {s}, index_currency_hedged")
        ha, _ = ruf(sl.index_currency_hedged, d, "X", 1.0, tab(2.0))
        hb, _ = ruf(sl.index_currency_hedged, d, "X", 1.0, tab(4.0))
        k.vergleiche("vor_beginn", np.asarray(ha, dtype=float)[:f + 1], np.asarray(hb, dtype=float)[:f + 1],
                     fall=f"Startwert {s}, index_currency_hedged (Zins des Auslands)")


# ---------------------------------------------------------------------------------------------------------------------
# series_align_macro
# ---------------------------------------------------------------------------------------------------------------------

def _makro(rng, monate=36):
    return pd.DataFrame({"date": pd.date_range("2013-01-01", periods=monate, freq="MS"),
                         "value": 100 * np.cumprod(1 + rng.normal(0.002, 0.004, monate))})


def _bekannt_ab(ref, lag, einheit):
    """Datum, ab dem ein Makrowert gilt: Referenzdatum plus Verzug (Monate mit Monatsende-Begrenzung)."""
    if einheit == "month":
        return pd.DatetimeIndex(ref) + pd.DateOffset(months=lag)
    return pd.DatetimeIndex(ref) + pd.Timedelta(days=lag)


_MAKRO = (("level", 0, "day"), ("level", 45, "day"), ("level", 1, "month"), ("mom", 2, "month"),
          ("diff", 1, "month"), ("yoy", 1, "month"), ("yoy_diff", 3, "month"), ("yoy", 20, "day"))


@eigenschaft(
    "K-05", gesetz="Abschneidetest series_align_macro: Werte bis Tag t ändern sich nicht, wenn Makrowerte entfernt "
                   "oder verändert werden, deren Referenzdatum plus Verzug nach t liegt.",
    quelle="Hilfe series_align_macro (so, wie sie zum jeweiligen Tag bekannt waren); Strategie 5.2 (Abschneidetest)",
    felder={"macro": gleich()}, bausteine=["series_align_macro", "slc_kon_kal.cpp:sl_kal_macro"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        mac = _makro(rng)
        d = pd.DataFrame({"date": pd.date_range("2014-06-01", periods=700)})
        for tr, lag, einheit in _MAKRO:
            kw = dict(name="m", lag=lag, lag_unit=einheit, transform=tr, periods=12)
            voll, _ = ruf(sl.series_align_macro, d, mac, **kw)
            for t in rng.choice(np.arange(200, 520), size=k.anzahl(2, 5), replace=False):
                tag = d["date"].iloc[int(t)]
                spaet = _bekannt_ab(mac["date"], lag, einheit) > tag
                k.pruefe(spaet.sum() > 0 and (~spaet).sum() > 14, "macro", "Abschneiden trifft nichts oder zu viel",
                         f"Startwert {s}, {tr}, lag {lag} {einheit}")
                weg = mac[~spaet].reset_index(drop=True)
                geaendert = mac.copy()
                geaendert.loc[spaet, "value"] = geaendert.loc[spaet, "value"].to_numpy() * rng.uniform(0.5, 1.5, int(spaet.sum()))
                m = int(t) + 1
                for art, mm in (("entfernt", weg), ("verändert", geaendert)):
                    r, _ = ruf(sl.series_align_macro, d, mm, **kw)
                    k.vergleiche("macro", voll["m"].to_numpy(dtype=float)[:m], r["m"].to_numpy(dtype=float)[:m],
                                 fall=f"Startwert {s}, {tr}, lag {lag} {einheit}, Makrowerte {art}, bis {tag.date()}")


@eigenschaft(
    "K-16", gesetz="series_align_macro ohne Angabe von lag gilt erst nach dem Standardverzug von einem Monat: das "
                   "Ergebnis ist gleich dem mit lag = 1 und lag_unit = \"month\".",
    quelle="Bündelplan B1 (Antwort zu KAL-6: Standard 1 Monat Verzug)",
    felder={"macro": gleich()}, bausteine=["series_align_macro", "slc_kon_kal.cpp:sl_kal_macro"])
def _(k):
    for s in k.startwerte(2, 6):
        rng = k.rng(s)
        mac = _makro(rng, 24)
        d = pd.DataFrame({"date": pd.date_range("2013-02-15", periods=500)})
        for tr in ("level", "mom"):
            a, _ = ruf(sl.series_align_macro, d, mac, name="m", transform=tr)
            b, _ = ruf(sl.series_align_macro, d, mac, name="m", transform=tr, lag=1, lag_unit="month")
            k.vergleiche("macro", b["m"].to_numpy(dtype=float), a["m"].to_numpy(dtype=float),
                         fall=f"Startwert {s}, transform {tr}")


# ---------------------------------------------------------------------------------------------------------------------
# Handelstagsmaske und Tabellenform
# ---------------------------------------------------------------------------------------------------------------------

def _tabellenformen(rng, n=420):
    """Dieselben Kurse in drei Tabellenformen: Handelstage (mit Feiertagen), Kalendertabelle mit filled, Kalendertabelle
    ohne filled."""
    k_ = G.kurse(rng, n, ("A",))
    weg = rng.choice(np.arange(5, n - 5), size=n // 25, replace=False)
    h = k_.drop(index=weg).reset_index(drop=True)
    h = _zeit(h)
    cal = _ausrichten({"A": h.rename(columns={"A": "value"})}, range="all")
    ohne = cal.copy()
    ohne.attrs = {}
    return h, cal, ohne


@eigenschaft(
    "K-06", gesetz="Abschneidetest der Handelstagsmaske: series_trading_days bis t ändert sich nicht, wenn Zeilen "
                   "nach t entfernt werden (Handelstagsreihe, Kalendertabelle mit filled, Kalendertabelle ohne "
                   "filled, auto und all).",
    quelle="Strategie 5.2 (Abschneidetest)",
    felder={"maske": gleich()}, bausteine=["series_trading_days", "slk_gka_handel.h:trading_mask"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        h, cal, ohne = _tabellenformen(rng)
        for form, tab in (("Handelstage", h), ("Kalender mit filled", cal), ("Kalender ohne filled", ohne)):
            for ist in ("auto", "all"):
                voll, _ = ruf(sl.series_trading_days, tab, "A", trading_days=ist)
                voll = np.asarray(voll, dtype=bool)
                k.pruefe(not voll.all() or form == "Handelstage" or ist == "all", "maske",
                         "Maske ohne Nicht-Handelstage: Gesetz greift nicht", f"Startwert {s}, {form}, {ist}")
                for t in rng.choice(np.arange(60, len(tab) - 5), size=k.anzahl(4, 12), replace=False):
                    m = int(t) + 1
                    kurz = G.abschneiden(tab, m)
                    r, _ = ruf(sl.series_trading_days, kurz, "A", trading_days=ist)
                    k.vergleiche("maske", voll[:m], np.asarray(r, dtype=bool),
                                 fall=f"Startwert {s}, {form}, trading_days {ist}, bis Zeile {m}")


def _verfahren():
    """Indikatoren und Signale, deren Werte an den Handelstagen von der Tabellenform nicht abhängen dürfen:
    (Name, Aufruf(tabelle, spalte) -> Liste von Vektoren)."""
    def ind(f, **kw):
        return lambda t, c: [np.asarray(ruf(f, t, columns=c, **kw)[0][c], dtype=float)]

    def sig(f, **kw):
        def g(t, c):
            r = ruf(f, data=t, column=c, **kw)[0]
            return [np.asarray(r["buy"], dtype=float), np.asarray(r["sell"], dtype=float)]
        return g
    return (("indicator_ma sma", ind(sl.indicator_ma, n=15)), ("indicator_ma ema", ind(sl.indicator_ma, n=10, method="ema")),
            ("indicator_rolling sd", ind(sl.indicator_rolling, n=20, stat="sd")),
            ("indicator_drawdown", ind(sl.indicator_drawdown)), ("indicator_rsi", ind(sl.indicator_rsi, n=14)),
            ("indicator_roc", ind(sl.indicator_roc, n=10)), ("indicator_volatility", ind(sl.indicator_volatility, n=20)),
            ("signal_sma", sig(sl.signal_sma, n=20, band=0.01)), ("signal_ema", sig(sl.signal_ema, n=20)),
            ("signal_momentum", sig(sl.signal_momentum, n=30, lag=1)), ("signal_volatility", sig(sl.signal_volatility, n=20)))


@eigenschaft(
    "K-14", gesetz="Tabellenform: Handelstagsreihe und Kalendertabelle aus series_align (mit filled) geben an den "
                   "Handelstagen dieselben Indikator- und Signalwerte.",
    quelle="Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform)",
    felder={"werte": gleich()},
    bausteine=["series_align", "indicator_*", "signal_*", "slk_gka_handel.h:trading_mask"])
def _(k):
    for s in k.startwerte(2, 8):
        rng = k.rng(s)
        h, cal, _ = _tabellenformen(rng)
        handel = ~np.asarray(cal.attrs["filled"]["A"], dtype=bool)
        k.pruefe(int(handel.sum()) == len(h) and int((~handel).sum()) > 20, "werte",
                 "Kalendertabelle hat nicht genau die Handelstage der Handelstagsreihe plus Fülltage", f"Startwert {s}")
        for name, f in _verfahren():
            a = f(h, "A")
            b = f(cal, "A")
            for i, (x, y) in enumerate(zip(a, b)):
                k.vergleiche("werte", x, y[handel], fall=f"Startwert {s}, {name}, Vektor {i}")


@eigenschaft(
    "K-15", gesetz="Rohtabelle mit NA am eigenen Feiertag einer Kursspalte gibt dieselben Werte wie die "
                   "Handelstagsreihe dieser Spalte.",
    quelle="Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform)",
    felder={"werte": gleich()}, bausteine=["indicator_*", "signal_*", "slk_gka_handel.h:trading_mask"])
def _(k):
    for s in k.startwerte(2, 8):
        rng = k.rng(s)
        n = 300
        raw = _zeit(G.kurse(rng, n, ("A", "B")))
        feiertag = np.zeros(n, bool)
        feiertag[rng.choice(np.arange(30, n - 20), size=8, replace=False)] = True
        raw.loc[feiertag, "B"] = np.nan
        hb = raw.loc[~feiertag, ["date", "B"]].reset_index(drop=True)
        for name, f in _verfahren():
            a = f(hb, "B")
            b = f(raw, "B")
            for i, (x, y) in enumerate(zip(a, b)):
                k.vergleiche("werte", x, y[~feiertag], fall=f"Startwert {s}, {name}, Vektor {i}")


@eigenschaft(
    "K-20", gesetz="Eine Spalte mit der Rolle \"stufe\" gibt in einer Kalendertabelle und in der Tabelle nur der "
                   "Handelstage (Mo bis Fr) an den Handelstagen dieselben Indikatorwerte und Signale (Fenster und lag "
                   "in Kalendertagen; beide beginnen an einem Montag, neue Werte nur an Werktagen); Lücken (NA) in der "
                   "Handelstagstabelle (an Zeilen ohne neuen Wert) halten den Vorwert.",
    quelle="Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform); Antwort zu KAL-7 (Kalendertage)",
    felder={"werte": gleich()},
    bausteine=["indicator_ma", "signal_threshold", "slc_gka_kal.cpp:sl_kal_raster", "slc_gka_kal.cpp:sl_kal_spalte"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        m = int(rng.integers(120, 400))
        # beginnt an einem Montag (vor der ersten Zeile der Handelstagstabelle liegt kein Kalendertag der Tabelle)
        cal = pd.date_range(pd.Timestamp("2015-01-05") + pd.Timedelta(days=7 * int(rng.integers(0, 300))), periods=m)
        wt = np.asarray(cal.dayofweek < 5)
        # neue Werte nur an Werktagen (die Handelstagstabelle kennt jede Änderung), rund alle 20 Kalendertage
        neu = np.zeros(m, dtype=bool)
        neu[rng.choice(np.flatnonzero(wt[1:]) + 1, size=m // 20, replace=False)] = True
        z = np.round(rng.normal(3.0, 1.0, m), 2)[np.maximum.accumulate(np.where(neu, np.arange(m), 0))]
        dk = sl.series_roles(pd.DataFrame({"date": cal, "zins": z}), {"zins": "stufe"})
        dh = dk[wt].reset_index(drop=True)
        ruhig = np.flatnonzero(~neu[wt])                              # Lücken nur an Zeilen ohne neuen Wert
        weg = rng.choice(ruhig[ruhig > 0], size=k.anzahl(2, 6), replace=False)
        dl = dh.copy()
        dl.loc[weg, "zins"] = np.nan
        n = int(rng.integers(2, 30))
        lag = int(rng.integers(0, 10))
        for form, tab in (("Handelstage", dh), ("Handelstage mit NA", dl)):
            a, _ = ruf(sl.indicator_ma, dk, columns="zins", n=n)
            b, _ = ruf(sl.indicator_ma, tab, columns="zins", n=n)
            k.vergleiche("werte", a["zins"].to_numpy()[wt], b["zins"].to_numpy(), fall=f"Startwert {s}, {form}, sma {n}")
            sa, _ = ruf(sl.signal_threshold, dk, column="zins", buy=3.2, sell=2.8, lag=lag)
            sb, _ = ruf(sl.signal_threshold, tab, column="zins", buy=3.2, sell=2.8, lag=lag)
            for f in ("buy", "sell"):
                k.vergleiche("werte", np.asarray(sa[f])[wt], np.asarray(sb[f]),
                             fall=f"Startwert {s}, {form}, {f}, lag {lag}")


@eigenschaft(
    "K-18", gesetz="Kalendertagsdaten werden an jeder Sonntagszeile erkannt, auch wenn der einzige Sonntag in der ersten "
                   "Zeile steht: bei trading_days = \"auto\" ohne filled ist dann jede Zeile, deren Kurs den Kurs der "
                   "Vorzeile wiederholt, kein Handelstag, jede andere Zeile mit Kurs ein Handelstag.",
    quelle="Hilfe indicator_ma (Handelstage: Kalendertagsdaten = mindestens eine Zeile auf einem Sonntag)",
    felder={"maske": gleich()}, bausteine=["series_trading_days", "slk_gka_handel.h:trading_mask"])
def _(k):
    for s in k.startwerte(4, 20):
        rng = k.rng(s)
        n = int(rng.integers(3, 8))                                  # Sonntag bis höchstens Samstag: ein Sonntag
        tage = pd.Timestamp("2024-01-07") + pd.to_timedelta(7 * int(rng.integers(0, 500)), unit="D")
        k.pruefe(tage.dayofweek == 6, "maske", "erste Zeile kein Sonntag", f"Startwert {s}")
        x = np.round(100.0 + np.cumsum(rng.normal(0.0, 1.0, n)), 2)
        for i in range(1, n):
            if rng.random() < 0.4:
                x[i] = x[i - 1]                                    # unveränderter Kurs
        d = pd.DataFrame({"date": pd.date_range(tage, periods=n, freq="D"), "A": x})
        soll = np.ones(n, dtype=bool)
        soll[1:] = x[1:] != x[:-1]
        ist, _ = ruf(sl.series_trading_days, d, "A")
        k.vergleiche("maske", soll, np.asarray(ist, dtype=bool), fall=f"Startwert {s}, {n} Zeilen")


@eigenschaft(
    "K-19", gesetz="Zeile ohne Kurs (NA, NaN) ist bei einer Tabelle in keinem Modus ein Handelstag (Regel aus der Antwort "
                   "zu KAL-2: NA heißt kein Handel); bei Handelstagsdaten und bei einer Kalendertabelle mit filled "
                   "bleiben die übrigen Zeilen, wie sie mit Kurs wären (ohne filled vergleicht die Erkennung "
                   "unveränderter Kurse mit der Vorzeile, siehe KAL-4).",
    quelle="Bündelplan B1 (Antwort zu KAL-2: Lücken in Kursspalten übersprungen)",
    felder={"maske": gleich()}, bausteine=["series_trading_days", "slk_gka_handel.h:trading_mask"])
def _(k):
    for s in k.startwerte(2, 8):
        rng = k.rng(s)
        h, cal, ohne = _tabellenformen(rng)
        for form, tab in (("Handelstage", h), ("Kalender mit filled", cal), ("Kalender ohne filled", ohne)):
            for ist in ("auto", "all") + (("filled",) if form == "Kalender mit filled" else ()):
                ref, _ = ruf(sl.series_trading_days, tab, "A", trading_days=ist)
                ref = np.asarray(ref, dtype=bool)
                lo = G.kopie(tab)
                weg = rng.choice(np.arange(1, len(lo)), size=k.anzahl(3, 10), replace=False)
                lo.loc[weg, "A"] = np.nan
                r, _ = ruf(sl.series_trading_days, lo, "A", trading_days=ist)
                r = np.asarray(r, dtype=bool)
                if form == "Kalender ohne filled" and ist == "auto":
                    k.vergleiche("maske", np.zeros(len(weg), dtype=bool), r[weg], fall=f"Startwert {s}, {form}, {ist}")
                    continue
                soll = ref.copy()
                soll[weg] = False
                k.vergleiche("maske", soll, r, fall=f"Startwert {s}, {form}, {ist}")


# ---------------------------------------------------------------------------------------------------------------------
# Rechenvorschriften
# ---------------------------------------------------------------------------------------------------------------------

def _deflate_daten(rng, n=200):
    d = _zeit(G.kurse(rng, n, ("X", "Y"), start="2015-01-02"))
    monate = pd.date_range("2014-12-01", periods=14, freq="MS")
    cpi = pd.DataFrame({"date": monate, "value": 100 * np.cumprod(1 + rng.uniform(0.0, 0.01, len(monate)))})
    return d, cpi


def _cpi_zeilen(d, cpi):
    """Preisindex je Zeile von d als Stufenfunktion (Wert gilt ab seinem Datum)."""
    s = pd.Series(cpi["value"].to_numpy(dtype=float), index=pd.DatetimeIndex(cpi["date"]))
    return s.reindex(pd.DatetimeIndex(d["date"]), method="ffill").to_numpy(dtype=float)


@eigenschaft(
    "K-07", gesetz="series_deflate: real = nominal · cpi_b / cpi_t, am Bezugsdatum real = nominal; ein Preisindex mal "
                   "Konstante ändert die realen Werte nicht (Faktor 2^k: bitgleich).",
    quelle="Hilfe series_deflate (Formel, base_date); Strategie 5.2 (Skalierung)",
    felder={"real": toleranz(c=C_KETTE), "bezug": toleranz(c=C_KETTE), "skala": toleranz(c=C_KETTE),
            "skala_2k": gleich()},
    bausteine=["series_deflate"])
def _(k):
    kap = 4.0   # Produkt, Quotient und Bezug: höchstens vier Rundungen je Wert
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        d, cpi = _deflate_daten(rng)
        z = _cpi_zeilen(d, cpi)
        for bd in (None, d["date"].iloc[40], d["date"].iloc[120]):
            r, _ = ruf(sl.series_deflate, d, ["X", "Y"], cpi, base_date=bd)
            b = 0 if bd is None else int(np.flatnonzero(d["date"] == bd)[0])
            for c in ("X", "Y"):
                nom = d[c].to_numpy(dtype=float)
                soll = nom * z[b] / z
                k.vergleiche("real", soll, r[c + "_real"].to_numpy(dtype=float), kappa=kap,
                             fall=f"Startwert {s}, Bezug Zeile {b}, Spalte {c}")
                k.vergleiche("bezug", np.array([nom[b]]), np.array([r[c + "_real"].to_numpy(dtype=float)[b]]), kappa=kap,
                             fall=f"Startwert {s}, Bezugszeile {b}, Spalte {c}")
            for fak, art in ((3.7, "skala"), (0.001, "skala"), (8.0, "skala_2k"), (0.25, "skala_2k")):
                cpi2 = cpi.copy()
                cpi2["value"] = cpi2["value"] * fak
                r2, _ = ruf(sl.series_deflate, d, ["X", "Y"], cpi2, base_date=bd)
                k.vergleiche(art, r["X_real"].to_numpy(dtype=float), r2["X_real"].to_numpy(dtype=float), kappa=kap,
                             fall=f"Startwert {s}, Bezug Zeile {b}, Preisindex mal {fak}")


def _fx_formen(rng, d):
    n = len(d)
    spalte = d.copy()
    spalte["fx"] = np.nan
    spalte.loc[::3, "fx"] = 1.1 * np.exp(np.cumsum(rng.normal(0, 0.01, len(spalte.loc[::3]))))
    spalte.loc[0, "fx"] = 1.1
    stufen = pd.DataFrame({"date": pd.DatetimeIndex(d["date"])[::25], "value": 1.0 + rng.uniform(0, 0.5, len(d[::25]))})
    return (("Skalar", d, 1.37), ("Vektor", d, 1.1 * np.exp(np.cumsum(rng.normal(0, 0.01, n)))),
            ("Spalte", spalte, "fx"), ("Stufentabelle", d, stufen))


@eigenschaft(
    "K-08", gesetz="series_convert_currency mit \"divide\" und danach \"multiply\" mit demselben Kurs gibt die "
                   "Ausgangskurse.",
    quelle="Hilfe series_convert_currency (method divide/multiply)",
    felder={"kurs": toleranz(c=C_KETTE)}, bausteine=["series_convert_currency"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        d = _zeit(G.kurse(rng, 120, ("X", "Y")))
        for name, tab, fx in _fx_formen(rng, d):
            a, _ = ruf(sl.series_convert_currency, tab, ["X", "Y"], fx, method="divide")
            b, _ = ruf(sl.series_convert_currency, a, ["X", "Y"], fx, method="multiply")
            k.pruefe(not np.array_equal(a["X"].to_numpy(), tab["X"].to_numpy()), "kurs",
                     "Umrechnung ändert nichts", f"Startwert {s}, {name}")
            for c in ("X", "Y"):
                k.vergleiche("kurs", tab[c].to_numpy(dtype=float), b[c].to_numpy(dtype=float), kappa=2.0,
                             fall=f"Startwert {s}, Kurs {name}, Spalte {c}")
            # auch umgekehrt: erst multiplizieren, dann teilen
            a, _ = ruf(sl.series_convert_currency, tab, ["X", "Y"], fx, method="multiply")
            b, _ = ruf(sl.series_convert_currency, a, ["X", "Y"], fx, method="divide")
            k.vergleiche("kurs", tab["X"].to_numpy(dtype=float), b["X"].to_numpy(dtype=float), kappa=2.0,
                         fall=f"Startwert {s}, Kurs {name}, erst multiply")


def _tage(rng, n, start="2015-01-02", art="handelstage"):
    d = _zeit(G.kurse(rng, n, ("X",), start=start, kalender=art))
    return d


@eigenschaft(
    "K-09", gesetz="index_money_market mit Zins 0 und Abschlag 0 bleibt auf dem Startwert; mit festem Zins gilt "
                   "I_t = I_{t-1}(1 + i/100 · Δt/B).",
    quelle="Hilfe index_money_market (Formel)",
    felder={"start": gleich(), "kette": toleranz(c=C_KETTE)}, bausteine=["index_money_market", "slc_idx_idx.cpp"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        for art in ("handelstage", "kalender"):
            n = int(rng.integers(150, 400))
            d = _tage(rng, n, art=art)
            tage = np.diff(pd.DatetimeIndex(d["date"]).to_numpy().astype("datetime64[D]").astype(np.int64)).astype(float)
            for start in (100.0, 37.5):
                for basis in (360, 365):
                    z0, _ = ruf(sl.index_money_market, d, 0.0, spread=0, basis=basis, start=start)
                    k.vergleiche("start", np.full(n, start), np.asarray(z0, dtype=float),
                                 fall=f"Startwert {s}, {art}, Zins 0, Start {start}, Basis {basis}")
                    for zins in (3.0, 0.01, 8.5):
                        for ab in (0.0, 0.4):
                            r, _ = ruf(sl.index_money_market, d, zins, spread=ab, basis=basis, start=start)
                            soll = np.empty(n)
                            soll[0] = start
                            for t in range(1, n):
                                soll[t] = soll[t - 1] * (1 + (zins - ab) / 100 * tage[t - 1] / basis)
                            k.pruefe(abs(soll[-1] - start) > 1e-6 * start, "kette", "Index bewegt sich nicht",
                                     f"Startwert {s}, Zins {zins}")
                            k.vergleiche("kette", soll, np.asarray(r, dtype=float), kappa=kappa_kette(n),
                                         fall=f"Startwert {s}, {art}, Zins {zins}, Abschlag {ab}, Basis {basis}")


@eigenschaft(
    "K-10", gesetz="index_total_return ohne Ausschüttung und Rendite ist proportional zum Kurs (Renditen gleich "
                   "P_t/P_{t-1} − 1).",
    quelle="Hilfe index_total_return (Formel)",
    felder={"index": toleranz(c=C_KETTE, bezug="feld"), "rendite": toleranz(c=C_KETTE, bezug="feld")},
    bausteine=["index_total_return", "slc_idx_idx.cpp"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = int(rng.integers(150, 500))
        d = _tage(rng, n)
        p = d["X"].to_numpy(dtype=float)
        dat = pd.DatetimeIndex(d["date"])
        for name, kw in (("ohne", {}), ("Ausschüttung 0, Quellensteuer", dict(dividends=np.zeros(n), withholding=15)),
                         ("Rendite 0", dict(yield_=0.0, withholding=26.375)),
                         ("mit Daten", dict(dates=dat)), ("Start 250", dict(start=250.0))):
            r, _ = ruf(sl.index_total_return, p, **kw)
            r = np.asarray(r, dtype=float)
            st = kw.get("start", p[0])
            k.vergleiche("index", st * p / p[0], r, kappa=kappa_kette(n), fall=f"Startwert {s}, {name}")
            k.vergleiche("rendite", p[1:] / p[:-1] - 1, r[1:] / r[:-1] - 1, kappa=kappa_kette(n),
                         fall=f"Startwert {s}, {name}, Renditen")


@eigenschaft(
    "K-11", gesetz="series_leverage mit Hebel 1, Zins 0, TER 0 und Spread 0 ist proportional zum Index.",
    quelle="Hilfe series_leverage (MSCI-Formel)",
    felder={"hebel": toleranz(c=C_KETTE, bezug="feld")}, bausteine=["series_leverage", "slc_kon_idx.cpp:sl_idx_leverage"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        for art in ("handelstage", "kalender"):
            n = int(rng.integers(150, 500))
            d = _tage(rng, n, art=art)
            x = d["X"].to_numpy(dtype=float)
            for start in (100.0, 42.0):
                r, _ = ruf(sl.series_leverage, d, "X", leverage=1, rate=0, expense=0, spread=0, start=start)
                k.vergleiche("hebel", start * x / x[0], np.asarray(r, dtype=float), kappa=kappa_kette(n),
                             fall=f"Startwert {s}, {art}, Start {start}")


def _log_rendite_stat(x):
    v = np.asarray(x, dtype=float)
    lr = np.log(v)
    m = lr.mean()
    sd = lr.std(ddof=1)
    sch = np.mean((lr - m) ** 3) / np.mean((lr - m) ** 2) ** 1.5
    return sd, sch


def _kappa_ziel(ppy, ziel_prozent):
    """Kondition der geometrischen Rendite g = expm1(ppy/n · Σ log r_i): jede gerundete Rendite r_i verfälscht Σ um
    höchstens eps, also g absolut um höchstens ppy · eps · (1 + g); relativ zu |g|: κ = ppy · (1 + |g|) / |g|."""
    g = abs(ziel_prozent) / 100.0
    return ppy * (1.0 + g) / g


@eigenschaft(
    "K-12", gesetz="series_shift_return verschiebt nur das Mittel der Log-Renditen: Streuung und Schiefe bleiben, die "
                   "geometrische Rendite trifft das Ziel.",
    quelle="Hilfe series_shift_return",
    felder={"streuung": toleranz(c=C_KETTE), "schiefe": toleranz(c=C_KETTE), "ziel": toleranz(c=C_KETTE)},
    bausteine=["series_shift_return"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        n = int(rng.integers(500, 3000))
        dat = pd.date_range("2000-01-03", periods=n, freq="B")
        r1 = np.exp(rng.normal(3e-4, 0.01, n) + 0.002 * (rng.random(n) < 0.05))
        r2 = np.exp(rng.normal(-1e-4, 0.02, n))
        d = pd.DataFrame({"date": dat, "us": r1, "eu": r2})
        kap = kappa_kette(n)
        # ppy fest vorgegeben: der Standard (aus den Daten, erklärte Ausnahme) gehört nicht zum Gesetz
        for ppy_arg in (252, 12):
            for ziel in (4.0, {"us": 6.5, "eu": -1.0}):
                r, _ = ruf(sl.series_shift_return, d, ["us", "eu"], ziel, ppy=ppy_arg)
                ppy = float(ppy_arg)
                for c in ("us", "eu"):
                    z = ziel if not isinstance(ziel, dict) else ziel[c]
                    sd0, sk0 = _log_rendite_stat(d[c])
                    sd1, sk1 = _log_rendite_stat(r[c])
                    fall = f"Startwert {s}, Ziel {z} {c}, ppy {ppy_arg}"
                    k.vergleiche("streuung", np.array([sd0]), np.array([sd1]), kappa=kap, fall=fall)
                    k.vergleiche("schiefe", np.array([sk0]), np.array([sk1]), kappa=kap, fall=fall)
                    geo = math.expm1(ppy / n * math.fsum(np.log(r[c].to_numpy(dtype=float))))
                    k.vergleiche("ziel", np.array([z / 100]), np.array([geo]), kappa=_kappa_ziel(ppy, z), fall=fall)
        # Kursniveaus, Zeilen vertauscht: die Zeilenreihenfolge des Ergebnisses bleibt, die Zeitfolge zählt
        p = pd.DataFrame({"date": dat, "x": 100 * np.cumprod(r1)})
        perm = rng.permutation(n)
        pm = p.iloc[perm].reset_index(drop=True)
        r, _ = ruf(sl.series_shift_return, pm, "x", 3.0, type="prices", ppy=252)
        gl = r.sort_values("date")["x"].to_numpy(dtype=float)
        sd0, sk0 = _log_rendite_stat(p["x"].to_numpy()[1:] / p["x"].to_numpy()[:-1])
        sd1, sk1 = _log_rendite_stat(gl[1:] / gl[:-1])
        k.vergleiche("streuung", np.array([sd0]), np.array([sd1]), kappa=kap, fall=f"Startwert {s}, Kurse, Zeilen vertauscht")
        k.vergleiche("schiefe", np.array([sk0]), np.array([sk1]), kappa=kap, fall=f"Startwert {s}, Kurse, Zeilen vertauscht")
        geo = math.expm1(252 / (n - 1) * math.log(gl[-1] / gl[0]))
        k.vergleiche("ziel", np.array([0.03]), np.array([geo]), kappa=_kappa_ziel(252.0, 3.0),
                     fall=f"Startwert {s}, Kurse, Zeilen vertauscht")


@eigenschaft(
    "K-13", gesetz="series_splice: jede Rendite der verketteten Reihe ist die Rendite der Reihe, die laut source an "
                   "diesem Tag gilt; nur am Tag, an dem die erste Reihe nach einer Lücke wieder einsetzt, wird ihr Wert "
                   "unverändert übernommen (dort steht der Sprung auf ihr Niveau), und überall, wo die erste Reihe "
                   "echte Kurse hat, ist der Wert der Kette ihr Wert.",
    quelle="Hilfe series_splice (Wo sie vorliegt, wird sie unverändert übernommen; verkettet mit den Renditen der "
           "nächsten Reihe; Spalte source)",
    felder={"rendite": toleranz(c=C_KETTE), "erste": gleich()}, bausteine=["series_splice"])
def _(k):
    for s in k.startwerte(3, 10):
        rng = k.rng(s)
        proxy = _reihe(rng, 260, "2014-10-01", "kalender")
        mitte = _reihe(rng, 150, "2014-12-15", "handelstage", 5)
        fonds = _reihe(rng, 90, "2015-02-02", "handelstage", 4)
        # eine lange Lücke (mehr als 4 Kalendertage) in der ersten Reihe, in der die zweite echte Kurse hat
        fonds = fonds[(fonds["date"] < "2015-03-09") | (fonds["date"] > "2015-03-22")].reset_index(drop=True)
        q = {"fonds": fonds, "mitte": mitte, "proxy": proxy}
        r, _ = ruf(sl.series_splice, **q)
        al = _ausrichten(q, calendar="day", fill="locf", range="all")
        quellen = set(r["source"].dropna())
        k.pruefe(quellen == set(q), "rendite", f"nicht alle Reihen kommen als source vor: {sorted(quellen)}",
                 f"Startwert {s}")
        tage = lambda x: np.asarray(x.to_numpy(), dtype="datetime64[D]").astype(np.int64).astype(float)  # noqa: E731
        k.vergleiche("erste", tage(al["date"]), tage(r["date"]), art=gleich(), fall=f"Startwert {s}, Kalender")
        v = r["value"].to_numpy(dtype=float)
        # Vergleich der Bruttorenditen 1 + r: die Differenz −1 würde bei kleinen Renditen Stellen verlieren
        ret = v[1:] / v[:-1]
        src = r["source"].to_numpy(dtype=object)
        quelle = src[1:]
        wieder = (quelle == "fonds") & (src[:-1] != "fonds")
        k.pruefe(int(wieder.sum()) >= 1, "rendite", "kein Wiedereinsatz der ersten Reihe in den Daten", f"Startwert {s}")
        soll = np.full(len(ret), np.nan)
        for n_, a in al.items():
            if n_ == "date":
                continue
            x = a.to_numpy(dtype=float)
            with np.errstate(divide="ignore", invalid="ignore"):
                rx = x[1:] / x[:-1]
            m = quelle == n_
            soll[m] = rx[m]
        zeile = np.isnan(soll) | wieder
        k.pruefe(int(zeile.sum()) < 0.1 * len(ret), "rendite", f"{int(zeile.sum())} Zeilen ohne Vergleichsrendite",
                 f"Startwert {s}")
        k.vergleiche("rendite", soll[~zeile], ret[~zeile], kappa=4.0, fall=f"Startwert {s}")
        echt = pd.DatetimeIndex(r["date"]).isin(pd.DatetimeIndex(fonds["date"]))
        fv = pd.Series(fonds["value"].to_numpy(dtype=float), index=pd.DatetimeIndex(fonds["date"]))
        k.vergleiche("erste", fv.reindex(pd.DatetimeIndex(r["date"])).to_numpy(dtype=float)[echt], v[echt],
                     fall=f"Startwert {s}, Werte der ersten Reihe")


@eigenschaft(
    "K-17", gesetz="index_bond mit konstanter Rendite y wächst geometrisch mit y p. a.: I_t = I_0 (1 + y)^(Tage/365,25).",
    quelle="Bündelplan B1, Abnahme (geschlossene Lösung E-BOND)",
    felder={"index": toleranz(1e-12)}, bausteine=["index_bond", "slc_idx_idx.cpp:sl_idx_bond"])
def _(k):
    for s in k.startwerte(2, 8):
        rng = k.rng(s)
        for art in ("handelstage", "kalender"):
            n = int(rng.integers(300, 800))
            d = _tage(rng, n, art=art)
            tage = (pd.DatetimeIndex(d["date"]) - pd.DatetimeIndex(d["date"])[0]).days.to_numpy(dtype=float)
            # jährlicher Kupon: Rendite und effektiver Jahreszins sind dann dieselbe Zahl
            for y in (5.0, 2.0):
                for laufzeit in (10, 3):
                    r, _ = ruf(sl.index_bond, d, yield_=y, maturity=laufzeit, coupon_frequency=1, start=100.0)
                    soll = 100.0 * (1 + y / 100) ** (tage / 365.25)
                    k.vergleiche("index", soll, np.asarray(r, dtype=float),
                                 fall=f"Startwert {s}, {art}, Rendite {y} %, Laufzeit {laufzeit}")
