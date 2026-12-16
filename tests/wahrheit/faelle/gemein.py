"""Gemeinsame Hilfen der Wahrheitsfälle (Python). Aufruf jedes Falls:
python3 -I -B <fall>.py <Ordner mit dem Paket simlev> <ergebnis.tsv>
Jede Zeile des Ergebnisses: id, sprache, groesse, ist, soll, urteil (erfuellt | verfehlt)."""
import hashlib
import math
import os
import sys
import warnings

PAKET, AUS = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.abspath(PAKET))
HIER = os.path.dirname(os.path.abspath(sys.argv[0]))
WAHRHEIT = os.path.dirname(HIER)
sys.path.insert(1, HIER)
warnings.simplefilter("ignore")
import simlev  # noqa: E402

if not os.path.abspath(simlev.__file__).startswith(os.path.abspath(PAKET)):
    raise SystemExit(f"simlev nicht aus {PAKET} geladen: {simlev.__file__}")


def melde(id_, groesse, ist, soll, ok, sprache="Python"):
    with open(AUS, "a", encoding="utf-8") as f:
        f.write("\t".join([id_, sprache, groesse, str(ist), str(soll), "erfuellt" if ok else "verfehlt"]) + "\n")


def zahl(x):
    if x is None or (isinstance(x, float) and math.isnan(x)):
        return "NA"
    return repr(float(x))


def _blatt(x):
    import numpy as np
    if x is None:
        return "NULL"
    if isinstance(x, (bool, np.bool_)):
        return str(int(x))
    if isinstance(x, (int, np.integer)):
        return str(int(x))
    if isinstance(x, (float, np.floating)):
        x = float(x)
        return "NaN" if math.isnan(x) else x.hex()
    return str(x)


def kanon(x, pfad=""):
    """Kanonischer Text aller Blätter eines Ergebnisses (Zahlen als Hexadezimal-Gleitkomma)."""
    import numpy as np
    import pandas as pd
    if isinstance(x, pd.DataFrame):
        out = []
        for c in x.columns:
            out += kanon(x[c], f"{pfad}/{c}")
        return out
    if isinstance(x, pd.Series):
        v = x.to_numpy()
        if np.issubdtype(v.dtype, np.datetime64):
            v = v.astype("datetime64[D]").astype("int64")
        return [f"{pfad}[{len(v)}]=" + ",".join(_blatt(e) for e in v.tolist())]
    if isinstance(x, np.ndarray):
        return [f"{pfad}[{'x'.join(map(str, x.shape))}]=" + ",".join(_blatt(e) for e in x.ravel().tolist())]
    if isinstance(x, dict):
        out = []
        for k in x:
            out += kanon(x[k], f"{pfad}/{k}")
        return out
    if isinstance(x, (list, tuple)):
        out = []
        for i, e in enumerate(x):
            out += kanon(e, f"{pfad}/{i + 1}")
        return out
    if hasattr(x, "__dict__") and not callable(x):
        return kanon(dict(vars(x)), pfad)
    return [f"{pfad}=" + _blatt(x)]


def fingerabdruck(x):
    return hashlib.md5(("\n".join(kanon(x)) + "\n").encode("utf-8")).hexdigest()


def lies_soll(datei):
    import csv
    with open(os.path.join(WAHRHEIT, "soll", datei), encoding="utf-8") as f:
        return list(csv.DictReader(f, delimiter="\t"))
