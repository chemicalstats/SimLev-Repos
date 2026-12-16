"""Rahmen der reinen Fälle: ein Fall ruft Exporte genau eines Bereichs (Prüfung über register/exporte.tsv in lauf.py).
Aufruf eines Bereichs: python3 -I -B <BEREICH>.py <Ordner mit dem Paket simlev> <ordner mit eingaben.pkl>
Ende 1, wenn ein Fall mit einer Ausnahme endet (ein reiner Fall muss gültig aufrufen)."""
import os
import pickle
import sys
import traceback
import warnings

PAKET, ORT = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.abspath(PAKET))
sys.path.insert(1, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "faelle"))
warnings.simplefilter("ignore")
import simlev as s  # noqa: E402,F401
import daten  # noqa: E402,F401

FAELLE = []


def fall(f):
    FAELLE.append(f); return f


def eingaben():
    with open(os.path.join(ORT, "eingaben.pkl"), "rb") as f:
        return pickle.load(f)


def ausfuehren():
    fehler = 0
    for f in FAELLE:
        try:
            f()
            print(f"{f.__name__}: ok", flush=True)
        except Exception:  # noqa: BLE001
            fehler += 1; print(f"{f.__name__}: FEHLER\n{traceback.format_exc()}", flush=True)
    sys.exit(1 if fehler else 0)
