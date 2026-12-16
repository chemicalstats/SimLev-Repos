/* core/slc_gka_rbase.cpp – Kalenderumrechnung Tagesnummer ↔ Jahr, Monat, Tag (SimLev core)
 * Inhalt:     sl_r_civil_from_days, sl_r_days_from_civil (Herkunft, Rechte und Verfahren im Block unten).
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R).
 */
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_gka_rbase.h"
#include "slc_gel_rbase.h"
#include "slc_gla_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gop_rbase.h"

#include <float.h>
#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"


/*
 * Teil:               sl_r_civil_from_days, sl_r_days_from_civil, sl_r_fdiv (slc_gka_rbase.h und slc_gnu_rbase.h); seit 1.6.3 hier
 *                     statt in slc_gka_rbase_date.cpp und als Kopie in der früheren Datei slc_prep.cpp
 * Herkunft:           übersetzt aus H. Hinnant, chrono-Compatible Low-Level Date Algorithms,
 *                     https://howardhinnant.github.io/date_algorithms.html
 * Rechte:             gemeinfrei ("Consider these donated to the public domain.")
 * Lizenz der Vorlage: keine (gemeinfrei)
 * Änderungen:         int64_t mit Abrundungsdivision sl_r_fdiv statt der Fallunterscheidung für
 *                     negative Werte.
 */
void sl_r_civil_from_days(int64_t z, int64_t *y, int *m, int *d)
{
    z += 719468;
    const int64_t era = sl_r_fdiv(z, 146097);
    const int64_t doe = z - era * 146097;                                  /* 0 .. 146096 */
    const int64_t yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    const int64_t doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const int64_t mp = (5 * doy + 2) / 153;
    *d = (int) (doy - (153 * mp + 2) / 5 + 1);
    *m = (int) (mp < 10 ? mp + 3 : mp - 9);
    *y = yoe + era * 400 + (*m <= 2);
}

int64_t sl_r_days_from_civil(int64_t y, int m, int d)
{
    y -= m <= 2;
    const int64_t era = sl_r_fdiv(y, 400);
    const int64_t yoe = y - era * 400;
    const int64_t doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
    const int64_t doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + doe - 719468;
}
