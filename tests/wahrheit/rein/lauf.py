#!/usr/bin/env python3
"""Bereichslauf der reinen Fälle (Python): je Bereich die Fälle aus <BEREICH>.py in einem eigenen Prozess gegen einen
Zählbau laufen lassen und die Ausführungen je Kernfunktion auswerten.

Aufruf (aus der Repo-Wurzel, LC_ALL=C.UTF-8):
  python3 -I -B tests/wahrheit/rein/lauf.py --kopie <Zählbau Python aus laufzaehler.py bauen> --aus <Ordner außerhalb>
                                           [--zu <vorhandener Bereichslauf>] [--nur-pruefen] [--bereiche ABH,AUS,...]
Schritte: (1) Reinheit: jeder Aufruf s.<name>( in <BEREICH>.py ist ein Export dieses Bereichs (register/exporte.tsv,
Sprache Python); (2) vorbereiten.py baut Eingaben anderer Bereiche (nicht gezählt); (3) je Bereich: Zähler leeren, Fälle
ausführen, .gcda/.gcno nach <aus>/gcda/<BEREICH>, laufzaehler.py auswerten nach <aus>/<BEREICH>/funktionen.tsv;
(4) mit --zu: <aus>/zusammen/<BEREICH>/funktionen.tsv = je Kernfunktion das Maximum aus beiden Läufen (Bereiche nur
eines Laufs unverändert), Eingabe für zuordnen.py --bereichslauf. --bereiche beschränkt Schritt (3) auf die genannten
Bereiche (Scheiben eines langen Laufs; die Reinheit wird immer für alle Dateien geprüft)."""
import argparse
import csv
import glob
import os
import re
import shutil
import subprocess
import sys

HIER = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(os.path.dirname(HIER)))


def bereiche():
    return sorted(os.path.basename(p)[:-3] for p in glob.glob(os.path.join(HIER, "*.py")) if re.fullmatch(r"[A-Z]{3}\.py", os.path.basename(p)))


def reinheit():
    with open(os.path.join(REPO, "register", "exporte.tsv"), encoding="utf-8") as f:
        ex = {z["name"]: z["bereich"] for z in csv.DictReader(f, delimiter="\t") if "Python" in z["sprachen"]}
    fehler = 0; n = 0
    for b in bereiche():
        t = open(os.path.join(HIER, b + ".py"), encoding="utf-8").read()
        n += len(re.findall(r"^@fall$", t, re.M))
        for nm in sorted(set(re.findall(r"\bs\.(\w+)\(", t))):
            if ex.get(nm) != b:
                fehler += 1; print(f"nicht rein: {b}.py ruft {nm} ({ex.get(nm, 'kein Export')})")
    print(f"reine Fälle: {n} in {len(bereiche())} Bereichen; Verstöße {fehler}")
    return fehler == 0


def gcda_leeren(build):
    for f in glob.glob(os.path.join(build, "**", "*.gcda"), recursive=True): os.remove(f)


def zusammen(alt, neu, ziel):
    for b in sorted(set(os.listdir(alt)) | {d for d in os.listdir(neu) if re.fullmatch(r"[A-Z]{3}", d)}):
        q = [os.path.join(d, b, "funktionen.tsv") for d in (alt, neu) if os.path.exists(os.path.join(d, b, "funktionen.tsv"))]
        if not q: continue
        zeilen = {}; kopf = None
        for p in q:
            with open(p, encoding="utf-8") as f:
                r = csv.DictReader(f, delimiter="\t"); kopf = r.fieldnames
                for z in r:
                    k = (z["datei"], z["anfang"], z["ende"], z["name"])
                    if k in zeilen:
                        for s in ("R", "Python", "Julia"): zeilen[k][s] = str(max(int(zeilen[k][s]), int(z[s])))
                    else: zeilen[k] = z
        os.makedirs(os.path.join(ziel, b), exist_ok=True)
        with open(os.path.join(ziel, b, "funktionen.tsv"), "w", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, fieldnames=kopf, delimiter="\t", lineterminator="\n"); w.writeheader()
            for k in sorted(zeilen): w.writerow(zeilen[k])


def main():
    ap = argparse.ArgumentParser(); ap.add_argument("--kopie"); ap.add_argument("--aus"); ap.add_argument("--zu"); ap.add_argument("--nur-pruefen", action="store_true")
    ap.add_argument("--bereiche", help="Komma-Liste der Bereiche für Schritt (3); ohne: alle")
    a = ap.parse_args()
    if not reinheit(): sys.exit(1)
    if a.nur_pruefen: return
    kopie, aus = os.path.abspath(a.kopie), os.path.abspath(a.aus); os.makedirs(aus, exist_ok=True)
    paket, build = os.path.join(kopie, "python"), os.path.join(kopie, "python", "build")
    env = dict(os.environ, LC_ALL="C.UTF-8")
    subprocess.run([sys.executable, "-I", "-B", os.path.join(HIER, "vorbereiten.py"), paket, aus], check=True, env=env)
    wahl = bereiche()
    if a.bereiche:
        wahl = [b.strip() for b in a.bereiche.split(",") if b.strip()]
        fremd = sorted(set(wahl) - set(bereiche()))
        if fremd: sys.exit(f"unbekannte Bereiche: {', '.join(fremd)}")
    for b in wahl:
        gcda_leeren(build)
        with open(os.path.join(aus, b + ".log"), "w", encoding="utf-8") as log:
            rc = subprocess.run([sys.executable, "-I", "-B", os.path.join(HIER, b + ".py"), paket, aus], stdout=log, stderr=subprocess.STDOUT, env=env).returncode
        if rc != 0: sys.exit(f"{b}: Fall mit Fehler (siehe {b}.log)")
        d = os.path.join(aus, "gcda", b); shutil.rmtree(d, ignore_errors=True)
        for f in glob.glob(os.path.join(build, "**", "*.gcda"), recursive=True):
            z = os.path.join(d, os.path.relpath(f, build)); os.makedirs(os.path.dirname(z), exist_ok=True)
            shutil.copy2(f, z); shutil.copy2(f[:-5] + ".gcno", z[:-5] + ".gcno")
        subprocess.run([sys.executable, "-I", "-B", os.path.join(REPO, "tests", "werkzeuge", "ordnung", "laufzaehler.py"), "auswerten",
                        "--repo", REPO, "--aus", os.path.join(aus, b), f"Python={d}"], check=True, env=env, stdout=subprocess.DEVNULL)
        print(f"{b}: ausgewertet", flush=True)
    gcda_leeren(build)
    if a.zu: zusammen(os.path.abspath(a.zu), aus, os.path.join(aus, "zusammen")); print("zusammengeführt nach", os.path.join(aus, "zusammen"))


if __name__ == "__main__":
    main()
