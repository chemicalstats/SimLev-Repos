#!/usr/bin/env python3
"""Erzeugt STRUKTUR.md (Zuordnungstabelle R / Python / Julia) aus api.json.

Aufruf aus der Repo-Wurzel (nach compare_api.py)::

    python3 tests/schnittstelle/make_struktur.py [--api tests/schnittstelle/api.json] [--out STRUKTUR.md]

Nur Standardbibliothek. Die Datei wird vollständig neu geschrieben; Änderungen
von Hand gehen verloren (Kopf und Schichten stehen hier im Skript; die Stufen je
Bereich liest es aus tests/werkzeuge/ordnung/zuordnen.py, die Ausnahmen der
Stufenrichtung aus tests/werkzeuge/ordnung/stufenrichtung_erlaubt.tsv).
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import os

# Schichten (wie register.py und karte_pruefen.py sie führen und prüfen)
SCHICHTEN = [
    ("K", "Kern", "`core/` außer `cabi_*`: Bibliothek slc (`slc.h`, `slc_<ber>_*`), Kopfkerne `slk_<ber>_*.h`"),
    ("B", "Bindung", "`core/cabi_<ber>.cpp` (C-ABI für Julia), `r/src/b_<ber>.cpp`, `python/src/_ext_<ber>.cpp`, "
                     "`julia/src/b_<ber>.jl` und Julia-Funktionen mit `ccall`"),
    ("H", "Hülle", "`r/R/*.R`, `python/simlev/**/*.py`, übrige `julia/src/**/*.jl`"),
]
# Rolle je Stufe (Stufenwerte aus zuordnen.py)
ROLLE = {-1: "Wirtsrahmen", 0: "Grundlagen", 0.5: "Grundlagen: Modelle, Regelinterpreter", 1: "Daten", 2: "Engine",
         3: "Auswertung", 4: "Fachbereiche", 5: "Infrastruktur"}


def stufen(root):
    """Stufe -> Bereiche (in der Folge von zuordnen.FOLGE) und die Ausnahmen der Stufenrichtung."""
    ordnung = os.path.join(root, "tests", "werkzeuge", "ordnung")
    spec = importlib.util.spec_from_file_location("_zuordnen", os.path.join(ordnung, "zuordnen.py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    je = {}
    for b in m.FOLGE:
        je.setdefault(m.stufe(b), []).append(b)
    with open(os.path.join(ordnung, "stufenrichtung_erlaubt.tsv"), encoding="utf-8") as fh:
        z = [x.split("\t") for x in fh.read().split("\n") if x and not x.startswith("#")]
    return sorted(je.items()), [dict(zip(z[0], x)) for x in z[1:]]

PREFIX = {"R": "r/R/", "Python": "python/simlev/", "Julia": "julia/src/"}


def short(path, lang):
    if not path:
        return ""
    p = PREFIX[lang]
    return path[len(p):] if path.startswith(p) else path


def cell_name(e, lang):
    if e is None:
        return "–"
    return "`%s`" % e["name"]


def cell_file(e, lang):
    if e is None or not e.get("file"):
        return "–"
    return "`%s`" % short(e["file"], lang)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.dirname(os.path.dirname(here))
    ap = argparse.ArgumentParser()
    ap.add_argument("--api", default=os.path.join(here, "api.json"))
    ap.add_argument("--out", default=os.path.join(root, "STRUKTUR.md"))
    a = ap.parse_args()
    with open(a.api, encoding="utf-8") as fh:
        api = json.load(fh)

    funcs = [f for f in api["functions"] if f["kind"] == "function"]
    meths = [f for f in api["functions"] if f["kind"] == "method"]

    def sort_key(f):
        r = f.get("R") or {}
        return (0 if r else 1, short(r.get("file") or "", "R"), f["key"])

    c = api["counts"]
    L = []
    L.append("# Struktur: Zuordnung R / Python / Julia\n")
    L.append("Diese Datei ist erzeugt; nicht von Hand ändern.\n")
    L.append("- **Erzeugt** mit `tests/schnittstelle/run.py` (Auszüge `api_r.R`, `api_py.py`, `api_jl.jl`, "
             "Vergleich `compare_api.py`, diese Datei `make_struktur.py`) aus `tests/schnittstelle/api.json`.")
    L.append("- **Stand:** %s." % api["generated"])
    L.append("- **Umfang:** R %d Exporte und %d S3-Methoden, Python %d Funktionen und %d Methoden, "
             "Julia %d Funktionen und %d Methoden." % (c["R"]["functions"], c["R"]["methods"],
                                                      c["Python"]["functions"], c["Python"]["methods"],
                                                      c["Julia"]["functions"], c["Julia"]["methods"]))
    L.append("- **Zuordnung:** R `a.b` → `a_b`; S3-Methode `<generic>.<Klasse>` → Python `<Klasse>.<generic>` "
             "(print über `.print` bzw. `.format`), Julia registrierte Methode (`show`, `r_summary`, `r_plot`). "
             "Regeln: `python/DEVELOPING.md`, `julia/DEVELOPING.md`.")
    L.append("- **Abweichungen** der Argumente und Standardwerte meldet `compare_api.py`; bekannte stehen in "
             "`tests/schnittstelle/known_differences.tsv`.")
    L.append("- Dateien relativ zu `r/R/`, `python/simlev/` bzw. `julia/src/`.\n")

    L.append("## Ordnung: Bereiche, Schichten, Stufen\n")
    L.append("Jede Datei hat einen Bereich (dreistelliges Kürzel im Dateinamen, Bau-Tabelle `core/dateien.tsv`, je Einheit "
             "`register/einheiten.tsv`) und eine Schicht. Geprüft mit `tests/werkzeuge/ordnung/karte_pruefen.py`: "
             "je Datei ein Paar Bereich/Schicht, Schichtregel, Frost; mit `--stufen` die Stufenrichtung.\n")
    L.append("| Schicht | Name | Dateien |")
    L.append("|---|---|---|")
    for s in SCHICHTEN:
        L.append("| %s |" % " | ".join(s))
    L.append("")
    L.append("**Schichtregel:** Hülle → Bindung → Kern, nie zurück (der Kern ruft keine Bindung und keine Hülle, die "
             "Bindung keine Hülle); ausgenommen sind Ziele im Wirtsrahmen IHO (Host-Makros und -Typen, die die Bindung "
             "für die Kopfkerne festlegt).\n")
    je, erlaubt = stufen(root)
    L.append("| Stufe | Rolle | Bereiche |")
    L.append("|---|---|---|")
    for st, bs in je:
        L.append("| %s | %s | %s |" % (("%g" % st).replace(".", ","), ROLLE.get(st, "–"), ", ".join(bs)))
    L.append("")
    L.append("**Stufenrichtung:** Ein Bereich benutzt nur Bereiche derselben oder einer inneren (kleineren) Stufe: Aufrufe "
             "und Einbindungen im Kern, Einbindungen und Aufrufe der Bindungen, Importe, `include`/`using` und Aufrufe "
             "über Modulgrenzen in den Hüllen. Bereiche derselben Stufe dürfen einander benutzen. Ausgenommen (Tabelle "
             "`tests/werkzeuge/ordnung/stufenrichtung_erlaubt.tsv`):\n")
    for r in erlaubt:
        L.append("- %s → %s%s: %s" % ("jeder Bereich" if r["quelle_bereich"] == "*" else r["quelle_bereich"],
                                       r["ziel_bereich"], "" if r["muster"] == "*" else " (`%s`)" % r["muster"], r["grund"]))
    L.append("")

    def table(rows, title):
        L.append("## %s (%d)\n" % (title, len(rows)))
        L.append("| Name R | Datei R | Name Python | Datei Python | Name Julia | Datei Julia |")
        L.append("|---|---|---|---|---|---|")
        for f in sorted(rows, key=sort_key):
            L.append("| %s | %s | %s | %s | %s | %s |" % (
                cell_name(f.get("R"), "R"), cell_file(f.get("R"), "R"),
                cell_name(f.get("Python"), "Python"), cell_file(f.get("Python"), "Python"),
                cell_name(f.get("Julia"), "Julia"), cell_file(f.get("Julia"), "Julia")))
        L.append("")

    table([f for f in funcs if f.get("R")], "Öffentliche Funktionen (R-Exporte)")
    table(meths, "S3-Methoden")
    table([f for f in funcs if not f.get("R")], "Nur in den Ports")

    os.makedirs(os.path.dirname(a.out) or ".", exist_ok=True)
    with open(a.out, "w", encoding="utf-8") as fh:
        fh.write("\n".join(L))
    print("STRUKTUR.md: %d Funktionen, %d Methoden -> %s" % (len(funcs), len(meths), os.path.relpath(a.out)))


if __name__ == "__main__":
    main()
