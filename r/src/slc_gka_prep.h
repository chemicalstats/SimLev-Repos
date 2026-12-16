/* core/slc_gka_prep.h – Kalenderauffüllung von simulation() (SimLev core, seit 1.6.0)
 * Inhalt:     sl_cal_index, sl_cal_fill_real, sl_cal_fill_int (Umsetzung in slc_gka_prep.cpp); Typ sl_range_fn.
 * Zweck:      Rechenarbeit, die bis 1.5.2 jede Sprache selbst erledigte (R, Python, Julia je eine Fassung), in
 *             einem Kern. Eingabeprüfung, Meldungen und Ergebnisobjekte bleiben in den Sprachen.
 * Bitgleich:  fehlende Werte nach IEEE (ein Zustand).
 */
#ifndef SLC_GKA_PREP_H
#define SLC_GKA_PREP_H

#include <stdint.h>

#include "slc.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*sl_range_fn)(void *arg, int64_t lo, int64_t hi, int part);

/* ── Kalenderauffüllung von simulation() (slc_gka_prep.cpp) ─────────────────────
 * day: n ganzzahlige Tagesnummern; src[j] (j = 0 ... nd-1, Tag d0 + j) = Zeile i (0-basiert) mit day[i] = d0 + j,
 * sonst -1 (doppelte Tage: die letzte Zeile). */
int  sl_cal_index(sl_ctx *cx, int64_t n, const double *day, double d0, int64_t nd, int64_t *src) SL_NOTHROW;
/* Spalte auf das Raster: out[j] = x[src[j]], fehlend NA_real_; locf != 0: danach LOCF mit R's Regeln von
 * .locf_fill (NA und NaN gelten als fehlend, führende Lücken mit dem ersten Wert, nur NA: unverändert) */
void sl_cal_fill_real(int64_t nd, const int64_t *src, const double *x, int locf, double *out) SL_NOTHROW;
/* ganze Zahlen und logische Werte (NA = INT_MIN): mode 0 fehlend NA; 1 danach LOCF; 2 fehlend und NA -> fill */
void sl_cal_fill_int(int64_t nd, const int64_t *src, const int *x, int mode, int fill, int *out) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_PREP_H */
