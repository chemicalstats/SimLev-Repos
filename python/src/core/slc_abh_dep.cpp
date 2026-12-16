/* core/slc_abh_dep.cpp – Kennzahlen der Abhängigkeitsanalyse (SimLev core, seit 1.7.0; Schnittstelle slc_abh_dep.h)
 * Rechenwege von SimLev 1.6.6 (R tail_dependence/.tail_dep_core, .dep_regimes, .dep_reg_cor, dependence_analysis,
 * dependence_validate), Ausdruck für Ausdruck.
 */
#include "slc_abh_dep.h"
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_gka_kal.h"
#include "slc_gla_linalg.h"
#include "slc_models.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gel_elem.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto DEP_REGIME_N_MIN = 10;
static constexpr auto DEP_COND_N_MIN = 10;
static constexpr auto DEP_COND_N_MIN2 = 20;
static constexpr auto DEP_FENSTER_MIN = 10;
static constexpr auto DEP_PAAR_N_MIN = 20;
static constexpr auto DEP_DCC_EIG_MIN = 1e-8;
static constexpr auto DEP_BOOT_GUELTIG_ANTEIL = 0.5;
static constexpr int64_t DEP_POLL_VERGLEICHE = (int64_t) 1 << 22;   /* Abbruchpruefung je ~4 Mio. Vergleiche (einige ms) */


namespace {


/* Arbeitsspeicher, der am Ende freigegeben wird */
struct Mem {
    void *p[16];
    int n = 0;
    void *get(size_t b) { void *q = malloc(b ? b : 1); if (q) p[n++] = q; return q; }
    ~Mem() { for (int i = 0; i < n; i++) free(p[i]); }
};

/* Längen: Feld, das NULL sein darf (dann 0 Werte), sonst genau soll Werte */
inline int pruef_opt(sl_ctx *cx, const char *fn, const char *feld, const void *p, int64_t ist, int64_t soll)
{
    return slc_pruef_len(cx, fn, feld, ist, p ? soll : 0);
}

/* Längen: a b (ohne Überlauf) Werte, genau (cap = 0) bzw. mindestens (cap = 1) */
inline int pruef_ab(sl_ctx *cx, const char *fn, const char *feld, int64_t ist, int64_t a, int64_t b, int cap)
{
    int64_t s;
    if (slc_pruef_prod(cx, fn, feld, a, b, &s) != SL_OK) return cx->status;
    return cap ? slc_pruef_cap(cx, fn, feld, ist, s) : slc_pruef_len(cx, fn, feld, ist, s);
}

/* Längen: a b c (ohne Überlauf) Werte, genau (cap = 0) bzw. mindestens (cap = 1) */
inline int pruef_abc(sl_ctx *cx, const char *fn, const char *feld, int64_t ist, int64_t a, int64_t b, int64_t c,
                     int cap)
{
    int64_t s;
    if (slc_pruef_prod(cx, fn, feld, a, b, &s) != SL_OK) return cx->status;
    return pruef_ab(cx, fn, feld, ist, s, c, cap);
}

/* Zahl der Paare d (d - 1) / 2 ohne Überlauf (d >= 1) */
inline int pruef_paare(sl_ctx *cx, const char *fn, const char *feld, int64_t d, int64_t *np)
{
    int64_t s;
    *np = 0;
    if (slc_pruef_prod(cx, fn, feld, d, d - 1, &s) != SL_OK) return cx->status;
    *np = s / 2;
    return SL_OK;
}

/* Pearson-Korrelation zweier Reihen wie .sl_cor(x, y) (use "everything"); *sd0 Streuung 0 */
inline int cor2(sl_ctx *cx, int64_t n, const double *x, const double *y, int method, double *r, int *sd0)
{
    return sl_r_cor(cx, n, 1, n, x, 0, 1, n, y, 0, 4, method, 1, 1, r, sd0);
}

/* .kendall(x, y): endlich -> tau-b (NA bei n < 2 und ohne Streuung), sonst cor(x, y, method = "kendall") */
int kendall_(sl_ctx *cx, int64_t n, const double *x, const double *y, int64_t *ib, double *db, double *r, int *sd0)
{
    int64_t i;
    *sd0 = 0;
    for (i = 0; i < n; i++)
        if (!isfinite(x[i]) || !isfinite(y[i])) return cor2(cx, n, x, y, 1, r, sd0);
    if (n < 2) { *r = SLR_NA; return SL_OK; }
    const double t = slc_kendall_tau_b(n, x, y, ib, db);
    *r = t != t ? SLR_NA : t;
    return SL_OK;
}

/* Tail-Kennzahlen für ein p auf x, y mit Rängen u, v (n Werte, endlich) (.tail_dep_core). Teiler: regel 0 nf p (bis
 * 1.6.6); mit SL_DEP_TEILER_K die Zahl k der Ränge im Rand, k = floor(p (nf + 1) + 1e-7) (dieselbe Toleranz wie die
 * Zählung; höchstens nf), bei k = 0 lower und upper NA. w: 2 n Plätze; out 6 */
int tail1(sl_ctx *cx, int64_t n, const double *x, const double *y, const double *u, const double *v, double nf, double p,
          int regel, double *w, double *out)
{
    double pp[2] = {p, 1 - p}, qx[2], qy[2], r;
    double *xs = w, *ys = w + n;
    int64_t i, nl = 0, nh = 0;
    int sd0, st;
    const double cq = p * (nf + 1) + 1e-7;
    for (i = 0; i < n; i++) {
        if (u[i] <= cq && v[i] <= cq) nl++;
        if ((nf + 1) - u[i] <= cq && (nf + 1) - v[i] <= cq) nh++;
    }
    if ((st = sl_r_quantile(n, x, 2, pp, 7, qx)) != SL_OK || (st = sl_r_quantile(n, y, 2, pp, 7, qy)) != SL_OK)
        return sl_fail(cx, SL_ENOMEM, "dep_tail: kein Speicher");
    if (regel & SL_DEP_TEILER_K) {
        double k = floor(cq);
        if (k > nf) k = nf;
        out[0] = k >= 1 ? (double) nl / k : SLR_NA;
        out[1] = k >= 1 ? (double) nh / k : SLR_NA;
    } else {
        out[0] = (double) nl / (nf * p);
        out[1] = (double) nh / (nf * p);
    }
    for (int s = 0; s < 2; s++) {
        int64_t m = 0;
        for (i = 0; i < n; i++)
            if (s == 0 ? (x[i] <= qx[0] && y[i] <= qy[0]) : (x[i] >= qx[1] && y[i] >= qy[1])) {
                xs[m] = x[i]; ys[m] = y[i]; m++;
            }
        r = SLR_NA;
        if (m >= 8 && sl_r_var(m, xs) > 0 && sl_r_var(m, ys) > 0) {
            st = cor2(cx, m, xs, ys, 0, &r, &sd0);
            if (st != SL_OK) return st;
        }
        out[2 + s] = r;
    }
    out[4] = (double) nl;
    out[5] = (double) nh;
    return SL_OK;
}

/* endliche Paare und ihre Ränge: xf, yf, uf, vf je n Plätze; *m Zahl der Paare */
int finite_ranks(sl_ctx *cx, int64_t n, const double *x, const double *y, double *xf, double *yf, double *uf, double *vf,
                 int64_t *m)
{
    int64_t i, k = 0;
    for (i = 0; i < n; i++)
        if (isfinite(x[i]) && isfinite(y[i])) { xf[k] = x[i]; yf[k] = y[i]; k++; }
    *m = k;
    if (k < 2) return SL_OK;
    if (sl_r_rank(k, xf, 0, uf) != 0 || sl_r_rank(k, yf, 0, vf) != 0) return sl_fail(cx, SL_ENOMEM, "dep_tail: kein Speicher");
    return SL_OK;
}

/* Korrelationen je Regime; Y: n d, rk: n, C: d d Plätze */
int regime_cor(sl_ctx *cx, int64_t n, int64_t d, const double *X, const int32_t *reg, int nlev, int64_t npair,
               const int32_t *pi, const int32_t *pj, int rank, double *Y, double *rk, double *C, double *out)
{
    int64_t i, j, p;
    int sd0, st;
    for (int l = 0; l < nlev; l++) {
        int64_t m = 0;
        for (i = 0; i < n; i++) if (reg[i] == l + 1) m++;
        if (m < DEP_REGIME_N_MIN) {
            for (p = 0; p < npair; p++) out[p + npair * l] = SLR_NA;
            continue;
        }
        for (j = 0; j < d; j++) {
            int64_t k = 0;
            for (i = 0; i < n; i++) if (reg[i] == l + 1) Y[k++ + m * j] = X[i + n * j];
            if (rank) {
                if (sl_r_rank(m, Y + m * j, 0, rk) != 0) return sl_fail(cx, SL_ENOMEM, "dep_regime_cor: kein Speicher");
                memcpy(Y + m * j, rk, (size_t) m * sizeof(double));
            }
        }
        st = sl_r_cor(cx, m, d, m * d, Y, 1, 0, 0, NULL, 0, 4, 0, 1, d * d, C, &sd0);
        if (st != SL_OK) return st;
        for (p = 0; p < npair; p++) out[p + npair * l] = C[(pi[p] - 1) + d * (pj[p] - 1)];
    }
    return SL_OK;
}

/* quantile(v[!is.na(v)], p) Typ 7 (leer: NA); w: n Plätze */
int qna(int64_t n, const double *v, int64_t np, const double *p, double *w, double *out)
{
    int64_t i, m = 0;
    for (i = 0; i < n; i++) if (v[i] == v[i]) w[m++] = v[i];
    if (m == 0) { for (i = 0; i < np; i++) out[i] = SLR_NA; return SL_OK; }
    return sl_r_quantile(m, w, np, p, 7, out);
}

/* p-Wert der Differenzen über die m endlichen d: regel 0 min(1, 2 min(mean(d <= 0), mean(d >= 0))) (bis 1.6.6); mit
 * SL_DEP_P_ZUSCHLAG min(1, 2 (min(#(d <= 0), #(d >= 0)) + 1) / (m + 1)) (nie 0); wi: n Plätze */
double pwert(int64_t n, const double *dd, int regel, int64_t *wi, int64_t *nf)
{
    int64_t i, m = 0;
    for (i = 0; i < n; i++) if (isfinite(dd[i])) m++;
    *nf = m;
    if (m == 0) return SLR_NAN;
    int64_t k = 0;
    if (regel & SL_DEP_P_ZUSCHLAG) {
        int64_t cl = 0, ch = 0;
        for (i = 0; i < n; i++) if (isfinite(dd[i])) { cl += dd[i] <= 0; ch += dd[i] >= 0; }
        const double t = 2 * ((double) (ch < cl ? ch : cl) + 1) / ((double) m + 1);
        return t < 1 ? t : 1.0;
    }
    for (i = 0; i < n; i++) if (isfinite(dd[i])) wi[k++] = dd[i] <= 0;
    const double a = sl_r_mean_int(m, wi);
    k = 0;
    for (i = 0; i < n; i++) if (isfinite(dd[i])) wi[k++] = dd[i] >= 0;
    const double b = sl_r_mean_int(m, wi);
    const double t = 2 * (b < a ? b : a);
    return t < 1 ? t : 1.0;
}

} // namespace

extern "C" {

int sl_dep_tail(sl_ctx *cx, int64_t n, const double *x, int64_t n_y, const double *y, int64_t n_u, const double *u,
                int64_t n_v, const double *v, double nf, int64_t np, const double *p, int regel, int64_t cap_out,
                double *out, int64_t *m, int *code)
{
    Mem mem;
    double *w, *xf, *yf, *uf, *vf, r6[6];
    int64_t k, mm = n;
    int st;
    *code = 0;
    if (n < 0 || np < 0 || (regel & ~SL_DEP_TEILER_K) != 0) return sl_fail(cx, SL_EARG, "interner Fehler: dep_tail");
    /* u und v nur gemeinsam (mit u gegeben wird v gelesen) */
    if (slc_pruef_len(cx, "sl_dep_tail", "y", n_y, n) != SL_OK ||
        pruef_opt(cx, "sl_dep_tail", "u", u, n_u, n) != SL_OK ||
        pruef_opt(cx, "sl_dep_tail", "v", v, n_v, n) != SL_OK ||
        (u != NULL && v == NULL && slc_pruef_len(cx, "sl_dep_tail", "v", n_v, n) != SL_OK) ||
        pruef_ab(cx, "sl_dep_tail", "out", cap_out, np, 6, 1) != SL_OK)
        return cx->status;
    w = (double *) mem.get((size_t) (6 * n + 6) * sizeof(double));
    if (!w) return sl_fail(cx, SL_ENOMEM, "dep_tail: kein Speicher");
    xf = w + 2 * n; yf = w + 3 * n; uf = w + 4 * n; vf = w + 5 * n;
    if (!u) {
        st = finite_ranks(cx, n, x, y, xf, yf, uf, vf, &mm);
        if (st != SL_OK) return st;
        if (m) *m = mm;
        if (mm < 2) { *code = 1; return SL_OK; }
        x = xf; y = yf; u = uf; v = vf; nf = (double) mm;
    } else if (m) *m = n;
    for (k = 0; k < np; k++) {
        st = tail1(cx, mm, x, y, u, v, nf, p[k], regel, w, r6);
        if (st != SL_OK) return st;
        for (int c = 0; c < 6; c++) out[k + np * c] = r6[c];
    }
    return SL_OK;
}

int sl_dep_regime_breaks(sl_ctx *cx, int64_t n, const double *cv, int k, int64_t cap_br, double *br, int *nbr)
{
    Mem mem;
    int64_t i, j, m = 0, nu = 0, ni;
    double *v, *u, *pr, *qs, *b, *val;
    *nbr = 0;
    if (n < 0 || k < 1) return sl_fail(cx, SL_EARG, "interner Fehler: dep_regime_breaks");
    if (slc_pruef_cap(cx, "sl_dep_regime_breaks", "br", cap_br, (int64_t) k - 1) != SL_OK) return cx->status;
    v = (double *) mem.get((size_t) (2 * n + 1) * sizeof(double));
    pr = (double *) mem.get((size_t) (4 * k + 4) * sizeof(double));
    if (!v || !pr) return sl_fail(cx, SL_ENOMEM, "dep_regime_breaks: kein Speicher");
    u = v + n; qs = pr + k + 1; b = qs + k + 1; val = b + k + 1;
    /* quantile(cv, seq(0, 1, length.out = k + 1), na.rm = TRUE) */
    for (i = 0; i < n; i++) if (cv[i] == cv[i]) v[m++] = cv[i];
    sl_r_seq_out(0.0, 1.0, (int64_t) k + 1, pr);
    if (m == 0) return SL_OK;                            /* u leer: keine Grenzen */
    if (sl_r_quantile(m, v, (int64_t) k + 1, pr, 7, qs) != 0) return sl_fail(cx, SL_ENOMEM, "dep_regime_breaks: kein Speicher");
    /* u = sort(unique(cv[is.finite(cv)])): erstes Vorkommen bleibt (-0 == 0), dann aufsteigend. Beide Schleifen sind
     * quadratisch: Abbruchpruefung nach der Zahl der Vergleiche (arbeit), nicht nach i */
    int64_t arbeit = 0;
    for (i = 0; i < n; i++) {
        if (!isfinite(cv[i])) continue;
        for (j = 0; j < nu; j++) if (u[j] == cv[i]) break;
        if (j == nu) u[nu++] = cv[i];
        if ((arbeit += j + 1) >= DEP_POLL_VERGLEICHE) { arbeit = 0; if (sl_interrupted(cx)) return SL_EINTR; }
    }
    for (i = 1; i < nu; i++) {                           /* Einfügen, stabil (keine gleichen Werte mehr) */
        const double t = u[i];
        for (j = i; j > 0 && u[j - 1] > t; j--) u[j] = u[j - 1];
        u[j] = t;
        if ((arbeit += i - j + 1) >= DEP_POLL_VERGLEICHE) { arbeit = 0; if (sl_interrupted(cx)) return SL_EINTR; }
    }
    ni = k - 1;
    if (nu < 2 || ni < 1) return SL_OK;
    for (i = 0; i < ni; i++) {
        const double q = qs[i + 1];
        b[i] = SLR_NA;
        for (j = 1; j < nu; j++) if (u[j] >= q) { b[i] = u[j]; break; }
        val[i] = q != q ? SLR_NA : (q > u[0] ? q : b[i]);
    }
    /* [!duplicated(b)] mit NA als eigenem Schlüssel */
    for (i = 0; i < ni; i++) {
        int dup = 0;
        for (j = 0; j < i && !dup; j++) dup = (b[i] != b[i]) ? (b[j] != b[j]) : (b[j] == b[i]);
        if (!dup) br[(*nbr)++] = val[i];
    }
    return SL_OK;
}

int sl_dep_regime_cor(sl_ctx *cx, int64_t n, int64_t d, int64_t n_X, const double *X, int64_t n_reg, const int32_t *reg,
                      int nlev, int64_t npair, const int32_t *pi, int64_t n_pj, const int32_t *pj, int rank,
                      int64_t cap_out, double *out)
{
    Mem mem;
    double *Y, *rk, *C;
    if (n < 0 || d < 1 || nlev < 0 || npair < 0) return sl_fail(cx, SL_EARG, "interner Fehler: dep_regime_cor");
    if (pruef_ab(cx, "sl_dep_regime_cor", "X", n_X, n, d, 0) != SL_OK ||
        slc_pruef_len(cx, "sl_dep_regime_cor", "reg", n_reg, n) != SL_OK ||
        slc_pruef_len(cx, "sl_dep_regime_cor", "pj", n_pj, npair) != SL_OK ||
        pruef_ab(cx, "sl_dep_regime_cor", "out", cap_out, npair, nlev, 1) != SL_OK)
        return cx->status;
    for (int64_t p = 0; p < npair; p++)
        if (pi[p] < 1 || pi[p] > d || pj[p] < 1 || pj[p] > d) return sl_fail(cx, SL_EARG, "interner Fehler: dep_regime_cor Paar");
    Y = (double *) mem.get((size_t) (n * d + n + d * d) * sizeof(double));
    if (!Y) return sl_fail(cx, SL_ENOMEM, "dep_regime_cor: kein Speicher");
    rk = Y + n * d; C = rk + n;
    return regime_cor(cx, n, d, X, reg, nlev, npair, pi, pj, rank, Y, rk, C, out);
}

int sl_dep_cond_stats(sl_ctx *cx, int64_t n, int64_t d, int64_t n_X, const double *X, int64_t n_cv, const double *cv,
                      int64_t n_reg, const int32_t *reg, int nlev, int64_t npair, const int32_t *pi, int64_t n_pj,
                      const int32_t *pj, double ppy, double tail_q, int regel, int64_t cap_out, double *out,
                      int64_t cap_mean_state, double *mean_state, int64_t cap_warn, int *warn)
{
    Mem mem;
    double *x, *y, *w, *ux, *vy, *db, r6[6], val;
    int64_t *ib, i, p, nna = 0, R = npair * nlev;
    int sd0, st;
    if (n < 0 || d < 1 || nlev < 0 || npair < 0 || (regel & ~SL_DEP_TEILER_K) != 0)
        return sl_fail(cx, SL_EARG, "interner Fehler: dep_cond_stats");
    if (pruef_ab(cx, "sl_dep_cond_stats", "X", n_X, n, d, 0) != SL_OK ||
        slc_pruef_len(cx, "sl_dep_cond_stats", "cv", n_cv, n) != SL_OK ||
        slc_pruef_len(cx, "sl_dep_cond_stats", "reg", n_reg, n) != SL_OK ||
        slc_pruef_len(cx, "sl_dep_cond_stats", "pj", n_pj, npair) != SL_OK ||
        pruef_abc(cx, "sl_dep_cond_stats", "out", cap_out, npair, nlev, 10, 1) != SL_OK ||
        slc_pruef_cap(cx, "sl_dep_cond_stats", "mean_state", cap_mean_state, nlev) != SL_OK ||
        pruef_ab(cx, "sl_dep_cond_stats", "warn", cap_warn, npair, nlev, 1) != SL_OK)
        return cx->status;
    x = (double *) mem.get((size_t) (12 * n + 12) * sizeof(double));
    ib = (int64_t *) mem.get((size_t) (2 * n + 2) * sizeof(int64_t));
    if (!x || !ib) return sl_fail(cx, SL_ENOMEM, "dep_cond_stats: kein Speicher");
    y = x + n; ux = y + n; vy = ux + n; db = vy + n; w = db + 2 * n;   /* w: 6 n (endliche Paare 2 n, Tail 2 n + 2 n) */
    /* mean_state: Werte des Regimes in Zeilenfolge, dahinter je Zeile ohne Regime ein NA (cv[keep][rk == l]) */
    for (i = 0; i < n; i++) if (reg[i] == 0) nna++;
    for (int l = 0; l < nlev; l++) {
        int64_t m = 0;
        for (i = 0; i < n; i++) if (reg[i] == l + 1) x[m++] = cv[i];
        for (i = 0; i < nna; i++) x[m++] = SLR_NA;
        mean_state[l] = sl_r_mean(m, x);
    }
    const double sp = sqrt(ppy);
    for (p = 0; p < npair; p++) {
        if (pi[p] < 1 || pi[p] > d || pj[p] < 1 || pj[p] > d) return sl_fail(cx, SL_EARG, "interner Fehler: dep_cond_stats Paar");
        const double *Xi = X + n * (pi[p] - 1), *Xj = X + n * (pj[p] - 1);
        for (int l = 0; l < nlev; l++) {
            const int64_t r = p * nlev + l;
            int64_t m = 0;
            for (i = 0; i < n; i++) if (reg[i] == l + 1) { x[m] = Xi[i]; y[m] = Xj[i]; m++; }
            double *o = out + r;
            for (int c = 0; c < 10; c++) o[R * c] = SLR_NA;
            o[0] = (double) m;
            warn[r] = 0;
            {
                const double vx = sl_r_var(m, x), vyy = sl_r_var(m, y);
                o[R * 1] = (vx != vx ? vx : sqrt(vx)) * sp;
                o[R * 2] = (vyy != vyy ? vyy : sqrt(vyy)) * sp;
            }
            if (m >= DEP_COND_N_MIN) {
                if ((st = cor2(cx, m, x, y, 0, &val, &sd0)) != SL_OK) return st;
                o[R * 3] = val;
                if (sd0) warn[r] |= 1;
                if ((st = cor2(cx, m, x, y, 2, &val, &sd0)) != SL_OK) return st;
                o[R * 4] = val;
                if (sd0) warn[r] |= 2;
            }
            if (m >= DEP_COND_N_MIN2) {
                int64_t mf;
                double *xf = w, *yf = w + n;
                if ((st = finite_ranks(cx, m, x, y, xf, yf, ux, vy, &mf)) != SL_OK) return st;
                if (mf < 2) return sl_fail(cx, SL_EARG, "interner Fehler: dep_cond_stats Tail");
                if ((st = tail1(cx, mf, xf, yf, ux, vy, (double) mf, tail_q, regel, w + 2 * n, r6)) != SL_OK) return st;
                o[R * 6] = r6[0]; o[R * 7] = r6[1]; o[R * 8] = r6[2];
            }
            if (m >= 2) {
                if ((st = kendall_(cx, m, x, y, ib, db, &val, &sd0)) != SL_OK) return st;
                o[R * 9] = val;
                if (m >= DEP_COND_N_MIN) o[R * 5] = val;
            }
        }
        if (sl_interrupted(cx)) return SL_EINTR;
    }
    return SL_OK;
}

int sl_dep_boot(sl_ctx *cx, sl_rng *rs, int64_t n, int64_t d, int64_t n_X, const double *X, int64_t n_reg,
                const int32_t *reg, int nlev, int64_t npair, const int32_t *pi, int64_t n_pj, const int32_t *pj,
                int64_t B, double block, int64_t n_cs, const double *cs, int regel, int64_t cap_ci, double *ci,
                int64_t cap_dif, double *dif, int64_t cap_nfin, int64_t *nfin)
{
    Mem mem;
    double *bp, *bs, *Xb, *Y, *rk, *C, *v, *w, *dd, q2[2];
    int32_t *idx, *rb;
    int64_t *wi, i, j, b, p;
    int st;
    const int64_t K = npair * nlev;
    if (n < 1 || d < 1 || nlev < 2 || npair < 1 || B < 1 || !cs ||
        (regel & ~(SL_DEP_P_ZUSCHLAG | SL_DEP_MINDESTZAHL)) != 0)
        return sl_fail(cx, SL_EARG, "interner Fehler: dep_boot");
    /* gezogene Zeilen stehen im 32-Bit-Feld idx (sl_boot_idx_stationary) */
    if (slc_pruef_bereich(cx, "sl_dep_boot", "n", (double) n, n <= INT32_MAX, "[1, 2147483647]") != SL_OK)
        return cx->status;
    if (pruef_ab(cx, "sl_dep_boot", "X", n_X, n, d, 0) != SL_OK ||
        slc_pruef_len(cx, "sl_dep_boot", "reg", n_reg, n) != SL_OK ||
        slc_pruef_len(cx, "sl_dep_boot", "pj", n_pj, npair) != SL_OK ||
        pruef_abc(cx, "sl_dep_boot", "cs", n_cs, npair, nlev, 10, 0) != SL_OK ||
        pruef_abc(cx, "sl_dep_boot", "ci", cap_ci, npair, nlev, 2, 1) != SL_OK ||
        pruef_ab(cx, "sl_dep_boot", "dif", cap_dif, npair, 8, 1) != SL_OK ||
        pruef_ab(cx, "sl_dep_boot", "nfin", cap_nfin, npair, 2, 1) != SL_OK)
        return cx->status;
    for (p = 0; p < npair; p++)
        if (pi[p] < 1 || pi[p] > d || pj[p] < 1 || pj[p] > d) return sl_fail(cx, SL_EARG, "interner Fehler: dep_boot Paar");
    bp = (double *) mem.get((size_t) (2 * K * B) * sizeof(double));
    Xb = (double *) mem.get((size_t) (2 * n * d + n + d * d + 3 * B + 2) * sizeof(double));
    idx = (int32_t *) mem.get((size_t) (2 * n) * sizeof(int32_t));
    wi = (int64_t *) mem.get((size_t) (B + 1) * sizeof(int64_t));
    if (!bp || !Xb || !idx || !wi) return sl_fail(cx, SL_ENOMEM, "dep_boot: kein Speicher");
    bs = bp + K * B; Y = Xb + n * d; rk = Y + n * d; C = rk + n; v = C + d * d; w = v + B; dd = w + B;
    rb = idx + n;
    for (b = 0; b < B; b++) {
        if (sl_interrupted(cx)) return SL_EINTR;
        st = sl_boot_idx_stationary(cx, rs, n, n, block, idx);
        if (st != SL_OK) return st;
        for (i = 0; i < n; i++) {
            const int64_t q = idx[i] - 1;
            rb[i] = reg[q];
            for (j = 0; j < d; j++) Xb[i + n * j] = X[q + n * j];
        }
        if ((st = regime_cor(cx, n, d, Xb, rb, nlev, npair, pi, pj, 0, Y, rk, C, bp + K * b)) != SL_OK) return st;
        if ((st = regime_cor(cx, n, d, Xb, rb, nlev, npair, pi, pj, 1, Y, rk, C, bs + K * b)) != SL_OK) return st;
    }
    /* Intervalle je Paar und Regime (Pearson) */
    q2[0] = 0.05; q2[1] = 0.95;
    for (p = 0; p < npair; p++)
        for (int l = 0; l < nlev; l++) {
            double o2[2];
            for (b = 0; b < B; b++) v[b] = bp[p + npair * l + K * b];
            if ((st = qna(B, v, 2, q2, w, o2)) != SL_OK) return sl_fail(cx, SL_ENOMEM, "dep_boot: kein Speicher");
            ci[p + npair * l] = o2[0];
            ci[p + npair * l + K] = o2[1];
        }
    /* Differenz letztes minus erstes Regime */
    q2[0] = 0.025; q2[1] = 0.975;
    for (int s = 0; s < 2; s++) {
        const double *A = s == 0 ? bp : bs;
        for (p = 0; p < npair; p++) {
            double o2[2];
            for (b = 0; b < B; b++) dd[b] = A[p + npair * (nlev - 1) + K * b] - A[p + K * b];
            if ((st = qna(B, dd, 2, q2, w, o2)) != SL_OK) return sl_fail(cx, SL_ENOMEM, "dep_boot: kein Speicher");
            dif[p + npair * (3 * s)] = o2[0];
            dif[p + npair * (3 * s + 1)] = o2[1];
            dif[p + npair * (3 * s + 2)] = pwert(B, dd, regel, wi, nfin + p + npair * s);
        }
    }
    /* Schätzwerte der Differenz aus den Kennzahlen je Paar und Regime (Spalten pearson, spearman) */
    for (p = 0; p < npair; p++) {
        const int64_t r1 = p * nlev, r2 = p * nlev + nlev - 1;
        dif[p + npair * 6] = cs[r2 + K * 3] - cs[r1 + K * 3];
        dif[p + npair * 7] = cs[r2 + K * 4] - cs[r1 + K * 4];
    }
    /* Mindestzahl: Intervall und p NA, wenn der Schätzwert fehlt oder weniger als die Hälfte der Wiederholungen gültig
     * ist (Regime mit weniger als 10 Perioden in der Ziehung) */
    if (regel & SL_DEP_MINDESTZAHL)
        for (int s = 0; s < 2; s++)
            for (p = 0; p < npair; p++) {
                const double est = dif[p + npair * (6 + s)];
                if (est != est || (double) nfin[p + npair * s] < DEP_BOOT_GUELTIG_ANTEIL * (double) B)
                    for (int c = 0; c < 3; c++) dif[p + npair * (3 * s + c)] = SLR_NA;
            }
    return SL_OK;
}

int sl_dep_cormat(sl_ctx *cx, int64_t n, int64_t d, int64_t n_X, const double *X, int which, int64_t cap_C, double *C,
                  int64_t cap_sd0, int *sd0)
{
    Mem mem;
    int64_t i, j, k, c = 0;
    int st, s0;
    if (n < 0 || d < 1 || which < 0 || which > 7) return sl_fail(cx, SL_EARG, "interner Fehler: dep_cormat");
    {
        const int64_t nm = (which & 1) + ((which >> 1) & 1) + ((which >> 2) & 1);   /* Zahl der Matrizen */
        if (pruef_ab(cx, "sl_dep_cormat", "X", n_X, n, d, 0) != SL_OK ||
            pruef_abc(cx, "sl_dep_cormat", "C", cap_C, nm, d, d, 1) != SL_OK ||
            slc_pruef_cap(cx, "sl_dep_cormat", "sd0", cap_sd0, nm) != SL_OK)
            return cx->status;
    }
    for (int b = 0; b < 3; b++) {
        if (!(which & (1 << b))) continue;
        double *M = C + d * d * c;
        sd0[c] = 0;
        if (b < 2) {
            if ((st = sl_r_cor(cx, n, d, n * d, X, 1, 0, 0, NULL, 0, 4, b == 0 ? 0 : 2, 1, d * d, M, &s0)) != SL_OK)
                return st;
            sd0[c] = s0 != 0;
        } else {
            /* .kendall(X): alle Werte endlich -> Tau-b je Paar (Diagonale 1), sonst cor(X, method = "kendall") */
            int fin = 1;
            for (i = 0; i < n * d && fin; i++) fin = isfinite(X[i]);
            if (!fin) {
                if ((st = sl_r_cor(cx, n, d, n * d, X, 1, 0, 0, NULL, 0, 4, 1, 1, d * d, M, &s0)) != SL_OK) return st;
                sd0[c] = s0 != 0;
            } else {
                int64_t *ib = (int64_t *) mem.get((size_t) (2 * n + 2) * sizeof(int64_t));
                double *db = (double *) mem.get((size_t) (2 * n + 2) * sizeof(double));
                if (!ib || !db) return sl_fail(cx, SL_ENOMEM, "dep_cormat: kein Speicher");
                for (j = 0; j < d; j++) for (k = 0; k < d; k++) M[j + d * k] = j == k ? 1.0 : 0.0;
                for (j = 0; j + 1 < d; j++)
                    for (k = j + 1; k < d; k++) {
                        double t = SLR_NA;
                        if (n >= 2) { t = slc_kendall_tau_b(n, X + n * j, X + n * k, ib, db); if (t != t) t = SLR_NA; }
                        M[j + d * k] = M[k + d * j] = t;
                    }
            }
        }
        c++;
    }
    return SL_OK;
}

int sl_dep_basis(sl_ctx *cx, int64_t n, int64_t d, int64_t n_X, const double *X, int64_t n_day, const double *day,
                 double w_in, int64_t nq, const double *q, int regel, double *ppy, double *window, int64_t cap_C,
                 double *C, int64_t cap_sd0, int *sd0, int64_t cap_tail, double *tail, int64_t cap_ptab,
                 double *ptab)
{
    Mem mem;
    int64_t p, k, m;
    int st, code;
    if (n < 1 || d < 2 || nq < 1 || (regel & ~SL_DEP_TEILER_K) != 0) return sl_fail(cx, SL_EARG, "interner Fehler: dep_basis");
    /* d (Zahl der Reihen) geht als int an slc_r_combn, die Paare stehen in einem 32-Bit-Feld */
    if (slc_pruef_bereich(cx, "sl_dep_basis", "d", (double) d, d <= INT32_MAX, "[2, 2147483647]") != SL_OK)
        return cx->status;
    {
        int64_t npp, q2;
        if (pruef_ab(cx, "sl_dep_basis", "X", n_X, n, d, 0) != SL_OK ||
            slc_pruef_len(cx, "sl_dep_basis", "day", n_day, n) != SL_OK ||
            pruef_abc(cx, "sl_dep_basis", "C", cap_C, 3, d, d, 1) != SL_OK ||
            slc_pruef_cap(cx, "sl_dep_basis", "sd0", cap_sd0, 3) != SL_OK ||
            pruef_paare(cx, "sl_dep_basis", "tail", d, &npp) != SL_OK ||
            pruef_abc(cx, "sl_dep_basis", "tail", cap_tail, npp, nq, 6, 1) != SL_OK ||
            pruef_paare(cx, "sl_dep_basis", "ptab", d, &npp) != SL_OK ||
            slc_pruef_prod(cx, "sl_dep_basis", "ptab", 2, nq, &q2) != SL_OK ||
            pruef_ab(cx, "sl_dep_basis", "ptab", cap_ptab, npp, 3 + q2, 1) != SL_OK)
            return cx->status;
    }
    const int64_t np = slc_r_combn((int) d, 2, NULL);
    int32_t *pr = (int32_t *) mem.get((size_t) (2 * np) * sizeof(int32_t));
    double *t6 = (double *) mem.get((size_t) (6 * nq) * sizeof(double));
    if (!pr || !t6) return sl_fail(cx, SL_ENOMEM, "dep_basis: kein Speicher");
    slc_r_combn((int) d, 2, pr);
    /* Perioden je Jahr ((Zahl - 1) / Spanne in Jahren) und Fenster max(10, round(ppy)) */
    if ((st = sl_kal_ppy(cx, n, day, 0, NULL, 0, ppy)) != SL_OK) return st;
    if (w_in == w_in) *window = w_in;
    else {
        const double r = sl_r_fround(*ppy, 0.0);
        *window = r != r ? r : (r > DEP_FENSTER_MIN ? r : 10.0);
    }
    if ((st = sl_dep_cormat(cx, n, d, n_X, X, 7, cap_C, C, cap_sd0, sd0)) != SL_OK) return st;
    for (p = 0; p < np; p++) {
        const int64_t a = pr[2 * p] - 1, b = pr[2 * p + 1] - 1;
        /* x, y: Spalten a, b von X (je n Werte); t6 mit 6 nq Plätzen */
        st = sl_dep_tail(cx, n, X + n * a, n, X + n * b, 0, NULL, 0, NULL, 0.0, nq, q, regel, 6 * nq, t6, &m, &code);
        if (st != SL_OK) return st;
        if (code) return sl_fail(cx, SL_EARG, "interner Fehler: dep_basis Tail");
        for (k = 0; k < nq; k++)
            for (int c = 0; c < 6; c++) tail[p + np * (k + nq * c)] = t6[k + nq * c];
        ptab[p] = C[a + d * b];
        ptab[p + np] = C[d * d + a + d * b];
        ptab[p + np * 2] = C[2 * d * d + a + d * b];
        for (k = 0; k < nq; k++) {
            ptab[p + np * (3 + 2 * k)] = t6[k];
            ptab[p + np * (4 + 2 * k)] = t6[k + nq];
        }
        if (sl_interrupted(cx)) return SL_EINTR;
    }
    return SL_OK;
}

int sl_dep_pair_stats(sl_ctx *cx, int64_t n, int64_t d, int64_t n_L, const double *L, int64_t agg, double q, int regel,
                      int64_t cap_out, double *out, int *code, int64_t *wo, int64_t cap_warn, int *warn)
{
    Mem mem;
    double *A, *xf, *yf, *uf, *vf, *w, *db, r6[6], val;
    int64_t *ib, i, j, g, k, mf, p = 0;
    int sd0, st;
    *code = 0;
    if (wo) *wo = 0;
    if (n < 0 || d < 2 || agg < 1 || (regel & ~SL_DEP_TEILER_K) != 0)
        return sl_fail(cx, SL_EARG, "interner Fehler: dep_pair_stats");
    {
        int64_t npp;
        if (pruef_ab(cx, "sl_dep_pair_stats", "L", n_L, n, d, 0) != SL_OK ||
            pruef_paare(cx, "sl_dep_pair_stats", "out", d, &npp) != SL_OK ||
            pruef_ab(cx, "sl_dep_pair_stats", "out", cap_out, 5, npp, 1) != SL_OK ||
            slc_pruef_cap(cx, "sl_dep_pair_stats", "warn", cap_warn, npp) != SL_OK)
            return cx->status;
    }
    k = n / agg;
    if (k < DEP_PAAR_N_MIN) { *code = 1; return SL_OK; }
    A = (double *) mem.get((size_t) (k * d + 8 * k + 8) * sizeof(double));
    ib = (int64_t *) mem.get((size_t) (2 * k + 2) * sizeof(int64_t));
    if (!A || !ib) return sl_fail(cx, SL_ENOMEM, "dep_pair_stats: kein Speicher");
    xf = A + k * d; yf = xf + k; uf = yf + k; vf = uf + k; db = vf + k; w = db + 2 * k;   /* w: 2 k (Tail) */
    /* rowsum(L[seq_len(k * agg), ], rep(seq_len(k), each = agg)): double in Zeilenfolge ab 0.0 */
    for (j = 0; j < d; j++)
        for (g = 0; g < k; g++) {
            slc_sum s = 0.0;
            for (i = g * agg; i < (g + 1) * agg; i++) s += L[i + n * j];
            A[g + k * j] = s;
        }
    for (i = 0; i < d - 1; i++)
        for (j = i + 1; j < d; j++, p++) {
            const double *x = A + k * i, *y = A + k * j;
            warn[p] = 0;
            /* td_fun(x, y) zuerst (Meldung vor den Korrelationen des Paars) */
            if ((st = finite_ranks(cx, k, x, y, xf, yf, uf, vf, &mf)) != SL_OK) return st;
            if (mf < 2) { *code = 2; if (wo) *wo = p + 1; return SL_OK; }
            if ((st = tail1(cx, mf, xf, yf, uf, vf, (double) mf, q, regel, w, r6)) != SL_OK) return st;
            if ((st = kendall_(cx, k, x, y, ib, db, &val, &sd0)) != SL_OK) return st;
            if (sd0) warn[p] |= 1;
            out[5 * p] = val;
            if ((st = cor2(cx, k, x, y, 0, &val, &sd0)) != SL_OK) return st;
            if (sd0) warn[p] |= 2;
            out[5 * p + 1] = val;
            out[5 * p + 2] = r6[0]; out[5 * p + 3] = r6[1]; out[5 * p + 4] = r6[2];
        }
    return SL_OK;
}

int sl_dep_path_pick(sl_ctx *cx, int64_t npath, double max_paths, int regel, int64_t cap_idx, int32_t *idx,
                     int64_t *m)
{
    int64_t i, k;
    if (npath < 0 || !(max_paths >= 1) || (regel != 0 && regel != SL_DEP_PFADE_GLEICH))
        return sl_fail(cx, SL_EARG, "interner Fehler: dep_path_pick");
    /* Pfadnummern stehen im 32-Bit-Feld idx */
    if (slc_pruef_bereich(cx, "sl_dep_path_pick", "npath", (double) npath, npath <= INT32_MAX, "[0, 2147483647]")
        != SL_OK)
        return cx->status;
    k = max_paths >= (double) npath ? npath : (int64_t) max_paths;
    /* Platz für idx erst nach dem Zählen bekannt (NULL: nur zählen) */
    if (idx ? slc_pruef_cap(cx, "sl_dep_path_pick", "idx", cap_idx, k) != SL_OK
            : slc_pruef_len(cx, "sl_dep_path_pick", "idx", cap_idx, 0) != SL_OK)
        return cx->status;
    *m = k;
    /* seit 1.7.0 (SL_DEP_PFADE_GLEICH): gleichmäßig über alle Pfade, Pfad floor(i npath / k) + 1 für i = 0 ... k - 1
       (bis 1.6.6 die ersten k; bei ESS sind die Pfade nach Kombination geordnet) */
    if (idx) for (i = 0; i < k; i++) idx[i] = (int32_t) (regel == SL_DEP_PFADE_GLEICH ? (i * npath) / k + 1 : i + 1);
    return SL_OK;
}

int sl_dep_paths_sum(sl_ctx *cx, int64_t nm, int64_t np, int64_t n_P, const double *P, int64_t n_h, const double *h,
                     int64_t cap_out, double *out)
{
    Mem mem;
    double *v, *w, q2[2] = {0.05, 0.95}, o2[2], med;
    int64_t *wi, i, c;
    int st;
    if (nm < 0 || np < 0) return sl_fail(cx, SL_EARG, "interner Fehler: dep_paths_sum");
    if (pruef_ab(cx, "sl_dep_paths_sum", "P", n_P, nm, np, 0) != SL_OK ||
        slc_pruef_len(cx, "sl_dep_paths_sum", "h", n_h, nm) != SL_OK ||
        pruef_ab(cx, "sl_dep_paths_sum", "out", cap_out, nm, 4, 1) != SL_OK)
        return cx->status;
    v = (double *) mem.get((size_t) (2 * np + 2) * sizeof(double));
    wi = (int64_t *) mem.get((size_t) (np + 1) * sizeof(int64_t));
    if (!v || !wi) return sl_fail(cx, SL_ENOMEM, "dep_paths_sum: kein Speicher");
    w = v + np;
    for (i = 0; i < nm; i++) {
        for (c = 0; c < np; c++) v[c] = P[i + nm * c];
        st = sl_r_median(np, v, 1, 0, &med);
        if (st == SL_ENOMEM) return sl_fail(cx, SL_ENOMEM, "dep_paths_sum: kein Speicher");
        out[i] = med;
        if (qna(np, v, 2, q2, w, o2) != SL_OK) return sl_fail(cx, SL_ENOMEM, "dep_paths_sum: kein Speicher");
        out[i + nm] = o2[0];
        out[i + 2 * nm] = o2[1];
        int64_t k = 0;
        for (c = 0; c < np; c++)
            if (v[c] == v[c] && h[i] == h[i]) wi[k++] = v[c] <= h[i];
        out[i + 3 * nm] = sl_r_mean_int(k, wi);
    }
    return SL_OK;
}

int sl_dep_dcc(sl_ctx *cx, int64_t n, int64_t k, int64_t n_Z, const double *Z, int regel, int64_t cap_Qb, double *Qb,
               double *a, double *b, double *nll, int64_t cap_Rt, double *Rt, int *code, unsigned char *flat,
               int64_t cap_ij, int32_t *ij, int64_t cap_test, double *test)
{
    Mem mem;
    double *ev, nl2;
    int64_t i, j;
    int st, sd0, cc = 0, ok = 0, any = 0;
    *code = 0;
    if (n < 1 || k < 2 || (regel & ~(SL_DEP_DCC_RASTER | SL_DEP_DCC_TEST)) != 0 || ((regel & SL_DEP_DCC_TEST) && !test))
        return sl_fail(cx, SL_EARG, "interner Fehler: dep_dcc");
    /* k (Zahl der Reihen) geht als int an die DCC-Schätzung */
    if (slc_pruef_bereich(cx, "sl_dep_dcc", "k", (double) k, k <= INT32_MAX, "[2, 2147483647]") != SL_OK)
        return cx->status;
    {
        int64_t npp;
        if (pruef_ab(cx, "sl_dep_dcc", "Z", n_Z, n, k, 0) != SL_OK ||
            pruef_ab(cx, "sl_dep_dcc", "Qb", cap_Qb, k, k, 1) != SL_OK ||
            pruef_paare(cx, "sl_dep_dcc", "Rt", k, &npp) != SL_OK ||
            pruef_ab(cx, "sl_dep_dcc", "Rt", cap_Rt, n, npp, 1) != SL_OK ||
            slc_pruef_cap(cx, "sl_dep_dcc", "ij", cap_ij, 2) != SL_OK ||
            (test ? slc_pruef_cap(cx, "sl_dep_dcc", "test", cap_test, 3) != SL_OK
                  : slc_pruef_len(cx, "sl_dep_dcc", "test", cap_test, 0) != SL_OK))
            return cx->status;
    }
    if (test) test[0] = test[1] = test[2] = SLR_NA;
    for (j = 0; j < k; j++) {
        const double v = sl_r_var(n, Z + n * j), sd = v != v ? v : sqrt(v);
        flat[j] = sd == 0;
        any = any || flat[j];
    }
    if (any) { *code = 1; return SL_OK; }
    if ((st = sl_r_cor(cx, n, k, n_Z, Z, 1, 0, 0, NULL, 0, 4, 0, 1, k * k, Qb, &sd0)) != SL_OK) return st;
    ev = (double *) mem.get((size_t) k * sizeof(double));
    if (!ev) return sl_fail(cx, SL_ENOMEM, "dep_dcc: kein Speicher");
    if ((st = sl_eigen_sym(cx, k, k * k, Qb, 0, ev, 0, NULL)) != SL_OK) return st;
    {
        /* min(ev) wie R (fehlend, sobald ein Wert fehlt) */
        double mn = INFINITY;
        for (i = 0; i < k; i++) {
            if (ev[i] != ev[i]) { mn = ev[i]; break; }
            if (ev[i] < mn) mn = ev[i];
        }
        if (mn < DEP_DCC_EIG_MIN) {
            double mx = -INFINITY;
            for (i = 0; i < k * k; i++) { const double c = (i % (k + 1) == 0) ? 0.0 : fabs(Qb[i]); if (c > mx) mx = c; }
            for (i = 0; i < k * k; i++) {
                const double c = (i % (k + 1) == 0) ? 0.0 : fabs(Qb[i]);
                if (c == mx) { ij[0] = (int32_t) (i % k + 1); ij[1] = (int32_t) (i / k + 1); break; }
            }
            *code = 2;
            return SL_OK;
        }
    }
    /* Qbar = Qb: genutzt werden k k Plätze */
    if (regel & SL_DEP_DCC_RASTER)
        st = sl_dcc_fit_raster(cx, n, (int) k, n_Z, Z, k * k, Qb, 0, NULL, a, b, nll, &cc, 0, NULL);
    else st = sl_dcc_fit(cx, n, (int) k, n_Z, Z, k * k, Qb, 0, NULL, a, b, nll, &cc, 0, NULL);
    if (st != SL_OK) return st;
    if ((st = sl_dcc_filter(cx, n, (int) k, n_Z, Z, *a, *b, k * k, Qb, 1, &nl2, cap_Rt, Rt, &ok)) != SL_OK)
        return st;
    if (!ok) { *code = 3; return SL_OK; }
    if (regel & SL_DEP_DCC_TEST) {
        /* Vergleich mit konstanter Korrelation (a = b = 0, R_t = Qbar): loglik_const, LR = 2 (loglik - loglik_const)
         * (unter 0: 0), p = P(chi^2_2 > LR) = exp(-LR / 2) (Näherung: b ist unter a = 0 nicht bestimmt) */
        double n0;
        int ok0 = 0;
        if ((st = sl_dcc_filter(cx, n, (int) k, n_Z, Z, 0.0, 0.0, k * k, Qb, 0, &n0, 0, NULL, &ok0)) != SL_OK)
            return st;
        if (ok0) {
            const double l1 = -*nll, l0 = -n0, d = l1 - l0, lr = d > 0 ? 2 * d : 0.0;
            test[0] = l0;
            test[1] = lr;
            test[2] = sl_exp(-lr / 2);
        }
    }
    return SL_OK;
}

} // extern "C"
