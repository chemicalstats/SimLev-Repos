/* core/slc_ueb_bst.cpp – Richtung der Kennzahlen im gepaarten Vergleich von summary() einer Studie (SimLev core, seit 1.7.0; Schnittstelle slc_ueb_bst.h)
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz).
 * Prüfung:    tests/werkzeuge/gleichlauf/bst_fuzz.R gegen R 1.6.6, Katalog (bootstrap).
 *
 * Inhalt:     sl_bst_richtung.
 */
#include "slc_ueb_bst.h"
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"   /* slc_sum (seit 1.7.1) */
#include "slc_gla_linalg.h"
#include "slc_models.h"
#include "slc_gel_rbase.h"
#include "slc_gka_rbase.h"
#include "slc_gla_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gop_rbase.h"
#include "slc_gnu_rbase2.h"

#include <algorithm>
#include <limits.h>
#include <math.h>
#include <new>
#include <stdlib.h>
#include <string.h>
#include <vector>

extern "C" {

int sl_bst_richtung(const char *metric, int regel)
{
    /* regel 1 (seit 1.7.0, summary() einer Studie): sd, lpm und taxes kleiner ist besser, Kennzahlen ohne klare Richtung
       (auch eigene) neutral 2 (Anteil der Pfade mit größerem Wert); regel 0 wie bis 1.6.6: die Drawdown-Kennzahlen
       kleiner, alle übrigen größer ist besser (param_plateau) */
    static const char *const kleiner[] = {"max_drawdown", "avg_drawdown", "dd_q50", "dd_q90", "ulcer_index",
                                          "longest_drawdown"};
    static const char *const kleiner1[] = {"sd", "lpm", "taxes"};
    static const char *const groesser[] = {"cagr", "ttwror", "final_value", "sharpe", "sortino", "calmar", "omega",
                                           "mean"};
    if (metric == NULL) return regel == 1 ? 2 : 0;
    for (size_t i = 0; i < sizeof kleiner / sizeof kleiner[0]; i++) if (strcmp(metric, kleiner[i]) == 0) return 1;
    if (regel != 1) return 0;
    for (size_t i = 0; i < sizeof kleiner1 / sizeof kleiner1[0]; i++) if (strcmp(metric, kleiner1[i]) == 0) return 1;
    for (size_t i = 0; i < sizeof groesser / sizeof groesser[0]; i++) if (strcmp(metric, groesser[i]) == 0) return 0;
    return 2;
}
}  // extern "C"
