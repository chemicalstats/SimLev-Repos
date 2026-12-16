/* core/slc_ind_ana.cpp – Signal-Analyse und Periodenrenditen (SimLev core, seit 1.7.0; Schnittstelle slc_ind_ana.h)
 * Rechenwege von SimLev 1.6.6 (R signal_analysis, .sl_welch_test, .sl_poly_fit, .of_returns), Ausdruck für Ausdruck.
 */
#include "slc_ind_ana.h"
#include "slc_gsp_special.h"
#include "slc_gkx_internal.h"
#include "slc_gka_kal.h"
#include "slc_gla_linalg.h"
#include "slc_gnu_num.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gre_ret.h"

#include <math.h>
#include <stdlib.h>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto ANA_LSFIT_TOL = 1e-7;
static constexpr auto ANA_VAR_NULL = 1e-10;   /* Hansen-Hodrick-Varianz eines Mittels bis zu diesem Anteil von sum(z^2): 0 */
namespace {





/* sqrt mit Zähler für negative Argumente (R: NaN mit Warnung "NaNs produced") */
inline double wurzel(double v, int64_t *nn)
{
    const double r = sqrt(v);
    if (r != r && v == v) ++*nn;
    return r;
}

/* Kennzahlen eines Bereichs wie st() in signal_analysis: n, mean, median, win_rate, sd, t; wi: n Plätze */
int kennzahlen(int64_t n, const double *z, int64_t *wi, double *out)
{
    int64_t i;
    double m, v, s, md;
    int st;
    m = sl_r_mean(n, z);
    v = sl_r_var(n, z);
    s = v != v ? v : sqrt(v);
    st = sl_r_median(n, z, 0, 0, &md);
    if (st == SL_ENOMEM) return SL_ENOMEM;
    for (i = 0; i < n; i++) wi[i] = z[i] > 0;
    out[0] = (double) n;
    out[1] = m;
    out[2] = md;
    out[3] = n ? sl_r_mean_int(n, wi) : SLR_NAN;
    out[4] = s;
    out[5] = m / (s / (sqrt((double) n)));
    return SL_OK;
}

/* min/max wie R: der erste von gleichen Werten (ohne NaN) */
inline void minmax(int64_t n, const double *x, double *lo, double *hi)
{
    int64_t i;
    double a = 0, b = 0;
    for (i = 0; i < n; i++) {
        if (i == 0 || x[i] < a) a = x[i];
        if (i == 0 || x[i] > b) b = x[i];
    }
    *lo = a; *hi = b;
}

/* Newey-West-Varianz des Mittels (Bartlett-Gewichte, sl_num_lrv) einer Reihe z mit k Werten; die Stelle der Gewichte */
inline double nw_var(int64_t n, const double *a, const double *b, double L, double nk, double *w)
{
    return slc_num_lrv(n, a, b, L, w) / nk;
}

/* Langfristige Kovarianz mit Hansen-Hodrick-Gewichten (seit 1.7.0): sum(a b) + sum_{l=1..trunc(L), l < n}
 * (sum(a_t b_{t-l}) + sum(b_t a_{t-l})), alle Verzögerungen bis L mit Gewicht 1 (Rechenfolge wie sl_num_lrv ohne die
 * Bartlett-Gewichte; Hansen & Hodrick 1980) */
inline double hh_lrv(int64_t n, const double *a, const double *b, double L, double *w)
{
    int64_t i, l, nl;
    slc_acc s;
    for (i = 0; i < n; i++) w[i] = a[i] * b[i];
    slc_acc_init(&s, sl_r_sum(n, w, 0));
    nl = L >= 1 ? (int64_t) L : 0;
    for (l = 1; l <= nl; l++) {
        if (!(l < n)) continue;
        for (i = 0; i < n - l; i++) w[i] = a[l + i] * b[i];
        const double s1 = sl_r_sum(n - l, w, 0);
        for (i = 0; i < n - l; i++) w[i] = b[l + i] * a[i];
        const double s2 = sl_r_sum(n - l, w, 0);
        slc_acc_add(&s, s1 + s2);
    }
    return slc_acc_val(&s);
}

/* Varianz des Mittels einer Reihe z (Nullen außerhalb des Bereichs): Hansen-Hodrick (hh), bei nicht positivem Wert
 * Bartlett (Newey-West). Seit 1.7.1 mit null != NULL (Regel SL_ANA_NULL): Liegen alle Werte innerhalb von L Abständen,
 * ist die Hansen-Hodrick-Summe genau (sum z)^2 = 0 und in double nur Rundungsrauschen (etwa 1e-15 * sum(z^2)); ist ihr
 * Betrag höchstens ANA_VAR_NULL * sum(z^2) (sum(z^2) > 0), gilt die Varianz als 0: *null = 1, Ergebnis NA. */
inline double var_mittel(int64_t n, const double *z, double L, double nk, int hh, double *w, int *null)
{
    if (null) *null = 0;
    if (hh) {
        const double roh = hh_lrv(n, z, z, L, w);
        if (null) {
            int64_t i;
            for (i = 0; i < n; i++) w[i] = z[i] * z[i];
            const double q = sl_r_sum(n, w, 0);
            if (q > 0 && fabs(roh) <= ANA_VAR_NULL * q) { *null = 1; return SLR_NA; }
        }
        const double v = roh / nk;
        if (v > 0) return v;
    }
    return nw_var(n, z, z, L, nk, w);
}

/* Varianz der Differenz der Bereichsmittel aus den Tagesrenditen unter der Nullhypothese (seit 1.7.1, Regel
 * SL_ANA_TAGE; Hodrick 1992, Form 1B, übertragen auf die Differenz zweier Bereichsmittel). Mit einfachen Renditen gilt
 * bis auf den Zinseszins fwd_i = sum_{j in H_i} r_j (H_i: die horizon Tagesrenditen nach dem Stichtag t0_i), also
 * Differenz = sum_i g_i fwd_i = sum_j W_j r_j mit g_i = 1 / n_oben (oberster Bereich), -1 / n_unten (unterster), sonst
 * 0, und W_j = Summe der g_i aller Stichtage, deren Horizont den Tag j enthält. Ohne Zusammenhang (Nullhypothese) und
 * bei Tagesrenditen ohne Autokorrelation ist Var = sum_j W_j^2 Var(r_j), geschätzt mit sum_j W_j^2 (r_j - rq)^2
 * (rq: Mittel der Tagesrenditen aller Tage, die in einem Horizont eines Stichtags liegen). Die Schätzung stützt sich
 * auf die Tagesrenditen statt auf wenige unabhängige Horizonte. px: nd Kurse der Handelstage (gefüllt), t0: Stichtage
 * (1-basiert, 1 <= t0 <= nd - horizon), g: n Gewichte; Arbeitsfelder aa, bb (nd + 1), rr (nd). Ergebnis NaN, wenn eine
 * Rendite im Horizont nicht endlich ist. */
int var_diff_tage(sl_ctx *cx, int64_t n, const int32_t *t0, const double *g, int64_t nd, const double *px,
                  int64_t horizon, double *aa, double *bb, double *rr, int64_t *cnt, double *out)
{
    int64_t i, j, k = 0, c = 0;
    int st;
    slc_acc sw, sv;
    for (j = 0; j <= nd; j++) { aa[j] = 0.0; bb[j] = 0.0; cnt[j] = 0; }
    for (i = 0; i < n; i++) {
        const int64_t a = (int64_t) t0[i];
        if (a < 1 || a > nd - horizon) return sl_fail(cx, SL_EARG, "interner Fehler: ana_bins t0");
        aa[a] = g[i];                      /* Tagesrenditen j = t0, ..., t0 + horizon - 1 (r_j = px[j] / px[j - 1] - 1) */
        bb[a + horizon] = g[i];
        cnt[a] = 1;
    }
    /* Tagesrenditen der Tage in einem Horizont (Zählung über die Stichtage: cnt[a] Anfang, Ende nach horizon Tagen) */
    if ((st = sl_ret_quot(cx, nd - 1, nd - 1, px + 1, 1, nd - 1, px, 1, SL_RET_EINFACH, 0, NULL, 0, rr + 1, NULL))
        != SL_OK)
        return st;
    for (j = 1; j < nd; j++) {
        if (cnt[j]) c = j + horizon;       /* letzter Tag im Horizont des jüngsten Stichtags bis j: c - 1 */
        if (j < c) rr[k++] = rr[j];
    }
    const double rq = sl_r_mean(k, rr);
    /* zweiter Durchgang: W_j laufend (Summenregel), Summe W_j^2 (r_j - rq)^2 */
    if ((st = sl_ret_quot(cx, nd - 1, nd - 1, px + 1, 1, nd - 1, px, 1, SL_RET_EINFACH, 0, NULL, 0, rr + 1, NULL))
        != SL_OK)
        return st;
    slc_acc_init(&sw, 0.0);
    slc_acc_init(&sv, 0.0);
    c = 0;
    for (j = 1; j < nd; j++) {
        if (cnt[j]) c = j + horizon;
        slc_acc_add(&sw, aa[j]);
        slc_acc_add(&sw, -bb[j]);
        if (j < c) {
            const double wj = slc_acc_val(&sw), e = rr[j] - rq;
            slc_acc_add(&sv, (wj * wj) * (e * e));
        }
        SL_POLL(cx, j);
    }
    *out = slc_acc_val(&sv);
    return SL_OK;
}
}  // namespace
extern "C" {



int sl_ana_forward(sl_ctx *cx, int64_t n, const double *px, int64_t horizon, int64_t step, int64_t *m,
                   int64_t cap_t0, int32_t *t0, int64_t cap_fwd, double *fwd, int64_t *n_inf)
{
    static const char *fn = "sl_ana_forward";
    int64_t i, k, ni = 0;
    int st;
    if (n < 0 || horizon < 1 || step < 1 || n - horizon < 1)
        return sl_fail(cx, SL_EARG, "interner Fehler: ana_forward");
    /* Startzeilen stehen im 32-Bit-Feld t0 */
    if (slc_pruef_bereich(cx, fn, "n", (double) n, n <= INT32_MAX, "[2, 2147483647]") != SL_OK) return cx->status;
    k = (n - horizon - 1) / step + 1;
    if ((t0 == NULL && slc_pruef_len(cx, fn, "t0", cap_t0, 0) != SL_OK) ||
        slc_pruef_cap(cx, fn, "t0", cap_t0, t0 != NULL ? k : 0) != SL_OK ||
        (fwd == NULL && slc_pruef_len(cx, fn, "fwd", cap_fwd, 0) != SL_OK) ||
        slc_pruef_cap(cx, fn, "fwd", cap_fwd, t0 != NULL ? k : 0) != SL_OK)
        return cx->status;
    *m = k;
    if (!t0) return SL_OK;
    /* Vorwärtsrenditen px[t + horizon] / px[t] - 1, t = 0, step, ... (gemeinsame Renditefunktion) */
    if ((st = sl_ret_quot(cx, k, (k - 1) * step + 1, px + horizon, step, (k - 1) * step + 1, px, step, SL_RET_EINFACH,
                          0, NULL, 0, fwd, NULL)) != SL_OK)
        return st;
    for (i = 0; i < k; i++) {
        t0[i] = (int32_t) (i * step + 1);
        if (isinf(fwd[i])) ++ni;
        SL_POLL(cx, i);
    }
    if (n_inf) *n_inf = ni;
    return SL_OK;
}

int sl_ana_bins(sl_ctx *cx, int64_t n, const double *sig, int64_t n_fwd, const double *fwd, int64_t n_code,
                const int32_t *code, int nlev, int64_t horizon, int64_t step, int64_t nd, const double *day,
                int64_t n_px, const double *px, int64_t n_t0, const int32_t *t0, double ppy, int regel,
                int64_t cap_tab, double *tab, unsigned char *used, int64_t cap_overall, double *overall,
                int64_t cap_spread, double *spread, int *verfahren, int64_t cap_n_nan, int64_t *n_nan)
{
    static const char *fn = "sl_ana_bins";
    double *buf = NULL, *zs, *ss, *w, *z0, *zh, *zl, *tg = NULL;
    int64_t *wi = NULL, *cnt = NULL, *off = NULL, *pos = NULL, *tc = NULL, i, l, nn[4] = {0, 0, 0, 0};
    double e[6], ex, L = 0, mean_lo, mean_hi;
    int st = SL_OK, lo = 0, hi = nlev - 1, nw = step < horizon, hh = (regel & SL_ANA_HH) != 0, vn = 0;
    int tage = (regel & SL_ANA_TAGE) != 0, *nul = (regel & SL_ANA_NULL) ? &vn : NULL;
    if (n < 1 || nlev < 1 || horizon < 1 || step < 1 || (regel & ~(SL_ANA_HH | SL_ANA_TAGE | SL_ANA_NULL)) != 0 ||
        ((regel & (SL_ANA_TAGE | SL_ANA_NULL)) && !hh) || (tage && (!px || !t0 || nd < 2)))
        return sl_fail(cx, SL_EARG, "interner Fehler: ana_bins");
    {
        int64_t s;
        if (slc_pruef_len(cx, fn, "fwd", n_fwd, n) != SL_OK || slc_pruef_len(cx, fn, "code", n_code, n) != SL_OK ||
            slc_pruef_len(cx, fn, "px", n_px, px != NULL ? nd : 0) != SL_OK ||
            slc_pruef_len(cx, fn, "t0", n_t0, t0 != NULL ? n : 0) != SL_OK ||
            slc_pruef_prod(cx, fn, "tab", nlev, 10, &s) != SL_OK || slc_pruef_cap(cx, fn, "tab", cap_tab, s) != SL_OK ||
            slc_pruef_cap(cx, fn, "overall", cap_overall, 6) != SL_OK ||
            slc_pruef_cap(cx, fn, "spread", cap_spread, 3) != SL_OK ||
            (n_nan == NULL && slc_pruef_len(cx, fn, "n_nan", cap_n_nan, 0) != SL_OK) ||
            slc_pruef_cap(cx, fn, "n_nan", cap_n_nan, n_nan != NULL ? 4 : 0) != SL_OK)
            return cx->status;
    }
    for (i = 0; i < n; i++)
        if (code[i] < 1 || code[i] > nlev) return sl_fail(cx, SL_EARG, "interner Fehler: ana_bins code");
    if (ppy != ppy) {
        st = sl_kal_ppy(cx, nd, day, 0, NULL, 0, &ppy);
        if (st != SL_OK) return st;
    }
    buf = (double *) malloc((size_t) (6 * n + 4) * sizeof(double));
    wi = (int64_t *) malloc((size_t) (n + 1) * sizeof(int64_t));
    cnt = (int64_t *) calloc((size_t) nlev + 1, sizeof(int64_t));
    off = (int64_t *) malloc(((size_t) nlev + 1) * sizeof(int64_t));
    pos = (int64_t *) malloc((size_t) (n + 1) * sizeof(int64_t));
    if (!buf || !wi || !cnt || !off || !pos) { st = sl_fail(cx, SL_ENOMEM, "ana_bins: kein Speicher"); goto ende; }
    zs = buf; ss = buf + n; w = buf + 2 * n; z0 = buf + 3 * n; zh = buf + 4 * n; zl = buf + 5 * n;
    /* Werte je Bereich in Zeilenfolge */
    for (i = 0; i < n; i++) cnt[code[i] - 1]++;
    off[0] = 0;
    for (l = 0; l < nlev; l++) off[l + 1] = off[l] + cnt[l];
    for (l = 0; l < nlev; l++) cnt[l] = 0;
    for (i = 0; i < n; i++) {
        const int64_t g = code[i] - 1, p = off[g] + cnt[g]++;
        zs[p] = fwd[i]; ss[p] = sig[i]; pos[p] = i;
    }
    ex = ppy / (double) horizon;
    if (nw) L = ceil((double) horizon / (double) step) - 1;
    for (l = 0; l < nlev; l++) {
        const int64_t k = cnt[l];
        double *row = tab + l, lo_, hi_;
        used[l] = k > 0;
        if (!k) { for (i = 0; i < 10; i++) row[i * nlev] = SLR_NA; continue; }
        minmax(k, ss + off[l], &lo_, &hi_);
        st = kennzahlen(k, zs + off[l], wi, e);
        if (st != SL_OK) { st = sl_fail(cx, st, "ana_bins: kein Speicher"); goto ende; }
        row[0] = lo_; row[nlev] = hi_;
        for (i = 0; i < 6; i++) row[(i + 2) * nlev] = e[i];
        row[8 * nlev] = sl_pow1m(e[1], ex);
        row[9 * nlev] = e[4] / (sqrt((double) k));
        if (nw) {
            /* z = 0 außer fwd - mean im Bereich; t = mean / sqrt(lrv / n^2) */
            const double m = e[1];
            double v, s;
            for (i = 0; i < n; i++) z0[i] = 0.0;
            for (i = 0; i < k; i++) z0[pos[off[l] + i]] = (zs[off[l] + i]) - m;
            v = var_mittel(n, z0, L, (double) k * (double) k, hh, w, nul);
            if (vn) { nn[3]++; row[7 * nlev] = SLR_NA; row[9 * nlev] = SLR_NA; continue; }
            s = wurzel(v, &nn[0]);
            row[7 * nlev] = m / s;
            row[9 * nlev] = s;
        }
        if (((l + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) { st = SL_EINTR; goto ende; }   /* wie SL_POLL, mit Freigabe */
    }
    /* alle Stichtage */
    st = kennzahlen(n, fwd, wi, overall);
    if (st != SL_OK) { st = sl_fail(cx, st, "ana_bins: kein Speicher"); goto ende; }
    if (nw) {
        const double m = overall[1];
        for (i = 0; i < n; i++) z0[i] = fwd[i] - m;
        const double v = var_mittel(n, z0, L, (double) n * (double) n, hh, w, nul);
        if (vn) { nn[3]++; overall[5] = SLR_NA; }
        else overall[5] = m / (wurzel(v, &nn[1]));
    }
    /* Spread: oberste minus unterste Stufe (auch leer: Mittel NaN); Welch bei mehr als zwei Werten auf beiden Seiten */
    mean_lo = sl_r_mean(cnt[lo], zs + off[lo]);
    mean_hi = sl_r_mean(cnt[hi], zs + off[hi]);
    spread[0] = mean_hi - mean_lo;
    spread[1] = spread[2] = SLR_NA;
    *verfahren = SL_ANA_KEIN_TEST;
    if (cnt[lo] > 2 && cnt[hi] > 2) {
        const double nx = (double) cnt[hi], ny = (double) cnt[lo];
        const double ax = sl_r_var(cnt[hi], zs + off[hi]) / nx, ay = sl_r_var(cnt[lo], zs + off[lo]) / ny;
        const double se2 = ax + ay;
        *verfahren = SL_ANA_WELCH;
        if (isfinite(se2) && se2 > 0) {
            const double tt = (mean_hi - mean_lo) / sqrt(se2);
            const double nu = (se2 * se2) / (((ax * ax) / (nx - 1)) + ((ay * ay) / (ny - 1)));
            double q = -fabs(tt), p;
            st = sl_pt(cx, 1, &q, nu, 1, &p);
            if (st != SL_OK) goto ende;
            spread[1] = tt;
            spread[2] = 2 * p;
        }
        if (nw) {
            double vh, vl, vc, v, tt, q, p;
            for (i = 0; i < n; i++) { zh[i] = 0.0; zl[i] = 0.0; }
            for (i = 0; i < cnt[hi]; i++) zh[pos[off[hi] + i]] = (zs[off[hi] + i]) - mean_hi;
            for (i = 0; i < cnt[lo]; i++) zl[pos[off[lo] + i]] = (zs[off[lo] + i]) - mean_lo;
            int sp_hh = hh;
            v = SLR_NAN;
            if (tage) {
                /* seit 1.7.1: Varianz der Differenz aus den Tagesrenditen (var_diff_tage); nicht endlich oder nicht
                 * positiv: Rückfall auf Bartlett wie bisher */
                tg = (double *) malloc((size_t) (3 * nd + 3) * sizeof(double));
                tc = (int64_t *) malloc((size_t) (nd + 1) * sizeof(int64_t));
                if (!tg || !tc) { st = sl_fail(cx, SL_ENOMEM, "ana_bins: kein Speicher"); goto ende; }
                for (i = 0; i < n; i++) z0[i] = 0.0;
                for (i = 0; i < cnt[hi]; i++) z0[pos[off[hi] + i]] = 1.0 / nx;
                for (i = 0; i < cnt[lo]; i++) z0[pos[off[lo] + i]] = -1.0 / ny;
                st = var_diff_tage(cx, n, t0, z0, nd, px, horizon, tg, tg + nd + 1, tg + 2 * nd + 2, tc, &v);
                if (st != SL_OK) goto ende;
                if (!(isfinite(v) && v > 0)) sp_hh = 0;
            } else if (hh) {
                /* Hansen-Hodrick: Varianz der Differenz der Mittel mit Kreuzkovarianz der Bereiche (Gewicht 1) */
                vh = hh_lrv(n, zh, zh, L, w) / (nx * nx);
                vl = hh_lrv(n, zl, zl, L, w) / (ny * ny);
                vc = (2 * hh_lrv(n, zh, zl, L, w)) / (nx * ny);
                v = (vh + vl) - vc;
                if (!(v > 0)) sp_hh = 0;
            }
            if (!sp_hh) {
                vh = slc_num_lrv(n, zh, zh, L, w) / (nx * nx);
                vl = slc_num_lrv(n, zl, zl, L, w) / (ny * ny);
                vc = (2 * slc_num_lrv(n, zh, zl, L, w)) / (nx * ny);
                v = (vh + vl) - vc;
            }
            tt = spread[0] / wurzel(v, &nn[2]);
            q = -fabs(tt);
            st = sl_pnorm(cx, 1, &q, 0, 1, 1, &p);
            if (st != SL_OK) goto ende;
            spread[1] = tt;
            spread[2] = 2 * p;
            *verfahren = sp_hh ? SL_ANA_HANSEN_HODRICK : SL_ANA_NEWEY_WEST;
        }
    }
    if (n_nan) for (i = 0; i < 4; i++) n_nan[i] = nn[i];
ende:
    free(buf); free(wi); free(cnt); free(off); free(pos); free(tg); free(tc);
    return st;
}

int sl_ana_group_mean(sl_ctx *cx, int64_t n, const double *x, int64_t n_g1, const int32_t *g1, int n1, int64_t n_g2,
                      const int32_t *g2, int n2, int64_t cap_mean, double *mean, int64_t cap_cnt, int64_t *cnt)
{
    static const char *fn = "sl_ana_group_mean";
    int64_t i, c, nc = (int64_t) n1 * n2, *k = NULL, *off = NULL;
    double *v = NULL;
    if (n < 0 || n1 < 1 || n2 < 1) return sl_fail(cx, SL_EARG, "interner Fehler: ana_group_mean");
    if (slc_pruef_len(cx, fn, "g1", n_g1, n) != SL_OK || slc_pruef_len(cx, fn, "g2", n_g2, n) != SL_OK ||
        slc_pruef_cap(cx, fn, "mean", cap_mean, nc) != SL_OK ||
        (cnt == NULL && slc_pruef_len(cx, fn, "cnt", cap_cnt, 0) != SL_OK) ||
        slc_pruef_cap(cx, fn, "cnt", cap_cnt, cnt != NULL ? nc : 0) != SL_OK)
        return cx->status;
    for (i = 0; i < n; i++)
        if (g1[i] < 1 || g1[i] > n1 || g2[i] < 1 || g2[i] > n2)
            return sl_fail(cx, SL_EARG, "interner Fehler: ana_group_mean Gruppe");
    k = (int64_t *) calloc((size_t) nc + 1, sizeof(int64_t));
    off = (int64_t *) malloc(((size_t) nc + 1) * sizeof(int64_t));
    v = (double *) malloc((size_t) (n + 1) * sizeof(double));
    if (!k || !off || !v) { free(k); free(off); free(v); return sl_fail(cx, SL_ENOMEM, "ana_group_mean: kein Speicher"); }
    for (i = 0; i < n; i++) k[(g1[i] - 1) + (int64_t) n1 * (g2[i] - 1)]++;
    off[0] = 0;
    for (c = 0; c < nc; c++) off[c + 1] = off[c] + k[c];
    for (c = 0; c < nc; c++) k[c] = 0;
    for (i = 0; i < n; i++) {
        const int64_t g = (g1[i] - 1) + (int64_t) n1 * (g2[i] - 1);
        v[off[g] + k[g]++] = x[i];
    }
    for (c = 0; c < nc; c++) {
        mean[c] = k[c] ? sl_r_mean(k[c], v + off[c]) : SLR_NA;
        if (cnt) cnt[c] = k[c];
    }
    free(k); free(off); free(v);
    return SL_OK;
}

int sl_ana_polyfit(sl_ctx *cx, int64_t n, const double *x, int64_t n_y, const double *y, int degree, int64_t cap_coef,
                   double *coef, double *fitted, int64_t cap_basis, double *basis, double *r2, int *rank, int *grad)
{
    double *X, *z, *res, cx_, sx, v, a, b, my;
    int32_t *perm;
    int64_t i, j, p = (int64_t) degree + 1;
    int st, rk = 0;
    if (n < 0 || degree < 0 || p > INT32_MAX || (n > 0 && p > INT64_MAX / n))
        return sl_fail(cx, SL_EARG, "interner Fehler: ana_polyfit");
    if (slc_pruef_len(cx, "sl_ana_polyfit", "y", n_y, n) != SL_OK ||
        slc_pruef_cap(cx, "sl_ana_polyfit", "coef", cap_coef, p) != SL_OK ||
        slc_pruef_cap(cx, "sl_ana_polyfit", "basis", cap_basis, 2) != SL_OK)
        return cx->status;
    X = (double *) malloc((size_t) (n * p + 2 * n + 1) * sizeof(double));
    perm = (int32_t *) malloc((size_t) p * sizeof(int32_t));
    if (!X || !perm) { free(X); free(perm); return sl_fail(cx, SL_ENOMEM, "ana_polyfit: kein Speicher"); }
    z = X + n * p; res = z + n;
    cx_ = sl_r_mean(n, x);
    v = sl_r_var(n, x);
    sx = v != v ? v : sqrt(v);
    for (i = 0; i < n; i++) z[i] = (x[i] - cx_) / sx;
    for (i = 0; i < n; i++) X[i] = 1.0;
    for (j = 1; j < p; j++)
        for (i = 0; i < n; i++) X[i + n * j] = X[i + n * (j - 1)] * z[i];
    st = sl_lsfit(cx, n, (int) p, n * p, X, n, y, 0, NULL, ANA_LSFIT_TOL, 1, coef, fitted, &rk, perm);
    if (st == SL_OK) {
        for (i = 0; i < n; i++) { const double r = y[i] - fitted[i]; res[i] = r * r; }
        a = sl_r_sum(n, res, 0);
        my = sl_r_mean(n, y);
        for (i = 0; i < n; i++) { const double d = y[i] - my; res[i] = d * d; }
        b = sl_r_sum(n, res, 0);
        *r2 = 1 - (a / b);
        basis[0] = cx_;
        basis[1] = sx;
        if (rank) *rank = rk;
        if (grad) {                                  /* höchste Potenz mit geschätztem Koeffizienten (seit 1.7.0) */
            *grad = -1;
            for (j = 0; j < p; j++) if (!(coef[j] != coef[j])) *grad = (int) j;
        }
    }
    free(X); free(perm);
    return st;
}
}  // extern "C"
