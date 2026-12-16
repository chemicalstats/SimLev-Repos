#!/usr/bin/env python3
"""Ausführung je Einheit (Rumpf) und Sprache aus den Zählläufen.
Aufruf: lauf_einheiten.py <register-ordner> <kern_funktionen.tsv> <r_huelle.tsv> <py_huelle.json> <julia_src_ordner> <aus.tsv>
Kern/Bindung: gcov-Funktion, deren Anfangszeile im Bereich der Einheit liegt (Maximum je Einheit und Sprache).
R-Hülle: Aufrufzahl je Funktionsname (Summe über Prozesse; gleiche Namen in zwei Dateien werden gemeldet, sie teilen
sich die Zahl). Python: ausgeführte Zeilen ab der ersten Anweisung des Rumpfs (ohne Kopf und Signatur-Folgezeilen).
Julia: .cov-Dateien (--code-coverage=user), Zeilen im Rumpf ohne die Kopfzeile; trägt keine Folgezeile Code (in keiner
.cov-Datei eine Zahl, etwa bei einer Kurzdefinition f(x) = … über mehrere Zeilen, die Julia ganz der Kopfzeile
zuordnet), zählt die Kopfzeile. -1 = in der Sprache nicht vorhanden."""
import ast, collections, glob, json, os, re, sys

reg, kf, rh, pyj, jls, aus = sys.argv[1:7]
def lese(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]
E = [z for z in lese(os.path.join(reg, "einheiten.tsv")) if z["art"] == "rumpf"]
je = collections.defaultdict(list)
for z in E: je[z["datei"]].append(z)
erg = {id(z): {"R": -1, "Python": -1, "Julia": -1} for z in E}
# Kern und Bindungen: gcov
for f in lese(kf):
    s = int(f["anfang"])
    for z in je.get(f["datei"], []):
        if int(z["anfang"]) <= s <= int(z["ende"]):
            for sp in ("R", "Python", "Julia"):
                v = int(f[sp]); erg[id(z)][sp] = max(erg[id(z)][sp], v)
# R-Hülle
rz = collections.Counter()
for l in open(rh, encoding="utf-8"):
    if l.strip(): n, c = l.rstrip("\n").split("\t"); rz[n] += int(c)
for z in E:
    if z["datei"].startswith("r/R/"): erg[id(z)]["R"] = rz.get(z["name"], 0)
doppelt = sorted(n for n, k in collections.Counter(z["name"] for z in E if z["datei"].startswith("r/R/")).items() if k > 1)
if doppelt: print("R-Namen in mehreren Einheiten (Zählung nicht trennbar):", len(doppelt), ", ".join(doppelt[:10]))
# Python-Hülle
cov = json.load(open(pyj))["files"]
ausg = {}
for p, v in cov.items():
    i = p.find("/python/simlev/"); ausg["python/simlev/" + p[i + len("/python/simlev/"):]] = set(v["executed_lines"])
# erste Rumpfzeile je def (Folgezeilen einer mehrzeiligen Signatur laufen schon beim Import: berechnete Standardwerte)
wurzel = os.path.dirname(os.path.abspath(reg)); rumpf_ab = {}
for d in sorted({z["datei"] for z in E if z["datei"].startswith("python/simlev/")}):
    try: baum = ast.parse(open(os.path.join(wurzel, d), encoding="utf-8").read())
    except (OSError, SyntaxError): continue
    for k in ast.walk(baum):
        if isinstance(k, (ast.FunctionDef, ast.AsyncFunctionDef)): rumpf_ab[(d, k.lineno)] = k.body[0].lineno
for z in E:
    if z["datei"].startswith("python/simlev/"):
        ex = ausg.get(z["datei"], set()); a, e = int(z["anfang"]), int(z["ende"])
        ab = rumpf_ab.get((z["datei"], a), a + 1)
        erg[id(z)]["Python"] = sum(1 for n in range(ab, e + 1) if n in ex) if (ab > a) else (1 if a in ex else 0)
# Julia-Hülle
jl = collections.defaultdict(dict)
for p in glob.glob(os.path.join(jls, "**", "*.jl.*.cov"), recursive=True):
    rel = "julia/src/" + os.path.relpath(p, jls).rsplit(".jl.", 1)[0] + ".jl"
    for i, l in enumerate(open(p, encoding="utf-8", errors="replace"), 1):
        c = l[:9].strip()
        if c and c != "-": jl[rel][i] = jl[rel].get(i, 0) + int(c)
for z in E:
    if z["datei"].startswith("julia/src/"):
        d = jl.get(z["datei"], {}); a, e = int(z["anfang"]), int(z["ende"])
        rumpf = range(a + (1 if a < e else 0), e + 1)
        if not any(n in d for n in rumpf): rumpf = range(a, a + 1)   # keine Folgezeile mit Code: die Kopfzeile zählt
        erg[id(z)]["Julia"] = max([d.get(n, 0) for n in rumpf] or [0])
with open(aus, "w", encoding="utf-8") as fh:
    fh.write("datei\tname\tsignatur\tnr\tschicht\tR\tPython\tJulia\n")
    for z in E:
        r = erg[id(z)]; fh.write("\t".join([z["datei"], z["name"], z["signatur"], z["nr"], z["schicht"], str(r["R"]), str(r["Python"]), str(r["Julia"])]) + "\n")
c = collections.Counter()
for z in E:
    r = erg[id(z)]; c[(z["schicht"], "nie" if all(v <= 0 for v in r.values()) else "ausgefuehrt")] += 1
print(dict(sorted(c.items())))
