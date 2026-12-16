/* core/slc_por_scen.cpp – Kennzahlen der Szenarioanalyse und Copula-Szenarien (SimLev core, seit 1.7.0; Schnittstelle
 * slc_por_scen.h). Rechenweg von SimLev 1.6.6 (R scenario_crisis, scenario_copula, scenario_entropy_pooling), Ausdruck
 * für Ausdruck.
 */
#include "slc_por_scen.h"
#include "slc_gnu_scen.h"
#include "slc_gkx_internal.h"
#include "slc_gla_linalg.h"
#include "slc_gop_opt.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"

#include <float.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"

static constexpr auto EP_GTOL = 1e-12;
static constexpr auto EP_MAXIT = 5000;
static constexpr auto EP_VMAX_REL = 1e-4;
static constexpr auto EP_EFFN_MIN = 2.0;
#ifndef SL_SCEN_MAXDRAW
#endif
namespace {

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
    slc_crossprod(m, (int) T, 1, d->A, l, d->e);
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
    slc_matmul(d->m, (int) d->T, 1, d->A, d->q, d->cg);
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

}  // namespace
extern "C" {

int sl_scen_ep_prep(sl_ctx *cx, int64_t T, int K, int64_t n_X, const double *X, const double *prior,
                    const unsigned char *own, int64_t n_ctr, const double *ctr, double *p, double *m0, double *sdc,
                    unsigned char *flat)
{
    int64_t i;
    if (T < 1 || K < 0 || (K > 0 && (!X || !own || !ctr || !m0 || !sdc || !flat)) || !p)
        return sl_fail(cx, SL_EARG, "interner Fehler: scen_ep_prep");
    {
        int64_t tk;
        if (slc_pruef_prod(cx, "sl_scen_ep_prep", "X", T, K, &tk) != SL_OK ||
            slc_pruef_len(cx, "sl_scen_ep_prep", "X", n_X, tk) != SL_OK ||
            slc_pruef_len(cx, "sl_scen_ep_prep", "ctr", n_ctr, K) != SL_OK)
            return cx->status;
    }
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

int sl_scen_ep_solve(sl_ctx *cx, int64_t T, int K, int64_t n_X, const double *X, int nf, int64_t n_F, const double *F,
                     int m, const int32_t *art, int64_t n_j1, const int32_t *j1, int64_t n_j2, const int32_t *j2,
                     int64_t n_c1, const double *c1, int64_t n_c2, const double *c2, int64_t n_val, const double *val,
                     int64_t n_s1, const double *s1, int64_t n_s2, const double *s2, int64_t n_sg, const int32_t *sg,
                     const double *p, int regel, double *q, double *l, double *viol, double *vmax, double *effn,
                     int *code, int *conv)
{
    Mem mem;
    int64_t i;
    int r, st;
    *code = 0; *conv = 0; *vmax = 0.0;
    if (T < 1 || T > INT32_MAX || m < 0 || m > 46340 || nf < 0 || regel < 0 || regel > 1 || !p || !q || !effn)
        return sl_fail(cx, SL_EARG, "interner Fehler: scen_ep_solve");
    if (K < 0) return slc_pruef_bereich(cx, "sl_scen_ep_solve", "K", (double) K, 0, "[0, 2147483647]");
    {
        static const char *fn = "sl_scen_ep_solve";
        int64_t tk, tf;
        if (slc_pruef_prod(cx, fn, "X", T, K, &tk) != SL_OK || slc_pruef_len(cx, fn, "X", n_X, tk) != SL_OK ||
            slc_pruef_prod(cx, fn, "F", T, nf, &tf) != SL_OK || slc_pruef_len(cx, fn, "F", n_F, tf) != SL_OK ||
            slc_pruef_len(cx, fn, "j1", n_j1, m) != SL_OK || slc_pruef_len(cx, fn, "j2", n_j2, m) != SL_OK ||
            slc_pruef_len(cx, fn, "c1", n_c1, m) != SL_OK || slc_pruef_len(cx, fn, "c2", n_c2, m) != SL_OK ||
            slc_pruef_len(cx, fn, "val", n_val, m) != SL_OK || slc_pruef_len(cx, fn, "s1", n_s1, m) != SL_OK ||
            slc_pruef_len(cx, fn, "s2", n_s2, m) != SL_OK || slc_pruef_len(cx, fn, "sg", n_sg, m) != SL_OK)
            return cx->status;
        if ((m > 0 && (!art || !j1 || !j2 || !c1 || !c2 || !val || !s1 || !s2 || !sg)) || (tk > 0 && !X) ||
            (tf > 0 && !F))
            return sl_fail(cx, SL_EARG, "interner Fehler: sl_scen_ep_solve: Feld fehlt (NULL)");
    }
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
        st = sl_minimize(cx, SL_OPT_PBFGS, m, x, m, lo, m, hi, 0, &c, ep_fn, ep_gr, &d, &fmin, conv, &iter, &nfev);
        if (st != SL_OK) return st;
        /* q <- dual(o$par)$q; viol <- drop(A %m% q) - b; viol[ineq] <- pmax(viol[ineq], 0) */
        d.have = 0;
        ep_eval(&d, x);
        memcpy(q, d.q, (size_t) T * sizeof(double));
        if (l) memcpy(l, x, (size_t) m * sizeof(double));
        double *vv = viol ? viol : mem.d(m), *ab = mem.d(m + 1);
        if (!vv || !ab) return sl_fail(cx, SL_ENOMEM, "scen_ep_solve: kein Speicher");
        slc_matmul(m, (int) T, 1, A, q, vv);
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
            /* seit 1.7.0 je Annahme an ihrer eigenen Größe: |viol| > 1e-4 max(|b|, sd_p(f)) mit der Streuung der Zeile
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
    /* seit 1.7.0 (regel 1): Bit 1, wenn die Lösung mit Annahmen fast alles Gewicht auf ein Szenario legt */
    if (regel == 1 && m > 0 && *effn < EP_EFFN_MIN) *code |= 2;
    return SL_OK;
}

int sl_scen_wstats(sl_ctx *cx, int64_t T, int K, int ka, int64_t n_X, const double *X, const double *p, int64_t n_q,
                   const double *q, int64_t cap_summ, double *summ, int64_t cap_R, double *R, int *cw)
{
    Mem mem;
    int64_t i;
    int j;
    *cw = 0;
    if (T < 1 || T > INT32_MAX || K < 1 || ka < 1 || ka > K || !X || !p || !q || !summ || !R)
        return sl_fail(cx, SL_EARG, "interner Fehler: scen_wstats");
    {
        static const char *fn = "sl_scen_wstats";
        int64_t tk, k4, kk;
        if (slc_pruef_prod(cx, fn, "X", T, K, &tk) != SL_OK || slc_pruef_len(cx, fn, "X", n_X, tk) != SL_OK ||
            slc_pruef_len(cx, fn, "q", n_q, T) != SL_OK || slc_pruef_prod(cx, fn, "summ", K, 4, &k4) != SL_OK ||
            slc_pruef_cap(cx, fn, "summ", cap_summ, k4) != SL_OK || slc_pruef_prod(cx, fn, "R", ka, ka, &kk) != SL_OK ||
            slc_pruef_cap(cx, fn, "R", cap_R, kk) != SL_OK)
            return cx->status;
    }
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
    slc_r_colsums(T, ka, Xc, 0, 0, mu);
    for (i = 0; i < T; i++) sq[i] = sqrt(q[i]);
    for (j = 0; j < ka; j++)
        for (i = 0; i < T; i++) Xc[(size_t) j * T + i] = (X[(size_t) j * T + i] - mu[j]) * sq[i];
    slc_crossprod((int) T, ka, ka, Xc, Xc, C);
    /* Varianz 0 bzw. nicht endlich: NA ohne die Rohwarnung von cov2cor; übrige über cov2cor */
    int nok = 0, w = 0;
    for (j = 0; j < ka; j++) { const double dv = C[(size_t) j * ka + j]; if (isfinite(dv) && dv > 0) ix[nok++] = j; }
    if (nok == ka) {
        slc_r_cov2cor(ka, C, R, &w);
        if (w) *cw = 1;
    } else {
        for (i = 0; i < (int64_t) ka * ka; i++) R[i] = SLR_NA;
        if (nok > 0) {
            sub_mat(C, ka, nok, ix, nok, ix, Cs);
            slc_r_cov2cor(nok, Cs, Rs, &w);
            if (w) *cw = 2;
            for (int b2 = 0; b2 < nok; b2++)
                for (int a2 = 0; a2 < nok; a2++) R[(size_t) ix[b2] * ka + ix[a2]] = Rs[(size_t) b2 * nok + a2];
        }
    }
    return SL_OK;
}
}  // extern "C"
