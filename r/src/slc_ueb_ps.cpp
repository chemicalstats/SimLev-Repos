/* core/slc_ueb_ps.cpp – Parametersuche (SimLev core, seit 1.7.0; Schnittstelle slc_ueb_ps.h)
 * Verfahren:  Rechenfolge der R-Rümpfe von SimLev 1.6.6 (frühere Datei param_search.R: .ps_levels, .ps_map, die Ziehung von
 *             .ps_design, .ps_neighbours) mit denselben Bausteinen: sl_r_seq_by und sl_r_seq_out (seq.default),
 *             sl_r_fround (round), libm exp/log, sl_sample und sl_runif (Strom des Aufrufers), sl_r_rank (rank),
 *             sl_r_dist1 (dist, euklidisch, seit 1.7.0 je Zeile ohne volle Matrix), stabile Teilsortierung (die ersten
 *             k von order). Seit 1.7.0 regel 1 von sl_ps_map: ganzzahlige Dimensionen gleichmäßig. Rasternachbarn über
 *             Zellen und Versätze bzw. paarweise wie R 1.6.6 (gleiche Mengen, aufsteigend).
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz).
 * Prüfung:    tests/werkzeuge/gleichlauf/ps_fuzz.R gegen R 1.6.6, Katalog (forschung).
 */
#include "slc_ueb_ps.h"
#include "slc_gkx_internal.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"

#include <algorithm>
#include <float.h>
#include <math.h>
#include <new>
#include <stdlib.h>
#include <string.h>
#include <unordered_set>
#include <vector>
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto PS_SEQ_EPS_FAKTOR = 100;
static constexpr auto PS_GITTER_MIN_LOG2 = 20;
static constexpr auto PS_ZELLE_HALB = 0.5;


namespace {

/* Schlüssel für unique() auf Doubles: -0 wie +0, fehlende Werte eine Klasse (bis 1.6.6 NA und NaN je eine) */
uint64_t ukey(double x)
{
    uint64_t b;
    if (x != x) return SL_NA_BITS;
    if (x == 0) x = 0.0;
    memcpy(&b, &x, sizeof b);
    return b;
}

/* x %% y von R für Doubles (Rest mit dem Vorzeichen des Teilers) */
double rmod(double x, double y)
{
    double r = fmod(x, y);
    if (r != 0 && ((r < 0) != (y < 0))) r += y;
    return r;
}

/* Typ des Ergebnisses von base::seq.default (R 4.3) für ganzzahlig getypte Argumente: 1 = integer */
int seq_rint(double from, double to, double by, int64_t n, int kind, int typ)
{
    const int fi = (typ & 1) != 0, ti = (typ & 2) != 0, bi = (typ & 4) != 0;
    if (kind == 1) {
        const double del = to - from;
        if (del == 0 && to == 0) return ti;
        const double mx = fabs(to) > fabs(from) ? fabs(to) : fabs(from);
        if (isfinite(del) && fabs(del) / mx < PS_SEQ_EPS_FAKTOR * DBL_EPSILON) return fi;
        (void) by;
        return fi && ti && bi;
    }
    const int intdel = fi && ti;
    if (n > 2) {
        if (from == to) return fi;
        const double n1 = (double) (n - 1);
        return intdel && rmod(from, n1) == rmod(to, n1);
    }
    return fi && ti;
}

}  // namespace

extern "C" {

int sl_ps_levels(sl_ctx *cx, double lower, double upper, double step, int64_t n, int kind, int integer, int typ,
                 int regel, int64_t cap_out, double *out, int64_t *nout, int *rint)
{
    int64_t cnt = 0, i, k;
    if (regel != 0) return sl_fail(cx, SL_EARG, "interner Fehler: ps_levels: regel %d", regel);
    if (kind < 1 || kind > 3 || (kind != 1 && n < 1)) return sl_fail(cx, SL_EARG, "interner Fehler: ps_levels: Art");
    if (kind == 1) {
        if (slc_r_seq_by(lower, upper, step, &cnt, NULL) != SL_SEQ_OK)
            return sl_fail(cx, SL_EARG, "interner Fehler: ps_levels: seq");
    } else {
        cnt = n;
    }
    /* Platz: ohne out keiner, sonst mindestens die Länge vor unique (Zähllauf oben) */
    if (out == NULL ? slc_pruef_len(cx, "sl_ps_levels", "out", cap_out, 0) != SL_OK
                    : slc_pruef_cap(cx, "sl_ps_levels", "out", cap_out, cnt) != SL_OK)
        return cx->status;
    *rint = (kind == 2 || integer) ? 0 : seq_rint(lower, upper, step, n, kind, typ);
    if (out == NULL) { *nout = cnt; return SL_OK; }
    if (kind == 1) slc_r_seq_by(lower, upper, step, &cnt, out);
    else if (kind == 2) {
        sl_r_seq_out(sl_log(lower), sl_log(upper), cnt, out);
        for (i = 0; i < cnt; i++) out[i] = sl_exp(out[i]);
    } else {
        sl_r_seq_out(lower, upper, cnt, out);
    }
    if (integer) for (i = 0; i < cnt; i++) out[i] = sl_r_fround(out[i], 0.0);
    /* aufsteigende Werte (der übliche Fall): gleiche Werte stehen nebeneinander, unique behält den ersten */
    int auf = 1;
    for (i = 1; i < cnt && auf; i++) auf = out[i - 1] <= out[i];
    if (auf) {
        for (i = 1, k = cnt > 0 ? 1 : 0; i < cnt; i++) if (out[i] != out[k - 1]) out[k++] = out[i];
        *nout = k;
        return SL_OK;
    }
    try {
        std::unordered_set<uint64_t> seen;
        seen.reserve((size_t) cnt);
        for (i = 0, k = 0; i < cnt; i++) {
            SL_POLL(cx, i);
            if (seen.insert(ukey(out[i])).second) out[k++] = out[i];
        }
        *nout = k;
    } catch (...) {
        return sl_fail(cx, SL_ENOMEM, "ps_levels: kein Speicher");
    }
    return SL_OK;
}

int sl_ps_map(sl_ctx *cx, int64_t m, const double *u, int kind, int64_t L, double lower, double upper, int integer,
              int regel, double *out)
{
    int64_t i;
    if (slc_pruef_bereich(cx, "sl_ps_map", "m", (double) m, m >= 0, "[0, Inf)") != SL_OK) return cx->status;
    if (regel != 0 && regel != 1) return sl_fail(cx, SL_EARG, "interner Fehler: ps_map: regel %d", regel);
    if (regel == 1 && integer && (kind == 1 || kind == 2)) {
        /* seit 1.7.0: ganze Zahlen a = round(lower) .. b = round(upper) gleichmäßig (linear: a + floor(u (b - a + 1)),
         * höchstens b); log: log-gleichverteilt über die vollen Zellen [a - 0.5, b + 0.5] (untere Zelle bei a < 1 ab
         * lower) und gerundet, begrenzt auf [a, b]. Bis 1.6.6 bekamen die Randwerte nur eine halbe Zelle. */
        const double a = sl_r_fround(lower, 0.0), b = sl_r_fround(upper, 0.0);
        if (kind == 1) {
            const double nw = b - a + 1;
            for (i = 0; i < m; i++) {
                const double t = a + floor(u[i] * nw);
                out[i] = t > b ? b : t;
            }
        } else {
            const double lo = a - PS_ZELLE_HALB > 0 ? a - PS_ZELLE_HALB : lower, hi = b + PS_ZELLE_HALB;
            const double ll = sl_log(lo), lh = sl_log(hi);
            for (i = 0; i < m; i++) {
                const double t = sl_r_fround(sl_exp(ll + u[i] * (lh - ll)), 0.0);
                out[i] = t < a ? a : t > b ? b : t;
            }
        }
        return SL_OK;
    }
    if (kind == 0) {
        if (L < 1) return sl_fail(cx, SL_EARG, "interner Fehler: ps_map: L");
        const double dl = (double) L;
        for (i = 0; i < m; i++) {
            const double t = floor(u[i] * dl) + 1.0;
            out[i] = t > dl ? dl : t;                                    /* pmin(length(d), floor(u L) + 1) */
        }
        return SL_OK;
    }
    if (kind == 1) {
        const double sp = upper - lower;
        for (i = 0; i < m; i++) out[i] = lower + u[i] * sp;
    } else if (kind == 2) {
        const double ll = sl_log(lower), lh = sl_log(upper);
        for (i = 0; i < m; i++) out[i] = sl_exp(ll + u[i] * (lh - ll));
    } else {
        return sl_fail(cx, SL_EARG, "interner Fehler: ps_map: Art");
    }
    if (integer) for (i = 0; i < m; i++) out[i] = sl_r_fround(out[i], 0.0);
    return SL_OK;
}

int sl_ps_lhs(sl_ctx *cx, sl_rng *rs, int64_t m, int p, int lhs, int64_t cap_U, double *U)
{
    int st;
    int64_t mp;
    if (m < 0 || p < 0) return sl_fail(cx, SL_EARG, "interner Fehler: ps_lhs: Abmessungen");
    /* Ziehungen ohne Zurücklegen als 32-Bit-Positionen (sl_sample) */
    if (slc_pruef_bereich(cx, "sl_ps_lhs", "m", (double) m, m <= INT32_MAX, "[0, 2147483647]") != SL_OK)
        return cx->status;
    if (slc_pruef_prod(cx, "sl_ps_lhs", "U", m, p, &mp) != SL_OK ||
        slc_pruef_cap(cx, "sl_ps_lhs", "U", cap_U, mp) != SL_OK)
        return cx->status;
    try {
        std::vector<int32_t> s(lhs ? (size_t) m : 0);
        std::vector<double> r(lhs ? (size_t) m : 0);
        const double dm = (double) m;
        for (int j = 0; j < p; j++) {
            double *col = U + (int64_t) j * m;
            if (lhs) {
                if ((st = sl_sample(cx, rs, m, m, 0, 0, NULL, s.data())) != SL_OK) return st;
                if ((st = sl_runif(cx, rs, m, 0.0, 1.0, r.data())) != SL_OK) return st;
                for (int64_t i = 0; i < m; i++) col[i] = ((double) s[(size_t) i] - r[(size_t) i]) / dm;
            } else if ((st = sl_runif(cx, rs, m, 0.0, 1.0, col)) != SL_OK) {
                return st;
            }
        }
    } catch (...) {
        return sl_fail(cx, SL_ENOMEM, "ps_lhs: kein Speicher");
    }
    return SL_OK;
}

/* Rechnung der Rasternachbarn (idx NULL: nur ptr); Eingang mit Längenprüfung: sl_ps_neighbours_grid */
static int nb_grid_lauf(sl_ctx *cx, int64_t n, int d, const int32_t *L, const int64_t *nl, double radius, int64_t *ptr,
                        int32_t *idx)
{
    int64_t i, r;
    int j;
    if (n < 0 || d < 1 || !(radius >= 0)) return sl_fail(cx, SL_EARG, "interner Fehler: ps_neighbours_grid: Argumente");
    ptr[0] = 0;
    if (n == 0) return SL_OK;
    try {
        std::vector<unsigned char> ok((size_t) n, 1);
        for (i = 0; i < n; i++)
            for (j = 0; j < d; j++) {
                if (L[(int64_t) j * n + i] > nl[j]) return sl_fail(cx, SL_EARG, "interner Fehler: ps_neighbours_grid: Argumente");
                if (L[(int64_t) j * n + i] <= 0) { ok[(size_t) i] = 0; break; }
            }
        double prodnl = 1.0;
        for (j = 0; j < d; j++) prodnl *= (double) nl[j];
        const int box = sl_r_pow1(2 * radius + 1, (double) d) <= (double) n && prodnl <= 4503599627370496.0;
        std::vector<int32_t> acc;
        if (box) {
            /* Zellnummer je Zeile mit allen Stufen, Zeilen je Zelle aufsteigend (stabil sortiert) */
            const int64_t rr = (int64_t) radius;
            std::vector<double> mult((size_t) d);
            mult[0] = 1.0;
            for (j = 1; j < d; j++) mult[(size_t) j] = mult[(size_t) j - 1] * (double) nl[j - 1];
            std::vector<double> lin((size_t) n, -1.0);
            std::vector<int64_t> oi;
            for (i = 0; i < n; i++) {
                if (!ok[(size_t) i]) continue;
                double v = 0;
                for (j = 0; j < d; j++) v += (double) (L[(int64_t) j * n + i] - 1) * mult[(size_t) j];
                lin[(size_t) i] = v;
                oi.push_back(i);
            }
            std::stable_sort(oi.begin(), oi.end(), [&](int64_t a, int64_t b) { return lin[(size_t) a] < lin[(size_t) b]; });
            std::vector<double> ls(oi.size());
            for (size_t t = 0; t < oi.size(); t++) ls[t] = lin[(size_t) oi[t]];
            /* bei nicht zu vielen Zellen eine Tabelle Zelle -> erste Stelle in ls (sonst binäre Suche) */
            const double tmax = (double) (4 * n > (INT64_C(1) << PS_GITTER_MIN_LOG2) ? 4 * n : (INT64_C(1) << PS_GITTER_MIN_LOG2));
            std::vector<int64_t> cs;
            if (prodnl <= tmax) {
                cs.assign((size_t) prodnl + 1, 0);
                for (size_t t = 0; t < ls.size(); t++) cs[(size_t) ls[t] + 1]++;
                for (size_t c = 1; c < cs.size(); c++) cs[c] += cs[c - 1];
            }
            const int64_t w = 2 * rr + 1;
            int64_t noff = 1;
            for (j = 0; j < d; j++) noff *= w;
            for (i = 0; i < n; i++) {
                SL_POLL(cx, i);
                acc.clear();
                int64_t cnt = 0;
                if (ok[(size_t) i]) {
                    for (int64_t o = 0; o < noff; o++) {
                        int64_t t = o;
                        int inb = 1;
                        double key = 0;
                        for (j = 0; j < d; j++) {
                            const int64_t l = (int64_t) L[(int64_t) j * n + i] + (t % w - rr);
                            t /= w;
                            if (l < 1 || l > nl[j]) { inb = 0; break; }
                            key += (double) (l - 1) * mult[(size_t) j];
                        }
                        if (!inb) continue;
                        size_t a, b;
                        if (!cs.empty()) { a = (size_t) cs[(size_t) key]; b = (size_t) cs[(size_t) key + 1]; }
                        else {
                            a = (size_t) (std::lower_bound(ls.begin(), ls.end(), key) - ls.begin());
                            for (b = a; b < ls.size() && ls[b] == key; b++) {}
                        }
                        if (idx) for (size_t q = a; q < b; q++) acc.push_back((int32_t) (oi[q] + 1));
                        cnt += (int64_t) (b - a);
                    }
                    if (idx) std::sort(acc.begin(), acc.end());
                }
                ptr[i + 1] = ptr[i] + cnt;
                if (idx) std::copy(acc.begin(), acc.end(), idx + ptr[i]);
            }
        } else {
            for (i = 0; i < n; i++) {
                SL_POLL(cx, i);
                acc.clear();
                if (ok[(size_t) i])
                    for (r = 0; r < n; r++) {
                        if (!ok[(size_t) r]) continue;
                        int hit = 1;
                        for (j = 0; j < d && hit; j++)
                            hit = fabs((double) L[(int64_t) j * n + r] - (double) L[(int64_t) j * n + i]) <= radius;
                        if (hit) acc.push_back((int32_t) (r + 1));
                    }
                ptr[i + 1] = ptr[i] + (int64_t) acc.size();
                if (idx) std::copy(acc.begin(), acc.end(), idx + ptr[i]);
            }
        }
    } catch (...) {
        return sl_fail(cx, SL_ENOMEM, "ps_neighbours_grid: kein Speicher");
    }
    return SL_OK;
}

/* Zähllauf ohne idx (nur ptr), dann Prüfung des Platzes von idx und Lauf mit idx (gleiche Rechnung, gleiche Werte) */
int sl_ps_neighbours_grid(sl_ctx *cx, int64_t n, int d, int64_t n_L, const int32_t *L, int64_t n_nl, const int64_t *nl,
                          double radius, int64_t cap_ptr, int64_t *ptr, int64_t cap_idx, int32_t *idx)
{
    static const char *fn = "sl_ps_neighbours_grid";
    int64_t s;
    int st;
    if (slc_pruef_prod(cx, fn, "L", n, d, &s) != SL_OK || slc_pruef_len(cx, fn, "L", n_L, s) != SL_OK ||
        slc_pruef_len(cx, fn, "nl", n_nl, d) != SL_OK ||
        slc_pruef_cap(cx, fn, "ptr", cap_ptr, n < INT64_MAX ? n + 1 : INT64_MAX) != SL_OK ||
        (idx == NULL && slc_pruef_len(cx, fn, "idx", cap_idx, 0) != SL_OK) ||
        /* Nachbarn als 32-Bit-Zeilennummern in idx */
        (idx != NULL && slc_pruef_bereich(cx, fn, "n", (double) n, n <= INT32_MAX, "[0, 2147483647]") != SL_OK))
        return cx->status;
    if (idx == NULL) return nb_grid_lauf(cx, n, d, L, nl, radius, ptr, NULL);
    if ((st = nb_grid_lauf(cx, n, d, L, nl, radius, ptr, NULL)) != SL_OK) return st;
    if (slc_pruef_cap(cx, fn, "idx", cap_idx, ptr[n]) != SL_OK) return cx->status;
    return nb_grid_lauf(cx, n, d, L, nl, radius, ptr, idx);
}

int sl_ps_neighbours_knn(sl_ctx *cx, int64_t n, int p, int64_t n_X, const double *X, double k, int64_t cap_idx,
                         int32_t *idx)
{
    static const char *fn = "sl_ps_neighbours_knn";
    int64_t i, j, c, s;
    int warn = 0;
    if (n < 0 || p < 1 || !(k >= 1)) return sl_fail(cx, SL_EARG, "interner Fehler: ps_neighbours_knn: Argumente");
    {
        const int64_t k0 = k < (double) n ? (int64_t) k : n;
        if (slc_pruef_prod(cx, fn, "X", n, p, &s) != SL_OK || slc_pruef_len(cx, fn, "X", n_X, s) != SL_OK ||
            slc_pruef_prod(cx, fn, "idx", k0, n, &s) != SL_OK || slc_pruef_cap(cx, fn, "idx", cap_idx, s) != SL_OK ||
            /* Nachbarn als 32-Bit-Zeilennummern in idx */
            slc_pruef_bereich(cx, fn, "n", (double) n, n <= INT32_MAX, "[0, 2147483647]") != SL_OK)
            return cx->status;
    }
    if (n == 0) return SL_OK;
    const int64_t kk = k < (double) n ? (int64_t) k : n;
    try {
        /* Ränge je Spalte auf [0, 1] (rank mit na.last = TRUE: fehlende Werte in ihrer Reihenfolge zuletzt) */
        std::vector<double> Z((size_t) (n * p)), xs((size_t) n), rk((size_t) n);
        for (c = 0; c < p; c++) {
            const double *x = X + c * n;
            double *z = Z.data() + c * n;
            int64_t m = 0;
            for (i = 0; i < n; i++) if (x[i] == x[i]) xs[(size_t) m++] = x[i];
            if (sl_r_rank(m, xs.data(), 0, rk.data()) != SL_OK) return sl_fail(cx, SL_ENOMEM, "ps_neighbours_knn: kein Speicher");
            int64_t a = 0, b = m;
            for (i = 0; i < n; i++) z[i] = x[i] == x[i] ? rk[(size_t) a++] : (double) (++b);
            double mn = z[0], mx = z[0];
            for (i = 1; i < n; i++) { if (z[i] < mn) mn = z[i]; if (z[i] > mx) mx = z[i]; }
            if (mx > mn) for (i = 0; i < n; i++) z[i] = (z[i] - mn) / (mx - mn);
            else for (i = 0; i < n; i++) z[i] = z[i] * 0;
        }
        /* seit 1.7.0 je Zeile die Abstände zu allen Punkten (sl_r_dist1, dieselben Werte wie in der vollen Matrix von
         * sl_r_dist) statt der Matrix n (n - 1) / 2: Speicher n statt n^2 / 2 */
        std::vector<double> row((size_t) n);
        /* die ersten kk von order(D[i, ]): stabil (bei gleichem Abstand die kleinere Zeile), fehlende Abstände zuletzt */
        std::vector<int64_t> o((size_t) n);
        const auto vor = [&row](int64_t a, int64_t b) {
            const double x = row[(size_t) a], y = row[(size_t) b];
            const int na = x != x, nb = y != y;
            if (na || nb) return na == nb ? a < b : nb != 0;
            return x < y || (x == y && a < b);
        };
        for (i = 0; i < n; i++) {
            SL_POLL(cx, i);
            for (j = 0; j < n; j++) {
                o[(size_t) j] = j;
                if (j == i) { row[(size_t) j] = 0.0; continue; }
                const int64_t a = j < i ? j : i, b = j < i ? i : j;   /* (b, a) mit b > a wie sl_r_dist */
                row[(size_t) j] = slc_r_dist1(n, p, Z.data(), b, a, 1, 2.0, &warn);
            }
            std::partial_sort(o.begin(), o.begin() + kk, o.end(), vor);
            for (j = 0; j < kk; j++) idx[i * kk + j] = (int32_t) (o[(size_t) j] + 1);
        }
    } catch (...) {
        return sl_fail(cx, SL_ENOMEM, "ps_neighbours_knn: kein Speicher");
    }
    return SL_OK;
}

}  // extern "C"
