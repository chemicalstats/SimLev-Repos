#!/usr/bin/env python3
"""core/sync.py – Bau-Tabelle ``core/dateien.tsv`` anwenden: Kopien der Kernquellen, erzeugte Baudateien, Prüfung.

Kanonisch sind die Dateien in ``core/`` (nur dort ändern). Die Pakete bauen nur aus ihrem Teilbaum und bekommen
daher Byte-für-Byte-Kopien. Welche Datei wohin geht, steht allein in ``core/dateien.tsv`` (eine Zeile je Quelldatei
in ``core/``, ``r/src``, ``r/R``, ``python/src``, ``python/simlev``, ``julia/src``, ``julia/deps/core``; Kopien haben
keine eigene Zeile, sondern die Spalten ``ziel_r``, ``ziel_py``, ``ziel_jl`` ihrer Kerndatei):

    datei, bereich, schicht (K|B|H), bauart (bib|kopf|bindung|huelle|erzeugt|werkzeug), rolle,
    ziel_r (r/src/), ziel_py (python/src/core/), ziel_jl (julia/deps/core/), eingebunden_von, platz, zustand

``platz`` ist die Reihenfolge: Regel in ``r/src/Makevars`` (Kern- und R-Bindungsdateien ``.cpp``), Quelle der
Python-Erweiterung (``python/src/*.cpp``), Eintrag in ``Collate`` (``r/R/*.R``) und include-Stelle der Julia-Hüllen
(mit ``eingebunden_von``). Die Tabelle geht selbst nach ``python/src/core/`` und ``julia/deps/core/``: ``setup.py``
und ``deps/build.jl`` lesen dort ihre Quellen, auch im sdist.

Aus der Tabelle erzeugt (``--write`` schreibt, ``--check`` vergleicht):

* ``r/src/Makevars`` und ``Makevars.win``: eine Regel je ``.cpp`` mit den Gleitkomma-Schaltern in ``SIMLEV_CXXFLAGS``,
  in der Reihenfolge ``platz``; jede Regel hängt von allen Kopfdateien ab, die die Quelle mittelbar einbindet, so dass
  die Änderung einer Kopfdatei jede einbindende Übersetzungseinheit neu übersetzt. Text vor der ersten und nach der
  letzten Regel bleibt, wie er ist;
* ``Collate`` in ``r/DESCRIPTION`` (Ladefolge der R-Dateien);
* ``python/MANIFEST.in`` (Quellen des sdist).

Nur geprüft (``--check``):

* jede Datei der genannten Ordner steht in der Tabelle und jede Zeile der Tabelle hat ihre Datei;
* jede Kopie ist gleich ihrer Kerndatei (SHA-256), im Ziel liegt keine Kopie ohne Zielspalte;
* die abgeflachte Julia-Ladefolge (include ab ``julia/src/SimLev.jl``) ist die der Tabelle;
* ``packages`` in ``python/pyproject.toml`` sind die Paketordner der Tabelle;
* ``r/.Rbuildignore`` schließt keine Datei der Tabelle aus;
* ``core/slc_constants.h`` (``gen_constants.py --check``), die Meldungstabellen (``gen_meldungen.py --check``) und die
  Spezifikation der Indikatorbibliothek (``gen_indikatoren.py --check``) sind aktuell; ``--write`` schreibt die
  beiden letzten vor dem Kopieren.

Aufruf::

    python3 core/sync.py --write   # erzeugen, kopieren (nur geänderte), Kopien ohne Zielspalte entfernen
    python3 core/sync.py --check   # prüfen; Ende 1 bei Abweichung

Nur Standardbibliothek.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
CORE = os.path.join(ROOT, "core")
TABELLE = "core/dateien.tsv"
KOPF = ("datei", "bereich", "schicht", "bauart", "rolle", "ziel_r", "ziel_py", "ziel_jl", "eingebunden_von", "platz",
        "zustand")
ZIELE = (("ziel_r", "r/src"), ("ziel_py", "python/src/core"), ("ziel_jl", "julia/deps/core"))
FLACH = ("r/R", "python/src")      # nur oberste Ebene; core/ und die Ziele der Kopien gesondert
TIEF = ("python/simlev", "julia/src")
BAUREST = (".o", ".so", ".dll", ".dylib", ".pyc", ".pyd")   # Bauergebnisse, keine Quellen
REGEL = re.compile(r"^(\w+)\.o: \1\.cpp(?:[^\n\\]|\\\n)*\n\t[^\n]*\n", re.M)
EINBINDUNG = re.compile(r'^\s*#\s*include\s+"([^"]+)"', re.M)
REZEPT = "\t$(CXX) $(ALL_CPPFLAGS) $(ALL_CXXFLAGS) $(SIMLEV_CXXFLAGS) -c {0}.cpp -o {0}.o\n"
MANIFEST_KOPF = "# erzeugt von core/sync.py --write aus core/dateien.tsv - nicht von Hand ändern\ninclude COPYRIGHTS.md\n"


def pfad(*teile: str) -> str:
    return os.path.join(ROOT, *teile)


def lies(rel: str) -> str:
    with open(pfad(rel), encoding="utf-8") as fh:
        return fh.read()


def schreib(rel: str, text: str) -> None:
    with open(pfad(rel), "w", encoding="utf-8", newline="") as fh:
        fh.write(text)


def tabelle() -> list[dict]:
    zeilen = lies(TABELLE).split("\n")
    if zeilen[0].split("\t") != list(KOPF):
        raise SystemExit("core_sync: %s: Kopfzeile ist nicht %s" % (TABELLE, "\t".join(KOPF)))
    tab = []
    for nr, z in enumerate(zeilen[1:], 2):
        if not z:
            continue
        sp = z.split("\t")
        if len(sp) != len(KOPF):
            raise SystemExit("core_sync: %s:%d: Zeile %s hat %d statt %d Spalten"
                             % (TABELLE, nr, sp[0], len(sp), len(KOPF)))
        tab.append(dict(zip(KOPF, sp)))
    return tab


def sha(p: str) -> str:
    with open(p, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()


def kern_namen() -> set[str]:
    return {f for f in os.listdir(CORE) if os.path.isfile(os.path.join(CORE, f))}


def bestand() -> tuple[set[str], dict[str, set[str]]]:
    """Quelldateien der Ordner (ohne Kopien) und je Ziel die vorhandenen Kopien (Name wie eine Datei in core/)."""
    kern = kern_namen()
    quellen = {"core/" + f for f in kern}
    kopien = {}
    for _, ziel in ZIELE:
        d = pfad(ziel)
        kopien[ziel] = set()
        for f in sorted(os.listdir(d)) if os.path.isdir(d) else []:
            if not os.path.isfile(os.path.join(d, f)) or f.endswith(BAUREST):
                continue
            if f in kern:
                kopien[ziel].add(f)
            else:
                quellen.add(ziel + "/" + f)
    for ordner in FLACH:
        d = pfad(ordner)
        for f in os.listdir(d):
            if os.path.isfile(os.path.join(d, f)) and not f.endswith(BAUREST):
                quellen.add(ordner + "/" + f)
    for ordner in TIEF:
        for wurzel, dirs, files in os.walk(pfad(ordner)):
            dirs[:] = sorted(x for x in dirs if x != "__pycache__")
            for f in files:
                if not f.endswith(BAUREST):
                    quellen.add(os.path.relpath(os.path.join(wurzel, f), ROOT).replace(os.sep, "/"))
    return quellen, kopien


def ziel_soll(tab: list[dict]) -> dict[str, set[str]]:
    return {ziel: {os.path.basename(z["datei"]) for z in tab if z["datei"].startswith("core/") and z[s] == "1"}
            for s, ziel in ZIELE}


def kopfdateien(rel: str, quelle_von) -> list[str]:
    """Alle Kopfdateien (Namen in r/src), die rel mittelbar einbindet."""
    gesehen, offen = set(), [rel]
    while offen:
        text = quelle_von(offen.pop())
        if text is None:
            continue
        for h in EINBINDUNG.findall(text):
            if h not in gesehen and quelle_von(h) is not None:
                gesehen.add(h)
                offen.append(h)
    return sorted(gesehen)


def makevars(tab: list[dict], name: str) -> str:
    alt = lies("r/src/" + name)
    ms = list(REGEL.finditer(alt))
    if not ms:
        raise SystemExit("core_sync: r/src/%s: keine Regel gefunden" % name)
    kopf, fuss = alt[:ms[0].start()], alt[ms[-1].end():]
    kern_r = {os.path.basename(z["datei"]) for z in tab if z["datei"].startswith("core/") and z["ziel_r"] == "1"}

    def quelle_von(b):
        if b in kern_r:
            return lies("core/" + b)
        return lies("r/src/" + b) if os.path.isfile(pfad("r", "src", b)) else None

    reg = sorted((int(z["platz"]), os.path.basename(z["datei"])) for z in tab if z["datei"].endswith(".cpp")
                 and (z["datei"].startswith("r/src/") or (z["datei"].startswith("core/") and z["ziel_r"] == "1")))
    text = kopf
    for _, b in reg:
        s = b[:-4]
        zeile, teile = "%s.o: %s.cpp" % (s, s), kopfdateien(b, quelle_von)
        for h in teile:
            if len(zeile) + 1 + len(h) > 116:
                text += zeile + " \\\n"
                zeile = "  " + h
            else:
                zeile += " " + h
        text += zeile + "\n" + REZEPT.format(s)
    return text + fuss


def collate(tab: list[dict]) -> str:
    rs = sorted((int(z["platz"]), os.path.basename(z["datei"])) for z in tab if z["datei"].startswith("r/R/"))
    return "Collate:\n" + "".join("    '%s'\n" % b for _, b in rs)


def description(tab: list[dict]) -> str:
    alt = lies("r/DESCRIPTION")
    alt = re.sub(r"^Collate:.*?(?=^\S|\Z)", "", alt, flags=re.M | re.S)
    return alt + ("" if alt.endswith("\n") else "\n") + collate(tab)


def manifest(tab: list[dict]) -> str:
    teile = sorted("src/" + z["datei"][len("python/src/"):] for z in tab if z["datei"].startswith("python/src/"))
    teile += sorted("src/core/" + os.path.basename(z["datei"]) for z in tab
                    if z["datei"].startswith("core/") and z["ziel_py"] == "1")
    return MANIFEST_KOPF + "".join("include %s\n" % t for t in teile)


def julia_folge() -> list[tuple[str, str]]:
    folge = []

    def lauf(datei, aktiv):
        if datei in aktiv:
            raise SystemExit("core_sync: Zyklus in Julia-include bei %s" % datei)
        aktiv.add(datei)
        for m in re.finditer(r'^\s*include\("([^"]+)"\)', lies(datei), re.M):
            kind = os.path.normpath(os.path.join(os.path.dirname(datei), m.group(1))).replace(os.sep, "/")
            folge.append((kind, datei))
            lauf(kind, aktiv)
        aktiv.remove(datei)

    lauf("julia/src/SimLev.jl", set())
    return folge


def platz_gruppe(z: dict) -> str | None:
    """Ordnungsgruppe der Spalte platz: Makevars-Regel, Python-Quelle, Collate oder Julia-Ladefolge; None ohne Ordnung."""
    d = z["datei"]
    if d.endswith(".cpp") and (d.startswith("r/src/") or (d.startswith("core/") and z["ziel_r"] == "1")):
        return "r/src/Makevars"
    if d.startswith("python/src/") and d.endswith(".cpp"):
        return "python/src"
    if d.startswith("r/R/"):
        return "Collate"
    if z["eingebunden_von"]:
        return "Julia-Ladefolge"
    return None


def pruefe_platz(tab: list[dict]) -> list[str]:
    """platz: in jeder Ordnungsgruppe eine ganze Zahl und eindeutig."""
    bef, gesehen = [], {}
    for z in tab:
        g = platz_gruppe(z)
        if g is None:
            continue
        if not re.fullmatch(r"[0-9]+", z["platz"]):
            bef.append("%s: platz %r ist keine ganze Zahl (%s)" % (z["datei"], z["platz"], g))
            continue
        k = (g, int(z["platz"]))
        if k in gesehen:
            bef.append("%s: platz %s doppelt in %s (auch %s)" % (z["datei"], z["platz"], g, gesehen[k]))
        else:
            gesehen[k] = z["datei"]
    return bef


def pruefe_tabelle(tab: list[dict], quellen: set[str], kopien: dict[str, set[str]]) -> list[str]:
    bef = []
    in_tab = [z["datei"] for z in tab]
    for d in sorted({x for x in in_tab if in_tab.count(x) > 1}):
        bef.append("%s steht mehrfach in der Tabelle" % d)
    for d in sorted(quellen - set(in_tab)):
        bef.append("%s steht nicht in %s" % (d, TABELLE))
    for d in sorted(set(in_tab) - quellen):
        bef.append("%s steht in %s, fehlt aber" % (d, TABELLE))
    soll = ziel_soll(tab)
    for _, ziel in ZIELE:
        for f in sorted(soll[ziel]):
            dst = pfad(ziel, f)
            if not os.path.isfile(dst):
                bef.append("%s/%s fehlt" % (ziel, f))
            elif sha(dst) != sha(pfad("core", f)):
                bef.append("%s/%s weicht ab" % (ziel, f))
        for f in sorted(kopien[ziel] - soll[ziel]):
            bef.append("%s/%s ist eine Kopie ohne Zielspalte in %s" % (ziel, f, TABELLE))
    folge = sorted((int(z["platz"]), z["datei"], z["eingebunden_von"]) for z in tab if z["eingebunden_von"])
    if [(d, e) for _, d, e in folge] != julia_folge():
        bef.append("Julia-Ladefolge weicht von %s ab" % TABELLE)
    pk = re.search(r"^packages\s*=\s*\[([^\]]*)\]", lies("python/pyproject.toml"), re.M)
    paket = {os.path.dirname(z["datei"]).replace("/", ".")[len("python."):] for z in tab
             if z["datei"].startswith("python/simlev/")}
    if not pk or set(re.findall(r'"([^"]+)"', pk.group(1))) != paket:
        bef.append("python/pyproject.toml: packages ungleich den Paketordnern %s" % ", ".join(sorted(paket)))
    muster = [re.compile(z, re.I) for z in lies("r/.Rbuildignore").split("\n") if z.strip()]
    for z in tab:
        if z["datei"].startswith("r/") and any(m.search(z["datei"][2:]) for m in muster):
            bef.append("r/.Rbuildignore schließt %s aus" % z["datei"])
    for f in sorted(soll["r/src"]):
        if any(m.search("src/" + f) for m in muster):
            bef.append("r/.Rbuildignore schließt r/src/%s aus" % f)
    return bef


def erzeugt(tab: list[dict]) -> dict[str, str]:
    return {"r/src/Makevars": makevars(tab, "Makevars"), "r/src/Makevars.win": makevars(tab, "Makevars.win"),
            "r/DESCRIPTION": description(tab), "python/MANIFEST.in": manifest(tab)}


def erzeuger(name: str, check: bool) -> tuple[int, str]:
    r = subprocess.run([sys.executable, os.path.join(CORE, name)] + (["--check"] if check else []),
                       capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--write", action="store_true")
    g.add_argument("--check", action="store_true")
    a = ap.parse_args(argv)
    bad = 0
    if a.check:
        rc, _ = erzeuger("gen_constants.py", True)
        if rc != 0:
            print("core_sync: core/slc_constants.h ist nicht aktuell (gen_constants.py --check)")
            bad += 1
    for name, was in (("gen_meldungen.py", "Meldungstabellen nicht aktuell (core/gen_meldungen.py; aus core/meldungen.tsv)"),
                      ("gen_indikatoren.py", "Spezifikation der Indikatoren nicht aktuell (core/gen_indikatoren.py; "
                                             "aus core/indikatoren.tsv)")):
        rc, aus = erzeuger(name, a.check)
        if a.write and aus and rc == 0:
            print(aus, end="")
        if rc != 0:
            print("core_sync: " + was)
            print(aus, end="")
            bad += 1
    if a.write and bad:
        return 1
    tab = tabelle()
    fehler_platz = pruefe_platz(tab)
    for b in fehler_platz:
        print("core_sync: " + b)
    if fehler_platz:
        return 1
    if a.write:
        soll = ziel_soll(tab)
        for _, ziel in ZIELE:
            os.makedirs(pfad(ziel), exist_ok=True)
            for f in sorted(soll[ziel]):
                src, dst = pfad("core", f), pfad(ziel, f)
                if not (os.path.isfile(dst) and sha(src) == sha(dst)):
                    shutil.copyfile(src, dst)
                    print("core_sync: %s/%s kopiert" % (ziel, f))
        _, kopien = bestand()
        for _, ziel in ZIELE:
            for f in sorted(kopien[ziel] - soll[ziel]):
                os.remove(pfad(ziel, f))
                print("core_sync: %s/%s entfernt (keine Zielspalte in %s)" % (ziel, f, TABELLE))
        for rel, text in erzeugt(tab).items():
            if not os.path.isfile(pfad(rel)) or lies(rel) != text:
                schreib(rel, text)
                print("core_sync: %s erzeugt" % rel)
    quellen, kopien = bestand()
    for b in pruefe_tabelle(tab, quellen, kopien):
        print("core_sync: " + b)
        bad += 1
    if a.check:
        for rel, text in erzeugt(tab).items():
            if not os.path.isfile(pfad(rel)) or lies(rel) != text:
                print("core_sync: %s ist nicht aus %s erzeugt (core/sync.py --write)" % (rel, TABELLE))
                bad += 1
        n = sum(len(v) for v in ziel_soll(tab).values())
        print("core_sync: %d Tabellenzeilen, %d Kopien geprüft, %s"
              % (len(tab), n, "alle gleich" if bad == 0 else "%d Abweichungen" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
