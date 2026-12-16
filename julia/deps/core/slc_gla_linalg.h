/* core/slc_gla_linalg.h – Schnittstelle der C-Bibliothek slc (SimLev core): lineare Algebra, Matrixprodukt,
 * kleinste Quadrate und Logit-IRLS, Stineman-Interpolation, kubischer Glättungsspline, Kerndichte
 *
 * Verfahren:  siehe die Kerndateien slc_gla_linalg.cpp (Cholesky, Band-Cholesky, Dreieckslöser,
 *             SPD-Löser, symmetrische Eigenwerte per Householder + QL), slc_gla_matmul.cpp (Matrixprodukt),
 *             slc_gla_lsq.cpp (Householder-QR mit begrenzter Spaltenpivotisierung, Logit-IRLS),
 *             slc_gla_stine.cpp (Stineman), slc_gla_spline.cpp (Reinsch-Spline mit GCV), slc_gmo_kde.cpp
 *             (Gauß-Kerndichte); jede nennt ihre Quellen.
 * Quellen:    Literatur je Kerndatei.
 * Konstanten: keine.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: R 4.3.3, stinepack 1.5 (nur Plausibilität).
 *
 * Eingebunden von slc.h und von jeder Datei, die diese Erklärungen benutzt; bindet slc_gkx_ctx.h selbst ein.
 *
 * Felder: double spaltenweise, führende Dimension = Zeilenzahl. Indizes in Ergebnissen 1-basiert.
 * Matrix- und Modellfunktionen: nicht endliche Eingaben ergeben SL_ENONFINITE (mit Funktionsnamen),
 * leere bzw. zu kleine Eingaben SL_ESMALL, sofern unten nichts anderes steht. Das Matrixprodukt
 * folgt IEEE (NaN pflanzt sich fort) und scheitert nur an den Längen der Felder.
 * Längen: n_<feld> ist die Zahl der Werte eines Eingabefelds (genau), cap_<feld> der Platz eines Ausgabefelds
 * (mindestens); falsche Längen ergeben SL_EARG ("interner Fehler: <funktion>: ...").
 */
#ifndef SLC_GLA_LINALG_H
#define SLC_GLA_LINALG_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

/* C++ (seit 1.6.0): Die Funktionen von slc werfen nie (C-Regeln, kein longjmp). SL_NOTHROW sagt das dem
 * Übersetzer; ohne die Angabe legt g++ an jedem Aufruf über Dateigrenzen Ausnahmepfade an und ordnet heiße
 * Schleifen anders (gemessen: MS-GARCH-Fit in Julia 7 % langsamer). Ändert weder Bindung noch ABI. */
#ifndef SL_NOTHROW
#if defined(__cplusplus) && (defined(__GNUC__) || defined(__clang__))
#define SL_NOTHROW __attribute__((nothrow))
#else
#define SL_NOTHROW
#endif
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* ── Lineare Algebra (slc_gla_linalg.cpp) ──────────────────────────────────── */

/* A = R'R, R obere Dreiecksmatrix (n x n, unteres Dreieck 0); gelesen wird das obere Dreieck von A.
 * Längen: n_A = n n, cap_R >= n n */
int sl_chol(sl_ctx *cx, int64_t n, int64_t n_A, const double *A, int64_t cap_R, double *R) SL_NOTHROW;
/* op(T) X = B mit T = oberes (upper = 1) bzw. unteres Dreieck von R (n x n), op = T' bei trans = 1;
 * B (n x nrhs) wird überschrieben. Längen: n_R = n n, n_B = n nrhs */
int sl_trisolve(sl_ctx *cx, int64_t n, int64_t nrhs, int64_t n_R, const double *R, int upper, int trans, int64_t n_B,
                double *B) SL_NOTHROW;
/* A X = B für symmetrisch positiv definites A (oberes Dreieck gelesen); B wird überschrieben;
 * logdet (NULL oder) = log det A. Längen: n_A = n n, n_B = n nrhs */
int sl_solve_spd(sl_ctx *cx, int64_t n, int64_t nrhs, int64_t n_A, const double *A, int64_t n_B, double *B,
                 double *logdet) SL_NOTHROW;
/* log det A für symmetrisch positiv definites A (ohne Konditionsprüfung). Länge: n_A = n n */
int sl_logdet_spd(sl_ctx *cx, int64_t n, int64_t n_A, const double *A, double *logdet) SL_NOTHROW;
/* symmetrische Eigenwerte (absteigend) und -vektoren (Spalten); gelesen wird das untere Dreieck.
 * Längen: n_A = n n; vectors NULL (cap_vectors = 0) nur ohne want_vectors, sonst cap_vectors >= n n */
int sl_eigen_sym(sl_ctx *cx, int64_t n, int64_t n_A, const double *A, int want_vectors, double *values,
                 int64_t cap_vectors, double *vectors) SL_NOTHROW;
/* Band-Cholesky A = L L' für symmetrisch positiv definites Band A (Halbbandbreite kd) an Ort und
 * Stelle; Speicher ab[(i - j) + j (kd + 1)] = A[i, j] für j <= i <= min(n - 1, j + kd) (unteres Band).
 * Länge: n_ab = (kd + 1) n */
int sl_chol_band(sl_ctx *cx, int64_t n, int kd, int64_t n_ab, double *ab) SL_NOTHROW;

/* ── Matrixprodukt (slc_gla_matmul.cpp) ─────────────────────────────────────── */

/* A B (A m x k, B k x n), X'Y (X m x k, Y m x n), X Y' (X m x k, Y n x k); C ist das Ergebnis. Längen: die
 * Eingaben genau wie angegeben, cap_C >= Zahl der Werte von C (m n bzw. k n bzw. m n). Rückgabe: Status */
int sl_matmul(sl_ctx *cx, int64_t m, int64_t k, int64_t n, int64_t n_A, const double *A, int64_t n_B,
              const double *B, int64_t cap_C, double *C) SL_NOTHROW;
int sl_crossprod(sl_ctx *cx, int64_t m, int64_t k, int64_t n, int64_t n_X, const double *X, int64_t n_Y,
                 const double *Y, int64_t cap_C, double *C) SL_NOTHROW;
int sl_tcrossprod(sl_ctx *cx, int64_t m, int64_t k, int64_t n, int64_t n_X, const double *X, int64_t n_Y,
                  const double *Y, int64_t cap_C, double *C) SL_NOTHROW;

/* ── Kleinste Quadrate und Logit-IRLS (slc_gla_lsq.cpp) ─────────────────────── */

/* y ~ X (m x n) mit Gewichten w (NULL: 1); pivot = 1 begrenzte, 2 volle Spaltenpivotisierung.
 * coef (n): ausgefallene Koeffizienten fehlend; fitted (m, NULL erlaubt) = X b;
 * rank; perm (n): Spaltenreihenfolge der Zerlegung, 1-basiert (die ersten rank Spalten zählen).
 * Längen: n_X = m n, n_y = m, n_w = m (w NULL: 0) */
int sl_lsfit(sl_ctx *cx, int64_t m, int n, int64_t n_X, const double *X, int64_t n_y, const double *y, int64_t n_w,
             const double *w, double tol, int pivot, double *coef, double *fitted, int *rank, int32_t *perm) SL_NOTHROW;
/* Logit-Modell y ~ X per IRLS; y in [0, 1]; maxit Schritte, tol Abbruch der Devianz;
 * coef (n) wie sl_lsfit; converged 1/0. Längen: n_X = m n, n_y = m */
int sl_logit_irls(sl_ctx *cx, int64_t m, int n, int64_t n_X, const double *X, int64_t n_y, const double *y,
                  int maxit, double tol, double *coef, int *converged) SL_NOTHROW;

/* ── Stineman-Interpolation (slc_gla_stine.cpp) ────────────────────────────── */

/* x streng steigend (n >= 1); scale = 1: Steigungen auf skalierten Daten (wie heute "scaledstineman");
 * yout = NA außerhalb [x_1, x_n] bzw. für NaN in xout. Längen: n_y = n, n_yp = n */
int sl_stineman(sl_ctx *cx, int64_t n, const double *x, int64_t n_y, const double *y, int64_t nout, const double *xout,
                double *yout) SL_NOTHROW;
int sl_stineman_slopes(sl_ctx *cx, int64_t n, const double *x, int64_t n_y, const double *y, int scale,
                       double *yp) SL_NOTHROW;
int sl_stineman_eval(sl_ctx *cx, int64_t n, const double *x, int64_t n_y, const double *y, int64_t n_yp,
                     const double *yp, int64_t nout, const double *xout, double *yout) SL_NOTHROW;

/* ── Kubischer Glättungsspline (slc_gla_spline.cpp) ────────────────────────── */

/* x, y, w (NULL: 1) Länge n; lambda <= 0: Wahl per GCV. Ausgabe (Felder der Länge n):
 * nk verschiedene Knoten, g = Werte, gam = zweite Ableitungen an den Knoten (0 an den Rändern); nk, knots, g und
 * gam dürfen nicht NULL sein, lambda_out, df und gcv schon (dann ohne diese Ausgabe).
 * Längen: n_y = n, n_w = n (w NULL: 0); sl_smspline_predict: n_g = n_gam = nk */
int sl_smspline_fit(sl_ctx *cx, int64_t n, const double *x, int64_t n_y, const double *y, int64_t n_w, const double *w,
                    double lambda, int64_t *nk, double *knots, double *g, double *gam,
                    double *lambda_out, double *df, double *gcv) SL_NOTHROW;
int sl_smspline_predict(sl_ctx *cx, int64_t nk, const double *knots, int64_t n_g, const double *g, int64_t n_gam,
                        const double *gam, int64_t nout, const double *xout, double *yout) SL_NOTHROW;

/* ── Gauß-Kerndichte (slc_gmo_kde.cpp) ─────────────────────────────────────── */

/* Dichte auf ngrid Punkten von from bis to; w (NULL: 1/n). Länge: n_w = n (w NULL: 0) */
int sl_kde(sl_ctx *cx, int64_t n, const double *x, int64_t n_w, const double *w, double bw,
           int64_t ngrid, double from, double to, double *xgrid, double *y) SL_NOTHROW;
/* Bandbreite nach Silvermans Faustregel 0.9 min(sd, IQR/1.34) n^(-1/5) */
int sl_kde_bw(sl_ctx *cx, int64_t n, const double *x, double *bw) SL_NOTHROW;

/* ── Innere Rechenfunktionen (nur für den Kern; ohne Längenprüfung) ─────────────── */

/* wie sl_matmul, sl_crossprod, sl_tcrossprod (slc_gla_matmul.cpp); können nicht scheitern */
void slc_matmul(int64_t m, int64_t k, int64_t n, const double *A, const double *B, double *C) SL_NOTHROW;
void slc_crossprod(int64_t m, int64_t k, int64_t n, const double *X, const double *Y, double *C) SL_NOTHROW;
void slc_tcrossprod(int64_t m, int64_t k, int64_t n, const double *X, const double *Y, double *C) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GLA_LINALG_H */
