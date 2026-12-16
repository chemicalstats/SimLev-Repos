/* core/slc_aus_da.cpp – Rechnungen der Auswertung result_analysis() (SimLev core, seit 1.7.0)
 * Kopf und Regeln: core/slc_aus_da.h. Eigener SimLev-Code, Regeln von SimLev 1.6.6; die gemeinsamen Kennzahlformeln mit
 * simulation() stehen in core/slc_gnu_num.h.
 */
#include <math.h>
#include <stdlib.h>
#include <string.h>

#include <algorithm>

#include "slc_gkx_ctx.h"
#include "slc_aus_da.h"
#include "slc_gkx_internal.h"
#include "slc_gka_kal.h"
#include "slc_gnu_num.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gre_ret.h"
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto DA_RF_MIN = 1e-9;
static constexpr auto DA_COR_N_MIN = 30;


namespace {

/* Arbeitsspeicher, der am Ende freigegeben wird */
struct Mem {
    void *p[24];
    int n = 0;
    void *get(size_t b) { void *q = malloc(b ? b : 1); if (q && n < 24) p[n++] = q; else if (q) { free(q); q = NULL; } return q; }
    ~Mem() { for (int i = 0; i < n; i++) free(p[i]); }
};

/* Renditen nur über die gemeinsame Renditefunktion (slc_gre_ret.cpp): Kette v[k + 1] / v[k] - 1 (k < m) bzw. ein Paar
 * b / a - 1 (art SL_RET_EINFACH) oder b / a (SL_RET_BRUTTO); fehlende Werte nach IEEE */
inline int kette(sl_ctx *cx, int64_t m, const double *v, double *out)
{
    return m > 0 ? sl_ret_quot(cx, m, m, v + 1, 1, m, v, 1, SL_RET_EINFACH, 0, NULL, 0, out, NULL) : SL_OK;
}
inline double paar(sl_ctx *cx, double b, double a, int art)
{
    double r = SLR_NA;
    (void) sl_ret_quot(cx, 1, 1, &b, 0, 1, &a, 0, art, 0, NULL, 0, &r, NULL);   /* Argumente fest: kein Fehler */
    return r;
}

inline double sd1(int64_t n, const double *x) { return sqrt(sl_r_var(n, x)); }

/* R's max(x) bzw. min(x) ohne NaN; leer: -Inf bzw. Inf und *leer++ */
inline double rmax(int64_t n, const double *x, int64_t *leer)
{
    double m = -INFINITY;
    if (n == 0) { (*leer)++; return m; }
    for (int64_t i = 0; i < n; i++) if (x[i] > m || i == 0) m = x[i];
    return m;
}
inline double rmin(int64_t n, const double *x, int64_t *leer)
{
    double m = INFINITY;
    if (n == 0) { (*leer)++; return m; }
    for (int64_t i = 0; i < n; i++) if (x[i] < m || i == 0) m = x[i];
    return m;
}

/* Drawdown-Episoden: Läufe value < cummax(value); Ausgabe unsortiert in Zeilen 0-basiert */
struct Epi {
    int64_t s0, tr, rec;   /* rec = -1: offen */
    double depth;
};
int64_t episoden(int64_t n, const double *v, const double *peak, Epi *e, int64_t *st, int64_t *en)
{
    const int64_t k = slc_num_dd_laeufe(n, v, peak, st, en);
    for (int64_t j = 0; j < k; j++) {
        int64_t tr = st[j];
        double best = sl_num_dd1(peak[st[j]], v[st[j]]);
        for (int64_t i = st[j] + 1; i <= en[j]; i++) {
            const double d = sl_num_dd1(peak[i], v[i]);
            if (d > best) { best = d; tr = i; }
        }
        e[j].s0 = st[j] > 0 ? st[j] - 1 : 0;
        e[j].tr = tr;
        e[j].rec = en[j] + 1 < n ? en[j] + 1 : -1;
        e[j].depth = -best;
    }
    std::stable_sort(e, e + k, [](const Epi &a, const Epi &b) { return a.depth < b.depth; });
    return k;
}

/* streng aufsteigend (ohne NaN): gemeinsame Tage und Fundstellen dann in einem Durchgang statt über sl_kal_match */
inline int aufsteigend(int64_t n, const double *x)
{
    for (int64_t i = 1; i < n; i++) if (!(x[i - 1] < x[i])) return 0;
    return n == 0 || x[0] == x[0];
}

/* match(x, table) auf Tagen (1-basiert, 0 = keine): beide streng aufsteigend in einem Durchgang, sonst sl_kal_match */
int fundstellen(sl_ctx *cx, int64_t nx, const double *x, int64_t nt, const double *t, int64_t *pos)
{
    if (aufsteigend(nx, x) && aufsteigend(nt, t)) {
        int64_t j = 0;
        for (int64_t i = 0; i < nx; i++) {
            while (j < nt && t[j] < x[i]) j++;
            pos[i] = (j < nt && t[j] == x[i]) ? j + 1 : 0;
        }
        return SL_OK;
    }
    return sl_kal_match(cx, nx, x, nt, t, pos);
}

/* Platz bzw. Länge eines Ausgabefelds, das NULL sein darf: NULL verlangt 0, sonst mindestens soll */
inline int cap_opt(sl_ctx *cx, const char *fn, const char *feld, int64_t cap, const void *p, int64_t soll)
{
    if (p == NULL) return slc_pruef_len(cx, fn, feld, cap, 0);
    return slc_pruef_cap(cx, fn, feld, cap, soll);
}

/* Summe der k Längen n (je >= 0, vom Aufrufer geprüft) ohne Überlauf */
inline int summe_n(sl_ctx *cx, const char *fn, const char *feld, int k, const int64_t *n, int64_t *s)
{
    *s = 0;
    for (int j = 0; j < k; j++)
        if (__builtin_add_overflow(*s, n[j], s))
            return sl_fail(cx, SL_EARG, "interner Fehler: %s: Länge von %s nicht darstellbar", fn, feld);
    return SL_OK;
}

} // namespace

extern "C" {

int sl_da_rf(sl_ctx *cx, int64_t n, const double *day, int64_t n_rate, const double *rate, int64_t n_defl,
             const double *defl, int64_t nk, const int32_t *kk, int64_t cap_r, double *r, double *ann, double *cum,
             int64_t cap_n_nan, int64_t *n_nan)
{
    static const char *fn = "sl_da_rf";
    Mem mem;
    double *g, sp, a, b, d;
    int64_t i, nn = 0, nl = 0;
    if (n < 1 || nk < 0 || !day || !rate || !cum || !ann || (nk > 1 && !r) || (nk > 0 && !kk))
        return sl_fail(cx, SL_EARG, "interner Fehler: da_rf");
    if (slc_pruef_len(cx, fn, "rate", n_rate, n) != SL_OK ||
        slc_pruef_len(cx, fn, "defl", n_defl, defl ? n : 0) != SL_OK ||
        cap_opt(cx, fn, "r", cap_r, r, nk > 1 ? nk - 1 : 0) != SL_OK ||
        cap_opt(cx, fn, "n_nan", cap_n_nan, n_nan, 2) != SL_OK)
        return cx->status;
    for (i = 0; i < nk; i++) if (kk[i] < 1 || kk[i] > n) return sl_fail(cx, SL_EARG, "interner Fehler: da_rf kk");
    g = (double *) mem.get((size_t) n * sizeof(double));
    if (!g) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    g[0] = 0.0;
    for (i = 1; i < n; i++) {
        SL_POLL(cx, i);
        a = sl_log1p(rate[i] / 100);
        if (a != a && rate[i] == rate[i]) nl++;
        d = day[i] - day[i - 1];
        b = a * d;
        g[i] = b / 365.25;
        if (defl) {
            const double l1 = sl_r_log1(defl[i]), l0 = sl_r_log1(defl[i - 1]);
            if (l1 != l1 && defl[i] == defl[i]) nn++;
            const double dl = l1 - l0;
            g[i] = g[i] - dl;
        }
    }
    if (defl) {
        const double l0 = sl_r_log1(defl[0]);
        if (l0 != l0 && defl[0] == defl[0]) nn++;
    }
    sl_r_cumsum(n, g, cum);
    for (i = 0; i + 1 < nk; i++) {
        const double c1 = cum[kk[i + 1] - 1], c0 = cum[kk[i] - 1];
        r[i] = sl_expm1(c1 - c0);
    }
    sp = (day[n - 1] - day[0]) / 365.25;
    {
        const double c = cum[n - 1] - cum[0];
        const double m = sp != sp ? sp : (sp > DA_RF_MIN ? sp : DA_RF_MIN);
        *ann = sl_expm1(c / m);
    }
    if (n_nan) { n_nan[0] = nl; n_nan[1] = nn; }
    return SL_OK;
}

int sl_da_periods(sl_ctx *cx, int64_t n, const double *day, int64_t n_value, const double *value, int unit, int64_t *m,
                  int64_t *idx, double *ret)
{
    Mem mem;
    int st;
    int64_t k;
    double *g;
    if (n < 1 || !day || !m || !idx || (ret && !value) || (unit != SL_KAL_MONAT && unit != SL_KAL_JAHR))
        return sl_fail(cx, SL_EARG, "interner Fehler: da_periods");
    if (slc_pruef_len(cx, "sl_da_periods", "value", n_value, value ? n : 0) != SL_OK) return cx->status;
    st = sl_kal_period_last(cx, n, day, unit, idx, m);
    if (st != SL_OK) return st;
    if (ret) {   /* Werte: Startwert, dann die Periodenenden; Renditen von Ende zu Ende */
        g = (double *) mem.get((size_t) (*m + 1) * sizeof(double));
        if (!g) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
        g[0] = value[0];
        for (k = 0; k < *m; k++) g[k + 1] = value[idx[k] - 1];
        return kette(cx, *m, g, ret);
    }
    return SL_OK;
}

int sl_da_drawdowns(sl_ctx *cx, int64_t n, const double *day, int64_t n_value, const double *value, int64_t *nd,
                    int64_t cap_rows3, int32_t *rows3, int64_t cap_depth, double *depth, int64_t cap_days, double *days)
{
    static const char *fn = "sl_da_drawdowns";
    Mem mem;
    double *peak;
    int64_t *st, *en, k, j, cap;
    Epi *e;
    if (n < 1 || !day || !value || !nd || (rows3 && (!depth || !days))) return sl_fail(cx, SL_EARG, "interner Fehler: da_drawdowns");
    /* Zeilen der Episoden stehen im 32-Bit-Feld rows3 */
    if (rows3 && slc_pruef_bereich(cx, fn, "n", (double) n, n <= INT32_MAX, "[1, 2147483647]") != SL_OK)
        return cx->status;
    {
        const int64_t ne = rows3 ? n - n / 2 : 0;   /* Platz für (n + 1) / 2 Episoden */
        int64_t ne3;
        if (slc_pruef_len(cx, fn, "value", n_value, n) != SL_OK ||
            slc_pruef_prod(cx, fn, "rows3", 3, ne, &ne3) != SL_OK ||
            cap_opt(cx, fn, "rows3", cap_rows3, rows3, ne3) != SL_OK ||
            cap_opt(cx, fn, "depth", cap_depth, depth, ne) != SL_OK ||
            cap_opt(cx, fn, "days", cap_days, days, ne3) != SL_OK)
            return cx->status;
    }
    cap = (n + 1) / 2 + 1;
    peak = (double *) mem.get((size_t) n * sizeof(double));
    st = (int64_t *) mem.get((size_t) cap * sizeof(int64_t));
    en = (int64_t *) mem.get((size_t) cap * sizeof(int64_t));
    e = (Epi *) mem.get((size_t) cap * sizeof(Epi));
    if (!peak || !st || !en || !e) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    sl_r_cummax(n, value, peak);
    if (!rows3) { *nd = slc_num_dd_laeufe(n, value, peak, NULL, NULL); return SL_OK; }
    k = episoden(n, value, peak, e, st, en);
    *nd = k;
    for (j = 0; j < k; j++) {
        const Epi &x = e[j];
        rows3[j] = (int32_t) (x.s0 + 1);
        rows3[j + k] = (int32_t) (x.tr + 1);
        rows3[j + 2 * k] = (int32_t) (x.rec < 0 ? 0 : x.rec + 1);
        depth[j] = x.depth;
        days[j] = day[x.tr] - day[x.s0];
        days[j + k] = x.rec < 0 ? SLR_NA : day[x.rec] - day[x.tr];
        days[j + 2 * k] = x.rec < 0 ? day[n - 1] - day[x.s0] : day[x.rec] - day[x.s0];
    }
    return SL_OK;
}

int sl_da_metrics(sl_ctx *cx, int64_t n, const double *day, int64_t n_value, const double *value, int64_t n_handel,
                  const int *handel, int64_t n_rate, const double *rate, int64_t n_defl, const double *defl, double b0,
                  double ppy, int nlev, const double *levels, int regel, int64_t cap_out, double *out, int64_t cap_lgl,
                  int *lgl, int64_t cap_rw, int64_t *rw)
{
    static const char *fn = "sl_da_metrics";
    Mem mem;
    int64_t i, nk = 0, nr, nm = 0, ny = 0, k, nd, nwk;
    int32_t *kk, *aus;
    double *vk, *r, *rf, *ex, *cum, *peak, *dd, *w, *mr, *yr, *q, *dep, *dys;
    int64_t *idx, *st, *en;
    double ann = 0, yrs, tot, cagr, vol, mex, sdx, sdx0, mdd, ulcer, avg_dd, longest, ds;
    Epi *e;
    int st0;
    if (n < 1 || !day || !value || !rate || !out || !lgl || !rw || nlev < 0 || (nlev > 0 && !levels))
        return sl_fail(cx, SL_EARG, "interner Fehler: da_metrics");
    if (regel != 0) return sl_fail(cx, SL_EARG, "interner Fehler: da_metrics regel");
    /* Zeilen mit echten Werten gehen als 32-Bit-Feld kk an sl_da_rf */
    if (slc_pruef_bereich(cx, fn, "n", (double) n, n <= INT32_MAX, "[1, 2147483647]") != SL_OK) return cx->status;
    if (slc_pruef_len(cx, fn, "value", n_value, n) != SL_OK ||
        slc_pruef_len(cx, fn, "handel", n_handel, handel ? n : 0) != SL_OK ||
        slc_pruef_len(cx, fn, "rate", n_rate, n) != SL_OK ||
        slc_pruef_len(cx, fn, "defl", n_defl, defl ? n : 0) != SL_OK ||
        slc_pruef_cap(cx, fn, "out", cap_out, SL_DA_NKZ + 4 * (int64_t) nlev) != SL_OK ||
        slc_pruef_cap(cx, fn, "lgl", cap_lgl, 2) != SL_OK || slc_pruef_cap(cx, fn, "rw", cap_rw, 5) != SL_OK)
        return cx->status;
    rw[0] = rw[1] = rw[2] = rw[3] = rw[4] = 0;
    nwk = 6 * n + 16;
    kk = (int32_t *) mem.get((size_t) n * sizeof(int32_t));
    aus = (int32_t *) mem.get((size_t) n * sizeof(int32_t));
    vk = (double *) mem.get((size_t) n * sizeof(double));
    r = (double *) mem.get((size_t) n * sizeof(double));
    rf = (double *) mem.get((size_t) n * sizeof(double));
    ex = (double *) mem.get((size_t) n * sizeof(double));
    cum = (double *) mem.get((size_t) n * sizeof(double));
    peak = (double *) mem.get((size_t) n * sizeof(double));
    dd = (double *) mem.get((size_t) n * sizeof(double));
    w = (double *) mem.get((size_t) nwk * sizeof(double));
    mr = (double *) mem.get((size_t) n * sizeof(double));
    yr = (double *) mem.get((size_t) n * sizeof(double));
    idx = (int64_t *) mem.get((size_t) n * sizeof(int64_t));
    q = (double *) mem.get((size_t) (nlev + 1) * sizeof(double));
    st = (int64_t *) mem.get((size_t) ((n + 1) / 2 + 1) * sizeof(int64_t));
    en = (int64_t *) mem.get((size_t) ((n + 1) / 2 + 1) * sizeof(int64_t));
    e = (Epi *) mem.get((size_t) ((n + 1) / 2 + 1) * sizeof(Epi));
    dep = (double *) mem.get((size_t) ((n + 1) / 2 + 1) * sizeof(double));
    dys = (double *) mem.get((size_t) ((n + 1) / 2 + 1) * sizeof(double));
    if (!kk || !aus || !vk || !r || !rf || !ex || !cum || !peak || !dd || !w || !mr || !yr || !idx || !q || !st || !en ||
        !e || !dep || !dys)
        return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    /* Zeilen mit echten Werten (erste als Basis) und Renditen von echtem zu echtem Wert */
    for (i = 0; i < n; i++) {
        const int z = i == 0 || !handel || handel[i] != 0;
        aus[i] = !z;
        if (z) { kk[nk] = (int32_t) (i + 1); vk[nk] = value[i]; nk++; }
    }
    nr = nk - 1;
    if ((st0 = kette(cx, nr, vk, r)) != SL_OK) return st0;
    st0 = sl_da_rf(cx, n, day, n_rate, rate, n_defl, defl, nk, kk, n, rf, &ann, cum, cap_rw - 3, rw + 3);
    if (st0 != SL_OK) return st0;
    yrs = (day[n - 1] - day[0]) / 365.25;
    tot = paar(cx, value[n - 1], b0, SL_RET_EINFACH);
    cagr = sl_cagr_q(paar(cx, value[n - 1], b0, SL_RET_BRUTTO), yrs);
    vol = sd1(nr, r) * sqrt(ppy);
    for (i = 0; i < nr; i++) ex[i] = r[i] - rf[i];
    mex = sl_r_mean(nr, ex);
    sdx = sd1(nr, ex);
    if (nr == 0) rw[0]++;                                     /* R: max(abs(ex)) einer leeren Menge */
    sdx0 = sl_num_sd_eff(nr, ex, sdx);
    /* Drawdowns: Formel der Engine (Hoch - Wert) / Hoch */
    sl_r_cummax(n, value, peak);
    mdd = -INFINITY;
    for (i = 0; i < n; i++) {
        dd[i] = sl_num_dd1(peak[i], value[i]);
        if (i == 0 || dd[i] > mdd) mdd = dd[i];
    }
    ulcer = slc_num_ulcer(n, dd, aus, w);
    /* Monats- und Jahresrenditen */
    st0 = sl_da_periods(cx, n, day, n_value, value, SL_KAL_MONAT, &nm, idx, mr);
    if (st0 != SL_OK) return st0;
    st0 = sl_da_periods(cx, n, day, n_value, value, SL_KAL_JAHR, &ny, idx, yr);
    if (st0 != SL_OK) return st0;
    /* Episoden (Tabelle nach Tiefe sortiert, wie R) */
    nd = episoden(n, value, peak, e, st, en);
    for (k = 0; k < nd; k++) {
        dep[k] = -e[k].depth;
        dys[k] = e[k].rec < 0 ? day[n - 1] - day[e[k].s0] : day[e[k].rec] - day[e[k].s0];
    }
    avg_dd = nd ? sl_r_mean(nd, dep) : 0.0;
    longest = 0.0;
    for (k = 0; k < nd; k++) if (k == 0 || dys[k] > longest) longest = dys[k];
    /* Kennzahlen */
    out[0] = value[0];
    out[1] = value[n - 1];
    out[2] = yrs;
    out[3] = tot;
    out[4] = cagr;
    out[5] = vol;
    out[6] = sdx0 > 0 ? sl_num_sharpe(mex, sdx, ppy) : SLR_NA;
    ds = sl_num_downside(nr, ex, w);
    {
        int64_t neg = 0, nan = 0;
        for (i = 0; i < nr; i++) { if (ex[i] < 0) neg++; if (ex[i] != ex[i]) nan++; }
        if (nan == 0) out[7] = (neg > 0 && ds > 0) ? sl_num_sharpe(mex, ds, ppy) : SLR_NA;
        else {
            /* NA in den Überschussrenditen (Zins NA): wie R, length(ex[ex < 0]) zählt NA mit, das Mittel ist NA */
            for (i = 0; i < nr; i++) { const double p = ex[i] != ex[i] ? ex[i] : (0.0 < ex[i] ? 0.0 : ex[i]); w[i] = p * p; }
            const double dn = sqrt(sl_r_mean(nr, w));
            const double z = mex * ppy, nn2 = dn * sqrt(ppy);
            out[7] = z / nn2;
        }
    }
    out[8] = mdd > 0 ? cagr / mdd : SLR_NA;
    out[9] = mdd;
    out[10] = avg_dd;
    out[11] = ulcer;
    out[12] = ulcer > 0 ? (cagr - ann) / ulcer : SLR_NA;
    out[13] = longest;
    out[14] = mdd > 0 ? tot / mdd : SLR_NA;
    out[15] = dd[n - 1] > 0 ? 1 / (1 - dd[n - 1]) - 1 : 0.0;
    /* Schiefe und Kurtosis der Renditen: Regel der Engine (Rauschschwelle) */
    {
        double sk = SLR_NA, ku = SLR_NA;
        int ls = 1, lk = 1;
        if (nr >= 3) {
            const double m = sl_r_mean(nr, r), sd = sd1(nr, r);
            if (isfinite(sd) && sd != 0) {
                const double s0 = sl_num_sd_eff(nr, r, sd);
                sl_num_moments(nr, r, m, s0 == 0 ? 0.0 : sd, 1, &sk, &ls, &ku, &lk, w);
            }
        }
        out[16] = ls ? SLR_NA : sk;
        out[17] = lk ? SLR_NA : ku;
        lgl[0] = ls;
        lgl[1] = lk;
    }
    out[18] = rmax(nr, r, &rw[1]);
    out[19] = rmin(nr, r, &rw[2]);
    {
        int64_t dummy = 0;
        out[20] = rmax(nm, mr, &dummy);
        out[21] = rmin(nm, mr, &dummy);
        out[22] = rmax(ny, yr, &dummy);
        out[23] = rmin(ny, yr, &dummy);
    }
    {
        int64_t *b = (int64_t *) mem.get((size_t) (nm + 1) * sizeof(int64_t)), np = 0, nn = 0;
        if (!b) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
        for (k = 0; k < nm; k++) b[k] = mr[k] > 0;
        out[24] = nm ? sl_r_mean_int(nm, b) : SLR_NAN;
        for (i = 0; i < nr; i++) if (r[i] > 0) w[np++] = r[i];
        out[25] = sl_r_mean(np, w);
        for (i = 0; i < nr; i++) if (r[i] < 0) w[nn++] = r[i];
        out[26] = sl_r_mean(nn, w);
        out[27] = nn > 0 ? out[25] / fabs(out[26]) : SLR_NA;
    }
    /* VaR und CVaR je Stufe (ein Quantil je Reihe für alle Stufen) */
    for (int pass = 0; pass < 2; pass++) {
        const double *x = pass == 0 ? r : mr;
        const int64_t nx = pass == 0 ? nr : nm;
        if (nlev > 0) {
            if (nx == 0) { for (int l = 0; l < nlev; l++) q[l] = SLR_NA; }
            else if (sl_r_quantile(nx, x, nlev, levels, 7, q) != SL_OK) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
        }
        for (int l = 0; l < nlev; l++) {
            int64_t m = 0;
            for (i = 0; i < nx; i++) if (x[i] <= q[l]) w[m++] = x[i];
            out[SL_DA_NKZ + (2 * pass) * nlev + l] = -q[l];
            /* R: x[x <= NA] wählt NA aus (Mittel NA), bei leerer Reihe mean(numeric(0)) */
            out[SL_DA_NKZ + (2 * pass + 1) * nlev + l] = (q[l] != q[l] && nx > 0) ? SLR_NA : -sl_r_mean(m, w);
        }
    }
    return SL_OK;
}

int sl_da_rolling(sl_ctx *cx, int64_t n, const double *day, int64_t n_value, const double *value, int64_t n_cum,
                  const double *cum, int64_t nb, const double *day_b, int64_t n_val_b, const double *val_b, int64_t w,
                  int regel, int64_t *m, int32_t *row, int64_t cap_out, double *out, int64_t *n_nach_ende)
{
    static const char *fn = "sl_da_rolling";
    Mem mem;
    int64_t *idx, *pos, np = 0, nv, k, j, i, mm;
    double *v, *d, *Lk, *vb, *rr, *rb, *pk, *sg;
    int st;
    if (n < 1 || !day || !value || !cum || !m || !row || !out || !n_nach_ende || w < 1 || nb < 0 ||
        (nb > 0 && (!day_b || !val_b)))
        return sl_fail(cx, SL_EARG, "interner Fehler: da_rolling");
    if (regel != 0 && regel != 1) return sl_fail(cx, SL_EARG, "interner Fehler: da_rolling regel");
    /* Endzeilen der Fenster stehen im 32-Bit-Feld row */
    if (slc_pruef_bereich(cx, fn, "n", (double) n, n <= INT32_MAX, "[1, 2147483647]") != SL_OK) return cx->status;
    {
        int64_t s;
        if (slc_pruef_len(cx, fn, "value", n_value, n) != SL_OK || slc_pruef_len(cx, fn, "cum", n_cum, n) != SL_OK ||
            slc_pruef_len(cx, fn, "val_b", n_val_b, val_b ? nb : 0) != SL_OK ||
            slc_pruef_prod(cx, fn, "out", 6, n, &s) != SL_OK || slc_pruef_cap(cx, fn, "out", cap_out, s) != SL_OK)
            return cx->status;
    }
    *m = 0; *n_nach_ende = 0;
    idx = (int64_t *) mem.get((size_t) n * sizeof(int64_t));
    pos = (int64_t *) mem.get((size_t) (n + 1) * sizeof(int64_t));
    v = (double *) mem.get((size_t) (n + 1) * sizeof(double));
    d = (double *) mem.get((size_t) (n + 1) * sizeof(double));
    Lk = (double *) mem.get((size_t) (n + 1) * sizeof(double));
    vb = (double *) mem.get((size_t) (n + 1) * sizeof(double));
    if (!idx || !pos || !v || !d || !Lk || !vb) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    st = sl_kal_period_last(cx, n, day, SL_KAL_MONAT, idx, &np);
    if (st != SL_OK) return st;
    nv = np + 1;
    v[0] = value[0]; d[0] = day[0]; Lk[0] = cum[0];
    for (k = 0; k < np; k++) { v[k + 1] = value[idx[k] - 1]; d[k + 1] = day[idx[k] - 1]; Lk[k + 1] = cum[idx[k] - 1]; }
    if (nv <= w) return SL_OK;
    /* Fensterpuffer erst nach der Prüfung der Fensterlänge (w < nv <= n + 1) */
    rr = (double *) mem.get((size_t) (w + 1) * sizeof(double));
    rb = (double *) mem.get((size_t) (w + 1) * sizeof(double));
    pk = (double *) mem.get((size_t) (w + 1) * sizeof(double));
    sg = (double *) mem.get((size_t) (w + 1) * sizeof(double));
    if (!rr || !rb || !pk || !sg) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    if (nb > 0) {
        st = sl_kal_asof(cx, nb, day_b, nv, d, 0, pos);
        if (st != SL_OK) return st;
        for (k = 0; k < nv; k++) {
            const double x = pos[k] > 0 ? val_b[pos[k] - 1] : SLR_NA;
            vb[k] = (!isfinite(x) || x <= 0) ? SLR_NA : x;
            /* seit 1.7.0 (regel 1): nach dem letzten Benchmarktag kein Wert (bis 1.6.6 der letzte Wert fortgeschrieben) */
            if (regel == 1 && d[k] > day_b[nb - 1]) vb[k] = SLR_NA;
        }
    }
    mm = nv - w;
    for (j = 0; j < mm; j++) {
        const int64_t kk = j + w, k0 = kk - w;
        double yrs, cg, vo, mdd, bt = SLR_NA, ex = SLR_NA, rfw, a;
        SL_POLL(cx, j);
        if ((st = kette(cx, w, v + k0, rr)) != SL_OK) return st;
        yrs = (d[kk] - d[k0]) / 365.25;
        cg = sl_cagr_q(paar(cx, v[kk], v[k0], SL_RET_BRUTTO), yrs);
        vo = sd1(w, rr) * sqrt(12.0);
        for (i = 0; i <= w; i++) sg[i] = v[k0 + i];
        sl_r_cummax(w + 1, sg, pk);
        mdd = -INFINITY;
        for (i = 0; i <= w; i++) { const double x = sl_num_dd1(pk[i], sg[i]); if (i == 0 || x > mdd) mdd = x; }
        if (nb > 0) {
            int ok = 1;
            for (i = 0; i <= w; i++) if (vb[k0 + i] != vb[k0 + i]) { ok = 0; break; }
            if (ok) {
                double c = 0, vr;
                int sd0 = 0;
                if ((st = kette(cx, w, vb + k0, rb)) != SL_OK) return st;
                st = sl_r_cov(cx, w, 1, w, rr, 1, w, rb, 4, 0, 0, 1, &c, &sd0);
                if (st != SL_OK) return st;
                vr = sl_r_var(w, rb);
                bt = c / vr;
                a = sl_cagr_q(paar(cx, vb[kk], vb[k0], SL_RET_BRUTTO), yrs);
                ex = cg - a;
            }
        }
        rfw = sl_expm1((Lk[kk] - Lk[k0]) / yrs);
        row[j] = (int32_t) (kk == 0 ? 1 : idx[kk - 1]);
        out[j] = cg;
        out[j + mm] = vo;
        out[j + 2 * mm] = vo > 0 ? (cg - rfw) / vo : SLR_NA;
        out[j + 3 * mm] = mdd;
        out[j + 4 * mm] = bt;
        out[j + 5 * mm] = ex;
        if (nb > 0 && d[kk] > day_b[nb - 1]) (*n_nach_ende)++;
    }
    *m = mm;
    return SL_OK;
}

/* ── Benchmark-Kennzahlen, gemeinsame Tage, Korrelationen, Aufbereitung der Reihen (.da_benchmark, result_analysis,
 *    .da_series) ─────────────────────────────────────────────────────────────────────────────────────────────── */

int sl_da_common(sl_ctx *cx, int k, const int64_t *n, int64_t n_day, const double *day, int sortieren,
                 int64_t cap_common, double *common, int64_t *nc)
{
    static const char *fn = "sl_da_common";
    Mem mem;
    int64_t i, j, m, off, *pos, *selbst, s;
    unsigned char *ok;
    int st;
    if (k < 1 || !n || !common || !nc || (n[0] > 0 && !day)) return sl_fail(cx, SL_EARG, "interner Fehler: da_common");
    for (j = 0; j < k; j++) if (n[j] < 0) return sl_fail(cx, SL_EARG, "interner Fehler: da_common n");
    if (summe_n(cx, fn, "day", k, n, &s) != SL_OK || slc_pruef_len(cx, fn, "day", n_day, day ? s : 0) != SL_OK ||
        slc_pruef_cap(cx, fn, "common", cap_common, n[0]) != SL_OK)
        return cx->status;
    const int64_t n0 = n[0];
    pos = (int64_t *) mem.get((size_t) n0 * sizeof(int64_t));
    selbst = (int64_t *) mem.get((size_t) n0 * sizeof(int64_t));
    ok = (unsigned char *) mem.get((size_t) n0);
    if (!pos || !selbst || !ok) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    /* erste Fundstelle in der ersten Reihe selbst: ohne Doppel (unique) */
    if (aufsteigend(n0, day)) for (i = 0; i < n0; i++) ok[i] = 1;
    else {
        st = sl_kal_match(cx, n0, day, n0, day, selbst);
        if (st != SL_OK) return st;
        for (i = 0; i < n0; i++) ok[i] = selbst[i] == i + 1;
    }
    off = n0;
    for (j = 1; j < k; j++) {
        st = fundstellen(cx, n0, day, n[j], day + off, pos);
        if (st != SL_OK) return st;
        for (i = 0; i < n0; i++) if (pos[i] == 0) ok[i] = 0;
        off += n[j];
    }
    for (i = 0, m = 0; i < n0; i++) if (ok[i]) common[m++] = day[i];
    if (sortieren) std::sort(common, common + m);
    *nc = m;
    return SL_OK;
}

int sl_da_benchmark(sl_ctx *cx, int64_t ns, const double *day_s, int64_t n_val_s, const double *val_s,
                    int64_t n_handel_s, const int *handel_s, int64_t n_rate_s, const double *rate_s, int64_t n_defl_s,
                    const double *defl_s, int64_t nb, const double *day_b, int64_t n_val_b, const double *val_b,
                    int64_t n_handel_b, const int *handel_b, double ppy, double cagr_s, double cagr_b, int regel,
                    int64_t cap_out, double *out, int64_t *nkeep, int64_t cap_sd0, int *sd0, int64_t cap_n_nan,
                    int64_t *n_nan, int *code)
{
    static const char *fn = "sl_da_benchmark";
    Mem mem;
    int64_t i, j, nc = 0, nk, m, mm = 0, mb = 0, nu, nd, nup, ndn, *is, *ib, *idx, nn[2] = {0, 0};
    int32_t *kk;
    double *dd, *common, *vs, *vb, *rc, *dc = NULL, *rs, *rb, *rf, *es, *eb, *df, *cum, *mrs, *mrb, *w1, *w2, *wk;
    double ann = 0, cov = 0, cc = 0, c1 = SLR_NA, c2 = SLR_NA;
    int st, z = 0;
    if (ns < 1 || nb < 1 || !day_s || !val_s || !rate_s || !day_b || !val_b || !out || !nkeep || !sd0 || !code)
        return sl_fail(cx, SL_EARG, "interner Fehler: da_benchmark");
    if (regel != 0 && regel != 1) return sl_fail(cx, SL_EARG, "interner Fehler: da_benchmark regel");
    if (slc_pruef_len(cx, fn, "val_s", n_val_s, ns) != SL_OK ||
        slc_pruef_len(cx, fn, "handel_s", n_handel_s, handel_s ? ns : 0) != SL_OK ||
        slc_pruef_len(cx, fn, "rate_s", n_rate_s, ns) != SL_OK ||
        slc_pruef_len(cx, fn, "defl_s", n_defl_s, defl_s ? ns : 0) != SL_OK ||
        slc_pruef_len(cx, fn, "val_b", n_val_b, nb) != SL_OK ||
        slc_pruef_len(cx, fn, "handel_b", n_handel_b, handel_b ? nb : 0) != SL_OK ||
        slc_pruef_cap(cx, fn, "out", cap_out, 14) != SL_OK || slc_pruef_cap(cx, fn, "sd0", cap_sd0, 3) != SL_OK ||
        cap_opt(cx, fn, "n_nan", cap_n_nan, n_nan, 2) != SL_OK)
        return cx->status;
    *code = 0; *nkeep = 0;
    sd0[0] = sd0[1] = sd0[2] = 0;
    if (n_nan) n_nan[0] = n_nan[1] = 0;
    dd = (double *) mem.get((size_t) (ns + nb) * sizeof(double));
    common = (double *) mem.get((size_t) ns * sizeof(double));
    if (!dd || !common) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    memcpy(dd, day_s, (size_t) ns * sizeof(double));
    memcpy(dd + ns, day_b, (size_t) nb * sizeof(double));
    {
        const int64_t nn2[2] = {ns, nb};
        st = sl_da_common(cx, 2, nn2, ns + nb, dd, 1, ns, common, &nc);
        if (st != SL_OK) return st;
    }
    /* Zeilen der gemeinsamen Tage gehen als 32-Bit-Feld kk an sl_da_rf (geprüft, sobald nc bekannt ist) */
    if (slc_pruef_bereich(cx, fn, "nc", (double) nc, nc <= INT32_MAX, "[0, 2147483647]") != SL_OK) return cx->status;
    is = (int64_t *) mem.get((size_t) (nc + 1) * sizeof(int64_t));
    ib = (int64_t *) mem.get((size_t) (nc + 1) * sizeof(int64_t));
    idx = (int64_t *) mem.get((size_t) (nc + 1) * sizeof(int64_t));
    kk = (int32_t *) mem.get((size_t) (nc + 1) * sizeof(int32_t));
    wk = (double *) mem.get((size_t) (16 * (nc + 1)) * sizeof(double));
    if (!is || !ib || !idx || !kk || !wk) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    vs = wk; vb = vs + (nc + 1); rc = vb + (nc + 1); rs = rc + (nc + 1); rb = rs + (nc + 1); rf = rb + (nc + 1);
    es = rf + (nc + 1); eb = es + (nc + 1); df = eb + (nc + 1); cum = df + (nc + 1); mrs = cum + (nc + 1);
    mrb = mrs + (nc + 1); w1 = mrb + (nc + 1); w2 = w1 + (nc + 1);
    if (defl_s) dc = w2 + (nc + 1);
    st = fundstellen(cx, nc, common, ns, day_s, is);
    if (st == SL_OK) st = fundstellen(cx, nc, common, nb, day_b, ib);
    if (st != SL_OK) return st;
    /* Zeilen ab der zweiten gemeinsamen, in denen keine der beiden Reihen aufgefüllt ist */
    nk = 0;
    if (nc > 0) kk[nk++] = 1;
    for (i = 1; i < nc; i++) {
        const int a = handel_s ? handel_s[is[i] - 1] != 0 : 1, b = handel_b ? handel_b[ib[i] - 1] != 0 : 1;
        if (a && b) kk[nk++] = (int32_t) (i + 1);
    }
    *nkeep = nk > 0 ? nk - 1 : 0;
    if (*nkeep < 3) { *code = 1; return SL_OK; }
    if (regel == 1) {   /* seit 1.7.0: ppy aus den gemeinsamen Renditen (Zahl je Jahr der Spanne der behaltenen Tage) */
        double *dk = (double *) mem.get((size_t) nk * sizeof(double));
        int *zk = (int *) mem.get((size_t) nk * sizeof(int));
        if (!dk || !zk) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
        for (j = 0; j < nk; j++) { dk[j] = common[kk[j] - 1]; zk[j] = j > 0; }
        if ((st = sl_kal_ppy(cx, nk, dk, nk, zk, 1, &ppy)) != SL_OK) return st;
    }
    for (i = 0; i < nc; i++) {
        vs[i] = val_s[is[i] - 1]; vb[i] = val_b[ib[i] - 1]; rc[i] = rate_s[is[i] - 1];
        if (dc) dc[i] = defl_s[is[i] - 1];
    }
    m = nk - 1;
    {   /* Renditen zwischen den behaltenen Zeilen */
        double *gs = (double *) mem.get((size_t) (2 * (nk + 1)) * sizeof(double)), *gb;
        if (!gs) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
        gb = gs + nk + 1;
        for (j = 0; j < nk; j++) { gs[j] = vs[kk[j] - 1]; gb[j] = vb[kk[j] - 1]; }
        if ((st = kette(cx, m, gs, rs)) != SL_OK || (st = kette(cx, m, gb, rb)) != SL_OK) return st;
    }
    st = sl_da_rf(cx, nc, common, nc, rc, dc ? nc : 0, dc, nk, kk, nc + 1, rf, &ann, cum, 2, nn);
    if (st != SL_OK) return st;
    if (n_nan) { n_nan[0] = nn[0]; n_nan[1] = nn[1]; }
    for (j = 0; j < m; j++) {
        es[j] = rs[j] - rf[j];
        eb[j] = rb[j] - rf[j];
        df[j] = rs[j] - rb[j];
    }
    st = sl_r_cov(cx, m, 1, m, es, 1, m, eb, 4, 0, 0, 1, &cov, &z);
    if (st != SL_OK) return st;
    const double vr = sl_r_var(m, eb);
    const double beta = cov / vr;
    const double mes = sl_r_mean(m, es), meb = sl_r_mean(m, eb);
    const double t1 = beta * meb, t2 = mes - t1;
    const double alpha = t2 * ppy;
    const double sq = sqrt(ppy);
    const double sdd = sd1(m, df), te = sdd * sq;
    /* Monatsrenditen auf den gemeinsamen Tagen (erster Wert gegen den Startwert) */
    st = sl_da_periods(cx, nc, common, nc, vs, SL_KAL_MONAT, &mm, idx, mrs);
    if (st == SL_OK) st = sl_da_periods(cx, nc, common, nc, vb, SL_KAL_MONAT, &mb, idx, mrb);
    if (st != SL_OK) return st;
    double upc = SLR_NA, dnc = SLR_NA;
    nup = 0; ndn = 0;
    for (i = 0; i < mb; i++) { if (mrb[i] > 0) nup++; if (mrb[i] < 0) ndn++; }
    if (nup > 0) {
        for (i = 0, nu = 0; i < mb; i++) if (mrb[i] > 0) { w1[nu] = mrs[i]; w2[nu] = mrb[i]; nu++; }
        const double gs = sl_geo_ann(nu, w1, (double) nu, w1), gb = sl_geo_ann(nu, w2, (double) nu, w2);
        upc = gs / gb;
    }
    if (ndn > 0) {
        for (i = 0, nd = 0; i < mb; i++) if (mrb[i] < 0) { w1[nd] = mrs[i]; w2[nd] = mrb[i]; nd++; }
        const double gs = sl_geo_ann(nd, w1, (double) nd, w1), gb = sl_geo_ann(nd, w2, (double) nd, w2);
        dnc = gs / gb;
    }
    const double sharpe_s = sl_num_sharpe(mes, sd1(m, es), ppy);
    st = sl_r_cov(cx, m, 1, m, rs, 1, m, rb, 4, 0, 1, 1, &cc, &sd0[0]);
    if (st != SL_OK) return st;
    nup = 0; ndn = 0;
    for (j = 0; j < m; j++) { if (rb[j] > 0) nup++; if (rb[j] < 0) ndn++; }
    if (nup > 2) {
        for (j = 0, nu = 0; j < m; j++) if (rb[j] > 0) { w1[nu] = rs[j]; w2[nu] = rb[j]; nu++; }
        st = sl_r_cov(cx, nu, 1, nu, w1, 1, nu, w2, 4, 0, 1, 1, &c1, &sd0[1]);
        if (st != SL_OK) return st;
    }
    if (ndn > 2) {
        for (j = 0, nd = 0; j < m; j++) if (rb[j] < 0) { w1[nd] = rs[j]; w2[nd] = rb[j]; nd++; }
        st = sl_r_cov(cx, nd, 1, nd, w1, 1, nd, w2, 4, 0, 1, 1, &c2, &sd0[2]);
        if (st != SL_OK) return st;
    }
    out[0] = alpha;
    out[1] = beta;
    out[2] = cc;
    out[3] = cc * cc;
    out[4] = c1;
    out[5] = c2;
    out[6] = upc;
    out[7] = dnc;
    out[8] = upc - dnc;
    out[9] = cagr_s - cagr_b;
    out[10] = te;
    if (te > 0) {
        const double md = sl_r_mean(m, df), a = md * ppy;
        out[11] = a / te;
    } else out[11] = SLR_NA;
    {
        const double sb = sd1(m, rb), a = sharpe_s * sb, b = a * sq;
        out[12] = b + ann;
    }
    if (!isnan(beta) && beta != 0) {
        const double a = mes * ppy;
        out[13] = a / beta;
    } else out[13] = SLR_NA;
    return SL_OK;
}

/* Zahl aller Werte von k Reihen (negative Längen zählen 0; die Prüfung der Längen folgt in sl_da_cor) */
static int64_t ntot_pruef_(int k, const int64_t *n)
{
    int64_t t = 0;
    for (int j = 0; j < k; j++) if (n[j] > 0) t += n[j];
    return t;
}

int sl_da_cor(sl_ctx *cx, int k, const int64_t *n, int64_t n_day, const double *day, int64_t n_val, const double *val,
              int64_t n_handel, const int *handel, int regel, int64_t *nc, int64_t *nm, int64_t cap_Cd, double *Cd,
              int64_t cap_Cm, double *Cm, int64_t cap_sd0, int *sd0, int *code)
{
    static const char *fn = "sl_da_cor";
    Mem mem;
    int64_t i, j, off, ntot = 0, m = 0, *pos, *idx;
    double *common, *v, *R, *Rm, *ret;
    int st;
    if (k < 1 || !n || !nc || !nm || !Cd || !Cm || !sd0 || !code) return sl_fail(cx, SL_EARG, "interner Fehler: da_cor");
    if ((regel != 0 && regel != 1) || (regel == 0 && handel) || (regel == 1 && !handel && ntot_pruef_(k, n) > 0))
        return sl_fail(cx, SL_EARG, "interner Fehler: da_cor regel");
    for (j = 0; j < k; j++) if (n[j] < 0) return sl_fail(cx, SL_EARG, "interner Fehler: da_cor n");
    if (summe_n(cx, fn, "day", k, n, &ntot) != SL_OK) return cx->status;
    if (ntot > 0 && (!day || !val)) return sl_fail(cx, SL_EARG, "interner Fehler: da_cor");
    {
        int64_t kq;
        if (slc_pruef_len(cx, fn, "day", n_day, day ? ntot : 0) != SL_OK ||
            slc_pruef_len(cx, fn, "val", n_val, val ? ntot : 0) != SL_OK ||
            slc_pruef_len(cx, fn, "handel", n_handel, handel ? ntot : 0) != SL_OK ||
            slc_pruef_prod(cx, fn, "Cd", k, k, &kq) != SL_OK || slc_pruef_cap(cx, fn, "Cd", cap_Cd, kq) != SL_OK ||
            slc_pruef_cap(cx, fn, "Cm", cap_Cm, kq) != SL_OK || slc_pruef_cap(cx, fn, "sd0", cap_sd0, 2) != SL_OK)
            return cx->status;
    }
    *code = 1; *nc = 0; *nm = 0; sd0[0] = sd0[1] = 0;
    common = (double *) mem.get((size_t) (n[0] + 1) * sizeof(double));
    if (!common) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    st = sl_da_common(cx, k, n, n_day, day, 0, n[0] + 1, common, nc);
    if (st != SL_OK) return st;
    const int64_t c = *nc;
    if (k < 2 || c <= DA_COR_N_MIN) return SL_OK;
    pos = (int64_t *) mem.get((size_t) c * sizeof(int64_t));
    idx = (int64_t *) mem.get((size_t) c * sizeof(int64_t));
    v = (double *) mem.get((size_t) c * sizeof(double));
    ret = (double *) mem.get((size_t) c * sizeof(double));
    R = (double *) mem.get((size_t) (c - 1) * (size_t) k * sizeof(double));
    Rm = (double *) mem.get((size_t) c * (size_t) k * sizeof(double));
    if (!pos || !idx || !v || !ret || !R || !Rm) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    /* seit 1.7.0 (regel 1): Tagesrenditen von echtem zu echtem gemeinsamen Tag (keine Reihe aufgefüllt; die erste
     * gemeinsame Zeile ist Basis); bis 1.6.6 alle gemeinsamen Zeilen */
    unsigned char *echt = (unsigned char *) mem.get((size_t) c);
    double *vk = (double *) mem.get((size_t) c * sizeof(double));
    if (!echt || !vk) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    for (i = 0; i < c; i++) echt[i] = 1;
    if (regel == 1) {
        off = 0;
        for (j = 0; j < k; j++) {
            st = fundstellen(cx, c, common, n[j], day + off, pos);
            if (st != SL_OK) return st;
            for (i = 1; i < c; i++) if (!handel[off + pos[i] - 1]) echt[i] = 0;
            off += n[j];
        }
    }
    int64_t ck = 0;
    for (i = 0; i < c; i++) ck += echt[i];
    off = 0;
    for (j = 0; j < k; j++) {
        st = fundstellen(cx, c, common, n[j], day + off, pos);
        if (st != SL_OK) return st;
        for (i = 0; i < c; i++) v[i] = val[off + pos[i] - 1];
        /* Tagesrenditen der behaltenen gemeinsamen Zeilen */
        int64_t q = 0;
        for (i = 0; i < c; i++) if (echt[i]) vk[q++] = v[i];
        if ((st = kette(cx, ck - 1, vk, R + (ck - 1) * j)) != SL_OK) return st;
        /* Monatsrenditen (ohne den Startwert) */
        st = sl_da_periods(cx, c, common, c, v, SL_KAL_MONAT, &m, idx, ret);
        if (st != SL_OK) return st;
        for (i = 1; i < m; i++) Rm[(m - 1) * j + i - 1] = ret[i];
        off += n[j];
    }
    st = sl_r_cov(cx, ck - 1, k, (ck - 1) * k, R, k, 0, NULL, 4, 0, 1, (int64_t) k * k, Cd, &sd0[0]);
    if (st != SL_OK) return st;
    *nm = m > 0 ? m - 1 : 0;
    if (*nm == 1) { *code = 2; return SL_OK; }   /* R: cor() eines Vektors ("supply both 'x' and 'y' ...") */
    st = sl_r_cov(cx, *nm, k, *nm * k, Rm, k, 0, NULL, 4, 0, 1, (int64_t) k * k, Cm, &sd0[1]);
    if (st != SL_OK) return st;
    *code = 0;
    return SL_OK;
}

int sl_da_reihe(sl_ctx *cx, int64_t n, const double *day, int64_t n_value, const double *value, int64_t *m,
                int64_t *rows, int64_t *n_ohne, int64_t *n_doppelt, int *code)
{
    Mem mem;
    int64_t i, j, q, a, e, nd = 0, ng = 0, *ix;
    if (n < 0 || (n > 0 && (!day || !value || !rows)) || !m || !n_ohne || !n_doppelt || !code)
        return sl_fail(cx, SL_EARG, "interner Fehler: da_reihe");
    if (slc_pruef_len(cx, "sl_da_reihe", "value", n_value, n) != SL_OK) return cx->status;
    *m = 0; *code = 0;
    ix = (int64_t *) mem.get((size_t) (n + 1) * sizeof(int64_t));
    if (!ix) return sl_fail(cx, SL_ENOMEM, "kein Speicher");
    /* Zeilen mit Datum, stabil nach Datum */
    for (i = 0; i < n; i++) if (!isnan(day[i])) ix[nd++] = i;
    std::stable_sort(ix, ix + nd, [day](int64_t x, int64_t y) { return day[x] < day[y]; });
    *n_ohne = n - nd;
    /* je Datum der letzte vorhandene Wert, sonst die letzte Zeile */
    for (i = 0; i < nd; i = j + 1) {
        SL_POLL(cx, i);
        j = i;
        while (j + 1 < nd && day[ix[j + 1]] == day[ix[i]]) j++;
        q = j;
        while (q > i && isnan(value[ix[q]])) q--;
        rows[ng++] = isnan(value[ix[q]]) ? ix[j] : ix[q];
    }
    *n_doppelt = nd - ng;
    /* führende und nachlaufende NA weg */
    for (a = 0; a < ng && isnan(value[rows[a]]); a++) {}
    if (a == ng) { *code = 1; return SL_OK; }
    for (e = ng - 1; isnan(value[rows[e]]); e--) {}
    for (i = a; i <= e; i++) rows[i - a] = rows[i] + 1;
    *m = e - a + 1;
    return SL_OK;
}

} /* extern "C" */
