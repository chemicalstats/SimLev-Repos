/* core/slc_chk.h – Auslöser für das Ereignis-Rebalancing und Prüfung von Kursreihen (SimLev core, seit 1.6.7)
 * Zweck:      rebalance_trigger (Vergleich mit der zuletzt gehaltenen Referenz je Auslöser, ODER über Teile mit eigener
 *             Referenz, UND-Gruppen mit gemeinsamer Fortschreibung) und die Funde von series_check (Datum, je Spalte
 *             Werte <= 0, Sprünge mit Spike/Split, stehende Kurse, Zusammenfassung) an je einer Stelle für R, Python und
 *             Julia (bis 1.6.6 je Sprache eine Fassung in compute_rebal_trigger.R/trigger.py/trigger.jl und
 *             data_prep.R/.py/.jl). Prüfungen, Spaltenzugriff, Meldungstexte, Fundtexte und Ergebnisobjekte bleiben in
 *             den Sprachen; Handelstage kommen als Maske (trading_mask) vom Aufrufer.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Datenabhängige Meldungen kommen als
 *             Code zurück (die Sprache setzt den Text an der bisherigen Stelle). Kein Zufall.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/chk_fuzz.R (gegen R 1.6.6) und der Katalog (wrapper, daten).
 */
#ifndef SLC_CHK_H
#define SLC_CHK_H

#include <stdint.h>

#include "slc.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Art der Fortschreibung (modus) und Regeln (Bits) der Auslöser. In 1.6.7 gilt nur modus = SL_TRIG_EIGEN und
 * regel = 0; die übrigen Werte sind für spätere Regeln vorgesehen und werden abgelehnt (interner Fehler). */
enum { SL_TRIG_EIGEN = 0,          /* jeder eigene Auslöser und jede UND-Gruppe mit eigener Referenz */
       SL_TRIG_GEMEINSAM = 1 };    /* nach jedem Auslösen alle Referenzen fortschreiben (vorgesehen) */
enum { SL_TRIG_NULL_AUSLOESEN = 1 };   /* relativ: der erste Wert != 0 nach Referenz 0 löst aus (vorgesehen) */

/* Fundarten von series_check (type) und Regeln (Bits). regel 0 = Regeln von 1.6.6; seit 1.6.7 sl_series_dates mit
 * SL_CHK_LUECKE_INFO, sl_series_scan mit SL_CHK_NICHT_ENDLICH (die Hüllen setzen sie). */
enum { SL_CHK_DATUM_FEHLT = 1, SL_CHK_DATUM_DOPPELT = 2, SL_CHK_DATUM_UNSORTIERT = 3, SL_CHK_LUECKE = 4,
       SL_CHK_KEINE_ZEILEN = 5 };   /* seit 1.6.7: Tabelle ohne Zeilen (row 0, value/info NA; SL_CHK_LEER) */
enum { SL_CHK_NICHT_POSITIV = 1, SL_CHK_SPIKE = 2, SL_CHK_SPLIT = 3, SL_CHK_SPRUNG = 4, SL_CHK_STEHEND = 5,
       SL_CHK_WERT_NICHT_ENDLICH = 6 };
enum { SL_CHK_LUECKE_INFO = 1,     /* Lückentage in info, value NA (seit 1.6.7; regel 0: Tage in value) */
       SL_CHK_NICHT_ENDLICH = 2,   /* eigene Fundart für ±Inf, Sprünge nur zwischen endlichen Werten (seit 1.6.7) */
       SL_CHK_SORTIERT = 4,        /* Prüfung nach Datum sortiert (vorgesehen) */
       SL_CHK_LEER = 8 };          /* sl_series_dates: bei 0 Zeilen der Fund SL_CHK_KEINE_ZEILEN (seit 1.6.7) */
#define SL_CHK_HOECHSTENS 20       /* höchstens so viele Funde je Art: NA-Datum, Wert <= 0, nicht endlich, stehender Kurs */

/* Auslöser: V n x nleaf Werte spaltenweise (NA/NaN = kein Wert), abs[j] 1 absolut / 0 relativ, thr[j] Schwelle in
 * Prozent (der Kern teilt durch 100), grp[j] 0 = eigener Auslöser, g >= 1 = UND-Gruppe g (alle Teile zugleich,
 * gemeinsame Fortschreibung). trig n (0/1) = ODER über alle eigenen Auslöser und Gruppen. Referenz = erster Wert ohne
 * NA; relativ ersetzt der erste Wert != 0 eine Referenz 0 ohne Auslösen. Absolut |v - ref| > thr + 1e-12 max(1, |ref|),
 * relativ |v / ref - 1| > thr + 1e-12. handel n (0 = kein Handelstag: die Zeile zählt wie NA) oder NULL.
 * regel 0: wie bis 1.6.6 (jeder eigene Auslöser und jede UND-Gruppe mit eigener Referenz). regel 1 (seit 1.6.7):
 * relativ löst nach einer Referenz 0 der erste Wert != 0 aus (Wiedereinstieg; nur die allererste Referenz kommt still
 * vom ersten Wert ohne NA), und nach jedem Auslöser schreiben alle Teile mit Wert ihre Referenz fort. */
int sl_trig_run(sl_ctx *cx, int64_t n, int64_t nleaf, const double *V, const unsigned char *abs, const double *thr,
                const int32_t *grp, int modus, int regel, const int *handel, unsigned char *trig) SL_NOTHROW;

/* Datumsfunde von series_check: day n Tagesnummern (NA erlaubt). Zwei Aufrufe: mit row == NULL nur *nf zählen, dann mit
 * Feldern der Länge *nf. Reihenfolge wie R: fehlende Daten (höchstens 20), doppelte (zweite und weitere Vorkommen),
 * erste unsortierte Stelle, Kalenderlücken (Abstand > max(5, 1,5 x Median der positiven Abstände)). row 1-basiert;
 * value/info so, wie sie in der Fundtabelle stehen (Lücke: regel 0 value = Abstand in Tagen, SL_CHK_LUECKE_INFO info =
 * Abstand, value NA); *gap = Schwelle. regel 0, SL_CHK_LUECKE_INFO und SL_CHK_LEER (bei n = 0 ein Fund
 * SL_CHK_KEINE_ZEILEN mit row 0, value und info NA). */
int sl_series_dates(sl_ctx *cx, int64_t n, const double *day, int regel, int64_t *nf, int32_t *row, int *type,
                    double *value, double *info, double *gap) SL_NOTHROW;

/* Funde einer Spalte v (n Werte): Werte <= 0 (höchstens 20), Sprünge zwischen aufeinanderfolgenden positiven Werten
 * über jump % in Zeilenfolge (Spike: Rücklauf am Folgetag ab revert des Sprungs in Log-Renditen; Split: Verhältnis nahe
 * 2..10 bzw. 1/2..1/10, info2 = Verhältnis; sonst Sprung; info = Veränderung in %), stehende Kurse ab stale Zeilen
 * (höchstens 20; value = Kurs, info = Zeilen) über die Zeilen mit handel != 0 (NULL: alle Zeilen mit Wert). Zwei Aufrufe
 * wie sl_series_dates. summ 7: n, missing, jumps, spikes, splits, stale_max, nonpositive; first/last: Zeilen des
 * ersten/letzten Werts (0 = keiner). *code 1: Bedingung des Rücklaufs nicht entscheidbar (R: „missing value where
 * TRUE/FALSE needed“), *wo = Zeile des Sprungs; die Funde bis dahin sind gezählt. regel 0 oder SL_CHK_NICHT_ENDLICH
 * (±Inf: Fundart SL_CHK_WERT_NICHT_ENDLICH, höchstens 20, value = Wert, nicht als Wert <= 0 gezählt; Sprünge zwischen
 * aufeinanderfolgenden endlichen Werten; n, missing, first/last zählen ±Inf als Wert). */
int sl_series_scan(sl_ctx *cx, int64_t n, const double *v, const int *handel, double jump, double revert,
                   int64_t stale, int regel, int64_t *nf, int32_t *row, int *type, double *value, double *info,
                   double *info2, int64_t *summ, int32_t *first, int32_t *last, int *code, int32_t *wo) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
