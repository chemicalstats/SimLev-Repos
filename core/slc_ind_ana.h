/* core/slc_ind_ana.h – Rechnungen der Signal-Analyse (SimLev core, seit 1.7.0)
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz): Summen und Mittel über die Bausteine
 *             mit R-Regeln (sl_r_sum, sl_r_mean, sl_r_mean_int, sl_r_var, sl_r_median; slc_g*_rbase*.h), x^2 als x * x,
 *             binäre Operationen nach IEEE (fehlend bleibt fehlend), Langfristkovarianz sl_num_lrv (slc_gnu_num.h),
 *             Perioden je Jahr sl_kal_ppy (slc_gka_kal.h), kleinste Quadrate sl_lsfit (slc_gla_linalg.h). Indizes 1-basiert,
 *             Matrizen spaltenweise, NA = NA_real_. Kein Zufall, keine Threads.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/ana_fuzz.R (gegen R 1.6.6) und der Katalog (statistik, forschung).
 *
 * Inhalt:     sl_ana_forward, sl_ana_bins, sl_ana_group_mean, sl_ana_polyfit.
 */
#ifndef SLC_IND_ANA_H
#define SLC_IND_ANA_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Regeln (Bits) von sl_ana_bins: regel = 0 Bartlett-Gewichte wie bis 1.6.6; seit 1.7.0 SL_ANA_HH, seit 1.7.1
 * SL_ANA_HH | SL_ANA_TAGE | SL_ANA_NULL (signal_analysis; TAGE und NULL nur mit HH). SL_ANA_FLACH ist für eine
 * spätere Regel vorgesehen und wird abgelehnt (interner Fehler). */
enum { SL_ANA_HH = 1,       /* Hansen-Hodrick-Gewichte, Rückfall Bartlett bei nicht positiver Varianz (seit 1.7.0) */
       SL_ANA_FLACH = 2,    /* Standardabweichung bis SL_SD_FLACH als ohne Schwankung (vorgesehen) */
       SL_ANA_TAGE = 4,     /* Spread: Varianz der Differenz aus den Tagesrenditen (Hodrick 1992, Form 1B; seit 1.7.1) */
       SL_ANA_NULL = 8 };   /* Hansen-Hodrick-Varianz eines Mittels relativ 0: se und t NA (seit 1.7.1) */
/* Verfahren des Spread-Tests (Ausgabe von sl_ana_bins) */
enum { SL_ANA_KEIN_TEST = 0, SL_ANA_WELCH = 1, SL_ANA_NEWEY_WEST = 2, SL_ANA_HANSEN_HODRICK = 3 };

/* Stichtage t0 = 1, 1 + step, ... <= n - horizon (*m Stichtage; t0 == NULL: nur zählen) und Vorwärtsrenditen
 * fwd[i] = px[t0 + horizon] / px[t0] - 1 (Reihe auf den Handelstagen, gefüllt); *n_inf = Zahl der Renditen ±Inf.
 * Längen: cap_t0 >= *m, cap_fwd >= *m (*m aus den Argumenten; t0 NULL: beide 0). */
int sl_ana_forward(sl_ctx *cx, int64_t n, const double *px, int64_t horizon, int64_t step, int64_t *m,
                   int64_t cap_t0, int32_t *t0, int64_t cap_fwd, double *fwd, int64_t *n_inf) SL_NOTHROW;

/* Bereichstabelle: code[i] in 1..nlev (Stufe des Stichtags); tab nlev x 10 spaltenweise: from, to (min und max wie R:
 * der erste von gleichen Werten, auch bei -0 und 0), n, mean, median, win_rate, sd, t, annualized, se (Standardfehler
 * des Mittels zum Verfahren von t); used[l] = 1, wenn der Bereich Werte hat; overall 6: n, mean, median, win_rate, sd,
 * t; spread 3: difference (oberster minus unterster Bereich), t, p (NA ohne Test); *verfahren SL_ANA_*. step < horizon:
 * t, se und Spread mit Newey-West (Bartlett, Lag ceiling(horizon / step) - 1, p aus der Normalverteilung); mit
 * SL_ANA_HH (seit 1.7.0) mit Hansen-Hodrick-Gewichten (Gewicht 1 bis zum Lag; Spread: Varianz der Differenz mit der
 * Kreuzkovarianz der beiden Bereiche), je Varianz Rückfall auf Bartlett, wenn sie nicht positiv ist. Seit 1.7.1 mit
 * SL_ANA_TAGE die Varianz der Differenz aus den Tagesrenditen px[j] / px[j - 1] - 1 unter der Nullhypothese
 * (sum_j W_j^2 (r_j - Mittel)^2, W_j = Summe der Gewichte 1 / n_oben bzw. -1 / n_unten der Stichtage, deren Horizont
 * Tag j enthält; nicht endlich oder nicht positiv: Rückfall Bartlett, Verfahren SL_ANA_NEWEY_WEST); px: nd Kurse der
 * Handelstage (gefüllt, dieselben Tage wie day), t0: n Stichtage (1-basiert, Zeilen von sig, 1 <= t0 <= nd - horizon);
 * ohne SL_ANA_TAGE dürfen px und t0 NULL sein. Mit SL_ANA_NULL: Hansen-Hodrick-Varianz eines Mittels (Bereich oder
 * alle Stichtage) im Betrag höchstens 1e-10 * sum(z^2) (alle Werte innerhalb von ceiling(horizon / step) - 1
 * Abständen): se und t NA.
 * ppy NA: sl_kal_ppy(nd, day, NULL, 0) auf den nd Handelstagen. n_nan 4: Zahl der Wurzeln aus negativer Varianz
 * (Bereiche, alle Stichtage, Spread), für R's Warnung "NaNs produced", und (seit 1.7.1) Zahl der Mittel mit Varianz 0
 * (SL_ANA_NULL: Bereiche und alle Stichtage).
 * Längen: n_fwd = n, n_code = n, n_px = nd (px NULL: 0), n_t0 = n (t0 NULL: 0), cap_tab >= 10 nlev, cap_overall >= 6,
 * cap_spread >= 3, cap_n_nan >= 4 (n_nan NULL: 0). */
int sl_ana_bins(sl_ctx *cx, int64_t n, const double *sig, int64_t n_fwd, const double *fwd, int64_t n_code,
                const int32_t *code, int nlev, int64_t horizon, int64_t step, int64_t nd, const double *day,
                int64_t n_px, const double *px, int64_t n_t0, const int32_t *t0, double ppy, int regel,
                int64_t cap_tab, double *tab, unsigned char *used, int64_t cap_overall, double *overall,
                int64_t cap_spread, double *spread, int *verfahren, int64_t cap_n_nan, int64_t *n_nan) SL_NOTHROW;

/* Mittel (sl_r_mean in Zeilenfolge) und Anzahl je Zelle (g1, g2), Gruppen 1-basiert; mean n1 x n2 (NA, wenn leer),
 * cnt n1 x n2 (NULL erlaubt). Längen: n_g1 = n, n_g2 = n, cap_mean >= n1 n2, cap_cnt >= n1 n2 (cnt NULL: 0). */
int sl_ana_group_mean(sl_ctx *cx, int64_t n, const double *x, int64_t n_g1, const int32_t *g1, int n1, int64_t n_g2,
                      const int32_t *g2, int n2, int64_t cap_mean, double *mean, int64_t cap_cnt, int64_t *cnt)
    SL_NOTHROW;

/* Polynom vom Grad degree >= 0: z = (x - mean(x)) / sd(x), Basis 1, z, z^2, ... (fortgesetztes Multiplizieren),
 * sl_lsfit (Toleranz 1e-7, begrenzte Pivotisierung); coef degree + 1 (ausgefallene NA), fitted n, basis 2 (center,
 * scale), r2 = 1 - sum(res^2) / sum((y - mean(y))^2) mit res = y - fitted; *rank = Zahl der geschätzten
 * Koeffizienten, seit 1.7.0 *grad = höchste Potenz mit geschätztem (nicht NA) Koeffizienten (beide dürfen NULL sein).
 * Fehler von sl_lsfit unverändert (Status und Text). Längen: n_y = n, cap_coef >= degree + 1, cap_basis >= 2. */
int sl_ana_polyfit(sl_ctx *cx, int64_t n, const double *x, int64_t n_y, const double *y, int degree, int64_t cap_coef,
                   double *coef, double *fitted, int64_t cap_basis, double *basis, double *r2, int *rank, int *grad)
    SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
