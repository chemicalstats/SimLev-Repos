/* core/slc_kon_idx.h – gehebelte Reihe (series_leverage) (SimLev core, seit 1.7.0)
 * Inhalt:     sl_idx_leverage (Umsetzung in slc_kon_idx.cpp).
 * Zweck:      gehebelte Reihe an einer Stelle für R, Python und Julia (bis 1.6.6 je Sprache eine Fassung in
 *             series_leverage). Eingabeprüfung, Meldungen und Ergebnisobjekte bleiben in den Sprachen.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Zinsen, Renditen, Kosten in Prozent
 *             p. a.; Tage sind Tagesnummern (double, aufsteigend); Zeilen 1-basiert, 0 = keine. Datenabhängige Abbrüche
 *             kommen als Zeile in *bad zurück (die Sprache setzt den Text); fehlend heißt NA oder NaN.
 * Schnitt:    Füllen nur über sl_kal_spalte (slc_gka_kal.h; Kurse: Rolle Kurs, LOCF; Dividenden: Rolle Ereignis,
 *             fehlend -> 0).
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/idx_fuzz.R (gegen R 1.6.6) und der Katalog (daten, forschung).
 */
#ifndef SLC_KON_IDX_H
#define SLC_KON_IDX_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Gehebelte Reihe (series_leverage): idx n Indexwerte (Lücken füllt der Kern), day n Tage, rt n Zinsen in Prozent
 * p. a.; leverage, expense, spread (Prozent p. a.), start > 0. Ab der ersten Tagesrendite <= -100 % bleibt die Reihe bei
 * 0 (negative Werte -> 0). handel (n Werte oder NULL = jede Zeile; seit 1.7.0): Handelstage des Index; an Tagen ohne
 * Handel bleibt die Reihe beim Vorwert, die Rendite eines Handelstags läuft gegen den letzten Handelstag davor (Zeile 1
 * zählt als Anfang), Kosten und Zins über die Kalendertage seit diesem. Längen (idx trägt n): n_day = n_rt = n,
 * n_handel = n (0 bei NULL). */
int sl_idx_leverage(sl_ctx *cx, int64_t n, const double *idx, int64_t n_day, const double *day, int64_t n_rt,
                    const double *rt, int64_t n_handel, const int *handel, double leverage, double expense,
                    double spread, double start, double *out) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
