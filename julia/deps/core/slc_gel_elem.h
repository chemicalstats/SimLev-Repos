/* core/slc_gel_elem.h – Elementarfunktionen des Kerns an einer Stelle (SimLev core)
 * Verfahren:  Der Kern ruft Elementarfunktionen nur über diesen Kopf. sl_exp, sl_log, sl_log1p, sl_expm1, sl_pow,
 *             sl_sin, sl_cos, sl_tan, sl_atan, sl_asin, sl_tanh, sl_log10, sl_log2 und sl_hypot sind die Funktionen
 *             der Rechnungen des Kerns; alle rechnen mit den eigenen Umsetzungen slc_elem_* (slc_gel_elem.cpp; gleiche
 *             Bits auf jeder IEEE-Maschine mit denselben Bauschaltern; Verfahren und Quellen dort).
 *             sl_libm_* rufen die libm des Systems mit Absicht und gehören nur in die Nachbauten von
 *             R-Grundfunktionen, deren Ergebnis R selbst mit der libm rechnet (Ausgabe und Lesen von Zahlen,
 *             elementweise Funktionen der R-Ausdrücke in Python, R's ^ in den Sprachschichten über sl_r_pow*_libm).
 *             Ohne Rundungsfehler und daher nicht hier:
 *             sqrt, floor, ceil, fabs, fmod; lgamma hat eine eigene Umsetzung (slc_lgamma_pos, slc_gsp_special.cpp).
 *             Prüfung: tests/werkzeuge/numerik/elem.py --check (keine direkten Aufrufe außerhalb dieses Kopfs),
 *             elem_abnahme.py (Genauigkeit gegen Sollwerte, vor dem Einschalten über slc_elem_* unmittelbar),
 *             pruefsumme.py (Ergebnisbits je Maschine).
 * Quellen:    –
 * Konstanten: keine.
 * Reinraum:   geschrieben ohne Vorlage; kein Code aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: –
 */
#ifndef SLC_GEL_ELEM_H
#define SLC_GEL_ELEM_H

#include <math.h>
#include "slc_gkx_ctx.h"

/* ── eigene Umsetzungen (slc_gel_elem.cpp; C-Bindung, damit die Lage des Kopfs in extern "C" keine Rolle spielt) ── */
#ifdef __cplusplus
extern "C" {
#endif
double slc_elem_exp(double x) SL_NOTHROW;
double slc_elem_log(double x) SL_NOTHROW;
double slc_elem_log1p(double x) SL_NOTHROW;
double slc_elem_expm1(double x) SL_NOTHROW;
double slc_elem_pow(double x, double y) SL_NOTHROW;
double slc_elem_sin(double x) SL_NOTHROW;
double slc_elem_cos(double x) SL_NOTHROW;
double slc_elem_tan(double x) SL_NOTHROW;
double slc_elem_atan(double x) SL_NOTHROW;
double slc_elem_asin(double x) SL_NOTHROW;
double slc_elem_tanh(double x) SL_NOTHROW;
double slc_elem_log10(double x) SL_NOTHROW;
double slc_elem_log2(double x) SL_NOTHROW;
double slc_elem_hypot(double x, double y) SL_NOTHROW;
#ifdef __cplusplus
}
#endif

/* ── Elementarfunktionen des Kerns ── */
static inline double sl_exp(double x) { return slc_elem_exp(x); }
static inline double sl_log(double x) { return slc_elem_log(x); }
static inline double sl_log1p(double x) { return slc_elem_log1p(x); }
static inline double sl_expm1(double x) { return slc_elem_expm1(x); }
static inline double sl_pow(double x, double y) { return slc_elem_pow(x, y); }
static inline double sl_sin(double x) { return slc_elem_sin(x); }
static inline double sl_cos(double x) { return slc_elem_cos(x); }
static inline double sl_tan(double x) { return slc_elem_tan(x); }
static inline double sl_atan(double x) { return slc_elem_atan(x); }
static inline double sl_asin(double x) { return slc_elem_asin(x); }
static inline double sl_tanh(double x) { return slc_elem_tanh(x); }
static inline double sl_log10(double x) { return slc_elem_log10(x); }
static inline double sl_log2(double x) { return slc_elem_log2(x); }
static inline double sl_hypot(double x, double y) { return slc_elem_hypot(x, y); }

/* ── libm des Systems mit Absicht (nur Nachbauten von R-Grundfunktionen, siehe oben) ── */
static inline double sl_libm_exp(double x) { return exp(x); }
static inline double sl_libm_log(double x) { return log(x); }
static inline double sl_libm_log1p(double x) { return log1p(x); }
static inline double sl_libm_expm1(double x) { return expm1(x); }
static inline double sl_libm_log2(double x) { return log2(x); }
static inline double sl_libm_log10(double x) { return log10(x); }
static inline double sl_libm_pow(double x, double y) { return pow(x, y); }
static inline long double sl_libm_powl(long double x, long double y) { return powl(x, y); }

#endif
