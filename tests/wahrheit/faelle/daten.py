"""Simulierte Kurse, in Python und R bitgleich erzeugt (daten.R): Park-Miller-Generator (16807 x mod 2^31 - 1, exakt in
double), gleichverteilte Tagesrenditen mit Mittel mu und Standardabweichung sd, Kurs = start * exp(kumulierte Summe)
(glibc-exp über math.exp in beiden Sprachen), Handelstage Mo-Fr ab 1925-01-05."""
import datetime
import math


def pm_folge(n, seed):
    """Start aus dem Startwert, die ersten 20 Werte verworfen."""
    x = math.fmod(float(seed) * 7919.0 + 1.0, 2147483647.0); u = []
    for _ in range(20):
        x = math.fmod(16807.0 * x, 2147483647.0)
    for _ in range(n):
        x = math.fmod(16807.0 * x, 2147483647.0); u.append(x / 2147483647.0)
    return u


def werktage(n, ab=datetime.date(1925, 1, 5)):
    out = []; d = ab
    while len(out) < n:
        if d.weekday() < 5: out.append(d)
        d += datetime.timedelta(days=1)
    return out


def kurse(n, seed, mu=3e-4, sd=0.01, start=100.0):
    u = pm_folge(n, seed); s = 0.0; p = []
    for ui in u:
        s = s + (mu + sd * math.sqrt(12.0) * (ui - 0.5)); p.append(start * math.exp(s))
    return p


def mkdaten(n, k, seed=1, mu=3e-4, sd=0.01):
    import pandas as pd
    df = pd.DataFrame({"date": pd.to_datetime(werktage(n))})
    for j in range(1, k + 1):
        df[f"A{j}"] = kurse(n, seed * 1000 + j, mu, sd)
    return df
