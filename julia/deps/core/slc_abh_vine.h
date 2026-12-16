/* core/slc_abh_vine.h – Vine-Copulas (SimLev core, seit 1.6.6)
 *
 * Verfahren:  reguläre Vine-Copulas auf d Reihen aus den bivariaten Familien von core/slc_abh_cop.h: Baumwahl (R-Vine nach
 *             Dißmann et al. 2013, C- und D-Vine), sequentielle Schätzung mit Familienwahl je Paar, R-Vine-Matrix,
 *             Simulation über die inverse Rosenblatt-Transformation, Ziehreihenfolge für Stress-Bänder; Einzelheiten
 *             und Quellen im Kopf von core/slc_abh_vine.cpp.
 * Quellen:    Literatur in core/slc_abh_vine.cpp.
 * Konstanten: keine (Schranken in core/slc_abh_vine.cpp).
 * Reinraum:   eigener SimLev-Code nach den Quellen; kein Code aus VineCopula, vinecopulib oder pyvinecopulib.
 * Prüforakel: VineCopula, rvinecopulib, pyvinecopulib (nur Tests).
 *
 * Darstellung: Reihen 1 ... d (1-basiert in allen Ein- und Ausgaben). Kante e eines Baums t (1 ... d - 1) mit den
 *   bedingten Reihen var1, var2 (Copula C(u_var1, u_var2) in dieser Reihenfolge), der Bedingungsmenge (t - 1 Reihen,
 *   aufsteigend), Familie und Rotation wie core/slc_abh_cop.h und Parametern par1, par2.
 *   R-Vine-Matrix M (d x d, spaltenweise, untere Dreiecksmatrix, 0 oberhalb der Diagonale; Dißmann et al. 2013):
 *   Spalte i, Zeile k > i: Kante (M[i,i], M[k,i] | M[k+1,i], ..., M[d,i]) im Baum d - k + 1. Ziehreihenfolge
 *   M[d,d], M[d-1,d-1], ..., M[1,1].
 * Threads: elementweise wie core/slc_abh_cop.h; Kanten in fester Reihenfolge – Ergebnis unabhängig von nthreads.
 */
#ifndef SLC_ABH_VINE_H
#define SLC_ABH_VINE_H

#include <stdint.h>

#include "slc_gkx_ctx.h"
#include "slc_gzu_rng.h"

#ifdef __cplusplus
extern "C" {
#endif

enum { SL_VINE_RVINE = 0, SL_VINE_CVINE = 1, SL_VINE_DVINE = 2 };

/* Längen (alle Funktionen unten, ne = d (d - 1) / 2): n_<feld> Werte eines Eingabefelds (genau), cap_<feld> Plätze
 * eines Ausgabefelds (mindestens), NULL-Feld mit Länge 0. Falsche Längen: SL_EARG ("interner Fehler: <funktion>: ...").
 * sl_vine_fit: n_U = n d, n_crot = nc, n_order = d (NULL: 0), cap_matrix und cap_taumat d d,
 * cap_e_int ne SL_VINE_I_LEN, cap_e_given ne max(d - 2, 1), cap_e_dbl ne SL_VINE_D_LEN, cap_info 2.
 * sl_vine_order: n_matrix = d d, n_s_lo = n_s_hi = ns. sl_vine_sim (Felder einer früheren Anpassung): n_matrix = d d,
 * n_e_var1, n_e_var2, n_e_fam, n_e_rot = ne, n_e_par = 2 ne, n_s_lo = n_s_hi = ns, cap_Uout N d (Produkt ohne
 * Überlauf). */

/* ganzzahlige Felder je Kante (e_int, zeilenweise: Kante i ab e_int + i * SL_VINE_I_LEN) */
enum { SL_VINE_I_TREE = 0, SL_VINE_I_VAR1 = 1, SL_VINE_I_VAR2 = 2, SL_VINE_I_FAM = 3, SL_VINE_I_ROT = 4,
       SL_VINE_I_NPAR = 5, SL_VINE_I_EDGE = 6, SL_VINE_I_ROW = 7, SL_VINE_I_COL = 8, SL_VINE_I_LEN = 9 };
/* Gleitkommafelder je Kante (e_dbl) */
enum { SL_VINE_D_PAR1 = 0, SL_VINE_D_PAR2 = 1, SL_VINE_D_TAU = 2, SL_VINE_D_LL = 3, SL_VINE_D_AIC = 4,
       SL_VINE_D_BIC = 5, SL_VINE_D_LAML = 6, SL_VINE_D_LAMU = 7, SL_VINE_D_LEN = 8 };
/* Rotation eines Kandidaten: alle zum Vorzeichen von tau der Kante passenden Drehungen (0/180 bzw. 90/270) */
#define SL_VINE_ROT_AUTO (-1)
/* höchste Zahl der Reihen für die exakte Pfadsuche des D-Vine */
#define SL_VINE_DEXACT 15

/* Anpassung auf Pseudo-Beobachtungen U (n x d spaltenweise, Werte in (0, 1)), n >= 2, d >= 2.
 * Kandidaten (cfam[i], crot[i]), i < nc (crot SL_VINE_ROT_AUTO: Drehungen nach dem Vorzeichen; Unabhängigkeit ist
 * immer Kandidat); structure SL_VINE_*; trunc 0 = keine Kürzung, sonst 1 ... d - 1; crit SL_COP_AIC/SL_COP_BIC/
 * SL_COP_BIC_AIC (seit 1.7.1: Unabhängigkeit nach BIC, sonst Familie nach AIC);
 * level > 0: Unabhängigkeitstest je Paar (Genest & Favre 2007) auf diesem Niveau, sonst kein Test; order NULL oder
 * d Reihen (1-basiert; D-Vine Pfad, C-Vine Wurzelfolge).
 * Ausgaben (vom Aufrufer angelegt, ne = d (d - 1) / 2 Kanten in der Reihenfolge Baum, Kantennummer):
 *   matrix d x d, e_int ne x SL_VINE_I_LEN, e_given ne x max(d - 2, 1) (Bedingungsmenge, mit 0 aufgefüllt),
 *   e_dbl ne x SL_VINE_D_LEN (nicht belegt: NaN), taumat d x d (Kendalls tau der Reihen),
 *   info[0] = 1, wenn die Reihenfolge des D-Vine genähert wurde (d > SL_VINE_DEXACT); info[1] = 1 bei Warnung
 *   (Umkehrung nicht ausiteriert, qt/pt). */
int sl_vine_fit(sl_ctx *cx, int64_t n, int d, int64_t n_U, const double *U, int nc, const int *cfam, int64_t n_crot,
                const int *crot, int structure, int trunc, int crit, double level, int64_t n_order, const int *order,
                int nthreads, int64_t cap_matrix, int *matrix, int64_t cap_e_int, int *e_int, int64_t cap_e_given,
                int *e_given, int64_t cap_e_dbl, double *e_dbl, int64_t cap_taumat, double *taumat, int64_t cap_info,
                int *info) SL_NOTHROW;

/* Zahl der Paare (Kanten) ne = d (d - 1) / 2 einer Vine auf d >= 2 Reihen, für die Formprüfung eines übergebenen
 * Vine-Objekts in den Sprachen (scenario_copula); d < 2 oder ne NULL: SL_EARG
 * ("interner Fehler: sl_vine_paare: ..."). */
int sl_vine_paare(sl_ctx *cx, int d, int64_t *ne) SL_NOTHROW;

/* Ziehreihenfolge (order, d Reihen 1-basiert) der Vine mit Matrix M: ohne Stress (ns = 0) die Matrix-Reihenfolge,
 * sonst die Stress-Reihe mit dem schmalsten Band (s_hi - s_lo; Gleichstand: die erste) vorn und die übrigen
 * Stress-Reihen so früh wie möglich (Skizze CO §5 B). s_idx 1-basiert. */
int sl_vine_order(sl_ctx *cx, int d, int64_t n_matrix, const int *matrix, int ns, const int *s_idx, int64_t n_s_lo,
                  const double *s_lo, int64_t n_s_hi, const double *s_hi, int *order) SL_NOTHROW;

/* Simulation von N Zeilen (Uout N x d spaltenweise) der Vine mit Matrix M und ne = d (d - 1) / 2 Kanten (e_var1,
 * e_var2 1-basiert, e_fam, e_rot, e_par ne x 2 zeilenweise; Zuordnung zur Matrix über das ungeordnete Paar).
 * Je Ziehung d Zahlen sl_unif01 in Ziehreihenfolge; Stress (ns > 0): erste Reihe gleichverteilt im Band, weitere
 * verworfen, sobald eine ihr Band verfehlt (höchstens 5e7 Ziehungen). hits = behaltene Zeilen (< N: Obergrenze
 * erreicht), drawn = verbrauchte Ziehungen, flag = 1 bei nicht ausiterierter Umkehrung. */
int sl_vine_sim(sl_ctx *cx, int d, int64_t n_matrix, const int *matrix, int64_t n_e_var1, const int *e_var1,
                int64_t n_e_var2, const int *e_var2, int64_t n_e_fam, const int *e_fam, int64_t n_e_rot,
                const int *e_rot, int64_t n_e_par, const double *e_par, sl_rng *rs, int64_t N, int ns,
                const int *s_idx, int64_t n_s_lo, const double *s_lo, int64_t n_s_hi, const double *s_hi, int nthreads,
                int64_t cap_Uout, double *Uout, int64_t *hits, double *drawn, int *flag) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_ABH_VINE_H */
