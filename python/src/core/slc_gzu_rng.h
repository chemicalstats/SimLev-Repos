/* core/slc_gzu_rng.h – Schnittstelle der C-Bibliothek slc (SimLev core): Zufallsgenerator xoshiro256** und
 * Ziehungen
 *
 * Verfahren:  siehe die Kerndateien slc_gzu_rng.cpp (Zufallsgenerator, SplitMix64-Seeding, Sprung) und
 *             slc_gzu_sample.cpp (ganze Zahlen, Stichproben, normal, exponentiell, geometrisch, Gamma,
 *             Chi-Quadrat, Länderblöcke); jede nennt ihre Quellen.
 * Quellen:    Literatur je Kerndatei.
 * Konstanten: keine im Kopf (die Kerndateien nutzen core/slc_constants.h, erzeugt von core/gen_constants.py).
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: siehe die Kerndateien.
 *
 * Eingebunden von slc.h und von jeder Datei, die den Generator oder die Ziehungen benutzt. Regeln der
 * Schnittstelle: slc.h.
 */
#ifndef SLC_GZU_RNG_H
#define SLC_GZU_RNG_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ── Zufallsgenerator xoshiro256** (slc_gzu_rng.cpp) ───────────────────────── */

typedef struct sl_rng { uint64_t s[4]; } sl_rng;     /* 32 Byte, Host-Bytereihenfolge */

uint64_t sl_splitmix64(uint64_t *x) SL_NOTHROW;                 /* nächste Ausgabe, x rückt um gamma vor */
void     sl_rng_seed(sl_rng *r, int64_t seed) SL_NOTHROW;       /* Zustand = 4 Ausgaben von SplitMix64(seed) */
void     sl_rng_seed_entropy(sl_rng *r, uint64_t t_ns, uint64_t pid, uint64_t counter) SL_NOTHROW;
uint64_t sl_rng_next(sl_rng *r) SL_NOTHROW;
void     sl_rng_jump(sl_rng *r) SL_NOTHROW;                     /* 2^128 Schritte weiter */
int      sl_rng_streams(sl_ctx *cx, const sl_rng *base, int64_t n, sl_rng *out) SL_NOTHROW; /* out[i] = J^(i+1)(base) */
int32_t  sl_rng_seed31(sl_rng *global) SL_NOTHROW;              /* nächster Startwert 0 ... 2^31-1: next() >> 33 */
double   sl_unif01(sl_rng *r) SL_NOTHROW;                       /* (floor(x / 2^11) + 1/2) 2^-53, höchstens 1 - 2^-53: in (0, 1) */
int      sl_runif(sl_ctx *cx, sl_rng *r, int64_t n, double a, double b, double *out) SL_NOTHROW;

/* ── Ziehungen (slc_gzu_sample.cpp) ─────────────────────────────────────────── */

int64_t sl_rint(sl_rng *r, int64_t n) SL_NOTHROW;               /* gleichverteilt in [0, n), n >= 1 */
/* Länge: n_prob = n (prob NULL: 0) */
int sl_sample(sl_ctx *cx, sl_rng *r, int64_t n, int64_t size, int replace,
              int64_t n_prob, const double *prob /* NULL */, int32_t *out /* 1-basiert */) SL_NOTHROW;
int sl_rnorm(sl_ctx *cx, sl_rng *r, int64_t n, double mu, double sd, double *out) SL_NOTHROW;
int sl_rexp(sl_ctx *cx, sl_rng *r, int64_t n, double rate, double *out) SL_NOTHROW;
int sl_rgeom(sl_ctx *cx, sl_rng *r, int64_t n, double p, double *out) SL_NOTHROW;
int sl_rgamma(sl_ctx *cx, sl_rng *r, int64_t n, double shape, double scale, double *out) SL_NOTHROW;
int sl_rchisq(sl_ctx *cx, sl_rng *r, int64_t n, double df, double *out) SL_NOTHROW;
/* Länderblöcke von bootstrap_pooled (seit 1.6.5): n Pfade zu nper Perioden; je Block Land
 * sample(nc, 1, prob = cw), Länge 1 + rgeom(1, 1 / L), Startzeile sample(nr[Land], 1) (dieselben Züge in derselben
 * Reihenfolge wie die Schleife der Sprachen bis 1.6.4); ctry, row je nper x n (spaltenweise, 1-basiert).
 * Längen: n_cw = nc, cap_ctry und cap_row >= nper n */
int sl_pooled_draw(sl_ctx *cx, sl_rng *r, int64_t nc, const int64_t *nr, int64_t n_cw, const double *cw, double L,
                   int64_t nper, int64_t n, int64_t cap_ctry, int32_t *ctry, int64_t cap_row, int32_t *row) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GZU_RNG_H */
