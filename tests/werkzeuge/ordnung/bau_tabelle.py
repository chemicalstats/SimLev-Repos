#!/usr/bin/env python3
"""Bau-Tabelle core/dateien.tsv aufnehmen und prüfen (Anwendung und Erzeugung der Baudateien: core/sync.py).

    bau_tabelle.py aufnehmen --repo <repo> --aus <dateien.tsv> [--register <ordner>]
    bau_tabelle.py check     --repo <repo> [--tabelle <dateien.tsv>] [--register <ordner>] [--vergleich <ordner>]

aufnehmen  liest den Bestand (Dateien in core/, r/src, r/R, python/src, python/simlev, julia/src, julia/deps/core; Kopien
           als Zielspalten ihrer Kerndatei) und schreibt eine Zeile je Datei mit den Spalten von core/sync.py:
           schicht, bauart (Erzeuger, ihre Tabellen und Beschreibungen in core/: werkzeug; C-ABI-Hülle und
           julia/src/b_<ber>.jl: bindung),
           Zielspalten (Kopie vorhanden), platz (Regel in r/src/Makevars; Quelle der Python-Erweiterung aus der
           vorhandenen Tabelle, sonst aus WRAPPERS in python/setup.py; Collate aus r/DESCRIPTION, sonst alphabetisch
           in C-Ordnung; include-Stelle in Julia) und eingebunden_von; bereich mit --register aus einheiten.tsv (die
           Bereiche der Einheiten der Datei, mit Komma); zustand aus der vorhandenen Tabelle.
check      core/sync.py --check des Repos mit der angegebenen Tabelle (Vorgabe: core/dateien.tsv des Repos); mit
           --register zusätzlich bereich gleich der Aufnahme; mit --vergleich die erzeugten Baudateien dorthin.
           Ende 1 bei Befund.
Nur Standardbibliothek.
"""
import argparse, importlib.util, os, re, sys

sys.dont_write_bytecode = True
ERZEUGT = {"core/slc_constants.h", "core/indicator_ids.h", "r/R/meldungen.R", "python/simlev/_meldungen.py",
           "julia/src/meldungen.jl", "r/R/indicators_spec.R", "python/simlev/_indicators_spec.py", "julia/src/indicators_spec.jl"}


def sync_modul(repo):
    spec = importlib.util.spec_from_file_location("simlev_sync", os.path.join(repo, "core", "sync.py"))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    m.ROOT = os.path.abspath(repo); m.CORE = os.path.join(m.ROOT, "core")
    return m


def lese(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def bereiche(register):
    out = {}
    for z in lese(os.path.join(register, "einheiten.tsv")):
        if z.get("bereich"): out.setdefault(z["datei"], set()).add(z["bereich"])
    erg = {d: ",".join(sorted(b)) for d, b in out.items()}
    for d in list(erg):   # Kopfdatei ohne eigene Einheiten: Bereich der gleichnamigen .cpp (Deklarationen ihrer Funktionen)
        h = d[:-4] + ".h"
        if d.endswith(".cpp") and h not in erg and os.path.exists(os.path.join(os.path.dirname(os.path.abspath(register)), h)):
            erg[h] = erg[d]
    return erg


def aufnehmen(a):
    s = sync_modul(a.repo)
    quellen, kopien = s.bestand()
    alt = {z["datei"]: z for z in lese(os.path.join(a.repo, "core", "dateien.tsv"))} \
        if os.path.exists(os.path.join(a.repo, "core", "dateien.tsv")) else {}
    mv = open(os.path.join(a.repo, "r", "src", "Makevars"), encoding="utf-8").read()
    reihen = {m.group(1) + ".cpp": i + 1 for i, m in enumerate(s.REGEL.finditer(mv))}
    setup = open(os.path.join(a.repo, "python", "setup.py"), encoding="utf-8").read()
    w = re.search(r"WRAPPERS = \[(.*?)\]", setup, re.S)
    wrappers = re.findall(r'"(\w+\.cpp)"', w.group(1)) if w else []
    desc = open(os.path.join(a.repo, "r", "DESCRIPTION"), encoding="utf-8").read()
    c = re.search(r"^Collate:(.*?)(?=^\S|\Z)", desc, re.M | re.S)
    rfolge = re.findall(r"'([^']+)'", c.group(1)) if c else sorted(os.path.basename(q) for q in quellen if q.startswith("r/R/"))
    jplatz = {k: (i + 1, e) for i, (k, e) in enumerate(s.julia_folge())}
    ber = bereiche(a.register) if a.register else {}
    zeilen = []
    for d in sorted(quellen):
        b = os.path.basename(d); z = dict.fromkeys(s.KOPF, ""); z["datei"] = d
        if d.startswith("core/"):
            z["schicht"] = "K"
            z["bauart"] = "werkzeug" if b.endswith((".py", ".tsv", ".md")) else "erzeugt" if d in ERZEUGT else \
                "bindung" if b.startswith("cabi_") else \
                "kopf" if (b.endswith("_core_impl.h") or b.startswith(("indicator_", "slk_"))) else "bib"
            for sp, ziel in s.ZIELE:
                z[sp] = "1" if b in kopien[ziel] else ""
            if z["ziel_r"] and b in reihen: z["platz"] = str(reihen[b])
        elif d.startswith(("r/src/", "python/src/", "julia/deps/core/")):
            z["schicht"] = "B"; z["bauart"] = "bindung"
            if d.startswith("r/src/") and b in reihen: z["platz"] = str(reihen[b])
            if d.startswith("python/src/") and b.endswith(".cpp"):
                z["platz"] = alt.get(d, {}).get("platz") or (str(wrappers.index(b) + 1) if b in wrappers else "")
        else:
            z["schicht"] = "H"; z["bauart"] = "erzeugt" if d in ERZEUGT else "huelle"
            if re.match(r"julia/src/b_[a-z]{3}\.jl$", d): z["schicht"] = "B"; z["bauart"] = "bindung"   # Julia-Bindung je Bereich
            if d in jplatz: z["platz"] = str(jplatz[d][0]); z["eingebunden_von"] = jplatz[d][1]
            if d.startswith("r/R/") and b in rfolge: z["platz"] = str(rfolge.index(b) + 1)
        if d in ERZEUGT: z["rolle"] = "erzeugt"
        z["bereich"] = ber.get(d, "") if a.register else alt.get(d, {}).get("bereich", "")
        z["zustand"] = alt.get(d, {}).get("zustand", "")
        zeilen.append(z)
    with open(a.aus, "w", encoding="utf-8") as fh:
        fh.write("\t".join(s.KOPF) + "\n")
        for z in zeilen: fh.write("\t".join(z[k] for k in s.KOPF) + "\n")
    print(f"{len(zeilen)} Dateien, {len(reihen)} Makevars-Regeln, {len(jplatz)} Julia-include-Stellen, "
          f"{sum(1 for z in zeilen if z['bereich'])} mit Bereich")
    return 0


def check(a):
    repo = os.path.abspath(a.repo); tabelle = os.path.abspath(a.tabelle) if a.tabelle else None
    s = sync_modul(repo)
    if tabelle and tabelle != os.path.join(repo, "core", "dateien.tsv"):
        s.TABELLE = os.path.relpath(tabelle, repo)
    tab = s.tabelle(); quellen, kopien = s.bestand(); bef = s.pruefe_tabelle(tab, quellen, kopien)
    for rel, text in s.erzeugt(tab).items():
        if s.lies(rel) != text: bef.append(f"{rel} ist nicht aus der Tabelle erzeugt")
        if a.vergleich:
            os.makedirs(a.vergleich, exist_ok=True)
            open(os.path.join(a.vergleich, os.path.basename(rel)), "w", encoding="utf-8").write(text)
    if a.register:
        ber = bereiche(a.register)
        for z in tab:
            if z["bereich"] != ber.get(z["datei"], ""): bef.append(f"{z['datei']}: bereich {z['bereich']!r} statt {ber.get(z['datei'], '')!r}")
    for b in bef: print(b)
    folge = sum(1 for z in tab if z["eingebunden_von"])
    print(f"{len(tab)} Tabellenzeilen, {folge} Julia-Stellen, {len(bef)} Befunde")
    return 1 if bef else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sp = ap.add_subparsers(dest="cmd", required=True)
    x = sp.add_parser("aufnehmen"); x.add_argument("--repo", required=True); x.add_argument("--aus", required=True)
    x.add_argument("--register")
    c = sp.add_parser("check"); c.add_argument("--repo", required=True); c.add_argument("--tabelle")
    c.add_argument("--register"); c.add_argument("--vergleich")
    a = ap.parse_args()
    return aufnehmen(a) if a.cmd == "aufnehmen" else check(a)


if __name__ == "__main__":
    sys.exit(main())
