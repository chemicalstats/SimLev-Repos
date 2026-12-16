"""GEL: eigene Elementarfunktionen (14 öffentliche slc_elem_*) gegen MPFR (korrekt gerundet, 53 Bit): Anteil nicht korrekt
gerundeter Ergebnisse je Funktion höchstens die feste glibc-2.39-Zahl aus soll/gel_glibc.tsv (Ziel 0). Gegenrechnung
quellen/elementar/m_elem14.cpp, gebaut mit quellen/bau.sh aus core/; 10^6 Werte je Funktion mit festem Startwert."""
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # mit -I fehlt der Skriptordner im Suchpfad
from gemein import AUS, WAHRHEIT, lies_soll, melde  # noqa: E402

bau = os.path.join(os.path.dirname(os.path.abspath(AUS)), "bau")
if not os.path.exists(os.path.join(bau, "m_elem14")):
    subprocess.run(["bash", os.path.join(WAHRHEIT, "quellen", "bau.sh"), os.path.join(WAHRHEIT, "..", "..", "core"), bau],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
soll = {z["funktion"]: z for z in lies_soll("gel_glibc.tsv")}
aus = subprocess.run([os.path.join(bau, "m_elem14"), "1000000"], check=True, capture_output=True, text=True).stdout.splitlines()
kopf = aus[0].split("\t"); ist = {}
for z in aus[1:]:
    f = dict(zip(kopf, z.split("\t"))); ist[f["funktion"]] = f
for fn, sz in soll.items():
    f = ist.get(fn)
    if f is None:
        melde("GEL-1", f"{fn}: nicht gemessen", "fehlt", sz["falsch_glibc_2.39"], False, "C"); continue
    melde("GEL-1", f"{fn} auf {f['bereich']}: falsch gerundet von {f['N']}", f["falsch_eigen"], f"≤ {sz['falsch_glibc_2.39']} (glibc 2.39), Ziel 0",
          int(f["falsch_eigen"]) <= int(sz["falsch_glibc_2.39"]) and f["N"] == sz["N"], "C")
melde("GEL-1", "gemessene Funktionen", len(ist), 14, len(ist) == 14 and set(ist) == set(soll), "C")
