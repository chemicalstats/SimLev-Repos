/* llgls.c – Prototyp: Regression mit Fehler "Zufallsweg + Messrauschen" (lokales Niveau, freier Achsenabschnitt)
 * Modell (Niveau):  e_j = mu_j + Z_j' b + u_j,  mu_j = mu_{j-1} + w_j,  Var u = (1-lam) s2, Var w = lam s2 d_j
 * Kalman-Filter mit diffusem Start (a_1 = e_1), dieselbe Filterung fuer e und jede Spalte von Z (GLS ueber Innovationen),
 * lam in [0,1] ueber konzentrierte Likelihood (Raster 41 Punkte in logit, dann goldener Schnitt). NaN in e = keine Beobachtung.
 * Ausgabe: b (k), Kovarianz (k*k), lam, s2, loglik, n_eff.  lam=0: KQ auf Niveaus mit freiem Achsenabschnitt; lam=1: KQ auf Differenzen. */
#include <math.h>
#include <stdlib.h>
#include <string.h>
static double conc(const double *e, const double *Z, const double *d, int n, int k, double lam,
                   double *b, double *V, double *s2o, int *neff, double *w) {
  /* w: Arbeitsfeld (k+1) Zustaende + k*k + k + k*k */
  double *a = w, *A = w + (k + 1), *c = A + k * k, *L = c + k;
  double P = 0, sly = 0, syy = 0, slF = 0; int m = 0, first = 1; double acc = 0;
  memset(A, 0, sizeof(double) * k * k); memset(c, 0, sizeof(double) * k);
  double vz[8];
  for (int t = 0; t < n; ++t) {
    if (!first) acc += lam * d[t];
    if (isnan(e[t])) continue;
    if (first) { a[0] = e[t]; for (int j = 0; j < k; ++j) a[j + 1] = Z[t + (size_t) j * n]; P = 1 - lam; first = 0; acc = 0; continue; }
    double Pp = P + acc; acc = 0; double F = Pp + (1 - lam); if (F <= 0) F = 1e-300; double K = Pp / F;
    double vy = e[t] - a[0]; a[0] += K * vy;
    for (int j = 0; j < k; ++j) { vz[j] = Z[t + (size_t) j * n] - a[j + 1]; a[j + 1] += K * vz[j]; }
    P = Pp * (1 - K);
    for (int i = 0; i < k; ++i) { c[i] += vz[i] * vy / F; for (int j = 0; j < k; ++j) A[i + j * k] += vz[i] * vz[j] / F; }
    syy += vy * vy / F; slF += log(F); ++m;
  }
  /* Cholesky A = L L' */
  for (int i = 0; i < k; ++i) for (int j = 0; j <= i; ++j) {
    double s = A[i + j * k]; for (int q = 0; q < j; ++q) s -= L[i + q * k] * L[j + q * k];
    L[i + j * k] = (i == j) ? sqrt(s > 0 ? s : 1e-300) : s / L[j + j * k]; }
  for (int i = 0; i < k; ++i) { double s = c[i]; for (int q = 0; q < i; ++q) s -= L[i + q * k] * b[q]; b[i] = s / L[i + i * k]; }
  for (int i = k - 1; i >= 0; --i) { double s = b[i]; for (int q = i + 1; q < k; ++q) s -= L[q + i * k] * b[q]; b[i] = s / L[i + i * k]; }
  double rss = syy; for (int i = 0; i < k; ++i) rss -= b[i] * c[i];
  double s2 = rss / (m - k); *s2o = s2; *neff = m; (void) sly;
  if (V) { /* V = s2 * A^-1 ueber L */
    for (int col = 0; col < k; ++col) { double x[8];
      for (int i = 0; i < k; ++i) { double s = (i == col); for (int q = 0; q < i; ++q) s -= L[i + q * k] * x[q]; x[i] = s / L[i + i * k]; }
      for (int i = k - 1; i >= 0; --i) { double s = x[i]; for (int q = i + 1; q < k; ++q) s -= L[q + i * k] * x[q]; x[i] = s / L[i + i * k]; }
      for (int i = 0; i < k; ++i) V[i + col * k] = s2 * x[i]; } }
  return -0.5 * (m * log(rss / m) + slF);
}
void llgls(const double *e, const double *Z, const double *d, const int *np, const int *kp, const double *lamfix,
           double *b, double *V, double *lam, double *s2, double *ll, int *neff) {
  int n = *np, k = *kp; double *w = (double *) malloc(sizeof(double) * (k + 1 + 2 * k * k + k + 8));
  double best = -INFINITY, bp = 0, s; int m;
  if (*lamfix >= 0) { *ll = conc(e, Z, d, n, k, *lamfix, b, V, s2, neff, w); *lam = *lamfix; free(w); return; }
  const int G = 41; const double lo = -20, hi = 20, st = (hi - lo) / (G - 1);
  for (int g = 0; g < G; ++g) { double p = lo + g * st, l = conc(e, Z, d, n, k, 1 / (1 + exp(-p)), b, NULL, &s, &m, w); if (l > best) { best = l; bp = p; } }
  double A = bp - st, B = bp + st; const double gr = 0.6180339887498949;
  double x1 = B - gr * (B - A), x2 = A + gr * (B - A);
  double f1 = conc(e, Z, d, n, k, 1 / (1 + exp(-x1)), b, NULL, &s, &m, w), f2 = conc(e, Z, d, n, k, 1 / (1 + exp(-x2)), b, NULL, &s, &m, w);
  for (int it = 0; it < 40 && B - A > 1e-6; ++it) {
    if (f1 < f2) { A = x1; x1 = x2; f1 = f2; x2 = A + gr * (B - A); f2 = conc(e, Z, d, n, k, 1 / (1 + exp(-x2)), b, NULL, &s, &m, w); }
    else { B = x2; x2 = x1; f2 = f1; x1 = B - gr * (B - A); f1 = conc(e, Z, d, n, k, 1 / (1 + exp(-x1)), b, NULL, &s, &m, w); } }
  double p = 0.5 * (A + B); if (p > 19.9) *lam = 1; else if (p < -19.9) *lam = 0; else *lam = 1 / (1 + exp(-p));
  *ll = conc(e, Z, d, n, k, *lam, b, V, s2, neff, w); free(w);
}
