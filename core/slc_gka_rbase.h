/* core/slc_gka_rbase.h – Schnittstelle Kalenderumrechnung Tagesnummer ↔ Jahr, Monat, Tag (SimLev core)
 * Inhalt:     sl_r_civil_from_days, sl_r_days_from_civil (Umsetzung in slc_gka_rbase.cpp).
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R).
 */
#ifndef SLC_GKA_RBASE_H
#define SLC_GKA_RBASE_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

void    sl_r_civil_from_days(int64_t z, int64_t *y, int *m, int *d) SL_NOTHROW;
int64_t sl_r_days_from_civil(int64_t y, int m, int d) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GKA_RBASE_H */
