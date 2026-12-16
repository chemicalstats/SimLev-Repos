#!/usr/bin/env python3
"""Wahrheitsfälle ausführen: jeder Sollwert aus quellen.tsv wird in den genannten Sprachen gerechnet und gegen Soll und
Schranke geurteilt.

Aufruf (aus der Repo-Wurzel, LC_ALL=C.UTF-8):
  python3 -I -B tests/wahrheit/run.py --r-lib <R-Bibliothek mit SimLev> --python <Ordner mit dem Paket simlev>
                                      --aus <Ordner außerhalb des Repositorys> [--nur <Kennung oder Präfix> ...]
Ergebnis: <aus>/ergebnis.tsv (id, sprache, groesse, ist, soll, urteil), <aus>/laeufe.tsv (Fall, Sprache, Sekunden,
Rückgabewert), Protokolle je Fall. Rückgabewert 0, wenn jeder ausgewählte Sollwert in jeder genannten Sprache ein Urteil
hat; „verfehlt“ ist ein Ergebnis, kein Fehler des Laufs (die Liste geht an das Bereichspaket).
Sprachen: R (faelle/<fall>.R), Python (faelle/<fall>.py), C (faelle/<fall>.py, baut die Gegenrechnung aus core/ im
Ausgabeordner)."""
import argparse
import csv
import os
import subprocess
import sys
import time

HIER = os.path.dirname(os.path.abspath(__file__))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--r-lib", required=True); ap.add_argument("--python", required=True); ap.add_argument("--aus", required=True)
    ap.add_argument("--nur", nargs="*", default=[])
    a = ap.parse_args()
    aus = os.path.abspath(a.aus); os.makedirs(aus, exist_ok=True)
    if aus.startswith(os.path.dirname(os.path.dirname(HIER)) + os.sep):
        sys.exit("Ausgabeordner liegt im Repository")
    with open(os.path.join(HIER, "quellen.tsv"), encoding="utf-8") as f:
        zeilen = [z for z in csv.DictReader(f, delimiter="\t") if not a.nur or any(z["id"].startswith(n) for n in a.nur)]
    laeufe = {}
    for z in zeilen:
        for sp in z["sprachen"].split(","):
            laeufe.setdefault((z["fall"], sp), []).append(z["id"])
    erg = os.path.join(aus, "ergebnis.tsv")
    with open(erg, "w", encoding="utf-8") as f:
        f.write("id\tsprache\tgroesse\tist\tsoll\turteil\n")
    protokoll = []
    env = dict(os.environ, LC_ALL="C.UTF-8", WAHRHEIT_AUS=aus, WAHRHEIT_CORE=os.path.join(os.path.dirname(os.path.dirname(HIER)), "core"))
    for (fall, sp) in sorted(laeufe):
        if sp == "R":
            cmd = ["Rscript", os.path.join(HIER, "faelle", fall + ".R"), a.r_lib, erg]
        else:
            cmd = [sys.executable, "-I", "-B", os.path.join(HIER, "faelle", fall + ".py"), a.python, erg]
        t0 = time.time()
        with open(os.path.join(aus, f"{fall}.{sp}.log"), "w", encoding="utf-8") as log:
            rc = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, env=env, cwd=aus).returncode
        protokoll.append((fall, sp, round(time.time() - t0, 1), rc))
        print(f"{fall} {sp}: {protokoll[-1][2]} s, Rückgabe {rc}", flush=True)
    with open(os.path.join(aus, "laeufe.tsv"), "w", encoding="utf-8") as f:
        f.write("fall\tsprache\tsekunden\trueckgabe\n")
        for p in protokoll: f.write("\t".join(map(str, p)) + "\n")
    with open(erg, encoding="utf-8") as f:
        res = list(csv.DictReader(f, delimiter="\t"))
    hat = {(r["id"], r["sprache"]) for r in res}
    fehlt = sorted({(z["id"], sp) for z in zeilen for sp in z["sprachen"].split(",") if (z["id"], "R" if sp == "R" else ("Python" if sp == "Python" else "C")) not in hat})
    n_ok = sum(1 for r in res if r["urteil"] == "erfuellt"); n_v = sum(1 for r in res if r["urteil"] == "verfehlt")
    print(f"Sollwerte {len({z['id'] for z in zeilen})}, Urteile {len(res)}: erfüllt {n_ok}, verfehlt {n_v}; ohne Urteil {len(fehlt)}")
    for i, sp in fehlt: print("  ohne Urteil:", i, sp)
    sys.exit(1 if fehlt or any(p[3] != 0 for p in protokoll) else 0)


if __name__ == "__main__":
    main()
