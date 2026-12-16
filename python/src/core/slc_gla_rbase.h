/* core/slc_gla_rbase.h – Schnittstelle Interpolation wie stats::approx (SimLev core)
 * Inhalt:     sl_r_approx, slc_r_approx (Umsetzung in slc_gla_rbase.cpp).
 * NA:         ein Zustand "fehlend" (x != x); die Kerne unterscheiden nicht zwischen NA und NaN (bis 1.6.6 wie R).
 * Herkunft:           siehe slc_gla_rbase.cpp
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R).
 */
#ifndef SLC_GLA_RBASE_H
#define SLC_GLA_RBASE_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* approx(x, y, xout, method, yleft, yright, f)$y nach der Aufbereitung (stats::approx, approxfun):
 * x aufsteigend ohne NA und y mit Länge n; method 1 linear, 2 konstant; NA/NaN in xout bleibt (seit 1.5.0).
 * Länge: n_y = n (n >= 0); Rückgabe: Status (SL_EARG bei falscher Länge) */
int    sl_r_approx(sl_ctx *cx, int64_t n, const double *x, int64_t n_y, const double *y, int64_t nout,
                   const double *xout, int method, double yleft, double yright, double f, double *yout) SL_NOTHROW;

/* ── Innere Rechenfunktionen (nur für den Kern; ohne Längenprüfung) ─────────────── */

/* wie sl_r_approx ohne Prüfung (y hat n Werte) */
void   slc_r_approx(int64_t n, const double *x, const double *y, int64_t nout, const double *xout, int method,
                    double yleft, double yright, double f, double *yout) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GLA_RBASE_H */
