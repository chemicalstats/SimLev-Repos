#!/usr/bin/env python3
"""tests/werkzeuge/numerik/pruefsumme.py – Prüfsummen der Ergebnisbits je Maschine (Kernvertrag 3.3).

    python3 tests/werkzeuge/numerik/pruefsumme.py --out DATEI [--ohne-faelle]
    python3 tests/werkzeuge/numerik/pruefsumme.py --vergleich DATEI_A DATEI_B

Ziel: gleiche Ergebnisbits auf x86-64 und ARM64 (und jeder IEEE-Maschine mit denselben Bauschaltern). Das Skript
rechnet mit dem Python-Paket dieses Repos (``python/`` mit an Ort und Stelle gebauter C-Erweiterung) und schreibt je
Zeile ``art``, ``name``, ``n`` und ``sha256``:

  elem    je Elementarfunktion des Kerns (``sl_exp`` … ``sl_hypot`` aus ``core/slc_gel_elem.h`` über
          ``simlev._ext.slc_elem1``/``slc_elem2``) die Ergebnisbits auf der festen Punktmenge von ``elem_punkte.py``
          (die Abnahmemengen, je gut 10^5 Punkte);
  fall    je Katalogfall der festen Auswahl FAELLE (Bereich, höchstens N Fälle in Dateireihenfolge) die Blätter wie
          in der Änderungsbilanz (``tests/werkzeuge/bilanz/abbild.py``);
  gesamt  über alle Zeilen einer Art.

Fehlende Werte gelten als ein Zustand: jedes NaN-Bitmuster (auch NA) zählt vor dem Hashen als dasselbe Muster, weil
Vorzeichen und Nutzlast eines neu entstehenden NaN je Prozessor verschieden sind. Kopfzeilen ``#`` nennen Maschine,
Betriebssystem, C-Bibliothek und Python. ``--vergleich``: Ende 1, wenn sich eine Zeile unterscheidet (Liste der
Unterschiede), wenn sich eine Funktion mit eigener Umsetzung (``EIGEN``, seit 1.7.0 alle 14) oder ein Fall
unterscheidet. Funktionen ohne eigene Umsetzung gäben an die libm des Systems weiter und dürften sich unterscheiden,
ebenso die Fälle, solange nicht alle Funktionen eigen sind (gemeldet, Ende 0).
"""
import argparse
import base64
import hashlib
import json
import os
import platform
import struct
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(ROOT, "tests", "werkzeuge", "bilanz"))
import elem_punkte as P  # noqa: E402

EINS = ["exp", "log", "log1p", "expm1", "sin", "cos", "tan", "atan", "asin", "tanh", "log10", "log2"]
ZWEI = ["pow", "hypot"]
EIGEN = set(EINS + ZWEI)   # eigene Umsetzung in core/slc_gel_elem.cpp (alle)
# feste Fallauswahl: (Bereich, höchstens so viele Fälle in Dateireihenfolge)
FAELLE = [("gleichlauf/engine", 6), ("gleichlauf/modelle", 6), ("gleichlauf/copula", 4), ("gleichlauf/statistik", 6),
          ("gleichlauf/entnahme", 4), ("gleichlauf/bootstrap", 3), ("gleichlauf/forschung", 4),
          ("gleichlauf/planung", 4), ("gleichlauf/indikatoren", 4), ("gleichlauf/slc", 6)]
NAN = np.float64(np.nan).tobytes()


def bits(a):
    a = np.ascontiguousarray(a, dtype="<f8").copy()
    a[np.isnan(a)] = np.frombuffer(NAN, "<f8")[0]
    return a.tobytes()


def ext():
    sys.path.insert(0, os.path.join(ROOT, "python"))
    from simlev import _ext
    return _ext


def elem_zeilen():
    e = ext()
    rows = []
    for k, f in enumerate(EINS):
        x = np.array(P.punkte(f), dtype=float)
        y = np.empty_like(x)
        e.slc_elem1(k, x, y)
        rows.append(("elem", f, len(x), hashlib.sha256(bits(y)).hexdigest()))
    for k, f in enumerate(ZWEI):
        xy = np.array(P.punkte(f), dtype=float)
        x, y = np.ascontiguousarray(xy[:, 0]), np.ascontiguousarray(xy[:, 1])
        z = np.empty_like(x)
        e.slc_elem2(k, x, y, z)
        rows.append(("elem", f, len(x), hashlib.sha256(bits(z)).hexdigest()))
    return rows


def blatt_bytes(b):
    """Blätter eines Falls als Bytes: Zahlen mit einem NaN-Muster, Texte wörtlich, Schlüssel sortiert."""
    h = hashlib.sha256()
    for k in sorted(b):
        typ, wert = b[k][0], b[k][1]
        h.update(k.encode() + b"\0" + str(typ).encode() + b"\0")
        if typ in ("num", "date") and isinstance(wert, str):
            h.update(bits(np.frombuffer(base64.b64decode(wert), "<f8")))
        else:
            h.update(json.dumps(wert, sort_keys=True, ensure_ascii=False).encode())
    return h.hexdigest()


def fall_zeilen():
    import abbild as AB
    r = AB.Rechner()
    rows = []
    for bereich, nmax in FAELLE:
        gruppe, name = bereich.split("/")
        datei = os.path.join(ROOT, "tests", gruppe, "faelle", name + ".jsonl.gz")
        n = 0
        for i, key, case, teile in AB.einheiten(r.fa, datei):
            if n >= nmax:
                break
            try:
                b, fn = r.rechne(case)
            except Exception as exc:  # noqa: BLE001
                b = {"error": ["txt", AB.bereinigen("Werkzeugfehler %s: %s" % (type(exc).__name__, exc))]}
            b.pop("stderr", None)   # Laufzeitangaben
            rows.append(("fall", "%s/%s" % (bereich, key), len(b), blatt_bytes(b)))
            n += 1
    return rows


def kopf():
    libc = " ".join(platform.libc_ver())
    return ["# SimLev-Prüfsummen", "# maschine %s" % platform.machine(), "# system %s" % platform.platform(),
            "# libc %s" % libc, "# python %s numpy %s" % (platform.python_version(), np.__version__)]


def schreiben(out, faelle):
    rows = elem_zeilen()
    if faelle:
        rows += fall_zeilen()
    for art in ("elem", "fall"):
        rs = [r for r in rows if r[0] == art]
        if rs:
            h = hashlib.sha256("".join(r[3] for r in rs).encode()).hexdigest()
            rows.append(("gesamt", art, len(rs), h))
    with open(out, "w", encoding="utf-8") as fh:
        fh.write("\n".join(kopf()) + "\n")
        fh.write("art\tname\tn\tsha256\n")
        for r in rows:
            fh.write("%s\t%s\t%d\t%s\n" % r)
    print("pruefsumme: %s (%d Zeilen: %d elem, %d fall)" % (out, len(rows), sum(r[0] == "elem" for r in rows),
                                                          sum(r[0] == "fall" for r in rows)))
    return 0


def lies(p):
    out, kopfz = {}, []
    for ln in open(p, encoding="utf-8"):
        if ln.startswith("#"):
            kopfz.append(ln.rstrip("\n"))
            continue
        t = ln.rstrip("\n").split("\t")
        if t[0] == "art":
            continue
        out[(t[0], t[1])] = (t[2], t[3])
    return out, kopfz


def vergleich(a, b):
    A, ka = lies(a)
    B, kb = lies(b)
    for x, y in zip(ka, kb):
        if x != y:
            print("Kopf: %s | %s" % (x, y))
    hart, weich = [], []
    for k in sorted(set(A) | set(B)):
        if A.get(k) != B.get(k):
            eigen = k[0] == "elem" and k[1] in EIGEN or k[0] == "fall" and EIGEN >= set(EINS + ZWEI)
            (hart if eigen else weich).append(k)
    for k in weich:
        print("anders (libm des Systems möglich): %s %s" % k)
    for k in hart:
        print("ANDERS: %s %s" % k)
    print("pruefsumme --vergleich: %d Zeilen, %d anders (davon %d mit libm des Systems möglich)"
          % (len(set(A) | set(B)), len(hart) + len(weich), len(weich)))
    return 1 if hart else 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--out", default=None)
    ap.add_argument("--ohne-faelle", action="store_true")
    ap.add_argument("--vergleich", nargs=2, default=None)
    a = ap.parse_args(argv)
    if a.vergleich:
        return vergleich(*a.vergleich)
    if not a.out:
        ap.error("--out oder --vergleich")
    return schreiben(a.out, not a.ohne_faelle)


if __name__ == "__main__":
    sys.exit(main())
