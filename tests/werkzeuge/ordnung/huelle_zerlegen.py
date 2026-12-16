#!/usr/bin/env python3
"""Zerlegeschritt einer Hüllendatei nach Bereich (Schrittart huelle_zerlegen): jede Einheit in den Teil ihres Bereichs, in der
Reihenfolge der Quelle; Bau-Tabelle und register/umbenennung.tsv nachgeführt.

    huelle_zerlegen.py --repo <repo> --register <ordner> --datei <alt> --ziel BER=<neu> [...] [--schritt <text>] [--probe]

Einheiten und Bereiche aus <register>/einheiten.tsv (Rümpfe und Konstanten). Vorspann: der Kopfkommentar am
Dateianfang (zusammenhängende Kommentarzeilen ohne roxygen-, Docstring- oder Codezeile) mit den folgenden Leerzeilen;
jeder Teil erhält ihn unverändert. Zu einer Einheit gehören alle Zeilen nach dem Ende der vorigen Einheit bis zu ihrem
eigenen Ende (vorangehende Kommentare, roxygen-Block, Leerzeilen); Zeilen nach der letzten Einheit gehören zu ihr.
Ausnahme R: ein roxygen-Block mit NULL (Hilfeseite ohne Funktion) geht in den Teil der ersten Einheit der Datei, deren
Block `@rdname <@name des Blocks>` trägt (sonst in den Teil der folgenden Einheit).
Bau-Tabelle core/dateien.tsv: die Zeile der alten Datei wird durch je eine Zeile je Teil ersetzt (Bereich, Spalten der
alten Zeile), die Teile folgen an der Stelle der alten Datei in der Reihenfolge der Bereiche (platz neu durchgezählt je
Ordner, die übrige Folge bleibt). register/fest.tsv: Zeilen der Datei mit dem Pfad ihres Teils.
register/umbenennung.tsv: je Teil eine Zeile alt, neu, schritt. --probe schreibt
nichts und zeigt die Teile. Nur Standardbibliothek.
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


def kommentar(datei, l):
    s = l.lstrip()
    return s.startswith("#")


def vorspann_ende(datei, z):
    """Letzte Zeile (1-basiert) des Vorspanns; 0 ohne Vorspann."""
    i = 0
    while i < len(z) and z[i].lstrip().startswith("#") and not z[i].lstrip().startswith("#'"): i += 1
    if i == 0: return 0
    while i < len(z) and not z[i].strip(): i += 1
    return i


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--repo", required=True); ap.add_argument("--register", required=True); ap.add_argument("--datei", required=True)
    ap.add_argument("--ziel", nargs="+", required=True); ap.add_argument("--schritt", default=""); ap.add_argument("--probe", action="store_true")
    a = ap.parse_args(); r = a.repo; d = a.datei
    ziel = dict(x.split("=", 1) for x in a.ziel)
    _, E = lese_tsv(os.path.join(a.register, "einheiten.tsv"))
    U = sorted((x for x in E if x["datei"] == d and x["art"] in ("rumpf", "konstante")), key=lambda x: int(x["anfang"]))
    if not U: sys.exit("keine Einheiten: " + d)
    z = open(os.path.join(r, d), encoding="utf-8").read().split("\n")
    endet_nl = z and z[-1] == ""
    if endet_nl: z = z[:-1]
    n = len(z)
    # verschachtelte Einheiten (z. B. Methoden einer Klasse) gehören zur umschließenden
    oben = []
    for x in U:
        if oben and int(x["ende"]) <= int(oben[-1]["ende"]):
            if x["bereich"] != oben[-1]["bereich"]: sys.exit(f"verschachtelte Einheit mit anderem Bereich: {x['name']}")
            continue
        if oben and int(x["anfang"]) <= int(oben[-1]["ende"]): sys.exit(f"überlappende Einheiten: {oben[-1]['name']} {x['name']}")
        oben.append(x)
    for b in {x["bereich"] for x in oben}:
        if b not in ziel: sys.exit(f"kein Ziel für Bereich {b}")
    v = vorspann_ende(d, z)
    if v >= int(oben[0]["anfang"]): v = 0
    # Abschnitte: (von, bis, bereich)
    seg = []; prev = v
    rdname = {}
    if d.endswith(".R"):
        for x in oben:
            blk = []
            i = int(x["anfang"]) - 2
            while i >= 0 and z[i].lstrip().startswith("#"): blk.append(z[i]); i -= 1
            for l in blk:
                m = re.match(r"#'\s*@rdname\s+(\S+)", l.strip())
                if m: rdname.setdefault(m.group(1), x["bereich"])
    for x in oben:
        a0, e0 = int(x["anfang"]), int(x["ende"])
        lu = list(range(prev + 1, a0))          # Lücke vor der Einheit (0-basierte Indizes: i - 1)
        if d.endswith(".R"):
            nulls = [i for i in lu if z[i - 1].strip() == "NULL"]
            if nulls:
                k = nulls[-1]
                blk = "\n".join(z[prev:k])
                m = re.search(r"#'\s*@name\s+(\S+)", blk)
                b = rdname.get(m.group(1), x["bereich"]) if m else x["bereich"]
                seg.append((prev + 1, k, b)); prev = k
        seg.append((prev + 1, e0, x["bereich"])); prev = e0
    if prev < n: seg[-1] = (seg[-1][0], n, seg[-1][2])
    folge = []
    for s in seg:
        if s[2] not in folge: folge.append(s[2])
    teile = collections.OrderedDict((ziel[b], []) for b in folge)
    for s in seg: teile[ziel[s[2]]].append(s)
    if a.probe:
        for p, ss in teile.items():
            print(p, sum(s[1] - s[0] + 1 for s in ss), "Zeilen,", len(ss), "Abschnitte")
        return
    # Abdeckung prüfen: jede Zeile außer dem Vorspann genau einmal
    abgedeckt = sorted(i for s in seg for i in range(s[0], s[1] + 1))
    assert abgedeckt == list(range(v + 1, n + 1)), "Abdeckung"
    vor = z[:v]
    alte_bleibt = d in teile
    for p, ss in teile.items():
        text = vor + [l for s in ss for l in z[s[0] - 1:s[1]]]
        while text and not text[-1].strip(): text.pop()
        os.makedirs(os.path.dirname(os.path.join(r, p)), exist_ok=True)
        open(os.path.join(r, p), "w", encoding="utf-8").write("\n".join(text) + "\n")
    if not alte_bleibt:
        subprocess.run(["git", "-C", r, "rm", "-q", "--cached", d], check=True); os.remove(os.path.join(r, d))
    subprocess.run(["git", "-C", r, "add", *teile.keys()], check=True)
    # Bau-Tabelle
    tp = os.path.join(r, "core", "dateien.tsv"); k, T = lese_tsv(tp)
    alt = next(t for t in T if t["datei"] == d)
    ordner = os.path.dirname(d) + "/"
    neu = []
    for t in T:
        if t is alt:
            for p in teile:
                b = next(b for b in folge if ziel[b] == p)
                neu.append(dict(alt, datei=p, bereich=b))
        else: neu.append(t)
    # platz je Ordner in bisheriger Folge neu durchzählen (nur Dateien dieses Ordners mit platz)
    im = [t for t in neu if t["datei"].startswith(ordner) and "/" not in t["datei"][len(ordner):] and t["platz"]]
    pos = {id(t): i for i, t in enumerate(neu)}
    im.sort(key=lambda t: (float(t["platz"]), pos[id(t)]))
    for i, t in enumerate(im, 1): t["platz"] = str(i)
    neu.sort(key=lambda t: t["datei"])
    schreibe_tsv(tp, k, neu)
    fp = os.path.join(r, "register", "fest.tsv")             # festgehaltene Zuordnungen wandern mit ihrer Einheit
    if os.path.exists(fp):
        kf, F = lese_tsv(fp)
        for f in F:
            if f["datei"] == d: f["datei"] = ziel[f["bereich"]]
        F.sort(key=lambda f: tuple(f[x] for x in kf)); schreibe_tsv(fp, kf, F)
    up = os.path.join(r, "register", "umbenennung.tsv"); ku, R = lese_tsv(up)
    for p in teile: R.append({"alt": d, "neu": p, "schritt": a.schritt})
    schreibe_tsv(up, ku, R)
    print(d, "->", ", ".join(f"{p} ({len(ss)})" for p, ss in teile.items()))


if __name__ == "__main__":
    main()
