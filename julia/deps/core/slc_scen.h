/* core/slc_scen.h – Kennzahlen der Szenarioanalyse und Copula-Szenarien (SimLev core, seit 1.6.7)
 * Zweck:      Krisenfenster von scenario_crisis, der Rechenteil von scenario_copula (Anpassung, Ziehung und Ränder
 *             des elliptischen Wegs, Ränder und Zusammenfassung auch für den Vine-Weg) und der Rechenteil von
 *             scenario_entropy_pooling (Prior, Mittel, Zeilen der Annahmen, duale Aufgabe mit dem Optimierer
 *             sl_minimize, Erfüllung, Zusammenfassung, Korrelation, effektive Anzahl) an einer Stelle für R, Python
 *             und Julia (bis 1.6.6 je Sprache eine Fassung in scenarios.R/.py/.jl). Die Risikokennzahlen von scenario_risk
 *             liegen in research_vec (op 25, core/research_core_impl.h). Prüfungen, Sortieren, Füllen der Kurse
 *             (.fill_na), Datumsumwandlung, Startwert und Hauptstrom, Hinweise, Meldungstexte, Tabellen und
 *             Ergebnisobjekte bleiben in den Sprachen; beim Entropy Pooling auch die Erweiterung der Annahmen, die
 *             Auswertung von view_prob und die Annahmen auf Spalten außerhalb von assets und states (fertige Zeilen).
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz): Summen sl_r_sum, Matrixprodukte
 *             sl_matmul, kumulierte Produkte und Maxima sl_r_cumprod/sl_r_cummax, min wie R (fehlend, sobald ein Wert
 *             fehlt), Quotienten je Element nach IEEE. Tage als double, Matrizen spaltenweise, fehlende Werte: ein Zustand.
 *             Zufall nur aus dem übergebenen Strom (der Host rechnet auf einer Kopie und schreibt bei Erfolg zurück);
 *             Threads nur in sl_pt_mt/sl_qt_mt/sl_tcop_nu (Ergebnis unabhängig von ihrer Zahl).
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/dep_fuzz.R, scen_fuzz.R und ep_fuzz.R (gegen R 1.6.6), copula_fuzz.R,
 *             vine_fuzz.R und der Katalog (planung, copula, vine).
 */
#ifndef SLC_SCEN_H
#define SLC_SCEN_H

#include <stdint.h>

#include "slc.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Krisenfenster: P n x k gefüllte Kurse (Zeilen aufsteigend nach day), w k Gewichte (normiert im Kern auf Summe 1),
 * cs/ce nc Tage von Beginn und Ende; handel NULL (jede Zeile; andere Werte bis zur Korrekturstufe interner Fehler).
 * ok nc: 0 = übersprungen (außerhalb, Fenster ohne zwei Zeilen, fehlender Startkurs einer Anlage mit Gewicht != 0);
 * se nc x 2: erste und letzte Zeile (1-basiert); res nc x (4 + k) spaltenweise: portfolio (Prozent), max_drawdown
 * (Prozent), days_to_recover, days_to_recover_rebalanced (NA ohne rebalance), je Anlage die Rendite im Fenster
 * (Prozent). */
int sl_scen_crisis(sl_ctx *cx, int64_t n, int64_t k, const double *P, const double *day, const double *w, int64_t nc,
                   const double *cs, const double *ce, int rebalance, const unsigned char *handel, unsigned char *ok,
                   int32_t *se, double *res) SL_NOTHROW;

/* Anpassung des elliptischen Wegs von scenario_copula. X T x k Periodenrenditen (vom Host geprüft, T >= 2); fam 0 = t,
 * 1 = gaussian; nthreads für qt (nur t). Folge wie R 1.6.6: U = rank(average) / (T + 1) je Spalte; tau wie .kendall
 * (sl_dep_cormat, Kendall); R = sin(pi tau / 2); ist der kleinste Eigenwert < 1e-6: R = cov2cor(V D t(V)) mit
 * D = diag(pmax(ev, 1e-6)) und zwei vollen Matrixprodukten, *korr = 1; Ri = R^-1, ldR = log det R; t: nu über
 * sl_tcop_nu(U, Ri, ldR, 2.1, 100, 2^-13), gaussian: nu = Inf. R k x k. rand Bitfeld der Randhinweise: Bit 0 =
 * nu > 100 - 1e-3 (100 - 2.1) (Obergrenze des Suchbereichs), übrige Bits frei. sdk = 1: Kendall über cor mit
 * Streuung 0 (nur bei nicht endlichen Werten; Warnung des Hosts). flat k: 1 = Spalte ohne Schwankung (nur gemeldet).
 * Fehler der Bausteine (Eigenwerte, Cholesky) mit deren Text. */
int sl_scen_cop_fit(sl_ctx *cx, int64_t T, int k, const double *X, int fam, int nthreads, double *R, double *nu,
                    int *korr, int *rand, int *sdk, unsigned char *flat) SL_NOTHROW;

/* Ziehung des elliptischen Wegs. R k x k, nu (Inf = Gauß), st ns Spalten 1..k der Stress-Anlagen in der Reihenfolge
 * von stress, lo/hi ns Bänder; Z n x k. Folge der Ziehungen: ns = 0: rnorm(n k), [t] rchisq(n, nu); ns = 1:
 * runif(n, lo, hi) -> qt bzw. qnorm; ns > 1: je Block m (zuerst 1e5, dann min(1e6, max(1e5, ceil(1.2 (n - nz) /
 * max(nz / drawn, 1e-7))))) rnorm(m ns), [t] rchisq(m, nu), Test pt bzw. pnorm in allen Bändern; danach, falls
 * übrige Anlagen: rnorm(n nr), [t] rchisq(n, nu + ns). hits: Treffer (< n: Obergrenze von 5e7 gezogenen Zeilen
 * erreicht, Z dann unvollständig); drawn: gezogene Zeilen der Verwerfung (0 bei ns <= 1). */
int sl_scen_cop_draw(sl_ctx *cx, sl_rng *rs, int64_t n, int k, const double *R, double nu, int ns, const int32_t *st,
                     const double *lo, const double *hi, int nthreads, double *Z, int64_t *hits,
                     double *drawn) SL_NOTHROW;

/* Ränder und Zusammenfassung (beide Wege). X T x k Historie, Z n x k; art 0 = t (V = pt(Z, nu)), 1 = Gauß
 * (V = pnorm(Z)), 2 = Z schon gleichverteilt (Vine-Weg). Y[, j] = approx((1..T - 0.5) / T, sort(X[, j]), V[, j],
 * rule = 2)$y (Sortierung stabil). summ k x 4: colMeans(X), colMeans(Y), sd je Spalte von X und Y; C k x k
 * Pearson-Korrelation von Y; sd0 = 1: cor(Y) gäbe "the standard deviation is zero" (Warnung des Hosts). */
int sl_scen_cop_margins(sl_ctx *cx, int64_t T, int k, const double *X, int64_t n, const double *Z, int art, double nu,
                        int nthreads, double *Y, double *summ, double *C, int *sd0) SL_NOTHROW;

/* Entropy Pooling, Vorbereitung. X T x K Spalten vars (assets, dann states; vom Host geprüft); prior T Werte oder NULL
 * (gleichverteilt rep(1 / T, T)); p T = prior / sum(prior). m0 K: sum(p x_j). own K (0/1), ctr K: Zentrum
 * c_j = own_j ? ctr_j : m0_j (mu_of); sdc K: sqrt(sum(p (x_j - c_j)^2)) (sd_of). flat K: 1 = alle Werte der Spalte
 * gleich (nur gemeldet, vom Host noch nicht ausgewertet). */
int sl_scen_ep_prep(sl_ctx *cx, int64_t T, int K, const double *X, const double *prior, const unsigned char *own,
                    const double *ctr, double *p, double *m0, double *sdc, unsigned char *flat) SL_NOTHROW;

/* Entropy Pooling, Annahmen und duale Lösung. X T x K wie sl_scen_ep_prep; F T x nf fertige Zeilen des Hosts
 * (view_prob, Annahmen auf Spalten außerhalb von vars). m Zeilen: art 0 = F[, j1], 1 = x_j1 (mean),
 * 2 = (x_j1 - c1)^2 (vol), 3 = (x_j1 - c1) (x_j2 - c2) (cor), 4 = x_j1 - x_j2 (rank); j1/j2 1-basiert; val Wert der
 * Annahme, s1/s2 sd_of (nur cor); sg 0 "=", 1 "<=", -1 ">=". Zielwert vol val^2, cor (val s1) s2, sonst val; sg = -1
 * dreht Zeile und Zielwert. Duale Aufgabe wie R 1.6.6: e = -A'l, mx = max(e), w = p exp(e - mx), Z = sum(w),
 * Wert log(Z) + mx + sum(l b), Gradient b - A q; sl_minimize (PBFGS, Start 0, untere Schranke 0 bei Ungleichungen,
 * maxit 5000, reltol 1e3 eps, gtol 1e-12). q T = dual(par).q (m = 0: q = p); l m duale Lösung (darf NULL sein);
 * viol m: A q - b, Ungleichungen pmax(., 0) (darf NULL sein); vmax = max |viol|; effn = exp(-sum(q log q)) über q > 0.
 * regel 0: code Bit 0 = vmax > 1e-4 max(1, |b|) (Warnung des Hosts); seit 1.6.7 regel 1: Bit 0, wenn eine Zeile
 * ihre eigene Toleranz verfehlt (|viol| > 1e-4 max(|b|, Streuung der Zeile unter p)), ab Bit 2 die Zahl dieser Zeilen,
 * Bit 1, wenn effn < 2 (nur mit Annahmen). conv Code des Optimierers. Fehler des Optimierers (z. B. nicht endlicher Startwert) mit dessen Text. */
int sl_scen_ep_solve(sl_ctx *cx, int64_t T, int K, const double *X, int nf, const double *F, int m, const int32_t *art,
                     const int32_t *j1, const int32_t *j2, const double *c1, const double *c2, const double *val,
                     const double *s1, const double *s2, const int32_t *sg, const double *p, int regel, double *q,
                     double *l, double *viol, double *vmax, double *effn, int *code, int *conv) SL_NOTHROW;

/* Entropy Pooling, Zusammenfassung. X T x K (vars; die ersten ka Spalten = assets), p, q T. summ K x 4: mean_prior,
 * mean_post, sd_prior, sd_post (sqrt(sum(w (x - m)^2)), m = sum(w x)). R ka x ka Korrelation nachher wie R 1.6.6:
 * cov2cor(crossprod((Xa - colSums(Xa q)) sqrt(q))); Spalten mit Varianz <= 0 oder nicht endlich NA (ohne Warnung).
 * cw: 1 = cov2cor auf der ganzen Matrix, 2 = auf der Teilmatrix gäbe "diag(V) had non-positive or NA entries"
 * (Warnung des Hosts), sonst 0. */
int sl_scen_wstats(sl_ctx *cx, int64_t T, int K, int ka, const double *X, const double *p, const double *q,
                   double *summ, double *R, int *cw) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
