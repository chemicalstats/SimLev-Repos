"""Eigenschaften von Ausgabe, Meldungen und Auswertung: print-/summary-/plot-Methoden, Dashboard (plot,
export_dashboard), result_index, result_analysis, result_heatmap und der Meldungsweg. Quellen: Hilfe der Funktionen,
Strategie 5.1 bis 5.3, Bündelplan (Abnahmen B0 und B9)."""
from __future__ import annotations

import copy
import inspect
import locale
import math
import os
import re
import tempfile
import warnings

import numpy as np
import pandas as pd

import simlev as sl
from gemeinsam import (EPS, eigenschaft, gleich, kappa_kette, kappa_stoerung, kopie, kurse, ruf, stoere_spalten,
                       streuung, drucktext, toleranz, still)

BUCHSTABE = "A"
GRUPPE = "Ausgabe, Meldungen und Auswertung"

_WURZEL = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))


# ---------------------------------------------------------------------------------------------------------------------
# Hilfen der Gruppe
# ---------------------------------------------------------------------------------------------------------------------

def _sim(df, st, **kw):
    return ruf(sl.simulation, df, st, **kw)[0]


_ZWISCHEN: dict = {}


def _fall(k, s, name):
    """Ergebnis einer Simulation (zwei Anlagen) für Startwert s; Fälle: kaufen, sparplan, steuer. Zwischengespeichert."""
    n = k.anzahl(500, 900)
    schluessel = ("fall", s, n, name)
    if schluessel not in _ZWISCHEN:
        rng = k.rng(s)
        df = kurse(rng, n, ("A", "B"), drift=(5e-4, 2e-4), vol=(0.012, 0.006))
        pe = (30.0, 15.0) if name == "steuer" else (0.0, 0.0)
        st = sl.create_strategy(A=sl.asset_config(share=0.6, spread=0.1, partial_exemption=pe[0]),
                                B=sl.asset_config(share=0.4, partial_exemption=pe[1]))
        kw = {"kaufen": {},
              "sparplan": dict(dca=sl.dca_plan(100, 1), rebalance=sl.rebalance_plan(span=3)),
              "steuer": dict(dca=sl.dca_plan(150, 1), rebalance=sl.rebalance_plan(span=3),
                             tax=sl.tax_profile(base_rate=2.5, sparer_pauschbetrag=500))}[name]
        _ZWISCHEN[schluessel] = (df, st, kw, _sim(df, st, **kw))
    return _ZWISCHEN[schluessel]


def _faelle(k, s):
    return [(nm, _fall(k, s, nm)[3]) for nm in ("kaufen", "sparplan", "steuer")]


def _reihe(rng, n, anlage="A"):
    """Kalendertage (keine aufgefüllten Tage), eine Anlage, ab dem 1. Januar (Grundlage der Heatmap)."""
    return kurse(rng, n, (anlage,), kalender="kalender", start="2015-01-01", drift=3e-4, vol=0.01)


def _einzel(df, anlage="A", **kw):
    """Simulation mit einer Anlage ohne Kosten: der zeitgewichtete Index hängt dann nicht von Zahlungen ab."""
    st = sl.create_strategy(**{anlage: sl.asset_config(share=1.0)})
    return _sim(df, st, **kw)


def _objekte(k, s):
    """Objekte mit print-/summary-Methode für Startwert s: Name -> (Objekt, hat summary)."""
    schluessel = ("objekte", s, k.kurz)
    if schluessel not in _ZWISCHEN:
        rng = k.rng(s)
        df = _reihe(rng, k.anzahl(1500, 2200))
        r = _einzel(df, dca=sl.dca_plan(100, 1))
        d, _ = ruf(sl.result_analysis, r)
        h, _ = ruf(sl.result_heatmap, r, max_years=4)
        _ZWISCHEN[schluessel] = {
            "simulation(kaufen)": _fall(k, s, "kaufen")[3],
            "simulation(sparplan)": _fall(k, s, "sparplan")[3],
            "simulation(steuer)": _fall(k, s, "steuer")[3],
            "result_analysis": d,
            "result_heatmap": h,
            "tax_tariff": ruf(sl.tax_tariff, year=2024)[0],
        }
    return _ZWISCHEN[schluessel]


def _summary_text(obj) -> str | None:
    """Text der Zusammenfassung (summary-Methode oder summary() des Pakets), None, wenn es keine gibt."""
    import contextlib
    import io
    f = getattr(obj, "summary", None)
    if not callable(f):
        f = sl.summary
        if not isinstance(obj, (sl.SimLevResult, sl.SimLevAnalysis)):
            return None
        f = (lambda o=obj: sl.summary(o))
    out = io.StringIO()
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        with contextlib.redirect_stdout(out):
            s = f()
    text = out.getvalue()
    if s is not None:
        text += s if isinstance(s, str) else drucktext(s)
    return text


def _zahl(x) -> np.ndarray:
    """Zahlen eines DataFrame, Series oder Arrays als float-Array (fehlende Werte als NaN)."""
    a = x.to_numpy(dtype=float, na_value=np.nan) if hasattr(x, "to_numpy") else np.asarray(x, dtype=float)
    return np.where(np.isnan(a), np.nan, a)          # R-NA (NaN mit Nutzlast) zu gewöhnlichem NaN


def _zahlen_text(text: str) -> list:
    return re.findall(r"[+-]?\d+(?:\.\d+)?", text)


# ---------------------------------------------------------------------------------------------------------------------
# Druck und Grafik
# ---------------------------------------------------------------------------------------------------------------------

@eigenschaft(
    "A-01", gesetz="Wiederholung: print und summary desselben Objekts sind zweimal hintereinander zeichengleich.",
    quelle="Strategie 5.1 (Reliabilität)",
    felder={"druck": gleich()}, bausteine=["print-/summary-Methoden", "core/slc_gfm_rbase_fmt.cpp"])
def _(k):
    for s in k.startwerte(2, 6):
        for name, obj in _objekte(k, s).items():
            a, b = drucktext(obj), drucktext(obj)
            k.pruefe(len(a.strip()) > 0, "druck", "print druckt nichts", f"Startwert {s}, {name}")
            k.vergleiche("druck", a, b, fall=f"Startwert {s}, print({name})")
            sa, sb = _summary_text(obj), _summary_text(obj)
            if sa is not None:
                k.pruefe(len(sa.strip()) > 0, "druck", "summary druckt nichts", f"Startwert {s}, {name}")
                k.vergleiche("druck", sa, sb, fall=f"Startwert {s}, summary({name})")
            if name.startswith("simulation"):
                k.vergleiche("druck", drucktext(sl.summary(obj)), drucktext(sl.summary(obj)),
                             fall=f"Startwert {s}, sl.summary({name})")


@eigenschaft(
    "A-02", gesetz="Drucken ändert das Objekt nicht (Felder vorher und nachher bitgleich).",
    quelle="Hilfe summary, plot (generisch, rufen die Methode auf)",
    felder={"objekt": gleich()}, bausteine=["print", "summary", "plot"])
def _(k):
    for s in k.startwerte(2, 6):
        for name, obj in _objekte(k, s).items():
            vorher = copy.deepcopy(obj)
            drucktext(obj)
            k.vergleiche("objekt", vorher, obj, fall=f"Startwert {s}, print({name})")
            _summary_text(obj)
            k.vergleiche("objekt", vorher, obj, fall=f"Startwert {s}, summary({name})")
            if hasattr(obj, "plot"):
                try:
                    with still():
                        obj.plot()
                except Exception as ex:  # noqa: BLE001
                    k.verletzt("objekt", f"plot bricht ab: {str(ex)[:100]}", f"Startwert {s}, {name}")
                    continue
                k.vergleiche("objekt", vorher, obj, fall=f"Startwert {s}, plot({name})")


@eigenschaft(
    "A-03", gesetz="plot: die dargestellten Werte je Panel (data) sind die Felder des Ergebnisses "
                   "(Wertentwicklung = worth bzw. twr_index, Drawdown = drawdowns); die Einzahlungen sind invested "
                   "und, mit compare, die zweite Reihe deren worth.",
    quelle="Hilfe plot (dargestellte Werte je Panel in data)",
    felder={"wert": gleich(), "drawdown": gleich(), "einzahlung": gleich(), "tage": gleich()},
    bausteine=["plot", "export_dashboard", "_iau_svg.py"])
def _(k):
    for s in k.startwerte(3, 8):
        faelle = _faelle(k, s)
        for name, r in faelle:
            p, _ = ruf(r.plot)
            fall = f"Startwert {s}, {name}"
            d = p.data
            k.pruefe("performance" in d and "drawdown" in d, "wert", "Panel performance oder drawdown fehlt", fall)
            if "performance" not in d or "drawdown" not in d:
                continue
            k.vergleiche("wert", d["performance"]["strategy"].to_numpy(dtype=float), np.asarray(r["worth"], float),
                         fall=fall)
            k.vergleiche("drawdown", d["drawdown"]["drawdown"].to_numpy(dtype=float),
                         np.asarray(r["drawdowns"], float), fall=fall)
            k.vergleiche("tage", [str(x)[:10] for x in d["performance"]["date"]],
                         [str(x)[:10] for x in np.asarray(r["dates"])], fall=fall)
            if r["external_flows"]:
                k.pruefe("invested" in d["performance"].columns, "einzahlung", "Spalte invested fehlt", fall)
                if "invested" in d["performance"].columns:
                    k.vergleiche("einzahlung", d["performance"]["invested"].to_numpy(dtype=float),
                                 np.asarray(r["invested"], float), fall=fall)
            else:
                k.pruefe("invested" not in d["performance"].columns, "einzahlung",
                         "ohne Einzahlungen gibt es keine Einzahlungsreihe", fall)
        # zweite Reihe mit compare: Spalte compare ist das worth des zweiten Ergebnisses
        a, b = faelle[0][1], faelle[1][1]
        p, _ = ruf(a.plot, compare=b)
        if "performance" in p.data and "compare" in p.data["performance"].columns:
            k.vergleiche("wert", p.data["performance"]["compare"].to_numpy(dtype=float), np.asarray(b["worth"], float),
                         fall=f"Startwert {s}, compare")
        else:
            k.verletzt("wert", "Spalte compare fehlt im Panel performance", f"Startwert {s}")


def _svg_dateien(r, **kw):
    """(export_dashboard-Text, plot-Datei-Text, plot-svg-Text) für gleiche Größe und gleiche weitere Argumente."""
    breite, hoehe = kw.pop("breite", 14), kw.pop("hoehe", 10)
    with tempfile.TemporaryDirectory() as ordner:
        f1, f2 = os.path.join(ordner, "export.svg"), os.path.join(ordner, "plot.svg")
        ruf(sl.export_dashboard, r, filename=f1, width=breite, height=hoehe, **kw)
        p, _ = ruf(r.plot, width=breite * 100, height=hoehe * 100, file=f2, **kw)
        with open(f1, "rb") as fh:
            a = fh.read()
        with open(f2, "rb") as fh:
            b = fh.read()
    return a, b, str(p.svg).encode("utf-8")


@eigenschaft(
    "A-04", gesetz="export_dashboard schreibt dieselbe SVG wie plot(..., file = \"….svg\") und nur mit Endung .svg.",
    quelle="Hilfe export_dashboard",
    felder={"svg": gleich(), "endung": gleich()}, bausteine=["export_dashboard"])
def _(k):
    for s in k.startwerte(2, 5):
        for name in ("kaufen", "sparplan"):
            r = _fall(k, s, name)[3]
            for kw in ({}, {"style": "compact"}, {"breite": 9, "hoehe": 6}):
                a, b, c = _svg_dateien(r, **dict(kw))
                fall = f"Startwert {s}, {name}, {kw or 'Standard'}"
                k.pruefe(len(a) > 100, "svg", "Datei fast leer", fall)
                k.vergleiche("svg", a.decode("utf-8"), b.decode("utf-8"), fall=fall + ", Datei gegen Datei")
                k.vergleiche("svg", b.decode("utf-8"), c.decode("utf-8"), fall=fall + ", Datei gegen svg-Feld")
        r = _fall(k, s, "kaufen")[3]
        with tempfile.TemporaryDirectory() as ordner:
            for ende in ("dash.png", "dash.pdf", "dash.svg.txt", "dash"):
                pfad = os.path.join(ordner, ende)
                k.bricht_ab("endung", sl.export_dashboard, r, filename=pfad, fall=f"Startwert {s}, {ende}")
                k.pruefe(not os.path.exists(pfad), "endung", f"Datei {ende} wurde trotz Abbruch geschrieben",
                         f"Startwert {s}")
            k.bricht_ab("endung", r.plot, file=os.path.join(ordner, "dash.png"), fall=f"Startwert {s}, plot png")


@eigenschaft(
    "A-05", gesetz="result_index gibt den gespeicherten twr_index zurück.",
    quelle="Hilfe result_index",
    felder={"index": gleich(), "tage": gleich(), "wert": gleich()}, bausteine=["result_index"])
def _(k):
    for s in k.startwerte(3, 8):
        for name, r in _faelle(k, s):
            fall = f"Startwert {s}, {name}"
            tw = np.asarray(r["twr_index"], dtype=float)
            ri1, _ = ruf(sl.result_index, r, base=1)
            k.vergleiche("index", ri1["value"].to_numpy(dtype=float), tw, fall=fall + ", base = 1")
            ri, _ = ruf(sl.result_index, r)
            k.vergleiche("index", ri["value"].to_numpy(dtype=float), 100.0 * tw, fall=fall + ", base = 100")
            k.vergleiche("wert", ri["worth"].to_numpy(dtype=float), np.asarray(r["worth"], float), fall=fall)
            k.vergleiche("tage", [str(x)[:10] for x in ri["date"]], [str(x)[:10] for x in np.asarray(r["dates"])],
                         fall=fall)


# ---------------------------------------------------------------------------------------------------------------------
# Auswertung
# ---------------------------------------------------------------------------------------------------------------------

_OHNE_RENDITE = ("mwrr", "taxes", "trades_per_year")     # hängen von Zahlungen, Steuern und Handel ab


@eigenschaft(
    "A-06", gesetz="result_analysis: Sparplan-Zuflüsse ändern die Renditekennzahlen nicht (Grundlage ist der "
                   "zeitgewichtete Wertindex); gleiches Ergebnis mit anderen Raten und aus dem Wertindex allein.",
    quelle="Hilfe result_analysis",
    felder={"kennzahlen": toleranz(c=16, bezug="element")}, bausteine=["result_analysis", "result_index"])
def _(k):
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(1200, 2000)
        df = _reihe(rng, n)
        ref, _ = ruf(sl.result_analysis, _einzel(df))
        ref = ref["metrics"].drop(index=list(_OHNE_RENDITE))
        for rate in (100.0, 750.0):
            r = _einzel(df, dca=sl.dca_plan(rate, 1))
            k.pruefe(bool(r["external_flows"]), "kennzahlen", "Sparplan ohne Zahlungen: Daten ungeeignet",
                     f"Startwert {s}, Rate {rate}")
            a, _ = ruf(sl.result_analysis, r)
            m = a["metrics"].drop(index=list(_OHNE_RENDITE))
            k.vergleiche("kennzahlen", ref, m, fall=f"Startwert {s}, Rate {rate} gegen ohne Sparplan", kappa=float(n))
            ri, _ = ruf(sl.result_index, r)
            b, _ = ruf(sl.result_analysis, ri[["date", "value"]])
            mb = b["metrics"].drop(index=list(_OHNE_RENDITE))
            k.vergleiche("kennzahlen", m, mb, fall=f"Startwert {s}, Rate {rate}, Ergebnis gegen Wertindex",
                         kappa=float(n))


@eigenschaft(
    "A-07", gesetz="result_heatmap: Kurse mal Konstante ändern die Renditen nicht.",
    quelle="Strategie 5.2 (Skalierung); Hilfe result_heatmap",
    felder={"matrix": toleranz(c=4, bezug="element"), "summary": toleranz(c=4, bezug="element")},
    bausteine=["result_heatmap"])
def _(k):
    # Verglichen wird der Wachstumsfaktor (1 + Rendite)^h je Haltedauer h, nicht die Rendite: die Rendite ist nahe 0
    # schlecht konditioniert (sie entsteht als expm1(log(q) / h) aus dem Quotienten q zweier Kurse; dessen Rundung
    # wirkt absolut, relativ also um 1 / |log q| verstärkt). Das war der Verstoß nahe Rendite 0. κ je Haltedauer =
    # Rundungskette kappa_kette(h + 4): zwei skalierte Kurse und ihr Quotient (3), Wurzel über expm1/log (1), im Test
    # 1 + r hoch h (h). Gemessen (40 Reihen, 6 Faktoren): größter Fehler etwa h + 0,5 eps.
    for s in k.startwerte(3, 8):
        rng = k.rng(s)
        n = k.anzahl(2800, 4000)
        d = _reihe(rng, n).rename(columns={"A": "value"})
        ref, _ = ruf(sl.result_heatmap, d, max_years=6)
        k.pruefe(int(np.isfinite(np.asarray(ref["matrix"], float)).sum()) > 10, "matrix",
                 "Heatmap fast leer: Daten ungeeignet", f"Startwert {s}")
        for c in (3.0, 1234.5, 1.0 / 7.0, 0.125):
            h, _ = ruf(sl.result_heatmap, d.assign(value=d["value"].to_numpy(dtype=float) * c), max_years=6)
            m0, m1 = _zahl(ref["matrix"]), _zahl(h["matrix"])
            for j in range(m0.shape[1]):
                k.vergleiche("matrix", (1.0 + m0[:, j]) ** (j + 1), (1.0 + m1[:, j]) ** (j + 1),
                             fall=f"Startwert {s}, Faktor {c:g}, Haltedauer {j + 1}", kappa=kappa_kette(j + 5))
            sj = _zahl(ref["summary"]["years"])
            for sp in ("min", "median", "max"):
                x0, x1 = _zahl(ref["summary"][sp]), _zahl(h["summary"][sp])
                for i, jahre in enumerate(sj):
                    k.vergleiche("summary", (1.0 + x0[i]) ** jahre, (1.0 + x1[i]) ** jahre,
                                 fall=f"Startwert {s}, Faktor {c:g}, summary {sp}, Haltedauer {jahre:g}",
                                 kappa=kappa_kette(int(jahre) + 4))
            for sp in ("share_negative", "n", "years"):
                k.vergleiche("summary", _zahl(ref["summary"][sp]), _zahl(h["summary"][sp]),
                             fall=f"Startwert {s}, Faktor {c:g}, summary {sp}", art=gleich())


# ---------------------------------------------------------------------------------------------------------------------
# Meldungsweg
# ---------------------------------------------------------------------------------------------------------------------

def _vorlagen() -> list:
    """Regulären Ausdrücke der Meldungsvorlagen aus core/meldungen.tsv (feste Textteile in Reihenfolge)."""
    if "vorlagen" in _ZWISCHEN:
        return _ZWISCHEN["vorlagen"]
    out = []
    pfad = os.path.join(_WURZEL, "core", "meldungen.tsv")
    with open(pfad, encoding="utf-8") as fh:
        for zeile in fh:
            if zeile.startswith("#") or not zeile.strip():
                continue
            teile = zeile.rstrip("\n").split("\t", 2)
            if len(teile) < 3 or teile[0] == "tabelle":
                continue
            text = teile[2].replace("\\n", "\n").replace("\\t", "\t").replace("\\\\", "\\")
            stuecke = [x for x in re.split(r"%(?:[-+ 0#]*\d*(?:\.\d+)?[sdfgxeEG]|%)", text)]
            fest = sum(len(x.strip()) for x in stuecke)
            if fest < 12:
                continue
            out.append(re.compile(".*?".join(re.escape(x) for x in stuecke), re.S))
    _ZWISCHEN["vorlagen"] = out
    return out


def _fehlertext(f, *args, **kw) -> str | None:
    try:
        with still():
            f(*args, **kw)
    except Exception as ex:  # noqa: BLE001
        return str(ex)
    return None


@eigenschaft(
    "A-08", gesetz="Jede Meldung an Anwender kommt aus core/meldungen.tsv (kein roher Text der Basissprache).",
    quelle="Bündelplan B0, Abnahme (jede Meldung hat einen Schlüssel)",
    gilt="heute",
    felder={"text": gleich()}, bausteine=["_meldungen.py", "core/meldungen.tsv"])
def _(k):
    rng = k.rng(k.startwerte(1, 1)[0])
    df = kurse(rng, 120, ("A", "B"))
    st = sl.create_strategy(A=sl.asset_config(share=1.0))
    faelle = [
        ("asset_config: unbekannte Klasse", sl.asset_config, (), dict(asset_class="gibt_es_nicht")),
        ("dca_plan: unbekannte Einheit", sl.dca_plan, (100, 1), dict(unit="gibt_es_nicht")),
        ("rebalance_plan: unbekannte Einheit", sl.rebalance_plan, (), dict(span=1, unit="gibt_es_nicht")),
        ("tactical_rules: Tippfehler im Regeltext", sl.tactical_rules,
         (df, [{"when": "A > (", "weights": {"A": 1.0}}], {"A": 1.0}), {}),
        ("tactical_rules: unbekannte Spalte im Regeltext", sl.tactical_rules,
         (df, [{"when": "Z > 1", "weights": {"A": 1.0}}], {"A": 1.0}), {}),
        ("simulation: negatives Startkapital", sl.simulation, (df, st), dict(start_value=-5)),
        ("dca_plan: Betrag kein Zahl", sl.dca_plan, ("x", 1), {}),
        ("result_heatmap: max_years 0", sl.result_heatmap, (df, ), dict(max_years=0)),
    ]
    vorlagen = _vorlagen()
    k.pruefe(len(vorlagen) > 100, "text", "zu wenige Vorlagen aus meldungen.tsv gelesen")
    for name, f, a, kw in faelle:
        text = _fehlertext(f, *a, **kw)
        if text is None:
            k.verletzt("text", "kein Abbruch, Meldung nicht prüfbar", name)
            continue
        passt = any(v.search(text) for v in vorlagen)
        k.pruefe(passt, "text", f"Text nicht aus meldungen.tsv: {text[:110]!r}", name)


@eigenschaft(
    "A-09", gesetz="Python warnt bei jedem Aufruf, nicht nur beim ersten.",
    quelle="Bündelplan B0, Abnahme (WARN-1)",
    gilt="heute",
    felder={"warnungen": gleich()}, bausteine=["Warnweg der Hülle", "python/src/_ext_slc_hull.h"])
def _(k):
    def zaehle(f, n):
        with warnings.catch_warnings(record=True) as w:
            warnings.simplefilter("default")        # Standardverhalten von Python: gleiche Stelle nur einmal
            for _i in range(n):
                f()
        return len(w)

    for s in k.startwerte(2, 4):
        rng = k.rng(s)
        n = 3
        df = kurse(rng, 200, ("A", "B"))
        st = sl.create_strategy(A=sl.asset_config(share=0.6), B=sl.asset_config(share=0.4))
        k.vergleiche("warnungen", zaehle(lambda: sl.simulation(df, st, risk_free=0.02), n), n,
                     fall=f"Startwert {s}, simulation(risk_free = 0.02) {n} mal")
        # Studien auf mehreren Datensätzen: Spalte ohne Schwankung warnt je Aufruf (overfit_pbo)
        x = rng.standard_normal((400, 5)) * 0.01
        x[:, 2] = 0.0
        k.vergleiche("warnungen", zaehle(lambda: sl.overfit_pbo(x, S=4), n), n,
                     fall=f"Startwert {s}, overfit_pbo mit Spalte ohne Schwankung {n} mal")


@eigenschaft(
    "A-15", gesetz="Studien über simulation() geben jede Warnung der inneren Läufe nach der Studie einmal aus, bei n "
                   "Läufen mit „(n-mal)“, und legen sie mit der Anzahl im Attribut warnings ab.",
    quelle="Bündelplan B0, Abnahme (WARN-1: der Sammler gibt jede Warnung einmal mit Anzahl aus)",
    felder={"anzahl": gleich(), "text": gleich()},
    bausteine=["_stu_util._lauf_sammeln", "_ueb_util._warnungen_ausgeben", "sensitivity_grid", "param_search"])
def _(k):
    for s in k.startwerte(1, 3):
        rng = k.rng(s)
        n = int(rng.integers(2, 5))
        df = kurse(rng, 150, ("A", "B"))
        st = sl.create_strategy(A=sl.asset_config(share=1.0))
        werte = [1000.0 * (j + 1) for j in range(n)]
        for name, f in (("sensitivity_grid", lambda: sl.sensitivity_grid(df, st, {"start_value": werte},
                                                                         sim_args={"risk_free": 0.02}, cores=1)),
                        ("param_search", lambda: sl.param_search(df, space={"start_value": werte}, strategy=st,
                                                                 sim_args={"risk_free": 0.02}, cores=1))):
            with still() as alle:
                res = f()
            texte = [t for t in alle if "risk_free" in t]
            fall = f"Startwert {s}, {name} mit {n} Läufen"
            k.vergleiche("anzahl", len(texte), 1, fall=fall + " (Zahl der Warnungen)")
            k.pruefe(bool(texte) and texte[0].endswith("(%d-mal)" % n), "text", f"ohne „({n}-mal)“: {texte!r}"[:150],
                     fall)
            tab = res.attrs.get("warnings") if isinstance(getattr(res, "attrs", None), dict) else None
            k.pruefe(tab is not None and list(tab["count"]) == [n], "anzahl", "Attribut warnings fehlt oder falsche Anzahl",
                     fall)


def _druck_unter(lokal: str, r) -> tuple[str, str]:
    """(print-Text, summary-Text) unter der Spracheinstellung ``lokal`` für LC_NUMERIC, danach zurückgesetzt."""
    alt = locale.setlocale(locale.LC_NUMERIC)
    try:
        locale.setlocale(locale.LC_NUMERIC, lokal)
        return drucktext(r), drucktext(r.summary())
    finally:
        locale.setlocale(locale.LC_NUMERIC, alt)


@eigenschaft(
    "A-10", gesetz="Druck unter deutscher Spracheinstellung (LC_NUMERIC de_DE) ist zeichengleich mit dem Druck unter "
                   "C.UTF-8; ohne SIMLEV_LOCPATH MANGEL.",
    quelle="Bündelplan B9, Abnahme (E-LOCALE); Kernvertrag (gedruckte Ausgaben zeichengleich)",
    gilt="heute",
    felder={"druck": gleich(), "grafik": gleich()}, bausteine=["core/slc_gfm_rbase_fmt.cpp", "_dsh_dashboard.py"])
def _(k):
    pfad = k.umgebung("SIMLEV_LOCPATH")
    alt_pfad = os.environ.get("LOCPATH")
    os.environ["LOCPATH"] = pfad
    try:
        alt = locale.setlocale(locale.LC_NUMERIC)
        try:
            locale.setlocale(locale.LC_NUMERIC, "de_DE.UTF-8")
        except locale.Error:
            k.mangel("Spracheinstellung de_DE.UTF-8 ist unter SIMLEV_LOCPATH nicht vorhanden")
        finally:
            locale.setlocale(locale.LC_NUMERIC, alt)
        for s in k.startwerte(2, 4):
            for name, r in _faelle(k, s):
                fall = f"Startwert {s}, {name}"
                ref = (drucktext(r), drucktext(r.summary()))
                try:
                    de = _druck_unter("de_DE.UTF-8", r)
                except Exception as ex:  # noqa: BLE001
                    k.verletzt("druck", f"Druck bricht unter de_DE ab: {str(ex)[:100]}", fall)
                    continue
                k.vergleiche("druck", ref[0], de[0], fall=fall + ", print")
                k.vergleiche("druck", ref[1], de[1], fall=fall + ", summary")
                alt = locale.setlocale(locale.LC_NUMERIC)
                try:
                    locale.setlocale(locale.LC_NUMERIC, "de_DE.UTF-8")
                    try:
                        svg = str(ruf(r.plot)[0].svg)
                    except Exception as ex:  # noqa: BLE001
                        k.verletzt("grafik", f"plot bricht unter de_DE ab: {str(ex)[:100]}", fall)
                        continue
                finally:
                    locale.setlocale(locale.LC_NUMERIC, alt)
                k.vergleiche("grafik", str(ruf(r.plot)[0].svg), svg, fall=fall + ", plot")
    finally:
        if alt_pfad is None:
            os.environ.pop("LOCPATH", None)
        else:
            os.environ["LOCPATH"] = alt_pfad


@eigenschaft(
    "A-11", gesetz="Grafik läuft unter Python vor 3.13 (ohne math.fma), und liefert dasselbe Bild wie mit math.fma.",
    quelle="Bündelplan B9, Abnahme (E-PYVER)",
    gilt="heute",
    felder={"laeuft": gleich(), "bild": gleich()}, bausteine=["_iau_svg.py:_fma"])
def _(k):
    # Läuft Python ohne math.fma, gilt es unmittelbar; sonst wird das Fehlen nachgestellt (Attribut entfernen) und
    # danach zurückgesetzt.
    s = k.startwerte(1, 1)[0]
    rng = k.rng(s)
    df = _reihe(rng, k.anzahl(1500, 2500))
    r = _einzel(df, dca=sl.dca_plan(100, 1))
    a = ruf(sl.result_analysis, r)[0]
    h = ruf(sl.result_heatmap, r, max_years=3)[0]
    grafiken = [("result_analysis: " + t, (lambda t=t: a.plot(type=t))) for t in
                ("overview", "growth", "drawdown", "rolling", "annual", "monthly")]
    grafiken.append(("result_heatmap", lambda: h.plot()))
    grafiken.append(("simulation", lambda: r.plot()))
    mit = {}
    if hasattr(math, "fma"):
        for name, f in grafiken:
            mit[name] = str(ruf(f)[0].svg)
    fma = getattr(math, "fma", None)
    if fma is not None:
        del math.fma
    try:
        for name, f in grafiken:
            try:
                bild = str(ruf(f)[0].svg)
            except Exception as ex:  # noqa: BLE001
                k.verletzt("laeuft", f"Grafik bricht ohne math.fma ab: {type(ex).__name__}: {str(ex)[:80]}", name)
                continue
            k.pruefe(len(bild) > 100, "laeuft", "Grafik leer", name)
            if name in mit:
                k.vergleiche("bild", mit[name], bild, fall=name)
    finally:
        if fma is not None:
            math.fma = fma


@eigenschaft(
    "A-12", gesetz="Dashboard: das Fenster der rollierenden Renditen ist wählbar, Standard 1 Jahr.",
    quelle="Bündelplan B9 (Antwort zu E-DASH)",
    gilt="heute",
    felder={"fenster": gleich()}, bausteine=["plot", "export_dashboard", "_dsh_dashboard.py"])
def _(k):
    # Standard 1 Jahr: die rollierende Reihe beginnt rund ein Jahr nach dem Start (Kalendertage).
    kennwort = [p for p in inspect.signature(sl._dsh_dashboard.plot_dashboard).parameters
                if re.search(r"roll|window|fenster", p, re.I)]
    k.pruefe(bool(kennwort), "fenster", "plot/plot_dashboard hat kein Argument für das Fenster der rollierenden "
                                        "Renditen")
    for s in k.startwerte(2, 4):
        r = _fall(k, s, "kaufen")[3]
        d = ruf(r.plot)[0].data
        if "rolling" not in d or len(d["rolling"]) == 0:
            k.verletzt("fenster", "Panel rolling fehlt oder ist leer", f"Startwert {s}")
            continue
        start = pd.Timestamp(np.asarray(r["dates"])[0])
        erste = pd.Timestamp(d["rolling"]["date"].iloc[0])
        tage = (erste - start).days
        k.pruefe(360 <= tage <= 372, "fenster", f"erste rollierende Rendite {tage} Tage nach dem Start "
                                                f"(erwartet rund 365)", f"Startwert {s}")
        if kennwort:
            kurz = ruf(r.plot, **{kennwort[0]: 0.5})[0].data["rolling"]
            lang = ruf(r.plot, **{kennwort[0]: 2})[0].data["rolling"]
            k.pruefe(len(kurz) > len(lang), "fenster", "kürzeres Fenster gibt nicht mehr Werte", f"Startwert {s}")


# ---------------------------------------------------------------------------------------------------------------------
# Text der Kennzahlen
# ---------------------------------------------------------------------------------------------------------------------

def _gedruckt(text: str, marke: str) -> str | None:
    m = re.search(re.escape(marke) + r"\s+([+-]?\d+\.\d+)%", text)
    return m.group(1) if m else None


@eigenschaft(
    "A-13", gesetz="summary(result) zeigt cagr und ttwror wie im Ergebnis (gerundet nach der Druckregel: Prozent, "
                   "zwei Nachkommastellen, mit Vorzeichen).",
    quelle="Hilfe simulation() (print und summary)",
    felder={"text": gleich()}, bausteine=["summary"])
def _(k):
    for s in k.startwerte(4, 12):
        for name, r in _faelle(k, s):
            fall = f"Startwert {s}, {name}"
            text = drucktext(sl.summary(r))
            for feld, marke in (("cagr", "CAGR:"), ("ttwror", "TTWROR:")):
                v = float(r[feld])
                k.pruefe(math.isfinite(v), "text", f"{feld} nicht endlich: Daten ungeeignet", fall)
                if not math.isfinite(v):
                    continue
                k.vergleiche("text", _gedruckt(text, marke) or "<fehlt>", "%+.2f" % (100.0 * v),
                             fall=f"{fall}, {feld}")
            # print zeigt dieselben Zahlen wie summary
            pr = drucktext(r)
            for marke in ("CAGR:", "TTWROR:"):
                k.vergleiche("text", _gedruckt(pr, marke) or "<fehlt>", _gedruckt(text, marke) or "<fehlt>",
                             fall=f"{fall}, print gegen summary, {marke}")


def _kandidaten(r) -> list:
    """Skalare Kennzahlen eines Ergebnisses (Anteile und Beträge), die im Druck vorkommen können."""
    out = [float(r["cagr"]), float(r["ttwror"]), float(np.asarray(r["worth"])[-1]),
           float(np.asarray(r["invested"])[-1])]
    st = r["statistics"]
    for key in (st.keys() if hasattr(st, "keys") else []):
        try:
            v = float(st[key])
        except (TypeError, ValueError):
            continue
        out.append(v)
    return out


def _rundungsgrenze(r1, r2, d: int) -> bool:
    """Gibt es eine Kennzahl, die bei d Nachkommastellen (als Zahl oder in Prozent) in r1 und r2 verschieden rundet?"""
    for u, v in zip(_kandidaten(r1), _kandidaten(r2)):
        for f in (1.0, 100.0):
            a, b = u * f * 10 ** d, v * f * 10 ** d
            if math.isfinite(a) and math.isfinite(b) and math.floor(a + 0.5) != math.floor(b + 0.5):
                return True
    return False


@eigenschaft(
    "A-14", gesetz="Störungstest: der Druck ist unter einer Störung von 1e-13 zeichengleich, außer bei Zahlen, die "
                   "näher als die Störung an einer Rundungsgrenze liegen.",
    quelle="Strategie 5.3 (Störungstest: sonst weniger gedruckte Stellen)",
    felder={"druck": gleich()}, bausteine=["print-Methoden", "core/slc_gfm_rbase_fmt.cpp"])
def _(k):
    for s in k.startwerte(3, 10):
        for name in ("kaufen", "sparplan", "steuer"):
            df, st, kw, r = _fall(k, s, name)
            rng = k.rng(s + 1)
            r2 = _sim(stoere_spalten(df, ["A", "B"], rng), st, **kw)
            fall = f"Startwert {s}, {name}"
            wirkt = streuung({"w": np.asarray(r["worth"])}, {"w": np.asarray(r2["worth"])})
            k.pruefe(0 < wirkt < kappa_stoerung(1000.0), "druck",
                     f"Störung wirkt nicht oder zu stark (Streuung {wirkt:.3g})", fall)
            for art, f in (("print", drucktext), ("summary", lambda o: drucktext(sl.summary(o)))):
                a, b = f(r).splitlines(), f(r2).splitlines()
                if len(a) != len(b):
                    k.verletzt("druck", f"{art}: Zeilenzahl {len(a)} gegen {len(b)}", fall)
                    continue
                for za, zb in zip(a, b):
                    if za == zb:
                        continue
                    na, nb = _zahlen_text(za), _zahlen_text(zb)
                    if re.sub(r"[+-]?\d+(?:\.\d+)?", "#", za) != re.sub(r"[+-]?\d+(?:\.\d+)?", "#", zb) or \
                            len(na) != len(nb):
                        k.verletzt("druck", f"{art}: Text verschieden: {za.strip()!r} gegen {zb.strip()!r}", fall)
                        continue
                    for x, y in zip(na, nb):
                        if x == y:
                            continue
                        d = len(x.split(".")[1]) if "." in x else 0
                        nah = abs(float(x) - float(y)) <= 1.0000001 * 10.0 ** (-d)
                        k.pruefe(nah and _rundungsgrenze(r, r2, d), "druck",
                                 f"{art}: {x} gegen {y} ohne Rundungsgrenze in der Nähe ({za.strip()!r})", fall)


@eigenschaft(
    "A-16", gesetz="Hilfe aus dem Funktionsregister: jede exportierte Funktion hat in jeder ihrer Sprachen Hilfe, die "
                   "Argumente der Hilfe sind die der Signatur, und die Signaturzeile der Julia-Hilfe passt zum Code "
                   "(statischer Teil von tests/werkzeuge/doku/hilfe.py; die Beispiele laufen mit --beispiele).",
    quelle="Bündelplan B9, Abnahme (HLP-1: Eine Quelle + Prüfung)", felder={"hilfe": gleich()},
    bausteine=["register/funktionen.tsv", "tests/werkzeuge/doku/hilfe.py", "core/gen_indikatoren.py"])
def _(k):
    import sys as _sys
    root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    _sys.path.insert(0, os.path.join(root, "tests", "werkzeuge", "doku"))
    import hilfe as _hilfe
    K, reg = _hilfe.inventar(root)
    for b in _hilfe.pruefe_statisch(root, K, reg, None):
        k.verletzt("hilfe", "%s (%s, %s): %s" % b, b[0])
    k.pruefe(len(reg) > 0, "hilfe", "Funktionsregister leer", "register/funktionen.tsv")
