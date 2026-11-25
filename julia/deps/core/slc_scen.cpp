/* core/slc_scen.cpp – Kennzahlen der Szenarioanalyse und Copula-Szenarien (SimLev core, seit 1.6.7; Schnittstelle
 * slc_scen.h). Rechenweg von SimLev 1.6.6 (R scenario_crisis, scenario_copula, scenario_entropy_pooling), Ausdruck
 * für Ausdruck.
 */
#include "slc_scen.h"
#include "slc_dep.h"
#include "slc_internal.h"
#include "slc_linalg.h"
#include "slc_opt.h"
#include "slc_prep.h"
#include "slc_rbase.h"
#include "slc_rbase2.h"
#include "slc_ret.h"

#include <float.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include "slc_elem.h"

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
static constexpr auto EP_GTOL = 1e-12;
static constexpr auto EP_MAXIT = 5000;
static constexpr auto EP_VMAX_REL = 1e-4;
static constexpr auto EP_EFFN_MIN = 2.0;


#ifndef SL_SCEN_MAXDRAW
#define SL_SCEN_MAXDRAW 5e7      /* Obergrenze der Verwerfung (gezogene Zeilen) */
#endif

namespace {


/* Kursquotienten out[i] = b[i sb] / a[i sa] (sweep(..., "/")) nur über die gemeinsame Renditefunktion (slc_ret.cpp,
 * Bruttoquotient, fehlende Werte nach IEEE); Argumente fest, kein Fehler möglich */
inline void scen_quot(sl_ctx *cx, int64_t m, const double *b, int64_t sb, const double *a, int64_t sa, double *out)
{
    if (m > 0) (void) sl_ret_quot(cx, m, b, sb, a, sa, SL_RET_BRUTTO, NULL, 0, out, NULL);
}

/* min() wie R: fehlend, sobald ein Wert fehlt, sonst das kleinste; leer: Inf */
double rmin(int64_t n, const double *x)
{
    double s = INFINITY;
    for (int64_t i = 0; i < n; i++) {
        if (x[i] != x[i]) return x[i];
        if (x[i] < s) s = x[i];
    }
    return s;
}

/* max() wie R (summary.c rmax): fehlend, sobald ein Wert fehlt, sonst das erste Größte; leer: -Inf */
double rmax(int64_t n, const double *x)
{
    double s = -INFINITY;
    for (int64_t i = 0; i < n; i++) {
        if (x[i] != x[i]) return x[i];
        if (x[i] > s) s = x[i];
    }
    return s;
}

/* Entropy Pooling: duale Aufgabe wie R 1.6.6 (dual(l) in scenario_entropy_pooling); letzter Punkt bitgenau gemerkt */
struct EpDual {
    int64_t T;
    int m;
    const double *A, *b, *p;
    double *e, *w, *q, *lb, *last, *cg;
    double val;
    int have;
};

void ep_eval(EpDual *d, const double *l)
{
    const int64_t T = d->T;
    const int m = d->m;
    int64_t i;
    if (d->have && memcmp(d->last, l, (size_t) m * sizeof(double)) == 0) return;
    /* e <- -drop(crossprod(A, l)); mx <- max(e); w <- p * exp(e - mx); Z <- sum(w) */
    sl_crossprod(m, (int) T, 1, d->A, l, d->e);
    for (i = 0; i < T; i++) d->e[i] = -d->e[i];
    const double mx = rmax(T, d->e);
    for (i = 0; i < T; i++) d->w[i] = d->e[i] - mx;
    sl_r_math1(SL_R_EXP, T, d->w, d->w);
    for (i = 0; i < T; i++) d->w[i] = d->p[i] * d->w[i];
    const double Z = sl_r_sum(T, d->w, 0);
    /* val <- log(Z) + mx + sum(l * b); q <- w / Z */
    for (int r = 0; r < m; r++) d->lb[r] = l[r] * d->b[r];
    const double lz = sl_r_log1(Z);
    d->val = (lz + mx) + sl_r_sum(m, d->lb, 0);
    for (i = 0; i < T; i++) d->q[i] = d->w[i] / Z;
    memcpy(d->last, l, (size_t) m * sizeof(double));
    d->have = 1;
}

double ep_fn(const double *l, void *data)
{
    EpDual *d = (EpDual *) data;
    ep_eval(d, l);
    return d->val;
}

/* gr <- b - drop(A %m% q) */
void ep_gr(const double *l, double *g, void *data)
{
    EpDual *d = (EpDual *) data;
    ep_eval(d, l);
    sl_matmul(d->m, (int) d->T, 1, d->A, d->q, d->cg);
    for (int r = 0; r < d->m; r++) g[r] = d->b[r] - d->cg[r];
}

/* sqrt(sum(w (x - c)^2)) wie R (Quadrat als Produkt, Summe sl_r_sum); tmp T Plätze */
double wsd_c(int64_t T, const double *x, const double *w, double c, double *tmp)
{
    for (int64_t i = 0; i < T; i++) {
        const double dd = x[i] - c;
        tmp[i] = w[i] * (dd * dd);
    }
    return sqrt(sl_r_sum(T, tmp, 0));
}

/* sum(w x) wie R */
double wsum(int64_t T, const double *w, const double *x, double *tmp)
{
    for (int64_t i = 0; i < T; i++) tmp[i] = w[i] * x[i];
    return sl_r_sum(T, tmp, 0);
}

/* Arbeitsspeicher mit Freigabe am Ende des Aufrufs */
struct Mem {
    void *p[32];
    int n = 0;
    void *get(size_t b) { if (n >= 32) return NULL; void *q = malloc(b ? b : 1); if (q) p[n++] = q; return q; }
    double *d(int64_t m) { return (double *) get((size_t) (m > 0 ? m : 1) * sizeof(double)); }
    ~Mem() { for (int i = 0; i < n; i++) free(p[i]); }
};

/* Teilmatrix R[a, b] (k x k spaltenweise; a, b 0-basierte Indizes) */
void sub_mat(const double *R, int k, int na, const int *a, int nb, const int *b, double *out)
{
    for (int j = 0; j < nb; j++) for (int i = 0; i < na; i++) out[(size_t) j * na + i] = R[(size_t) b[j] * k + a[i]];
}

/* t(A) für A r x c */
void trans(int r, int c, const double *A, double *out)
{
    for (int j = 0; j < c; j++) for (int i = 0; i < r; i++) out[(size_t) i * c + j] = A[(size_t) j * r + i];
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

} // namespace

extern "C" {

int sl_scen_cop_fit(sl_ctx *cx, int64_t T, int k, const double *X, int fam, int nthreads, double *R, double *nu,
                    int *korr, int *rand, int *sdk, unsigned char *flat)
{
    Mem mem;
    int64_t i, j, q;
    int st;
    *korr = 0; *rand = 0; *sdk = 0; *nu = INFINITY;
    if (T < 2 || k < 1 || (fam != 0 && fam != 1)) return sl_fail(cx, SL_EARG, "interner Fehler: scen_cop_fit");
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
    if ((st = sl_dep_cormat(cx, T, k, X, 4, R, sdk)) != SL_OK) return st;
    for (q = 0; q < kk; q++) R[q] = sl_sin(M_PI * R[q] / 2);
    /* kleinster Eigenwert < 1e-6: R <- cov2cor(V diag(pmax(ev, 1e-6)) t(V)) */
    if ((st = sl_eigen_sym(cx, k, R, 1, ev, V)) != SL_OK) return st;
    double mn = ev[0];
    for (j = 1; j < k; j++) if (ev[j] < mn) mn = ev[j];
    if (mn < SCEN_EIG_MIN) {
        int w;
        for (q = 0; q < kk; q++) D[q] = 0.0;
        for (j = 0; j < k; j++) D[j + (int64_t) k * j] = SCEN_EIG_MIN > ev[j] ? SCEN_EIG_MIN : ev[j];
        sl_matmul(k, k, k, V, D, W);
        trans(k, k, V, Vt);
        sl_matmul(k, k, k, W, Vt, D);
        sl_r_cov2cor(k, D, R, &w);
        *korr = 1;
    }
    /* Ri <- solve(R), ldR <- log det R (auch bei Gauß, wie bisher); t: nu = optimize(-ll_t, c(2.1, 100), tol = eps^0.25) */
    double ldR;
    for (q = 0; q < kk; q++) Ri[q] = 0.0;
    for (j = 0; j < k; j++) Ri[j + (int64_t) k * j] = 1.0;
    if ((st = sl_solve_spd(cx, k, k, R, Ri, NULL)) != SL_OK) return st;
    if ((st = sl_logdet_spd(cx, k, R, &ldR)) != SL_OK) return st;
    if (fam == 1) return SL_OK;
    int flag = 0;
    if ((st = sl_tcop_nu(cx, T, k, U, Ri, ldR, SCEN_NU_MIN, SCEN_NU_MAX, SCEN_NU_TOL, nthreads, nu, &flag)) != SL_OK) return st;
    if (*nu > SCEN_NU_MAX_G - SCEN_NU_RAND_REL * (SCEN_NU_MAX_G - SCEN_NU_MIN)) *rand |= 1;
    return SL_OK;
}

int sl_scen_cop_draw(sl_ctx *cx, sl_rng *rs, int64_t n, int k, const double *R, double nu, int ns, const int32_t *st1,
                     const double *lo, const double *hi, int nthreads, double *Z, int64_t *hits, double *drawn)
{
    Mem mem;
    const int fin = isfinite(nu);
    int64_t i, q;
    int j, s;
    *hits = n; *drawn = 0.0;
    if (n < 1 || k < 1 || ns < 0 || ns > k) return sl_fail(cx, SL_EARG, "interner Fehler: scen_cop_draw");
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
        if ((s = sl_chol(cx, k, R, L)) != SL_OK) return s;
        sl_matmul((int) n, k, k, E, L, Z);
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
        if ((s = sl_chol(cx, ns, Rss, Ls)) != SL_OK) return s;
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
            sl_matmul((int) m, ns, ns, G, Ls, E);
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
            if (slc_verwerfung_aussichtslos((double) nz, (double) n, dr, SL_SCEN_MAXDRAW)) break;   /* seit 1.6.7 */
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
        if ((s = sl_solve_spd(cx, ns, ns, Rss, Rss_i, NULL)) != SL_OK) return s;
        sl_matmul(nr, ns, ns, Rrs, Rss_i, RR);                      /* Rrs %*% Rss_i */
        trans(nr, ns, RR, RRt); trans(nr, ns, Rrs, Rrst);
        for (j = 0; j < ns; j++) memcpy(Zst + (size_t) j * n, Z + (size_t) sv[j] * n, (size_t) n * sizeof(double));
        sl_matmul((int) n, ns, nr, Zst, RRt, M);                      /* M <- Z[, st] %*% t(Rrs %*% Rss_i) */
        sl_matmul(nr, ns, nr, RR, Rrst, Tm);                          /* Rrs %*% Rss_i %*% t(Rrs) */
        for (j = 0; j < nr; j++)                                      /* Sc + diag(1e-12): außerhalb + 0.0 */
            for (int r2 = 0; r2 < nr; r2++)
                Sc[(size_t) j * nr + r2] = (Rrr[(size_t) j * nr + r2] - Tm[(size_t) j * nr + r2]) + (r2 == j ? 1e-12 : 0.0);
        if ((s = sl_chol(cx, nr, Sc, L)) != SL_OK) return s;
        if ((s = sl_rnorm(cx, rs, n * nr, 0.0, 1.0, G)) != SL_OK) return s;
        sl_matmul((int) n, nr, nr, G, L, E);
        if (fin) {
            double *Q = mem.d(n * ns), *dq = mem.d(n), *chi = mem.d(n);
            if (!Q || !dq || !chi) return sl_fail(cx, SL_ENOMEM, "scen_cop_draw: kein Speicher");
            sl_matmul((int) n, ns, ns, Zst, Rss_i, Q);
            for (q = 0; q < n * ns; q++) Q[q] = Q[q] * Zst[q];
            if (sl_r_rowsums(n, ns, Q, 0, 0, dq) != SL_OK) return sl_fail(cx, SL_ENOMEM, "scen_cop_draw: kein Speicher");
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

int sl_scen_cop_margins(sl_ctx *cx, int64_t T, int k, const double *X, int64_t n, const double *Z, int art, double nu,
                        int nthreads, double *Y, double *summ, double *C, int *sd0)
{
    Mem mem;
    int64_t i, j, no;
    int st;
    *sd0 = 0;
    if (T < 2 || k < 1 || n < 1 || art < 0 || art > 2) return sl_fail(cx, SL_EARG, "interner Fehler: scen_cop_margins");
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
        if (sl_r_order(T, 1, x, &dec, 1, o, &no) != SL_OK) return sl_fail(cx, SL_ENOMEM, "scen_cop_margins: kein Speicher");
        for (i = 0; i < T; i++) s[i] = x[o[i] - 1];
        sl_r_approx(T, grid, s, n, V + n * j, 1, s[0], s[T - 1], 0.0, Y + n * j);
        SL_POLL(cx, j);
    }
    /* summary: colMeans(X), colMeans(Y), sd je Spalte (var wie stats::var, "everything"); cor(Y) */
    sl_r_colsums(T, k, X, 0, 1, summ);
    sl_r_colsums(n, k, Y, 0, 1, summ + k);
    for (j = 0; j < k; j++) {
        int z;
        if ((st = sl_r_cov(cx, T, 1, X + T * j, 1, NULL, 4, 0, 0, v1, &z)) != SL_OK) return st;
        summ[2 * k + j] = sqrt(v1[0]);
        if ((st = sl_r_cov(cx, n, 1, Y + n * j, 1, NULL, 4, 0, 0, v1, &z)) != SL_OK) return st;
        summ[3 * k + j] = sqrt(v1[0]);
    }
    return sl_dep_cormat(cx, n, k, Y, 1, C, sd0);
}

int sl_scen_crisis(sl_ctx *cx, int64_t n, int64_t k, const double *P, const double *day, const double *w, int64_t nc,
                   const double *cs, const double *ce, int rebalance, const unsigned char *handel, unsigned char *ok,
                   int32_t *se, double *res)
{
    double *wn, *buf, *A, *port, *cm, *g, sw;
    int64_t *jz, i, j, c, nz = 0;
    if (n < 1 || k < 1 || nc < 0 || handel != NULL || n > INT32_MAX || k > INT32_MAX)
        return sl_fail(cx, SL_EARG, "interner Fehler: scen_crisis");
    wn = (double *) malloc((size_t) (2 * k + 1) * sizeof(double));
    jz = (int64_t *) malloc((size_t) (k + 1) * sizeof(int64_t));
    buf = (double *) malloc((size_t) (n * k + 4 * n + 4) * sizeof(double));
    if (!wn || !jz || !buf) { free(wn); free(jz); free(buf); return sl_fail(cx, SL_ENOMEM, "scen_crisis: kein Speicher"); }
    A = buf; port = A + n * k; cm = port + n + 1; g = cm + n + 1;
    sw = sl_r_sum(k, w, 0);                              /* w <- weights / sum(weights) */
    for (j = 0; j < k; j++) {
        const double wj = w[j] / sw;
        if (wj != 0) { jz[nz] = j; wn[nz] = wj; nz++; }
    }
    for (c = 0; c < nc; c++) {
        int64_t s = -1, e = -1, m, mz;
        double *r = res + c;
        ok[c] = 0; se[c] = se[c + nc] = 0;
        for (j = 0; j < 4 + k; j++) r[nc * j] = SLR_NA;
        for (i = 0; i < n; i++) if (day[i] >= cs[c]) { s = i; break; }
        for (i = n - 1; i >= 0; i--) if (day[i] <= ce[c]) { e = i; break; }
        if (s < 0 || e < 0 || e <= s) continue;
        {
            int na = 0;
            for (j = 0; j < nz && !na; j++) na = P[s + n * jz[j]] != P[s + n * jz[j]];
            if (na) continue;
        }
        ok[c] = 1; se[c] = (int32_t) (s + 1); se[c + nc] = (int32_t) (e + 1);
        m = e - s + 1;
        /* Portfolio im Fenster: rel = P[s..e, ] / P[s, ]; mit Umschichtung cumprod(c(1, (rel[t] / rel[t-1]) %*% w)) */
        if (rebalance) {
            mz = m - 1;
            for (j = 0; j < nz; j++) {
                const double *Pj = P + n * jz[j];
                scen_quot(cx, m, Pj + s, 1, Pj + s, 0, port);           /* rel = P[s..e] / P[s] (port als Puffer) */
                scen_quot(cx, mz, port + 1, 1, port, 1, A + mz * j);   /* rel[t] / rel[t - 1] */
            }
            sl_matmul((int) mz, (int) nz, 1, A, wn, g + 1);
            g[0] = 1.0;
            sl_r_cumprod(m, g, port);
        } else {
            for (j = 0; j < nz; j++) {
                const double *Pj = P + n * jz[j];
                scen_quot(cx, m, Pj + s, 1, Pj + s, 0, A + m * j);
            }
            sl_matmul((int) m, (int) nz, 1, A, wn, port);
        }
        sl_r_cummax(m, port, cm);
        for (i = 0; i < m; i++) g[i] = (port[i] / cm[i]) - 1;
        const double dd = rmin(m, g), pend = port[m - 1];
        r[0] = 100 * (pend - 1);
        r[nc] = 100 * dd;
        /* Erholung (Kaufen und Halten ab Fensterbeginn): erstes t >= e mit (P[t, ] / P[s, ]) %*% w >= 1 */
        mz = n - e;
        for (j = 0; j < nz; j++) {
            const double *Pj = P + n * jz[j];
            scen_quot(cx, mz, Pj + e, 1, Pj + s, 0, A + mz * j);
        }
        sl_matmul((int) mz, (int) nz, 1, A, wn, g);
        for (i = 0; i < mz; i++) if (g[i] >= 1) { r[2 * nc] = day[e + i] - day[e]; break; }
        if (rebalance) {
            /* port_end * cumprod(c(1, (P[t, ] / P[t - 1, ]) %*% w)) ab e */
            const int64_t q = n - 1 - e;
            if (q > 0) {
                for (j = 0; j < nz; j++) {
                    const double *Pj = P + n * jz[j];
                    scen_quot(cx, q, Pj + e + 1, 1, Pj + e, 1, A + q * j);
                }
                sl_matmul((int) q, (int) nz, 1, A, wn, cm + 1);
            }
            cm[0] = 1.0;
            sl_r_cumprod(q + 1, cm, g);
            for (i = 0; i <= q; i++) if ((pend * g[i]) >= 1) { r[3 * nc] = day[e + i] - day[e]; break; }
        }
        for (j = 0; j < k; j++) {
            double qj;
            scen_quot(cx, 1, P + e + n * j, 0, P + s + n * j, 0, &qj);
            r[nc * (4 + j)] = 100 * (qj - 1);
        }
        if (sl_interrupted(cx)) { free(wn); free(jz); free(buf); return SL_EINTR; }
    }
    free(wn); free(jz); free(buf);
    return SL_OK;
}

int sl_scen_ep_prep(sl_ctx *cx, int64_t T, int K, const double *X, const double *prior, const unsigned char *own,
                    const double *ctr, double *p, double *m0, double *sdc, unsigned char *flat)
{
    int64_t i;
    if (T < 1 || K < 0 || (K > 0 && (!X || !own || !ctr || !m0 || !sdc || !flat)) || !p)
        return sl_fail(cx, SL_EARG, "interner Fehler: scen_ep_prep");
    double *tmp = (double *) malloc((size_t) T * sizeof(double));
    if (!tmp) return sl_fail(cx, SL_ENOMEM, "scen_ep_prep: kein Speicher");
    /* p <- prior %||% rep(1 / T, T); p <- p / sum(p) */
    if (prior) memcpy(p, prior, (size_t) T * sizeof(double));
    else for (i = 0; i < T; i++) p[i] = 1.0 / (double) T;
    const double sp = sl_r_sum(T, p, 0);
    for (i = 0; i < T; i++) p[i] = p[i] / sp;
    for (int j = 0; j < K; j++) {
        const double *x = X + T * j;
        m0[j] = wsum(T, p, x, tmp);                                  /* m0 <- sum(p * S[[v]]) */
        sdc[j] = wsd_c(T, x, p, own[j] ? ctr[j] : m0[j], tmp);      /* sd_of(k) um mu_of(k) */
        flat[j] = 1;
        for (i = 1; i < T; i++) if (!(x[i] == x[0])) { flat[j] = 0; break; }
    }
    free(tmp);
    return SL_OK;
}

int sl_scen_ep_solve(sl_ctx *cx, int64_t T, int K, const double *X, int nf, const double *F, int m, const int32_t *art,
                     const int32_t *j1, const int32_t *j2, const double *c1, const double *c2, const double *val,
                     const double *s1, const double *s2, const int32_t *sg, const double *p, int regel, double *q,
                     double *l, double *viol, double *vmax, double *effn, int *code, int *conv)
{
    Mem mem;
    int64_t i;
    int r, st;
    *code = 0; *conv = 0; *vmax = 0.0;
    if (T < 1 || T > INT32_MAX || m < 0 || m > 46340 || nf < 0 || regel < 0 || regel > 1 || !p || !q || !effn)
        return sl_fail(cx, SL_EARG, "interner Fehler: scen_ep_solve");
    for (r = 0; r < m; r++) {
        const int a = art[r];
        const int need2 = a == 3 || a == 4;
        if (a < 0 || a > 4 || (a == 0 && (j1[r] < 1 || j1[r] > nf)) || (a > 0 && (j1[r] < 1 || j1[r] > K)) ||
            (need2 && (j2[r] < 1 || j2[r] > K)) || sg[r] < -1 || sg[r] > 1)
            return sl_fail(cx, SL_EARG, "interner Fehler: scen_ep_solve (Zeile %d)", r + 1);
    }
    if (m == 0) {                                                    /* if (!length(rows)) q <- p */
        memcpy(q, p, (size_t) T * sizeof(double));
    } else {
        double *A = mem.d((int64_t) m * T), *b = mem.d(m), *lo = mem.d(m), *hi = mem.d(m), *x = mem.d(m);
        EpDual d;
        d.e = mem.d(T); d.w = mem.d(T); d.q = mem.d(T); d.lb = mem.d(m); d.last = mem.d(m); d.cg = mem.d(m);
        if (!A || !b || !lo || !hi || !x || !d.e || !d.w || !d.q || !d.lb || !d.last || !d.cg)
            return sl_fail(cx, SL_ENOMEM, "scen_ep_solve: kein Speicher");
        /* Zeilen f und Zielwerte b der Annahmen (sg = -1: -f, -b), A m x T wie do.call(rbind, f) */
        for (r = 0; r < m; r++) {
            const int a = art[r];
            const double *x1 = a == 0 ? F + T * (j1[r] - 1) : X + T * (j1[r] - 1);
            const double *x2 = (a == 3 || a == 4) ? X + T * (j2[r] - 1) : NULL;
            for (i = 0; i < T; i++) {
                double f;
                switch (a) {
                case 2: { const double dd = x1[i] - c1[r]; f = dd * dd; break; }
                case 3: f = (x1[i] - c1[r]) * (x2[i] - c2[r]); break;
                case 4: f = x1[i] - x2[i]; break;
                default: f = x1[i];
                }
                A[(size_t) i * m + r] = sg[r] == -1 ? -f : f;
            }
            const double v = a == 2 ? val[r] * val[r] : a == 3 ? ((val[r] * s1[r]) * s2[r]) : val[r];
            b[r] = sg[r] == -1 ? -v : v;
            lo[r] = sg[r] != 0 ? 0.0 : -INFINITY;
            hi[r] = INFINITY;
            x[r] = 0.0;
            SL_POLL(cx, r);
        }
        d.T = T; d.m = m; d.A = A; d.b = b; d.p = p; d.have = 0; d.val = 0.0;
        /* .sl_optim(rep(0, m), fn, gr, method = "L-BFGS-B", lower, control = list(maxit = 5000, factr = 1e3,
         * pgtol = 1e-12)): projizierter BFGS, Steuerwerte wie .sl_opt_control */
        sl_opt_ctrl c;
        sl_opt_ctrl_default(&c, SL_OPT_PBFGS);
        c.maxit = EP_MAXIT; c.maxfev = 0; c.reltol = 1e3 * DBL_EPSILON; c.gtol = EP_GTOL; c.xtol = DBL_EPSILON;
        c.fnscale = 1.0; c.parscale = NULL; c.trace = 0;
        double fmin;
        int iter, nfev;
        st = sl_minimize(cx, SL_OPT_PBFGS, m, x, lo, hi, &c, ep_fn, ep_gr, &d, &fmin, conv, &iter, &nfev);
        if (st != SL_OK) return st;
        /* q <- dual(o$par)$q; viol <- drop(A %m% q) - b; viol[ineq] <- pmax(viol[ineq], 0) */
        d.have = 0;
        ep_eval(&d, x);
        memcpy(q, d.q, (size_t) T * sizeof(double));
        if (l) memcpy(l, x, (size_t) m * sizeof(double));
        double *vv = viol ? viol : mem.d(m), *ab = mem.d(m + 1);
        if (!vv || !ab) return sl_fail(cx, SL_ENOMEM, "scen_ep_solve: kein Speicher");
        sl_matmul(m, (int) T, 1, A, q, vv);
        for (r = 0; r < m; r++) {
            vv[r] = vv[r] - b[r];
            if (sg[r] != 0 && 0.0 > vv[r]) vv[r] = 0.0;
        }
        /* max(abs(viol)) > 1e-4 * max(1, abs(b)) */
        for (r = 0; r < m; r++) ab[r] = fabs(vv[r]);
        *vmax = rmax(m, ab);
        if (regel == 0) {
            ab[0] = 1.0;
            for (r = 0; r < m; r++) ab[r + 1] = fabs(b[r]);
            if (*vmax > EP_VMAX_REL * rmax(m + 1, ab)) *code |= 1;
        } else {
            /* seit 1.6.7 je Annahme an ihrer eigenen Größe: |viol| > 1e-4 max(|b|, sd_p(f)) mit der Streuung der Zeile
             * unter der Ausgangsverteilung p (Einheit der Annahme); Bit 0 und ab Bit 2 die Zahl der verfehlten Zeilen */
            double *fr = mem.d(T), *tw = mem.d(T);
            if (!fr || !tw) return sl_fail(cx, SL_ENOMEM, "scen_ep_solve: kein Speicher");
            int nv = 0;
            for (r = 0; r < m; r++) {
                for (i = 0; i < T; i++) fr[i] = A[(size_t) i * m + r];
                const double mf = wsum(T, p, fr, tw), sf = wsd_c(T, fr, p, mf, tw), bb = fabs(b[r]);
                const double sk = (sf == sf && sf > bb) ? sf : bb;
                if (fabs(vv[r]) > EP_VMAX_REL * sk || vv[r] != vv[r]) nv++;
                SL_POLL(cx, r);
            }
            if (nv > 0) *code |= 1 | (nv << 2);
        }
    }
    /* effective_n <- exp(-sum(q[q > 0] * log(q[q > 0]))) (NaN in q: NA wie R) */
    double *t = mem.d(T);
    if (!t) return sl_fail(cx, SL_ENOMEM, "scen_ep_solve: kein Speicher");
    int64_t nq = 0;
    int na = 0;
    for (i = 0; i < T; i++) {
        if (isnan(q[i])) na = 1;
        else if (q[i] > 0) { t[nq] = q[i] * sl_r_log1(q[i]); nq++; }
    }
    if (na) *effn = SLR_NA;
    else { double z = -sl_r_sum(nq, t, 0); sl_r_math1(SL_R_EXP, 1, &z, effn); }
    /* seit 1.6.7 (regel 1): Bit 1, wenn die Lösung mit Annahmen fast alles Gewicht auf ein Szenario legt */
    if (regel == 1 && m > 0 && *effn < EP_EFFN_MIN) *code |= 2;
    return SL_OK;
}

int sl_scen_wstats(sl_ctx *cx, int64_t T, int K, int ka, const double *X, const double *p, const double *q,
                   double *summ, double *R, int *cw)
{
    Mem mem;
    int64_t i;
    int j;
    *cw = 0;
    if (T < 1 || T > INT32_MAX || K < 1 || ka < 1 || ka > K || !X || !p || !q || !summ || !R)
        return sl_fail(cx, SL_EARG, "interner Fehler: scen_wstats");
    double *tmp = mem.d(T), *Xc = mem.d(T * ka), *mu = mem.d(ka), *sq = mem.d(T), *C = mem.d((int64_t) ka * ka),
           *Cs = mem.d((int64_t) ka * ka), *Rs = mem.d((int64_t) ka * ka);
    int *ix = (int *) mem.get((size_t) ka * sizeof(int));
    if (!tmp || !Xc || !mu || !sq || !C || !Cs || !Rs || !ix) return sl_fail(cx, SL_ENOMEM, "scen_wstats: kein Speicher");
    /* summary: mean_prior, mean_post, sd_prior, sd_post (wsd: m <- sum(w * v); sqrt(sum(w * (v - m)^2))) */
    for (j = 0; j < K; j++) {
        const double *x = X + T * j;
        summ[j] = wsum(T, p, x, tmp);
        summ[K + j] = wsum(T, q, x, tmp);
        summ[2 * K + j] = wsd_c(T, x, p, summ[j], tmp);
        summ[3 * K + j] = wsd_c(T, x, q, summ[K + j], tmp);
    }
    /* mu <- colSums(Xa * q); C <- crossprod(sweep(Xa, 2, mu) * sqrt(q)) */
    for (j = 0; j < ka; j++) for (i = 0; i < T; i++) Xc[(size_t) j * T + i] = X[(size_t) j * T + i] * q[i];
    sl_r_colsums(T, ka, Xc, 0, 0, mu);
    for (i = 0; i < T; i++) sq[i] = sqrt(q[i]);
    for (j = 0; j < ka; j++)
        for (i = 0; i < T; i++) Xc[(size_t) j * T + i] = (X[(size_t) j * T + i] - mu[j]) * sq[i];
    sl_crossprod((int) T, ka, ka, Xc, Xc, C);
    /* Varianz 0 bzw. nicht endlich: NA ohne die Rohwarnung von cov2cor; übrige über cov2cor */
    int nok = 0, w = 0;
    for (j = 0; j < ka; j++) { const double dv = C[(size_t) j * ka + j]; if (isfinite(dv) && dv > 0) ix[nok++] = j; }
    if (nok == ka) {
        sl_r_cov2cor(ka, C, R, &w);
        if (w) *cw = 1;
    } else {
        for (i = 0; i < (int64_t) ka * ka; i++) R[i] = SLR_NA;
        if (nok > 0) {
            sub_mat(C, ka, nok, ix, nok, ix, Cs);
            sl_r_cov2cor(nok, Cs, Rs, &w);
            if (w) *cw = 2;
            for (int b2 = 0; b2 < nok; b2++)
                for (int a2 = 0; a2 < nok; a2++) R[(size_t) ix[b2] * ka + ix[a2]] = Rs[(size_t) b2 * nok + a2];
        }
    }
    return SL_OK;
}

} // extern "C"
