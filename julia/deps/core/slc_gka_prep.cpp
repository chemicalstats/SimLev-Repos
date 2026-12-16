/* core/slc_gka_prep.cpp – Kalenderauffüllung von simulation() (SimLev core, seit 1.6.0;
 *                         Schnittstelle slc_gka_prep.h)
 * Inhalt:     sl_cal_index, sl_cal_fill_real, sl_cal_fill_int.
 * Verfahren:  Kalenderauffüllung (bis 1.5.2: R merge() über die Datumsspalte, Python und Julia je eine
 *               Schleife): Zeile je Kalendertag über die ganzzahlige Tagesnummer, Spalten auf das Raster
 *               kopieren, fehlende Tage NA; Zahlen danach LOCF (NA und NaN fehlen; führende Lücken mit dem
 *               ersten Wert; nur fehlende Werte: unverändert), logische Werte NA -> FALSE bzw. TRUE (.filled).
 * Quellen:    IEEE 754-2008, Abschnitt 6.2 (NaN-Weitergabe).
 * Konstanten: keine.
 * Reinraum:   eigener SimLev-Code (Regeln der früheren Datei r/R/sim_prepare.R von SimLev 1.5.2); kein
 *             Code aus R oder Paketen.
 * Prüforakel: R 1.5.2 (Gleichlauf: prep_fuzz.R).
 */
#include "slc_gkx_internal.h"
#include "slc_gka_prep.h"
#include "slk_gkx_na.h"

#include <limits.h>
#include <math.h>
#include <string.h>

/* ── Kalenderauffüllung ── */

int sl_cal_index(sl_ctx *cx, int64_t n, const double *day, double d0, int64_t nd, int64_t *src)
{
    int64_t i, j;
    if (n < 0 || nd < 0) return sl_fail(cx, SL_EARG, "cal_index: negative Länge");
    for (j = 0; j < nd; j++) src[j] = -1;
    for (i = 0; i < n; i++) {
        double z = day[i] - d0;
        if (!(z >= 0 && z < (double) nd)) continue;
        j = (int64_t) z;
        if ((double) j == z) src[j] = i;
    }
    return SL_OK;
}

void sl_cal_fill_real(int64_t nd, const int64_t *src, const double *x, int locf, double *out)
{
    const double na = slc_na_real();
    int64_t j, first = -1, last;
    for (j = 0; j < nd; j++) out[j] = src[j] >= 0 ? x[src[j]] : na;
    if (!locf) return;
    for (j = 0; j < nd && first < 0; j++) if (!isnan(out[j])) first = j;
    if (first < 0) return;                                  /* nur fehlende Werte: unverändert */
    last = first;
    for (j = 0; j < nd; j++) {
        if (!isnan(out[j])) last = j;
        else out[j] = out[last];                            /* führende Lücken: last = first */
    }
}

void sl_cal_fill_int(int64_t nd, const int64_t *src, const int *x, int mode, int fill, int *out)
{
    int64_t j, first = -1, last;
    for (j = 0; j < nd; j++) out[j] = src[j] >= 0 ? x[src[j]] : INT_MIN;
    if (mode == 2) {
        for (j = 0; j < nd; j++) if (out[j] == INT_MIN) out[j] = fill;
        return;
    }
    if (mode != 1) return;
    for (j = 0; j < nd && first < 0; j++) if (out[j] != INT_MIN) first = j;
    if (first < 0) return;
    last = first;
    for (j = 0; j < nd; j++) {
        if (out[j] != INT_MIN) last = j;
        else out[j] = out[last];
    }
}
