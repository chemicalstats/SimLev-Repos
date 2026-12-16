#!/usr/bin/env python3
"""Prüfzugang abtrennen (Schrittart pruefzugang), R: die genannten Einheiten wandern aus ihren Dateien in r/R/pz_<ber>.R
(Bereich der Einheit), in der Folge der Quelldateien (platz) und ihrer Zeilen; sonst ändert sich nichts.

    pruefzugang.py --repo <repo> --register <ordner> --liste <tsv: datei, name, signatur> [--schritt <text>] [--probe]

Einheiten und Bereiche aus <register>/einheiten.tsv (Rümpfe und Konstanten; verschachtelte gehören zur umschließenden).
Zu einer Einheit gehören wie beim Zerlegeschritt alle Zeilen nach dem Ende der vorigen Einheit bis zu ihrem eigenen Ende
(vorangehende Kommentare, roxygen-Block, Leerzeilen), bei der letzten Einheit einer Datei auch die Zeilen danach.
Abbruch, wenn ein wandernder Abschnitt außerhalb seiner Einheit Code enthält (Dateicode bleibt, wo er steht), wenn eine
Einheit der Liste fehlt oder wenn eine wandernde Einheit eine bleibende umschließt bzw. umgekehrt.
Jede neue Datei beginnt mit einer Kopfzeile; die Abschnitte folgen ohne führende Leerzeilen des ersten. Bei einer
vorhandenen Datei kommen die Abschnitte hinten an (Kopfzeile und Bau-Tabelle bleiben).
Bau-Tabelle core/dateien.tsv: je neue Datei eine Zeile (Bereich, Schicht H, bauart huelle, rolle pruefzugang), platz
hinter allen R-Dateien in der Folge der Bereichskürzel. register/fest.tsv: Zeilen der Einheiten mit dem neuen Pfad.
register/umbenennung.tsv: je Paar (alte Datei, neue Datei) eine Zeile mit <schritt> (keine doppelte). --probe schreibt nichts.
Danach core/sync.py --write (Collate). Nur Standardbibliothek.
"""
import argparse, collections, os, re, subprocess, sys

sys.dont_write_bytecode = True


def lese_tsv(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return k, [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def schreibe_tsv(p, k, zeilen):
    with open(p, "w", encoding="utf-8") as fh:
        fh.write("\t".join(k) + "\n")
        for z in zeilen: fh.write("\t".join(z.get(x, "") for x in k) + "\n")


def vorspann_ende(z):
    """Letzte Zeile (1-basiert) des Kopfkommentars mit folgenden Leerzeilen; 0 ohne."""
    i = 0
    while i < len(z) and z[i].lstrip().startswith("#") and not z[i].lstrip().startswith("#'"): i += 1
    if i == 0: return 0
    while i < len(z) and not z[i].strip(): i += 1
    return i


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--repo", required=True); ap.add_argument("--register", required=True); ap.add_argument("--liste", required=True)
    ap.add_argument("--schritt", default=""); ap.add_argument("--probe", action="store_true")
    a = ap.parse_args(); r = a.repo
    _, L = lese_tsv(a.liste)
    gesucht = {(x["datei"], x["name"], x["signatur"]) for x in L}
    if any(not d.startswith("r/R/") for d, _, _ in gesucht): sys.exit("nur R-Dateien")
    _, E = lese_tsv(os.path.join(a.register, "einheiten.tsv"))
    schl = lambda x: (x["datei"], x["name"], x["signatur"])
    fehlt = gesucht - {schl(x) for x in E if x["art"] in ("rumpf", "konstante")}
    if fehlt: sys.exit("nicht im Register: %s" % sorted(fehlt))
    tp = os.path.join(r, "core", "dateien.tsv"); kt, T = lese_tsv(tp)
    platz = {t["datei"]: float(t["platz"]) for t in T if t["platz"]}
    quellen = sorted({d for d, _, _ in gesucht}, key=lambda d: platz[d])
    neu_text = collections.OrderedDict(); herkunft = collections.defaultdict(set); bewegt = {}
    for d in quellen:
        U = sorted((x for x in E if x["datei"] == d and x["art"] in ("rumpf", "konstante")), key=lambda x: (int(x["anfang"]), -int(x["ende"])))
        z = open(os.path.join(r, d), encoding="utf-8").read().split("\n")
        if z and z[-1] == "": z = z[:-1]
        n = len(z)
        oben = []; innen = collections.defaultdict(list)
        for x in U:
            if oben and int(x["ende"]) <= int(oben[-1]["ende"]):
                if (schl(x) in gesucht) != (schl(oben[-1]) in gesucht): sys.exit("verschachtelt, nur teilweise gelistet: %s in %s" % (x["name"], oben[-1]["name"]))
                innen[schl(oben[-1])].append(x); continue
            if oben and int(x["anfang"]) <= int(oben[-1]["ende"]): sys.exit("überlappend: %s %s" % (oben[-1]["name"], x["name"]))
            oben.append(x)
        v = vorspann_ende(z)
        if v >= int(oben[0]["anfang"]): v = 0
        seg = []; prev = v
        for x in oben:
            e0 = int(x["ende"]); seg.append([prev + 1, e0, x]); prev = e0
        if prev < n: seg[-1][1] = n
        weg = set()
        for s0, s1, x in seg:
            if schl(x) not in gesucht: continue
            a0, e0 = int(x["anfang"]), int(x["ende"])
            for i in list(range(s0, a0)) + list(range(e0 + 1, s1 + 1)):
                t = z[i - 1].strip()
                if t and not t.startswith("#"): sys.exit("Code außerhalb der Einheit %s in %s:%d" % (x["name"], d, i))
            b = x["bereich"].lower(); p = "r/R/pz_%s.R" % b
            neu_text.setdefault(p, []).append(z[s0 - 1:s1]); herkunft[p].add(d); weg |= set(range(s0, s1 + 1))
            bewegt[schl(x)] = p
            for y in innen[schl(x)]: bewegt[schl(y)] = p
        if a.probe:
            print(d, "->", len(weg), "Zeilen"); continue
        rest = [l for i, l in enumerate(z, 1) if i not in weg]
        while rest and not rest[-1].strip(): rest.pop()
        open(os.path.join(r, d), "w", encoding="utf-8").write("\n".join(rest) + "\n")
    if set(bewegt) != gesucht: sys.exit("nicht alle Einheiten bewegt")
    if a.probe:
        for p, ss in neu_text.items(): print(p, sum(len(s) for s in ss), "Zeilen,", len(ss), "Abschnitte")
        return
    vorhanden = {p for p in neu_text if os.path.exists(os.path.join(r, p))}
    for p, ss in neu_text.items():
        b = p[len("r/R/pz_"):-2].upper()
        if p in vorhanden:   # vorhandene Datei: neue Abschnitte hinten an
            text = open(os.path.join(r, p), encoding="utf-8").read().split("\n")
            while text and not text[-1].strip(): text.pop()
            text.append("")
        else:
            text = ["# Prüfzugang %s: interne Funktionen, die nur die Tests rufen." % b, ""]
        erst = list(ss[0])
        while erst and not erst[0].strip(): erst.pop(0)
        text += erst
        for s in ss[1:]:
            if s and s[0].strip(): text.append("")
            text += s
        while text and not text[-1].strip(): text.pop()
        open(os.path.join(r, p), "w", encoding="utf-8").write("\n".join(text) + "\n")
    subprocess.run(["git", "-C", r, "add", *neu_text.keys()], check=True)
    hoch = max(int(t["platz"]) for t in T if t["datei"].startswith("r/R/") and t["platz"])
    for i, p in enumerate(sorted(set(neu_text) - vorhanden), 1):
        if any(t["datei"] == p for t in T): sys.exit("Datei schon in der Bau-Tabelle: " + p)
        T.append({"datei": p, "bereich": p[len("r/R/pz_"):-2].upper(), "schicht": "H", "bauart": "huelle", "rolle": "pruefzugang", "platz": str(hoch + i)})
    T.sort(key=lambda t: t["datei"]); schreibe_tsv(tp, kt, T)
    fp = os.path.join(r, "register", "fest.tsv")
    if os.path.exists(fp):
        kf, F = lese_tsv(fp)
        for f in F:
            if (f["datei"], f["name"], f["signatur"]) in bewegt: f["datei"] = bewegt[(f["datei"], f["name"], f["signatur"])]
        F.sort(key=lambda f: tuple(f[x] for x in kf)); schreibe_tsv(fp, kf, F)
    up = os.path.join(r, "register", "umbenennung.tsv"); ku, R = lese_tsv(up)
    for p in neu_text:
        for d in sorted(herkunft[p], key=lambda d: platz[d]):
            z = {"alt": d, "neu": p, "schritt": a.schritt}
            if z not in R: R.append(z)
    schreibe_tsv(up, ku, R)
    for p, ss in neu_text.items(): print(p, "<-", ", ".join(sorted(herkunft[p], key=lambda d: platz[d])), "(%d Einheiten)" % sum(1 for v in bewegt.values() if v == p))


if __name__ == "__main__":
    main()
