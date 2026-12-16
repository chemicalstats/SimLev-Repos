/* core/slc_abh_cop.h – bivariate Copula-Familien (SimLev core, seit 1.6.6)
 *
 * Verfahren:  zehn Familien mit Log-Dichte, Verteilung, h-Funktionen, deren Umkehrung, Kendalls tau (und zurück),
 *             Tail-Koeffizienten, Pseudo-ML-Anpassung, Auswahl nach AIC/BIC und Unabhängigkeitstest; Einzelheiten
 *             und Quellen im Kopf von core/slc_abh_cop.cpp.
 * Quellen:    Literatur in core/slc_abh_cop.cpp.
 * Konstanten: keine (Suchbereiche und Toleranzen in core/slc_abh_cop.cpp).
 * Reinraum:   eigener SimLev-Code nach den Formeln der Quellen; kein Code aus VineCopula, vinecopulib, evd oder copula.
 * Prüforakel: pyvinecopulib 1.0.1, evd 2.3-7.1 (nur Tests).
 *
 * Familien (eigene Nummern, nicht die von VineCopula):
 *   0 Unabhängigkeit, 1 Gauß (rho), 2 t (rho, nu), 3 Clayton (theta > 0), 4 Gumbel (theta >= 1), 5 Frank (theta != 0),
 *   6 Joe (theta >= 1), 7 Galambos (delta > 0), 8 Tawn Typ 1 (theta >= 1, psi in [0, 1] an der ersten Reihe, psi2 = 1),
 *   9 Tawn Typ 2 (theta >= 1, psi an der zweiten Reihe, psi1 = 1).
 * Rotation rot in {0, 90, 180, 270} (SimLev-Regel wie copula_fit): c_90(u, v) = c(1 - u, v), c_270(u, v) = c(u, 1 - v),
 *   c_180(u, v) = c(1 - u, 1 - v); Gauß, t, Frank und Unabhängigkeit nur mit rot = 0 (radialsymmetrisch). Tawn bei 90 und
 *   270 Grad (seit 1.7.1): c ist die Grundcopula des anderen Typs, damit (8, rot) = VineCopula 104/114/124/134 und (9, rot)
 *   = 204/214/224/234 (bis 1.7.0 bei 90/270 vertauscht).
 * h-Funktionen: h1(u | v) = dC/dv = P(U <= u | V = v), h2(v | u) = dC/du = P(V <= v | U = u).
 * Argumente: u, v werden vor jeder Auswertung auf [SL_COP_UMIN, 1 - SL_COP_UMIN] begrenzt (Pseudo-Beobachtungen
 *   Rang / (n + 1) bleiben für n < 1e10 unverändert); Ergebnisse der Umkehrungen ebenso.
 * Threads: elementweise ohne Zustand zwischen Punkten, Summen in einem Thread (sl_r_sum) – Ergebnis unabhängig von
 *   nthreads (<= 0: Zahl der Prozessoren).
 */
#ifndef SLC_ABH_COP_H
#define SLC_ABH_COP_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

enum { SL_COP_INDEP = 0, SL_COP_GAUSS = 1, SL_COP_T = 2, SL_COP_CLAYTON = 3, SL_COP_GUMBEL = 4, SL_COP_FRANK = 5,
       SL_COP_JOE = 6, SL_COP_GALAMBOS = 7, SL_COP_TAWN1 = 8, SL_COP_TAWN2 = 9, SL_COP_NFAM = 10 };

/* Auswertung (what): Log-Dichte, h1(u | v), h2(v | u), u mit h1(u | v) = p (p in u), v mit h2(v | u) = p (p in v),
 * Verteilung C(u, v) (nicht für Gauß und t) */
enum { SL_COP_LOGC = 0, SL_COP_H1 = 1, SL_COP_H2 = 2, SL_COP_HINV1 = 3, SL_COP_HINV2 = 4, SL_COP_CDF = 5 };

/* Kriterium der Auswahl; SL_COP_BIC_AIC (seit 1.7.1, nur sl_vine_fit): Unabhängigkeit, wenn keine Familie ein BIC unter
 * 0 hat (Kriterium der Unabhängigkeit), sonst die Familie mit kleinstem AIC */
enum { SL_COP_AIC = 0, SL_COP_BIC = 1, SL_COP_BIC_AIC = 2 };

/* Felder eines Anpassungsergebnisses (sl_cop_fit, sl_cop_select je Kandidat). SL_COP_R_EDGE ist ein Bitfeld (als
 * double): Bit 0 = erster Parameter im letzten Promille des Suchbereichs zur starken Abhängigkeit (Randhinweis); Bit 1
 * (seit 1.7.0) = zweiter Parameter am unteren Rand (t: nu an 2; Tawn: psi an 0,05) */
enum { SL_COP_R_PAR1 = 0, SL_COP_R_PAR2 = 1, SL_COP_R_NLL = 2, SL_COP_R_K = 3, SL_COP_R_AIC = 4, SL_COP_R_BIC = 5,
       SL_COP_R_EDGE = 6, SL_COP_R_FLAG = 7, SL_COP_R_LEN = 8 };

/* Schalter der Anpassung (opt, Bitfeld). SL_COP_FIT_ZEIGEN: Güte an den gezeigten Parametern – bei t mit gefundenem
 * nu > 500 (auch Inf) gelten nll, AIC und BIC für (rho, 500) (Summe wie sl_cop_loglik), sonst für das gefundene nu */
enum { SL_COP_FIT_ZEIGEN = 1 };

#define SL_COP_UMIN 1e-10

/* Längen (alle Funktionen unten): par hat n_par Werte, mindestens sl_cop_npar(fam) (die Bindungen übergeben stets 2
 * Plätze; gelesen werden die ersten sl_cop_npar(fam)), NULL nur mit n_par = 0; v hat n_v = n Werte; Ausgaben mit
 * cap_<feld> Plätzen (mindestens). Falsche Längen: SL_EARG ("interner Fehler: <funktion>: ..."). */

/* Zahl der Parameter (0, 1, 2), -1 bei unbekannter Familie */
int sl_cop_npar(int fam) SL_NOTHROW;
/* *valid = 1, wenn Familie, Rotation und Parameter gültig sind (par: sl_cop_npar Werte, darf bei 0 Parametern NULL
 * sein); Rückgabe SL_OK oder SL_EARG (Länge von par) */
int sl_cop_valid(sl_ctx *cx, int fam, int rot, int64_t n_par, const double *par, int *valid) SL_NOTHROW;

/* n Auswertungen (what wie oben); flag = 1, wenn eine Umkehrung maxit erreichte oder qt/pt warnten. Fehler: SL_EARG
 * (Familie, Rotation, Parameter, what), SL_ENOMEM. */
int sl_cop_eval(sl_ctx *cx, int fam, int rot, int64_t n_par, const double *par, int64_t n, const double *u, int64_t n_v,
                const double *v, int what, int nthreads, double *out, int *flag) SL_NOTHROW;
/* Summe der Log-Dichte (sl_r_sum); nicht endlich und Parameter außerhalb des gültigen Bereichs: -1e10 (wie .cop_ll bis
 * 1.6.6). Frank mit |theta| < 1e-8 und Unabhängigkeit: 0. Fehler SL_EARG nur bei ungültiger Familie oder Rotation. */
int sl_cop_loglik(sl_ctx *cx, int fam, int rot, int64_t n_par, const double *par, int64_t n, const double *u,
                  int64_t n_v, const double *v, int nthreads, double *ll) SL_NOTHROW;

/* Kendalls tau des Modells (Gauß/t, Clayton, Gumbel geschlossen; Frank, Joe, Galambos, Tawn über eine adaptive
 * Gauß-Legendre-Quadratur); rot 90/270: Vorzeichen gewechselt */
int sl_cop_tau(sl_ctx *cx, int fam, int rot, int64_t n_par, const double *par, double *tau) SL_NOTHROW;
/* erster Parameter zu tau (par[1] fest: psi bei Tawn, dann n_par mindestens 2; sonst ungenutzt, darf NULL sein);
 * SL_EARG, wenn tau außerhalb des erreichbaren Bereichs liegt */
int sl_cop_tau_par(sl_ctx *cx, int fam, int rot, double tau, int64_t n_par, const double *par, double *par1) SL_NOTHROW;
/* Tail-Koeffizienten lam[0] = unten, lam[1] = oben (90/270: beide 0); cap_lam mindestens 2 */
int sl_cop_tail(sl_ctx *cx, int fam, int rot, int64_t n_par, const double *par, int64_t cap_lam,
                double *lam) SL_NOTHROW;

/* Pseudo-ML einer Familie auf (u, v) (n >= 1): res mit SL_COP_R_LEN Werten (par2 = NaN bei einem Parameter; AIC und BIC
 * mit n); Gauß, t, Clayton, Gumbel, Frank mit Brent bzw. der Profil-Likelihood (seit 1.7.0 der Rechenweg von
 * copula_fit für alle Familien; Bit für Bit wie die Sprachfassungen bis 1.6.6), Joe und Galambos mit Brent fmin, Tawn
 * mit projiziertem BFGS (zwei Starts aus der Gumbel-Anpassung derselben Rotation); opt: Schalter SL_COP_FIT_* (0 =
 * Güte am gefundenen Punkt). cap_res mindestens SL_COP_R_LEN */
int sl_cop_fit(sl_ctx *cx, int fam, int rot, int opt, int64_t n, const double *u, int64_t n_v, const double *v,
               int nthreads, int64_t cap_res, double *res) SL_NOTHROW;
/* Auswahl unter nc Kandidaten (fam, rot): res nc x SL_COP_R_LEN zeilenweise (Kandidat i ab res + i * SL_COP_R_LEN),
 * best = Index (0-basiert) des kleinsten Kriteriums; Gleichstand: der frühere Kandidat. Unabhängigkeit (fam 0) hat
 * Kriterium 0. Längen: n_rot = nc, cap_res mindestens nc SL_COP_R_LEN. */
int sl_cop_select(sl_ctx *cx, int nc, const int *fam, int64_t n_rot, const int *rot, int crit, int64_t n,
                  const double *u, int64_t n_v, const double *v, int nthreads, int64_t cap_res, double *res,
                  int *best) SL_NOTHROW;

/* Unabhängigkeitstest nach Genest & Favre (2007): stat = sqrt(9 n (n - 1) / (2 (2 n + 5))) |tau|, p = 2 (1 - Phi(stat)) */
void sl_cop_indep_test(int64_t n, double tau, double *stat, double *pval) SL_NOTHROW;

/* ── Innere Rechenfunktionen (nur für den Kern; ohne Längenprüfung) ── */
/* sl_cop_valid ohne Kontext: 1, wenn Familie, Rotation und Parameter gültig sind */
int slc_cop_valid(int fam, int rot, const double *par) SL_NOTHROW;
/* sl_cop_eval ohne Längenprüfung (je Schritt der Vine-Simulation und je Kante der Vine-Anpassung gerufen; die
 * Aufrufer kennen die Längen). Name mit _innen: slc_cop_eval ist der Name einer Methode des Python-Moduls. */
int slc_cop_eval_innen(sl_ctx *cx, int fam, int rot, const double *par, int64_t n, const double *u, const double *v,
                       int what, int nthreads, double *out, int *flag) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_ABH_COP_H */
