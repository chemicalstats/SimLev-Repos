/* core/slk_gla_norm.h – interne Hilfe der linearen Algebra (SimLev core): euklidische Norm ohne Über- und Unterlauf
 * Quellen:    Neumaier, A. (1974). Rundungsfehleranalyse einiger Verfahren zur Summation endlicher
 *             Summen. ZAMM 54(1), 39–51.
 *             Higham, N. J. (2002). Accuracy and Stability of Numerical Algorithms, 2. Aufl., SIAM,
 *             Kap. 4 (Summation), §4.3.
 * Konstanten: keine.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: –
 *
 * Inhalt:     slc_nrm2.
 */
#ifndef SLK_GLA_NORM_H
#define SLK_GLA_NORM_H

#include <math.h>
#include <stdint.h>
#include <string.h>


/* Euklidische Norm ohne Über- und Unterlauf: Skalierung mit dem Betragsmaximum, kompensierte Summe */
static inline double slc_nrm2(int64_t n, const double *x, int64_t incx)
{
    double mx = 0.0, q;
    slc_acc a;
    int64_t i;
    for (i = 0; i < n; i++) if (fabs(x[i * incx]) > mx) mx = fabs(x[i * incx]);
    if (mx == 0.0 || !(mx <= 1.79769313486231570815e+308)) return mx;
    slc_acc_init(&a, 0.0);
    for (i = 0; i < n; i++) { q = x[i * incx] / mx; slc_acc_add(&a, q * q); }
    return mx * sqrt(slc_acc_val(&a));
}

#endif
