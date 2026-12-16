/* core/slc_gla_rbase.cpp – lineare und konstante Interpolation wie stats::approx (SimLev core)
 * Inhalt:     sl_r_approx (Eingang mit Längenprüfung), slc_r_approx (Rechnung).
 * Verfahren:  approx: Interpolation je Ausgabepunkt wie R_approxfun/approx1 hinter stats::approx und
 *             approxfun (nach der Aufbereitung von x und y in der Sprache): Bisektion des Intervalls,
 *             linear y_i + (y_j − y_i)((v − x_i)/(x_j − x_i)) bzw. konstant f1 y_i + f2 y_j (Summand 0,
 *             wenn das Gewicht 0 ist); außerhalb yleft/yright, NA/NaN in v bleibt v.
 * Quellen:    R-Hilfeseiten (R 4.3.3: ?approx).
 * long double: keines (seit 1.7.0).
 * Herkunft:           übersetzt aus R 4.3.3, src/library/stats/src/approx.c (approx1, R_approxfun; seit
 *                     1.5.0), über die Port-Funktion python/simlev/_r/stats_smooth.py (_approx_core)
 * Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation
 *                     (laut Kopf der jeweiligen R-Quelle)
 * Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
 * Änderungen:         C++17 ohne R-Datenstrukturen, gemeinsamer Kern für R, Python und Julia (Kopien in
 *                     r/src/, python/src/core/, julia/deps/core/; core/dateien.tsv).
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R).
 */
#include "slc_gkx_internal.h"
#include "slc_gla_rbase.h"


/* approx1/R_approxfun (stats/src/approx.c) über den Port python/simlev/_r/stats_smooth.py (_approx_core):
 * x aufsteigend ohne NA (Länge n), y gleich lang; je v = xout[k] Bisektion i < j mit x[i] <= v <= x[j]. */
static double approx1(double v, const double *x, const double *y, int64_t n, int method, double yleft,
                      double yright, double f1, double f2)
{
    int64_t i = 0, j = n - 1;
    if (!n) return NAN;
    if (v < x[i]) return yleft;
    if (v > x[j]) return yright;
    while (i < j - 1) {
        int64_t ij = (i + j) / 2;
        if (v < x[ij]) j = ij; else i = ij;
    }
    if (v == x[j]) return y[j];
    if (v == x[i]) return y[i];
    if (method == 1) return y[i] + (y[j] - y[i]) * ((v - x[i]) / (x[j] - x[i]));
    return (f1 != 0.0 ? y[i] * f1 : 0.0) + (f2 != 0.0 ? y[j] * f2 : 0.0);
}

void slc_r_approx(int64_t n, const double *x, const double *y, int64_t nout, const double *xout, int method,
                  double yleft, double yright, double f, double *yout)
{
    const double f2 = f, f1 = 1 - f;
    for (int64_t k = 0; k < nout; k++)
        yout[k] = isnan(xout[k]) ? xout[k] : approx1(xout[k], x, y, n, method, yleft, yright, f1, f2);
}

int sl_r_approx(sl_ctx *cx, int64_t n, const double *x, int64_t n_y, const double *y, int64_t nout,
                const double *xout, int method, double yleft, double yright, double f, double *yout)
{
    int64_t s;
    if (slc_pruef_prod(cx, "sl_r_approx", "y", n, 1, &s) != SL_OK ||     /* n < 0 ist ein Fehler */
        slc_pruef_len(cx, "sl_r_approx", "y", n_y, s) != SL_OK)
        return cx->status;
    slc_r_approx(n, x, y, nout, xout, method, yleft, yright, f, yout);
    return SL_OK;
}
