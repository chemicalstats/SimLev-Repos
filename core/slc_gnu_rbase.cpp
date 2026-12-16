/* core/slc_gnu_rbase.cpp – Summen, Mittel, Varianz, Kumulationen, Zeilen- und Spaltensummen, Runden mit R-Regeln
 *                         (SimLev core)
 * Inhalt:     sl_r_sum, sl_r_prod, sl_r_mean, sl_r_mean_int, sl_r_var, sl_r_cumsum, sl_r_cumprod, sl_r_cummax,
 *             sl_r_cummin, sl_r_colsums, sl_r_colsums_idx, sl_r_rowsums, sl_r_rowsums_cols, sl_r_fround,
 *             sl_r_fprec, sl_r_round_vec, sl_fma_libm.
 * Verfahren:  Summen nach der Summenregel des Kerns (slk_gnu_la.h: Neumaier in double, Indexreihenfolge; ist
 *             die Summe nicht endlich, die einfache Summe), Mittel nach der Mittelregel (slc_mean_ix), Produkte in
 *             double in fester Reihenfolge (seit 1.7.0; bis 1.6.6 wie R in long double, ?sum, ?cumsum, ?colSums):
 *             - sum/prod: Summe bzw. Produkt der Elemente (narm: ohne NaN).
 *             - mean: m0 = S/n (S nicht endlich: Σ(x_i/n)), dann m0 + Σ(x_i − m0)/n.
 *             - var: Mittel wie mean, dann Σ(x_i − m)²/(n − 1).
 *             - fehlende Werte nach IEEE (ein Zustand; bis 1.6.6 NA vor NaN im Ergebnis).
 *             - cumsum/cumprod: laufende Summe bzw. Produkt; ab dem ersten fehlenden Wert fehlend (?cumsum: "An NA
 *               value in x causes the corresponding and following elements of the return value to be NA, as does
 *               integer overflow").
 *             - cummax/cummin: in double, ab dem ersten NaN wie cumsum.
 *             - colSums/colMeans je Spalte wie sum bzw. mean; rowSums/rowMeans mit einem Summenspeicher je
 *               Zeile, spaltenweise aufaddiert (Mittelregel mit spaltenweisem Korrekturdurchlauf); Mittel durch
 *               die Anzahl (bei narm je Zeile). Seit 1.6.3 colSums/colMeans auch über ausgewählte Zeilen
 *               (sl_r_colsums_idx, colMeans(x[idx, ]) ohne Kopie).
 *             - round/signif (seit 1.6.3 hier, vorher in der damaligen Datei slc_rbase_fmt.cpp): siehe den Block unten; signif
 *               rechnet den Exponenten mit der libm des Systems wie R.
 *             Leere Eingabe: mean ist 0/0 (NaN mit gesetztem Vorzeichenbit wie in R).
 * Quellen:    R-Hilfeseiten (R 4.3.3) wie oben; ISO/IEC 9899:1999 7.12 (math.h), Annex F;
 *             Intel 64 and IA-32 Architectures Software Developer's Manual, Vol. 1, Kap. 8 (x87).
 * Konstanten: DBL_MAX aus <float.h>; NA und NaN als Bitmuster (slc_gel_rbase.h).
 * long double: keines (seit 1.7.0).
 * Herkunft:           übersetzt aus R 4.3.3, src/main/summary.c, cum.c (handleNaN), array.c,
 *                     src/nmath/fround.c, fprec.c (seit 1.6.3 hier), über die Port-Funktionen
 *                     python/simlev/_r/rnum.py, base.py und julia/src/r/rnum.jl, base.jl
 * Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation
 *                     (laut Kopf der jeweiligen R-Quelle)
 * Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
 * Änderungen:         C++17 ohne R-Datenstrukturen, gemeinsamer Kern für R, Python und Julia (Kopien in
 *                     r/src/, python/src/core/, julia/deps/core/; core/dateien.tsv); seit 1.7.0 Summen- und
 *                     Mittelregel des Kerns statt long double.
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R).
 */
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_gnu_rbase.h"

#include <float.h>
#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto RB_FPREC_STELLEN_MAX = 1e9;


/* Summe bzw. Mittel (mean != 0) der Elemente get(0 … m-1) nach Summen- und Mittelregel (slk_gnu_la.h), bei
 * narm ohne NaN; Mittel durch die Anzahl der einbezogenen Elemente (keines: 0/0). */
template <class G> static double summe_mittel(int64_t m, G get, int narm, int mean)
{
    slc_acc a;
    int64_t i, cnt = 0;
    double s, mw, dn;
    slc_acc_init(&a, 0.0);
    for (i = 0; i < m; i++) {
        const double v = get(i);
        if (narm && isnan(v)) continue;
        slc_acc_add(&a, v);
        cnt++;
    }
    s = slc_acc_val(&a);
    if (!mean || isnan(s)) return s;
    dn = (double) cnt;
    if (isfinite(s)) {
        mw = s / dn;
    } else {
        slc_acc_init(&a, 0.0);
        for (i = 0; i < m; i++) { const double v = get(i); if (!(narm && isnan(v))) slc_acc_add(&a, v / dn); }
        mw = slc_acc_val(&a);
    }
    if (isfinite(mw)) {
        slc_acc_init(&a, 0.0);
        for (i = 0; i < m; i++) { const double v = get(i); if (!(narm && isnan(v))) slc_acc_add(&a, v - mw); }
        s = slc_acc_val(&a);
        if (isfinite(s)) mw += s / dn;
    }
    return mw;
}

double sl_r_sum(int64_t n, const double *x, int narm)
{
    return summe_mittel(n, [x](int64_t i) { return x[i]; }, narm, 0);
}

double sl_r_prod(int64_t n, const double *x, int narm)
{
    double s = 1.0;
    int64_t i;
    for (i = 0; i < n; i++)
        if (!narm || !isnan(x[i])) s *= x[i];
    return s;
}

double sl_r_mean(int64_t n, const double *x)
{
    return slc_mean_ix(n, x, NULL);
}

double sl_r_mean_int(int64_t n, const int64_t *x)
{
    slc_acc a;
    int64_t i;
    slc_acc_init(&a, 0.0);
    for (i = 0; i < n; i++) slc_acc_add(&a, (double) x[i]);   /* ganze Zahlen: Summe genau, ohne Korrekturschritt */
    return slc_acc_val(&a) / (double) n;
}

double sl_r_var(int64_t n, const double *x)
{
    double xm;
    if (n <= 1) return sl_na();
    xm = slc_mean_ix(n, x, NULL);
    return slc_cross_ix(n, x, xm, x, xm, NULL) / (double) (n - 1);
}

/* ab dem ersten fehlenden Wert: fehlend */
static void handle_nan(int64_t n, const double *x, double *out)
{
    int has_nan = 0;
    int64_t i;
    for (i = 0; i < n; i++) {
        if (!has_nan && isnan(x[i])) has_nan = 1;
        if (has_nan) out[i] = sl_na();
    }
}

void sl_r_cumsum(int64_t n, const double *x, double *out)
{
    slc_acc a;
    int64_t i;
    slc_acc_init(&a, 0.0);
    for (i = 0; i < n; i++) { slc_acc_add(&a, x[i]); out[i] = slc_acc_val(&a); }
    if (n > 0 && isnan(out[n - 1])) handle_nan(n, x, out);
}

void sl_r_cumprod(int64_t n, const double *x, double *out)
{
    double s = 1.0;
    int64_t i;
    for (i = 0; i < n; i++) { s *= x[i]; out[i] = s; }
    if (n > 0 && isnan(out[n - 1])) handle_nan(n, x, out);
}

static void cumext(int64_t n, const double *x, double *out, int max)
{
    double m = max ? -INFINITY : INFINITY;
    int64_t i;
    for (i = 0; i < n; i++) {
        if (isnan(x[i])) { handle_nan(n, x, out); return; }
        if (max ? !(m > x[i]) : !(m < x[i])) m = x[i];
        out[i] = m;
    }
}

void sl_r_cummax(int64_t n, const double *x, double *out) { cumext(n, x, out, 1); }
void sl_r_cummin(int64_t n, const double *x, double *out) { cumext(n, x, out, 0); }

void slc_r_colsums(int64_t nr, int64_t nc, const double *x, int narm, int mean, double *out)
{
    int64_t j;
    for (j = 0; j < nc; j++) {
        const double *c = x + j * nr;
        out[j] = summe_mittel(nr, [c](int64_t i) { return c[i]; }, narm, mean);
    }
}

/* colSums/colMeans der Zeilen idx einer Matrix (seit 1.6.3): wie sl_r_colsums auf der Matrix x[idx, ] (Zeilen in der
 * Reihenfolge von idx, Wiederholungen erlaubt), ohne sie zu bilden. Element (r, j) bei x[r rs + j cs] (spaltenweise
 * rs = 1, cs = nr; zeilenweise rs = nc, cs = 1). idx: m Zeilennummern ab base (0 oder 1). Je Spalte dieselben
 * Summanden in derselben Reihenfolge wie sl_r_colsums auf der Kopie (Summen- und Mittelregel): Bit für Bit gleich.
 * Rückgabe SL_OK, SL_EARG (Zeilennummer außerhalb, out unverändert). */
int slc_r_colsums_idx(int64_t nr, int64_t nc, const double *x, int64_t rs, int64_t cs, int64_t m, const int64_t *idx,
                     int64_t base, int narm, int mean, double *out)
{
    int64_t i, j;
    if (nr < 0 || nc < 0 || m < 0) return SL_EARG;
    /* seit 1.6.4: Vergleich ohne Subtraktion (bis 1.6.3 lief idx[i] - base bei idx = INT64_MIN ueber) */
    if (base < 0 || base > 1) return SL_EARG;
    for (i = 0; i < m; i++)
        if (idx[i] < base || idx[i] >= nr + base) return SL_EARG;
    for (j = 0; j < nc; j++) {
        const double *c = x + j * cs;
        out[j] = summe_mittel(m, [c, idx, base, rs](int64_t k) { return c[(idx[k] - base) * rs]; }, narm, mean);
    }
    return SL_OK;
}

/* Spalte j: cols[j] bzw. x + j nr. Je Zeile ein Summenspeicher (slc_acc), spaltenweise aufaddiert; Mittel nach der
 * Mittelregel (Korrekturschritt als zweiter spaltenweiser Durchlauf). */
static int rowsums_(int64_t nr, int64_t nc, const double *x, const double *const *cols, int narm, int mean,
                    double *out)
{
    slc_acc *acc;
    int64_t *cnt = NULL, i, j;
    int ueber = 0;
    const size_t nz = (size_t) (nr > 0 ? nr : 1);
    acc = (slc_acc *) calloc(nz, sizeof(slc_acc));
    cnt = (int64_t *) calloc(nz, sizeof(int64_t));
    if (acc == NULL || cnt == NULL) { free(acc); free(cnt); return SL_ENOMEM; }
#define RS_COL(j) (cols ? cols[j] : x + (j) * nr)
    for (i = 0; i < nr; i++) slc_acc_init(&acc[i], 0.0);
    for (j = 0; j < nc; j++) {
        const double *c = RS_COL(j);
        for (i = 0; i < nr; i++)
            if (!narm || !isnan(c[i])) { slc_acc_add(&acc[i], c[i]); cnt[i]++; }
    }
    for (i = 0; i < nr; i++) {
        out[i] = slc_acc_val(&acc[i]);
        if (mean && !isnan(out[i])) {
            if (isfinite(out[i])) out[i] /= (double) cnt[i];
            else ueber = 1;
        }
    }
    if (mean && ueber) {                       /* Summe nicht endlich: Mittel als Summe von x / n */
        for (i = 0; i < nr; i++) slc_acc_init(&acc[i], 0.0);
        for (j = 0; j < nc; j++) {
            const double *c = RS_COL(j);
            for (i = 0; i < nr; i++)
                if (isinf(out[i]) && (!narm || !isnan(c[i]))) slc_acc_add(&acc[i], c[i] / (double) cnt[i]);
        }
        for (i = 0; i < nr; i++) if (isinf(out[i])) out[i] = slc_acc_val(&acc[i]);
    }
    if (mean) {                                /* Korrekturschritt m0 + Σ(x − m0) / n */
        for (i = 0; i < nr; i++) slc_acc_init(&acc[i], 0.0);
        for (j = 0; j < nc; j++) {
            const double *c = RS_COL(j);
            for (i = 0; i < nr; i++)
                if (isfinite(out[i]) && (!narm || !isnan(c[i]))) slc_acc_add(&acc[i], c[i] - out[i]);
        }
        for (i = 0; i < nr; i++)
            if (isfinite(out[i])) {
                const double s = slc_acc_val(&acc[i]);
                if (isfinite(s)) out[i] += s / (double) cnt[i];
            }
    }
#undef RS_COL
    free(acc); free(cnt);
    return SL_OK;
}

int slc_r_rowsums(int64_t nr, int64_t nc, const double *x, int narm, int mean, double *out)
{
    return rowsums_(nr, nc, x, NULL, narm, mean, out);
}

int slc_r_rowsums_cols(int64_t nr, int64_t nc, const double *const *cols, int narm, int mean, double *out)
{
    return rowsums_(nr, nc, NULL, cols, narm, mean, out);
}

/* ── round / signif (seit 1.6.3 hier statt in slc_gfm_rbase_fmt.cpp; der Tarif, slk_sim_tariff.h, rundet damit) ──
 * round (fround, R >= 4.0.0): Kandidaten floor/ceil von x·10^d, der nähere gewinnt, bei Gleichstand der gerade;
 * signif (fprec): Runden auf d signifikante Stellen über 10^e mit Schutz vor Über- und Unterlauf; NA, wenn x oder d
 * NA ist, sonst NaN bei NaN (wie Math2 von R). Konstanten: log10(2) = 0.301029995663981195213738894724; DBL_DIG 15;
 * größter Zehnerexponent 308. Herkunft: R 4.3.3, src/nmath/fround.c, fprec.c über python/simlev/_r/fmt.py (fround,
 * fprec) und julia/src/r/_fmt_core.jl (bis 1.5.2). */
#define M_LOG10_2_ 0.301029995663981195213738894724
#define DBL_DIG_ 15
#define MAX10E_ 308

static double pow_di(double x, int n)
{
    double xn = 1.0;
    if (isnan(x)) return x;
    if (n != 0) {
        int neg;
        if (!isfinite(x)) return sl_pow(x, (double) n);
        neg = n < 0;
        if (neg) n = -n;
        for (;;) {
            if (n & 1) xn *= x;
            n >>= 1;
            if (n) x *= x;
            else break;
        }
        if (neg) xn = 1.0 / xn;
    }
    return xn;
}


static double logb_(double x)
{
    int e;
    (void) frexp(x, &e);
    return (double) (e - 1);
}

double sl_r_fround(double x, double digits)
{
    const double max_digits = 308 + 15;
    int dig;
    double sgn = 1.0, l10x, pow10, x10, i10, xd, xu, du, dd;
    if (isnan(x) || isnan(digits)) return x + digits;
    if (!isfinite(x)) return x;
    if (digits > max_digits || x == 0.0) return x;
    if (digits < -MAX10E_) return 0.0;
    if (digits == 0.0) return nearbyint(x);
    dig = (int) floor(digits + 0.5);
    if (x < 0.0) { sgn = -1.0; x = -x; }
    l10x = M_LOG10_2_ * (0.5 + logb_(x));
    if (l10x + dig > DBL_DIG_) return sgn * x;
    if (dig <= MAX10E_) {
        pow10 = pow_di(10.0, dig);
        x10 = x * pow10;
        i10 = floor(x10);
        xd = i10 / pow10;
        xu = ceil(x10) / pow10;
    } else {
        int e10 = dig - MAX10E_;
        double p10 = pow_di(10.0, e10);
        pow10 = pow_di(10.0, MAX10E_);
        x10 = (x * pow10) * p10;
        i10 = floor(x10);
        xd = i10 / pow10 / p10;
        xu = ceil(x10) / pow10 / p10;
    }
    du = xu - x;
    dd = x - xd;
    return sgn * ((du < dd || (fmod(i10, 2.0) == 1 && du == dd)) ? xu : xd);
}

double sl_r_fprec(double x, double digits)
{
    const int max_digits = 22;
    int dig, e10;
    double sgn = 1.0, l10;
    if (isnan(x) || isnan(digits)) return x + digits;
    if (!isfinite(x)) return x;
    if (!isfinite(digits)) {
        if (digits > 0.0) return x;
        digits = 1.0;
    }
    if (x == 0) return x;
    if (fabs(digits) > RB_FPREC_STELLEN_MAX) dig = digits > 0 ? max_digits + 1 : 1;
    else dig = (int) floor(fabs(digits) + 0.5) * (digits >= 0 ? 1 : -1);
    if (dig > max_digits) return x;
    if (dig < 1) dig = 1;
    if (x < 0.0) { sgn = -sgn; x = -x; }
    l10 = sl_libm_log10(x);
    e10 = (int) (dig - 1 - floor(l10));
    if (fabs(l10) < MAX10E_ - 2) {
        double p10 = 1.0, pow10;
        if (e10 > MAX10E_) {
            p10 = pow_di(10.0, e10 - MAX10E_);
            e10 = MAX10E_;
        }
        if (e10 > 0) {
            pow10 = pow_di(10.0, e10);
            return sgn * (nearbyint((x * pow10) * p10) / pow10) / p10;
        }
        pow10 = pow_di(10.0, -e10);
        return sgn * (nearbyint(x / pow10) * pow10);
    } else {
        int do_round = MAX10E_ - l10 >= pow_di(10.0, -dig);
        int e2 = dig + (e10 > 0 ? 1 : -1) * max_digits;
        double p10 = pow_di(10.0, e2), P10;
        x *= p10;
        P10 = pow_di(10.0, e10 - e2);
        x *= P10;
        if (do_round) x += 0.5;
        x = floor(x) / p10;
        return sgn * x / P10;
    }
}

void slc_r_round_vec(int kind, int64_t nx, const double *x, int64_t nd, const double *digits, double *out)
{
    int64_t i, n = nx > nd ? nx : nd;
    if (nx == 0 || nd == 0) return;
    for (i = 0; i < n; i++) {
        double a = x[i % nx], b = digits[i % nd];
        out[i] = kind ? sl_r_fprec(a, b) : sl_r_fround(a, b);
    }
}
double sl_fma_libm(double a, double b, double c) { return fma(a, b, c); }

/* ── Eingänge mit Längenprüfung ── */

int sl_r_colsums(sl_ctx *cx, int64_t nr, int64_t nc, int64_t n_x, const double *x, int narm, int mean, double *out)
{
    int64_t s;
    if (slc_pruef_prod(cx, "sl_r_colsums", "x", nr, nc, &s) != SL_OK || slc_pruef_len(cx, "sl_r_colsums", "x", n_x, s)
        != SL_OK)
        return cx->status;
    slc_r_colsums(nr, nc, x, narm, mean, out);
    return SL_OK;
}

int sl_r_rowsums(sl_ctx *cx, int64_t nr, int64_t nc, int64_t n_x, const double *x, int narm, int mean, double *out)
{
    int64_t s;
    if (slc_pruef_prod(cx, "sl_r_rowsums", "x", nr, nc, &s) != SL_OK || slc_pruef_len(cx, "sl_r_rowsums", "x", n_x, s)
        != SL_OK)
        return cx->status;
    if (slc_r_rowsums(nr, nc, x, narm, mean, out) != SL_OK) return sl_fail(cx, SL_ENOMEM, "rowSums: kein Speicher");
    return SL_OK;
}

/* Länge von x bei Schrittweiten rs, cs: (nr - 1) rs + (nc - 1) cs + 1, 0 bei nr = 0 oder nc = 0 (ohne Überlauf) */
int sl_r_colsums_idx(sl_ctx *cx, int64_t nr, int64_t nc, int64_t n_x, const double *x, int64_t rs, int64_t cs,
                     int64_t m, const int64_t *idx, int64_t base, int narm, int mean, double *out)
{
    static const char *fn = "sl_r_colsums_idx";
    int64_t a = 0, b = 0, s = 0;
    if (slc_pruef_prod(cx, fn, "x", nr, nc, &s) != SL_OK) return cx->status;
    if (nr > 0 && nc > 0) {
        if (slc_pruef_prod(cx, fn, "x", nr - 1, rs, &a) != SL_OK ||
            slc_pruef_prod(cx, fn, "x", nc - 1, cs, &b) != SL_OK)
            return cx->status;
        if (__builtin_add_overflow(a, b, &s) || __builtin_add_overflow(s, (int64_t) 1, &s))
            return sl_fail(cx, SL_EARG, "interner Fehler: %s: Länge von x nicht darstellbar", fn);
    }
    if (slc_pruef_len(cx, fn, "x", n_x, s) != SL_OK) return cx->status;
    if (slc_r_colsums_idx(nr, nc, x, rs, cs, m, idx, base, narm, mean, out) != SL_OK)
        return sl_fail(cx, SL_EARG, "interner Fehler: %s: Zeilennummer außerhalb oder base nicht 0/1", fn);
    return SL_OK;
}

int sl_r_rowsums_cols(sl_ctx *cx, int64_t nr, int64_t nc, int64_t n_cols, int64_t n_je_col, const double *const *cols,
                      int narm, int mean, double *out)
{
    if (slc_pruef_len(cx, "sl_r_rowsums_cols", "cols", n_cols, nc) != SL_OK) return cx->status;
    if (n_cols > 0 && slc_pruef_len(cx, "sl_r_rowsums_cols", "cols[j]", n_je_col, nr) != SL_OK) return cx->status;
    if (slc_r_rowsums_cols(nr, nc, cols, narm, mean, out) != SL_OK)
        return sl_fail(cx, SL_ENOMEM, "rowSums: kein Speicher");
    return SL_OK;
}

int sl_r_round_vec(sl_ctx *cx, int kind, int64_t nx, const double *x, int64_t nd, const double *digits,
                   int64_t cap_out, double *out)
{
    static const char *fn = "sl_r_round_vec";
    if (slc_pruef_bereich(cx, fn, "nx", (double) nx, nx >= 0, "[0, Inf)") != SL_OK ||
        slc_pruef_bereich(cx, fn, "nd", (double) nd, nd >= 0, "[0, Inf)") != SL_OK ||
        slc_pruef_cap(cx, fn, "out", cap_out, (nx == 0 || nd == 0) ? 0 : (nx > nd ? nx : nd)) != SL_OK)
        return cx->status;
    slc_r_round_vec(kind, nx, x, nd, digits, out);
    return SL_OK;
}
