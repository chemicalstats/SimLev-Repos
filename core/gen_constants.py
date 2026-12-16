#!/usr/bin/env python3
"""core/gen_constants.py – Konstanten der C-Bibliothek slc (SimLev core).

Erzeugt ``core/slc_constants.h``. Alle Werte werden hier selbst hergeleitet, nur mit der
Python-Standardbibliothek (``fractions``, ``decimal``); es gibt keine übernommenen
Koeffiziententabellen.

Aufruf::

    python3 core/gen_constants.py            # schreibt core/slc_constants.h
    python3 core/gen_constants.py --check    # Ende 1, wenn die Datei abweicht

Hergeleitet werden:

* mathematische Konstanten (pi nach Machin, sqrt(2 pi), ln sqrt(2 pi), ln 2, 1/sqrt(2), ...);
* Bernoulli-Zahlen B_2 ... B_16 exakt als Brüche (Rekursion sum_{k=0}^{m} C(m+1, k) B_k = 0,
  DLMF 24.5.3) und daraus die Glieder der Stirling-Reihe B_2k / (2k (2k-1)) (DLMF 5.11.1);
* die Euler-Mascheroni-Konstante und zeta(k) - 1 (k = 2 ... 30) über die Euler-Maclaurin-Formel
  (DLMF 2.10.1) mit den eigenen Bernoulli-Zahlen; Probe gegen zeta(2) = pi^2/6, zeta(4) = pi^4/90;
* die Glieder der Reihe ln Gamma(2 + e) = (1 - gamma) e + sum_{k>=2} (-1)^k (zeta(k) - 1) e^k / k
  (DLMF 5.7.3 mit ln Gamma(2 + e) = ln Gamma(1 + e) + ln(1 + e));
* Stützwerte der Normalverteilung an x_j = j/8 (j = 0 ... 40): phi(x_j), D(x_j) = Phi(x_j) - 1/2
  und Q(x_j) = 1 - Phi(x_j), über Phi(x) - 1/2 = phi(x) sum x^(2n+1) / (1 3 ... (2n+1))
  (DLMF 7.6.2 mit z = x / sqrt 2); je Wert als Paar hi + lo (hi = gerundeter Wert, lo = Rest);
* Stützwerte von erfc an z_j = j/8 (j = 0 ... 28) über DLMF 7.6.2 und (2/sqrt pi) e^(-z_j^2);
* die ersten Glieder der Umkehrreihe von Phi um 1/2 (Startwert von qnorm) per Reihenumkehr
  mit Brüchen aus Phi(x) - 1/2 = phi(0) sum (-1)^n x^(2n+1) / (2^n n! (2n+1)) (DLMF 7.6.1);
* rationale Näherungen für qnorm in drei Zonen, selbst angepasst an die eigene Referenz
  (kleinste Quadrate im relativen Fehler nach Sanathanan/Koerner 1963, Umgewichtung nach
  Lawson 1961; Einzelheiten bei ``qnorm_fits``), dazu sqrt(2 pi) als hi + lo und geteilt;
* Elementarfunktionen exp und log (Verfahren nach Tang 1989, 1990; ``core/slc_gel_elem.cpp``): Tabellen
  2^(j/128) (j = 0 ... 127) als hi + lo, ln(1 + j/128) (j = 0 ... 128) und ln 2 als hi (Vielfaches von 2^-42,
  damit m ln 2 + ln F exakt bleibt) + lo, ln(2)/128 als L1 (Vielfaches von 2^-42, k L1 exakt für |k| < 2^18) + L2,
  1/(1 + j/128), 128/ln 2, die Glieder der Reihen exp(r) - 1 = sum r^k/k!, ln(1 + u) = sum (-1)^(k+1) u^k/k und
  ln(1 + f) = sum U^(2k+1)/((2k+1) 4^k) mit U = 2f/(2 + f) als Brüche, und die Grenzen von exp: größtes x mit endlichem Ergebnis (exp(x) unter
  2^1024 - 2^970, Mitte zwischen größter Zahl und 2^1024) und kleinstes x mit Ergebnis ungleich 0 (exp(x) über 2^-1075);
* die übrigen Elementarfunktionen (``core/slc_gel_elem.cpp``): pi/2 als hi + lo; die Glieder 1/k! von expm1 (k <= 10);
  1/ln 2 und 1/ln 10 als ein Wert und als hi (29 Bit) + lo, log10 2 als hi (Vielfaches von 2^-42) + lo, Tabellen
  log2(1 + j/128) und log10(1 + j/128) (hi Vielfaches von 2^-42); für sin, cos, tan 64/pi, pi/64 in drei Teilen
  (33 + 33 + 53 Bit, Cody, Waite 1980) und als hi + lo, die Bits von 2/pi in 40 Teilen zu 32 Bit (Payne, Hanek 1983;
  pi nach Machin mit 450 Stellen, Probe gegen Euler pi/4 = atan(1/2) + atan(1/3)), die Taylor-Glieder von sin und
  cos und die Tabelle sin, cos(i pi/64) (i < 32, je hi + lo); die Glieder (-1)^k/(2k+1) von atan und die Tabelle
  atan(c) für die Zahlen c mit 6 gültigen Bits in [1/8, 256] (über atan x = 2 atan(x/(1 + sqrt(1 + x^2))) und die
  Reihe; über 1 als pi/2 - atan(1/c)); die Glieder (2k)!/(4^k (k!)^2 (2k+1)) von asin und die Taylor-Glieder von asin
  um j/64 (j = 4 ... 48, bis h^12) aus der Differentialgleichung (1 - x^2) g' = x g für g = asin' mit Probe gegen
  asin(c ± 1/128) (je A1 zusätzlich nach Veltkamp geteilt);
* das Inkrement von SplitMix64: die ungerade Zahl nächst 2^64 / goldener Schnitt
  (Steele, Lea, Flood 2014, Abschnitt 3);
* das Sprungpolynom von xoshiro256 für 2^128 Schritte: Minimalpolynom P der linearen
  Zustandsabbildung über GF(2) per Berlekamp-Massey (Massey 1969) aus einer Bitfolge der Abbildung,
  dann x^(2^128) mod P durch 128-maliges Quadrieren; Probe gegen den von Blackman und Vigna
  (2021) veröffentlichten Wert und Probe des Verfahrens mit kleinen Sprungweiten gegen Schritt
  für Schritt.

Ausgabe: Dezimalzahlen mit 21 gültigen Ziffern (eindeutig rückführbar auf den double-Wert;
``--check`` prüft auch das) und im Kommentar als Hex-Gleitkommazahl.
"""
from __future__ import annotations

import argparse
import math
import os
import struct
import sys
from decimal import Decimal, getcontext, localcontext
from fractions import Fraction

getcontext().prec = 60
D = Decimal

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "slc_constants.h")

M64 = (1 << 64) - 1


# ── Grundkonstanten ─────────────────────────────────────────────────────────

def atan_inv(n: int) -> Decimal:
    """atan(1/n) über die Reihe sum (-1)^k / ((2k+1) n^(2k+1))."""
    x = D(1) / n
    x2 = x * x
    term = x
    s = D(0)
    k = 0
    eps = D(10) ** (-(getcontext().prec + 5))
    while abs(term) > eps:
        s += term / (2 * k + 1) * (1 if k % 2 == 0 else -1)
        term *= x2
        k += 1
    return s


PI = 16 * atan_inv(5) - 4 * atan_inv(239)          # Machin (1706)
LN2 = D(2).ln()
SQRT2 = D(2).sqrt()
SQRT2PI = (2 * PI).sqrt()
LNSQRT2PI = (2 * PI).ln() / 2
SQRTPI = PI.sqrt()


def bernoulli(nmax: int) -> list[Fraction]:
    """B_0 ... B_nmax (B_1 = -1/2) aus sum_{k=0}^{m} C(m+1, k) B_k = 0."""
    B = [Fraction(0)] * (nmax + 1)
    B[0] = Fraction(1)
    for m in range(1, nmax + 1):
        s = Fraction(0)
        for k in range(m):
            s += math.comb(m + 1, k) * B[k]
        B[m] = -s / (m + 1)
    return B


BERN = bernoulli(60)


def frac_to_dec(f: Fraction) -> Decimal:
    return D(f.numerator) / D(f.denominator)


def euler_gamma() -> Decimal:
    """gamma = H_N - ln N - 1/(2N) + sum_k B_2k / (2k N^2k) (Euler-Maclaurin)."""
    N = 200
    h = sum(D(1) / n for n in range(1, N + 1))
    g = h - D(N).ln() - D(1) / (2 * N)
    for k in range(1, 25):
        g += frac_to_dec(BERN[2 * k]) / (2 * k * D(N) ** (2 * k))
    return g


def zeta_minus_1(k: int) -> Decimal:
    """zeta(k) - 1 = sum_{n=2}^{N-1} n^-k + Euler-Maclaurin-Rest ab N."""
    N = 30
    s = sum(D(n) ** (-k) for n in range(2, N))
    s += D(N) ** (1 - k) / (k - 1) + D(N) ** (-k) / 2
    for j in range(1, 25):
        # (k)_{2j-1} = k (k+1) ... (k+2j-2)
        poch = 1
        for i in range(2 * j - 1):
            poch *= (k + i)
        s += frac_to_dec(BERN[2 * j]) / math.factorial(2 * j) * poch * D(N) ** (-k - 2 * j + 1)
    return s


GAMMA = euler_gamma()


# ── Normalverteilung und erfc ───────────────────────────────────────────────

def phi_dec(x: Decimal) -> Decimal:
    return (-(x * x) / 2).exp() / SQRT2PI


def Dnorm_half(x: Decimal) -> Decimal:
    """Phi(x) - 1/2 = phi(x) sum_{n>=0} x^(2n+1) / (1 3 ... (2n+1))  (DLMF 7.6.2, z = x/sqrt 2)."""
    s = D(0)
    term = x
    n = 0
    eps = D(10) ** (-(getcontext().prec + 5))
    while abs(term) > eps * abs(s) or n < 3:
        s += term
        n += 1
        term = term * x * x / (2 * n + 1)
    return phi_dec(x) * s


def erf_dec(z: Decimal) -> Decimal:
    """erf z = (2/sqrt pi) e^(-z^2) sum 2^n z^(2n+1) / (1 3 ... (2n+1))  (DLMF 7.6.2)."""
    s = D(0)
    term = z
    n = 0
    eps = D(10) ** (-(getcontext().prec + 5))
    while abs(term) > eps * abs(s) or n < 3:
        s += term
        n += 1
        term = term * 2 * z * z / (2 * n + 1)
    return 2 / SQRTPI * (-(z * z)).exp() * s


def inverse_series_coeffs(nterms: int) -> list[Fraction]:
    """Umkehrreihe x = s + c3 s^3 + c5 s^5 + ... zu s = x - x^3/6 + x^5/40 - ...

    s = (Phi(x) - 1/2) / phi(0) = sum (-1)^n x^(2n+1) / (2^n n! (2n+1))  (DLMF 7.6.1, z = x/sqrt 2).
    Reihenumkehr durch Koeffizientenvergleich mit Brüchen.
    """
    N = 2 * nterms + 1
    a = [Fraction(0)] * (N + 1)
    for n in range(0, N // 2 + 1):
        if 2 * n + 1 <= N:
            a[2 * n + 1] = Fraction((-1) ** n, 2 ** n * math.factorial(n) * (2 * n + 1))
    # gesucht b mit x = sum b_k s^k; einsetzen: s = sum a_j (sum b_k s^k)^j
    b = [Fraction(0)] * (N + 1)
    b[1] = Fraction(1)

    def compose(bb):
        # Potenzreihe sum a_j x(s)^j bis Ordnung N
        res = [Fraction(0)] * (N + 1)
        p = [Fraction(0)] * (N + 1)
        p[0] = Fraction(1)
        for j in range(1, N + 1):
            q = [Fraction(0)] * (N + 1)
            for i, pi in enumerate(p):
                if pi == 0:
                    continue
                for k in range(1, N + 1 - i):
                    if bb[k]:
                        q[i + k] += pi * bb[k]
            p = q
            if a[j]:
                for i in range(N + 1):
                    res[i] += a[j] * p[i]
        return res

    for k in range(2, N + 1):
        r = compose(b)
        # Koeffizient von s^k muss 0 sein (k >= 2); b_k geht mit a_1 b_k = b_k ein
        b[k] = b[k] - r[k]
    return b


def taylor_poly(c: Fraction, k: Fraction, hmax: Fraction = Fraction(1, 16), nmax: int = 60):
    """Taylor-Glieder von g(h) = exp(-k ((c + h)^2 - c^2)) = sum b_n h^n, exakt als Brüche.

    Aus g' = -2k (c + h) g folgt (n+1) b_{n+1} = -2kc b_n - 2k b_{n-1}, b_0 = 1 (für k = 1/2 die
    Normaldichte phi, für k = 1 die Ableitung von erfc, DLMF 7.10.1). Liefert (s, e, N): s_n = b_n/(n+1)
    (Glieder von S(h) = sum b_n h^(n+1)/(n+1) = h sum s_n h^n), e_n = b_n (E(h) = sum e_n h^n) und den
    Grad N, ab dem der Rest für |h| <= hmax unter 2^-63 relativ liegt:
    sum_{n>N} |b_n| hmax^n <= 2^-63 * 1/2 (S(h)/h und E(h) sind für |h| <= 1/16, c <= 5 größer als 1/2).
    """
    b = [Fraction(1), -2 * k * c]
    for n in range(1, nmax):
        b.append((-2 * k * c * b[n] - 2 * k * b[n - 1]) / (n + 1))
    bound = Fraction(1, 2 ** 64)
    N = None
    for cand in range(4, nmax - 1):
        tail = sum(abs(b[n]) * hmax ** n for n in range(cand + 1, nmax))
        if tail <= bound:
            N = cand
            break
    assert N is not None, c
    s = [b[n] / (n + 1) for n in range(N + 1)]
    e = [b[n] for n in range(N + 1)]
    return s, e, N


# ── rationale Näherungen für qnorm (selbst angepasst) ───────────────────
#
# Drei Zonen in p (unteres Ende; das obere über 1 - p bzw. die Symmetrie):
#
#   A  |q| <= q_A, q = p - 1/2, q_A = Phi(1.5) - 1/2 (also |x| <= 1.5):
#        x = s (1 + w G(z)),  s = sqrt(2 pi) q,  w = q^2,  z = 1/4 - w = p (1 - p).
#      Aus der Umkehrreihe (Reihenumkehr von DLMF 7.6.1) ist x/s - 1 = s^2/6 + ... eine gerade
#      Funktion von q; G = (x/s - 1)/w ist daher eine Funktion von w mit G(0) = pi/3. Ihre nächste
#      Singularität liegt bei w = 1/4 (p = 0 bzw. 1); in der Variablen z = 1/4 - w liegen die Pole
#      der angepassten rationalen Funktion bei z < 0, alle Koeffizienten werden positiv (Horner ohne
#      Auslöschung). G = P_7(z)/Q_8(z), Q(0) = 1. Diese Zone braucht in slc_gsp_normal.cpp keinen
#      Korrekturschritt (s als Doppelwort; der Rest x - s ist höchstens 28 % von x).
#   B  Phi(-1.5) > p >= 2.8e-7 (5.0034 > -x > 1.5): -x = P_4(t)/Q_4(t), t = sqrt(-2 ln p);
#      danach ein Halley-Schritt (Startfehler < 1e-11 relativ).
#   C  p < 2.8e-7 bis 2^-1074 (-x bis 38.5): -x = P_5(t)/Q_5(t); danach ein Newton-Schritt auf
#      ln Q (Startfehler < 1e-10 relativ).
#
# Anpassung: Stützstellen nach Tschebyschow in x (je Zone n Stellen; cos per Taylor-Reihe in
# decimal, damit das Ergebnis nicht von der libm abhängt); Zielwerte aus der eigenen Referenz
# (Phi - 1/2 nach DLMF 7.6.2, Q im Rand per Kettenbruch DLMF 7.9.2); g ~ P/Q mit kleinsten
# Quadraten im relativen Fehler, linearisiert (P - g Q)/(g Q_alt) und iteriert (Sanathanan,
# Koerner 1963), danach Umgewichtung w_i <- w_i |e_i| Richtung Minimax (Lawson 1961); behalten
# wird die Iteration mit dem kleinsten größten Fehler an den Stützstellen. Lineare Gleichungen
# per Gauß-Elimination mit Spaltenpivot in decimal (60 Stellen), Variable dabei auf [0, 1]
# skaliert. Prüfung danach mit den auf double gerundeten Koeffizienten (exakt ausgewertet) auf
# einem dichteren Gitter (qn_fit_check). Keine Koeffizienten aus veröffentlichten Programmen.

QN_XA = D("1.5")            # Grenze der Zone A in |x|
QN_PC = D("2.8e-7")         # Grenze Zone B / C in p (wie bisher: x < -5.0034)


def dec_cos(x: Decimal) -> Decimal:
    """cos x über die Taylor-Reihe (|x| <= pi)."""
    s = D(0)
    term = D(1)
    k = 0
    eps = D(10) ** (-(getcontext().prec + 5))
    while abs(term) > eps:
        s += term
        k += 2
        term = -term * x * x / (k * (k - 1))
    return s


def cheb_nodes(a: Decimal, b: Decimal, n: int) -> list[Decimal]:
    return [(a + b) / 2 + (b - a) / 2 * dec_cos(PI * (2 * k + 1) / (2 * n)) for k in range(n)]


def q_upper(a: Decimal) -> Decimal:
    """Q(a) = 1 - Phi(a) für a >= 0: bis a = 10 als 1/2 - D(a) (DLMF 7.6.2, mit 110 Stellen),
    sonst Kettenbruch DLMF 7.9.2 mit 400 Gliedern von unten."""
    if a <= 10:
        old = getcontext().prec
        getcontext().prec = 110
        v = D(1) / 2 - Dnorm_half(a)
        getcontext().prec = old
        return +v
    z = a / SQRT2
    f = D(0)
    for k in range(400, 1, -1):
        f = (-(2 * k - 3) * (2 * k - 2)) / (2 * z * z + 4 * k - 3 + f)
    f = 2 * z / (2 * z * z + 1 + f)
    return f * (-(z * z)).exp() / SQRTPI / 2


def lin_solve(A, b):
    """Gauß-Elimination mit Spaltenpivot (decimal)."""
    n = len(b)
    M = [row[:] + [b[i]] for i, row in enumerate(A)]
    for c in range(n):
        piv = max(range(c, n), key=lambda r: abs(M[r][c]))
        M[c], M[piv] = M[piv], M[c]
        for r in range(c + 1, n):
            f = M[r][c] / M[c][c]
            if f:
                for k in range(c, n + 1):
                    M[r][k] -= f * M[c][k]
    x = [D(0)] * n
    for c in range(n - 1, -1, -1):
        x[c] = (M[c][n] - sum(M[c][k] * x[k] for k in range(c + 1, n))) / M[c][c]
    return x


def poly_dec(c, z):
    s = D(0)
    for a in reversed(c):
        s = s * z + a
    return s


def rat_fit(zs, gs, nP, nQ, scale, iters=8, lawson=30):
    """g ~ P(z)/Q(z) mit Q(0) = 1 im relativen Fehler (Sanathanan-Koerner, dann Lawson).
    Rückgabe (größter Fehler an den Stützstellen, P, Q) mit Koeffizienten in z."""
    zz = [z / scale for z in zs]
    wt = [D(1)] * len(zs)
    qold = [D(1)] * len(zs)
    best = None
    nu = nP + 1 + nQ
    for it in range(iters + lawson):
        A = [[D(0)] * nu for _ in range(nu)]
        b = [D(0)] * nu
        for z, g, w, qo in zip(zz, gs, wt, qold):
            den = g * qo
            zp = [D(1)]
            for _ in range(max(nP, nQ)):
                zp.append(zp[-1] * z)
            row = [zp[k] / den for k in range(nP + 1)] + [-g * zp[k] / den for k in range(1, nQ + 1)]
            rhs = g / den
            for i in range(nu):
                ri = row[i] * w
                b[i] += ri * rhs
                Ai = A[i]
                for j in range(nu):
                    Ai[j] += ri * row[j]
        x = lin_solve(A, b)
        P = x[:nP + 1]
        Q = [D(1)] + x[nP + 1:]
        errs = [(poly_dec(P, z) / poly_dec(Q, z) - g) / g for z, g in zip(zz, gs)]
        m = max(abs(e) for e in errs)
        if best is None or m < best[0]:
            best = (m, P, Q)
        if it < iters:
            qold = [poly_dec(Q, z) for z in zz]
        else:
            s = sum(w * abs(e) for w, e in zip(wt, errs))
            wt = [w * abs(e) / s * len(wt) for w, e in zip(wt, errs)]
    m, P, Q = best
    return m, [a / scale ** k for k, a in enumerate(P)], [a / scale ** k for k, a in enumerate(Q)]


def qn_zone_a_target(x: Decimal):
    """(z, G) zu x in Zone A"""
    q = Dnorm_half(x)
    w = q * q
    return D(1) / 4 - w, (x / (SQRT2PI * q) - 1) / w


def qn_zone_t_target(a: Decimal):
    """(t, -x) zu -x = a > 0 in den Zonen B, C"""
    return (-2 * q_upper(a).ln()).sqrt(), a


def qnorm_fits():
    """Anpassung der drei Zonen; Rückgabe dict Zone -> (P, Q, Fehler an den Stützstellen, Bereich)."""
    res = {}
    za = [qn_zone_a_target(x) for x in cheb_nodes(D(0), QN_XA + D("0.005"), 120)]
    m, P, Q = rat_fit([z for z, _ in za], [g for _, g in za], 7, 8, D(1) / 4)
    res["a"] = (P, Q, m, (D(0), QN_XA + D("0.005")))
    zb = [qn_zone_t_target(a) for a in cheb_nodes(QN_XA - D("0.005"), D("5.01"), 80)]
    m, P, Q = rat_fit([t for t, _ in zb], [g for _, g in zb], 4, 4, D(6))
    res["b"] = (P, Q, m, (QN_XA - D("0.005"), D("5.01")))
    zc = [qn_zone_t_target(a) for a in cheb_nodes(D(5), D("38.6"), 80)]
    m, P, Q = rat_fit([t for t, _ in zc], [g for _, g in zc], 5, 5, D(40))
    res["c"] = (P, Q, m, (D(5), D("38.6")))
    return res


def qn_fit_check(res):
    """Fehler der auf double gerundeten Näherungen (exakt ausgewertet) auf einem dichten Gitter;
    Grenzen: Zone A |G - G_ref|/G_ref < 4e-16 (geht mit höchstens 28 % in x ein), B < 1e-11,
    C < 1e-10 (relativ in x)."""
    out = {}
    for zone, target, n, lim in (("a", qn_zone_a_target, 700, D("4e-16")), ("b", qn_zone_t_target, 300, D("1e-11")),
                                 ("c", qn_zone_t_target, 300, D("1e-10"))):
        P, Q, _, (lo, hi) = res[zone]
        Pd = [D(float(c)) for c in P]
        Qd = [D(float(c)) for c in Q]
        worst = D(0)
        for k in range(1, n + 1):
            x = lo + (hi - lo) * k / (n + 1)
            z, g = target(x)
            e = abs(poly_dec(Pd, z) / poly_dec(Qd, z) - g) / g
            worst = max(worst, e)
        assert worst < lim, (zone, worst)
        out[zone] = worst
    return out


# ── SplitMix64 und xoshiro256 ───────────────────────────────────────────────

def golden_gamma() -> int:
    phi = (1 + D(5).sqrt()) / 2
    g = int(D(2) ** 64 / phi)
    return g | 1


def rotl(x, k):
    return ((x << k) | (x >> (64 - k))) & M64


def xoshiro_step(s):
    """Lineare Zustandsabbildung von xoshiro256 (Blackman, Vigna 2021, Abb. 'xoshiro256')."""
    s0, s1, s2, s3 = s
    t = (s1 << 17) & M64
    s2 ^= s0
    s3 ^= s1
    s1 ^= s2
    s0 ^= s3
    s2 ^= t
    s3 = rotl(s3, 45)
    return [s0, s1, s2, s3]


def berlekamp_massey(bits):
    """Kürzestes lineares Schieberegister über GF(2) (Massey 1969); Polynom als int (Bit i = x^i).

    Liefert das Verbindungspolynom C(x) = 1 + c_1 x + ... + c_L x^L und L."""
    C = 1
    B = 1
    L = 0
    m = 1
    for n in range(len(bits)):
        # Diskrepanz
        d = bits[n]
        for i in range(1, L + 1):
            if (C >> i) & 1:
                d ^= bits[n - i]
        if d == 0:
            m += 1
        elif 2 * L <= n:
            T = C
            C ^= B << m
            L = n + 1 - L
            B = T
            m = 1
        else:
            C ^= B << m
            m += 1
    return C, L


def poly_mulmod(a, b, p, deg):
    r = 0
    while b:
        if b & 1:
            r ^= a
        b >>= 1
        a <<= 1
        if (a >> deg) & 1:
            a ^= p
    return r


def jump_poly(exp2: int):
    """x^(2^exp2) mod P(x) mit P = charakteristisches Polynom der Zustandsabbildung."""
    # Bitfolge: niedrigstes Bit von s[0] über 2 * 256 + 64 Schritte, Start beliebig ungleich 0
    s = [0x0123456789ABCDEF, 0x1122334455667788, 0x99AABBCCDDEEFF00, 0x0F1E2D3C4B5A6978]
    bits = []
    for _ in range(2 * 256 + 64):
        bits.append(s[0] & 1)
        s = xoshiro_step(s)
    C, L = berlekamp_massey(bits)
    assert L == 256, L
    # Verbindungspolynom C(x) -> charakteristisches Polynom P(x) = x^L C(1/x) (Spiegelung)
    P = 0
    for i in range(L + 1):
        if (C >> i) & 1:
            P |= 1 << (L - i)
    r = 2  # x
    for _ in range(exp2):
        r = poly_mulmod(r, r, P, L)
    return r, P


def apply_poly(poly, s):
    """poly(T) s: sum der Koeffizienten c_i T^i s, i = 0 ... 255 (Schema des Sprungs)."""
    acc = [0, 0, 0, 0]
    for i in range(256):
        if (poly >> i) & 1:
            acc = [acc[j] ^ s[j] for j in range(4)]
        s = xoshiro_step(s)
    return acc


def check_jump_method(P):
    """x^k mod P angewandt = k Einzelschritte, für einige k (Probe des Verfahrens)."""
    s0 = [0xDEADBEEF, 0x12345678ABCDEF01, 0xFEDCBA9876543210, 0x0BADC0DE]
    for k in (1, 2, 3, 100, 255, 256, 257, 1000, 4097):
        r = 1
        base = 2
        e = k
        while e:
            if e & 1:
                r = poly_mulmod(r, base, P, 256)
            base = poly_mulmod(base, base, P, 256)
            e >>= 1
        s = list(s0)
        for _ in range(k):
            s = xoshiro_step(s)
        assert apply_poly(r, s0) == s, k


# veröffentlichter Wert (Blackman, Vigna 2021; Sprung um 2^128 für xoshiro256)
PUBLISHED_JUMP = (0x180ec6d33cfd0aba, 0xd5a61266f0c9392c, 0xa9582618e03fc9aa, 0x39abdc4529b1661c)


# ── Ausgabe ─────────────────────────────────────────────────────────────────

def dbl(x) -> float:
    """Decimal -> nächstgelegener double (über die exakte Dezimaldarstellung)."""
    return float(x)


def fmt(x: float) -> str:
    if x == 0.0:
        return "0.0" if math.copysign(1.0, x) > 0 else "-0.0"
    s = "%.20e" % x       # 21 gültige Ziffern
    assert float(s) == x
    return s


def hi_lo(v: Decimal):
    hi = dbl(v)
    lo = dbl(v - D(hi))
    return hi, lo


def grid(v: Decimal, e: int) -> float:
    """v gerundet auf ein Vielfaches von 2^-e (exakt als double, wenn höchstens 53 Bit)."""
    q = int((v * (D(2) ** e)).to_integral_value())
    x = q / 2.0 ** e
    assert Fraction(x) == Fraction(q, 2 ** e)
    return x


def last_below(t: Decimal) -> float:
    """größter double < t (t irrational)."""
    x = float(t)
    while D(x) >= t:
        x = math.nextafter(x, -math.inf)
    while D(math.nextafter(x, math.inf)) < t:
        x = math.nextafter(x, math.inf)
    return x


def first_above(t: Decimal) -> float:
    """kleinster double > t (t irrational)."""
    return -last_below(-t)


def elem_build(w):
    """Konstanten und Tabellen von sl_exp und sl_log (core/slc_gel_elem.cpp)."""
    w("/* ── Elementarfunktionen exp und log (core/slc_gel_elem.cpp; Tang 1989, 1990) ── */")
    w("#define SLC_EXP_N 128")
    w("#define SLC_LOG_N 128")
    c = lambda name, x, note: w("#define %-22s %s  /* %s; %s */" % (name, fmt(x), x.hex(), note))
    l1 = grid(LN2 / 128, 42)
    assert abs(l1) < 2.0 ** -7 and Fraction(l1).denominator <= 2 ** 42
    assert (Fraction(l1) * 2 ** 42).numerator < 2 ** 35          # k L1 exakt für |k| < 2^18
    c("SLC_EXP_INVL", dbl(128 / LN2), "128/ln 2")
    c("SLC_EXP_L1", l1, "ln(2)/128 auf 2^-42 gerundet (35 Bit)")
    c("SLC_EXP_L2", dbl(LN2 / 128 - D(l1)), "ln(2)/128 - L1")
    big = D(2) ** 1024 - D(2) ** 970
    tiny = D(2) ** -1075
    c("SLC_EXP_INF", last_below(big.ln()), "größtes x mit exp(x) < 2^1024 - 2^970 (endlich)")
    c("SLC_EXP_NULL", first_above(tiny.ln()), "kleinstes x mit exp(x) > 2^-1075 (nicht 0)")
    for k in range(2, 6):
        f = Fraction(1, math.factorial(k))
        c("SLC_EXP_C%d" % k, float(f), "1/%d!" % k)
    ln2hi = grid(LN2, 42)
    assert (Fraction(ln2hi) * 2 ** 42).numerator < 2 ** 42       # m ln2hi exakt für |m| < 2^11
    c("SLC_LOG_LN2_HI", ln2hi, "ln 2 auf 2^-42 gerundet (42 Bit)")
    c("SLC_LOG_LN2_LO", dbl(LN2 - D(ln2hi)), "ln 2 - LN2_HI")
    for k in range(1, 7):
        f = Fraction(1, (2 * k + 1) * 4 ** k)
        c("SLC_LOG_C%d" % k, float(f), "1/(%d 4^%d)" % (2 * k + 1, k))
    for k in range(2, 8):
        f = Fraction((-1) ** (k + 1), k)
        c("SLC_LOG_D%d" % k, float(f), "(-1)^(k+1)/k, k = %d" % k)
    w("#ifdef SLC_NEED_ELEM_TABLES")
    w("/* 2^(j/128) = hi + lo, j = 0 ... 127 */")
    w("static const double slc_exp2_tab[2 * SLC_EXP_N] = {")
    for j in range(128):
        v = (D(j) / 128 * LN2).exp()
        hi, lo = hi_lo(v)
        w("    %s, %s,  /* j = %d: %s %s */" % (fmt(hi), fmt(lo), j, hi.hex(), lo.hex()))
    w("};")
    w("/* je j = 0 ... 128: 1/(1 + j/128), ln(1 + j/128) = hi + lo (hi Vielfaches von 2^-42) */")
    w("static const double slc_log_tab[3 * (SLC_LOG_N + 1)] = {")
    for j in range(129):
        F = 1 + D(j) / 128
        inv = dbl(1 / F)
        v = F.ln()
        hi = grid(v, 42)
        lo = dbl(v - D(hi))
        w("    %s, %s, %s,  /* j = %d: %s %s %s */" % (fmt(inv), fmt(hi), fmt(lo), j, inv.hex(), hi.hex(), lo.hex()))
    w("};")
    w("#endif /* SLC_NEED_ELEM_TABLES */")
    w("")


def bits_round(v: Decimal, nbits: int) -> float:
    """v auf nbits gültige Bits gerundet (exakt als double, nbits <= 53)."""
    assert v != 0 and nbits <= 53
    e = 0
    a = abs(v)
    while a >= 1:
        a /= 2
        e += 1
    while a < D(1) / 2:
        a *= 2
        e -= 1
    return grid(v, nbits - e)


def bits_of(x: float) -> int:
    """Zahl der gültigen Bits von x (Abstand höchstes bis niedrigstes gesetztes Bit + 1)."""
    f = Fraction(x)
    n, d = abs(f.numerator), f.denominator
    while n % 2 == 0 and n:
        n //= 2
    return n.bit_length()


def pi_lang(prec: int) -> Decimal:
    """pi mit prec Dezimalstellen nach Machin; Probe gegen Euler (pi/4 = atan(1/2) + atan(1/3))."""
    with localcontext() as ctx:
        ctx.prec = prec + 10
        p = 16 * atan_inv(5) - 4 * atan_inv(239)
        q = 4 * (atan_inv(2) + atan_inv(3))
        assert abs(p - q) < D(10) ** -(prec + 2)
        return +p


def elem_build2(w):
    """Konstanten und Tabellen der übrigen eigenen Elementarfunktionen (core/slc_gel_elem.cpp)."""
    c = lambda name, x, note: w("#define %-22s %s  /* %s; %s */" % (name, fmt(x), x.hex(), note))
    w("/* ── übrige Elementarfunktionen (core/slc_gel_elem.cpp): log1p, log2, log10, expm1, tanh, pow, hypot, atan, asin,")
    w(" *    sin, cos, tan ── */")
    pio2 = PI / 2
    hi, lo = hi_lo(pio2)
    c("SLC_ELEM_PIO2_HI", hi, "pi/2")
    c("SLC_ELEM_PIO2_LO", lo, "pi/2 - PIO2_HI")
    # expm1: Taylor-Glieder 1/k!
    for k in range(2, 11):
        c("SLC_EXPM1_C%d" % k, float(Fraction(1, math.factorial(k))), "1/%d!" % k)
    # log2, log10: 1/ln b als ein Wert und als hi (29 Bit, u1 hi exakt) + lo
    LN10 = D(10).ln()
    for name, lnb in (("LOG2", LN2), ("LOG10", LN10)):
        inv = 1 / lnb
        ih = bits_round(inv, 29)
        assert bits_of(ih) <= 29
        c("SLC_%s_INV" % name, dbl(inv), "1/ln %s" % name[3:])
        c("SLC_%s_INV_HI" % name, ih, "1/ln %s auf 29 Bit (mal 24 Bit exakt)" % name[3:])
        c("SLC_%s_INV_LO" % name, dbl(inv - D(ih)), "1/ln %s - INV_HI" % name[3:])
    l102 = LN2 / LN10
    l102hi = grid(l102, 42)
    assert (Fraction(l102hi) * 2 ** 42).numerator < 2 ** 42     # m L10_2_HI exakt für |m| < 2^11
    c("SLC_LOG10_2_HI", l102hi, "log10 2 auf 2^-42 gerundet")
    c("SLC_LOG10_2_LO", dbl(l102 - D(l102hi)), "log10 2 - LOG10_2_HI")
    # Winkelfunktionen: Bereichsreduktion mit pi/64 (Cody, Waite 1980: drei Teile; Payne, Hanek 1983: Bits von 2/pi)
    pl = pi_lang(450)
    with localcontext() as ctx:
        ctx.prec = 460
        p64 = pl / 64
        p1 = bits_round(p64, 33)
        p2 = bits_round(p64 - D(p1), 33)
        p3 = dbl(p64 - D(p1) - D(p2))
        assert bits_of(p1) <= 33 and bits_of(p2) <= 33
        two_pi = 2 / pl
        nbits = 32 * 40
        q = int(two_pi * (D(2) ** nbits))          # Abschneiden: floor (2/pi > 0)
        limbs = [(q >> (32 * (39 - i))) & 0xffffffff for i in range(40)]
        p64hi, p64lo = hi_lo(p64)
    c("SLC_TRIG_INV", dbl(64 / PI), "64/pi")
    c("SLC_TRIG_P1", p1, "pi/64 auf 33 Bit (Cody, Waite)")
    c("SLC_TRIG_P2", p2, "pi/64 - P1 auf 33 Bit")
    c("SLC_TRIG_P3", p3, "pi/64 - P1 - P2")
    c("SLC_TRIG_PI64_HI", p64hi, "pi/64")
    c("SLC_TRIG_PI64_LO", p64lo, "pi/64 - PI64_HI")
    for k in range(1, 5):
        c("SLC_TRIG_S%d" % (2 * k + 1), float(Fraction((-1) ** k, math.factorial(2 * k + 1))),
          "(-1)^%d/%d!" % (k, 2 * k + 1))
        c("SLC_TRIG_C%d" % (2 * k), float(Fraction((-1) ** k, math.factorial(2 * k))), "(-1)^%d/%d!" % (k, 2 * k))
    for k in range(1, 10):
        c("SLC_ATAN_Q%d" % (2 * k + 1), float(Fraction((-1) ** k, 2 * k + 1)), "(-1)^%d/%d" % (k, 2 * k + 1))
    w("#ifdef SLC_NEED_ELEM_TABLES")
    w("/* log2(1 + j/128) und log10(1 + j/128) = hi + lo (hi Vielfaches von 2^-42), j = 0 ... 128 */")
    for name, lnb in (("log2", LN2), ("log10", LN10)):
        w("static const double slc_%s_tab[2 * (SLC_LOG_N + 1)] = {" % name)
        for j in range(129):
            v = (1 + D(j) / 128).ln() / lnb
            h = grid(v, 42)
            l = dbl(v - D(h))
            w("    %s, %s,  /* j = %d: %s %s */" % (fmt(h), fmt(l), j, h.hex(), l.hex()))
        w("};")
    w("/* sin(i pi/64) = hi + lo, cos(i pi/64) = hi + lo, i = 0 ... 31 */")
    w("static const double slc_trig_tab[4 * 32] = {")
    with localcontext() as ctx:
        ctx.prec = 60
        for i in range(32):
            a = D(i) * PI / 64
            sh, sl = hi_lo(dec_sin(a))
            ch, cl = hi_lo(dec_cos(a))
            w("    %s, %s, %s, %s,  /* i = %d */" % (fmt(sh), fmt(sl), fmt(ch), fmt(cl), i))
    w("};")
    w("/* Bits von 2/pi nach dem Komma, je 32 (Teil i = Bits 32 i + 1 ... 32 i + 32; pi nach Machin mit 450 Stellen) */")
    w("static const uint32_t slc_trig_2pi[40] = {")
    for i in range(0, 40, 6):
        w("    " + ", ".join("UINT32_C(0x%08x)" % x for x in limbs[i:i + 6]) + ",")
    w("};")
    w("/* atan(j/64) = hi + lo und pi/2 - atan(j/64) = hi + lo, j = 0 ... 64 */")
    w("static const double slc_atan_tab[4 * 65] = {")
    for j in range(65):
        a = dec_atan(D(j) / 64)
        ah, al = hi_lo(a)
        bh, bl = hi_lo(PI / 2 - a)
        w("    %s, %s, %s, %s,  /* j = %d */" % (fmt(ah), fmt(al), fmt(bh), fmt(bl), j))
    w("};")
    w("/* atan(c) = hi + lo für c mit 6 gültigen Bits, 1/8 <= c <= 256: Eintrag i = (Bits von c >> 47) - (Bits von 1/8 >> 47) */")
    w("#define SLC_ATAN6_N 353")
    w("static const double slc_atan6_tab[2 * SLC_ATAN6_N] = {")
    b0 = struct.unpack("<Q", struct.pack("<d", 0.125))[0] >> 47
    for i in range(353):
        cc = struct.unpack("<d", struct.pack("<Q", (b0 + i) << 47))[0]
        assert bits_of(cc) <= 6 and 0.125 <= cc <= 256
        a = dec_atan(D(cc)) if cc <= 1 else PI / 2 - dec_atan(1 / D(cc))
        ah, al = hi_lo(a)
        w("    %s, %s,  /* i = %d: c = %s */" % (fmt(ah), fmt(al), i, cc.hex()))
    w("};")
    asin_tab(w)
    w("#endif /* SLC_NEED_ELEM_TABLES */")
    w("")


def veltkamp(a: float):
    """Teilung a = h + l wie split_ in core/slc_gel_elem.cpp (2^27 + 1; h, l je höchstens 26 Bit)."""
    c = 134217729.0 * a
    h = c - (c - a)
    return h, a - h


def asin_tab(w):
    """asin um c = j/64 (j = 4 ... 48): asin(c + h) = sum A_k h^k, A_0 = asin c, A_k = b_(k-1)/k mit den Gliedern b_k von
    g = asin' = (1 - x^2)^(-1/2) um c aus (1 - x^2) g' = x g: (1 - c^2)(k + 1) b_(k+1) = (2k + 1) c b_k + k b_(k-1)."""
    w("/* asin(j/64 + h) = A0 + A1 h + ... + A12 h^12, j = 4 ... 48: je A0 hi, lo, A1 hi, A1 hi geteilt (26 + 26 Bit, Veltkamp),")
    w(" * A1 lo, A2 ... A12 */")
    w("static const double slc_asin_tab[17 * 45] = {")
    for j in range(4, 49):
        cc = D(j) / 64
        q = 1 - cc * cc
        b = [1 / q.sqrt()]
        bm1 = D(0)
        for k in range(0, 12):
            nb = ((2 * k + 1) * cc * b[k] + k * (b[k - 1] if k >= 1 else bm1)) / (q * (k + 1))
            b.append(nb)
        A = [dec_atan(cc / q.sqrt())] + [b[k - 1] / k for k in range(1, 13)]
        for hh in (D(1) / 128, -D(1) / 128):           # Probe gegen asin(c + h) = atan(x / sqrt(1 - x^2))
            xx = cc + hh
            ref = dec_atan(xx / (1 - xx * xx).sqrt())
            sm = sum(A[k] * hh ** k for k in range(13))
            assert abs(sm - ref) < D(10) ** -19, (j, sm - ref)
        a0h, a0l = hi_lo(A[0])
        a1h, a1l = hi_lo(A[1])
        s1, s2 = veltkamp(a1h)
        vals = [a0h, a0l, a1h, s1, s2, a1l] + [dbl(A[k]) for k in range(2, 13)]
        w("    " + ", ".join(fmt(v) for v in vals) + ",  /* j = %d */" % j)
    w("};")
    for k in range(1, 8):
        f = Fraction(math.factorial(2 * k), 4 ** k * math.factorial(k) ** 2 * (2 * k + 1))
        w("#define %-22s %s  /* %s; %s */" % ("SLC_ASIN_R%d" % (2 * k + 1), fmt(float(f)), float(f).hex(),
                                             "(2k)!/(4^k (k!)^2 (2k+1)), k = %d" % k))


def dec_sin(x: Decimal) -> Decimal:
    """sin über die Taylor-Reihe (|x| <= pi/2)."""
    s, t, k = D(0), x, 1
    eps = D(10) ** -(getcontext().prec + 3)
    while abs(t) > eps:
        s += t
        t = -t * x * x / ((k + 1) * (k + 2))
        k += 2
    return s


def dec_atan(x: Decimal) -> Decimal:
    """atan für 0 <= x <= 1: atan x = 2 atan(x / (1 + sqrt(1 + x^2))), dann Reihe (Argument <= tan(pi/8))."""
    if x == 0:
        return D(0)
    y = x / (1 + (1 + x * x).sqrt())
    s, t, k = D(0), y, 0
    eps = D(10) ** -(getcontext().prec + 3)
    while abs(t) > eps:
        s += t / (2 * k + 1) * (1 if k % 2 == 0 else -1)
        t *= y * y
        k += 1
    return 2 * s


def build() -> str:
    L = []
    w = L.append
    w("/* core/slc_constants.h – Konstanten der C-Bibliothek slc (SimLev core)")
    w(" *")
    w(" * ERZEUGT von core/gen_constants.py – nicht von Hand ändern.")
    w(" * Herleitung: siehe Kopf von gen_constants.py (nur Python-Standardbibliothek,")
    w(" * decimal mit 60 Stellen, fractions). 21 gültige Ziffern; Hex-Wert im Kommentar.")
    w(" */")
    w("#ifndef SLC_CONSTANTS_H")
    w("#define SLC_CONSTANTS_H")
    w("")
    w("/* Tabellen nur in den Dateien, die sie brauchen: SLC_NEED_GAMMA_TABLES, SLC_NEED_NORMAL_TABLES,")
    w(" * SLC_NEED_JUMP vor dem Einbinden setzen (sonst Warnungen über unbenutzte static-Felder). */")
    w("#include <stdint.h>")
    w("")

    def c(name, v, note):
        x = dbl(v) if isinstance(v, Decimal) else float(v)
        w("#define %-22s %s  /* %s; %s */" % (name, fmt(x), x.hex(), note))

    w("/* ── mathematische Konstanten ── */")
    c("SLC_PI", PI, "pi (Machin)")
    c("SLC_SQRT2", SQRT2, "sqrt(2)")
    c("SLC_M_1_SQRT2", 1 / SQRT2, "1/sqrt(2)")
    c("SLC_SQRT2PI", SQRT2PI, "sqrt(2 pi)")
    c("SLC_M_1_SQRT2PI", 1 / SQRT2PI, "1/sqrt(2 pi) = phi(0)")
    c("SLC_LN_SQRT2PI", LNSQRT2PI, "ln sqrt(2 pi)")
    c("SLC_LN_2PI", 2 * LNSQRT2PI, "ln(2 pi)")
    c("SLC_LN2", LN2, "ln 2")
    c("SLC_M_2_SQRTPI", 2 / SQRTPI, "2/sqrt(pi)")
    c("SLC_M_1_SQRTPI", 1 / SQRTPI, "1/sqrt(pi)")
    c("SLC_LN_SQRTPI", SQRTPI.ln(), "ln sqrt(pi)")
    c("SLC_EULER_GAMMA", GAMMA, "Euler-Mascheroni (Euler-Maclaurin)")
    c("SLC_LGAMMA_HALF", SQRTPI.ln(), "ln Gamma(1/2) = ln sqrt(pi)")
    c("SLC_TWO_M53", D(2) ** -53, "2^-53")
    c("SLC_TWO_M52", D(2) ** -52, "2^-52")
    w("")

    # Stirling
    w("/* ── Stirling-Reihe (DLMF 5.11.1): Glied k = B_2k / (2k (2k-1)), k = 1 ... 8 ── */")
    w("#define SLC_STIRLING_N 8")
    w("#ifdef SLC_NEED_GAMMA_TABLES")
    w("static const double slc_stirling[SLC_STIRLING_N] = {")
    for k in range(1, 9):
        f = BERN[2 * k] / (2 * k * (2 * k - 1))
        x = float(f)
        w("    %s,  /* %s = B_%d/(%d*%d) = %s */" % (fmt(x), x.hex(), 2 * k, 2 * k, 2 * k - 1, f))
    w("};")
    w("#endif /* SLC_NEED_GAMMA_TABLES */")
    w("")

    # ln Gamma(2 + e)
    K = 30
    w("/* ── ln Gamma(2 + e) = sum_{k=1}^{%d} c_k e^k (DLMF 5.7.3): c_1 = 1 - gamma, ── */" % K)
    w("/*    c_k = (-1)^k (zeta(k) - 1) / k; zeta per Euler-Maclaurin                    */")
    w("#define SLC_LG2_N %d" % K)
    w("#ifdef SLC_NEED_GAMMA_TABLES")
    w("static const double slc_lg2[SLC_LG2_N] = {")
    coeffs = [1 - GAMMA]
    for k in range(2, K + 1):
        coeffs.append((-1) ** k * zeta_minus_1(k) / k)
    for k, v in enumerate(coeffs, start=1):
        x = dbl(v)
        w("    %s,  /* c_%d = %s */" % (fmt(x), k, x.hex()))
    w("};")
    w("#endif /* SLC_NEED_GAMMA_TABLES */")
    w("")

    # Normal tables
    NJ = 40
    w("/* ── Normalverteilung an x_j = j/8, j = 0 ... %d (DLMF 7.6.2 mit z = x/sqrt 2) ── */" % NJ)
    w("/*    je Zeile: phi(x_j); D(x_j) = Phi(x_j) - 1/2 als hi, lo; Q(x_j) = 1 - Phi(x_j) als hi, lo */")
    w("#define SLC_NT_N %d" % (NJ + 1))
    w("#define SLC_NT_STEP 0.125")
    w("#define SLC_NT_XMAX %s" % fmt(NJ / 8))
    w("#ifdef SLC_NEED_NORMAL_TABLES")
    w("static const double slc_ntab[SLC_NT_N][5] = {")
    for j in range(NJ + 1):
        x = D(j) / 8
        ph = phi_dec(x)
        dd = Dnorm_half(x)
        q = D(1) / 2 - dd
        dh, dl = hi_lo(dd)
        qh, ql = hi_lo(q)
        w("    { %s, %s, %s, %s, %s },  /* x = %s */" % (fmt(dbl(ph)), fmt(dh), fmt(dl), fmt(qh), fmt(ql), j / 8))
    w("};")
    w("#endif /* SLC_NEED_NORMAL_TABLES */")
    w("")

    EJ = 28
    w("/* ── erfc an z_j = j/8, j = 0 ... %d (DLMF 7.6.2): erfc hi, lo; (2/sqrt pi) e^(-z_j^2) ── */" % EJ)
    w("#define SLC_ET_N %d" % (EJ + 1))
    w("#define SLC_ET_STEP 0.125")
    w("#define SLC_ET_ZMAX %s" % fmt(EJ / 8))
    w("#ifdef SLC_NEED_NORMAL_TABLES")
    w("static const double slc_etab[SLC_ET_N][3] = {")
    for j in range(EJ + 1):
        z = D(j) / 8
        e = 1 - erf_dec(z)
        eh, el = hi_lo(e)
        g = 2 / SQRTPI * (-(z * z)).exp()
        w("    { %s, %s, %s },  /* z = %s */" % (fmt(eh), fmt(el), fmt(dbl(g)), j / 8))
    w("};")
    w("#endif /* SLC_NEED_NORMAL_TABLES */")
    w("")

    def polytab(name, centers, k):
        rows = [taylor_poly(cj, k) for cj in centers]
        deg = max(r[2] for r in rows)
        w("/* ── %s: Taylor-Polynome je Stützpunkt (exakt mit Brüchen, Grad je Zeile in [0]) ── */" % name)
        w("/*    S(h) = h (s_0 + s_1 h + ... + s_N h^N), E(h) = e_0 + e_1 h + ... + e_N h^N; Rest < 2^-63 */")
        w("#define %s_DEG %d" % (name.upper(), deg))
        w("#ifdef SLC_NEED_NORMAL_TABLES")
        for part, idx in (("S", 0), ("E", 1)):
            if name == "slc_epoly" and part == "E":
                continue
            w("static const double %s_%s[%d][%s_DEG + 2] = {" % (name, part, len(centers), name.upper()))
            for cj, r in zip(centers, rows):
                coef = r[idx]
                w("    { %d, %s },  /* c = %s */" % (r[2], ", ".join(fmt(float(q)) for q in coef)
                                                   + ", 0.0" * (deg - r[2]), float(cj)))
            w("};")
        w("#endif /* SLC_NEED_NORMAL_TABLES */")
        w("")

    polytab("slc_npoly", [Fraction(j, 8) for j in range(NJ + 1)], Fraction(1, 2))
    polytab("slc_epoly", [Fraction(j, 8) for j in range(EJ + 1)], Fraction(1))
    w("")

    b = inverse_series_coeffs(3)
    w("/* ── Startwert qnorm: x = s + c3 s^3 + c5 s^5, s = sqrt(2 pi) (p - 1/2) (Reihenumkehr) ── */")
    w("#define SLC_QN_C3 %s  /* %s */" % (fmt(float(b[3])), b[3]))
    w("#define SLC_QN_C5 %s  /* %s */" % (fmt(float(b[5])), b[5]))
    w("")

    # qnorm-Zonen und selbst angepasste rationale Näherungen (Herleitung bei qnorm_fits)
    res = qnorm_fits()
    chk = qn_fit_check(res)
    s2h = dbl(SQRT2PI)
    s2l = dbl(SQRT2PI - D(s2h))
    c27 = 134217729.0
    t_ = c27 * s2h
    s2a = t_ - (t_ - s2h)
    s2b = s2h - s2a
    qa = dbl(Dnorm_half(QN_XA))
    w("/* ── qnorm in drei Zonen mit selbst angepassten rationalen Näherungen (gen_constants.py, ── */")
    w("/*    qnorm_fits: Sanathanan-Koerner + Lawson an der eigenen Referenz, Stützstellen nach         */")
    w("/*    Tschebyschow). Zone A |p - 1/2| <= SLC_QN_QA: x = s (1 + w G(z)), s = sqrt(2 pi) q,          */")
    w("/*    w = q^2, z = 1/4 - w, G = P_7(z)/Q_8(z). Zone B p >= SLC_QN_PC: -x = P_4(t)/Q_4(t), Zone C:  */")
    w("/*    -x = P_5(t)/Q_5(t), t = sqrt(-2 ln p). Fehler (Stützstellen; dichtes Gitter mit den        */")
    w("/*    double-Koeffizienten): A (in G) %.1e; %.1e, B %.1e; %.1e, C %.1e; %.1e   */"
      % (res["a"][2], chk["a"], res["b"][2], chk["b"], res["c"][2], chk["c"]))
    w("#define SLC_QN_QA %s  /* %s; Phi(1.5) - 1/2 */" % (fmt(qa), qa.hex()))
    w("#define SLC_QN_PC %s  /* %s; Grenze Zone B/C */" % (fmt(float(QN_PC)), float(QN_PC).hex()))
    w("#define SLC_SQRT2PI_LO %s  /* %s; sqrt(2 pi) - SLC_SQRT2PI */" % (fmt(s2l), s2l.hex()))
    w("#define SLC_SQRT2PI_H26 %s  /* %s; Veltkamp-Teilung von SLC_SQRT2PI (hi, 26 Bit) */" % (fmt(s2a), s2a.hex()))
    w("#define SLC_SQRT2PI_L26 %s  /* %s; (lo) */" % (fmt(s2b), s2b.hex()))
    assert s2a + s2b == s2h
    w("#ifdef SLC_NEED_NORMAL_TABLES")
    for zone, names in (("a", ("slc_qn_ap", "slc_qn_aq")), ("b", ("slc_qn_bp", "slc_qn_bq")),
                        ("c", ("slc_qn_cp", "slc_qn_cq"))):
        P, Q = res[zone][0], res[zone][1]
        for nm, cf in zip(names, (P, Q)):
            w("static const double %s[%d] = {  /* Koeffizient von z^0 (bzw. t^0) zuerst */" % (nm, len(cf)))
            w("    " + ",\n    ".join(fmt(dbl(c)) for c in cf))
            w("};")
    w("#endif /* SLC_NEED_NORMAL_TABLES */")
    w("")

    gg = golden_gamma()
    w("/* ── SplitMix64 (Steele, Lea, Flood 2014): Inkrement = ungerade Zahl nächst 2^64/phi ── */")
    w("#define SLC_SPLITMIX_GAMMA UINT64_C(0x%016x)" % gg)
    w("")

    jp, P = jump_poly(128)
    check_jump_method(P)
    words = tuple((jp >> (64 * i)) & M64 for i in range(4))
    assert words == PUBLISHED_JUMP, [hex(x) for x in words]
    w("/* ── xoshiro256: Sprungpolynom x^(2^128) mod P(x), Bit i = Koeffizient von x^i ── */")
    w("/*    P = charakteristisches Polynom (Berlekamp-Massey); gleich dem veröffentlichten Wert */")
    w("/*    (Blackman, Vigna 2021). P(x) als Probe: */")
    w("/*    0x%064x */" % P)
    w("#ifdef SLC_NEED_JUMP")
    w("static const uint64_t slc_jump128[4] = {")
    w("    " + ", ".join("UINT64_C(0x%016x)" % x for x in words))
    w("};")
    w("#endif /* SLC_NEED_JUMP */")
    w("")
    elem_build(w)
    elem_build2(w)
    w("#endif /* SLC_CONSTANTS_H */")
    return "\n".join(L) + "\n"


def self_checks():
    # zeta-Probe
    z2 = zeta_minus_1(2) + 1
    z4 = zeta_minus_1(4) + 1
    assert abs(z2 - PI * PI / 6) < D(10) ** -45, z2
    assert abs(z4 - PI ** 4 / 90) < D(10) ** -45, z4
    # gamma-Probe: ln Gamma(2 + 1) = ln 2 aus der Reihe 5.7.3 (|z| < 2 konvergent, langsam bei 1)
    # Probe stattdessen: Phi(0) - 1/2 = 0, Q(8 Glieder) gegen erfc-Beziehung Q(x) = erfc(x/sqrt2)/2
    for x in (D("0.5"), D("1.75"), D(3)):
        q = D(1) / 2 - Dnorm_half(x)
        e = (1 - erf_dec(x / SQRT2)) / 2
        assert abs(q - e) < D(10) ** -50 * max(q, D(1e-30))
    # Bernoulli
    assert BERN[2] == Fraction(1, 6) and BERN[4] == Fraction(-1, 30) and BERN[12] == Fraction(-691, 2730)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--out", default=OUT)
    a = ap.parse_args(argv)
    self_checks()
    txt = build()
    if a.check:
        try:
            with open(a.out, encoding="utf-8") as fh:
                old = fh.read()
        except FileNotFoundError:
            old = None
        if old != txt:
            print("gen_constants: %s weicht ab" % a.out)
            return 1
        print("gen_constants: %s aktuell" % a.out)
        return 0
    with open(a.out, "w", encoding="utf-8") as fh:
        fh.write(txt)
    print("gen_constants: %s geschrieben" % a.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
