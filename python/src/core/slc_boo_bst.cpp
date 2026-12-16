/* core/slc_boo_bst.cpp – Hilfsrechnungen des Bootstraps (SimLev core, seit 1.7.0; Schnittstelle slc_boo_bst.h)
 * Verfahren:  Rechenfolge der R-Rümpfe von SimLev 1.6.6 (frühere Datei bootstrap.R: .ess_design ab ess_per_boot, .fit_tail, die
 *             Zweige evt und tails von .prepare_method_info, .prepare_regime_info, .prepare_ms_info nach dem Fit) mit
 *             denselben Bausteinen: sl_r_quantile (Typ 7), sl_r_mean, sl_r_var, sl_r_sum, sl_r_median, sl_r_fround
 *             (round), sl_r_seq_out (seq), sl_gpd_fit (GPD-ML; Hosking, Wallis 1987 als Start), sl_lsfit (lm.fit),
 *             sl_logit_irls (glm binomial), sl_msgarch_stat (stationäre Verteilung), sl_rolling_vol(_days),
 *             sl_assign_regimes, sl_estimate_trans_mat. Randschätzung nach McNeil, Frey (2000) mit den Stufen
 *             GPD-ML ab 30, Momente ab 20, empirisch ab 5 Überschreitungen; AR-M und zeitvariable Übergänge der
 *             MS-GARCH-Verfahren nach Engle, Lilien, Robins (1987) und Diebold, Lee, Weinbach (1994).
 *             Binäre Operationen zweier Eingaben nach IEEE (ein Zustand fehlend); max/min/&& mit NA wie R.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz).
 * Prüfung:    tests/werkzeuge/gleichlauf/bst_fuzz.R gegen R 1.6.6, Katalog (bootstrap).
 */
#include "slc_boo_bst.h"
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"   /* slc_sum (seit 1.7.1) */
#include "slc_gla_linalg.h"
#include "slc_models.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"

#include <algorithm>
#include <limits.h>
#include <math.h>
#include <new>
#include <stdlib.h>
#include <string.h>
#include <vector>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto BST_TAIL_N = 30;
static constexpr auto BST_TAIL_N_MIN = 20;
static constexpr auto BST_TAIL_N_EMP = 5;
static constexpr auto BST_LSFIT_TOL = 1e-7;
static constexpr auto BST_LOGIT_MAXIT = 25;
static constexpr int64_t BST_POLL_WERTE = (int64_t) 1 << 22;   /* Abbruchpruefung je ~4 Mio. Schritte (einige ms) */
static constexpr auto BST_LOGIT_TOL = 1e-8;
static constexpr auto BST_POOL_N_MIN = 10;
static constexpr auto BST_AR_N_MIN = 30;
static constexpr auto BST_UEBERGANG_N_MIN = 50;
/* Hinweis „Regime kaum getrennt“ (seit 1.7.1): kleinstes Verhältnis der Volatilitäten zweier Regime (Start der Pfade,
   E[h_k | s = k] aus den Daten) unter 1,5. Eigene Festlegung, an einer Simulationsstudie mit bekannter Wahrheit
   gewählt: schwach getrennte Regime (wahres Verhältnis 1,26) unterschreiten sie in 75–90 % der Schätzungen, klar
   getrennte (Verhältnis um 2) bei 1250 Tagen in höchstens 12 %, ab 5000 Tagen in höchstens 1 %. */
static constexpr auto BST_TRENN_MIN = 1.5;
namespace {



typedef std::vector<double> vec;


/* max(a, b) und min(a, b) für Doubles wie R (fehlend, sobald ein Operand fehlt) */
inline double rmax2(double a, double b) { return (a != a || b != b) ? a + b : (b > a ? b : a); }
inline double rmin2(double a, double b) { return (a != a || b != b) ? a + b : (b < a ? b : a); }
/* pmax(x, c) bzw. pmin(x, c) mit fester Zahl c: NaN bleibt */
inline double pmax_c(double x, double c) { return x != x ? x : (x > c ? x : c); }

/* Warnungen eines Teilaufrufs ohne Zusammenfassen an den Kontext des Aufrufs (wie bis 1.6.6 je Aufruf der Sprache) */
void warn_take(sl_ctx *cx, const sl_ctx &t)
{
    for (int i = 0; i < t.n_warn && cx->n_warn < SL_WARN_MAX; ++i) {
        memcpy(cx->warn[cx->n_warn], t.warn[i], SL_WARN_LEN);
        cx->n_warn++;
    }
}

/* var(x) wie stats::var (n <= 1: NA) */
inline double var_(int64_t n, const double *x) { return sl_r_var(n, x); }

/* quantile(x, p, type = 7); NA/NaN in x: 1 (R: Fehler von quantile) */
int quant1(int64_t n, const double *x, double p, double *q)
{
    for (int64_t i = 0; i < n; i++) if (x[i] != x[i]) return 1;
    return sl_r_quantile(n, x, 1, &p, 7, q) == SL_OK ? 0 : -1;
}

/* Rumpf von .fit_tail; Rückgabe Status (SL_OK oder SL_ENOMEM) */
int fit_tail_(sl_ctx *cx, int64_t n, const double *br, double prob, int left, double *out, int *method, int64_t *ne,
              unsigned char *mask, int *code)
{
    double thr = 0.0, scale = 0.0, shape = 0.0;
    int have = 0, st;
    int64_t i, k = 0;
    *code = 0; *method = 0; *ne = 0;
    out[0] = out[1] = out[2] = SLR_NA;
    st = quant1(n, br, left ? prob : 1 - prob, &thr);
    if (st == 1) { *code = 1; return SL_OK; }
    if (st != 0) return sl_fail(cx, SL_ENOMEM, "fit_tail: kein Speicher");
    vec exc;
    try { exc.resize((size_t) (n > 0 ? n : 1)); } catch (...) { return sl_fail(cx, SL_ENOMEM, "fit_tail: kein Speicher"); }
    for (i = 0; i < n; i++) {
        const int m = left ? (br[i] < thr) : (br[i] > thr);
        mask[i] = (unsigned char) m;
        if (m) exc[(size_t) k++] = left ? thr - br[i] : br[i] - thr;
    }
    *ne = k;
    /* seit 1.7.0: weniger als 5 Überschreitungen -> Code 3 (die Sprachen brechen mit Rat ab; bis 1.6.6 Standardstufe
       scale = max(0.005, 2 sd), shape = 0.1 mit Warnung); ab 5 lauter gleiche Überschreitungen (Spannweite 0) -> Code 4
       ("nicht bestimmbar", wie die ML-Stufe; bis 1.6.6 still empirisch mit scale 1e-3) */
    if (k < BST_TAIL_N_EMP) { *code = 3; return SL_OK; }
    {
        int64_t a;
        for (a = 1; a < k; a++) if (exc[(size_t) a] != exc[0]) break;
        if (a == k) { *code = 4; return SL_OK; }
    }
    if (k >= BST_TAIL_N) {
        sl_ctx t;
        double sc = 0.0, sh = 0.0, ll = 0.0;
        int cg = 0;
        sl_ctx_init(&t);
        if (sl_gpd_fit(&t, k, exc.data(), 0, NULL, &sc, &sh, &ll, &cg) == SL_OK && isfinite(sc) && sc > 0 &&
            isfinite(sh)) {
            scale = sc; shape = sh; *method = 1; have = 1;
        }
    }
    if (!have && k >= BST_TAIL_N_MIN) {
        const double m = sl_r_mean(k, exc.data()), v = var_(k, exc.data());
        /* if (v > 0 && m > 0) mit R's &&: NA && FALSE = FALSE, sonst NA -> Fehler */
        const int a = (v != v) ? -1 : (v > 0), b = (m != m) ? -1 : (m > 0);
        int c;
        if (a == 0) c = 0;
        else if (a == 1) c = b;
        else c = (b == 0) ? 0 : -1;
        if (c < 0) { *code = 2; return SL_OK; }
        if (c) {
            const double ratio = (m * m) / v;
            shape = rmax2(-0.5, rmin2(1.0, 0.5 * (1 - ratio)));
            scale = rmax2(1e-3, m * (1 - shape));
            *method = 2; have = 1;
        }
    }
    if (!have) {
        scale = rmax2(1e-3, sqrt(var_(k, exc.data())));
        shape = 0.1; *method = 3;
    }
    out[0] = thr; out[1] = scale; out[2] = shape;
    return SL_OK;
}

/* lm.fit-Koeffizient j (0-basiert) von y ~ X (m x p); Fehler: NA (wie tryCatch in den Sprachen) */
double lsfit_coef(sl_ctx *cx, int64_t m, int p, const double *X, const double *y, int j)
{
    sl_ctx t;
    std::vector<double> coef((size_t) p), fit((size_t) (m > 0 ? m : 1));
    std::vector<int32_t> perm((size_t) p);
    int rank = 0;
    sl_ctx_init(&t);
    const int st = sl_lsfit(&t, m, p, (int64_t) m * p, X, m, y, 0, NULL, BST_LSFIT_TOL, 1, coef.data(), fit.data(), &rank,
                            perm.data());
    warn_take(cx, t);
    return st == SL_OK ? coef[(size_t) j] : SLR_NA;
}

/* glm(y ~ X, binomial)-Koeffizient j (0-basiert); Fehler: NA */
double logit_coef(sl_ctx *cx, int64_t m, int p, const double *X, const double *y, int j)
{
    sl_ctx t;
    std::vector<double> coef((size_t) p);
    int conv = 0;
    sl_ctx_init(&t);
    const int st = sl_logit_irls(&t, m, p, (int64_t) m * p, X, m, y, BST_LOGIT_MAXIT, BST_LOGIT_TOL, coef.data(), &conv);
    warn_take(cx, t);
    return st == SL_OK ? coef[(size_t) j] : SLR_NA;
}
}  // namespace
extern "C" {



int sl_bst_ess_alloc(sl_ctx *cx, int64_t m, const double *ess, int64_t n_group, const int32_t *group, double budget,
                     double *n_variants, double *weight_alloc, double *n_sims, double *total, double *weight,
                     int64_t *n_zero)
{
    int64_t i, j;
    *n_zero = 0;
    if (m < 1) return sl_fail(cx, SL_EARG, "interner Fehler: ess_alloc: m muss >= 1 sein");
    if (slc_pruef_len(cx, "sl_bst_ess_alloc", "group", n_group, group ? m : 0) != SL_OK) return cx->status;
    try {
        vec q((size_t) m), d((size_t) m), pos;
        std::vector<int64_t> o((size_t) m);
        int64_t arbeit = 0;                     /* Schritte seit der letzten Abbruchpruefung (beide Schleifen O(m^2)) */
        for (i = 0; i < m; i++) {
            double nv = 1.0;
            if (group) {
                int64_t c = 0;
                for (j = 0; j < m; j++) c += group[j] == group[i];
                nv = (double) c;
                if ((arbeit += m) >= BST_POLL_WERTE) { arbeit = 0; if (sl_interrupted(cx)) return SL_EINTR; }
                weight_alloc[i] = (1 / ess[i]) / nv;
            } else {
                weight_alloc[i] = 1 / ess[i];
            }
            n_variants[i] = nv;
        }
        const double sw = sl_r_sum(m, weight_alloc, 0);
        for (i = 0; i < m; i++) {
            q[(size_t) i] = (budget * weight_alloc[i]) / sw;
            n_sims[i] = pmax_c(sl_r_fround(q[(size_t) i], 0.0), 1.0);
        }
        while (sl_r_sum(m, n_sims, 0) > budget) {
            int64_t b = -1;
            for (i = 0; i < m; i++) if (n_sims[i] == n_sims[i] && (b < 0 || n_sims[i] > n_sims[b])) b = i;
            if (b < 0) break;
            n_sims[b] -= 1;
            if ((arbeit += 2 * m) >= BST_POLL_WERTE) { arbeit = 0; if (sl_interrupted(cx)) return SL_EINTR; }
        }
        const double miss = budget - sl_r_sum(m, n_sims, 0);
        if (miss > 0) {
            for (i = 0; i < m; i++) { d[(size_t) i] = -(q[(size_t) i] - n_sims[i]); o[(size_t) i] = i; }
            std::stable_sort(o.begin(), o.end(), [&d](int64_t a, int64_t b) { return d[(size_t) a] < d[(size_t) b]; });
            const int64_t nm = (int64_t) miss < m ? (int64_t) miss : m;
            for (i = 0; i < nm; i++) n_sims[o[(size_t) i]] += 1;
        }
        for (i = 0; i < m; i++) {
            if (n_sims[i] == 0) (*n_zero)++;
            total[i] = ess[i] * n_sims[i];
            if (total[i] > 0) pos.push_back(total[i]);
        }
        double target = SLR_NA;
        if (!pos.empty() && sl_r_median((int64_t) pos.size(), pos.data(), 0, 0, &target) == SL_ENOMEM)
            return sl_fail(cx, SL_ENOMEM, "ess_alloc: kein Speicher");
        for (i = 0; i < m; i++) weight[i] = total[i] > 0 ? target / total[i] : 0.0;
    } catch (...) {
        return sl_fail(cx, SL_ENOMEM, "ess_alloc: kein Speicher");
    }
    return SL_OK;
}

int sl_bst_fit_tail(sl_ctx *cx, int64_t n, const double *br, double prob, int left, int regel, int64_t cap_out,
                    double *out, int *method, int64_t *ne, unsigned char *mask, int *code)
{
    if (regel != 0) return sl_fail(cx, SL_EARG, "interner Fehler: fit_tail: regel muss 0 sein");
    if (!(prob >= 0 && prob <= 1)) return sl_fail(cx, SL_EARG, "interner Fehler: fit_tail: prob außerhalb [0, 1]");
    if (slc_pruef_cap(cx, "sl_bst_fit_tail", "out", cap_out, 3) != SL_OK) return cx->status;
    return fit_tail_(cx, n, br, prob, left, out, method, ne, mask, code);
}

int sl_bst_tail_info(sl_ctx *cx, int64_t n, const double *br, double prob, int art, int both, int regel,
                     int64_t cap_out_l, double *out_l, int64_t cap_out_r, double *out_r, int64_t cap_meth, int *meth,
                     int64_t cap_ne, int64_t *ne, unsigned char *mask_l, unsigned char *mask_r, unsigned char *bulk,
                     int *code, int *code_seite)
{
    static const char *fn = "sl_bst_tail_info";
    int64_t i, nb = 0;
    int st;
    *code = 0; *code_seite = 0;
    if (slc_pruef_cap(cx, fn, "out_l", cap_out_l, 3) != SL_OK ||
        slc_pruef_cap(cx, fn, "out_r", cap_out_r, 3) != SL_OK ||
        slc_pruef_cap(cx, fn, "meth", cap_meth, 2) != SL_OK || slc_pruef_cap(cx, fn, "ne", cap_ne, 2) != SL_OK)
        return cx->status;
    meth[0] = meth[1] = 0; ne[0] = ne[1] = 0;
    out_r[0] = out_r[1] = out_r[2] = SLR_NA;
    if (regel != 0) return sl_fail(cx, SL_EARG, "interner Fehler: tail_info: regel muss 0 sein");
    if (!(prob >= 0 && prob <= 1)) return sl_fail(cx, SL_EARG, "interner Fehler: tail_info: prob außerhalb [0, 1]");
    for (i = 0; i < n; i++) mask_r[i] = 0;
    if (art == 1) {
        if ((st = fit_tail_(cx, n, br, prob, 1, out_l, &meth[0], &ne[0], mask_l, code)) != SL_OK || *code) return st;
        if (both) {
            *code_seite = 1;
            if ((st = fit_tail_(cx, n, br, prob, 0, out_r, &meth[1], &ne[1], mask_r, code)) != SL_OK || *code) return st;
            *code_seite = 0;
        }
        for (i = 0; i < n; i++) {
            bulk[i] = (unsigned char) (br[i] >= out_l[0] && (!both || br[i] <= out_r[0]));
            nb += bulk[i];
        }
    } else if (art == 2) {
        double lt = 0.0, rt = 0.0;
        out_l[1] = out_l[2] = SLR_NA;
        st = quant1(n, br, prob, &lt);
        if (st == 1) { *code = 1; return SL_OK; }
        if (st == 0) {
            st = quant1(n, br, 1 - prob, &rt);
            if (st == 1) { *code = 1; *code_seite = 1; return SL_OK; }
        }
        if (st != 0) return sl_fail(cx, SL_ENOMEM, "tail_info: kein Speicher");
        out_l[0] = lt; out_r[0] = rt;
        for (i = 0; i < n; i++) {
            mask_l[i] = (unsigned char) (br[i] < lt);
            mask_r[i] = (unsigned char) (br[i] > rt);
            bulk[i] = (unsigned char) (br[i] >= lt && br[i] <= rt);
            nb += bulk[i];
        }
    } else {
        return sl_fail(cx, SL_EARG, "interner Fehler: tail_info: art muss 1 oder 2 sein");
    }
    if (nb == 0) for (i = 0; i < n; i++) bulk[i] = 1;
    return SL_OK;
}

int sl_bst_regime_info(sl_ctx *cx, int64_t n, const double *x, int64_t n_day, const double *day, double window, int K,
                       double *vol, int32_t *reg, int64_t cap_P, double *P)
{
    static const char *fn = "sl_bst_regime_info";
    int st;
    int64_t i, kk;
    if (n < 0) return sl_fail(cx, SL_EARG, "interner Fehler: regime_info: n");
    if (K < 1) return sl_fail(cx, SL_EARG, "mindestens zwei Schwellen");
    /* Fenster in Zeilen wird als int weitergegeben: hier nur der Bereich der Umwandlung (Werte <= 0 meldet
     * sl_rolling_vol) */
    if (day == NULL && slc_pruef_bereich(cx, fn, "window", window, window >= -2147483648.0 && window <= 2147483647.0,
                                         "[-2147483648, 2147483647]") != SL_OK)
        return cx->status;
    if (slc_pruef_len(cx, fn, "day", n_day, day ? n : 0) != SL_OK || slc_pruef_prod(cx, fn, "P", K, K, &kk) != SL_OK ||
        slc_pruef_cap(cx, fn, "P", cap_P, kk) != SL_OK)
        return cx->status;
    st = day ? sl_rolling_vol_days(cx, n, x, day, window, vol) : sl_rolling_vol(cx, n, x, (int) window, vol);
    if (st != SL_OK) return st;
    for (i = 0; i < n; i++)
        if (vol[i] != vol[i])
            return sl_fail(cx, SL_ENONFINITE, "Regime: Volatilität in Zeile %lld fehlt (Lücke in den Renditen)",
                           (long long) (i + 1));
    try {
        vec pr((size_t) K + 1), th((size_t) K + 1);
        sl_r_seq_out(0.0, 1.0, (int64_t) K + 1, pr.data());
        if (sl_r_quantile(n, vol, (int64_t) K + 1, pr.data(), 7, th.data()) != SL_OK)
            return sl_fail(cx, SL_ENOMEM, "regime_info: kein Speicher");
        th[(size_t) K] = th[(size_t) K] + 1e-10;
        if ((st = sl_assign_regimes(cx, n, vol, K + 1, th.data(), reg)) != SL_OK) return st;
    } catch (...) {
        return sl_fail(cx, SL_ENOMEM, "regime_info: kein Speicher");
    }
    return sl_estimate_trans_mat(cx, n, reg, K, 0.1, cap_P, P);
}

int sl_bst_ms_info(sl_ctx *cx, int64_t n, int K, const double *ex, int64_t n_reg, const int32_t *reg, int64_t n_s2,
                   const double *s2, const double *om, int64_t n_al, const double *al, int64_t n_be, const double *be,
                   int64_t n_ga, const double *ga, int64_t n_P, const double *P, int ar_gm, int tvtp, int unc_regel,
                   double *mu, double *phi, double *lam, double *unc, int64_t cap_delta, double *delta, double *z,
                   double *stat, int64_t *pool_n, int64_t cap_h0s, double *h0s, int64_t cap_kenn, double *kenn)
{
    static const char *fn = "sl_bst_ms_info";
    int64_t i, t, kk;
    int r, j;
    if (unc_regel != 0 && unc_regel != 1) return sl_fail(cx, SL_EARG, "interner Fehler: ms_info: unc_regel muss 0 oder 1 sein");
    if (n < 1 || K < 1) return sl_fail(cx, SL_EARG, "interner Fehler: ms_info: n oder K");
    if (slc_pruef_len(cx, fn, "reg", n_reg, n) != SL_OK || slc_pruef_len(cx, fn, "s2", n_s2, n) != SL_OK ||
        slc_pruef_len(cx, fn, "al", n_al, K) != SL_OK || slc_pruef_len(cx, fn, "be", n_be, K) != SL_OK ||
        slc_pruef_len(cx, fn, "ga", n_ga, K) != SL_OK || slc_pruef_prod(cx, fn, "P", K, K, &kk) != SL_OK ||
        slc_pruef_len(cx, fn, "P", n_P, kk) != SL_OK || slc_pruef_cap(cx, fn, "delta", cap_delta, kk) != SL_OK ||
        slc_pruef_cap(cx, fn, "h0s", cap_h0s, kk) != SL_OK || slc_pruef_cap(cx, fn, "kenn", cap_kenn, 3) != SL_OK)
        return cx->status;
    for (i = 0; i < n; i++)
        if (reg[i] < 1 || reg[i] > K) return sl_fail(cx, SL_EARG, "interner Fehler: ms_info: Regime außerhalb 1 ... %d", K);
    try {
        std::vector<std::vector<int64_t>> idx((size_t) K);
        for (i = 0; i < n; i++) idx[(size_t) reg[i] - 1].push_back(i);
        vec sig((size_t) n), lag((size_t) n), wk((size_t) n), wk2((size_t) n), X;
        const double mall = sl_r_mean(n, ex);
        vec pi((size_t) K), h0((size_t) K * K);
        slc_msgarch_stat(K, P, pi.data());
        const double sp = sl_r_sum(K, pi.data(), 0);
        for (r = 0; r < K; r++) stat[r] = pi[(size_t) r] / sp;
        /* seit 1.7.1: geglättete Regimewahrscheinlichkeiten xs und Varianzpfade h der Schätzung (sl_msgarch_smooth).
           Start der Pfade aus den Daten: h0s[j + K k] = sum_t xs[t, j] h[t, k] / sum_t xs[t, j], das Gegenstück zu
           E[h_k | s = j] auf den gefilterten Varianzpfaden (ohne Gewicht: Mittel von h[, k]). Bis 1.7.0 begann jeder Pfad
           im stationären Zustand des Modells (sl_msgarch_uncvar), der bei Persistenz nahe 1 beliebig groß wird. */
        vec xs((size_t) n * K), hh((size_t) n * K), w((size_t) K);
        {
            const int sst = sl_msgarch_smooth(cx, n, ex, K, om, n_al, al, n_be, be, n_ga, ga, n_P, P,
                                              (int64_t) xs.size(), xs.data(), (int64_t) hh.size(), hh.data());
            if (sst != SL_OK) return sst;
        }
        for (j = 0; j < K; j++) {
            slc_sum s = 0.0;
            for (i = 0; i < n; i++) s += xs[(size_t) i + (size_t) n * j];
            w[(size_t) j] = (double) s;
        }
        for (r = 0; r < K; r++) for (j = 0; j < K; j++) {
            slc_sum s = 0.0;
            const double *hk = hh.data() + (size_t) n * r, *xj = xs.data() + (size_t) n * j;
            if (w[(size_t) j] > 0.0) {
                for (i = 0; i < n; i++) s += xj[i] * hk[i];
                h0s[j + (size_t) K * r] = (double) s / w[(size_t) j];
            } else {
                for (i = 0; i < n; i++) s += hk[i];
                h0s[j + (size_t) K * r] = (double) s / (double) n;
            }
        }
        for (r = 0; r < K; r++) {
            const std::vector<int64_t> &ii = idx[(size_t) r];
            if (!ar_gm) {
                /* seit 1.7.1 (ms_garch): Regimemittel mit den geglätteten Wahrscheinlichkeiten gewichtet, danach alle um
                   dieselbe Größe verschoben, so dass sum_k stat_k mu_k das Stichprobenmittel ist (unten); bis 1.7.0 das
                   Mittel der Tage des Viterbi-Pfads (Pfadmittel wich um (pi - Viterbi-Anteil) (mu_2 - mu_1) ab) */
                if (w[(size_t) r] >= BST_POOL_N_MIN) {
                    slc_sum s = 0.0;
                    for (i = 0; i < n; i++) s += xs[(size_t) i + (size_t) n * r] * ex[i];
                    mu[r] = (double) s / w[(size_t) r];
                } else {
                    mu[r] = mall;
                }
            } else if ((int64_t) ii.size() >= BST_POOL_N_MIN) {
                for (size_t a = 0; a < ii.size(); a++) wk[a] = ex[ii[a]];
                mu[r] = sl_r_mean((int64_t) ii.size(), wk.data());
            } else {
                mu[r] = mall;
            }
            phi[r] = 0.0; lam[r] = 0.0;
        }
        if (!ar_gm) {
            slc_sum s = 0.0;
            for (r = 0; r < K; r++) s += stat[r] * mu[r];
            const double c = mall - (double) s;
            for (r = 0; r < K; r++) mu[r] = mu[r] + c;
        }
        /* Kennzahlen (seit 1.7.1): kenn[0] Stichprobenvarianz (Bezug der Warnung vor zu großer Pfadvolatilität),
           kenn[1] kleinstes Verhältnis der Regimevolatilitäten sqrt(max / min) über alle Paare der Diagonale von h0s,
           kenn[2] = 1, wenn es unter BST_TRENN_MIN liegt (Hinweis „Regime kaum getrennt“) */
        {
            double tr = INFINITY;
            for (r = 0; r < K; r++) for (j = r + 1; j < K; j++) {
                const double a = h0s[r + (size_t) K * r], b = h0s[j + (size_t) K * j];
                const double q = sqrt(a > b ? a / b : b / a);
                if (q < tr) tr = q;
            }
            kenn[0] = var_(n, ex);
            kenn[1] = tr;
            kenn[2] = tr < BST_TRENN_MIN ? 1.0 : 0.0;
        }
        for (i = 0; i < n; i++) sig[(size_t) i] = sqrt(pmax_c(s2[i], 1e-14));
        lag[0] = 0.0;
        for (i = 1; i < n; i++) lag[(size_t) i] = ex[i - 1];
        if (ar_gm) for (r = 0; r < K; r++) {
            const std::vector<int64_t> &ii = idx[(size_t) r];
            const int64_t m = (int64_t) ii.size();
            if (m < BST_AR_N_MIN) continue;
            X.assign((size_t) 2 * m, 1.0);
            for (int64_t a = 0; a < m; a++) { X[(size_t) m + a] = lag[(size_t) ii[a]]; wk[(size_t) a] = ex[ii[a]]; }
            const double b = lsfit_coef(cx, m, 2, X.data(), wk.data(), 1);
            if (isfinite(b)) phi[r] = rmax2(-0.5, rmin2(0.5, b));
            for (int64_t a = 0; a < m; a++) {
                const int64_t k = ii[a];
                X[(size_t) a] = sig[(size_t) k];
                wk2[(size_t) a] = (ex[k] - mu[r]) - (phi[r] * lag[(size_t) k]);
            }
            const double l = lsfit_coef(cx, m, 1, X.data(), wk2.data(), 0);
            if (isfinite(l)) lam[r] = rmax2(-5.0, rmin2(5.0, l));
            for (int64_t a = 0; a < m; a++) {
                const int64_t k = ii[a];
                wk2[(size_t) a] = (ex[k] - (phi[r] * lag[(size_t) k])) - (lam[r] * sig[(size_t) k]);
            }
            mu[r] = sl_r_mean(m, wk2.data());
        }
        /* seit 1.7.0 (unc_regel 1): Langfrist-Varianz je Regime aus dem geschätzten Modell mit parallelen Varianzpfaden,
           unc_r = E[h_r | s = r] (sl_msgarch_uncvar mit der stationären Verteilung); ohne stationäre Lösung je Regime
           die Stichprobenvarianz wie unten. Bis 1.6.6 (unc_regel 0) die Ein-Regime-Formel omega / (1 - Persistenz). */
        double vv = 0.0;
        const int stat_ok = unc_regel == 1 && slc_msgarch_uncvar(K, P, pi.data(), om, al, be, ga, h0.data(), &vv);
        for (r = 0; r < K && unc_regel == 1; r++) {
            if (stat_ok) { unc[r] = h0[(size_t) r + (size_t) K * r]; continue; }
            const std::vector<int64_t> &ii = idx[(size_t) r];
            if ((int64_t) ii.size() >= BST_POOL_N_MIN) {
                for (size_t q = 0; q < ii.size(); q++) wk[q] = ex[ii[q]];
                unc[r] = var_((int64_t) ii.size(), wk.data());
            } else {
                unc[r] = var_(n, ex);
            }
        }
        for (r = 0; r < K && unc_regel == 0; r++) {
            const double p = (al[r] + be[r]) + (ga[r] / 2);
            /* if (p < 0.9999 && om[r] > 0) mit R's &&; NA -> Fehler von if */
            const int a = (p != p) ? -1 : (p < 0.9999), b = (om[r] != om[r]) ? -1 : (om[r] > 0);
            int c;
            if (a == 0) c = 0;
            else if (a == 1) c = b;
            else c = (b == 0) ? 0 : -1;
            if (c < 0) return sl_fail(cx, SL_EARG, "interner Fehler: ms_info: Persistenz oder omega NA");
            if (c) {
                unc[r] = om[r] / (1 - p);
            } else {
                const std::vector<int64_t> &ii = idx[(size_t) r];
                if ((int64_t) ii.size() >= BST_POOL_N_MIN) {
                    for (size_t q = 0; q < ii.size(); q++) wk[q] = ex[ii[q]];
                    unc[r] = var_((int64_t) ii.size(), wk.data());
                } else {
                    unc[r] = var_(n, ex);
                }
            }
        }
        for (i = 0; i < (int64_t) K * K; i++) delta[i] = 0.0;
        if (tvtp) for (r = 0; r < K; r++) {
            std::vector<int64_t> from;
            for (t = 0; t + 1 < n; t++) if (reg[t] == r + 1) from.push_back(t);
            const int64_t m = (int64_t) from.size();
            if (m < BST_UEBERGANG_N_MIN) continue;
            X.assign((size_t) 2 * m, 1.0);
            for (int64_t a = 0; a < m; a++) X[(size_t) m + a] = ((s2[from[(size_t) a]]) / unc[r]) - 1;
            for (j = 0; j < K; j++) {
                if (j == r) continue;
                int64_t cnt = 0;
                for (int64_t a = 0; a < m; a++) cnt += reg[from[(size_t) a] + 1] == j + 1;
                if (cnt < 5) continue;
                for (int64_t a = 0; a < m; a++) wk[(size_t) a] = reg[from[(size_t) a] + 1] == j + 1 ? 1.0 : 0.0;
                const double d = logit_coef(cx, m, 2, X.data(), wk.data(), 1);
                if (isfinite(d)) delta[r + (size_t) K * j] = rmax2(-3.0, rmin2(3.0, d));
            }
        }
        for (i = 0; i < n; i++) {
            const int k = reg[i] - 1;
            const double cm = (mu[k] + (phi[k] * lag[(size_t) i])) + (lam[k] * sig[(size_t) i]);
            const double v = (ex[i] - cm) / sig[(size_t) i];
            z[i] = isfinite(v) ? v : 0.0;
        }
        for (r = 0; r < K; r++) {
            const std::vector<int64_t> &ii = idx[(size_t) r];
            pool_n[r] = (int64_t) ii.size() >= BST_POOL_N_MIN ? (int64_t) ii.size() : 0;
            if ((int64_t) ii.size() < BST_POOL_N_MIN) continue;
            const int64_t m = (int64_t) ii.size();
            for (int64_t a = 0; a < m; a++) wk[(size_t) a] = z[ii[(size_t) a]];
            const double s = sqrt(var_(m, wk.data()));
            if (isfinite(s) && s > 0) {
                const double mz = sl_r_mean(m, wk.data());
                for (int64_t a = 0; a < m; a++) z[ii[(size_t) a]] = (wk[(size_t) a] - mz) / s;
            }
        }
    } catch (...) {
        return sl_fail(cx, SL_ENOMEM, "ms_info: kein Speicher");
    }
    return SL_OK;
}
}  // extern "C"
