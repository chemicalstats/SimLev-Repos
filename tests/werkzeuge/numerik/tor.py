#!/usr/bin/env python3
"""tests/werkzeuge/numerik/tor.py – Tor von Phase 2: jede Abweichung über der Toleranz geht auf eine gelistete
Numerikstelle zurück oder ist ein Befund.

    python3 tests/werkzeuge/numerik/tor.py LAUF --ref NAME [--schritt 2b|2c] [--numerik TSV] [--out ORDNER]

  LAUF       Ablage eines Laufs ``tests/werkzeuge/bilanz/bilanz.py pruefen NAME --out LAUF`` (liest
             ``abweichungen.tsv`` und die erste Zeile von ``bericht.txt``, die die Referenz nennt).
  --ref      Name der Referenz des Laufs (muss zu ``bericht.txt`` passen, sonst Ende 2).
  --schritt  nur Stellen dieses Schritts (``register/numerik.tsv``, Spalte schritt); ohne: alle.
  --numerik  Liste der Stellen (Standard: ``register/numerik.tsv`` dieses Repos). Für den Prüflauf eines Schritts
             die Liste des Stands **vor** dem Schritt nehmen (z. B. die von master), denn der Schritt entfernt Stellen.
  --out      Ablage von ``tor.tsv`` und ``tor.txt`` (Standard: LAUF).

Betrachtet werden die Blätter der Klassen ``sichtbar`` und ``diskret`` (Klasse ``stellen`` liegt in der Toleranz
1e-12 und braucht keine Erklärung). Ein Blatt ist **erklärt**, wenn mindestens eine Stelle des Schritts eine der
Funktionen des Blatts erreicht: Spalten ``exporte``, ``r_intern`` und ``py_intern`` der Liste (interne R- und
Python-Funktionen zählen wie Exporte; eine ältere Liste ohne ``py_intern`` geht auch). Namen werden ohne führende
Punkte und Unterstriche und mit ``_`` statt ``.`` verglichen (R ``.hmm_viterbi`` = Python ``_hmm_viterbi``). Sonst Urteil **BEFUND** (auch Blätter ohne erkannte Funktion). Keine Numerikstelle
erklärt geänderten Text (Art ``text``: Meldung, Warnung oder Druck unterscheidet sich nicht nur in Zahlen) und neue
oder entfallene Fälle (``fall_neu``, ``fall_weg``): immer BEFUND; die Spalte stellen nennt trotzdem die Stellen.

Kipper (diskrete Sprünge einer Auswahl) stehen gesondert, letzter Teil des Blattpfads:
  Auswahl   choice, select, selected, best, is_best, oos_best, chosen
  Rang      rank, …_rank, order
  Start     start, …_start, start_date, start_dates (Datum bzw. ganzzahlig: gewählter Start eines Fensters)
  Trades    trades, n_trades (Anzahl) oder Länge eines Blatts unter …$trades
Für Kipper zählt die Spalte ``vergleich`` die erklärenden Stellen der Art vergleich.

tor.tsv: eine Zeile je betrachtetem Blatt (bereich, fall, funktion, feld, klasse, art, max_rel, kipper, urteil,
n_stellen, n_vergleich, stellen); gegen einen Lauf ohne Änderung leer (nur Kopf). tor.txt: Zählung je Urteil und
Kipperart, Befunde je Bereich und Funktion. Ende 0 ohne Befund, 1 mit Befund, 2 bei einem Fehler des Werkzeugs.
Nur Standardbibliothek.
"""
import argparse
import collections
import csv
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
csv.field_size_limit(1 << 30)

KIPPER = (
    ("Auswahl", re.compile(r"^(choice|select|selected|best|is_best|oos_best|chosen)$"), None),
    ("Rang", re.compile(r"^((\w+_)?rank|order)$"), None),
    ("Start", re.compile(r"^((\w+_)?start|start_dates?)$"), {"datum", "ganzzahlig"}),
    ("Trades", re.compile(r"^(n_)?trades$"), None),
)
OHNE_NUMERIK = {"text", "fall_neu", "fall_weg"}
TOR_KOPF = ["bereich", "fall", "funktion", "feld", "klasse", "art", "max_rel", "kipper", "urteil", "n_stellen",
            "n_vergleich", "stellen"]


def norm(n):
    return n.strip().lstrip("._").replace(".", "_")


def letzter_teil(feld):
    t = re.split(r"\$|@|\[\[|\[", feld)
    t = [x.rstrip("]") for x in t if x.rstrip("]")]
    return t[-1] if t else feld


def kipper(feld, art):
    lt = letzter_teil(feld)
    for name, rx, arten in KIPPER:
        if rx.match(lt) and (arten is None or art in arten):
            return name
    if art == "laenge" and re.search(r"\$trades(\$|\[|$)", feld):
        return "Trades"
    return ""


def lies_tsv(path):
    with open(path, encoding="utf-8", newline="") as fh:
        return list(csv.DictReader(fh, delimiter="\t", quoting=csv.QUOTE_NONE))


def lies_stellen(path, schritt):
    """-> (Name -> [Stellen], Anzahl Stellen des Schritts)"""
    je_name = collections.defaultdict(list)
    n = 0
    for r in lies_tsv(path):
        if schritt and r["schritt"] != schritt:
            continue
        n += 1
        for c in ("exporte", "r_intern", "py_intern"):
            for x in r.get(c, "").split(","):
                if x.strip():
                    je_name[norm(x)].append(r)
    return je_name, n


def funktionen(lab):
    if lab.startswith("(") and lab.endswith(")"):
        return []
    return [x for x in lab.split(",") if x.strip()]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("lauf")
    ap.add_argument("--ref", required=True)
    ap.add_argument("--schritt", choices=("2b", "2c"), default="")
    ap.add_argument("--numerik", default=os.path.join(REPO, "register", "numerik.tsv"))
    ap.add_argument("--out", default="")
    a = ap.parse_args(argv)
    lauf = os.path.abspath(a.lauf)
    abw_p, ber_p = os.path.join(lauf, "abweichungen.tsv"), os.path.join(lauf, "bericht.txt")
    for p in (abw_p, ber_p, a.numerik):
        if not os.path.isfile(p):
            print("tor: %s fehlt" % p, file=sys.stderr)
            return 2
    with open(ber_p, encoding="utf-8") as fh:
        kopf = fh.readline()
    m = re.match(r"Änderungsbilanz gegen Referenz (\S+) ", kopf)
    if not m or m.group(1) != a.ref:
        print("tor: %s nennt Referenz %s, nicht %s" % (ber_p, m.group(1) if m else "?", a.ref), file=sys.stderr)
        return 2
    try:
        je_name, n_stellen = lies_stellen(a.numerik, a.schritt)
        abw = lies_tsv(abw_p)
    except (OSError, KeyError, csv.Error) as e:
        print("tor: %s" % e, file=sys.stderr)
        return 2
    zeilen = []
    for z in abw:
        if z["klasse"] not in ("sichtbar", "diskret"):
            continue
        fs = funktionen(z["funktion"])
        treffer = {}
        for f in fs:
            for r in je_name.get(norm(f), ()):
                treffer[r["id"]] = r
        kp = kipper(z["feld"], z["art"]) if z["klasse"] == "diskret" else ""
        ids = sorted(treffer, key=lambda i: (i[0], int(re.sub(r"\D", "", i) or 0)))
        nv = sum(1 for i in ids if treffer[i]["art"] == "vergleich")
        zeilen.append({"bereich": z["bereich"], "fall": z["fall"], "funktion": z["funktion"], "feld": z["feld"],
                       "klasse": z["klasse"], "art": z["art"], "max_rel": z["max_rel"], "kipper": kp,
                       "urteil": "erklaert" if ids and z["art"] not in OHNE_NUMERIK else "BEFUND",
                       "n_stellen": len(ids), "n_vergleich": nv,
                       "stellen": ",".join(ids[:12]) + (",…" if len(ids) > 12 else "")})
    out = os.path.abspath(a.out) if a.out else lauf
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "tor.tsv"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\t".join(TOR_KOPF) + "\n")
        for z in zeilen:
            fh.write("\t".join(str(z[c]).replace("\t", " ") for c in TOR_KOPF) + "\n")
    urt = collections.Counter(z["urteil"] for z in zeilen)
    kip = collections.Counter((z["kipper"], z["urteil"]) for z in zeilen if z["kipper"])
    bef = collections.Counter((z["bereich"], z["funktion"]) for z in zeilen if z["urteil"] == "BEFUND")
    txt = ["Tor gegen Referenz %s (Lauf %s), Schritt %s: %d Stellen aus %s" % (
        a.ref, lauf, a.schritt or "alle", n_stellen, a.numerik),
        "Blätter sichtbar/diskret: %d; erklärt %d, BEFUND %d" % (len(zeilen), urt["erklaert"], urt["BEFUND"])]
    if kip:
        txt.append("Kipper: " + ", ".join("%s %s %d" % (k, u, n) for (k, u), n in sorted(kip.items())))
    if bef:
        txt.append("")
        txt.append("Befunde je Bereich und Funktion (Blätter):")
        for (b, f), n in sorted(bef.items()):
            txt.append("  %-24s %-50s %5d" % (b, f[:50], n))
    txt.append("")
    txt.append("Ergebnis: %s" % ("BEFUND" if urt["BEFUND"] else "OK"))
    with open(os.path.join(out, "tor.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(txt) + "\n")
    print("\n".join(txt))
    return 1 if urt["BEFUND"] else 0


if __name__ == "__main__":
    sys.exit(main())
