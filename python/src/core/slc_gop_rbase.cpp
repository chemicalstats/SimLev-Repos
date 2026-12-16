/* core/slc_gop_rbase.cpp – Nullstellensuche wie R_zeroin2 hinter stats::uniroot (SimLev core)
 * Inhalt:     sl_r_zeroin2.
 * Verfahren:  zeroin2: Brent-Verfahren (inverse quadratische bzw. lineare Interpolation mit
 *             Bisektion als Rückfall) wie R_zeroin2 hinter stats::uniroot, Schritt für Schritt in derselben
 *             Rechenfolge.
 * Quellen:    R-Hilfeseiten (R 4.3.3: ?uniroot).
 * long double: keines (seit 1.7.0).
 * Herkunft:           übersetzt aus R 4.3.3, src/library/stats/src/zeroin.c (R_zeroin2; dort: aus Netlib
 *                     c/brent.shar, Brents Prozedur zero, R. P. Brent, Algorithms for Minimization without
 *                     Derivatives, 1973), über die frühere Port-Funktion r_zeroin2 (julia/src/r/rnum.jl)
 * Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation
 *                     (laut Kopf der jeweiligen R-Quelle)
 * Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
 * Änderungen:         C99 ohne R-Datenstrukturen, gemeinsamer Kern für R, Python und Julia (Kopien in
 *                     r/src/, python/src/core/, julia/deps/core/; core/dateien.tsv).
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R).
 */
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_gop_rbase.h"
#include "slc_gel_rbase.h"
#include "slc_gka_rbase.h"
#include "slc_gla_rbase.h"
#include "slc_gnu_rbase.h"

#include <float.h>
#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"


/* R_zeroin2 (stats/src/zeroin.c) über den Port julia/src/r/rnum.jl (r_zeroin2): a, b Klammer, c Gegenpunkt
 * mit f(c) von anderem Vorzeichen als f(b); je Schritt inverse quadratische (a != c) bzw. lineare
 * Interpolation, wenn sie innerhalb von 3/4 der Klammer und unter der Hälfte des vorletzten Schritts bleibt,
 * sonst Bisektion; Schritte mindestens tol_act = 2 eps |b| + tol/2. Rechenfolge wie R (-ffp-contract=off). */
double sl_r_zeroin2(sl_r_fn1 f, void *info, double ax, double bx, double fa, double fb, double tol, int maxit,
                    int *iter)
{
    double a = ax, b = bx, c = a, fc = fa;
    int maxit_c = maxit + 1;
    if (fa == 0.0) { *iter = 0; return a; }
    if (fb == 0.0) { *iter = 0; return b; }
    while (maxit_c != 0) {
        double prev_step, tol_act, new_step, p, q;
        maxit_c--;
        prev_step = b - a;
        if (fabs(fc) < fabs(fb)) {
            a = b; b = c; c = a;
            fa = fb; fb = fc; fc = fa;
        }
        tol_act = 2 * DBL_EPSILON * fabs(b) + tol / 2;
        new_step = (c - b) / 2;
        if (fabs(new_step) <= tol_act || fb == 0.0) {
            *iter = maxit - maxit_c;
            return b;
        }
        if (fabs(prev_step) >= tol_act && fabs(fa) > fabs(fb)) {
            double t1, cb, t2;
            cb = c - b;
            if (a == c) {
                t1 = fb / fa;
                p = cb * t1;
                q = 1.0 - t1;
            } else {
                q = fa / fc;
                t1 = fb / fc;
                t2 = fb / fa;
                p = t2 * (cb * q * (q - t1) - (b - a) * (t1 - 1.0));
                q = (q - 1.0) * (t1 - 1.0) * (t2 - 1.0);
            }
            if (p > 0.0) q = -q;
            else p = -p;
            if (p < (0.75 * cb * q - fabs(tol_act * q) / 2) && p < fabs(prev_step * q / 2))
                new_step = p / q;
        }
        if (fabs(new_step) < tol_act) new_step = new_step > 0.0 ? tol_act : -tol_act;
        a = b; fa = fb;
        b += new_step;
        fb = f(b, info);
        if ((fb > 0 && fc > 0) || (fb < 0 && fc < 0)) {
            c = a; fc = fa;
        }
    }
    *iter = -1;
    return b;
}
