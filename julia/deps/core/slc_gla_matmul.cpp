/* core/slc_gla_matmul.cpp – Matrixprodukt A B, X'Y, X Y' (SimLev core)
 * Verfahren:  C_ij = sum_l A_il B_lj nach der Summenregel (slc_sum, seit 1.7.0); je Element beginnt die
 *             Summe mit 0.0 und läuft in aufsteigender Reihenfolge von l (alle drei Produkte je Element
 *             (i, j) als eigene Summe; bis 1.6.6 A B und X Y' spaltenweise mit einfacher Summe).
 *             Ohne fast-math und mit -ffp-contract=off ordnet der Compiler die Summen nicht um und
 *             zieht nicht zu fma zusammen. NaN und Inf folgen IEEE 754 (0 * Inf = NaN usw.).
 *             Fehlerschranke |C^ - C| <= k u |A||B| komponentenweise (Higham 2002, §3.5).
 * Quellen:    Higham, N. J. (2002). Accuracy and Stability of Numerical Algorithms, 2. Aufl., SIAM,
 *             §3.1 (Skalarprodukte), §3.5 (Matrixmultiplikation).
 *             Golub, G. H., Van Loan, C. F. (2013). Matrix Computations, 4. Aufl., §1.1.
 * Konstanten: keine.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: R 4.3.3 %*%, crossprod, tcrossprod (Referenz-BLAS; nur Plausibilität, relativ).
 */
#include "slc_gkx_internal.h"
#include "slc_gla_linalg.h"
#include "slk_gnu_la.h"

#include <stddef.h>

void slc_matmul(int64_t m, int64_t k, int64_t n, const double *A, const double *B, double *C)
{
    int64_t i, j, l;
    slc_sum s;
    for (j = 0; j < n; j++) {
        const double *b = B + (size_t) j * (size_t) k;
        for (i = 0; i < m; i++) {
            s = 0.0;
            for (l = 0; l < k; l++) s += A[(size_t) i + (size_t) l * (size_t) m] * b[l];
            C[(size_t) i + (size_t) j * (size_t) m] = s;
        }
    }
}

void slc_crossprod(int64_t m, int64_t k, int64_t n, const double *X, const double *Y, double *C)
{
    int64_t i, j, l;
    slc_sum s;
    const double *x, *y;
    for (j = 0; j < n; j++) {
        y = Y + (size_t) j * (size_t) m;
        for (i = 0; i < k; i++) {
            x = X + (size_t) i * (size_t) m;
            s = 0.0;
            for (l = 0; l < m; l++) s += x[l] * y[l];
            C[(size_t) i + (size_t) j * (size_t) k] = s;
        }
    }
}

void slc_tcrossprod(int64_t m, int64_t k, int64_t n, const double *X, const double *Y, double *C)
{
    int64_t i, j, l;
    slc_sum s;
    for (j = 0; j < n; j++) {
        for (i = 0; i < m; i++) {
            s = 0.0;
            for (l = 0; l < k; l++) s += X[(size_t) i + (size_t) l * (size_t) m] * Y[(size_t) j + (size_t) l * (size_t) n];
            C[(size_t) i + (size_t) j * (size_t) m] = s;
        }
    }
}

/* ── Eingänge mit Längenprüfung ── */

/* gemeinsame Prüfung: a (ra x ca) genau, b (rb x cb) genau, c (rc x cc) mindestens */
static int mm_pruef(sl_ctx *cx, const char *fn, const char *na, int64_t ra, int64_t ca, int64_t n_a, const char *nb,
                    int64_t rb, int64_t cb, int64_t n_b, int64_t rc, int64_t cc, int64_t cap_c)
{
    int64_t s;
    if (slc_pruef_prod(cx, fn, na, ra, ca, &s) != SL_OK || slc_pruef_len(cx, fn, na, n_a, s) != SL_OK)
        return cx->status;
    if (slc_pruef_prod(cx, fn, nb, rb, cb, &s) != SL_OK || slc_pruef_len(cx, fn, nb, n_b, s) != SL_OK)
        return cx->status;
    if (slc_pruef_prod(cx, fn, "C", rc, cc, &s) != SL_OK || slc_pruef_cap(cx, fn, "C", cap_c, s) != SL_OK)
        return cx->status;
    return SL_OK;
}

int sl_matmul(sl_ctx *cx, int64_t m, int64_t k, int64_t n, int64_t n_A, const double *A, int64_t n_B,
              const double *B, int64_t cap_C, double *C)
{
    if (mm_pruef(cx, "sl_matmul", "A", m, k, n_A, "B", k, n, n_B, m, n, cap_C) != SL_OK) return cx->status;
    slc_matmul(m, k, n, A, B, C);
    return SL_OK;
}

int sl_crossprod(sl_ctx *cx, int64_t m, int64_t k, int64_t n, int64_t n_X, const double *X, int64_t n_Y,
                 const double *Y, int64_t cap_C, double *C)
{
    if (mm_pruef(cx, "sl_crossprod", "X", m, k, n_X, "Y", m, n, n_Y, k, n, cap_C) != SL_OK) return cx->status;
    slc_crossprod(m, k, n, X, Y, C);
    return SL_OK;
}

int sl_tcrossprod(sl_ctx *cx, int64_t m, int64_t k, int64_t n, int64_t n_X, const double *X, int64_t n_Y,
                  const double *Y, int64_t cap_C, double *C)
{
    if (mm_pruef(cx, "sl_tcrossprod", "X", m, k, n_X, "Y", n, k, n_Y, m, n, cap_C) != SL_OK) return cx->status;
    slc_tcrossprod(m, k, n, X, Y, C);
    return SL_OK;
}
