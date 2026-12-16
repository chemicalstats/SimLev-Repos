#!/usr/bin/env python3
"""tests/werkzeuge/numerik/elem_abnahme.py – Abnahme der eigenen Elementarfunktionen gegen Sollwerte (Kernvertrag 3.3).

    python3 tests/werkzeuge/numerik/elem_abnahme.py [--check] [--funktion F ...]
    python3 tests/werkzeuge/numerik/elem_abnahme.py --gross --arbeit ORDNER [--check] [--funktion F ...]
    python3 tests/werkzeuge/numerik/elem_abnahme.py --schreiben F --arbeit ORDNER

Rechnet die eigenen Umsetzungen ``slc_elem_*`` aus ``core/slc_gel_elem.cpp`` (über ``simlev._ext.slc_elem_eigen1``/``2``,
Python-Erweiterung dieses Repos, an Ort und Stelle gebaut) auf der festen Punktmenge von ``elem_punkte.py`` und
vergleicht mit den Sollwerten in ``tests/werkzeuge/numerik/elem_soll/<f>.soll.gz`` (Rmpfr, MPFR mit 200 Bit;
``elem_soll.R``). F: exp, log, log1p, expm1, sin, cos, tan, atan, asin, tanh, log10, log2, pow, hypot (Standard: alle).
Ausgabe je Funktion:

  - größter Fehler in Einheiten der letzten Stelle (ulp des Sollwerts; bei Zweierpotenzen die kleinere Einheit
    darunter, subnormal 2^-1074) und der Punkt dazu, Zahl der Punkte über 0,5 und über 1 ulp;
  - Anteil korrekt gerundeter Ergebnisse (gleich dem auf double gerundeten Sollwert, NaN = NaN, Vorzeichen der Null);
  - Monotonie: steigende Funktionen (exp, log, log1p, expm1, atan, asin, tanh, log10, log2) auf allen sortierten Punkten,
    sin und tan auf |x| <= pi/2, cos auf [-pi, 0] und [0, pi]; pow in x und in y und hypot in x auf Folgen
    aufeinanderfolgender Zahlen (ohne Sollwerte): Paare mit falscher Richtung;
  - Sonderwerte nach IEEE 754 und C99 Anhang F (±0, ±Inf, NaN, Über- und Unterlauf, subnormale Zahlen): alle gleich;
  - Gesetze, bitgleich: pow(x, -1) = 1/x, pow(x, 0,5) = sqrt(x), pow(x, 2) = x·x, pow(x, 1) = x, log2(2^k) = k,
    log10(10^k) = k (k <= 22), f(-x) = -f(x) (sin, tan, atan, asin, tanh) bzw. cos(-x) = cos(x),
    hypot(x, y) = hypot(y, x) = hypot(-x, y); bei exp und log zusätzlich exp(log(x)) an 100 000 Punkten (Abweichung
    von x in ulp, zum Vergleich mit der libm des Systems über ``math``);
  - ob die Funktion des Kerns (``sl_<f>`` aus ``core/slc_gel_elem.h``, ``slc_elem1``/``2``) die eigene Umsetzung ist
    (eingeschaltet: bitgleich auf der Punktmenge) oder an die libm des Systems weitergibt.

``--check``: Ende 1, wenn bei einer Funktion der größte Fehler über 1 ulp liegt, ein Sonderwert abweicht, die Monotonie
oder ein Gesetz verletzt ist. ``--gross``: die achtfache Punktmenge (``elem_punkte.py --gross``, 0,7 ... 1,1 · 10^6
Punkte je Funktion) mit Sollwerten, die zur Laufzeit mit Rscript und Rmpfr gerechnet und im Ordner ``--arbeit``
zwischengespeichert werden (dort nach SHA-256 der Punkte benannt; reproduzierbar, nicht im Repo). ``--schreiben``:
Solldatei neu rechnen (Rscript mit Rmpfr; Zwischendateien in ``--arbeit``).

Format der Solldatei (gzip): eine Kopfzeile ``SimLev-Sollwerte <f> n=<n> punkte=<sha256> …``, danach die n Sollwerte
hi (double, little endian) nach Byte-Ebenen (erst Byte 0 aller Werte, dann Byte 1, …) und n Ganzzahlen int16 (little
endian) q = round((Soll − hi)/ulp(hi) · 2^15). Braucht numpy und die gebaute Erweiterung; R nur für ``--schreiben``
und ``--gross``.
"""
import argparse
import gzip
import math
import os
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, HERE)
import elem_punkte as P  # noqa: E402

SOLL = os.path.join(HERE, "elem_soll")
EINS, ZWEI = P.EINS, P.ZWEI
ALLE = EINS + ZWEI
Q = 2 ** 15
INF, NAN = math.inf, math.nan
PIO2 = 1.5707963267948966
STEIGEND = ("exp", "log", "log1p", "expm1", "atan", "asin", "tanh", "log10", "log2")
UNGERADE = ("sin", "tan", "atan", "asin", "tanh")


def ext():
    sys.path.insert(0, os.path.join(ROOT, "python"))
    from simlev import _ext
    return _ext


def rechne(f, x, y=None, eigen=True):
    """eigen: slc_elem_<f>; sonst sl_<f> des Kerns."""
    e = ext()
    x = np.ascontiguousarray(x, dtype=float)
    out = np.empty_like(x)
    if f in ZWEI:
        (e.slc_elem_eigen2 if eigen else e.slc_elem2)(ZWEI.index(f), x, np.ascontiguousarray(y, dtype=float), out)
    else:
        (e.slc_elem_eigen1 if eigen else e.slc_elem1)(EINS.index(f), x, out)
    return out


def als_feld(f, xs):
    a = np.array(xs, dtype="<f8")
    return (np.ascontiguousarray(a[:, 0]), np.ascontiguousarray(a[:, 1])) if f in ZWEI else (a, None)


def soll_rechnen(f, xs, arbeit, name):
    """Sollwerte (hi, q) mit Rscript/Rmpfr; Zwischendateien in arbeit."""
    os.makedirs(arbeit, exist_ok=True)
    ein, aus = os.path.join(arbeit, "x_%s.bin" % name), os.path.join(arbeit, "soll_%s.bin" % name)
    if not os.path.exists(aus):
        np.array(xs, dtype="<f8").tofile(ein)
        r = subprocess.run(["Rscript", os.path.join(HERE, "elem_soll.R"), f, ein, aus + ".tmp"], capture_output=True,
                           text=True)
        if r.returncode != 0:
            raise SystemExit("elem_abnahme: Rscript für %s: %s" % (f, (r.stdout + r.stderr).strip()))
        os.replace(aus + ".tmp", aus)
        with open(aus + ".txt", "w", encoding="utf-8") as fh:
            fh.write(r.stdout.strip() + "\n")
    s = np.fromfile(aus, "<f8").reshape(-1, 2)
    kennung = open(aus + ".txt", encoding="utf-8").read().strip() if os.path.exists(aus + ".txt") else ""
    return s[:, 0].copy(), s[:, 1].copy(), kennung


def schreiben(f, arbeit):
    xs = P.punkte(f)
    hi, q, kennung = soll_rechnen(f, xs, arbeit, "%s_%s" % (f, P.sha(xs)[:16]))
    fin = np.isfinite(hi)
    q[~fin] = 0.0
    assert np.max(np.abs(q)) <= 0.5
    qi = np.round(q * Q).astype("<i2")
    kopf = ("SimLev-Sollwerte %s n=%d punkte=%s MPFR 200 Bit (%s) q=2^-15 ulp\n"
            % (f, len(xs), P.sha(xs), kennung)).encode()
    planes = hi.astype("<f8").view(np.uint8).reshape(-1, 8).T.copy().tobytes()
    os.makedirs(SOLL, exist_ok=True)
    ziel = os.path.join(SOLL, "%s.soll.gz" % f)
    with gzip.GzipFile(ziel, "wb", 9, mtime=0) as fh:
        fh.write(kopf + planes + qi.tobytes())
    print("elem_abnahme: %s geschrieben (%d Punkte, %d Byte)" % (ziel, len(xs), os.path.getsize(ziel)))
    return 0


def lies_soll(f, xs):
    raw = gzip.open(os.path.join(SOLL, "%s.soll.gz" % f), "rb").read()
    i = raw.index(b"\n")
    kopf = raw[:i].decode().split()
    n = int(kopf[2][2:])
    if n != len(xs) or kopf[3] != "punkte=" + P.sha(xs):
        raise SystemExit("elem_abnahme: Punktmenge von %s passt nicht zur Solldatei" % f)
    b = raw[i + 1:]
    hi = np.frombuffer(b[:8 * n], np.uint8).reshape(8, n).T.copy().view("<f8").reshape(-1)
    q = np.frombuffer(b[8 * n:10 * n], "<i2").astype(float) / Q
    return hi, q


def fehler(y, hi, q):
    """Fehler in ulp des Sollwerts; inf bei abweichendem Sonderwert."""
    m, e = np.frexp(np.abs(hi))
    u = np.ldexp(1.0, np.maximum(e - 53, -1074))
    u[hi == 0] = 2.0 ** -1074
    fin = np.isfinite(hi)
    ref_u = u.copy()
    halb = (m == 0.5) & (q * np.sign(hi) < 0) & (u > 2.0 ** -1074)
    ref_u[halb] /= 2
    err = np.zeros(len(y))
    with np.errstate(invalid="ignore", over="ignore"):
        err[fin] = np.abs((y[fin] - hi[fin]) / u[fin] - q[fin]) * (u[fin] / ref_u[fin])
    nf = np.where(~fin)[0]
    gleich = (np.isnan(hi[nf]) & np.isnan(y[nf])) | (hi[nf] == y[nf])
    err[nf[~gleich]] = np.inf
    err[np.isnan(y) & ~np.isnan(hi)] = np.inf
    err[(hi == 0) & (y == 0) & (np.signbit(hi) != np.signbit(y))] = np.inf
    return err


def sonderwerte(f):
    """(Argument(e), Soll) nach IEEE 754 und C99 Anhang F."""
    t = {
        "exp": [(0.0, 1.0), (-0.0, 1.0), (INF, INF), (-INF, 0.0), (NAN, NAN), (710.0, INF), (1e308, INF),
                (-746.0, 0.0), (-1e308, 0.0), (5e-324, 1.0), (-5e-324, 1.0)],
        "log": [(0.0, -INF), (-0.0, -INF), (INF, INF), (-INF, NAN), (NAN, NAN), (-1.0, NAN), (-5e-324, NAN),
                (1.0, 0.0)],
        "log1p": [(0.0, 0.0), (-0.0, -0.0), (INF, INF), (-INF, NAN), (NAN, NAN), (-1.0, -INF), (-2.0, NAN),
                  (5e-324, 5e-324), (-5e-324, -5e-324)],
        "expm1": [(0.0, 0.0), (-0.0, -0.0), (INF, INF), (-INF, -1.0), (NAN, NAN), (710.0, INF), (-800.0, -1.0),
                  (5e-324, 5e-324), (-5e-324, -5e-324)],
        "sin": [(0.0, 0.0), (-0.0, -0.0), (INF, NAN), (-INF, NAN), (NAN, NAN), (5e-324, 5e-324), (-5e-324, -5e-324)],
        "cos": [(0.0, 1.0), (-0.0, 1.0), (INF, NAN), (-INF, NAN), (NAN, NAN), (5e-324, 1.0)],
        "tan": [(0.0, 0.0), (-0.0, -0.0), (INF, NAN), (-INF, NAN), (NAN, NAN), (5e-324, 5e-324), (-5e-324, -5e-324)],
        "atan": [(0.0, 0.0), (-0.0, -0.0), (INF, PIO2), (-INF, -PIO2), (NAN, NAN), (5e-324, 5e-324),
                 (1e308, PIO2)],
        "asin": [(0.0, 0.0), (-0.0, -0.0), (1.0, PIO2), (-1.0, -PIO2), (1.0000000000000002, NAN), (-2.0, NAN),
                 (INF, NAN), (-INF, NAN), (NAN, NAN), (5e-324, 5e-324)],
        "tanh": [(0.0, 0.0), (-0.0, -0.0), (INF, 1.0), (-INF, -1.0), (NAN, NAN), (5e-324, 5e-324), (30.0, 1.0),
                 (-30.0, -1.0)],
        "log10": [(0.0, -INF), (-0.0, -INF), (INF, INF), (-INF, NAN), (NAN, NAN), (-1.0, NAN), (1.0, 0.0),
                  (1000.0, 3.0)],
        "log2": [(0.0, -INF), (-0.0, -INF), (INF, INF), (-INF, NAN), (NAN, NAN), (-1.0, NAN), (1.0, 0.0),
                 (5e-324, -1074.0)],
        "pow": [((x, 0.0), 1.0) for x in (NAN, 0.0, -0.0, INF, -INF, 2.0, -2.0)]
               + [((x, -0.0), 1.0) for x in (NAN, 2.0)]
               + [((1.0, y), 1.0) for y in (NAN, INF, -INF, 2.5, -3.0)]
               + [((NAN, 2.0), NAN), ((2.0, NAN), NAN), ((0.0, -3.0), INF), ((-0.0, -3.0), -INF),
                  ((0.0, -2.0), INF), ((-0.0, -2.0), INF), ((-0.0, -2.5), INF), ((0.0, -INF), INF),
                  ((-0.0, -INF), INF), ((0.0, 3.0), 0.0), ((-0.0, 3.0), -0.0), ((0.0, 2.0), 0.0),
                  ((-0.0, 2.0), 0.0), ((-0.0, 2.5), 0.0), ((-0.0, INF), 0.0), ((-1.0, INF), 1.0),
                  ((-1.0, -INF), 1.0), ((-2.0, 2.5), NAN), ((-0.5, 0.5), NAN), ((0.5, -INF), INF),
                  ((-0.5, -INF), INF), ((2.0, -INF), 0.0), ((-2.0, -INF), 0.0), ((0.5, INF), 0.0),
                  ((-0.5, INF), 0.0), ((2.0, INF), INF), ((-2.0, INF), INF), ((-INF, -3.0), -0.0),
                  ((-INF, -2.0), 0.0), ((-INF, -2.5), 0.0), ((-INF, 3.0), -INF), ((-INF, 2.0), INF),
                  ((-INF, 2.5), INF), ((INF, -2.0), 0.0), ((INF, 0.5), INF), ((10.0, 400.0), INF),
                  ((-10.0, 401.0), -INF), ((10.0, -400.0), 0.0), ((-10.0, -401.0), -0.0), ((2.0, -1074.0), 5e-324),
                  ((2.0, 1023.0), 2.0 ** 1023), ((-2.0, 3.0), -8.0), ((2.0, -1075.0), 0.0)],
        "hypot": [((INF, NAN), INF), ((NAN, INF), INF), ((-INF, NAN), INF), ((NAN, -INF), INF), ((NAN, 1.0), NAN),
                  ((3.0, 4.0), 5.0), ((-3.0, 0.0), 3.0), ((0.0, -0.0), 0.0), ((-0.0, -0.0), 0.0),
                  ((5e-324, 5e-324), 5e-324), ((1.7976931348623157e308, 1.7976931348623157e308), INF),
                  ((1e308, 1e308), 1.4142135623730951e308)],
    }
    return t[f]


def gleich_bits(a, b):
    if math.isnan(b):
        return math.isnan(a)
    return a == b and math.copysign(1, a) == math.copysign(1, b)


def falsch_gerichtet(x, y, richtung):
    """Paare aufeinanderfolgender (nach x sortierter) Punkte, deren Ergebnis gegen die Richtung (+1/-1) läuft."""
    o = np.argsort(x, kind="stable")
    xo, yo = x[o], y[o]
    ok = ~np.isnan(xo) & ~np.isnan(yo)
    xo, yo = xo[ok], yo[ok]
    with np.errstate(invalid="ignore"):
        return int(np.sum((np.diff(xo) > 0) & (richtung * np.diff(yo) < 0)))


def monotonie(f, x, y, gross):
    if f in ZWEI:
        return monotonie2(f, gross)
    if f in STEIGEND:
        return falsch_gerichtet(x, y, 1)
    if f in ("sin", "tan"):
        m = np.abs(x) <= PIO2
        return falsch_gerichtet(x[m], y[m], 1)
    m1, m2 = (x >= 0) & (x <= math.pi), (x <= 0) & (x >= -math.pi)
    return falsch_gerichtet(x[m1], y[m1], -1) + falsch_gerichtet(x[m2], y[m2], 1)


def monotonie2(f, gross):
    n = 4000 if gross else 500
    bad = 0
    if f == "pow":
        for yv in (-2.5, -1.0, -0.5, 0.3, 1.5, 3.0, 7.25):
            for x0 in (1e-300, 1e-5, 0.5, 1.0, 2.0, 1e10, 1e300):
                xs = np.array(P.folge(x0, n, n))
                bad += falsch_gerichtet(xs, rechne(f, xs, np.full(len(xs), yv)), 1 if yv > 0 else -1)
        for x0 in (0.5, 0.999999, 1.5, 1e10):
            for y0 in (-3.0, 0.3, 2.5, 100.0):
                ys = np.array(P.folge(y0, n, n))
                bad += falsch_gerichtet(ys, rechne(f, np.full(len(ys), x0), ys), 1 if x0 > 1 else -1)
    else:
        for yv in (0.0, 1e-300, 1.0, 1e300):
            for x0 in (1e-310, 1e-5, 1.0, 3.0, 1e200):
                xs = np.array(P.folge(x0, n, n))
                bad += falsch_gerichtet(xs, rechne(f, xs, np.full(len(xs), yv)), 1)
    return bad


def gleich_feld(a, b):
    return (a == b) & (np.signbit(a) == np.signbit(b)) | (np.isnan(a) & np.isnan(b))


def gesetze(f, x, y):
    """Liste (Name, Zahl der Verletzungen, Zahl der Fälle)."""
    out = []
    if f == "pow":
        xs = np.unique(np.abs(x[np.isfinite(x) & (x != 0)]))
        neg = -xs
        for name, yv, soll in (("pow(x, -1) = 1/x", -1.0, lambda v: 1 / v), ("pow(x, 2) = x x", 2.0, lambda v: v * v),
                               ("pow(x, 1) = x", 1.0, lambda v: v)):
            for v in (xs, neg):
                with np.errstate(over="ignore", divide="ignore"):
                    out.append((name, int(np.sum(~gleich_feld(rechne(f, v, np.full(len(v), yv)), soll(v)))), len(v)))
        out.append(("pow(x, 0,5) = sqrt(x)", int(np.sum(~gleich_feld(rechne(f, xs, np.full(len(xs), 0.5)),
                                                                     np.sqrt(xs)))), len(xs)))
    elif f == "hypot":
        a, b = x[np.isfinite(x) & np.isfinite(y)], y[np.isfinite(x) & np.isfinite(y)]
        h = rechne(f, a, b)
        out.append(("hypot(x, y) = hypot(y, x)", int(np.sum(~gleich_feld(h, rechne(f, b, a)))), len(a)))
        out.append(("hypot(x, y) = hypot(-x, y)", int(np.sum(~gleich_feld(h, rechne(f, -a, b)))), len(a)))
    elif f == "log2":
        k = np.arange(-1074, 1024, dtype=float)
        out.append(("log2(2^k) = k", int(np.sum(rechne(f, np.ldexp(1.0, k.astype(int))) != k)), len(k)))
    elif f == "log10":
        k = np.arange(0, 23, dtype=float)
        out.append(("log10(10^k) = k", int(np.sum(rechne(f, np.array([10.0 ** int(v) for v in k])) != k)), len(k)))
    if f in UNGERADE or f == "cos":
        v = np.unique(np.abs(x[np.isfinite(x)]))
        a, b = rechne(f, v), rechne(f, -v)
        if f == "cos":
            out.append(("cos(-x) = cos(x)", int(np.sum(~gleich_feld(a, b))), len(v)))
        else:
            out.append(("%s(-x) = -%s(x)" % (f, f), int(np.sum(~gleich_feld(-a, b))), len(v)))
    return out


def pruefe(f, gross, arbeit):
    xs = P.punkte(f, gross)
    x, y2 = als_feld(f, xs)
    if gross:
        hi, q, _ = soll_rechnen(f, xs, arbeit, "%s_%s" % (f, P.sha(xs)[:16]))
    else:
        hi, q = lies_soll(f, xs)
    y = rechne(f, x, y2)
    err = fehler(y, hi, q)
    i = int(np.argmax(err))
    kr = float(np.mean(gleich_feld(y, hi)))
    mono = monotonie(f, x, y, gross)
    sw = sonderwerte(f)
    sw_bad = []
    for a, b in sw:
        c = float(rechne(f, np.array([a[0]]), np.array([a[1]]))[0] if f in ZWEI else rechne(f, np.array([a]))[0])
        if not gleich_bits(c, b):
            sw_bad.append((a, b, c))
    ges = gesetze(f, x, y2)
    ges_bad = [g for g in ges if g[1]]
    kern = rechne(f, x, y2, eigen=False)
    ein = bool(np.all(gleich_feld(kern, y)))
    pkt = "(%r, %r)" % (x[i], y2[i]) if f in ZWEI else "%r" % x[i]
    print("%s: %d Punkte; größter Fehler %.4f ulp bei x = %s (Ergebnis %r, Soll %r); über 0,5 ulp %d, über 1 ulp %d; "
          "korrekt gerundet %.6f; Monotonie verletzt %d; Sonderwerte %d/%d gleich; Gesetze %d/%d; eingeschaltet %s"
          % (f, len(x), err[i], pkt, y[i], hi[i], int(np.sum(err > 0.5)), int(np.sum(err > 1)), kr, mono,
             len(sw) - len(sw_bad), len(sw), len(ges) - len(ges_bad), len(ges), "ja" if ein else "nein"))
    for a, b, c in sw_bad:
        print("  Sonderwert %s%r = %r, Soll %r" % (f, a if f in ZWEI else (a,), c, b))
    for g in ges_bad:
        print("  Gesetz %s: %d von %d verletzt" % g)
    return err[i] <= 1 and not sw_bad and mono == 0 and not ges_bad


def exp_log_probe():
    g = P.SplitMix(0x5eed3000)
    xs = np.array([P.exponent_punkt(g, g.below(2001) - 1000) for _ in range(100000)])
    y = rechne("exp", rechne("log", xs))
    ys = np.array([math.exp(math.log(v)) for v in xs])
    u = np.ldexp(1.0, np.frexp(xs)[1] - 53)
    a, b = np.abs(y - xs) / u, np.abs(ys - xs) / u
    print("exp(log(x)) an %d Punkten: Abweichung von x größte %.1f, mittlere %.2f ulp (libm des Systems %.1f, %.2f)"
          % (len(xs), a.max(), a.mean(), b.max(), b.mean()))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--funktion", nargs="*", default=ALLE)
    ap.add_argument("--gross", action="store_true")
    ap.add_argument("--schreiben", default=None)
    ap.add_argument("--arbeit", default=None)
    a = ap.parse_args(argv)
    if a.schreiben:
        if not a.arbeit:
            ap.error("--schreiben braucht --arbeit")
        return schreiben(a.schreiben, a.arbeit)
    if a.gross and not a.arbeit:
        ap.error("--gross braucht --arbeit")
    unbekannt = [f for f in a.funktion if f not in ALLE]
    if unbekannt:
        ap.error("unbekannte Funktion: %s" % " ".join(unbekannt))
    ok = all([pruefe(f, a.gross, a.arbeit) for f in a.funktion])
    if set(a.funktion) >= {"exp", "log"}:
        exp_log_probe()
    print("elem_abnahme: %s" % ("bestanden" if ok else "NICHT bestanden"))
    return 0 if ok or not a.check else 1


if __name__ == "__main__":
    sys.exit(main())
