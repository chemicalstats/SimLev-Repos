/* core/slc_ueb_ana.h – Periodenrenditen der Überanpassungstests (SimLev core, seit 1.7.0)
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/ana_fuzz.R (gegen R 1.6.6) und der Katalog (statistik, forschung).
 *
 * Inhalt:     sl_ana_period_returns.
 */
#ifndef SLC_UEB_ANA_H
#define SLC_UEB_ANA_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Periodenrenditen: Perioden = Zeilenläufe bis last[g] (1-basiert, streng aufsteigend, last[G - 1] = n; von
 * sl_kal_period_last); out[g, j] = expm1(Summe log1p(R[i, j])) über die Zeilen der Periode. R n x N, out G x N.
 * Längen: n_R = n N, cap_out >= G N (falsch: SL_EARG, „interner Fehler: sl_ana_period_returns: …“); last G. */
int sl_ana_period_returns(sl_ctx *cx, int64_t n, int64_t N, int64_t n_R, const double *R, int64_t G,
                          const int64_t *last, int64_t cap_out, double *out) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
