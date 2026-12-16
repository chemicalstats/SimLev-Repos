/* core/slc_gel_rbase.cpp – Potenz und elementweise Elementarfunktionen mit R-Regeln (SimLev core)
 * Inhalt:     sl_r_pow, sl_r_pow1, sl_r_pow1_libm, sl_r_pow_rec, sl_r_math1, sl_r_math1_libm.
 * Verfahren:  - pow: R's ^ für Doubles: y == 2 → x·x, x == 1 oder y == 0 → 1, sonst sl_pow (slc_gel_elem.h) mit
 *               R's Randfällen (?Arithmetic: 1^y und y^0 sind 1, auch für NA/NaN).
 *             - math1 (seit 1.5.2): exp, log, log1p, expm1 elementweise wie R's math1 (?log: log(0) =
 *               -Inf, negative Werte fehlend; ein fehlender Wert in x bleibt fehlend), log2 und log10 wie
 *               R's math2/logbase (fehlend bei fehlendem x und x < 0); sl_r_math1 mit den Elementarfunktionen
 *               des Kerns (slc_gel_elem.h), sl_r_math1_libm mit der libm des Systems (R-Ausdrücke in Python).
 *             - fehlende Werte nach IEEE (ein Zustand).
 * Quellen:    R-Hilfeseiten (R 4.3.3: ?Arithmetic, ?log); ISO/IEC 9899:1999 7.12 (math.h), Annex F.
 * Konstanten: NA und NaN als Bitmuster (slc_gel_rbase.h).
 * long double: keines (seit 1.7.0).
 * Herkunft:           übersetzt aus R 4.3.3, src/main/arithmetic.c (R_POW), über die Port-Funktionen
 *                     python/simlev/_r/rnum.py, base.py und julia/src/r/rnum.jl, base.jl
 * Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation
 *                     (laut Kopf der jeweiligen R-Quelle)
 * Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
 * Änderungen:         C++17 ohne R-Datenstrukturen, gemeinsamer Kern für R, Python und Julia (Kopien in
 *                     r/src/, python/src/core/, julia/deps/core/; core/dateien.tsv).
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R).
 */
#include "slc_gkx_internal.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"

#include "slc_gel_elem.h"


/* R's x ^ y für Doubles; LIBM: pow der libm des Systems wie R (Nachbau von R's ^ für die Sprachschichten), sonst
 * sl_pow des Kerns */
template <bool LIBM>
static double r_pow1(double x, double y)
{
    if (y == 2.0) return x * x;
    if (x == 1.0 || y == 0.0) return 1.0;
    if (x == 0.0) {
        if (y > 0.0) return 0.0;
        if (y < 0.0) return INFINITY;
        return y;                                   /* NaN */
    }
    if (isfinite(x) && isfinite(y)) return LIBM ? sl_libm_pow(x, y) : sl_pow(x, y);   /* negative Basis, gebrochener Exponent: NaN */
    if (isnan(x) || isnan(y)) return x + y;             /* fehlender Operand: fehlend */
    if (!isfinite(x)) {
        if (x > 0) return y < 0.0 ? 0.0 : INFINITY;
        if (isfinite(y) && y == floor(y))
            return y < 0.0 ? 0.0 : (fmod(y, 2.0) != 0.0 ? x : -x);
    }
    if (!isfinite(y)) {
        if (x >= 0) {
            if (y > 0) return x >= 1 ? INFINITY : 0.0;
            return x < 1 ? INFINITY : 0.0;
        }
    }
    return NAN;
}

double sl_r_pow1(double x, double y) { return r_pow1<false>(x, y); }
double sl_r_pow1_libm(double x, double y) { return r_pow1<true>(x, y); }

template <bool LIBM>
static void r_pow_(int64_t n, const double *x, double y, double *out)
{
    int64_t i;
    if (y == 2.0) {
        for (i = 0; i < n; i++) out[i] = x[i] * x[i];
        return;
    }
    for (i = 0; i < n; i++) out[i] = r_pow1<LIBM>(x[i], y);
}

void sl_r_pow(int64_t n, const double *x, double y, double *out) { r_pow_<false>(n, x, y, out); }

/* x ^ y elementweise mit R-Recycling (nx, ny >= 1; Länge max(nx, ny)). Rückgabe (seit 1.6.4): Zahl der
 * Elemente (-Inf)^y mit endlichem y > 2^64, für die R's R_pow über myfmod(y, 2) je Element „probable complete loss of
 * accuracy in modulus“ warnt (|y / 2| * LDBL_EPSILON > 1); die Werte sind unverändert. */
template <bool LIBM>
static int64_t r_pow_rec_(int64_t nx, const double *x, int64_t ny, const double *y, double *out)
{
    if (nx <= 0 || ny <= 0) return 0;
    int64_t i, n = nx > ny ? nx : ny, nw = 0;
    for (i = 0; i < n; i++) {
        double a = x[i % nx], b = y[i % ny];
        out[i] = r_pow1<LIBM>(a, b);
        if (a == -INFINITY && b > 18446744073709551616.0 && b < INFINITY) nw++;
    }
    return nw;
}

int64_t slc_r_pow_rec(int64_t nx, const double *x, int64_t ny, const double *y, double *out)
{
    return r_pow_rec_<false>(nx, x, ny, y, out);
}

int sl_r_pow_rec(sl_ctx *cx, int64_t nx, const double *x, int64_t ny, const double *y, int64_t cap_out, double *out,
                 int64_t *nwarn)
{
    if (slc_pruef_cap(cx, "sl_r_pow_rec", "out", cap_out, (nx <= 0 || ny <= 0) ? 0 : (nx > ny ? nx : ny)) != SL_OK)
        return cx->status;
    *nwarn = slc_r_pow_rec(nx, x, ny, y, out);
    return SL_OK;
}

/* Elementweise mit den Randregeln von R (arithmetic.c): exp, log, log1p, expm1 wie math1 (fehlendes x bleibt
 * fehlend; log(0) = -Inf, log(< 0) fehlend, log1p(-1) = -Inf, log1p(< -1) fehlend; exp, expm1 sonst direkt,
 * Überlauf Inf), log2 und log10 wie math2 mit logbase (fehlend bei fehlendem x, log(0) = -Inf, x < 0 fehlend).
 * kind: SL_R_EXP, SL_R_LOG, SL_R_LOG1P, SL_R_EXPM1, SL_R_LOG2, SL_R_LOG10. sl_r_math1 rechnet mit den
 * Elementarfunktionen des Kerns (slc_gel_elem.h), sl_r_math1_libm mit der libm des Systems wie R (nur für die
 * elementweisen Funktionen der R-Ausdrücke in Python, python/simlev/_r/libm.py). */
template <bool LIBM>
static void r_math1_(int kind, int64_t n, const double *x, double *out)
{
    int64_t i;
    double v;
    switch (kind) {
    case SL_R_EXP:
        for (i = 0; i < n; i++) { v = x[i]; out[i] = isnan(v) ? v : LIBM ? sl_libm_exp(v) : sl_exp(v); }
        break;
    case SL_R_EXPM1:
        for (i = 0; i < n; i++) { v = x[i]; out[i] = isnan(v) ? v : LIBM ? sl_libm_expm1(v) : sl_expm1(v); }
        break;
    case SL_R_LOG:
        for (i = 0; i < n; i++) {
            v = x[i];
            out[i] = v > 0 ? (LIBM ? sl_libm_log(v) : sl_log(v)) : v == 0 ? -INFINITY : isnan(v) ? v : NAN;
        }
        break;
    case SL_R_LOG1P:
        for (i = 0; i < n; i++) {
            v = x[i];
            out[i] = v > -1 ? (LIBM ? sl_libm_log1p(v) : sl_log1p(v)) : v == -1 ? -INFINITY : isnan(v) ? v : NAN;
        }
        break;
    case SL_R_LOG2:
        for (i = 0; i < n; i++) {
            v = x[i];
            out[i] = v > 0 ? (LIBM ? sl_libm_log2(v) : sl_log2(v)) : v == 0 ? -INFINITY : NAN;
        }
        break;
    case SL_R_LOG10:
        for (i = 0; i < n; i++) {
            v = x[i];
            out[i] = v > 0 ? (LIBM ? sl_libm_log10(v) : sl_log10(v)) : v == 0 ? -INFINITY : NAN;
        }
        break;
    default:
        for (i = 0; i < n; i++) out[i] = NAN;
    }
}

void sl_r_math1(int kind, int64_t n, const double *x, double *out) { r_math1_<false>(kind, n, x, out); }

void sl_r_math1_libm(int kind, int64_t n, const double *x, double *out) { r_math1_<true>(kind, n, x, out); }
