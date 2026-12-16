#!/usr/bin/env python3
"""Bereichslauf (funktionen.tsv je Bereich) nach einem Umbauschritt auf die neuen Dateien und Zeilen umschlüsseln.

    umschluesseln.py --vorher <einheiten.tsv vor dem Schritt> --nachher <einheiten.tsv nach dem Schritt>
                     --lauf <Bereichslauf> --aus <Ordner>

Je Zeile (datei, anfang, ende, name, Zähler) in <lauf>/<BEREICH>/funktionen.tsv: die Einheit vorher, in deren Zeilen
anfang liegt, wird über ihren Schlüssel (name, signatur, nr) und gleiche Länge nachher gesucht – in derselben Datei, wenn
sie dort noch steht (Zeilen verschoben), sonst in der Datei, in die sie gewandert ist; anfang und ende werden um denselben
Abstand verschoben. Zeilen ohne gewanderte Einheit bleiben, wie sie sind. Schreibt <aus>/<BEREICH>/funktionen.tsv und
meldet die Zahl der umgeschlüsselten Zeilen. Nur Standardbibliothek.
"""
import argparse, collections, csv, os, sys

sys.dont_write_bytecode = True


def lese(p):
    with open(p, encoding="utf-8") as f: return list(csv.DictReader(f, delimiter="\t"))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    for x in ("vorher", "nachher", "lauf", "aus"): ap.add_argument("--" + x, required=True)
    a = ap.parse_args()
    V = [z for z in lese(a.vorher) if z["art"] == "rumpf"]
    N = [z for z in lese(a.nachher) if z["art"] == "rumpf"]
    schl = lambda z: (z["name"], z["signatur"], z["nr"])
    n_da = {(z["datei"],) + schl(z) for z in N}
    nach = collections.defaultdict(list)
    for z in N: nach[schl(z)].append(z)
    je_datei = collections.defaultdict(list)
    for z in V: je_datei[z["datei"]].append(z)
    gewandert = {}
    for z in V:
        kand = [m for m in nach.get(schl(z), []) if int(m["ende"]) - int(m["anfang"]) == int(z["ende"]) - int(z["anfang"])]
        gleich = [m for m in kand if m["datei"] == z["datei"]]   # in derselben Datei (Zeilen verschoben) oder gewandert
        ziel = gleich if (z["datei"],) + schl(z) in n_da else kand
        if len(ziel) == 1 and (ziel[0]["datei"], ziel[0]["anfang"]) != (z["datei"], z["anfang"]):
            gewandert[(z["datei"], z["anfang"])] = (z, ziel[0])
    n_um = 0
    for b in sorted(os.listdir(a.lauf)):
        q = os.path.join(a.lauf, b, "funktionen.tsv")
        if not os.path.isfile(q): continue
        with open(q, encoding="utf-8") as f:
            r = csv.DictReader(f, delimiter="\t"); kopf = r.fieldnames; zs = list(r)
        for z in zs:
            for e in je_datei.get(z["datei"], []):
                if int(e["anfang"]) <= int(z["anfang"]) <= int(e["ende"]) and (e["datei"], e["anfang"]) in gewandert:
                    alt, neu = gewandert[(e["datei"], e["anfang"])]; d = int(neu["anfang"]) - int(alt["anfang"])
                    z["datei"] = neu["datei"]; z["anfang"] = str(int(z["anfang"]) + d); z["ende"] = str(int(z["ende"]) + d)
                    n_um += 1; break
        os.makedirs(os.path.join(a.aus, b), exist_ok=True)
        with open(os.path.join(a.aus, b, "funktionen.tsv"), "w", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, fieldnames=kopf, delimiter="\t", lineterminator="\n"); w.writeheader(); w.writerows(zs)
    print(f"{len(gewandert)} Einheiten gewandert, {n_um} Laufzeilen umgeschlüsselt")
    return 0


if __name__ == "__main__":
    sys.exit(main())
