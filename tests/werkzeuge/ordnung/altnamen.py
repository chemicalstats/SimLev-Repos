#!/usr/bin/env python3
"""Keine alten Dateinamen: Nennungen von Pfaden aus register/umbenennung.tsv (Spalte alt), die es nicht mehr gibt.

Gesucht wird der Dateiname als ganzes Wort in allen verfolgten Textdateien (ohne .gz). Ausgenommen sind die
NEWS-Dateien (Verlauf), register/umbenennung.tsv selbst und die Kopien des Kerns (julia/deps/core, python/src/core
und die Kerndateien in r/src laut core/dateien.tsv; sie gleichen core/ und prüft sync.py). Gibt es den Dateinamen heute noch an anderer Stelle, zählt nur eine Nennung
mit dem Verzeichnis des alten Pfads davor (etwa R/bootstrap.R). Aussagen über frühere Stände (als frühere
Datei gekennzeichnet) und gleichnamige Quelldateien von R dürfen die Namen behalten; sie stehen einzeln mit Auszug in
tests/werkzeuge/ordnung/altnamen_verlauf.tsv. Steht ein Pfad davor, muss er zum alten Pfad passen
(bei Kerndateien auch die Kopien src/, deps/core/, src/core/); fremde Pfade wie stats/R/optimize.R (Quellen von R)
zählen nicht. Jede Zeile der Ausnahmeliste deckt genau eine Nennung (gleiche Datei, gleicher Auszug); eine
zweite gleiche Nennung braucht eine zweite Zeile.

Weitere Formen: Stämme früherer privater Python-Module (python/simlev/_<stamm>.py), wenn kein heutiges Modul so heißt,
in Modulform (_<stamm>.Name, ``from ._<stamm>``, ``from simlev._<stamm>``, ``import simlev._<stamm>``; nicht in
Quellen von R, Julia und C++);
öffentliche Stämme bleiben ungeprüft (gleichnamige Funktionen wie simlev.bootstrap); Dateimuster mit * (etwa in register/natur.tsv), die nur frühere
Pfade treffen und keinen heutigen.

    python3 -I -B tests/werkzeuge/ordnung/altnamen.py [<repo>]          Liste: Datei, Zeile, Nennung, Basis
    python3 -I -B tests/werkzeuge/ordnung/altnamen.py --check [<repo>]  nur Zahl; Ende 1 bei Funden

Nur Standardbibliothek.
"""
import collections, csv, fnmatch, os, re, subprocess, sys

AUSGENOMMEN = ("register/umbenennung.tsv", "tests/werkzeuge/ordnung/altnamen_verlauf.tsv",
               "tests/werkzeuge/ordnung/altnamen.py")
VERLAUF = "tests/werkzeuge/ordnung/altnamen_verlauf.tsv"
KOPIEN = ("julia/deps/core/", "python/src/core/")


def dateien(repo):
    try:
        out = subprocess.run(["git", "-C", repo, "ls-files", "-z"], capture_output=True, text=True, check=True).stdout
        return sorted(d for d in out.split("\0") if d)
    except (OSError, subprocess.CalledProcessError):
        liste = []
        for wurzel, verz, namen in os.walk(repo):
            verz[:] = [v for v in verz if v != ".git"]
            liste += [os.path.relpath(os.path.join(wurzel, n), repo) for n in namen]
        return sorted(liste)


def alte_pfade(repo):
    with open(os.path.join(repo, "register/umbenennung.tsv"), encoding="utf-8") as f:
        return {r["alt"] for r in csv.DictReader(f, delimiter="\t") if not os.path.exists(os.path.join(repo, r["alt"]))}


def muster(repo, alle):
    alt = set()
    with open(os.path.join(repo, "register/umbenennung.tsv"), encoding="utf-8") as f:
        for r in csv.DictReader(f, delimiter="\t"):
            if not os.path.exists(os.path.join(repo, r["alt"])):
                alt.add(r["alt"])
    heute = {os.path.basename(d) for d in alle}
    liste = []
    for a in sorted(alt):
        b = os.path.basename(a)
        if b in heute:  # Name lebt woanders weiter: nur mit altem Verzeichnis davor
            v = os.path.basename(os.path.dirname(a))
            ausdruck = r"(?<![\w.*-])" + re.escape(v + "/" + b) + r"(?![\w])"
        else:
            ausdruck = r"(?<![\w.*-])" + re.escape(b) + r"(?![\w])"
        liste.append((b, re.compile(ausdruck), a))
    # Stämme früherer privater Python-Module (Modulform)
    stamm_heute = {os.path.splitext(os.path.basename(d))[0] for d in alle if d.endswith(".py")}
    for a in sorted(alt):
        if a.startswith("python/simlev/") and a.endswith(".py"):
            s = os.path.splitext(os.path.basename(a))[0]
            if s not in stamm_heute and s != "__init__":
                if s.startswith("_"):   # private Modulnamen in Modulform
                    liste.append((s, re.compile(r"(?<![\w/*-])" + re.escape(s) + r"(?=\.[A-Za-z_])|"
                                                r"(?:(?<=\bfrom \.)|(?<=\bfrom simlev\.)|(?<=\bimport simlev\.))" + re.escape(s)
                                                + r"(?![\w*])"), a))
    return liste


MUSTER_STERN = re.compile(r"[A-Za-z0-9_./-]*\*[A-Za-z0-9_.*/-]*")


def sterne(text, alt, alle):
    """Dateimuster mit *, die mindestens einen früheren Pfad und keinen heutigen treffen."""
    out = []
    for m in MUSTER_STERN.finditer(text):
        g = m.group(0)
        if "/" not in g or not any(c.isalpha() for c in g): continue
        if any(fnmatch.fnmatch(a, g) for a in alt) and not any(fnmatch.fnmatch(d, g) for d in alle): out.append(g)
    return out


PFAD_ZEICHEN = re.compile(r"[\w./-]")
KOPIE_PRAEFIXE = ("src/", "r/src/", "deps/core/", "julia/deps/core/", "src/core/", "python/src/core/", "core/")


def passt(praefix, b, alt):
    """Pfad vor dem Namen passt zum alten Pfad (oder es steht keiner davor)."""
    if not praefix: return True
    if alt.endswith(praefix + b) or ("/" + alt).endswith("/" + praefix + b): return True
    return alt.startswith("core/") and praefix in KOPIE_PRAEFIXE


def kopien_r(repo):
    with open(os.path.join(repo, "core/dateien.tsv"), encoding="utf-8") as f:
        return {"r/src/" + os.path.basename(r["datei"]) for r in csv.DictReader(f, delimiter="\t")
                if r["datei"].startswith("core/") and r["ziel_r"] == "1"}


def verlauf(repo):
    v = {}
    with open(os.path.join(repo, VERLAUF), encoding="utf-8") as f:
        zeilen = [z for z in f if not z.startswith("#")]
    for r in csv.DictReader(zeilen, delimiter="\t"):
        v.setdefault((r["datei"], r["basis"]), []).append(r["auszug"])
    return v


def finden(repo):
    alle = dateien(repo)
    ver = verlauf(repo)
    genutzt_zahl = collections.defaultdict(collections.Counter)   # (datei, basis) -> verbrauchte Auszüge
    kopien = kopien_r(repo)
    pruef = muster(repo, alle)
    alt_pfade = alte_pfade(repo)
    vorfilter = re.compile("|".join(re.escape(b) for b, _, _ in pruef)) if pruef else None
    funde = []
    for d in alle:
        if d.endswith(".gz") or d in AUSGENOMMEN or d in kopien or d.startswith(KOPIEN): continue
        if os.path.basename(d).startswith("NEWS"): continue
        try: text = open(os.path.join(repo, d), encoding="utf-8").read()
        except (UnicodeDecodeError, FileNotFoundError, IsADirectoryError): continue
        if "*" in text:
            for i, z in enumerate(text.split("\n"), 1):
                for g in sterne(z, alt_pfade, alle): funde.append((d, i, g, "Muster"))
        if vorfilter is None or not vorfilter.search(text): continue
        for i, z in enumerate(text.split("\n"), 1):
            if not vorfilter.search(z): continue
            gesehen = set()
            for b, m, alt in pruef:
                if alt.startswith("python/simlev/") and b == os.path.splitext(os.path.basename(alt))[0] \
                        and d.endswith((".jl", ".R", ".cpp", ".h", ".c")): continue   # Stamm: nur Python, Text, Tabellen
                for t in m.finditer(z):
                    j = t.start()
                    while j > 0 and PFAD_ZEICHEN.match(z[j - 1]): j -= 1
                    vor = z[j:t.start()]
                    g = vor + t.group(0)
                    k = g[:len(g) - len(b)].rfind("/")
                    # nur das Verzeichnis vor dem Namen zählt (Name ohne Pfad: leer)
                    praefix = g[:k + 1] if k >= 0 else ""
                    if passt(praefix, b, alt) and t.end() not in gesehen:
                        gesehen.add(t.end())
                        verfuegbar = collections.Counter(ver.get((d, b), [])); verfuegbar.subtract(genutzt_zahl[(d, b)])
                        frei = [a for a in sorted(verfuegbar) if verfuegbar[a] > 0
                                and z[max(0, t.end() - len(a)):t.end()] == a]
                        if frei:
                            genutzt_zahl[(d, b)][frei[0]] += 1
                            continue
                        funde.append((d, i, g, b))
    for (d, b), auszuege in sorted(ver.items()):
        rest = collections.Counter(auszuege); rest.subtract(genutzt_zahl[(d, b)])
        for a, k in sorted(rest.items()):
            for _ in range(max(k, 0)): funde.append((VERLAUF, 0, "nicht mehr gefunden: %s %s" % (d, a), b))
    return funde


def main():
    arg = [a for a in sys.argv[1:] if a != "--check"]
    repo = arg[0] if arg else "."
    funde = finden(repo)
    if "--check" not in sys.argv:
        print("datei\tzeile\tnennung\tbasis")
        for f in funde: print("%s\t%d\t%s\t%s" % f)
    print("altnamen: %d Nennungen" % len(funde), file=sys.stderr if "--check" not in sys.argv else sys.stdout)
    sys.exit(1 if funde else 0)


if __name__ == "__main__":
    main()
