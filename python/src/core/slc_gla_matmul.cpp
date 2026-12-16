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
#include "slk_gnu_la.h"

#include <stddef.h>

void sl_matmul(int m, int k, int n, const double *A, const double *B, double *C)
{
    int i, j, l;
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

void sl_crossprod(int m, int k, int n, const double *X, const double *Y, double *C)
{
    int i, j, l;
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

void sl_tcrossprod(int m, int k, int n, const double *X, const double *Y, double *C)
{
    int i, j, l;
    slc_sum s;
    for (j = 0; j < n; j++) {
        for (i = 0; i < m; i++) {
            s = 0.0;
            for (l = 0; l < k; l++) s += X[(size_t) i + (size_t) l * (size_t) m] * Y[(size_t) j + (size_t) l * (size_t) n];
            C[(size_t) i + (size_t) j * (size_t) m] = s;
        }
    }
}
