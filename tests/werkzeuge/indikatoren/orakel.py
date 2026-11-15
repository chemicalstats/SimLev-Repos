#!/usr/bin/env python3
# tests/werkzeuge/indikatoren/orakel.py – Orakelvergleich der Indikatorbibliothek (seit 1.6.6; Skizze
# p166/vor/ind §6 Nr. 9, Katalog p165 IND §7.4). Nur Entwicklung: TTR 0.24.4.1 (GPL) und TA-Lib 0.8.3 (BSD) werden nur
# aufgerufen, nichts übernommen; SimLev hängt von keinem ab.
#
#   R_LIBS=<R-Bibliothek mit SimLev> tests/werkzeuge/indikatoren/orakel.py --ttr <bibliothek mit TTR> \
#       --talib <python mit talib> [--out <ordner>]
#
# Ablauf: orakel.R erzeugt die Eingaben (fester Startwert, Hex) und rechnet die SimLev- und TTR-Ausdrücke aus
# faelle.tsv, orakel_talib.py die TA-Lib-Ausdrücke; verglichen wird je Fall und Orakel:
#   - NA-Stellen genau (NA und NaN gelten beide als fehlend);
#   - Werte relativ |a - b| <= toleranz * max(|a|, |b|) (Spalte toleranz; 0 = bitgleich ohne Vorzeichen der Null);
#   - Spalte abklingen = a: bei anderem Start erst ab dem k-ten Wert nach dem ersten gemeinsamen Wert, (1 - a)^k < 1e-13.
# Abweichungen, die die Spalte ausnahme mit einer Kennung aus ausnahmen.tsv erklärt, nennt der Bericht; sie zählen nicht.
# Ende 1, wenn ein Fall abweicht oder ein Schritt scheitert. Python 3.10 oder neuer, nur Standardbibliothek.
import argparse
import math
import os
import struct
import subprocess
import sys
import tempfile

HIER = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HIER, "..", "..", ".."))


def lies_tsv(p):
    zeilen = [z for z in open(p, encoding="utf-8").read().split("\n") if z and not z.startswith("#")]
    kopf = zeilen[0].split("\t")
    return [dict(zip(kopf, z.split("\t"))) for z in zeilen[1:]]


def lies_erg(p):
    out = {}
    for z in open(p, encoding="utf-8").read().split("\n"):
        if z:
            k, v = z.split("\t", 1)
            out[k] = v if v.startswith("FEHLER") else [struct.unpack(">d", bytes.fromhex(h))[0] for h in v.split(" ") if h]
    return out


def vergleiche(a, b, tol, abkl, tol_abs=0.0, na_frei=False):
    """(ok, Zahl verglichener Werte, größte relative Abweichung, erste Abweichung); seit 1.6.6: tol_abs = absolute
    Toleranz für Werte nahe 0 (gleich, wenn |a - b| <= tol_abs oder relativ <= tol), na_frei = NA nur auf einer Seite
    überspringen (Orakel mit anderem Anlauf, ohne Abklingen)"""
    if isinstance(a, str) or isinstance(b, str):
        return False, 0, math.nan, "Fehler: " + (a if isinstance(a, str) else b)
    if len(a) != len(b):
        return False, 0, math.nan, "Längen %d und %d" % (len(a), len(b))
    na_a = [math.isnan(v) for v in a]
    na_b = [math.isnan(v) for v in b]
    start = 0
    if abkl is not None:
        k = math.ceil(math.log(1e-13) / math.log(1 - abkl))
        erst = next((i for i in range(len(a)) if not na_a[i] and not na_b[i]), len(a))
        start = erst + k
    n, worst, first = 0, 0.0, None
    for i in range(start, len(a)):
        if abkl is None and not na_frei and na_a[i] != na_b[i]:
            return False, n, worst, "Zeile %d: NA nur in %s" % (i + 1, "SimLev" if na_a[i] else "Orakel")
        if na_a[i] or na_b[i]:
            continue
        d = abs(a[i] - b[i])
        s = max(abs(a[i]), abs(b[i]))
        rel = 0.0 if d == 0 else (d / s if s > 0 else math.inf)
        worst = max(worst, rel)
        n += 1
        if rel > tol and d > tol_abs and first is None:
            first = "Zeile %d: %r gegen %r (relativ %.3g)" % (i + 1, a[i], b[i], rel)
    return first is None, n, worst, first


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--ttr", required=True, help="R-Bibliothek mit TTR 0.24.4.1")
    ap.add_argument("--talib", required=True, help="Python mit ta-lib-python 0.8.3")
    ap.add_argument("--out", default=None)
    a = ap.parse_args(argv)
    os.environ["LC_ALL"] = "C.UTF-8"
    out = a.out or tempfile.mkdtemp(prefix="orakel_")
    os.makedirs(out, exist_ok=True)
    r = os.path.join(HIER, "orakel.R")
    for cmd in (["Rscript", r, "eingaben", out], ["Rscript", r, "simlev", out], ["Rscript", r, "ttr", out, a.ttr],
                [a.talib, "-I", os.path.join(HIER, "orakel_talib.py"), out]):
        p = subprocess.run(cmd, capture_output=True, text=True)
        if p.returncode:
            print("orakel: %s gescheitert:\n%s" % (" ".join(cmd[:3]), p.stdout + p.stderr))
            return 1
    faelle = lies_tsv(os.path.join(HIER, "faelle.tsv"))
    ausn = {z["kennung"]: z for z in lies_tsv(os.path.join(HIER, "ausnahmen.tsv"))}
    sl, orakel = lies_erg(os.path.join(out, "simlev.txt")), {"TTR": lies_erg(os.path.join(out, "ttr.txt")),
                                                            "TA-Lib": lies_erg(os.path.join(out, "talib.txt"))}
    bad = gut = 0
    print("%-16s %-7s %6s %10s  %s" % ("Fall", "Orakel", "Werte", "max. rel.", "Ergebnis"))
    for c in faelle:
        for name, spalte in (("TTR", "ttr"), ("TA-Lib", "talib")):
            if c[spalte] == "-":
                continue
            ab = None if c["abklingen"] in ("-", "na") else float(c["abklingen"])
            t_rel, _, t_abs = c["toleranz"].partition("/")   # seit 1.6.6: "rel/abs"
            ok, n, worst, first = vergleiche(sl[c["id"]], orakel[name][c["id"]], float(t_rel), ab,
                                             float(t_abs) if t_abs else 0.0, c["abklingen"] == "na")
            ken = [] if c["ausnahme"] == "-" else c["ausnahme"].split(",")
            for k in ken:
                if k not in ausn:
                    print("orakel: %s: Ausnahme %s fehlt in ausnahmen.tsv" % (c["id"], k))
                    return 1
            txt = "gleich" if ok else "ABWEICHUNG " + first
            if ken:
                txt += " (Ausnahmen %s)" % ", ".join(ken)
            print("%-16s %-7s %6d %10.2e  %s" % (c["id"], name, n, worst, txt))
            gut += ok
            bad += not ok
    print("Gesamt: %d Vergleiche gleich, %d abweichend (Ordner %s)" % (gut, bad, out))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
