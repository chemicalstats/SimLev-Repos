/* core/slc_gfe_msgarch.cpp – gleitender Mittelwert sl_roll_mean (SimLev core)
 * Inhalt:     sl_roll_mean (Schnittstelle slc_gfe_boot.h): gleitender Mittelwert über w Werte mit laufender Summe nach
 *             der Summenregel des Kerns (slk_gnu_la.h, nur endliche Werte), Neuaufbau der Summe in festen Abständen;
 *             auch für roll_mean_core (slk_gfe_research.h).
 * Quellen:    Neumaier, A. (1974). ZAMM 54(1), 39–51 (kompensierte Summe, über slk_gnu_la.h).
 * Reinraum:   eigener SimLev-Code; kein Code aus R oder Paketen.
 */
#include "slc_gkx_internal.h"
#include "slc_gfe_boot.h"
#include "slk_gnu_la.h"

static constexpr auto ROLLMEAN_NEUAUFBAU = 4096;
static constexpr auto ROLLMEAN_NEUAUFBAU_REST = 4095;

/* ── univariates Gauß-HMM (wie .hmm_em, .hmm_init_rank, .hmm_viterbi) ───── */

/* gleitender Mittelwert (slc_gfe_boot.h; seit 1.6.3 auch für roll_mean_core in slk_por_research.h) */
void sl_roll_mean(int64_t m, const double *x, int w, double gap, double *out)
{
    slc_acc acc;                          /* laufende Summe nach der Summenregel (nur endliche Werte) */
    int bad = 0;
    int64_t i, k;
#define RM_ADD(v) slc_acc_add(&acc, (v))
    slc_acc_init(&acc, 0.0);
    for (i = 0; i < m; i++) out[i] = gap;
    if (w < 1 || w > m) return;
    for (k = 0; k < w; k++) { if (isfinite(x[k])) RM_ADD(x[k]); else ++bad; }
    out[w - 1] = bad ? gap : slc_acc_val(&acc) / w;
    for (i = w; i < m; ++i) {
        if ((i - w) % ROLLMEAN_NEUAUFBAU == ROLLMEAN_NEUAUFBAU_REST) {
            slc_acc_init(&acc, 0.0); bad = 0;
            for (k = i - w + 1; k <= i; ++k) { if (isfinite(x[k])) RM_ADD(x[k]); else ++bad; }
        } else {
            if (isfinite(x[i])) RM_ADD(x[i]); else ++bad;
            if (isfinite(x[i - w])) RM_ADD(-x[i - w]); else --bad;
        }
        out[i] = bad ? gap : slc_acc_val(&acc) / w;
    }
#undef RM_ADD
}
