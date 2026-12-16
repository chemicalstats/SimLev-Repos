/* core/slc_gnu_num.h – Renditeformeln, Vergleich mit Toleranz, Schwelle „ohne Schwankung“ und Langfristkovarianz
 * (SimLev core, seit 1.7.0)
 * Zweck:      Eine Stelle für kleine Formeln, die bis 1.6.6 jede Sprache (R r/R/pz_sim.R und ent_sensitivity.R, Python
 *             simlev/_kon_util.py und _stu_sensitivity.py, Julia por_util.jl und sensitivity.jl) und mehrere Kerne
 *             (slk_sim_evaluate.h, slc_abh_cop.cpp, slc_abh_tcop.cpp, slk_por_research.h) je für sich rechneten. Die
 *             Sprachen rufen sie über die Rechenarten ind_sa_lrv, gnu_pow1m, gnu_cagr_q, gnu_log1mr2, gnu_geo_ret,
 *             gnu_geo_ann und gnu_near_eq (op 11 und 39); Kerne binden diese
 *             Kopfdatei ein. Alle Funktionen static inline, ohne Speicher aus dem Kern (Arbeitsfelder vom
 *             Aufrufer), eigener SimLev-Code, Regeln von SimLev 1.6.6.
 * Formeln:    sl_cagr_q(q, T)      q^(1/T) - 1 als expm1(log(q) / T) (q >= 0, T endlich und != 0), sonst R's ^;
 *             sl_pow1m(x, e)       (1 + x)^e - 1 als expm1(log1p(x) e) (x >= -1, e endlich und != 0), sonst R's ^;
 *             sl_log1mr2(r)        log(1 - r^2): log1p(-r^2) für r^2 < 1/2, sonst log((1 - r)(1 + r)) mit R's log
 *                                  (negatives Argument: R's NaN; *nan zählt es für die Warnung „NaNs produced“);
 *             sl_geo_ret(n, x, w)  prod(1 + x) - 1 als expm1(sum(log1p(x))) (kein NA/NaN, alle x >= -1), Summen
 *                                  kompensiert (sl_r_sum), Produkte in double (sl_r_prod), w: n Plätze;
 *             sl_geo_ann(n, x, T, w)  prod(1 + x)^(1/T) - 1 als expm1(sum(log1p(x)) / T) (wie beide oben);
 *             sl_near_eq3(a, b, tol)  |a - b| <= tol max(1, |a|, |b|) dreiwertig wie R (1, 0, -1 = NA bei NA/NaN,
 *                                  Inf - Inf oder tol max(...) NaN); sl_near_eq: nur 1 zählt (NA wie falsch);
 *             sl_num_lrv(n, a, b, L, w)  sum(a b) + sum_{l=1..trunc(L), l < n} (1 - l/(L+1)) (sum(a_{t} b_{t-l}) +
 *                                  sum(b_t a_{t-l})) (Bartlett-Gewichte wie .sa_lrv bis 1.6.6), Summen über sl_r_sum auf
 *                                  dem Arbeitsfeld w (n Plätze), die Summe über die Verzögerungen nach der
 *                                  Summenregel (slc_acc), Produkte nach IEEE.
 * Kennzahlen: sl_num_tail_mean(n, x, p, w, *code)  mean(x[x >= quantile(x, p)]) mit quantile Typ 7 (sl_r_quantile) und
 *                                  sl_r_mean der Auswahl in Indexfolge (seit 1.7.0); n = 0: mean(numeric(0)); *code 1 =
 *                                  NA/NaN in x, 2 = p außerhalb [0, 1] (R: Fehler von quantile; Wert dann NaN), p mit
 *                                  R's Toleranz 100 eps auf [0, 1] begrenzt; w: n Plätze;
 *             sl_num_cvar_hist(n, r, alpha, w, *code)  .cvar_hist: tail_mean von -r zu 1 - alpha; w: 2 n Plätze;
 *             sl_num_cdar_hist(n, r, alpha, w, *code)  .cdar_hist: D = (cummax(C) - C)[-1] mit C = c(0, cumsum(r))
 *                                  (sl_r_cumsum kompensiert, sl_r_cummax), tail_mean von D zu 1 - alpha; w: 3 n + 2
 *                                  Plätze (Portfolio-Kennzahlen, CPCV; por_cvar_hist, por_cdar_hist, por_opt_summary, por_cpcv_metrics, por_cpcv_summary).
 * Schwelle:   SL_SD_FLACH (1e-10 je Periode): Standardabweichung, bis zu der eine Reihe als „ohne Schwankung“ gilt
 *             (Sharpe- und Sortino-Kennzahl, .of_drop_flat, Volatilität in .opt_summary; seit 1.7.0 alle
 *             Sharpe-Funktionen und die eine Prüfung sl_num_flach / sl_num_flach_kurse für Reihen ohne Schwankung:
 *             ind_flach, Meldung k.flach in core/meldungen.tsv).
 * Auswertung (seit 1.7.0 eine Stelle für simulation() (core/slk_sim_evaluate.h) und result_analysis()
 *             (core/slc_aus_da.cpp); bis 1.6.6 rechnete jede der beiden Auswertungen sie für sich):
 *             sl_num_sd_eff(n, x, sd)   Streuung im Rundungsrauschen gilt als 0: sd <= 16 sqrt(n) eps (1 + max|x|) -> 0,
 *                                  sonst sd (nicht positive und NaN unverändert); x ohne NaN;
 *             sl_num_sharpe(m, sd, ppy) (m ppy) / (sd sqrt(ppy)) (Sharpe- und Sortino-Quotient);
 *             sl_num_downside(n, ex, w) sqrt(mean(min(ex, 0)^2)) über die Werte ohne NaN, 0 ohne negativen Wert (NaN
 *                                  zählt wie R's length(ex[ex < 0]) mit); w: n Plätze;
 *             sl_num_ulcer(n, dd, aus, w)  sqrt(mean(dd^2)) über die Zeilen mit aus[i] == 0 (aus NULL: alle), Quadrate
 *                                  ohne NaN; w: n Plätze;
 *             sl_num_dd1(rm, v)    Drawdown (rm - v) / rm (rm > 0, sonst 0; rm fehlend: fehlend);
 *             sl_num_dd_laeufe(n, v, rm, st, en)  Läufe mit v < rm (unter dem Hoch), Anfang und Ende 0-basiert
 *                                  (st == NULL: nur zählen);
 *             sl_num_moments(n, x, mean, sd, excess, ...)  Schiefe und Kurtosis wie calculate_skewness/_kurtosis
 *                                  (Summanden (d d) d und (d d)(d d), sl_r_sum, R's ^ für sd^3 und sd^4; logisches NA
 *                                  bei n < 3 bzw. < 4 oder sd == 0); w: 2 n Plätze.
 * Längen:     sl_num_lrv, sl_num_ulcer und sl_num_dd_laeufe sind die Eingänge mit Kontext und Längenprüfung (Ergebnis
 *             über den letzten Zeiger, Rückgabe Status): n_b = n; n_aus = n (aus NULL: 0); n_rm = n, cap_st und
 *             cap_en >= Zahl der Läufe (NULL: 0). Der Kern ruft die inneren Fassungen slc_num_* ohne Prüfung.
 * Prüforakel: R 1.6.6 von SimLev (Gleichlauf: prec_fuzz.R, st_fuzz.R, pbo_fuzz.R, pf_fuzz.R, sim_fuzz.R, metric_fuzz.R,
 *             da_fuzz.R, Katalog).
 */
#ifndef SLC_GNU_NUM_H
#define SLC_GNU_NUM_H

#include <math.h>
#include <stdint.h>

#include "slc_gkx_ctx.h"
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto NUM_SD_EPS_FAKTOR = 16.0;
static constexpr auto NUM_QUANTIL_EPS_FAKTOR = 100.0;   /* Toleranz von p auf [0, 1] in sl_num_tail_mean: 100 eps */


#define SL_SD_FLACH 1e-10

static inline double sl_cagr_q(double q, double yrs)
{
    return (q >= 0 && isfinite(yrs) && yrs != 0) ? sl_expm1(sl_log(q) / yrs) : sl_r_pow1(q, 1 / yrs) - 1;
}

static inline double sl_pow1m(double x, double e)
{
    return (x >= -1 && isfinite(e) && e != 0) ? sl_expm1(sl_log1p(x) * e) : sl_r_pow1(1 + x, e) - 1;
}

static inline double sl_log1mr2_n(double r, int64_t *nan)
{
    double a, y;
    if (r * r < 0.5) return sl_log1p(-(r * r));
    a = (1 - r) * (1 + r);
    y = sl_r_log1(a);
    if (nan && y != y && a == a) (*nan)++;
    return y;
}
static inline double sl_log1mr2(double r) { return sl_log1mr2_n(r, NULL); }

static inline int sl_geo_ok(int64_t n, const double *x)
{
    int64_t i;
    for (i = 0; i < n; i++) if (x[i] != x[i]) return 0;
    for (i = 0; i < n; i++) if (!(x[i] >= -1)) return 0;
    return 1;
}
static inline double sl_geo_ret(int64_t n, const double *x, double *w)
{
    int64_t i;
    if (sl_geo_ok(n, x)) {
        sl_r_math1(SL_R_LOG1P, n, x, w);
        return sl_expm1(sl_r_sum(n, w, 0));
    }
    for (i = 0; i < n; i++) w[i] = 1 + x[i];
    return sl_r_prod(n, w, 0) - 1;
}
static inline double sl_geo_ann(int64_t n, const double *x, double yrs, double *w)
{
    int64_t i;
    if (sl_geo_ok(n, x) && isfinite(yrs) && yrs != 0) {
        sl_r_math1(SL_R_LOG1P, n, x, w);
        return sl_expm1(sl_r_sum(n, w, 0) / yrs);
    }
    for (i = 0; i < n; i++) w[i] = 1 + x[i];
    return sl_r_pow1(sl_r_prod(n, w, 0), 1 / yrs) - 1;
}

static inline int sl_near_eq3(double a, double b, double tol)
{
    double d, s, t;
    if (a != a || b != b || tol != tol) return -1;
    d = fabs(a - b);
    if (d != d) return -1;
    s = fabs(a) > fabs(b) ? fabs(a) : fabs(b);
    if (!(s > 1.0)) s = 1.0;
    t = tol * s;
    if (t != t) return -1;
    return d <= t;
}
static inline int sl_near_eq(double a, double b, double tol) { return sl_near_eq3(a, b, tol) == 1; }

static inline double slc_num_lrv(int64_t n, const double *a, const double *b, double L, double *w)
{
    int64_t i, l, nl;
    double s1, s2, g, t;
    slc_acc s;
    for (i = 0; i < n; i++) w[i] = a[i] * b[i];
    slc_acc_init(&s, sl_r_sum(n, w, 0));
    nl = (L >= 1.0 && n > 1) ? (L >= (double) (n - 1) ? n - 1 : (int64_t) L) : 0;
    for (l = 1; l <= nl; l++) {
        for (i = 0; i < n - l; i++) w[i] = a[l + i] * b[i];
        s1 = sl_r_sum(n - l, w, 0);
        for (i = 0; i < n - l; i++) w[i] = b[l + i] * a[i];
        s2 = sl_r_sum(n - l, w, 0);
        g = 1 - (double) l / (L + 1);
        t = s1 + s2;
        t = g * t;
        slc_acc_add(&s, t);
    }
    return slc_acc_val(&s);
}

static inline double sl_num_tail_mean(int64_t n, const double *x, double p, double *w, int *code)
{
    const double eps = NUM_QUANTIL_EPS_FAKTOR * 2.220446049250313e-16;
    double v;
    int64_t i, m = 0;
    *code = 0;
    for (i = 0; i < n; i++) if (x[i] != x[i]) { *code = 1; return SLR_NAN; }
    if (p == p && (p < -eps || p > 1 + eps)) { *code = 2; return SLR_NAN; }
    if (n == 0) return sl_r_mean(0, w);
    if (p != p) return SLR_NA;                                   /* quantile NA: x[x >= NA] nur NA, Mittel NA */
    if (p < 0) p = 0;
    if (p > 1) p = 1;
    if (sl_r_quantile(n, x, 1, &p, 7, &v) != 0) { *code = 3; return SLR_NAN; }
    for (i = 0; i < n; i++) if (x[i] >= v) w[m++] = x[i];
    return sl_r_mean(m, w);
}
static inline double sl_num_cvar_hist(int64_t n, const double *r, double alpha, double *w, int *code)
{
    int64_t i;
    for (i = 0; i < n; i++) w[i] = -r[i];
    return sl_num_tail_mean(n, w, 1 - alpha, w + n, code);
}
static inline double sl_num_cdar_hist(int64_t n, const double *r, double alpha, double *w, int *code)
{
    double *C = w, *M = w + n + 1, *D = w + 2 * n + 2;
    int64_t i;
    C[0] = 0.0;
    sl_r_cumsum(n, r, C + 1);
    sl_r_cummax(n + 1, C, M);
    for (i = 0; i < n; i++) D[i] = M[i + 1] - C[i + 1];
    return sl_num_tail_mean(n, D, 1 - alpha, C, code);
}

/* ── Reihe ohne Schwankung: eine Prüfung für alle Funktionen (seit 1.7.0) ──
 * sl_num_flach(n, x): 1, wenn die Standardabweichung (Teiler n - 1, sl_r_var) der n endlichen Werte x höchstens
 * SL_SD_FLACH ist (ganz konstante Reihe, Geldmarkt mit festem Zins); weniger als zwei Werte: 0 (nicht beurteilbar,
 * andere Prüfungen der Aufrufer). sl_num_flach_kurse(n, x, w): dieselbe Prüfung auf den einfachen Renditen
 * x[t] / x[s] - 1 aufeinanderfolgender endlicher Werte (s < t, dazwischen nur nicht endliche); w: n Plätze. */
static inline int sl_num_flach(int64_t n, const double *x)
{
    if (n < 2) return 0;
    const double v = sl_r_var(n, x);
    return v == v && sqrt(v > 0 ? v : 0.0) <= SL_SD_FLACH;
}
static inline int sl_num_flach_kurse(int64_t n, const double *x, double *w)
{
    int64_t i, k = 0, s = -1;
    for (i = 0; i < n; i++) {
        if (!isfinite(x[i])) continue;
        if (s >= 0) w[k++] = x[i] / x[s] - 1;
        s = i;
    }
    for (i = 0; i < k; i++) if (!isfinite(w[i])) return 0;
    return sl_num_flach(k, w);
}

/* ── Kennzahlen der Auswertung (simulation() und result_analysis()) ── */
static inline double sl_num_sd_eff(int64_t n, const double *x, double sd)
{
    double mx = 0.0, a;
    int64_t i;
    if (!(sd > 0)) return sd;
    for (i = 0; i < n; i++) {
        a = fabs(x[i]);
        if (a > mx) mx = a;
    }
    return sd <= NUM_SD_EPS_FAKTOR * sqrt((double) n) * 2.220446049250313e-16 * (1.0 + mx) ? 0.0 : sd;
}
static inline double sl_num_sharpe(double m, double sd, double ppy) { return (m * ppy) / (sd * sqrt(ppy)); }
static inline double sl_num_downside(int64_t n, const double *ex, double *w)
{
    int64_t i, nd = 0, m = 0;
    double p, q;
    for (i = 0; i < n; i++) if (ex[i] != ex[i] || ex[i] < 0) nd++;
    if (nd == 0) return 0.0;
    for (i = 0; i < n; i++) {
        p = ex[i] != ex[i] ? ex[i] : (0.0 < ex[i] ? 0.0 : ex[i]);
        q = p * p;
        if (q == q) w[m++] = q;
    }
    return sqrt(sl_r_mean(m, w));
}
static inline double slc_num_ulcer(int64_t n, const double *dd, const int32_t *aus, double *w)
{
    int64_t i, m = 0;
    double q;
    for (i = 0; i < n; i++) {
        if (aus && aus[i] != 0) continue;
        q = dd[i] * dd[i];
        if (q == q) w[m++] = q;
    }
    return sqrt(sl_r_mean(m, w));
}
static inline double sl_num_dd1(double rm, double v)
{
    double t;
    if (rm != rm) return SLR_NA;
    if (!(rm > 0)) return 0.0;
    t = rm - v;
    return t / rm;
}
static inline int64_t slc_num_dd_laeufe(int64_t n, const double *v, const double *rm, int64_t *st, int64_t *en)
{
    int64_t i, k = 0;
    int in = 0;
    for (i = 0; i < n; i++) {
        if (v[i] < rm[i]) {
            if (!in) { if (st) st[k] = i; in = 1; }
        } else if (in) {
            if (en) en[k] = i - 1;
            k++;
            in = 0;
        }
    }
    if (in) { if (en) en[k] = n - 1; k++; }
    return k;
}
static inline void sl_num_moments(int64_t n, const double *x, double mean, double sd, int excess, double *skew,
                                  int *skew_lgl, double *kurt, int *kurt_lgl, double *w)
{
    double *d3 = w, *d4 = w + n, d, q, nf = (double) n, k, nm1;
    int64_t i;
    *skew_lgl = n < 3 || sd == 0;
    *kurt_lgl = n < 4 || sd == 0;
    *skew = *kurt = SLR_NA;
    if (*skew_lgl && *kurt_lgl) return;
    for (i = 0; i < n; i++) {
        d = x[i] - mean;
        q = d * d;
        d3[i] = q * d;
        d4[i] = q * q;
    }
    if (!*skew_lgl) *skew = (nf / ((nf - 1) * (nf - 2))) * sl_r_sum(n, d3, 0) / sl_r_pow1(sd, 3.0);
    if (!*kurt_lgl) {
        k = (nf * (nf + 1)) / ((nf - 1) * (nf - 2) * (nf - 3)) * sl_r_sum(n, d4, 0) / sl_r_pow1(sd, 4.0);
        nm1 = nf - 1;
        if (excess) k = k - (3 * (nm1 * nm1)) / ((nf - 2) * (nf - 3));
        *kurt = k;
    }
}

/* ── Eingänge mit Längenprüfung (die inneren Fassungen slc_num_* oben rechnen ohne Prüfung) ── */

static inline int sl_num_lrv(sl_ctx *cx, int64_t n, const double *a, int64_t n_b, const double *b, double L, double *w,
                             double *res)
{
    if (slc_pruef_len(cx, "sl_num_lrv", "b", n_b, n) != SL_OK) return cx->status;
    *res = slc_num_lrv(n, a, b, L, w);
    return SL_OK;
}
static inline int sl_num_ulcer(sl_ctx *cx, int64_t n, const double *dd, int64_t n_aus, const int32_t *aus, double *w,
                               double *res)
{
    if (slc_pruef_len(cx, "sl_num_ulcer", "aus", n_aus, aus != NULL ? n : 0) != SL_OK) return cx->status;
    *res = slc_num_ulcer(n, dd, aus, w);
    return SL_OK;
}
/* Zähllauf ohne st und en, dann Prüfung des Platzes (st, en NULL: 0) */
static inline int sl_num_dd_laeufe(sl_ctx *cx, int64_t n, const double *v, int64_t n_rm, const double *rm,
                                   int64_t cap_st, int64_t *st, int64_t cap_en, int64_t *en, int64_t *k)
{
    if (slc_pruef_len(cx, "sl_num_dd_laeufe", "rm", n_rm, n) != SL_OK) return cx->status;
    *k = slc_num_dd_laeufe(n, v, rm, NULL, NULL);
    if ((st == NULL && slc_pruef_len(cx, "sl_num_dd_laeufe", "st", cap_st, 0) != SL_OK) ||
        slc_pruef_cap(cx, "sl_num_dd_laeufe", "st", cap_st, st != NULL ? *k : 0) != SL_OK ||
        (en == NULL && slc_pruef_len(cx, "sl_num_dd_laeufe", "en", cap_en, 0) != SL_OK) ||
        slc_pruef_cap(cx, "sl_num_dd_laeufe", "en", cap_en, en != NULL ? *k : 0) != SL_OK)
        return cx->status;
    if (st != NULL || en != NULL) *k = slc_num_dd_laeufe(n, v, rm, st, en);
    return SL_OK;
}

#endif
