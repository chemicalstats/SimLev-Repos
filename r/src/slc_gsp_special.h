/* core/slc_gsp_special.h – Schnittstelle der C-Bibliothek slc (SimLev core): Normalverteilung und
 * Spezialfunktionen (lgamma, unvollständige Beta, t, logistisch)
 *
 * Verfahren:  siehe die Kerndateien slc_gsp_normal.cpp (erfc, pnorm, qnorm, dnorm) und slc_gsp_special.cpp
 *             (lgamma, unvollständige Beta, t, logistisch); jede nennt ihre Quellen.
 * Quellen:    Literatur je Kerndatei.
 * Konstanten: keine im Kopf (die Kerndateien nutzen core/slc_constants.h, erzeugt von core/gen_constants.py).
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: R 4.3.3 (nur Plausibilität).
 *
 * Eingebunden von slc.h und von jeder Datei, die Normalverteilung oder Spezialfunktionen benutzt. Regeln der
 * Schnittstelle: slc.h.
 */
#ifndef SLC_GSP_SPECIAL_H
#define SLC_GSP_SPECIAL_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ── Normalverteilung (slc_gsp_normal.cpp) ─────────────────────────────────── */

double sl_erfc(double x) SL_NOTHROW;
double sl_pnorm1(double x, int lower) SL_NOTHROW;               /* Standardnormal, ein Wert */
double sl_qnorm1(double p, int lower) SL_NOTHROW;               /* Standardnormal, p in [0, 1] */
double sl_dnorm1(double x, int give_log) SL_NOTHROW;
int    sl_erfc_v(sl_ctx *cx, int64_t n, const double *x, double *out) SL_NOTHROW;
int    sl_pnorm(sl_ctx *cx, int64_t n, const double *x, double mu, double sd, int lower, double *out) SL_NOTHROW;
int    sl_qnorm(sl_ctx *cx, int64_t n, const double *p, double mu, double sd, int lower, double *out) SL_NOTHROW;
int    sl_dnorm(sl_ctx *cx, int64_t n, const double *x, double mu, double sd, int give_log, double *out) SL_NOTHROW;

/* ── lgamma, unvollständige Beta, t, logistisch (slc_gsp_special.cpp) ──────── */

int    sl_lgamma(sl_ctx *cx, int64_t n, const double *x, double *out) SL_NOTHROW;
int    sl_pbeta(sl_ctx *cx, int64_t n, const double *x, double a, double b, int lower, double *out) SL_NOTHROW;
int    sl_pt(sl_ctx *cx, int64_t n, const double *t, double df, int lower, double *out) SL_NOTHROW;
int    sl_qt(sl_ctx *cx, int64_t n, const double *p, double df, int lower, double *out) SL_NOTHROW;
int    sl_plogis(sl_ctx *cx, int64_t n, const double *x, double *out) SL_NOTHROW;
int    sl_qlogis(sl_ctx *cx, int64_t n, const double *p, double *out) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GSP_SPECIAL_H */
