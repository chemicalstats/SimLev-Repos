/* core/slc_sim_chk.h – Auslöser für das Ereignis-Rebalancing (SimLev core, seit 1.7.0)
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Datenabhängige Meldungen kommen als
 *             Code zurück (die Sprache setzt den Text an der bisherigen Stelle). Kein Zufall.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/chk_fuzz.R (gegen R 1.6.6) und der Katalog (wrapper, daten).
 *
 * Inhalt:     sl_trig_run.
 */
#ifndef SLC_SIM_CHK_H
#define SLC_SIM_CHK_H

#include <stdint.h>

#include "slc.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Auslöser: V n x nleaf Werte spaltenweise (NA/NaN = kein Wert), abs[j] 1 absolut / 0 relativ, thr[j] Schwelle in
 * Prozent (der Kern teilt durch 100), grp[j] 0 = eigener Auslöser, g >= 1 = UND-Gruppe g (alle Teile zugleich,
 * gemeinsame Fortschreibung). trig n (0/1) = ODER über alle eigenen Auslöser und Gruppen. Referenz = erster Wert ohne
 * NA; relativ ersetzt der erste Wert != 0 eine Referenz 0 ohne Auslösen. Absolut |v - ref| > thr + 1e-12 max(1, |ref|),
 * relativ |v / ref - 1| > thr + 1e-12. handel n (0 = kein Handelstag: die Zeile zählt wie NA) oder NULL.
 * regel 0: wie bis 1.6.6 (jeder eigene Auslöser und jede UND-Gruppe mit eigener Referenz). regel 1 (seit 1.7.0):
 * relativ löst nach einer Referenz 0 der erste Wert != 0 aus (Wiedereinstieg; nur die allererste Referenz kommt still
 * vom ersten Wert ohne NA), und nach jedem Auslöser schreiben alle Teile mit Wert ihre Referenz fort. */
int sl_trig_run(sl_ctx *cx, int64_t n, int64_t nleaf, const double *V, const unsigned char *abs, const double *thr,
                const int32_t *grp, int modus, int regel, const int *handel, unsigned char *trig) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
