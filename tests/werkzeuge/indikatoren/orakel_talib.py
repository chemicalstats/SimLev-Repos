# tests/werkzeuge/indikatoren/orakel_talib.py – Teil des Orakelvergleichs (seit 1.6.6; Aufruf über orakel.py)
# mit einem Python, das ta-lib-python 0.8.3 (TA-Lib C 0.8.3, BSD) hat. Nur Entwicklung, keine Abhängigkeit von SimLev.
#   <python mit talib> orakel_talib.py <ordner>   TA-Lib-Ausdrücke aus faelle.tsv -> <ordner>/talib.txt
import os
import struct
import sys

import numpy as np
import talib

d = sys.argv[1]
hier = os.path.dirname(os.path.abspath(__file__))
V = {}
for z in open(os.path.join(d, "eingaben.txt"), encoding="utf-8").read().split("\n"):
    if z:
        k, s = z.split("\t")
        V[k] = np.array([struct.unpack(">d", bytes.fromhex(h))[0] for h in s.split(" ")], dtype=np.float64)
out = []
kopf = None
for z in open(os.path.join(hier, "faelle.tsv"), encoding="utf-8").read().split("\n"):
    if not z or z.startswith("#"):
        continue
    t = z.split("\t")
    if kopf is None:
        kopf = t
        continue
    c = dict(zip(kopf, t))
    if c["talib"] == "-":
        continue
    try:
        r = eval(c["talib"], {"talib": talib, "np": np, "x": V[c["reihe"]], "y": V.get("q")})   # noqa: S307 (feste Fallliste)
        out.append(c["id"] + "\t" + " ".join(struct.pack(">d", float(v)).hex() for v in np.asarray(r, dtype=np.float64)))
    except Exception as e:   # noqa: BLE001
        out.append(c["id"] + "\tFEHLER: " + str(e))
open(os.path.join(d, "talib.txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")
