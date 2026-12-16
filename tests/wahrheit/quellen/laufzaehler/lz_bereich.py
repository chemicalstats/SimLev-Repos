#!/usr/bin/env python3
"""Laufzähler je Bereich (Prototyp, Python-Seite): Katalogfälle nach den Exporten ordnen, die ihr Python-Code ruft,
und je Bereich in einem eigenen Prozess laufen lassen; die gcov-Zähler der Erweiterung je Bereich sichern.

Aufruf: python3 -I lz_bereich.py <repo_lauf> <exporte_bereiche.tsv> <ziel_dir>
Regel: ein Fall zählt für Bereich B, wenn alle Exporte, die er ruft, zu B gehören (INF und WRA
zählen nicht mit); Fälle mit mehreren Bereichen laufen nicht in einem Bereichslauf (Liste gemischt.tsv)."""
import csv, glob, json, os, re, shutil, subprocess, sys
from collections import defaultdict

repo, exp_tsv, ziel = sys.argv[1:4]
os.makedirs(ziel, exist_ok=True)
area = {}
for r in csv.DictReader(open(exp_tsv, encoding="utf-8"), delimiter="\t"):
    if "Python" in r["sprachen"]:
        area[r["export"]] = r["bereich"]
NEUTRAL = {"INF", "WRA"}
sys.path[:0] = [os.path.join(repo, "python"), os.path.join(repo, "tests", "lib")]
os.environ["PYTHONPATH"] = os.pathsep.join([os.path.join(repo, "python"), os.path.join(repo, "tests", "lib")])
import faelle  # noqa: E402

def codes(case):
    out = []
    if isinstance(case.get("py"), str):
        out.append(case["py"])
    for z in case.get("tabelle") or []:
        if isinstance(z, dict) and isinstance(z.get("py"), str):
            out.append(z["py"])
    return "\n".join(out)

ident = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)\s*\(")
jobs = defaultdict(list)
gem = []
for g in ("gleichlauf", "fehler", "ausgabe"):
    for i, (k, case, store) in enumerate(faelle.katalog(g)):
        names = {m.group(1) for m in ident.finditer(codes(case))} & set(area)
        bs = {area[n] for n in names} - NEUTRAL
        if len(bs) == 1:
            jobs[bs.pop()].append((g, i))
        else:
            gem.append((g, k, ",".join(sorted(bs)) or "-"))
with open(os.path.join(ziel, "gemischt.tsv"), "w", encoding="utf-8") as fh:
    fh.write("gruppe\tfall\tbereiche\n" + "".join(f"{a}\t{b}\t{c}\n" for a, b, c in gem))

build = os.path.join(repo, "python", "build")
TREIBER = ("import sys, json, faelle\n"
           "jobs = json.loads(sys.argv[1]); kat = {}\n"
           "for g, i in jobs:\n"
           "    kat.setdefault(g, faelle.katalog(g)); k, c, s = kat[g][i]\n"
           "    try: faelle.pruefe(c, s)\n"
           "    except Exception: pass\n")
zahl = {}
for b, js in sorted(jobs.items()):
    for f in glob.glob(os.path.join(build, "**", "*.gcda"), recursive=True):
        os.remove(f)
    subprocess.run([sys.executable, "-B", "-s", "-c", TREIBER, json.dumps(js)], cwd=repo, env=dict(os.environ),
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3000)
    d = os.path.join(ziel, b)
    shutil.rmtree(d, ignore_errors=True)
    for f in glob.glob(os.path.join(build, "**", "*.gcda"), recursive=True):
        q = os.path.join(d, os.path.relpath(f, build))
        os.makedirs(os.path.dirname(q), exist_ok=True)
        shutil.copy2(f, q)
        g = f[:-5] + ".gcno"
        shutil.copy2(g, q[:-5] + ".gcno")
    zahl[b] = len(js)
print("Fälle je Bereich:", zahl, "gemischt:", len(gem))
