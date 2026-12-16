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


def korr_daten(n, k, rho=0.5, seed=1, zustand=0):
    """Kurse von k Anlagen mit gemeinsamem Faktor (Korrelation der Tagesrenditen rund rho, t-verteilte Stöße mit 5
    Freiheitsgraden) an n Handelstagen, dazu ``zustand`` Zustandsspalten Z1, Z2, ... (glatte Zufallspfade)."""
    import numpy as np
    import pandas as pd
    g = np.random.default_rng(seed)
    f = g.standard_t(5, n); e = g.standard_t(5, (n, k))
    r = 0.0003 + 0.008 * (np.sqrt(rho) * f[:, None] + np.sqrt(1.0 - rho) * e)
    df = pd.DataFrame({"date": pd.to_datetime(daten.werktage(n))})
    for j in range(k):
        df[f"A{j + 1}"] = 100.0 * np.exp(np.cumsum(r[:, j]))
    for j in range(zustand):
        df[f"Z{j + 1}"] = 2.0 + np.cumsum(g.normal(0.0, 0.05, n))
    return df


def fall(f):
    FAELLE.append(f); return f


def eingaben():
    with open(os.path.join(ORT, "eingaben.pkl"), "rb") as f:
        return pickle.load(f)


def garch_daten(n, k=2, seed=1, gjr=0.0):
    """Kurse von k Anlagen mit GARCH(1,1)-Schwankung (gemeinsamer Stoßanteil, Hebeleffekt ``gjr``) an n Handelstagen."""
    import numpy as np
    import pandas as pd
    g = np.random.default_rng(seed)
    z = g.standard_normal((n, k)); z[:, 1:] = 0.6 * z[:, :1] + 0.8 * z[:, 1:]
    h = np.full(k, 1e-4); e = np.zeros(k); r = np.zeros((n, k))
    for t in range(n):
        h = 2e-6 + (0.08 + gjr * (e < 0)) * e * e + 0.9 * h
        e = np.sqrt(h) * z[t]; r[t] = 0.0003 + e
    df = pd.DataFrame({"date": pd.to_datetime(daten.werktage(n))})
    for j in range(k):
        df[f"A{j + 1}"] = 100.0 * np.exp(np.cumsum(r[:, j]))
    return df


def ausfuehren():
    fehler = 0
    for f in FAELLE:
        try:
            f()
            print(f"{f.__name__}: ok", flush=True)
        except Exception:  # noqa: BLE001
            fehler += 1; print(f"{f.__name__}: FEHLER\n{traceback.format_exc()}", flush=True)
    sys.exit(1 if fehler else 0)
