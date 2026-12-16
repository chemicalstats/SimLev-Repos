/* core/slc_gfe_boot.h – Schnittstelle der C-Bibliothek slc (SimLev core): Fensterkerne (gleitender Mittelwert,
 * rollierende Volatilität)
 *
 * Verfahren:  siehe die Kerndateien slc_gfe_msgarch.cpp (gleitender Mittelwert sl_roll_mean) und slc_gfe_boot.cpp
 *             (rollierende Volatilität über Zeilen oder Kalendertage); jede nennt ihre Quellen.
 * Quellen:    Literatur je Kerndatei.
 * Konstanten: keine.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: siehe die Kerndateien.
 *
 * Eingebunden von slc_models.h (Nutzer in MS-GARCH, Bootstrap und den Research-Köpfen) und von jeder Datei, die diese
 * Erklärungen benutzt; bindet slc_gkx_ctx.h selbst ein. Regeln der Schnittstelle: slc.h.
 */
#ifndef SLC_GFE_BOOT_H
#define SLC_GFE_BOOT_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Gleitender Mittelwert über w Werte (inkl. aktueller Zeile;
 * Neumaier-Summe, alle 4096 Schritte neu aufgebaut): gap vor dem ersten vollen Fenster und bei nicht endlichem Wert
 * im Fenster. */
void sl_roll_mean(int64_t m, const double *x, int w, double gap, double *out) SL_NOTHROW;
/* ohne Zufall */
int sl_rolling_vol(sl_ctx *cx, int64_t n, const double *x, int window, double *vol) SL_NOTHROW;
/* seit 1.6.5: Fenster in Kalendertagen (day streng aufsteigend) */
int sl_rolling_vol_days(sl_ctx *cx, int64_t n, const double *x, const double *day, double days, double *vol)
    SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GFE_BOOT_H */
