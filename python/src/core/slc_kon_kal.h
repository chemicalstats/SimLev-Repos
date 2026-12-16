/* core/slc_kon_kal.h – Datenaufbereitung: Spaltenschritt von series_align, series_align_macro, series_splice und
 *                     Umrechnen (SimLev core, seit 1.7.0)
 * Inhalt:     sl_kal_align_col, sl_kal_macro, sl_kal_splice, sl_kal_umrechnen (Umsetzung in slc_kon_kal.cpp).
 * Zweck:      die Rechnungen der Datenaufbereitung (bis 1.6.6 in kon_data_prep.R und den Gegenstücken in Python und
 *             Julia) an je einer Stelle für R, Python und Julia. Eingabeprüfung, Meldungen und Ergebnisobjekte bleiben
 *             in den Sprachen. Kalender (sl_kal_kalender) und Füllen einer Spalte (sl_kal_spalte) stehen in
 *             slc_gka_kal.h.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Tage sind Tagesnummern seit
 *             1970-01-01 als double. Indizes 1-basiert wie R. Fehlend heißt NA oder NaN.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/aufb_fuzz.R (gegen R 1.6.6) und der Katalog (daten).
 */
#ifndef SLC_KON_KAL_H
#define SLC_KON_KAL_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Spaltenschritt von series_align für eine Spalte einer Quelle (fdates, fvals: nf Zeilen der Quelle): Wert je
 * Kalendertag dates (erste Fundstelle, sonst NA); fuell SL_FUELL_KEINE, _LOCF_NA oder _LINEAR_NA über sl_kal_spalte
 * (nur, wenn ein Wert vorhanden ist), danach NA außerhalb [leben_von, leben_bis] und bei endlichem max_gap NA in den
 * Zeilen zwischen zwei Werten mit Datumsabstand > max_gap und Zeilenabstand > 1 (*n_long = Zahl dieser Lücken).
 * filled[i] = 1, wo der Wert gefüllt ist (vorher fehlend, danach vorhanden). Linear mit genau einem Wert: SL_ESMALL.
 * regel 0 = 1.6.6; regel 1 (seit 1.7.0, Lückenregel; fdates aufsteigend, sonst wie 0): Füllen per Datum aus den Werten der
 * Quelle (LOCF: letzter Wert mit Tag <= Tag, auch vor dem Fensteranfang; linear: Gerade über das Datum zwischen dem
 * letzten und dem nächsten Wert), nie vor dem ersten und nie nach dem letzten Wert der Spalte, max_gap über die Abstände
 * der Quellwerte. Länge (fdates trägt nf): n_fvals = nf. */
int sl_kal_align_col(sl_ctx *cx, int64_t n, const double *dates, int64_t nf, const double *fdates, int64_t n_fvals,
                     const double *fvals, int rolle, int fuell, double leben_von, double leben_bis, double max_gap,
                     int regel, double *out, int *filled, int64_t *n_long) SL_NOTHROW;
/* series_align_macro: Makroreihe md (k Tage, aufsteigend, ohne Doppelte) mit Werten v auf die Tage dates (n) legen.
 * periods 0: aus dem Median der Datumsabstände (>= 300: 1, >= 80: 4, >= 25: 12, >= 6: 52, sonst 252; k >= 2);
 * transform 0 level, 1 yoy (100 (v / Vorjahr - 1)), 2 mom (gegen Vorperiode), 3 diff (v - Vorperiode), 4 yoy_diff;
 * Bezug bei periods 1, 4, 12 per Kalenderschlüssel (Vorjahr, Vorquartal, Vormonat), sonst Vorperiode per Zeile und
 * seit 1.7.0 Vorjahr per Datum (letzte Zeile mit Tag <= Tag - 12 Monate; fehlt: NA).
 * Verfügbar ab avail (k Tage) bzw. ohne avail ab md + lag (lag_unit SL_KAL_TAG oder lag 0) bzw. md + lag Monate (auf das
 * Monatsende begrenzt). out[i] = Wert der letzten verfügbaren Zeile (stabil nach Verfügbarkeit sortiert), davor NA;
 * zeile (n oder NULL) = deren Zeile in md (1-basiert), 0 = davor, -1 = Datum NA; trans (k oder NULL) = transformierte
 * Reihe; *periods_out = verwendete Perioden je Jahr. Längen (md trägt k): n_v = k, n_avail = k (0 bei NULL). */
int sl_kal_macro(sl_ctx *cx, int64_t k, const double *md, int64_t n_v, const double *v, int64_t periods, int transform,
                 int64_t n_avail, const double *avail, double lag, int lag_unit, int64_t n, const double *dates,
                 double *out, int64_t *zeile, double *trans, int64_t *periods_out) SL_NOTHROW;
/* series_splice: Quellen V (n × nc spaltenweise, erste Spalte = führende Reihe), Fl (n × nc, 1 = gefüllter Tag, oder
 * NULL): Lücken der ersten Reihe (Lauf mit mehr als 4 gefüllten Tagen, in dem eine andere Quelle einen echten Wert hat)
 * werden mit der Tagesrendite der ersten Quelle mit endlicher Rendite verkettet (seit 1.7.0 ohne Renditen einer Quelle in
 * oder aus deren eigener Lücke nach derselben Regel), vor dem ersten Wert rückwärts, solange
 * Renditen vorliegen. lv Niveau, src Quelle je Zeile (1 = erste Reihe, j = Rendite der Quelle j, 0 = keine bzw. lv NA),
 * *a = erste Zeile mit Wert der ersten Reihe (1-basiert), 0 = keine. Längen: n_V = n nc, n_Fl = n nc (0 bei NULL);
 * nc höchstens 2^31 - 1 (Nummer der Quelle als int in src). */
int sl_kal_splice(sl_ctx *cx, int64_t n, int64_t nc, int64_t n_V, const double *V, int64_t n_Fl, const int *Fl,
                  double *lv, int *src, int64_t *a) SL_NOTHROW;
/* Reihe mit Reihe umrechnen: modus 0 x / f, 1 x * f (series_convert_currency), 2 (x / f) * fb (series_deflate,
 * fb = Preisindex der Basiszeile); fehlende Werte nach IEEE. Länge (x trägt n): n_f = n. */
int sl_kal_umrechnen(sl_ctx *cx, int64_t n, const double *x, int64_t n_f, const double *f, int modus, double fb,
                     double *out) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
