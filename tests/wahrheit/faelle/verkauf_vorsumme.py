"""Verkauf (SIM): Lesen der Lots bis zur Menge (sell_count, core/slk_sim_engine.h) braucht, dass Vorsummen der Summenregel
des Kerns (slc_acc) über positive Summanden später nicht merklich unter eine frühere fallen. Gegenrechnung
quellen/verkauf/vorsumme.cpp (gegen __float128), gebaut mit quellen/bau.sh aus core/."""
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein import AUS, WAHRHEIT, melde  # noqa: E402

bau = os.path.join(os.path.dirname(os.path.abspath(AUS)), "bau")
if not os.path.exists(os.path.join(bau, "vorsumme")):
    subprocess.run(["bash", os.path.join(WAHRHEIT, "quellen", "bau.sh"), os.path.join(WAHRHEIT, "..", "..", "core"), bau],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def felder(z):
    return dict(f.split("=", 1) for f in z.split("\t") if "=" in f)


aus = subprocess.run([os.path.join(bau, "vorsumme")], check=True, capture_output=True, text=True).stdout.splitlines()
zellen = [felder(z) for z in aus if z.startswith("vorsumme\t")]
for f in zellen:
    r, sr = float(f["rueckgang_max"]), float(f["schranke_rueckgang"])
    melde("SIM-VERKAUF-2", f"Rückgang der Vorsumme {f['art']}, n = {f['n']}", f["rueckgang_max"], f"≤ {sr:.3e}", r <= sr, "C")
    e, se = float(f["fehler_max"]), float(f["schranke_fehler"])
    melde("SIM-VERKAUF-3", f"Fehler der Vorsumme {f['art']}, n = {f['n']}", f["fehler_max"], f"≤ {se:.3e}", e <= se, "C")
g = felder([z for z in aus if z.startswith("gesamt\t")][0])
melde("SIM-VERKAUF-2", "Zellen (6 Folgenarten × 3 Längen)", len(zellen), 18, len(zellen) == 18, "C")
melde("SIM-VERKAUF-2", "Folgen über der Schranke", g["ueber_schranke"], "0", g["ueber_schranke"] == "0", "C")
