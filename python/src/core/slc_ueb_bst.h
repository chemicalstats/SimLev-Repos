/* core/slc_ueb_bst.h – Richtung der Kennzahlen im gepaarten Vergleich von summary() einer Studie (SimLev core, seit 1.7.0)
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Datenabhängige Meldungen kommen als
 *             Code zurück (die Sprache setzt den Text an der bisherigen Stelle). Kein Zufall.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/bst_fuzz.R (gegen R 1.6.6) und der Katalog (bootstrap, entnahme).
 *
 * Inhalt:     sl_bst_richtung.
 */
#ifndef SLC_UEB_BST_H
#define SLC_UEB_BST_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Richtung einer Kennzahl im gepaarten Vergleich: 1 = kleiner ist besser, 0 = größer ist besser; regel 0 wie bis 1.6.6
 * (Drawdown-Kennzahlen kleiner), regel 1 (seit 1.7.0, summary() einer Studie) zusätzlich sd, lpm, taxes kleiner und 2 =
 * neutral für Kennzahlen ohne feste Richtung (Anteil der Pfade mit größerem Wert) */
int sl_bst_richtung(const char *metric, int regel) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
