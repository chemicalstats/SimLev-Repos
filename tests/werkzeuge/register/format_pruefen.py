#!/usr/bin/env python3
"""Formatprüfung der Registerdateien register/*.tsv.

Je Datei: gültiges UTF-8, Zeilenende am Dateiende, jede Zeile mit so vielen Tabulator-Feldern wie die Kopfzeile,
keine Zeile beginnt mit einer Konfliktmarke (<<<<<<<, =======, >>>>>>>).
Aufruf: python3 -I -B tests/werkzeuge/register/format_pruefen.py --repo <pfad>
Ausgabe je Befund "datei:zeile: grund"; Rückgabe 1 bei Befunden, sonst 0.
"""
import argparse
import glob
import os
import sys

MARKEN = ("<<<<<<<", "=======", ">>>>>>>")


def pruefe(pfad, rel):
    befunde = []
    roh = open(pfad, "rb").read()
    try:
        text = roh.decode("utf-8")
    except UnicodeDecodeError as e:
        zeile = roh[:e.start].count(b"\n") + 1
        return ["%s:%d: kein gültiges UTF-8" % (rel, zeile)]
    if not text:
        return ["%s:1: Datei leer" % rel]
    if not text.endswith("\n"):
        befunde.append("%s:%d: kein Zeilenende am Dateiende" % (rel, text.count("\n") + 1))
    zeilen = text.split("\n")
    if zeilen[-1] == "":
        zeilen.pop()
    felder = zeilen[0].count("\t") + 1
    for nr, z in enumerate(zeilen, 1):
        if z.startswith(MARKEN):
            befunde.append("%s:%d: Konfliktmarke" % (rel, nr))
            continue
        n = z.count("\t") + 1
        if n != felder:
            befunde.append("%s:%d: %d Felder statt %d" % (rel, nr, n, felder))
    return befunde


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--repo", required=True)
    a = ap.parse_args()
    dateien = sorted(glob.glob(os.path.join(a.repo, "register", "*.tsv")))
    befunde = []
    for p in dateien:
        befunde += pruefe(p, os.path.relpath(p, a.repo))
    for b in befunde:
        print(b)
    print("%d Dateien geprüft, %d Befunde" % (len(dateien), len(befunde)))
    return 1 if befunde else 0


if __name__ == "__main__":
    sys.exit(main())
