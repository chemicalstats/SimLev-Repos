#!/usr/bin/env python3
"""Jedes Modul des Python-Pakets in einem eigenen, frischen Prozess importieren (Importzyklen zeigen sich nur, wenn ein
Modul als erstes geladen wird; Tests laden meist vorher andere Module und verdecken sie).

    importe_frisch.py <ordner mit dem Paket simlev> [--jobs N]

Module: python/simlev/*.py und python/simlev/_r/*.py ohne __init__ und __main__. Jeder Import läuft mit
sys.executable -I -B; Ende 1, wenn ein Import scheitert (letzte Zeile der Meldung je Modul). Nur Standardbibliothek.
"""
import argparse, concurrent.futures, os, subprocess, sys

sys.dont_write_bytecode = True


def module(wurzel):
    p = os.path.join(wurzel, "simlev")
    m = sorted(f[:-3] for f in os.listdir(p) if f.endswith(".py") and not f.startswith("__"))
    m += sorted("_r." + f[:-3] for f in os.listdir(os.path.join(p, "_r")) if f.endswith(".py") and not f.startswith("__"))
    return m


def importiere(wurzel, m):
    code = "import sys; sys.path.insert(0, %r); import simlev.%s" % (wurzel, m)
    r = subprocess.run([sys.executable, "-I", "-B", "-c", code], capture_output=True, text=True,
                       env=dict(os.environ, LC_ALL="C.UTF-8"))
    return m, r.returncode, (r.stderr.strip().split("\n") or [""])[-1]


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("wurzel"); ap.add_argument("--jobs", type=int, default=2)
    a = ap.parse_args(); w = os.path.abspath(a.wurzel); ms = module(w)
    with concurrent.futures.ThreadPoolExecutor(a.jobs) as ex:
        erg = list(ex.map(lambda m: importiere(w, m), ms))
    fehl = [(m, t) for m, rc, t in erg if rc]
    for m, t in fehl: print("FEHLER simlev.%s: %s" % (m, t))
    print("importe_frisch: %d Module, %d gescheitert" % (len(ms), len(fehl)))
    return 1 if fehl else 0


if __name__ == "__main__":
    sys.exit(main())
