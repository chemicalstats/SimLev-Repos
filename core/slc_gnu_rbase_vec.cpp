/* core/slc_gnu_rbase_vec.cpp – Einteilen, Folgen und Median mit R-Regeln (SimLev core, seit 1.6.0)
 * Verfahren:  - .bincode (cut): Bisektion über die aufsteigenden Grenzen; Intervalle rechts geschlossen (right) oder
 *               links geschlossen, include.lowest schließt das erste bzw. letzte Intervall; NA/NaN und Werte
 *               außerhalb ergeben NA (?cut, ?.bincode).
 *             - cut(x, breaks = k) mit einer Intervallzahl (seit 1.7.0): range(x, na.rm = TRUE), Grenzen über
 *               seq.int, äußere Grenzen um ein Tausendstel der Spannweite erweitert, bei Spannweite 0 um
 *               |min|/1000 (bzw. 1/1000) um den Wert (?cut).
 *             - seq.int(from, to, length.out = n): Schritt (to − from)/(n − 1), bei nicht endlicher Differenz über
 *               to/(n − 1) − from/(n − 1) mit Viertelung gegen Überlauf; erster und letzter Wert exakt (?seq).
 *             - seq.default (seit 1.7.0): from:to (Anzahl |to − from| + 1 + FLT_EPSILON abgeschnitten, Werte from ± i),
 *               seq(from, to, length.out = n) (gleiche Enden ergeben n-mal from; bei nicht endlicher Differenz
 *               Viertelung von from und to) und seq(from, to, by) für Doubles (Anzahl (to − from)/by + 1e-10
 *               abgeschnitten, Begrenzung auf to wie pmin/pmax) (?seq, ?Colon).
 *             - median.default: partielle Sortierung um die Mitte (sl_r_psort) und Mittel der beiden mittleren
 *               Werte wie mean() (kompensiert (Neumaier); ganzzahlige Eingaben über das ganzzahlige Mittel); NA ohne na.rm
 *               und leere Eingabe ergeben NA (?median).
 *             - utils::combn(n, k) (seit 1.7.0): alle k-Teilmengen von 1..n in lexikographischer Reihenfolge, eine je
 *               Spalte; die Anzahl wie R als ganze Zahl (über .Machine$integer.max nicht darstellbar, ?combn).
 * Quellen:    R-Hilfeseiten (R 4.3.3) ?cut, ?.bincode, ?seq, ?Colon, ?median, ?mean, ?combn.
 * Konstanten: FLT_EPSILON (2^-23) und 1e-10 wie R in seq_colon bzw. seq.default; 2^52 (R_XLEN_T_MAX).
 * Herkunft:           übersetzt aus R 4.3.3, src/library/base/R/cut.R, src/main/util.c (bincode), src/main/seq.c
 *                     (seq.int mit length.out, seq_colon), src/library/base/R/seq.R (seq.default) und
 *                     src/library/stats/R/median.R über die Port-Funktionen python/simlev/_r/stats_sort.py (_bincode,
 *                     seq_len_out, median, cut) und julia/src/r/stats_sort.jl (bis 1.5.2) bzw. die Nachbildungen in
 *                     python/simlev und julia/src (withdrawal, dependence, param_search; bis 1.6.6)
 * Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut Kopf der
 *                     jeweiligen R-Quelle)
 * Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
 * Änderungen:         C++ im gemeinsamen Teil von C und C++, ohne R-Datenstrukturen, gemeinsamer Kern für Python und
 *                     Julia (seit 1.7.0 auch in r/src/ übersetzt; R ruft die Funktionen nicht, es rechnet selbst).
 *                     Fehler von seq und cut als Rückgabecode, die Texte setzen die Sprachen.
 * Prüforakel: R 1.5.2 von SimLev (base::cut, .bincode, seq, stats::median; Gleichlauf vec_fuzz.R); seit 1.7.0 R 1.6.6
 *             (Gleichlauf folge_fuzz.R).
 */
#include "slc_gkx_internal.h"
#include "slc_gnu_rbase2.h"

#include <float.h>
#include <limits.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto RB_SEQ_EPS_FAKTOR = 100;




void sl_r_bincode(int64_t n, const double *x, int64_t nb, const double *b, int right, int include_lowest,
                  double *out)
{
    int64_t i, nb1 = nb - 1;
    int lft = !right;
    for (i = 0; i < n; i++) {
        double xi = x[i];
        int64_t lo = 0, hi = nb1;
        out[i] = SLR_NA;
        /* seit 1.6.5 wie R .bincode auch mit einer Grenze (include.lowest trifft sie; bis 1.6.4 dort NA);
         * ohne Grenze NA */
        if (isnan(xi) || nb1 < 0) continue;
        if (xi < b[lo] || b[hi] < xi || (xi == b[lft ? hi : lo] && !include_lowest)) continue;
        while (hi - lo >= 2) {
            int64_t mid = (hi + lo) / 2;
            if (xi > b[mid] || (lft && xi == b[mid])) lo = mid;
            else hi = mid;
        }
        out[i] = (double) (lo + 1);
    }
}

void sl_r_seq_len(double from, double to, int64_t n, double *out)
{
    int64_t i;
    if (n <= 0) return;
    out[0] = from;
    if (n > 1) out[n - 1] = to;
    if (n > 2) {
        double nint = (double) (n - 1), rby = to - from;
        if (isfinite(rby)) {
            rby = rby / nint;
            for (i = 1; i < n - 1; i++) out[i] = from + (double) i * rby;
        } else {
            double f4, b4;
            rby = to / nint - from / nint;
            f4 = from / 4.0;
            b4 = rby / 4.0;
            for (i = 1; i < n - 1; i++) out[i] = (f4 + (double) i * b4) * 4.0;
        }
    }
}

void sl_r_seq_out(double from, double to, int64_t n, double *out)
{
    int64_t i;
    double n1, del, f, t, by;
    if (n <= 0) return;
    if (n <= 2) {                                                     /* c(from, to)[seq_len(n)] */
        out[0] = from;
        if (n == 2) out[1] = to;
        return;
    }
    if (from == to) {                                                 /* rep.int(from, n) */
        for (i = 0; i < n; i++) out[i] = from;
        return;
    }
    n1 = (double) (n - 1);
    del = to - from;
    if (isfinite(del)) {
        by = del / n1;
        out[0] = from;
        for (i = 1; i < n - 1; i++) out[i] = from + (double) i * by;
        out[n - 1] = to;
    } else {                                                          /* from/4, to/4, dann mal 4 */
        f = from / 4;
        t = to / 4;
        by = (t - f) / n1;
        out[0] = f * 4;
        for (i = 1; i < n - 1; i++) out[i] = (f + (double) i * by) * 4;
        out[n - 1] = t * 4;
    }
}

int slc_r_seq_by(double from, double to, double by, int64_t *n, double *out)
{
    int64_t k, m;
    double del = to - from, nn, x;
    int fin;
    if (del == 0 && to == 0) { *n = 1; if (out) out[0] = to; return SL_SEQ_OK; }
    fin = isfinite(del);
    nn = fin ? del / by : to / by - from / by;
    if (!isfinite(nn)) {
        if (!isnan(by) && by == 0 && del == 0) { *n = 1; if (out) out[0] = from; return SL_SEQ_OK; }
        return SL_SEQ_UNGUELTIG;
    }
    if (nn < 0) return SL_SEQ_VORZEICHEN;
    if (nn > (double) INT_MAX) return SL_SEQ_KLEIN;
    if (fin && fabs(del) / (fabs(to) > fabs(from) ? fabs(to) : fabs(from)) < RB_SEQ_EPS_FAKTOR * DBL_EPSILON) {
        *n = 1;
        if (out) out[0] = from;
        return SL_SEQ_OK;
    }
    m = (int64_t) (nn + 1e-10);                                       /* as.integer(n + 1e-10) */
    *n = m + 1;
    if (out) {
        for (k = 0; k <= m; k++) {
            x = fin ? from + (double) k * by : (from / 4 + (double) k * (by / 4)) * 4;
            if (by > 0) out[k] = (to < x) ? to : x;                   /* pmin(x, to) */
            else out[k] = (to > x) ? to : x;                          /* pmax(x, to) */
        }
    }
    return SL_SEQ_OK;
}

int sl_r_cut_n(int64_t n, const double *x, int64_t nb, int right, int include_lowest, double *br, double *code,
               int *leer)
{
    int64_t i;
    int hat = 0;
    double lo = 0, hi = 0, dx, f, t;
    *leer = 0;
    for (i = 0; i < n; i++) {                                         /* range(x, na.rm = TRUE) wie rmin/rmax */
        if (isnan(x[i])) continue;
        if (!hat) { lo = hi = x[i]; hat = 1; continue; }
        if (x[i] < lo) lo = x[i];
        if (x[i] > hi) hi = x[i];
    }
    if (!hat) { *leer = 1; lo = INFINITY; hi = -INFINITY; }
    dx = hi - lo;
    if (isnan(dx)) return SL_CUT_BEDINGUNG;
    if (dx == 0) {
        dx = lo != 0 ? fabs(lo) : 1;
        f = lo - dx / 1000;
        t = hi + dx / 1000;
        if (!isfinite(f)) return SL_CUT_FROM;
        if (!isfinite(t)) return SL_CUT_TO;
        sl_r_seq_len(f, t, nb, br);
    } else {
        if (!isfinite(lo)) return SL_CUT_FROM;
        if (!isfinite(hi)) return SL_CUT_TO;
        sl_r_seq_len(lo, hi, nb, br);
        br[0] = lo - dx / 1000;
        br[nb - 1] = hi + dx / 1000;
    }
    for (i = 1; i < nb; i++)                                          /* anyDuplicated (Grenzen aufsteigend) */
        if (br[i] == br[i - 1]) return SL_CUT_DOPPELT;
    if (code) sl_r_bincode(n, x, nb, br, right, include_lowest, code);
    return SL_CUT_OK;
}

int sl_r_median(int64_t n, const double *x, int narm, int isint, double *res)
{
    int64_t i, m = 0, half, k[2];
    double *s;
    *res = SLR_NA;
    for (i = 0; i < n; i++)
        if (isnan(x[i]) && !narm) return 1;
    s = (double *) malloc((size_t) (n > 0 ? n : 1) * sizeof(double));
    if (!s) return SL_ENOMEM;
    for (i = 0; i < n; i++)
        if (!isnan(x[i])) s[m++] = x[i];
    if (m == 0) { free(s); return 1; }
    half = (m + 1) / 2;
    k[0] = half;
    k[1] = half + 1;
    if (sl_r_psort(m, s, m % 2 == 1 ? 1 : 2, k)) { free(s); return SL_ENOMEM; }
    if (m % 2 == 1) {
        *res = s[half - 1];
    } else if (isint) {
        int64_t p[2];
        p[0] = (int64_t) s[half - 1];
        p[1] = (int64_t) s[half];
        *res = sl_r_mean_int(2, p);
    } else {
        *res = sl_r_mean(2, s + half - 1);
    }
    free(s);
    return 0;
}

int64_t slc_r_combn(int n, int k, int32_t *out)
{
    unsigned __int128 c = 1;
    int64_t nc, col;
    int i, j;
    int32_t *a;
    if (n < 0 || k < 0 || k > n) return 0;
    for (i = 1; i <= k; i++) {                                  /* C(n, i) = C(n, i - 1) (n - i + 1) / i, exakt */
        c = c * (unsigned __int128) (n - i + 1) / (unsigned __int128) i;
        if (c > (unsigned __int128) INT_MAX) return -1;
    }
    nc = (int64_t) c;
    if (!out || k == 0) return nc;
    a = out;
    for (i = 0; i < k; i++) a[i] = i + 1;
    for (col = 1; col < nc; col++) {
        int32_t *p = out + (size_t) col * k, *q = p - k;
        memcpy(p, q, (size_t) k * sizeof *p);
        i = k - 1;
        while (i >= 0 && p[i] == n - k + i + 1) i--;
        p[i]++;
        for (j = i + 1; j < k; j++) p[j] = p[j - 1] + 1;
    }
    return nc;
}

/* ── Eingänge mit Längenprüfung ── */

/* Zähllauf ohne out, dann Prüfung des Platzes und der Lauf mit out (gleiche Rechnung, gleiche Werte) */
int sl_r_seq_by(sl_ctx *cx, double from, double to, double by, int64_t *n, int64_t cap_out, double *out, int *code)
{
    *code = slc_r_seq_by(from, to, by, n, NULL);
    if (out == NULL) return slc_pruef_len(cx, "sl_r_seq_by", "out", cap_out, 0);
    if (*code != SL_SEQ_OK) return SL_OK;
    if (slc_pruef_cap(cx, "sl_r_seq_by", "out", cap_out, *n) != SL_OK) return cx->status;
    *code = slc_r_seq_by(from, to, by, n, out);
    return SL_OK;
}

int sl_r_combn(sl_ctx *cx, int n, int k, int64_t cap_out, int32_t *out, int64_t *nc)
{
    int64_t s = 0;
    *nc = slc_r_combn(n, k, NULL);
    if (out == NULL) return slc_pruef_len(cx, "sl_r_combn", "out", cap_out, 0);
    if (*nc > 0 && slc_pruef_prod(cx, "sl_r_combn", "out", k, *nc, &s) != SL_OK) return cx->status;
    if (slc_pruef_cap(cx, "sl_r_combn", "out", cap_out, s) != SL_OK) return cx->status;
    if (*nc > 0) slc_r_combn(n, k, out);
    return SL_OK;
}
