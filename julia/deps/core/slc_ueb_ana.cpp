/* core/slc_ueb_ana.cpp – Signal-Analyse und Periodenrenditen (SimLev core, seit 1.7.0; Schnittstelle slc_ueb_ana.h)
 * Rechenwege von SimLev 1.6.6 (R signal_analysis, .sl_welch_test, .sl_poly_fit, .of_returns), Ausdruck für Ausdruck.
 */
#include "slc_ueb_ana.h"
#include "slc_gkx_internal.h"
#include "slc_gnu_num.h"
#include "slc_gel_rbase.h"

#include <math.h>
#include <stdlib.h>

extern "C" {

int sl_ana_period_returns(sl_ctx *cx, int64_t n, int64_t N, int64_t n_R, const double *R, int64_t G,
                          const int64_t *last, int64_t cap_out, double *out)
{
    static const char *fn = "sl_ana_period_returns";
    double *lg;
    int64_t g, i, j, a, s;
    if (n < 0 || N < 0 || G < 0 || (n == 0) != (G == 0) || (G > 0 && last[G - 1] != n))
        return sl_fail(cx, SL_EARG, "interner Fehler: ana_period_returns");
    if (slc_pruef_prod(cx, fn, "R", n, N, &s) != SL_OK || slc_pruef_len(cx, fn, "R", n_R, s) != SL_OK ||
        slc_pruef_prod(cx, fn, "out", G, N, &s) != SL_OK || slc_pruef_cap(cx, fn, "out", cap_out, s) != SL_OK)
        return cx->status;
    for (g = 0; g < G; g++)
        if (last[g] < 1 || (g > 0 && last[g] <= last[g - 1])) return sl_fail(cx, SL_EARG, "interner Fehler: ana_period_returns");
    lg = (double *) malloc((size_t) (n + 1) * sizeof(double));
    if (!lg) return sl_fail(cx, SL_ENOMEM, "ana_period_returns: kein Speicher");
    for (j = 0; j < N; j++) {
        sl_r_math1(SL_R_LOG1P, n, R + n * j, lg);
        for (g = 0, a = 0; g < G; g++) {
            slc_acc s;
            slc_acc_init(&s, 0.0);
            for (i = a; i < last[g]; i++) slc_acc_add(&s, lg[i]);
            out[g + G * j] = slc_acc_val(&s);
            a = last[g];
        }
        sl_r_math1(SL_R_EXPM1, G, out + G * j, out + G * j);
        SL_POLL(cx, j);
    }
    free(lg);
    return SL_OK;
}
}  // extern "C"
