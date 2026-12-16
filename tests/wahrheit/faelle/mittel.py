"""Mittel und Varianz (GNU): Mittel, Varianz, Summe des Kerns (slc_mean, slc_var aus core/slk_gnu_la.h) gegen __float128.
Gegenrechnungen quellen/summe/r1b_mittel.cpp und r1_summe.cpp, gebaut mit quellen/bau.sh aus core/ (Weg „regel“ = Kern)."""
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein import AUS, WAHRHEIT, melde  # noqa: E402

bau = os.path.join(os.path.dirname(os.path.abspath(AUS)), "bau")
if not os.path.exists(os.path.join(bau, "r1_summe")):
    subprocess.run(["bash", os.path.join(WAHRHEIT, "quellen", "bau.sh"), os.path.join(WAHRHEIT, "..", "..", "core"), bau],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def felder(z):
    return dict(f.split("=", 1) for f in z.split("\t") if "=" in f)


m = subprocess.run([os.path.join(bau, "r1b_mittel")], check=True, capture_output=True, text=True).stdout.splitlines()
s = subprocess.run([os.path.join(bau, "r1_summe")], check=True, capture_output=True, text=True).stdout.splitlines()
laeufe = falsch = 0
for z in m:
    if z.startswith("mittel\t"):
        f = felder(z); laeufe += int(f["laeufe"]); falsch += int(f["nicht_korrekt_gerundet_regel"])
melde("GNU-MITTEL-1", "Mittel nicht korrekt gerundet (Renditen, Kurse, Auslöschung 1e8; n 20 bis 25 200)", f"{falsch}/{laeufe}", "0/133800", falsch == 0 and laeufe == 133800, "C")
for z in m:
    if z.startswith("konstant\t"):
        f = felder(z); melde("GNU-MITTEL-2", "Mittel konstanter Folgen ungleich der Konstante", f"{f['ungleich_c_regel']}/{f['faelle']}", "0/33000",
                             f["ungleich_c_regel"] == "0" and f["faelle"] == "33000", "C")
    if z.startswith("mittel_in_min_max\t"):
        f = felder(z); melde("GNU-MITTEL-3", "Mittel außerhalb [min, max]", f"{f['ausserhalb_regel']}/{f['faelle']}", "0", f["ausserhalb_regel"] == "0", "C")
zellen = [z for z in s if z.startswith("varianz_pegel\t")]
for z in zellen:
    f = felder(z); e = float(f["maxfehler_regel"])
    melde("GNU-MITTEL-4", f"Varianz Pegel {f['pegel']}, n = {f['n']}: größter relativer Fehler", f["maxfehler_regel"], "≤ 2,5e-16", e <= 2.5e-16, "C")
melde("GNU-MITTEL-4", "Pegelzellen", len(zellen), 12, len(zellen) == 12, "C")
for z in s:
    if z.startswith("sonder\tueberlauf\t"):
        f = felder(z)
        melde("GNU-MITTEL-5", "Varianz bei Überlauf der Summe", f["var_regel"], "inf", f["var_regel"] == "inf", "C")
        mw = float(f["mittel_regel"]); melde("GNU-MITTEL-5", "Mittel bei Überlauf der Summe (Weg Σ x/n)", f["mittel_regel"], "endlich", mw == mw and abs(mw) != float("inf"), "C")
