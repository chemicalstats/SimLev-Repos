/* core/slc_gzu_sample.cpp – Ziehungen: ganze Zahlen, Stichproben, normal, exponentiell, geometrisch,
 *                     Gamma, Chi-Quadrat (SimLev core)
 * Verfahren:  ganze Zahl in [0, n): Multiplikation x * n (64 x 64 -> 128 Bit, portabel aus
 *             32-Bit-Hälften) mit Ablehnung, wenn der untere Teil < 2^64 mod n ist.
 *             Stichprobe ohne Zurücklegen: Fisher-Yates von vorn (für i = 0 ... size-1 ein
 *             j in [i, n) ziehen und tauschen). Mit Gewichten: Inversion über die kumulierten
 *             Gewichte (Neumaier-Summe in gegebener Reihenfolge), Suche durch Halbieren;
 *             ohne Zurücklegen (size > 1) seit 1.7.0 über einen Fenwick-Baum der Gewichte (Fenwick 1994;
 *             Knoten als Neumaier-Summen, Entnahme durch Abziehen des Gewichts auf dem Pfad, Suche von der
 *             größten Zweierpotenz abwärts über die Teilsummen): je Ziehung O(log n) statt O(n) (bis 1.6.6 die
 *             kumulierten Gewichte je Ziehung neu). Trifft die Suche durch Rundung ein Gewicht 0, gilt das nächste
 *             positive Gewicht danach, sonst davor (eigene Regel).
 *             Normal: Inversion z = qnorm(u), genau eine Gleichverteilte je Wert.
 *             Exponentiell: -log(u). Geometrisch (Zahl der Fehlschläge): floor(log(u) / log1p(-p)).
 *             Gamma(alpha >= 1): Marsaglia-Tsang mit d = alpha - 1/3, c = 1/sqrt(9 d), je Versuch
 *             eine Normal- und eine Gleichverteilte, Quetschtest u < 1 - 0.0331 x^4, sonst
 *             log(u) < x^2/2 + d (1 - v + log v). Gamma(alpha < 1) = Gamma(alpha + 1) u^(1/alpha).
 *             Chi-Quadrat(nu) = 2 Gamma(nu/2).
 * Quellen:    Lemire, D. (2019). Fast random integer generation in an interval. ACM Transactions
 *               on Modeling and Computer Simulation 29(1), 1–12; arXiv:1805.10941 (Algorithmus 5).
 *             Knuth, D. E. (1997). The Art of Computer Programming, Bd. 2: Seminumerical
 *               Algorithms, 3. Aufl., Addison-Wesley, §3.4.2, Algorithmus P.
 *             Devroye, L. (1986). Non-Uniform Random Variate Generation. Springer, New York;
 *               Kap. II.2 (Inversion), III.2 (diskrete Inversion, Suche), X.2 (geometrisch),
 *               IX (Chi-Quadrat über Gamma).
 *             Marsaglia, G., Tsang, W. W. (2000). A simple method for generating gamma variables.
 *               ACM Transactions on Mathematical Software 26(3), 363–372 (Verfahren, Quetsch-
 *               konstante 0.0331, Fall alpha < 1).
 *             Neumaier, A. (1974). Rundungsfehleranalyse einiger Verfahren zur Summation endlicher
 *               Summen. ZAMM 54(1), 39–51.
 *             Fenwick, P. M. (1994). A new data structure for cumulative frequency tables. Software:
 *               Practice and Experience 24(3), 327–336.
 * Konstanten: 0.0331 und 1/3 aus Marsaglia/Tsang (2000); sonst keine.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: Momente, KS- und Chi-Quadrat-Tests.
 */
#include "slc_gkx_internal.h"
#include "slc_gzu_rng.h"
#include "slk_gnu_la.h"

#include <stdlib.h>
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto POOL_L_MIN = 1;
static constexpr auto GAMMA_MT_DRITTEL = 1.0 / 3.0;
static constexpr auto GAMMA_MT_QUETSCH = 0.0331;
static constexpr auto GAMMA_ALPHA_MT_MIN = 1.0;


/* ── ganze Zahl in [0, n) (Lemire 2019, Alg. 5) ── */

static uint64_t mul128(uint64_t a, uint64_t b, uint64_t *lo)
{
    const uint64_t M = UINT64_C(0xffffffff);
    uint64_t a0 = a & M, a1 = a >> 32, b0 = b & M, b1 = b >> 32;
    uint64_t p00 = a0 * b0, p01 = a0 * b1, p10 = a1 * b0, p11 = a1 * b1;
    uint64_t mid = (p00 >> 32) + (p01 & M) + (p10 & M);
    *lo = (mid << 32) | (p00 & M);
    return p11 + (p01 >> 32) + (p10 >> 32) + (mid >> 32);
}

int64_t sl_rint(sl_rng *r, int64_t n)
{
    uint64_t s = (uint64_t) n, lo, hi;
    hi = mul128(sl_rng_next(r), s, &lo);
    if (lo < s) {
        uint64_t t = (UINT64_C(0) - s) % s;        /* 2^64 mod s */
        while (lo < t) hi = mul128(sl_rng_next(r), s, &lo);
    }
    return (int64_t) hi;
}

/* ── Gewichte ── */

/* kumulierte Summen nach Neumaier; cum[i] = w[0] + ... + w[i] */
static void cumsum_neumaier(int64_t n, const double *w, double *cum)
{
    slc_acc a;
    int64_t i;
    slc_acc_init(&a, 0.0);
    for (i = 0; i < n; i++) {
        slc_acc_add(&a, w[i]);
        cum[i] = slc_acc_val(&a);
    }
}

/* kleinster Index i mit cum[i] > target; sonst der letzte Index mit Gewicht > 0 */
static int64_t search_cum(int64_t n, const double *cum, const double *w, double target)
{
    int64_t lo = 0, hi = n;            /* Ergebnis in [lo, hi) */
    while (lo < hi) {
        int64_t mid = lo + (hi - lo) / 2;
        if (cum[mid] > target) hi = mid;
        else lo = mid + 1;
    }
    if (lo >= n) {                     /* Rundung u * total == total */
        lo = n - 1;
        while (lo > 0 && !(w[lo] > 0)) lo--;
    }
    return lo;
}

/* ── Fenwick-Baum (seit 1.7.0) ── */

typedef struct { int64_t n, top; slc_acc *t; } fenwick;

static int fw_init(fenwick *f, int64_t n, const double *w)
{
    int64_t i, p;
    f->n = n;
    f->t = (slc_acc *) calloc((size_t) n + 1, sizeof(slc_acc));
    if (f->t == NULL) return 0;
    for (f->top = 1; f->top * 2 <= n; f->top *= 2) {}
    for (i = 1; i <= n; i++) {                   /* Knoten i: Gewichte (i - lowbit(i), i] */
        slc_acc_add(&f->t[i], w[i - 1]);
        p = i + (i & -i);
        if (p <= n) slc_acc_add(&f->t[p], slc_acc_val(&f->t[i]));
    }
    return 1;
}

static double fw_total(const fenwick *f)
{
    slc_acc a;
    int64_t i;
    slc_acc_init(&a, 0.0);
    for (i = f->n; i > 0; i -= i & -i) slc_acc_add(&a, slc_acc_val(&f->t[i]));
    return slc_acc_val(&a);
}

static void fw_remove(fenwick *f, int64_t k, double wk)   /* k 0-basiert */
{
    int64_t i;
    for (i = k + 1; i <= f->n; i += i & -i) slc_acc_add(&f->t[i], -wk);
}

/* kleinster Index k (0-basiert) mit Teilsumme bis k > target; Gewicht 0 getroffen: nächstes positives danach, sonst
 * davor (wie search_cum: über das Ende hinaus das letzte positive) */
static int64_t fw_search(const fenwick *f, const double *w, double target)
{
    int64_t pos = 0, step, k;
    slc_acc pre, c;
    slc_acc_init(&pre, 0.0);
    for (step = f->top; step > 0; step /= 2) {
        if (pos + step > f->n) continue;
        c = pre;
        slc_acc_add(&c, slc_acc_val(&f->t[pos + step]));
        if (slc_acc_val(&c) <= target) { pos += step; pre = c; }
    }
    k = pos < f->n ? pos : f->n - 1;
    if (w[k] > 0) return k;
    for (int64_t j = k + 1; j < f->n; j++) if (w[j] > 0) return j;
    for (int64_t j = k - 1; j >= 0; j--) if (w[j] > 0) return j;
    return k;
}

int sl_sample(sl_ctx *cx, sl_rng *r, int64_t n, int64_t size, int replace,
              int64_t n_prob, const double *prob, int32_t *out)
{
    int64_t i, j;
    if (slc_pruef_len(cx, "sl_sample", "prob", n_prob, prob != NULL ? n : 0) != SL_OK) return cx->status;
    if (n < 0 || size < 0) return sl_fail(cx, SL_EARG, "sample: ungültige Größe");
    if (n > INT32_MAX) return sl_fail(cx, SL_EARG, "sample: Grundgesamtheit zu groß (höchstens 2^31 - 1)");
    if (size == 0) return SL_OK;
    if (n == 0) return sl_fail(cx, SL_EARG, "sample: leere Grundgesamtheit");
    if (!replace && size > n)
        return sl_fail(cx, SL_EARG, "sample: Stichprobe größer als die Grundgesamtheit (replace = FALSE)");

    if (prob == NULL) {
        if (replace || size == 1) {
            for (i = 0; i < size; i++) {
                out[i] = (int32_t) (1 + sl_rint(r, n));
                SL_POLL(cx, i);
            }
            return SL_OK;
        }
        {
            int32_t *perm = (int32_t *) malloc((size_t) n * sizeof(int32_t));
            if (perm == NULL) return sl_fail(cx, SL_ENOMEM, "sample: kein Speicher");
            for (i = 0; i < n; i++) perm[i] = (int32_t) (i + 1);
            for (i = 0; i < size; i++) {
                int32_t tmp;
                j = i + sl_rint(r, n - i);
                tmp = perm[i]; perm[i] = perm[j]; perm[j] = tmp;
                out[i] = perm[i];
                if ((((i) + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) { free(perm); return SL_EINTR; }
            }
            free(perm);
            return SL_OK;
        }
    }

    /* mit Gewichten */
    {
        int64_t npos = 0;
        double *cum, *w;
        for (i = 0; i < n; i++) {
            if (!(isfinite(prob[i]) && prob[i] >= 0)) return sl_fail(cx, SL_EARG, "sample: ungültige Gewichte");
            if (prob[i] > 0) npos++;
        }
        if (npos == 0) return sl_fail(cx, SL_EARG, "sample: ungültige Gewichte");
        if (!replace && size > npos)
            return sl_fail(cx, SL_EARG, "sample: zu wenige positive Gewichte für eine Stichprobe ohne Zurücklegen");
        if (!replace && size > 1) {
            /* seit 1.7.0 Fenwick-Baum: je Ziehung O(log n) */
            fenwick f;
            w = (double *) malloc((size_t) n * sizeof(double));
            if (w == NULL || !fw_init(&f, n, prob)) { free(w); return sl_fail(cx, SL_ENOMEM, "sample: kein Speicher"); }
            for (i = 0; i < n; i++) w[i] = prob[i];
            if (!isfinite(fw_total(&f))) { free(w); free(f.t); return sl_fail(cx, SL_EARG, "sample: Summe der Gewichte ist nicht endlich"); }
            for (i = 0; i < size; i++) {
                const double total = fw_total(&f);
                const int64_t k = fw_search(&f, w, sl_unif01(r) * total);
                out[i] = (int32_t) (k + 1);
                fw_remove(&f, k, w[k]);
                w[k] = 0.0;
                if ((((i) + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) { free(w); free(f.t); return SL_EINTR; }
            }
            free(w); free(f.t);
            return SL_OK;
        }
        cum = (double *) malloc((size_t) n * sizeof(double));
        w = (double *) malloc((size_t) n * sizeof(double));
        if (cum == NULL || w == NULL) { free(cum); free(w); return sl_fail(cx, SL_ENOMEM, "sample: kein Speicher"); }
        for (i = 0; i < n; i++) w[i] = prob[i];
        cumsum_neumaier(n, w, cum);
        /* seit 1.6.4: Summe der Gewichte endlich (bis 1.6.3 zog der Kern dann immer dasselbe Element) */
        if (!isfinite(cum[n - 1])) { free(cum); free(w); return sl_fail(cx, SL_EARG, "sample: Summe der Gewichte ist nicht endlich"); }
        for (i = 0; i < size; i++) {
            double total = cum[n - 1];
            int64_t k = search_cum(n, cum, w, sl_unif01(r) * total);
            out[i] = (int32_t) (k + 1);
            if (!replace && i + 1 < size) {
                w[k] = 0.0;
                cumsum_neumaier(n, w, cum);
            }
            if ((((i) + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) { free(cum); free(w); return SL_EINTR; }
        }
        free(cum);
        free(w);
        return SL_OK;
    }
}

/* ── stetige Verteilungen ── */

static void fill_nan_warn(sl_ctx *cx, int64_t n, double *out, const char *fn)
{
    int64_t i;
    for (i = 0; i < n; i++) out[i] = NAN;
    if (n > 0) sl_warn(cx, "%s: NaN erzeugt", fn);
}

/* Ränder seit 1.6.4 wie R's rnorm: mu NaN, sd nicht endlich oder < 0: NaN; mu = ±Inf (sd
 * endlich >= 0): mu ohne Ziehung (bis 1.6.3 NaN); sd = 0: mu (mit Vorzeichen der Null; bis 1.6.3 mu + 0 z), der Strom
 * zieht dabei wie bisher je Wert eine Zahl. */
int sl_rnorm(sl_ctx *cx, sl_rng *r, int64_t n, double mu, double sd, double *out)
{
    int64_t i;
    if (isnan(mu) || !isfinite(sd) || sd < 0) { fill_nan_warn(cx, n, out, "rnorm"); return SL_OK; }
    if (!isfinite(mu)) { for (i = 0; i < n; i++) out[i] = mu; return SL_OK; }
    if (sd == 0) {
        for (i = 0; i < n; i++) {
            (void) sl_unif01(r);
            out[i] = mu;
            SL_POLL(cx, i);
        }
        return SL_OK;
    }
    for (i = 0; i < n; i++) {
        out[i] = mu + sd * slc_qnorm_std(sl_unif01(r), 1);
        SL_POLL(cx, i);
    }
    return SL_OK;
}

int sl_rexp(sl_ctx *cx, sl_rng *r, int64_t n, double rate, double *out)
{
    int64_t i;
    if (!(rate > 0)) { fill_nan_warn(cx, n, out, "rexp"); return SL_OK; }
    for (i = 0; i < n; i++) {
        out[i] = -sl_log(sl_unif01(r)) / rate;
        SL_POLL(cx, i);
    }
    return SL_OK;
}

int sl_rgeom(sl_ctx *cx, sl_rng *r, int64_t n, double p, double *out)
{
    int64_t i;
    double lq;
    if (!(p > 0 && p <= 1)) { fill_nan_warn(cx, n, out, "rgeom"); return SL_OK; }
    lq = sl_log1p(-p);                     /* p = 1: -Inf, Ergebnis 0 */
    for (i = 0; i < n; i++) {
        double u = sl_unif01(r);
        out[i] = (p == 1) ? 0.0 : floor(sl_log(u) / lq);
        SL_POLL(cx, i);
    }
    return SL_OK;
}

/* Länderblöcke von bootstrap_pooled (seit 1.6.5; bis 1.6.4 je Zug ein Aufruf aus R, Python und
 * Julia): je Pfad Blöcke, bis nper Perioden gefüllt sind; je Block das Land (Gewichte cw), die Länge 1 + rgeom(1 / L)
 * und die Startzeile in dessen nr Zeilen, die Zeilen laufen zyklisch weiter. Die Länge des letzten Blocks wird auf die
 * fehlenden Perioden gekürzt (wie min(len, nper - t + 1) in R; in double, dann ganzzahlig). */
int sl_pooled_draw(sl_ctx *cx, sl_rng *r, int64_t nc, const int64_t *nr, int64_t n_cw, const double *cw, double L,
                   int64_t nper, int64_t n, int64_t cap_ctry, int32_t *ctry, int64_t cap_row, int32_t *row)
{
    int64_t i, j, t, s;
    int st;
    if (nc < 1 || nper < 0 || n < 0 || !(L >= POOL_L_MIN)) return sl_fail(cx, SL_EARG, "pooled_draw: ungültige Größe");
    if (slc_pruef_len(cx, "sl_pooled_draw", "cw", n_cw, nc) != SL_OK ||
        slc_pruef_prod(cx, "sl_pooled_draw", "ctry", nper, n, &s) != SL_OK ||
        slc_pruef_cap(cx, "sl_pooled_draw", "ctry", cap_ctry, s) != SL_OK ||
        slc_pruef_cap(cx, "sl_pooled_draw", "row", cap_row, s) != SL_OK)
        return cx->status;
    for (i = 0; i < nc; i++)
        if (nr[i] < 1 || nr[i] > INT32_MAX) return sl_fail(cx, SL_EARG, "pooled_draw: ungültige Zeilenzahl");
    for (i = 0; i < n; i++) {
        int32_t *pc = ctry + i * nper, *pr = row + i * nper;
        t = 0;
        while (t < nper) {
            int32_t ci, s0;
            double g, len, rest;
            int64_t take, m;
            st = sl_sample(cx, r, nc, 1, 0, n_cw, cw, &ci);
            if (st != SL_OK) return st;
            st = sl_rgeom(cx, r, 1, 1.0 / L, &g);
            if (st != SL_OK) return st;
            len = 1.0 + g;
            m = nr[ci - 1];
            st = sl_sample(cx, r, m, 1, 0, 0, NULL, &s0);
            if (st != SL_OK) return st;
            rest = (double) (nper - t);
            take = (int64_t) (len < rest ? len : rest);
            for (j = 0; j < take; j++) {
                pc[t + j] = ci;
                pr[t + j] = (int32_t) (((s0 - 1 + j) % m) + 1);
            }
            t += take;
        }
        SL_POLL(cx, i);
    }
    return SL_OK;
}

/* Marsaglia-Tsang für alpha >= 1 (Einheitsskala) */
static double gamma_mt(sl_rng *r, double alpha)
{
    const double d = alpha - GAMMA_MT_DRITTEL, c = 1.0 / sqrt(9.0 * d);
    for (;;) {
        double x, v, u;
        do {
            x = slc_qnorm_std(sl_unif01(r), 1);
            v = 1.0 + c * x;
        } while (v <= 0.0);
        v = v * v * v;
        u = sl_unif01(r);
        if (u < 1.0 - GAMMA_MT_QUETSCH * (x * x) * (x * x)) return d * v;
        if (sl_log(u) < 0.5 * x * x + d * (1.0 - v + sl_log(v))) return d * v;
    }
}

static double gamma_draw(sl_rng *r, double alpha)
{
    if (alpha >= GAMMA_ALPHA_MT_MIN) return gamma_mt(r, alpha);
    {
        double g = gamma_mt(r, alpha + 1.0);
        double u = sl_unif01(r);
        return g * sl_pow(u, 1.0 / alpha);
    }
}

/* Ränder seit 1.6.4 wie R's rgamma, ohne Ziehung: NaN-Parameter NaN; shape oder scale <= 0:
 * 0, wenn einer von beiden 0 ist, sonst NaN; shape oder scale = Inf: Inf (bis 1.6.3 überall NaN). */
static int gamma_edge(sl_ctx *cx, int64_t n, double shape, double scale, double *out, const char *fn)
{
    int64_t i;
    double v;
    if (isnan(shape) || isnan(scale)) { fill_nan_warn(cx, n, out, fn); return 1; }
    if (shape <= 0 || scale <= 0) {
        if (scale == 0 || shape == 0) v = 0.0;
        else { fill_nan_warn(cx, n, out, fn); return 1; }
    } else if (!isfinite(shape) || !isfinite(scale)) v = INFINITY;
    else return 0;
    for (i = 0; i < n; i++) out[i] = v;
    return 1;
}

int sl_rgamma(sl_ctx *cx, sl_rng *r, int64_t n, double shape, double scale, double *out)
{
    int64_t i;
    if (gamma_edge(cx, n, shape, scale, out, "rgamma")) return SL_OK;
    for (i = 0; i < n; i++) {
        out[i] = scale * gamma_draw(r, shape);
        SL_POLL(cx, i);
    }
    return SL_OK;
}

int sl_rchisq(sl_ctx *cx, sl_rng *r, int64_t n, double df, double *out)
{
    int64_t i;
    /* seit 1.6.4 wie R's rchisq: df nicht endlich oder < 0 NaN, df = 0 ergibt 0 ohne Ziehung (bis 1.6.3 NaN) */
    if (!isfinite(df) || df < 0) { fill_nan_warn(cx, n, out, "rchisq"); return SL_OK; }
    if (df == 0) { for (i = 0; i < n; i++) out[i] = 0.0; return SL_OK; }
    for (i = 0; i < n; i++) {
        out[i] = 2.0 * gamma_draw(r, 0.5 * df);
        SL_POLL(cx, i);
    }
    return SL_OK;
}
