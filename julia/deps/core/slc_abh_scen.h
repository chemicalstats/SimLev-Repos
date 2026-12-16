/* core/slc_abh_scen.h – Copula-Szenarien: Anpassung, Ziehung und Ränder (SimLev core, seit 1.7.0)
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/dep_fuzz.R, scen_fuzz.R und ep_fuzz.R (gegen R 1.6.6), copula_fuzz.R,
 *             vine_fuzz.R und der Katalog (planung, copula, vine).
 *
 * Inhalt:     sl_scen_cop_fit, sl_scen_cop_draw, sl_scen_cop_margins.
 */
#ifndef SLC_ABH_SCEN_H
#define SLC_ABH_SCEN_H

#include <stdint.h>

#include "slc_gkx_ctx.h"
#include "slc_gzu_rng.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Anpassung des elliptischen Wegs von scenario_copula. X T x k Periodenrenditen (vom Host geprüft, T >= 2); fam 0 = t,
 * 1 = gaussian; nthreads für qt (nur t). Folge wie R 1.6.6: U = rank(average) / (T + 1) je Spalte; tau wie .kendall
 * (sl_dep_cormat, Kendall); R = sin(pi tau / 2); ist der kleinste Eigenwert < 1e-6: R = cov2cor(V D t(V)) mit
 * D = diag(pmax(ev, 1e-6)) und zwei vollen Matrixprodukten, *korr = 1; Ri = R^-1, ldR = log det R; t: nu über
 * sl_tcop_nu(U, Ri, ldR, 2.1, 100, 2^-13), gaussian: nu = Inf. R k x k. rand Bitfeld der Randhinweise: Bit 0 =
 * nu > 100 - 1e-3 (100 - 2.1) (Obergrenze des Suchbereichs), übrige Bits frei. sdk = 1: Kendall über cor mit
 * Streuung 0 (nur bei nicht endlichen Werten; Warnung des Hosts). flat k: 1 = Spalte ohne Schwankung (nur gemeldet).
 * Fehler der Bausteine (Eigenwerte, Cholesky) mit deren Text. Längen: n_X = T k, cap_R mindestens k k (Produkte ohne
 * Überlauf; falsch: SL_EARG "interner Fehler: <funktion>: ..."). */
int sl_scen_cop_fit(sl_ctx *cx, int64_t T, int k, int64_t n_X, const double *X, int fam, int nthreads, int64_t cap_R,
                    double *R, double *nu, int *korr, int *rand, int *sdk, unsigned char *flat) SL_NOTHROW;

/* Ziehung des elliptischen Wegs. R k x k, nu (Inf = Gauß), st ns Spalten 1..k der Stress-Anlagen in der Reihenfolge
 * von stress, lo/hi ns Bänder; Z n x k. Folge der Ziehungen: ns = 0: rnorm(n k), [t] rchisq(n, nu); ns = 1:
 * runif(n, lo, hi) -> qt bzw. qnorm; ns > 1: je Block m (zuerst 1e5, dann min(1e6, max(1e5, ceil(1.2 (n - nz) /
 * max(nz / drawn, 1e-7))))) rnorm(m ns), [t] rchisq(m, nu), Test pt bzw. pnorm in allen Bändern; danach, falls
 * übrige Anlagen: rnorm(n nr), [t] rchisq(n, nu + ns). hits: Treffer (< n: Obergrenze von 5e7 gezogenen Zeilen
 * erreicht, Z dann unvollständig); drawn: gezogene Zeilen der Verwerfung (0 bei ns <= 1). Längen (R stammt aus einer
 * früheren Anpassung): n_R = k k, n_lo = n_hi = ns, cap_Z mindestens n k. */
int sl_scen_cop_draw(sl_ctx *cx, sl_rng *rs, int64_t n, int k, int64_t n_R, const double *R, double nu, int ns,
                     const int32_t *st, int64_t n_lo, const double *lo, int64_t n_hi, const double *hi, int nthreads,
                     int64_t cap_Z, double *Z, int64_t *hits, double *drawn) SL_NOTHROW;

/* Ränder und Zusammenfassung (beide Wege). X T x k Historie, Z n x k; art 0 = t (V = pt(Z, nu)), 1 = Gauß
 * (V = pnorm(Z)), 2 = Z schon gleichverteilt (Vine-Weg). Y[, j] = approx((1..T - 0.5) / T, sort(X[, j]), V[, j],
 * rule = 2)$y (Sortierung stabil). summ k x 4: colMeans(X), colMeans(Y), sd je Spalte von X und Y; C k x k
 * Pearson-Korrelation von Y; sd0 = 1: cor(Y) gäbe "the standard deviation is zero" (Warnung des Hosts). Längen: n_X =
 * T k, n_Z = n k, cap_Y mindestens n k, cap_summ k 4, cap_C k k. */
int sl_scen_cop_margins(sl_ctx *cx, int64_t T, int k, int64_t n_X, const double *X, int64_t n, int64_t n_Z,
                        const double *Z, int art, double nu, int nthreads, int64_t cap_Y, double *Y, int64_t cap_summ,
                        double *summ, int64_t cap_C, double *C, int *sd0) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
