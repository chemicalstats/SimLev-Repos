/* core/slc_gop_rbase.h – Schnittstelle Nullstellensuche wie R_zeroin2 (SimLev core)
 * Inhalt:     sl_r_zeroin2 (Umsetzung in slc_gop_rbase.cpp; Zielfunktion vom Typ sl_r_fn1, unten);
 *             benutzt von der Auswertung slk_sim_evaluate.h.
 * Herkunft:           siehe slc_gop_rbase.cpp
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R).
 */
#ifndef SLC_GOP_RBASE_H
#define SLC_GOP_RBASE_H

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef double (*sl_r_fn1)(double x, void *info);
double sl_r_zeroin2(sl_r_fn1 f, void *info, double ax, double bx, double fa, double fb, double tol, int maxit,
                    int *iter) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GOP_RBASE_H */
