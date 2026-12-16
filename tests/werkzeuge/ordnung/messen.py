#!/usr/bin/env python3
"""Zeitmessung am Nutzeraufruf nach der Messregel (Minimum je frischem Prozess, Rangtest mit Bestätigung).

    messen.py ab --sprache R|Python|Julia --a <baum> --b <baum> --fall <datei> --k 11 --aus <ordner>
    messen.py vergleich --aus <ordner> [--bestaetigung <ordner>] [--check]
    messen.py elementar --bin <m_elem14> --soll <tsv> --aus <ordner> [--n 1000000] [--check]

ab         misst abwechselnd A und B, je k frische Prozesse. Ein Prozess: Paket aus <baum> laden (R: <baum>/rlib,
           Python: <baum>/python, Julia: Projekt <baum>/julia mit Depot <baum>/jldepot), <fall> ausführen (definiert die
           Funktion f ohne Argumente), 1 s aufwärmen, 21 Messwerte (je Wert mittlere Zeit einer Schleife >= 0,25 s),
           Speicherspitze VmHWM. Ganze Messung unter flock auf SIMLEV_MESS_SPERRE (sonst
           $TMPDIR/simlev_mess.lock), Julia zusätzlich SIMLEV_JULIA_SPERRE, wenn gesetzt.
           Schreibt <aus>/{A,B}_<i>.txt (21 Werte in s) und <aus>/prozesse.tsv (seite, nr, minimum, median, vmhwm_kb, last).
vergleich  Einheit = Minimum der 21 Werte eines Prozesses. Mann-Whitney zweiseitig (exakt, ohne Bindungen), Verhältnis
           der Mediane der Minima B/A mit Spanne. Urteil: p >= 0,01 "kein belegter Unterschied"; p < 0,01 ohne Bestätigung
           "auffällig, Bestätigung nötig"; mit --bestaetigung und dort ebenfalls p < 0,01 in gleicher Richtung "belegt langsamer"
           bzw. "belegt schneller" (B gegen A). --check: Ende 1 bei "belegt langsamer". Schreibt <aus>/vergleich.tsv.
elementar  Anteil nicht korrekt gerundeter Ergebnisse der 14 eigenen Elementarfunktionen gegen MPFR (m_elem14 aus
           tests/wahrheit/quellen/bau.sh) und gegen die festen glibc-Vergleichszahlen in <soll> (Spalten funktion,
           anteil_glibc); --check: Ende 1, wenn eine eigene Funktion häufiger falsch rundet als die Vergleichszahl.
Nur Standardbibliothek.
"""
import argparse, fcntl, math, os, statistics as S, subprocess, sys
from functools import lru_cache

sys.dont_write_bytecode = True
BENCH = os.environ.get("SIMLEV_MESS_SPERRE") or os.path.join(os.environ.get("TMPDIR", "/tmp"), "simlev_mess.lock")
JULIA = os.environ.get("SIMLEV_JULIA", "julia")
SPERRE_JL = ["flock", os.environ["SIMLEV_JULIA_SPERRE"]] if os.environ.get("SIMLEV_JULIA_SPERRE") else []   # Julia-Sperre (wahlweise)

R_LAUF = r'''
a <- commandArgs(TRUE); .libPaths(c(a[1], .libPaths())); suppressMessages(library(SimLev)); source(a[2])
s0 <- Sys.time(); repeat { f(); if (as.numeric(Sys.time() - s0, units = "secs") >= 1) break }
v <- numeric(21)
for (i in 1:21) { m <- 0L; s0 <- Sys.time(); repeat { f(); m <- m + 1L; e <- as.numeric(Sys.time() - s0, units = "secs"); if (e >= 0.25) break }; v[i] <- e / m }
h <- sub("^VmHWM:\\s*([0-9]+).*", "\\1", grep("^VmHWM", readLines("/proc/self/status"), value = TRUE))
writeLines(c(sprintf("%.9e", v), paste("#VmHWM", h)), a[3])
'''
PY_LAUF = r'''
import sys, time, runpy
g = runpy.run_path(sys.argv[1]); f = g["f"]
s0 = time.perf_counter()
while time.perf_counter() - s0 < 1.0: f()
v = []
for _ in range(21):
    m = 0; s0 = time.perf_counter()
    while True:
        f(); m += 1; e = time.perf_counter() - s0
        if e >= 0.25: break
    v.append(e / m)
h = [l.split()[1] for l in open("/proc/self/status") if l.startswith("VmHWM")][0]
open(sys.argv[2], "w").write("".join("%.9e\n" % x for x in v) + "#VmHWM " + h + "\n")
'''
JL_LAUF = r'''
using SimLev
include(ARGS[1])
let s0 = time_ns(); while (time_ns() - s0) / 1e9 < 1.0; f(); end; end
v = zeros(21)
for i in 1:21
    local m = 0; local s0 = time_ns()
    while true
        f(); m += 1; e = (time_ns() - s0) / 1e9
        if e >= 0.25; v[i] = e / m; break; end
    end
end
h = split(first(filter(l -> startswith(l, "VmHWM"), readlines("/proc/self/status"))))[2]
open(ARGS[2], "w") do io; for x in v; println(io, x); end; println(io, "#VmHWM ", h); end
'''


def lauf(sprache, baum, fall, ziel, tmp):
    env = dict(os.environ, LC_ALL="C.UTF-8", TMPDIR=tmp)
    if sprache == "R":
        p = os.path.join(tmp, "lauf.R"); open(p, "w").write(R_LAUF)
        cmd = ["Rscript", p, os.path.join(baum, "rlib"), fall, ziel]
    elif sprache == "Python":
        p = os.path.join(tmp, "lauf.py"); open(p, "w").write(PY_LAUF)
        env["PYTHONPATH"] = os.path.join(baum, "python")
        cmd = [sys.executable, "-B", "-s", p, fall, ziel]
    else:
        p = os.path.join(tmp, "lauf.jl"); open(p, "w").write(JL_LAUF)
        env.update(JULIA_DEPOT_PATH=os.path.join(baum, "jldepot") + ":", JULIA_PKG_OFFLINE="true",
                   JULIA_MAX_NUM_PRECOMPILE_FILES="2")
        cmd = [*SPERRE_JL, JULIA, f"--project={os.path.join(baum, 'julia')}", p, fall, ziel]
    r = subprocess.run(cmd, env=env, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"Messprozess fehlgeschlagen ({sprache}, {baum}):\n{r.stderr[-2000:]}")


def lese(p):
    v, h = [], ""
    for z in open(p):
        if z.startswith("#VmHWM"): h = z.split()[1]
        elif z.strip(): v.append(float(z))
    return v, h


def ab(a):
    os.makedirs(a.aus, exist_ok=True); tmp = os.path.join(a.aus, "tmp"); os.makedirs(tmp, exist_ok=True)
    fall = os.path.abspath(a.fall)
    with open(BENCH, "a+") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        zeilen = ["seite\tnr\tminimum_s\tmedian_s\tvmhwm_kb\tlast"]
        for i in range(1, a.k + 1):
            for seite, baum in (("A", a.a), ("B", a.b)):
                z = os.path.join(a.aus, f"{seite}_{i}.txt")
                lauf(a.sprache, os.path.abspath(baum), fall, z, tmp)
                v, h = lese(z)
                last = open("/proc/loadavg").read().split()[0]
                zeilen.append(f"{seite}\t{i}\t{min(v):.9e}\t{S.median(v):.9e}\t{h}\t{last}")
        open(os.path.join(a.aus, "prozesse.tsv"), "w").write("\n".join(zeilen) + "\n")
    return 0


@lru_cache(None)
def _n(m, n, u):
    if u < 0: return 0
    if m == 0 or n == 0: return 1 if u == 0 else 0
    return _n(m - 1, n, u - n) + _n(m, n - 1, u)


def mw(a, b):
    m, n = len(a), len(b)
    u = sum((x > y) + 0.5 * (x == y) for x in a for y in b)
    lo = int(math.floor(min(u, m * n - u)))
    p = 2 * sum(_n(m, n, k) for k in range(lo + 1)) / math.comb(m + n, m)
    return min(1.0, p), u


def minima(o):
    A, B = [], []
    for z in open(os.path.join(o, "prozesse.tsv")).read().split("\n")[1:]:
        if z:
            s, _, mi, *_ = z.split("\t"); (A if s == "A" else B).append(float(mi))
    return A, B


def vergleich(a):
    A, B = minima(a.aus); p, u = mw(A, B)
    q = S.median(B) / S.median(A)
    erg = ["kennzahl\twert", f"k_A\t{len(A)}", f"k_B\t{len(B)}", f"median_min_A_ms\t{S.median(A)*1e3:.4f}",
           f"median_min_B_ms\t{S.median(B)*1e3:.4f}", f"verhaeltnis_B_A\t{q:.4f}",
           f"spanne_B_A\t{min(B)/max(A):.4f}..{max(B)/min(A):.4f}", f"p_mann_whitney\t{p:.3g}"]
    urteil = "kein belegter Unterschied"
    if p < 0.01:
        urteil = "auffällig, Bestätigung nötig"
        if a.bestaetigung:
            A2, B2 = minima(a.bestaetigung); p2, _ = mw(A2, B2); q2 = S.median(B2) / S.median(A2)
            erg.append(f"p_bestaetigung\t{p2:.3g}"); erg.append(f"verhaeltnis_bestaetigung\t{q2:.4f}")
            urteil = ("belegt langsamer" if q > 1 else "belegt schneller") if (p2 < 0.01 and (q2 > 1) == (q > 1)) else "nicht bestätigt"
    erg.append(f"urteil\t{urteil}")
    t = "\n".join(erg) + "\n"; print(t, end=""); open(os.path.join(a.aus, "vergleich.tsv"), "w").write(t)
    return 1 if (a.check and urteil == "belegt langsamer") else 0


def elementar(a):
    os.makedirs(a.aus, exist_ok=True)
    with open(BENCH, "a+") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        r = subprocess.run([a.bin, str(a.n), "zeit"], capture_output=True, text=True, check=True)
    open(os.path.join(a.aus, "elementar.tsv"), "w").write(r.stdout)
    soll = {}
    for z in open(a.soll).read().split("\n")[1:]:
        if z:
            f = z.split("\t"); soll[f[0]] = float(f[1])
    kopf, *zeilen = [z.split("\t") for z in r.stdout.strip().split("\n")]
    i_f, i_e = kopf.index("funktion"), kopf.index("anteil_eigen")
    schlecht = []
    for z in zeilen:
        st = "ok" if float(z[i_e]) <= soll[z[i_f]] else "schlechter als Vergleichszahl"
        if st != "ok": schlecht.append(z[i_f])
        print(f"{z[i_f]}\teigen {float(z[i_e]):.6f}\tsoll <= {soll[z[i_f]]:.6f}\t{st}")
    return 1 if (a.check and schlecht) else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sp = ap.add_subparsers(dest="cmd", required=True)
    x = sp.add_parser("ab"); x.add_argument("--sprache", required=True, choices=("R", "Python", "Julia"))
    x.add_argument("--a", required=True); x.add_argument("--b", required=True); x.add_argument("--fall", required=True)
    x.add_argument("--k", type=int, default=11); x.add_argument("--aus", required=True)
    v = sp.add_parser("vergleich"); v.add_argument("--aus", required=True); v.add_argument("--bestaetigung")
    v.add_argument("--check", action="store_true")
    e = sp.add_parser("elementar"); e.add_argument("--bin", required=True); e.add_argument("--soll", required=True)
    e.add_argument("--aus", required=True); e.add_argument("--n", type=int, default=1000000); e.add_argument("--check", action="store_true")
    a = ap.parse_args()
    return {"ab": ab, "vergleich": vergleich, "elementar": elementar}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
