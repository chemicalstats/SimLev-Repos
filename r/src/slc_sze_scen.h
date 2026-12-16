/* core/slc_sze_scen.h – Krisenfenster der Szenarioanalyse (SimLev core, seit 1.7.0)
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/dep_fuzz.R, scen_fuzz.R und ep_fuzz.R (gegen R 1.6.6), copula_fuzz.R,
 *             vine_fuzz.R und der Katalog (planung, copula, vine).
 *
 * Inhalt:     sl_scen_crisis.
 */
#ifndef SLC_SZE_SCEN_H
#define SLC_SZE_SCEN_H

#include <stdint.h>

#include "slc.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Krisenfenster: P n x k gefüllte Kurse (Zeilen aufsteigend nach day), w k Gewichte (normiert im Kern auf Summe 1),
 * cs/ce nc Tage von Beginn und Ende; handel NULL (jede Zeile; andere Werte bis zur Korrekturstufe interner Fehler).
 * ok nc: 0 = übersprungen (außerhalb, Fenster ohne zwei Zeilen, fehlender Startkurs einer Anlage mit Gewicht != 0);
 * se nc x 2: erste und letzte Zeile (1-basiert); res nc x (4 + k) spaltenweise: portfolio (Prozent), max_drawdown
 * (Prozent), days_to_recover, days_to_recover_rebalanced (NA ohne rebalance), je Anlage die Rendite im Fenster
 * (Prozent). */
int sl_scen_crisis(sl_ctx *cx, int64_t n, int64_t k, const double *P, const double *day, const double *w, int64_t nc,
                   const double *cs, const double *ce, int rebalance, const unsigned char *handel, unsigned char *ok,
                   int32_t *se, double *res) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
