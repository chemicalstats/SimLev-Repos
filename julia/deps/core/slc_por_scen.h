/* core/slc_por_scen.h – Entropy Pooling und gewichtete Kennzahlen auf Szenarien (SimLev core, seit 1.7.0)
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/dep_fuzz.R, scen_fuzz.R und ep_fuzz.R (gegen R 1.6.6), copula_fuzz.R,
 *             vine_fuzz.R und der Katalog (planung, copula, vine).
 *
 * Inhalt:     sl_scen_ep_prep, sl_scen_ep_solve, sl_scen_wstats.
 */
#ifndef SLC_POR_SCEN_H
#define SLC_POR_SCEN_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Entropy Pooling, Vorbereitung. X T x K Spalten vars (assets, dann states; vom Host geprüft); prior T Werte oder NULL
 * (gleichverteilt rep(1 / T, T)); p T = prior / sum(prior). m0 K: sum(p x_j). own K (0/1), ctr K: Zentrum
 * c_j = own_j ? ctr_j : m0_j (mu_of); sdc K: sqrt(sum(p (x_j - c_j)^2)) (sd_of). flat K: 1 = alle Werte der Spalte
 * gleich (nur gemeldet, vom Host noch nicht ausgewertet). Längen: n_X = T K, n_ctr = K (falsch: interner Fehler). */
int sl_scen_ep_prep(sl_ctx *cx, int64_t T, int K, int64_t n_X, const double *X, const double *prior,
                    const unsigned char *own, int64_t n_ctr, const double *ctr, double *p, double *m0, double *sdc,
                    unsigned char *flat) SL_NOTHROW;

/* Entropy Pooling, Annahmen und duale Lösung. X T x K wie sl_scen_ep_prep; F T x nf fertige Zeilen des Hosts
 * (view_prob, Annahmen auf Spalten außerhalb von vars). m Zeilen: art 0 = F[, j1], 1 = x_j1 (mean),
 * 2 = (x_j1 - c1)^2 (vol), 3 = (x_j1 - c1) (x_j2 - c2) (cor), 4 = x_j1 - x_j2 (rank); j1/j2 1-basiert; val Wert der
 * Annahme, s1/s2 sd_of (nur cor); sg 0 "=", 1 "<=", -1 ">=". Zielwert vol val^2, cor (val s1) s2, sonst val; sg = -1
 * dreht Zeile und Zielwert. Duale Aufgabe wie R 1.6.6: e = -A'l, mx = max(e), w = p exp(e - mx), Z = sum(w),
 * Wert log(Z) + mx + sum(l b), Gradient b - A q; sl_minimize (PBFGS, Start 0, untere Schranke 0 bei Ungleichungen,
 * maxit 5000, reltol 1e3 eps, gtol 1e-12). q T = dual(par).q (m = 0: q = p); l m duale Lösung (darf NULL sein);
 * viol m: A q - b, Ungleichungen pmax(., 0) (darf NULL sein); vmax = max |viol|; effn = exp(-sum(q log q)) über q > 0.
 * regel 0: code Bit 0 = vmax > 1e-4 max(1, |b|) (Warnung des Hosts); seit 1.7.0 regel 1: Bit 0, wenn eine Zeile
 * ihre eigene Toleranz verfehlt (|viol| > 1e-4 max(|b|, Streuung der Zeile unter p)), ab Bit 2 die Zahl dieser Zeilen,
 * Bit 1, wenn effn < 2 (nur mit Annahmen). conv Code des Optimierers. Fehler des Optimierers (z. B. nicht endlicher
 * Startwert) mit dessen Text. Längen: n_X = T K, n_F = T nf, n_j1 bis n_sg je m (falsch: interner Fehler); die
 * Felder der Zeilen bei m > 0 nicht NULL. */
int sl_scen_ep_solve(sl_ctx *cx, int64_t T, int K, int64_t n_X, const double *X, int nf, int64_t n_F, const double *F,
                     int m, const int32_t *art, int64_t n_j1, const int32_t *j1, int64_t n_j2, const int32_t *j2,
                     int64_t n_c1, const double *c1, int64_t n_c2, const double *c2, int64_t n_val, const double *val,
                     int64_t n_s1, const double *s1, int64_t n_s2, const double *s2, int64_t n_sg, const int32_t *sg,
                     const double *p, int regel, double *q, double *l, double *viol, double *vmax, double *effn,
                     int *code, int *conv) SL_NOTHROW;

/* Entropy Pooling, Zusammenfassung. X T x K (vars; die ersten ka Spalten = assets), p, q T. summ K x 4: mean_prior,
 * mean_post, sd_prior, sd_post (sqrt(sum(w (x - m)^2)), m = sum(w x)). R ka x ka Korrelation nachher wie R 1.6.6:
 * cov2cor(crossprod((Xa - colSums(Xa q)) sqrt(q))); Spalten mit Varianz <= 0 oder nicht endlich NA (ohne Warnung).
 * cw: 1 = cov2cor auf der ganzen Matrix, 2 = auf der Teilmatrix gäbe "diag(V) had non-positive or NA entries"
 * (Warnung des Hosts), sonst 0. Längen: n_X = T K, n_q = T, cap_summ mindestens 4 K, cap_R mindestens ka ka (falsch:
 * interner Fehler). */
int sl_scen_wstats(sl_ctx *cx, int64_t T, int K, int ka, int64_t n_X, const double *X, const double *p, int64_t n_q,
                   const double *q, int64_t cap_summ, double *summ, int64_t cap_R, double *R, int *cw) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
