/* core/slc_sze_scen.h – Krisenfenster der Szenarioanalyse (SimLev core, seit 1.7.0)
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/dep_fuzz.R, scen_fuzz.R und ep_fuzz.R (gegen R 1.6.6), copula_fuzz.R,
 *             vine_fuzz.R und der Katalog (planung, copula, vine).
 *
 * Inhalt:     sl_scen_crisis.
 */
#ifndef SLC_SZE_SCEN_H
#define SLC_SZE_SCEN_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Krisenfenster: P n x k gefüllte Kurse (Zeilen aufsteigend nach day), w k Gewichte (normiert im Kern auf Summe 1),
 * cs/ce nc Tage von Beginn und Ende; handel NULL (jede Zeile; andere Werte bis zur Korrekturstufe interner Fehler).
 * ok nc: 0 = übersprungen (außerhalb, Fenster ohne zwei Zeilen, fehlender Startkurs einer Anlage mit Gewicht != 0);
 * se nc x 2: erste und letzte Zeile (1-basiert); res nc x (4 + k) spaltenweise: portfolio (Prozent), max_drawdown
 * (Prozent), days_to_recover, days_to_recover_rebalanced (NA ohne rebalance), je Anlage die Rendite im Fenster
 * (Prozent). Längen: n_P = n k, n_ce = nc, n_handel = 0 (handel NULL), cap_se mindestens 2 nc, cap_res mindestens
 * (4 + k) nc (falsch: interner Fehler). */
int sl_scen_crisis(sl_ctx *cx, int64_t n, int64_t k, int64_t n_P, const double *P, const double *day, const double *w,
                   int64_t nc, const double *cs, int64_t n_ce, const double *ce, int rebalance, int64_t n_handel,
                   const unsigned char *handel, unsigned char *ok, int64_t cap_se, int32_t *se, int64_t cap_res,
                   double *res) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
