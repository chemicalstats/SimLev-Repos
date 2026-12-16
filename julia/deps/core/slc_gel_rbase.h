/* core/slc_gel_rbase.h – Schnittstelle Potenz und Elementarfunktionen mit R-Regeln (SimLev core)
 * Inhalt:     sl_r_pow, sl_r_pow1, sl_r_pow1_libm, sl_r_pow_rec, sl_r_math1, sl_r_math1_libm, sl_r_log1
 *             (Umsetzung in slc_gel_rbase.cpp).
 * Zweck:      Python (simlev._ext) und Julia (ccall auf libslc) bildeten diese Grundfunktionen von R
 *             je für sich nach (python/simlev/_r/, julia/src/r/); seit 1.2.0 rechnen beide mit diesen
 *             Kernen; Kopien auch in r/src/ (core/dateien.tsv); nicht von slc.h eingebunden.
 * NA:         ein Zustand "fehlend" (x != x); die Kerne unterscheiden nicht zwischen NA und NaN (bis 1.6.6 wie R).
 * Herkunft:           siehe slc_gel_rbase.cpp
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R, ≥ 10.000 Fälle je Kern).
 */
#ifndef SLC_GEL_RBASE_H
#define SLC_GEL_RBASE_H

#include <math.h>
#include <stdint.h>
#include <string.h>

#include "slc_gkx_ctx.h"
#include "slc_gel_elem.h"

#ifdef __cplusplus
extern "C" {
#endif

/* x ^ y elementweise (R's Operator ^ für Doubles); y mit Länge 1. Mit sl_pow des Kerns; die Fassungen *_libm mit pow
 * der libm des Systems wie R (seit 1.7.0, nur für die Nachbauten von R's ^ in den Sprachschichten: R-Ausdrücke,
 * Grafik, rnum.r_pow in Python und Julia) */
void   sl_r_pow(int64_t n, const double *x, double y, double *out) SL_NOTHROW;
double sl_r_pow1(double x, double y) SL_NOTHROW;
double sl_r_pow1_libm(double x, double y) SL_NOTHROW;
/* mit Recycling; *nwarn: Zahl der Warnungen (-Inf)^y, y > 2^64. Länge: cap_out >= max(nx, ny) (0, wenn nx oder ny
 * nicht positiv ist). Rückgabe Status */
int    sl_r_pow_rec(sl_ctx *cx, int64_t nx, const double *x, int64_t ny, const double *y, int64_t cap_out, double *out,
                    int64_t *nwarn) SL_NOTHROW;
/* R's log für ein Double (arithmetic.c R_log über math1): x > 0 log(x), 0 -> -Inf, fehlendes x bleibt x, sonst
 * fehlend. Seit 1.6.3 eine Fassung für sl_r_math1, hmm_em (slk_por_research.h) und die Entnahme
 * (slk_ent_withdrawal.h). */
static inline double sl_r_log1(double x)
{
    if (x > 0) return sl_log(x);
    if (x == 0) return -INFINITY;
    if (isnan(x)) return x;
    return NAN;
}
void   sl_r_math1(int kind, int64_t n, const double *x, double *out) SL_NOTHROW;
void   sl_r_math1_libm(int kind, int64_t n, const double *x, double *out) SL_NOTHROW;   /* libm des Systems wie R */
typedef double (*sl_r_fn1)(double x, void *info);

/* ── Innere Rechenfunktionen (nur für den Kern; ohne Längenprüfung) ─────────────── */

/* wie sl_r_pow_rec (slc_gel_rbase.cpp); Rückgabe die Zahl der Warnungen */
int64_t slc_r_pow_rec(int64_t nx, const double *x, int64_t ny, const double *y, double *out) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GEL_RBASE_H */
