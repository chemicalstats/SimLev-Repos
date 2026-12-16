/* core/slc_abh_scen.cpp – Kennzahlen der Szenarioanalyse und Copula-Szenarien (SimLev core, seit 1.7.0; Schnittstelle
 * slc_abh_scen.h). Rechenweg von SimLev 1.6.6 (R scenario_crisis, scenario_copula, scenario_entropy_pooling), Ausdruck
 * für Ausdruck.
 */
#include "slc_abh_scen.h"
#include "slc_gnu_scen.h"
#include "slc_abh_dep.h"
#include "slc_gkx_internal.h"
#include "slc_gla_linalg.h"
#include "slc_gpa_prep.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"

#include <float.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto SCEN_EIG_MIN = 1e-6;
static constexpr auto SCEN_NU_MAX = 100.0;
static constexpr auto SCEN_NU_MIN = 2.1;
static constexpr auto SCEN_NU_TOL = 0.0001220703125;
static constexpr auto SCEN_NU_MAX_G = 100;
static constexpr auto SCEN_NU_RAND_REL = 1e-3;
static constexpr auto SCEN_DRAW_ANTEIL_MIN = 1e-7;
static constexpr auto SCEN_DRAW_M_MAX = 1e6;
static constexpr auto SCEN_DRAW_M_MIN = 1e5;
#ifndef SL_SCEN_MAXDRAW


#define SL_SCEN_MAXDRAW 5e7      /* Obergrenze der Verwerfung (gezogene Zeilen) */
#endif
namespace {

/* t(A) für A r x c */
void trans(int r, int c, const double *A, double *out)
{
    for (int j = 0; j < c; j++) for (int i = 0; i < r; i++) out[(size_t) i * c + j] = A[(size_t) j * r + i];
}

/* Längen: a b (ohne Überlauf) Werte, genau (cap = 0) bzw. mindestens (cap = 1) */
int pruef_ab(sl_ctx *cx, const char *fn, const char *feld, int64_t ist, int64_t a, int64_t b, int cap)
{
    int64_t s;
    if (slc_pruef_prod(cx, fn, feld, a, b, &s) != SL_OK) return cx->status;
    return cap ? slc_pruef_cap(cx, fn, feld, ist, s) : slc_pruef_len(cx, fn, feld, ist, s);
}

/* Wachsender Puffer für die Blöcke der Verwerfung */
int grow(double **p, int64_t *cap, int64_t need)
{
    if (need <= *cap) return 1;
    double *q = (double *) realloc(*p, (size_t) need * sizeof(double));
    if (!q) return 0;
    *p = q; *cap = need;
    return 1;
}
}  // namespace
extern "C" {



int sl_scen_cop_fit(sl_ctx *cx, int64_t T, int k, int64_t n_X, const double *X, int fam, int nthreads, int64_t cap_R,
                    double *R, double *nu, int *korr, int *rand, int *sdk, unsigned char *flat)
{
    Mem mem;
    int64_t i, j, q;
    int st;
    *korr = 0; *rand = 0; *sdk = 0; *nu = INFINITY;
    if (T < 2 || k < 1 || (fam != 0 && fam != 1)) return sl_fail(cx, SL_EARG, "interner Fehler: scen_cop_fit");
    if (pruef_ab(cx, "sl_scen_cop_fit", "X", n_X, T, k, 0) != SL_OK ||
        pruef_ab(cx, "sl_scen_cop_fit", "R", cap_R, k, k, 1) != SL_OK)
        return cx->status;
    const int64_t kk = (int64_t) k * k;
    double *U = mem.d(T * k), *ev = mem.d(k), *V = mem.d(kk), *D = mem.d(kk), *W = mem.d(kk), *Vt = mem.d(kk),
           *Ri = mem.d(kk);
    if (!U || !ev || !V || !D || !W || !Vt || !Ri) return sl_fail(cx, SL_ENOMEM, "scen_cop_fit: kein Speicher");
    /* Spalten ohne Schwankung (nur gemeldet) */
    for (j = 0; j < k; j++) {
        const double *x = X + T * j;
        flat[j] = 1;
        for (i = 1; i < T; i++) if (!(x[i] == x[0])) { flat[j] = 0; break; }
    }
    /* U <- apply(X, 2, .pobs): rank(x, ties.method = "average") / (length(x) + 1) */
    for (j = 0; j < k; j++) {
        if (sl_r_rank(T, X + T * j, 0, U + T * j) != SL_OK) return sl_fail(cx, SL_ENOMEM, "scen_cop_fit: kein Speicher");
        for (i = 0; i < T; i++) U[i + T * j] = U[i + T * j] / (double) (T + 1);
    }
    /* tau <- .kendall(X); R <- sin(pi * tau / 2) */
    if ((st = sl_dep_cormat(cx, T, k, n_X, X, 4, cap_R, R, 1, sdk)) != SL_OK) return st;
    for (q = 0; q < kk; q++) R[q] = sl_sin(M_PI * R[q] / 2);
    /* kleinster Eigenwert < 1e-6: R <- cov2cor(V diag(pmax(ev, 1e-6)) t(V)) */
    if ((st = sl_eigen_sym(cx, k, kk, R, 1, ev, kk, V)) != SL_OK) return st;
    double mn = ev[0];
    for (j = 1; j < k; j++) if (ev[j] < mn) mn = ev[j];
    if (mn < SCEN_EIG_MIN) {
        int w;
        for (q = 0; q < kk; q++) D[q] = 0.0;
        for (j = 0; j < k; j++) D[j + (int64_t) k * j] = SCEN_EIG_MIN > ev[j] ? SCEN_EIG_MIN : ev[j];
        slc_matmul(k, k, k, V, D, W);
        trans(k, k, V, Vt);
        slc_matmul(k, k, k, W, Vt, D);
        slc_r_cov2cor(k, D, R, &w);
        *korr = 1;
    }
    /* Ri <- solve(R), ldR <- log det R (auch bei Gauß, wie bisher); t: nu = optimize(-ll_t, c(2.1, 100), tol = eps^0.25) */
    double ldR;
    for (q = 0; q < kk; q++) Ri[q] = 0.0;
    for (j = 0; j < k; j++) Ri[j + (int64_t) k * j] = 1.0;
    if ((st = sl_solve_spd(cx, k, k, kk, R, kk, Ri, NULL)) != SL_OK) return st;
    if ((st = sl_logdet_spd(cx, k, kk, R, &ldR)) != SL_OK) return st;
    if (fam == 1) return SL_OK;
    int flag = 0;
    if ((st = sl_tcop_nu(cx, T, k, T * k, U, kk, Ri, ldR, SCEN_NU_MIN, SCEN_NU_MAX, SCEN_NU_TOL, nthreads, nu, &flag))
        != SL_OK)
        return st;
    if (*nu > SCEN_NU_MAX_G - SCEN_NU_RAND_REL * (SCEN_NU_MAX_G - SCEN_NU_MIN)) *rand |= 1;
    return SL_OK;
}

int sl_scen_cop_draw(sl_ctx *cx, sl_rng *rs, int64_t n, int k, int64_t n_R, const double *R, double nu, int ns,
                     const int32_t *st1, int64_t n_lo, const double *lo, int64_t n_hi, const double *hi, int nthreads,
                     int64_t cap_Z, double *Z, int64_t *hits, double *drawn)
{
    Mem mem;
    const int fin = isfinite(nu);
    int64_t i, q;
    int j, s;
    *hits = n; *drawn = 0.0;
    if (n < 1 || k < 1 || ns < 0 || ns > k) return sl_fail(cx, SL_EARG, "interner Fehler: scen_cop_draw");
    /* R aus einer früheren Anpassung: k x k; Bänder ns; Z n k */
    if (pruef_ab(cx, "sl_scen_cop_draw", "R", n_R, k, k, 0) != SL_OK ||
        slc_pruef_len(cx, "sl_scen_cop_draw", "lo", n_lo, ns) != SL_OK ||
        slc_pruef_len(cx, "sl_scen_cop_draw", "hi", n_hi, ns) != SL_OK ||
        pruef_ab(cx, "sl_scen_cop_draw", "Z", cap_Z, n, k, 1) != SL_OK)
        return cx->status;
    int *sv = (int *) mem.get((size_t) (ns + 1) * sizeof(int)), *rest = (int *) mem.get((size_t) k * sizeof(int));
    if (!sv || !rest) return sl_fail(cx, SL_ENOMEM, "scen_cop_draw: kein Speicher");
    for (j = 0; j < ns; j++) {
        if (st1[j] < 1 || st1[j] > k) return sl_fail(cx, SL_EARG, "interner Fehler: scen_cop_draw st");
        sv[j] = st1[j] - 1;
    }
    int nr = 0;
    for (j = 0; j < k; j++) { int in = 0; for (q = 0; q < ns; q++) if (sv[q] == j) in = 1; if (!in) rest[nr++] = j; }
    for (q = 0; q < n * k; q++) Z[q] = 0.0;
    if (ns == 0) {
        /* Z <- matrix(rnorm(n k), n) %*% chol(R); [t] Z / sqrt(rchisq(n, nu) / nu) */
        double *E = mem.d(n * k), *L = mem.d((int64_t) k * k);
        if (!E || !L) return sl_fail(cx, SL_ENOMEM, "scen_cop_draw: kein Speicher");
        if ((s = sl_rnorm(cx, rs, n * k, 0.0, 1.0, E)) != SL_OK) return s;
        if ((s = sl_chol(cx, k, (int64_t) k * k, R, (int64_t) k * k, L)) != SL_OK) return s;
        slc_matmul((int) n, k, k, E, L, Z);
        if (fin) {
            double *chi = mem.d(n);
            if (!chi) return sl_fail(cx, SL_ENOMEM, "scen_cop_draw: kein Speicher");
            if ((s = sl_rchisq(cx, rs, n, nu, chi)) != SL_OK) return s;
            for (i = 0; i < n; i++) {
                const double sc = sqrt(chi[i] / nu);
                for (j = 0; j < k; j++) Z[(size_t) j * n + i] = Z[(size_t) j * n + i] / sc;
            }
        }
        return SL_OK;
    }
    if (ns == 1) {
        /* u <- runif(n, lo, hi); Z[, st] <- qt(u, nu) bzw. qnorm(u) */
        double *u = mem.d(n);
        if (!u) return sl_fail(cx, SL_ENOMEM, "scen_cop_draw: kein Speicher");
        if ((s = sl_runif(cx, rs, n, lo[0], hi[0], u)) != SL_OK) return s;
        if (fin) s = sl_qt_mt(cx, n, u, nu, 1, Z + (size_t) sv[0] * n, nthreads);
        else s = sl_qnorm(cx, n, u, 0.0, 1.0, 1, Z + (size_t) sv[0] * n);
        if (s != SL_OK) return s;
    } else {
        /* Verwerfung: je Block m Zeilen E <- matrix(rnorm(m ns), m) %*% chol(R[st, st]), [t] E / sqrt(rchisq(m, nu) / nu);
         * behalten, wenn pt(E, nu) bzw. pnorm(E) in allen Bändern liegt */
        double *Rss = mem.d((int64_t) ns * ns), *Ls = mem.d((int64_t) ns * ns);
        if (!Rss || !Ls) return sl_fail(cx, SL_ENOMEM, "scen_cop_draw: kein Speicher");
        sub_mat(R, k, ns, sv, ns, sv, Rss);
        if ((s = sl_chol(cx, ns, (int64_t) ns * ns, Rss, (int64_t) ns * ns, Ls)) != SL_OK) return s;
        double *G = NULL, *E = NULL, *Ub = NULL, *chi = NULL;
        int64_t cG = 0, cE = 0, cU = 0, cC = 0, m = 100000, nz = 0;
        double dr = 0.0;
        s = SL_OK;
        for (;;) {
            if (sl_interrupted(cx)) { s = SL_EINTR; break; }
            if (!grow(&G, &cG, m * ns) || !grow(&E, &cE, m * ns) || !grow(&Ub, &cU, m * ns) || !grow(&chi, &cC, m)) {
                s = sl_fail(cx, SL_ENOMEM, "scen_cop_draw: kein Speicher"); break;
            }
            if ((s = sl_rnorm(cx, rs, m * ns, 0.0, 1.0, G)) != SL_OK) break;
            slc_matmul((int) m, ns, ns, G, Ls, E);
            if (fin) {
                if ((s = sl_rchisq(cx, rs, m, nu, chi)) != SL_OK) break;
                for (i = 0; i < m; i++) {
                    const double sc = sqrt(chi[i] / nu);
                    for (j = 0; j < ns; j++) E[(size_t) j * m + i] = E[(size_t) j * m + i] / sc;
                }
                s = sl_pt_mt(cx, m * ns, E, nu, 1, Ub, nthreads);
            } else s = sl_pnorm(cx, m * ns, E, 0.0, 1.0, 1, Ub);
            if (s != SL_OK) break;
            for (i = 0; i < m; i++) {
                int c = 0;
                for (j = 0; j < ns; j++) { const double u = Ub[(size_t) j * m + i]; if (u >= lo[j] && u <= hi[j]) c++; }
                if (c == ns) {
                    if (nz < n) for (j = 0; j < ns; j++) Z[(size_t) sv[j] * n + nz] = E[(size_t) j * m + i];
                    nz++;
                }
            }
            dr += (double) m;
            if (nz >= n) break;
            if (dr >= SL_SCEN_MAXDRAW) break;
            if (slc_verwerfung_aussichtslos((double) nz, (double) n, dr, SL_SCEN_MAXDRAW)) break;   /* seit 1.7.0 */
            const double a = ceil(1.2 * (double) (n - nz) / fmax((double) nz / dr, SCEN_DRAW_ANTEIL_MIN));
            m = (int64_t) fmin(SCEN_DRAW_M_MAX, fmax(SCEN_DRAW_M_MIN, a));
        }
        free(G); free(E); free(Ub); free(chi);
        if (s != SL_OK) return s;
        *drawn = dr;
        if (nz < n) { *hits = nz; return SL_OK; }
    }
    if (nr > 0) {
        /* bedingte Ziehung der übrigen Anlagen */
        const int64_t a2 = (int64_t) ns * ns, a3 = (int64_t) nr * ns;
        double *Rss = mem.d(a2), *Rrs = mem.d(a3), *Rrr = mem.d((int64_t) nr * nr), *Rss_i = mem.d(a2),
               *RR = mem.d(a3), *RRt = mem.d(a3), *Rrst = mem.d(a3), *Zst = mem.d(n * ns), *M = mem.d(n * nr),
               *Tm = mem.d((int64_t) nr * nr), *Sc = mem.d((int64_t) nr * nr), *L = mem.d((int64_t) nr * nr),
               *G = mem.d(n * nr), *E = mem.d(n * nr);
        if (!Rss || !Rrs || !Rrr || !Rss_i || !RR || !RRt || !Rrst || !Zst || !M || !Tm || !Sc || !L || !G || !E)
            return sl_fail(cx, SL_ENOMEM, "scen_cop_draw: kein Speicher");
        sub_mat(R, k, ns, sv, ns, sv, Rss); sub_mat(R, k, nr, rest, ns, sv, Rrs); sub_mat(R, k, nr, rest, nr, rest, Rrr);
        for (q = 0; q < a2; q++) Rss_i[q] = 0.0;
        for (j = 0; j < ns; j++) Rss_i[(size_t) j * ns + j] = 1.0;
        if ((s = sl_solve_spd(cx, ns, ns, a2, Rss, a2, Rss_i, NULL)) != SL_OK) return s;
        slc_matmul(nr, ns, ns, Rrs, Rss_i, RR);                      /* Rrs %*% Rss_i */
        trans(nr, ns, RR, RRt); trans(nr, ns, Rrs, Rrst);
        for (j = 0; j < ns; j++) memcpy(Zst + (size_t) j * n, Z + (size_t) sv[j] * n, (size_t) n * sizeof(double));
        slc_matmul((int) n, ns, nr, Zst, RRt, M);                      /* M <- Z[, st] %*% t(Rrs %*% Rss_i) */
        slc_matmul(nr, ns, nr, RR, Rrst, Tm);                          /* Rrs %*% Rss_i %*% t(Rrs) */
        for (j = 0; j < nr; j++)                                      /* Sc + diag(1e-12): außerhalb + 0.0 */
            for (int r2 = 0; r2 < nr; r2++)
                Sc[(size_t) j * nr + r2] = (Rrr[(size_t) j * nr + r2] - Tm[(size_t) j * nr + r2]) + (r2 == j ? 1e-12 : 0.0);
        if ((s = sl_chol(cx, nr, (int64_t) nr * nr, Sc, (int64_t) nr * nr, L)) != SL_OK) return s;
        if ((s = sl_rnorm(cx, rs, n * nr, 0.0, 1.0, G)) != SL_OK) return s;
        slc_matmul((int) n, nr, nr, G, L, E);
        if (fin) {
            double *Q = mem.d(n * ns), *dq = mem.d(n), *chi = mem.d(n);
            if (!Q || !dq || !chi) return sl_fail(cx, SL_ENOMEM, "scen_cop_draw: kein Speicher");
            slc_matmul((int) n, ns, ns, Zst, Rss_i, Q);
            for (q = 0; q < n * ns; q++) Q[q] = Q[q] * Zst[q];
            if (slc_r_rowsums(n, ns, Q, 0, 0, dq) != SL_OK) return sl_fail(cx, SL_ENOMEM, "scen_cop_draw: kein Speicher");
            if ((s = sl_rchisq(cx, rs, n, nu + ns, chi)) != SL_OK) return s;
            for (i = 0; i < n; i++) {
                const double sc = sqrt((nu + dq[i]) / (nu + ns) / (chi[i] / (nu + ns)));
                for (j = 0; j < nr; j++) Z[(size_t) rest[j] * n + i] = M[(size_t) j * n + i] + E[(size_t) j * n + i] * sc;
            }
        } else
            for (j = 0; j < nr; j++) for (i = 0; i < n; i++) Z[(size_t) rest[j] * n + i] = M[(size_t) j * n + i] + E[(size_t) j * n + i];
    }
    return SL_OK;
}

int sl_scen_cop_margins(sl_ctx *cx, int64_t T, int k, int64_t n_X, const double *X, int64_t n, int64_t n_Z,
                        const double *Z, int art, double nu, int nthreads, int64_t cap_Y, double *Y, int64_t cap_summ,
                        double *summ, int64_t cap_C, double *C, int *sd0)
{
    Mem mem;
    int64_t i, j, no;
    int st;
    *sd0 = 0;
    if (T < 2 || k < 1 || n < 1 || art < 0 || art > 2) return sl_fail(cx, SL_EARG, "interner Fehler: scen_cop_margins");
    if (pruef_ab(cx, "sl_scen_cop_margins", "X", n_X, T, k, 0) != SL_OK ||
        pruef_ab(cx, "sl_scen_cop_margins", "Z", n_Z, n, k, 0) != SL_OK ||
        pruef_ab(cx, "sl_scen_cop_margins", "Y", cap_Y, n, k, 1) != SL_OK ||
        pruef_ab(cx, "sl_scen_cop_margins", "summ", cap_summ, k, 4, 1) != SL_OK ||
        pruef_ab(cx, "sl_scen_cop_margins", "C", cap_C, k, k, 1) != SL_OK)
        return cx->status;
    double *V = art == 2 ? NULL : mem.d(n * k), *grid = mem.d(T), *s = mem.d(T), *v1 = mem.d(1);
    int64_t *o = (int64_t *) mem.get((size_t) T * sizeof(int64_t));
    if ((art != 2 && !V) || !grid || !s || !o || !v1) return sl_fail(cx, SL_ENOMEM, "scen_cop_margins: kein Speicher");
    /* V <- pt(Z, nu) bzw. pnorm(Z) (Vine-Weg: Z schon gleichverteilt) */
    if (art == 0) { if ((st = sl_pt_mt(cx, n * k, Z, nu, 1, V, nthreads)) != SL_OK) return st; }
    else if (art == 1) { if ((st = sl_pnorm(cx, n * k, Z, 0.0, 1.0, 1, V)) != SL_OK) return st; }
    else V = (double *) Z;
    /* Y[, j] <- approx((1:T - 0.5) / T, sort(X[, j]), V[, j], rule = 2)$y */
    for (i = 0; i < T; i++) grid[i] = ((double) (i + 1) - 0.5) / (double) T;
    const int dec = 0;
    for (j = 0; j < k; j++) {
        const double *x = X + T * j;
        if (slc_r_order(T, 1, x, &dec, 1, o, &no) != SL_OK) return sl_fail(cx, SL_ENOMEM, "scen_cop_margins: kein Speicher");
        for (i = 0; i < T; i++) s[i] = x[o[i] - 1];
        slc_r_approx(T, grid, s, n, V + n * j, 1, s[0], s[T - 1], 0.0, Y + n * j);
        SL_POLL(cx, j);
    }
    /* summary: colMeans(X), colMeans(Y), sd je Spalte (var wie stats::var, "everything"); cor(Y) */
    slc_r_colsums(T, k, X, 0, 1, summ);
    slc_r_colsums(n, k, Y, 0, 1, summ + k);
    for (j = 0; j < k; j++) {
        int z;
        if ((st = sl_r_cov(cx, T, 1, T, X + T * j, 1, 0, NULL, 4, 0, 0, 1, v1, &z)) != SL_OK) return st;
        summ[2 * k + j] = sqrt(v1[0]);
        if ((st = sl_r_cov(cx, n, 1, n, Y + n * j, 1, 0, NULL, 4, 0, 0, 1, v1, &z)) != SL_OK) return st;
        summ[3 * k + j] = sqrt(v1[0]);
    }
    /* Y: genutzt werden n k Plätze; sd0 ein Wert */
    return sl_dep_cormat(cx, n, k, n * k, Y, 1, cap_C, C, 1, sd0);
}
}  // extern "C"
