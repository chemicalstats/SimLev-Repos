#!/usr/bin/env python3
"""Laufzähler-Prototyp: Zeilenzählung aus gcov je Sprache auf Kernfunktionen abbilden.

Aufruf: python3 -I lz.py <repo_rein> <karte_dir> <aus.tsv> sprache=objdir [sprache=objdir ...]
Eine Kernfunktion (Datei, Name) gilt in einer Sprache als ausgeführt, wenn eine Zeile ihres Rumpfs (eine der
Definitionen gleichen Namens) einen Zähler > 0 hat. Quellen der Kopien (r/src, python/src/core, julia/deps/core)
werden über den Dateinamen auf core/ abgebildet (core/sync.py hält sie bytegleich)."""
import csv, glob, json, os, subprocess, sys
sys.dont_write_bytecode = True
from collections import defaultdict

repo, karte, aus = sys.argv[1:4]
sys.path.insert(0, os.path.join(repo, "tests", "werkzeuge", "kernkarte"))
import kernkarte as KK  # noqa: E402

zeilen = defaultdict(lambda: defaultdict(dict))   # sprache -> basename -> {zeile: zähler}
for arg in sys.argv[4:]:
    spr, od = arg.split("=", 1)
    for gcda in sorted(glob.glob(os.path.join(os.path.abspath(od), "**", "*.gcda"), recursive=True)):
        p = subprocess.run(["gcov", "--json-format", "--stdout", "-o", os.path.dirname(gcda), gcda],
                           capture_output=True, text=True, cwd=os.path.dirname(gcda))
        for line in p.stdout.splitlines():
            if not line.startswith("{"):
                continue
            for f in json.loads(line).get("files", []):
                b = os.path.basename(f["file"])
                d = zeilen[spr][b]
                for ln in f.get("lines", []):
                    n = ln["line_number"]
                    d[n] = d.get(n, 0) + ln["count"]

def lese(p):
    return {(r["datei"], r["funktion"]): r for r in csv.DictReader(open(p, encoding="utf-8"), delimiter="\t")}
weit = lese(os.path.join(karte, "weit", "funktionen_bereiche.tsv"))
streng = lese(os.path.join(karte, "streng", "funktionen_bereiche.tsv"))

spr_l = [a.split("=", 1)[0] for a in sys.argv[4:]]
rows = []
for f in sorted(set(k[0] for k in weit)):
    t = KK.c_strip(KK.read(os.path.join(repo, f)))
    Ls = KK.Lines(t)
    KK.start_name_pos.clear()
    rng = defaultdict(list)
    for name, z, b0, b1 in KK.c_functions(t):
        rng[name].append((z, Ls.line(b1)))
        if name == "research_vec":   # Operationen des Verteilers: Zeilen je case der obersten switch-Ebene
            import re
            body = t[b0:b1]
            depth, sw, labs = 0, None, []
            for m in re.finditer(r"[{}]|\bcase\s+(\d+)\s*:|\bdefault\s*:", body):
                tok = m.group(0)
                if tok == "{":
                    depth += 1
                    sw = depth if sw is None else sw
                elif tok == "}":
                    if depth == sw:
                        labs.append((None, m.start()))
                        break
                    depth -= 1
                elif depth == sw:
                    labs.append((int(m.group(1)) if m.group(1) else None, m.start()))
            for i, (op, s) in enumerate(labs[:-1]):
                if op is None:
                    continue
                j = i + 1
                while j < len(labs) - 1 and not body[labs[j - 1][1]:labs[j][1]].split(":", 1)[-1].strip():
                    j += 1   # leerer Abschnitt fällt in den nächsten durch
                rng[f"research_vec#{op}"].append((Ls.line(b0 + s), Ls.line(b0 + labs[j][1]) - 1))
    b = os.path.basename(f)
    for name, rs in rng.items():
        k = (f, name)
        if k not in weit:
            continue
        r = {"datei": f, "funktion": name, "zeilen": ";".join(f"{a}-{e}" for a, e in rs),
             "bereich_weit": weit[k]["bereich_vorschlag"], "bereich_streng": streng.get(k, {}).get("bereich_vorschlag", ""),
             "erreicht_weit": weit[k]["erreicht_von"]}
        for s in spr_l:
            d = zeilen[s].get(b, {})
            inst = [n for a, e in rs for n in range(a, e + 1) if n in d]
            r["max_" + s] = max((d[n] for n in inst), default=-1)   # -1: keine instrumentierte Zeile (nicht übersetzt)
        rows.append(r)

cols = ["datei", "funktion", "zeilen", "bereich_weit", "bereich_streng", "erreicht_weit"] + ["max_" + s for s in spr_l]
with open(aus, "w", encoding="utf-8", newline="") as fh:
    w = csv.DictWriter(fh, cols, delimiter="\t", lineterminator="\n")
    w.writeheader()
    w.writerows(rows)
print(len(rows), "Funktionen;", {s: sum(1 for r in rows if r["max_" + s] > 0) for s in spr_l}, "ausgeführt")
