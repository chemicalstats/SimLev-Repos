#!/usr/bin/env python3
"""Patch-Archiv gegen den zuletzt gelieferten Stand.

Aufruf: python3 -I -B patch_archiv.py <repo> <commit> <letzter_stand.sha256 | basis.zip> <name> <commit.md> <ausgabeordner>
Ergebnis in <ausgabeordner>: <name>.zip mit
  SimLev/<geänderte und neue Dateien>   (Stand von <commit>)
  LOESCHLISTE.txt                       (zu löschende Pfade relativ zu SimLev/, eine je Zeile; leer = keine)
  COMMIT.md                             (Commit-Text)
  MANIFEST.sha256                       (sha256 und Pfad aller Dateien des Zielstands)
  BASIS.sha256                          (dasselbe für den vorausgesetzten Stand)
  pruefe_stand.py                       (prüft einen Ordner gegen BASIS.sha256 oder MANIFEST.sha256)
und <name>.sha256 (Zielstand) für das nächste Archiv. Liest nur aus git (git show), nie aus dem Arbeitsordner.
"""
import hashlib, io, os, subprocess, sys, zipfile

repo, commit, letzt, name, cmd, aus = sys.argv[1:7]
os.makedirs(aus, exist_ok=True)

def git(*a, binary=False):
    return subprocess.run(["git", "-C", repo, *a], check=True, capture_output=True, text=not binary).stdout

def sha(b): return hashlib.sha256(b).hexdigest()

def lese_manifest(t):
    m = {}
    for z in t.splitlines():
        if z.strip():
            h, p = z.split("  ", 1); m[p] = h
    return m

if letzt.endswith(".zip"):
    basis = {}
    with zipfile.ZipFile(letzt) as z:
        for i in z.infolist():
            if i.is_dir(): continue
            p = i.filename.split("/", 1)[1]
            basis[p] = sha(z.read(i))
else:
    basis = lese_manifest(open(letzt, encoding="utf-8").read())

ziel, inhalt, modus = {}, {}, {}
for z in git("ls-tree", "-r", "-z", commit).split("\0"):
    if not z: continue
    meta, p = z.split("\t", 1); mode = meta.split()[0]
    b = git("show", f"{commit}:{p}", binary=True)
    ziel[p] = sha(b); inhalt[p] = b; modus[p] = mode

neu = sorted(p for p in ziel if p not in basis)
geaendert = sorted(p for p in ziel if p in basis and basis[p] != ziel[p])
weg = sorted(p for p in basis if p not in ziel)
man = lambda m: "".join(f"{m[p]}  {p}\n" for p in sorted(m))

pruefe = '''#!/usr/bin/env python3
"""Prüft einen SimLev-Ordner gegen ein Manifest. Aufruf: python3 -I -B pruefe_stand.py <ordner> <MANIFEST.sha256|BASIS.sha256>
Meldet fehlende, zusätzliche und abweichende Dateien (ohne .git und ohne Bauprodukte nach .gitignore-Mustern unten)."""
import fnmatch, hashlib, os, sys
o, m = sys.argv[1:3]
soll = {}
for z in open(m, encoding="utf-8"):
    if z.strip(): h, p = z.rstrip("\\n").split("  ", 1); soll[p] = h
AUS = ["*.o", "*.so", "*.dll", "*.pyd", "__pycache__/*", "*/__pycache__/*", "*.Rcheck/*", "SimLev_*.tar.gz", ".Rhistory", ".RData",
       "julia/deps/usr/*", "julia/deps/deps.jl", "julia/deps/build.log", "python/build/*", "python/*.egg-info/*", ".git/*"]
ist = {}
for dp, dn, fs in os.walk(o):
    dn[:] = [d for d in dn if d != ".git"]
    for f in fs:
        p = os.path.relpath(os.path.join(dp, f), o).replace(os.sep, "/")
        if any(fnmatch.fnmatch(p, a) for a in AUS) and p not in soll: continue
        ist[p] = hashlib.sha256(open(os.path.join(dp, f), "rb").read()).hexdigest()
fehlt = sorted(set(soll) - set(ist)); extra = sorted(set(ist) - set(soll)); anders = sorted(p for p in soll if p in ist and ist[p] != soll[p])
for t, l in (("fehlt", fehlt), ("zusätzlich", extra), ("abweichend", anders)):
    for p in l: print(t + "\\t" + p)
print(f"{len(soll)} Dateien im Manifest: {len(fehlt)} fehlen, {len(extra)} zusätzlich, {len(anders)} abweichend")
sys.exit(1 if fehlt or extra or anders else 0)
'''

zp = os.path.join(aus, name + ".zip")
with zipfile.ZipFile(zp, "w", zipfile.ZIP_DEFLATED) as z:
    for p in neu + geaendert:
        zi = zipfile.ZipInfo("SimLev/" + p, date_time=(2026, 11, 29, 0, 0, 0))
        zi.external_attr = (0o100755 if modus[p] == "100755" else 0o100644) << 16
        zi.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(zi, inhalt[p])
    z.writestr("LOESCHLISTE.txt", "".join(p + "\n" for p in weg))
    z.writestr("COMMIT.md", open(cmd, encoding="utf-8").read())
    z.writestr("MANIFEST.sha256", man(ziel))
    z.writestr("BASIS.sha256", man(basis))
    z.writestr("pruefe_stand.py", pruefe)
open(os.path.join(aus, name + ".sha256"), "w", encoding="utf-8").write(man(ziel))
print(f"{zp}: {len(neu)} neu, {len(geaendert)} geändert, {len(weg)} gelöscht; Zielstand {len(ziel)} Dateien")
