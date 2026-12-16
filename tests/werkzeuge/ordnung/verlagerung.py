#!/usr/bin/env python3
"""Hüllenstellen nach der Positivliste der Hüllenstellen (a)–(g) einordnen (Ausgangspunkt: tests/werkzeuge/restliste/restliste.py).

    verlagerung.py --repo <repo> --register <ordner> --klassen <verlagerung_klassen.tsv> --aus <ordner>

Jede Fundstelle des Suchers (Rechnung, Auswahl, Arithmetik, Vergleich in r/R, python/simlev, julia/src) wird der
Einheit zugeordnet, in deren Zeilen sie liegt, und über die Klassentabelle (alte Kategorie -> Klasse a–g oder
Restrechnung oder "zu prüfen") eingeordnet; Stellen ohne Kategorie und ohne Tabellenzeile gelten als Restrechnung.
Schreibt <aus>/stellen.tsv (datei, zeile, einheit, art, ausdruck, kategorie_alt, klasse) und <aus>/je_einheit.tsv
(datei, einheit, stellen, restrechnung, zu_pruefen).
"""
import argparse, bisect, collections, os, subprocess, sys

sys.dont_write_bytecode = True


def lese(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    for x in ("repo", "register", "klassen", "aus"): ap.add_argument("--" + x, required=True)
    a = ap.parse_args(); os.makedirs(a.aus, exist_ok=True)
    roh = os.path.join(a.aus, "restliste.tsv")
    subprocess.run([sys.executable, "-I", "-B", os.path.join(a.repo, "tests", "werkzeuge", "restliste", "restliste.py"), a.repo,
                    "--tsv", roh], check=True, capture_output=True)
    klassen = {z["kategorie_alt"]: z["klasse"] for z in lese(a.klassen)}
    je = collections.defaultdict(list)
    for z in lese(os.path.join(a.register, "einheiten.tsv")):
        if z["art"] == "rumpf": je[z["datei"]].append((int(z["anfang"]), int(z["ende"]), z["name"]))
    for d in je: je[d].sort()
    zeilen = ["datei\tzeile\teinheit\tart\tausdruck\tkategorie_alt\tklasse"]; zahl = collections.defaultdict(collections.Counter)
    for s in lese(roh):
        d, n = s["datei"], int(s["zeile"]); L = je.get(d, [])
        i = bisect.bisect_right(L, (n, 10 ** 9, "")) - 1
        einheit = L[i][2] if i >= 0 and L[i][0] <= n <= L[i][1] else "<dateirest>"
        k = klassen.get(s["kategorie"], "Restrechnung") if s["kategorie"] else "Restrechnung"
        zeilen.append("\t".join([d, s["zeile"], einheit, s["art"], s["ausdruck"].replace("\t", " "), s["kategorie"], k]))
        c = zahl[(d, einheit)]; c["stellen"] += 1
        if k == "Restrechnung": c["rest"] += 1
        if k == "zu prüfen": c["pruefen"] += 1
    open(os.path.join(a.aus, "stellen.tsv"), "w", encoding="utf-8").write("\n".join(zeilen) + "\n")
    with open(os.path.join(a.aus, "je_einheit.tsv"), "w", encoding="utf-8") as fh:
        fh.write("datei\teinheit\tstellen\trestrechnung\tzu_pruefen\n")
        for (d, e), c in sorted(zahl.items()): fh.write(f"{d}\t{e}\t{c['stellen']}\t{c['rest']}\t{c['pruefen']}\n")
    k = collections.Counter(z.split("\t")[-1] for z in zeilen[1:])
    print(f"{len(zeilen) - 1} Stellen in {len(zahl)} Einheiten: " + ", ".join(f"{x} {n}" for x, n in sorted(k.items())))
    return 0


if __name__ == "__main__":
    sys.exit(main())
