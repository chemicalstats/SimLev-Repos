/* core/slc_gka_rbase.h – Schnittstelle Kalenderumrechnung Tagesnummer ↔ Jahr, Monat, Tag (SimLev core)
 * Inhalt:     sl_r_civil_from_days, sl_r_days_from_civil (Umsetzung in slc_gka_rbase.cpp); Typ sl_r_fn1
 *             (Zielfunktion von sl_r_zeroin2, slc_gop_rbase.h).
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R).
 */
#ifndef SLC_GKA_RBASE_H
#define SLC_GKA_RBASE_H

#include <math.h>
#include <stdint.h>
#include <string.h>

#include "slc.h"
#include "slc_gel_elem.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef double (*sl_r_fn1)(double x, void *info);

void    sl_r_civil_from_days(int64_t z, int64_t *y, int *m, int *d) SL_NOTHROW;
int64_t sl_r_days_from_civil(int64_t y, int m, int d) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_RBASE_H */
