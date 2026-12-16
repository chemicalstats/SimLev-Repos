/* core/slc_tak_tac.cpp – Rechnungen der Taktik (SimLev core, seit 1.7.0)
 * Zweck:      siehe slc_tak_tac.h (Gewichte, Regelauswahl, Rotation, Risiko des Portfolios, Exposure der beiden
 *             Volatilitätssteuerungen, Risikoteil, Mischung, Glidepath, Gewichte und Termine von tactical_simulation).
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz); das Risikomaß je Zeile, der
 *             expandierende Median und das Drawdown-Polster sind die Fassungen von SimLev 1.6.6 (bis 1.6.6
 *             slk_por_research.h, research_vec op 3 bis 5), unverändert übernommen.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/tac_fuzz.R gegen R 1.6.6, Katalog planung.
 */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <algorithm>
#include <cmath>
#include <climits>
#include <vector>

#include "slc.h"
#include "slc_tak_tac.h"
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_gka_kal.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gre_ret.h"
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto TAC_W_MIN = 1e-9;


namespace {

/* Arbeitsspeicher, der am Ende freigegeben wird */
struct Mem {
    void *p[16];
    int n = 0;
    void *get(size_t b) { void *q = malloc(b ? b : 1); if (q && n < 16) p[n++] = q; return q; }
    ~Mem() { for (int i = 0; i < n; i++) free(p[i]); }
};

const int NA_INT = INT_MIN;

/* Zahl der Werte v[0..m-1] <= x (v aufsteigend; findInterval) */
inline int64_t zahl_bis(int64_t m, const int64_t *v, int64_t x)
{
    int64_t lo = 0, hi = m;
    while (lo < hi) { int64_t mid = lo + (hi - lo) / 2; if (v[mid] <= x) lo = mid + 1; else hi = mid; }
    return lo;
}
inline int64_t zahl_bis_d(int64_t m, const double *v, double x)
{
    int64_t lo = 0, hi = m;
    while (lo < hi) { int64_t mid = lo + (hi - lo) / 2; if (v[mid] <= x) lo = mid + 1; else hi = mid; }
    return lo;
}


/* Vergleich zweier Scores: a liegt vor b (Gleichstand innerhalb tol hält die Reihenfolge; heute tol = 0) */
inline bool score_vor(double a, double b, double tol)
{
    return a > b + tol;
}

/* Periodenenden (1-basiert) */
int perioden(sl_ctx *cx, Mem &mem, int64_t n, const double *day, int unit, int64_t **idx, int64_t *m,
             const int *handel = NULL)
{
    *idx = (int64_t *) mem.get(sizeof(int64_t) * (size_t) (n > 0 ? n : 1));
    if (!*idx) return sl_fail(cx, SL_ENOMEM, "tac: kein Speicher");
    if (!handel) return sl_kal_period_last(cx, n, day, unit, *idx, m);
    /* seit 1.7.0: letzter Handelstag je Periode (Perioden über die Tage der Handelstage; ohne Handelstag kein Ende) */
    int64_t *zeile = (int64_t *) mem.get(sizeof(int64_t) * (size_t) (n > 0 ? n : 1));
    double *dh = (double *) mem.get(sizeof(double) * (size_t) (n > 0 ? n : 1));
    if (!zeile || !dh) return sl_fail(cx, SL_ENOMEM, "tac: kein Speicher");
    int64_t nh = 0;
    for (int64_t i = 0; i < n; i++) if (handel[i]) { zeile[nh] = i + 1; dh[nh] = day[i]; nh++; }
    const int st = sl_kal_period_last(cx, nh, dh, unit, *idx, m);
    if (st != SL_OK) return st;
    for (int64_t k = 0; k < *m; k++) (*idx)[k] = zeile[(*idx)[k] - 1];
    return SL_OK;
}

/* Halten der Zeilen von M (mr × nc) ab den Zeilen rows (1-basiert, aufsteigend) */
int halten(sl_ctx *cx, Mem &mem, int64_t n, int64_t mr, const int64_t *rows, int64_t nc, const double *M, double *out)
{
    double *rd = (double *) mem.get(sizeof(double) * (size_t) (mr > 0 ? mr : 1));
    if (!rd) return sl_fail(cx, SL_ENOMEM, "tac: kein Speicher");
    for (int64_t i = 0; i < mr; i++) rd[i] = (double) rows[i];
    return sl_kal_hold(cx, n, mr, rd, mr, nc, mr * nc, M, n * nc, out);
}

/* ── Risikomaß, expandierender Median, Polster (Fassungen von SimLev 1.6.6, bis dahin slk_por_research.h) ── */

/* Expandierender Median: out[t] = Median der endlichen Werte x[0..t] wie stats::median (gerade Anzahl: mean() der
 * beiden mittleren Werte), NA bei weniger als k endlichen Werten */
void expanding_median(int64_t n, const double *x, double k, double *out)
{
    std::vector<double> lo, hi;                           // lo: Max-Heap (untere Haelfte), hi: Min-Heap
    auto gt = [](double a, double b) { return a > b; };
    for (int64_t t = 0; t < n; ++t) {
        const double v = x[t];
        if (std::isfinite(v)) {
            if (lo.empty() || v <= lo.front()) { lo.push_back(v); std::push_heap(lo.begin(), lo.end()); }
            else { hi.push_back(v); std::push_heap(hi.begin(), hi.end(), gt); }
            if (lo.size() > hi.size() + 1) {
                std::pop_heap(lo.begin(), lo.end()); hi.push_back(lo.back()); lo.pop_back(); std::push_heap(hi.begin(), hi.end(), gt);
            } else if (hi.size() > lo.size()) {
                std::pop_heap(hi.begin(), hi.end(), gt); lo.push_back(hi.back()); hi.pop_back(); std::push_heap(lo.begin(), lo.end());
            }
        }
        const double cnt = (double) (lo.size() + hi.size());
        if (cnt < k || cnt == 0) { out[t] = SLR_NA; continue; }
        if (lo.size() > hi.size()) out[t] = lo.front();
        else { const double two[2] = {lo.front(), hi.front()}; out[t] = sl_r_mean(2, two); }
    }
}

// Wurzel der Ordnung q (1, 2 genau; sonst pow)
inline double root_q(double v, double q)
{
    if (!(v > 0)) return std::isnan(v) ? v : 0.0;
    if (q == 1) return v;
    if (q == 2) return std::sqrt(v);
    return sl_pow(v, 1.0 / q);
}

// Beitrag einer Rendite zum Moment: 0 sd (x^2), 1/2 LPM der Ordnung q (max(-x, 0)^q)
inline double moment_g(double x, int measure, double q)
{
    if (measure == 0) return x * x;
    const double d = x < 0 ? -x : 0.0;
    if (q == 1) return d;
    if (q == 2) return d * d;
    return sl_pow(d, q);
}

// Risikozustand je Zeile (seit 1.6.5). R, W: n x A spaltenweise (Tagesrenditen der Risikoanlagen und je Zeile
// normierte Gewichte, Summe 1 oder 0), day: n Tageszahlen. In Zeile t gilt die Portfoliorendite mit den Gewichten von
// t: r_s = sum_a W[t, a] R[s, a] (s <= t, Summe in fester Folge); Bewegungstage: r_s != 0.
// measure 0 sd (Stichprobe, Teiler w - 1, zwei Durchgaenge), 2 LPM der Ordnung q ((mean(max(-r, 0)^q))^(1/q);
// Abwaertsschwankung = q 2), 3 VaR (-x_(k), k = max(1, floor(alpha w))), 4 ES (EWMA-gefiltert:
// z = r_s / sqrt(v_{s-1}), ES = -mean der k kleinsten der letzten w Residuen * sqrt(v_t)).
// est 0: Fenster der letzten w Bewegungstage; est 1: EWMA v = lam v + (1 - lam) g(r), Start = Mittel von g ueber die
// ersten 21 Bewegungstage (Mittelwert 0, RiskMetrics); VaR dann ebenfalls gefiltert. ppy > 0: fest, sonst gleitend
// (Bewegungstage der letzten 365.25 Kalendertage; im ersten Jahr der Daten deren Dichte seit dem ersten Tag).
// Ergebnis: Mass * sqrt(ppy_t); NA, solange zu wenige Bewegungstage vorliegen oder alle Gewichte 0 sind.
void risk_state(int64_t n, int64_t A, const double *R, const double *W, const double *day, int w, int measure,
                double q, double alpha, int est, double lam, double ppy_fix, const int *hd, double *out)
{
    const double na = SLR_NA;
    const int seed = 21;
    const bool filt = measure == 4 || (measure == 3 && est == 1);
    std::vector<double> wt((size_t) A), mr, md, z, v, buf;   // Bewegungstage: Rendite, Tag; Residuen; EWMA-Werte
    bool zero = true;
    int64_t seg = -1;                                         // Zeile, deren Gewichte gelten (-1 = keine)
    std::vector<int64_t> hk;                                  // Handelstage (ab Zeile 2) bis vor Zeile i (hd)
    if (hd) {
        hk.assign((size_t) n + 1, 0);
        for (int64_t i = 0; i < n; ++i) hk[(size_t) i + 1] = hk[(size_t) i] + (i > 0 && hd[i] != 0 ? 1 : 0);
    }
    auto push = [&](int64_t s) {                              // Rendite der Zeile s mit den Gewichten wt
        slc_sum r = 0.0;
        for (int64_t a = 0; a < A; ++a) r += wt[(size_t) a] * R[s + n * a];
        if (r == 0.0 || !std::isfinite(r)) return;
        mr.push_back(r); md.push_back(day[s]);
        const size_t m = mr.size();
        if (est == 1 || filt) {
            const double g = filt ? r * r : moment_g(r, measure, q);
            if (m < (size_t) seed) { v.push_back(na); return; }
            if (m == (size_t) seed) {
                slc_sum sg = 0.0;
                for (size_t i = 0; i < m; ++i) sg += filt ? mr[i] * mr[i] : moment_g(mr[i], measure, q);
                v.push_back(sg / seed);
                return;
            }
            const double vp = v[m - 2];
            if (filt) z.push_back(r / std::sqrt(vp));
            v.push_back(lam * vp + (1 - lam) * g);
        }
    };
    for (int64_t t = 0; t < n; ++t) {
        bool same = seg >= 0;
        for (int64_t a = 0; a < A && same; ++a) same = W[t + n * a] == W[seg + n * a];
        if (!same) {                                            // neue Gewichte: Bewegungstage bis t neu bilden
            seg = t; zero = true;
            for (int64_t a = 0; a < A; ++a) { wt[(size_t) a] = W[t + n * a]; if (wt[(size_t) a] != 0) zero = false; }
            mr.clear(); md.clear(); z.clear(); v.clear();
            if (!zero) for (int64_t s = 0; s < t; ++s) push(s);
        }
        if (zero) { out[t] = na; continue; }
        push(t);
        const int64_t m = (int64_t) mr.size();
        double ppy = ppy_fix;
        if (!(ppy > 0)) {
            if (!m) { out[t] = na; continue; }
            const double span = day[t] - day[0];
            if (hd) {   /* seit 1.7.0: Handelstage der Risikoanlagen (ab Zeile 2) statt Bewegungstage */
                if (span >= 365.25) {
                    const double lim = day[t] - 365.25;
                    const int64_t j0 = (int64_t) (std::upper_bound(day, day + t + 1, lim) - day);
                    ppy = (double) (hk[(size_t) t + 1] - hk[(size_t) (j0 > 0 ? j0 : 0)]);
                } else ppy = span > 0 ? (double) hk[(size_t) t + 1] / (span / 365.25) : na;
            } else if (span >= 365.25) {
                const double lim = day[t] - 365.25;
                ppy = (double) (md.end() - std::upper_bound(md.begin(), md.end(), lim));
            } else ppy = span > 0 ? (double) m / (span / 365.25) : na;
            if (!(ppy > 0)) { out[t] = na; continue; }
        }
        double rho = na;
        if (filt) {
            const int64_t nz = (int64_t) z.size();
            if (nz >= w) {
                buf.assign(z.end() - w, z.end());
                const int k = std::max(1, (int) std::floor(alpha * w));
                std::nth_element(buf.begin(), buf.begin() + (k - 1), buf.end());
                double val;
                if (measure == 3) val = -buf[(size_t) (k - 1)];
                else {
                    std::sort(buf.begin(), buf.begin() + k);
                    slc_sum sz = 0.0;
                    for (int i = 0; i < k; ++i) sz += buf[(size_t) i];
                    val = -(sz / k);
                }
                rho = val * std::sqrt(v[(size_t) (m - 1)]);
            }
        } else if (est == 1) {
            if (m >= seed) rho = root_q(v[(size_t) (m - 1)], measure == 0 ? 2.0 : q);
        } else if (m >= w) {
            const double *x = mr.data() + (m - w);
            if (measure == 0) {
                slc_sum sx = 0.0;
                for (int i = 0; i < w; ++i) sx += x[i];
                const double mx = sx / w;
                slc_sum c = 0.0, cx = 0.0;
                for (int i = 0; i < w; ++i) { const double dx = x[i] - mx; c += dx * dx; cx += dx; }
                const double var = (c - cx * cx / w) / (w - 1);
                rho = var > 0 ? std::sqrt(var) : 0.0;
            } else if (measure == 2) {
                slc_sum sg = 0.0;
                for (int i = 0; i < w; ++i) sg += moment_g(x[i], 2, q);
                rho = root_q(sg / w, q);
            } else {
                buf.assign(x, x + w);
                const int k = std::max(1, (int) std::floor(alpha * w));
                std::nth_element(buf.begin(), buf.begin() + (k - 1), buf.end());
                rho = -buf[(size_t) (k - 1)];
            }
        }
        out[t] = std::isnan(rho) ? na : rho * std::sqrt(ppy);
    }
}

// Drawdown-Polster: Index P aus den Portfoliorenditen pr (P_0 = 1, P_s = P_{s-1} (1 + pr_s)), Hoch ueber die letzten
// w Bewegungstage (pr != 0; Zeile 0 zaehlt als Start), DDP = 1 - P / Hoch, m = min(1, max(0, (D - DDP) / (D (1 -
// DDP)))) mit D = Tiefe als Anteil
void cushion_mult(int64_t n, const double *pr, int w, double D, double *out)
{
    std::vector<double> pts; pts.reserve((size_t) n);
    double P = 1.0;
    pts.push_back(P);
    for (int64_t t = 0; t < n; ++t) {
        if (t > 0 && pr[t] != 0 && std::isfinite(pr[t])) { P = P * (1 + pr[t]); pts.push_back(P); }
        const size_t m = pts.size(), from = m > (size_t) w ? m - (size_t) w : 0;
        double hi = pts[from];
        for (size_t i = from + 1; i < m; ++i) if (pts[i] > hi) hi = pts[i];
        const double dd = hi > 0 ? 1 - P / hi : 1.0;
        double mt;
        if (!(dd < D)) mt = 0.0;
        else { mt = (D - dd) / (D * (1 - dd)); if (mt > 1) mt = 1.0; if (mt < 0) mt = 0.0; }
        out[t] = mt;
    }
}

/* Länge eines Eingabefelds, das NULL sein darf (dann Länge 0) */
inline int pruef_opt(sl_ctx *cx, const char *fn, const char *feld, const void *p, int64_t ist, int64_t soll)
{
    return slc_pruef_len(cx, fn, feld, ist, p ? soll : 0);
}

/* Feld aus Zeigern: n_z Zeiger (soll nz), je Zeiger len[j] Werte (soll je soll) */
int pruef_zeiger(sl_ctx *cx, const char *fn, const char *feld, int64_t n_z, const int64_t *len, int64_t nz,
                 int64_t soll)
{
    if (slc_pruef_len(cx, fn, feld, n_z, nz) != SL_OK) return cx->status;
    if (nz > 0 && !len) return sl_fail(cx, SL_EARG, "interner Fehler: %s: Längen von %s fehlen", fn, feld);
    for (int64_t j = 0; j < nz; j++)
        if (len[j] != soll) {
            char nm[64];
            snprintf(nm, sizeof nm, "%s[%lld]", feld, (long long) (j + 1));
            return slc_pruef_len(cx, fn, nm, len[j], soll);
        }
    return SL_OK;
}

/* R pmin/pmax mit einem Skalar (NA/NaN des Vektors bleibt) */
inline double pmin1(double a, double x) { return std::isnan(x) ? x : (x < a ? x : a); }
inline double pmax1(double a, double x) { return std::isnan(x) ? x : (x > a ? x : a); }

} // namespace

extern "C" {

int sl_tac_weights(sl_ctx *cx, int64_t n, int64_t k, int64_t n_W, const double *W, int64_t cap_out, double *out,
                   int64_t *n_bad)
{
    static const char *fn = "sl_tac_weights";
    Mem mem;
    int64_t i, j, nb = 0, nk;
    double *X, *s;
    if (n < 0 || k < 0) return sl_fail(cx, SL_EARG, "interner Fehler: tac_weights");
    if (slc_pruef_prod(cx, fn, "W", n, k, &nk) != SL_OK || slc_pruef_len(cx, fn, "W", n_W, nk) != SL_OK ||
        slc_pruef_cap(cx, fn, "out", cap_out, nk) != SL_OK)
        return cx->status;
    X = (double *) mem.get(sizeof(double) * (size_t) (n * k > 0 ? n * k : 1));
    s = (double *) mem.get(sizeof(double) * (size_t) (n > 0 ? n : 1));
    if (!X || !s) return sl_fail(cx, SL_ENOMEM, "tac_weights: kein Speicher");
    for (i = 0; i < n * k; i++) {
        double v = W[i];
        if (!std::isfinite(v)) v = 0.0;
        if (v < 0) v = 0.0;
        X[i] = v;
    }
    if (slc_r_rowsums(n, k, X, 0, 0, s) != 0) return sl_fail(cx, SL_ENOMEM, "tac_weights: kein Speicher");
    for (i = 0; i < n; i++) if (s[i] <= 0) nb++;
    *n_bad = nb;
    if (nb) return SL_OK;
    for (j = 0; j < k; j++)
        for (i = 0; i < n; i++) out[j * n + i] = X[j * n + i] / s[i];
    return SL_OK;
}

int sl_tac_regime(sl_ctx *cx, int64_t n, int64_t nr, int64_t n_cond, const double *cond, int64_t k, int64_t n_P,
                  const double *P, int *regime, int64_t cap_W, double *W)
{
    static const char *fn = "sl_tac_regime";
    Mem mem;
    int64_t i, j, s;
    int st;
    double *c;
    if (n < 0 || nr < 0 || nr == INT64_MAX || k < 0) return sl_fail(cx, SL_EARG, "interner Fehler: tac_regime");
    /* regime (int) nimmt Regelnummern bis nr auf */
    if (slc_pruef_bereich(cx, fn, "nr", (double) nr, nr <= INT_MAX, "[0, 2147483647]") != SL_OK ||
        slc_pruef_prod(cx, fn, "cond", n, nr, &s) != SL_OK || slc_pruef_len(cx, fn, "cond", n_cond, s) != SL_OK ||
        slc_pruef_prod(cx, fn, "P", nr + 1, k, &s) != SL_OK || slc_pruef_len(cx, fn, "P", n_P, s) != SL_OK ||
        slc_pruef_prod(cx, fn, "W", n, k, &s) != SL_OK || slc_pruef_cap(cx, fn, "W", cap_W, s) != SL_OK)
        return cx->status;
    c = (double *) mem.get(sizeof(double) * (size_t) (n > 0 ? n : 1));
    if (!c) return sl_fail(cx, SL_ENOMEM, "tac_regime: kein Speicher");
    for (i = 0; i < n; i++) regime[i] = 0;
    for (j = nr - 1; j >= 0; j--) {                    /* von hinten: die erste Regel mit Wert != 0 gewinnt */
        if ((st = sl_kal_spalte(cx, n, cond + j * n, SL_ROLLE_EREIGNIS, SL_FUELL_NULL, c, NULL)) != SL_OK) return st;
        for (i = 0; i < n; i++) if (c[i] != 0) regime[i] = (int) (j + 1);
    }
    for (j = 0; j < k; j++)
        for (i = 0; i < n; i++) W[j * n + i] = P[j * (nr + 1) + regime[i]];
    return SL_OK;
}

int sl_tac_rotation(sl_ctx *cx, int64_t n, int64_t n_day, const double *day, int unit, int64_t n_handel,
                    const int *handel, int64_t nall, int64_t n_S, const double *S, int na, const int *ja, int ns,
                    const int *sj, int nc, const int *cj, int top, int absolute, double breadth, int64_t n_vol,
                    const double *vol, int nout, int64_t n_oa, const int *oa, int64_t n_so, const int *so, double tol,
                    int64_t cap_H, double *H, int64_t *rows, int64_t *nrows, int *code, int64_t *aus_n,
                    int64_t *aus_row, int *aus_asset, int *los_asset, int64_t *can_n, int64_t *can_row)
{
    static const char *fn = "sl_tac_rotation";
    Mem mem;
    int64_t *r0, m0 = 0, m = 0, i, t, kk, s;
    int *pick, *okv, st, a, j;
    double *M, *iv, *w;
    *code = 0; *nrows = 0; *aus_n = 0; *aus_row = 0; *aus_asset = 0; *los_asset = 0; *can_n = 0; *can_row = 0;
    if (n < 0 || nall < 0 || na < 1 || ns < 0 || nc < 0 || top < 1 || top > na || nout < 1 || tol != 0)
        return sl_fail(cx, SL_EARG, "interner Fehler: tac_rotation");
    if (slc_pruef_len(cx, fn, "day", n_day, n) != SL_OK || pruef_opt(cx, fn, "handel", handel, n_handel, n) != SL_OK ||
        slc_pruef_prod(cx, fn, "S", n, nall, &s) != SL_OK || slc_pruef_len(cx, fn, "S", n_S, s) != SL_OK ||
        slc_pruef_prod(cx, fn, "vol", n, na, &s) != SL_OK || pruef_opt(cx, fn, "vol", vol, n_vol, s) != SL_OK ||
        slc_pruef_len(cx, fn, "oa", n_oa, na) != SL_OK || slc_pruef_len(cx, fn, "so", n_so, ns) != SL_OK ||
        slc_pruef_prod(cx, fn, "H", n, nout, &s) != SL_OK || slc_pruef_cap(cx, fn, "H", cap_H, s) != SL_OK)
        return cx->status;
    for (a = 0; a < na; a++) if (ja[a] < 1 || ja[a] > nall || oa[a] < 1 || oa[a] > nout)
        return sl_fail(cx, SL_EARG, "interner Fehler: tac_rotation Spalten");
    for (a = 0; a < ns; a++) if (sj[a] < 1 || sj[a] > nall || so[a] < 1 || so[a] > nout)
        return sl_fail(cx, SL_EARG, "interner Fehler: tac_rotation Spalten");
    for (a = 0; a < nc; a++) if (cj[a] < 1 || cj[a] > nall) return sl_fail(cx, SL_EARG, "interner Fehler: tac_rotation Spalten");
    if (ns == 0 && (absolute || nc > 0)) return sl_fail(cx, SL_EARG, "interner Fehler: tac_rotation ohne sichere Anlage");
    if ((st = perioden(cx, mem, n, day, unit, &r0, &m0, handel)) != SL_OK) return st;
    pick = (int *) mem.get(sizeof(int) * (size_t) (m0 > 0 ? m0 : 1) * (size_t) na);
    okv = (int *) mem.get(sizeof(int) * (size_t) (m0 > 0 ? m0 : 1));
    iv = (double *) mem.get(sizeof(double) * (size_t) na);
    w = (double *) mem.get(sizeof(double) * (size_t) nout);
    if (!pick || !okv || !iv || !w) return sl_fail(cx, SL_ENOMEM, "tac_rotation: kein Speicher");
    /* Termine mit mindestens top endlichen Scores der Anlagen; Auswahl stabil absteigend */
    for (t = 0; t < m0; t++) {
        const int64_t r = r0[t] - 1;
        int np = 0;
        int *p = pick + m * na;
        for (a = 0; a < na; a++) {
            const double sc = S[(int64_t) (ja[a] - 1) * n + r];
            if (!std::isfinite(sc)) continue;
            int pos = np;
            while (pos > 0 && score_vor(sc, S[(int64_t) (ja[p[pos - 1]] - 1) * n + r], tol)) { p[pos] = p[pos - 1]; pos--; }
            p[pos] = a; np++;
        }
        if (np < top) continue;
        rows[m++] = r0[t];
    }
    /* inverse_vol: Termin nur, wenn jede gewählte Anlage endliches vol hat */
    if (vol && m > 0) {
        int64_t first = -1, w0 = 0;
        for (t = 0; t < m; t++) {
            const int64_t r = rows[t] - 1;
            okv[t] = 1;
            for (j = 0; j < top; j++) if (!std::isfinite(vol[(int64_t) pick[t * na + j] * n + r])) { okv[t] = 0; break; }
            if (okv[t] && first < 0) first = t;
        }
        if (first < 0) {
            const int64_t r = rows[m - 1] - 1;
            for (j = 0; j < top; j++)
                if (!std::isfinite(vol[(int64_t) pick[(m - 1) * na + j] * n + r])) { *los_asset = pick[(m - 1) * na + j]; break; }
            *code = 1;
            return SL_OK;
        }
        for (t = first + 1; t < m; t++) if (!okv[t]) {
            if (*aus_n == 0) {
                const int64_t r = rows[t] - 1;
                *aus_row = rows[t];
                for (j = 0; j < top; j++)
                    if (!std::isfinite(vol[(int64_t) pick[t * na + j] * n + r])) { *aus_asset = pick[t * na + j]; break; }
            }
            (*aus_n)++;
        }
        for (t = 0; t < m; t++) if (okv[t]) {
            rows[w0] = rows[t];
            if (w0 != t) for (j = 0; j < na; j++) pick[w0 * na + j] = pick[t * na + j];
            w0++;
        }
        m = w0;
    }
    if (m == 0) { *code = 2; return SL_OK; }
    *nrows = m;
    M = (double *) mem.get(sizeof(double) * (size_t) m * (size_t) nout);
    if (!M) return sl_fail(cx, SL_ENOMEM, "tac_rotation: kein Speicher");
    for (t = 0; t < m; t++) {
        const int64_t r = rows[t] - 1;
        const int *p = pick + t * na;
        int best = -1;
        double cash = 0.0;
        SL_POLL(cx, t);
        for (j = 0; j < nout; j++) w[j] = 0.0;
        if (ns > 0) {                                   /* beste sichere Anlage: erste mit größtem Score */
            int alle = 1;
            for (a = 0; a < ns; a++) if (std::isfinite(S[(int64_t) (sj[a] - 1) * n + r])) { alle = 0; break; }
            if (alle) best = 0;
            else {
                for (a = 0; a < ns; a++) {
                    const double v = S[(int64_t) (sj[a] - 1) * n + r];
                    if (std::isnan(v)) continue;
                    if (best < 0 || score_vor(v, S[(int64_t) (sj[best] - 1) * n + r], tol)) best = a;
                }
            }
        }
        if (vol) {
            for (j = 0; j < top; j++) iv[j] = 1 / vol[(int64_t) p[j] * n + r];
            const double s = sl_r_sum(top, iv, 0);
            for (j = 0; j < top; j++) iv[j] = iv[j] / s;
        } else for (j = 0; j < top; j++) iv[j] = 1 / (double) top;
        if (nc > 0) {
            int64_t b = 0;
            int ohne = 0;
            for (a = 0; a < nc; a++) {
                if (!std::isfinite(S[(int64_t) (cj[a] - 1) * n + r])) ohne = 1;
                if (score_vor(0.0, S[(int64_t) (cj[a] - 1) * n + r], tol)) b++;
            }
            if (ohne && (*can_n)++ == 0) *can_row = rows[t];
            const double B = std::isnan(breadth) ? (double) nc : breadth;
            const double x = (double) b / B;
            cash = 1 < x ? 1.0 : x;
        }
        for (j = 0; j < top; j++) {
            const double share = iv[j] * (1 - cash);
            const double sp = S[(int64_t) (ja[p[j]] - 1) * n + r];
            if (absolute && std::isfinite(sp) && score_vor(0.0, sp, tol)) w[so[best] - 1] = w[so[best] - 1] + share;
            else w[oa[p[j]] - 1] = w[oa[p[j]] - 1] + share;
        }
        if (cash > 0) w[so[best] - 1] = w[so[best] - 1] + cash;
        for (j = 0; j < nout; j++) M[(int64_t) j * m + t] = w[j];
    }
    if ((st = halten(cx, mem, n, m, rows, nout, M, H)) != SL_OK) return st;
    kk = rows[0] - 1;
    {
        const int c0 = ns > 0 ? so[0] - 1 : oa[0] - 1;
        for (j = 0; j < nout; j++)
            for (i = 0; i < kk; i++) H[(int64_t) j * n + i] = j == c0 ? 1.0 : 0.0;
    }
    return SL_OK;
}

int sl_tac_risk_vol(sl_ctx *cx, int64_t n, int64_t k, int64_t n_kurs, const int64_t *n_je_kurs,
                    const double *const *kurs, int64_t n_Wr, const double *Wr, int64_t n_day, const double *day,
                    int64_t n_handel, const int *handel, int64_t window, int ppy_mode, double ppy_in, int measure,
                    double q, double alpha, int est, double lambda, double *rs, double *pr, int *move, double *ppy,
                    double *vol, double *vol_move, int *code)
{
    static const char *fn = "sl_tac_risk_vol";
    Mem mem;
    int64_t i, j, s;
    int st, na_move = 0;
    double *R, *Wn, *P, *x;
    *code = 0;
    if (n < 1 || k < 0 || window < 1 || window > INT_MAX || ppy_mode < 0 || ppy_mode > 2)
        return sl_fail(cx, SL_EARG, "interner Fehler: tac_risk_vol");
    if (pruef_zeiger(cx, fn, "kurs", n_kurs, n_je_kurs, k, n) != SL_OK ||
        slc_pruef_prod(cx, fn, "Wr", n, k, &s) != SL_OK || slc_pruef_len(cx, fn, "Wr", n_Wr, s) != SL_OK ||
        slc_pruef_len(cx, fn, "day", n_day, n) != SL_OK || pruef_opt(cx, fn, "handel", handel, n_handel, n) != SL_OK ||
        slc_pruef_bereich(cx, fn, "measure", (double) measure, measure == 0 || (measure >= 2 && measure <= 4),
                          "{0, 2, 3, 4}") != SL_OK ||
        slc_pruef_bereich(cx, fn, "est", (double) est, est == 0 || est == 1, "{0, 1}") != SL_OK ||
        slc_pruef_bereich(cx, fn, "alpha", alpha, alpha > 0 && alpha <= 1, "(0, 1]") != SL_OK)
        return cx->status;
    if (k == 0) { *code = 1; return SL_OK; }
    R = (double *) mem.get(sizeof(double) * (size_t) (n * k));
    Wn = (double *) mem.get(sizeof(double) * (size_t) (n * k));
    P = (double *) mem.get(sizeof(double) * (size_t) (n * k));
    x = (double *) mem.get(sizeof(double) * (size_t) n);
    if (!R || !Wn || !P || !x) return sl_fail(cx, SL_ENOMEM, "tac_risk_vol: kein Speicher");
    /* Renditen je Anlage aus den gefüllten Kursen (führende NA bleiben), nicht endlich -> 0 */
    for (j = 0; j < k; j++) {
        if ((st = sl_kal_spalte(cx, n, kurs[j], SL_ROLLE_KURS, SL_FUELL_LOCF_NA, x, NULL)) != SL_OK) return st;
        R[j * n] = 0.0;
        /* x[i] / x[i - 1] - 1 über die gemeinsame Renditefunktion (slc_gre_ret.cpp) */
        if (n > 1 && (st = sl_ret_quot(cx, n - 1, n - 1, x + 1, 1, n - 1, x, 1, SL_RET_EINFACH, 0, NULL, 0,
                                      R + j * n + 1, NULL)) != SL_OK)
            return st;
        for (i = 1; i < n; i++) if (!std::isfinite(R[j * n + i])) R[j * n + i] = 0.0;
    }
    if (slc_r_rowsums(n, k, Wr, 0, 0, rs) != 0) return sl_fail(cx, SL_ENOMEM, "tac_risk_vol: kein Speicher");
    for (i = 0; i < n; i++) {
        const double d = std::isnan(rs[i]) ? SLR_NA : (rs[i] > 0 ? rs[i] : 1.0);   /* ifelse(rs > 0, rs, 1) */
        for (j = 0; j < k; j++) Wn[j * n + i] = Wr[j * n + i] / d;
    }
    /* Portfoliorendite mit den Gewichten des Vortags */
    for (j = 0; j < k; j++)
        for (i = 1; i < n; i++) {
            const double a = Wn[j * n + i - 1], b = R[j * n + i];
            P[j * (n - 1) + i - 1] = a * b;
        }
    pr[0] = 0.0;
    if (n > 1 && slc_r_rowsums(n - 1, k, P, 0, 0, pr + 1) != 0) return sl_fail(cx, SL_ENOMEM, "tac_risk_vol: kein Speicher");
    for (i = 0; i < n; i++) {
        if (handel) move[i] = i > 0 && handel[i] != 0;   /* seit 1.7.0: Handelstage der Risikoanlagen */
        else if (std::isnan(pr[i])) { move[i] = NA_INT; na_move = 1; }
        else move[i] = std::fabs(pr[i]) > 0;
    }
    if (ppy_mode == 0) *ppy = ppy_in;
    else if (na_move) *ppy = SLR_NA;
    else if ((st = sl_kal_ppy(cx, n, day, n, move, 2, ppy)) != SL_OK) return st;
    risk_state(n, k, R, Wn, day, (int) window, measure, q, alpha, est, lambda, ppy_mode == 2 ? 0.0 : *ppy, handel, vol);
    for (i = 0; i < n; i++) vol_move[i] = move[i] == 0 ? SLR_NA : vol[i];
    return SL_OK;
}

int sl_tac_exposure_tv(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel,
                       int64_t n_vol, const double *vol, int reference, double target, int64_t n_pr, const double *pr,
                       double cushion, int64_t cushion_window, double max_exposure, double min_exposure,
                       double exponent, double risk_floor, int64_t n_rs, const double *rs, int regel, double *expo,
                       double *ref, double *cm, int *code)
{
    static const char *fn = "sl_tac_exposure_tv";
    Mem mem;
    int64_t *r0, m0 = 0, m = 0, t, i, c;
    double *er;
    int st;
    (void) rs;
    *code = 0;
    if (n < 0 || (reference != 0 && reference != 1) || regel != 0 ||
        (!std::isnan(cushion) && (!pr || !cm || cushion_window < 1 || cushion_window > INT_MAX)))
        return sl_fail(cx, SL_EARG, "interner Fehler: tac_exposure_tv");
    if (pruef_opt(cx, fn, "handel", handel, n_handel, n) != SL_OK || slc_pruef_len(cx, fn, "vol", n_vol, n) != SL_OK ||
        pruef_opt(cx, fn, "pr", pr, n_pr, n) != SL_OK || pruef_opt(cx, fn, "rs", rs, n_rs, n) != SL_OK)
        return cx->status;
    if (reference == 0) { const double v = target / 100; for (i = 0; i < n; i++) ref[i] = v; }
    else expanding_median(n, vol, 63, ref);
    if ((st = perioden(cx, mem, n, day, unit, &r0, &m0, handel)) != SL_OK) return st;
    for (t = 0; t < m0; t++) {
        const int64_t r = r0[t] - 1;
        if (std::isfinite(vol[r]) && std::isfinite(ref[r])) r0[m++] = r0[t];
    }
    if (m == 0) { *code = 1; return SL_OK; }
    er = (double *) mem.get(sizeof(double) * (size_t) m);
    if (!er) return sl_fail(cx, SL_ENOMEM, "tac_exposure_tv: kein Speicher");
    for (t = 0; t < m; t++) {
        const int64_t r = r0[t] - 1;
        double den = pmax1(1e-6, vol[r]);
        if (!std::isnan(risk_floor)) den = pmax1(risk_floor * ref[r], den);
        er[t] = ref[r] / den;
    }
    if (exponent != 1) sl_r_pow(m, er, exponent, er);
    for (t = 0; t < m; t++) {
        er[t] = pmin1(max_exposure, er[t]);
        if (min_exposure > 0) er[t] = pmax1(min_exposure, er[t]);
    }
    if (!std::isnan(cushion)) {
        cushion_mult(n, pr, (int) cushion_window, cushion / 100, cm);
        for (t = 0; t < m; t++) er[t] = er[t] * cm[r0[t] - 1];
    }
    for (i = 0; i < n; i++) {
        c = zahl_bis(m, r0, i + 1);
        expo[i] = c > 0 ? er[c - 1] : 0.0;
    }
    return SL_OK;
}

int sl_tac_exposure_cv(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel,
                       int64_t n_vol, const double *vol, int64_t n_vol_move, const double *vol_move,
                       double base, double upper, double lower, double target, double min_history, double min_exposure,
                       double max_exposure, int fixed, double high_exposure, double low_exposure, int64_t n_rs,
                       const double *rs, int regel, int64_t *grid, int64_t *ng, int64_t cap_th, double *th, int *state,
                       double *expo, int *code, double *jahre)
{
    static const char *fn = "sl_tac_exposure_cv";
    Mem mem;
    int64_t *ok, nok = 0, *r0, m0 = 0, m = 0, i, g, c, s;
    double *cs, *v, *tmp, first_ok, *er;
    int64_t *cn;
    int *zs, *sr, st, alle_na = 1;
    const int mit_lower = !std::isnan(lower);
    (void) rs;
    *code = 0; *jahre = 0; *ng = 0;
    /* n >= 1: ohne Zeilen gäbe es keinen letzten Tag (day[n - 1]) */
    if (slc_pruef_bereich(cx, fn, "n", (double) n, n >= 1, "[1, Inf)") != SL_OK) return cx->status;
    if (n < 0 || regel != 0 || (fixed != 0 && fixed != 1)) return sl_fail(cx, SL_EARG, "interner Fehler: tac_exposure_cv");
    if (pruef_opt(cx, fn, "handel", handel, n_handel, n) != SL_OK || slc_pruef_len(cx, fn, "vol", n_vol, n) != SL_OK ||
        slc_pruef_len(cx, fn, "vol_move", n_vol_move, n) != SL_OK || pruef_opt(cx, fn, "rs", rs, n_rs, n) != SL_OK ||
        slc_pruef_prod(cx, fn, "th", 3, n, &s) != SL_OK || slc_pruef_cap(cx, fn, "th", cap_th, s) != SL_OK)
        return cx->status;
    ok = (int64_t *) mem.get(sizeof(int64_t) * (size_t) (n > 0 ? n : 1));
    cs = (double *) mem.get(sizeof(double) * (size_t) (n > 0 ? n : 1));
    tmp = (double *) mem.get(sizeof(double) * (size_t) (n > 0 ? n : 1));
    v = (double *) mem.get(sizeof(double) * (size_t) (n > 0 ? n : 1));
    cn = (int64_t *) mem.get(sizeof(int64_t) * (size_t) (n > 0 ? n : 1));
    zs = (int *) mem.get(sizeof(int) * (size_t) (n > 0 ? n : 1));
    if (!ok || !cs || !tmp || !v || !cn || !zs) return sl_fail(cx, SL_ENOMEM, "tac_exposure_cv: kein Speicher");
    if (handel) {   /* seit 1.7.0: Monatsende = letzter Handelstag des Monats */
        int64_t *gm;
        if ((st = perioden(cx, mem, n, day, SL_KAL_MONAT, &gm, ng, handel)) != SL_OK) return st;
        for (g = 0; g < *ng; g++) grid[g] = gm[g];
    } else if ((st = sl_kal_period_last(cx, n, day, SL_KAL_MONAT, grid, ng)) != SL_OK) return st;
    for (i = 0; i < n; i++) {
        const int f = std::isfinite(vol_move[i]);
        if (f) ok[nok++] = i + 1;
        tmp[i] = f ? vol_move[i] : 0.0;
        cn[i] = (i ? cn[i - 1] : 0) + f;
    }
    sl_r_cumsum(n, tmp, cs);
    first_ok = nok ? day[ok[0] - 1] : day[n - 1] + 1;
    for (g = 0; g < *ng; g++) {
        const int64_t r = grid[g] - 1;
        double *z = th + 3 * g;
        SL_POLL(cx, g);
        if (!nok || (day[r] - first_ok) / 365.25 < min_history) { z[0] = z[1] = z[2] = SLR_NA; continue; }
        const int64_t kv = zahl_bis(nok, ok, grid[g]);
        for (i = 0; i < kv; i++) v[i] = vol_move[ok[i] - 1];
        if (!mit_lower) { z[0] = SLR_NA; sl_r_quantile(kv, v, 1, &upper, 7, z + 1); }
        else { const double p[2] = {lower, upper}; sl_r_quantile(kv, v, 2, p, 7, z); }
        z[2] = std::isnan(target) ? cs[r] / (double) cn[r] : target / 100;
    }
    for (g = 0; g < *ng; g++) if (!std::isnan(th[3 * g + 1])) { alle_na = 0; break; }
    if (alle_na) { *code |= 1; *jahre = nok ? (day[n - 1] - first_ok) / 365.25 : 0.0; }
    /* Zustand je Zeile über die Schwellen des letzten Monatsendes <= Zeile */
    for (i = 0; i < n; i++) {
        c = zahl_bis(*ng, grid, i + 1);
        zs[i] = 0;
        if (c == 0) continue;
        const double lo = th[3 * (c - 1)], up = th[3 * (c - 1) + 1];
        if (std::isfinite(up) && std::isfinite(vol[i]) && vol[i] > up) zs[i] = 1;
        if (mit_lower && std::isfinite(lo) && std::isfinite(vol[i]) && vol[i] < lo) zs[i] = -1;
    }
    if ((st = perioden(cx, mem, n, day, unit, &r0, &m0, handel)) != SL_OK) return st;
    for (i = 0; i < m0; i++) if (std::isfinite(vol[r0[i] - 1])) r0[m++] = r0[i];
    if (m == 0) { *code |= 2; return SL_OK; }
    er = (double *) mem.get(sizeof(double) * (size_t) m);
    sr = (int *) mem.get(sizeof(int) * (size_t) m);
    if (!er || !sr) return sl_fail(cx, SL_ENOMEM, "tac_exposure_cv: kein Speicher");
    for (i = 0; i < m; i++) {
        const int64_t r = r0[i] - 1;
        er[i] = base; sr[i] = zs[r];
        if (!fixed) {
            if (sr[i] == 0) continue;
            c = zahl_bis(*ng, grid, r + 1);
            const double tg = c > 0 ? th[3 * (c - 1) + 2] : SLR_NA;
            const double ratio = tg / pmax1(1e-6, vol[r]);
            if (sr[i] == 1) er[i] = base * pmin1(1, ratio);
            else er[i] = base * pmax1(1, ratio);
        } else {
            if (sr[i] == 1) er[i] = high_exposure;
            else if (sr[i] == -1 && mit_lower) er[i] = low_exposure;
        }
    }
    for (i = 0; i < m; i++) er[i] = pmin1(max_exposure, pmax1(min_exposure, er[i]));
    for (i = 0; i < n; i++) {
        c = zahl_bis(m, r0, i + 1);
        expo[i] = c > 0 ? er[c - 1] : base;
        state[i] = c > 0 ? sr[c - 1] : 0;
    }
    return SL_OK;
}

int sl_tac_risk_weights(sl_ctx *cx, int64_t n, int64_t k, int64_t n_Wr, const double *Wr, int64_t n_rs,
                        const double *rs, int64_t n_expo, const double *expo, int regel, int64_t cap_W, double *W)
{
    static const char *fn = "sl_tac_risk_weights";
    int64_t i, j, s;
    if (n < 0 || k < 0 || k == INT64_MAX || (regel != 0 && regel != 1))
        return sl_fail(cx, SL_EARG, "interner Fehler: tac_risk_weights");
    if (slc_pruef_prod(cx, fn, "Wr", n, k, &s) != SL_OK || slc_pruef_len(cx, fn, "Wr", n_Wr, s) != SL_OK ||
        slc_pruef_len(cx, fn, "rs", n_rs, n) != SL_OK || slc_pruef_len(cx, fn, "expo", n_expo, n) != SL_OK ||
        slc_pruef_prod(cx, fn, "W", n, k + 1, &s) != SL_OK || slc_pruef_cap(cx, fn, "W", cap_W, s) != SL_OK)
        return cx->status;
    for (j = 0; j < k; j++)
        for (i = 0; i < n; i++) {
            double a = Wr[j * n + i];
            if (regel == 1 && rs[i] > 0) a = a / rs[i];          /* Ziel für das Depot: Risikoteil auf Summe 1 */
            const double v = a * expo[i];
            W[j * n + i] = v < 0 ? 0.0 : v;
        }
    for (i = 0; i < n; i++) {
        const double p = expo[i] * (regel == 1 && rs[i] > 0 ? 1.0 : rs[i]);
        const double v = 1 - p;
        W[k * n + i] = v < 0 ? 0.0 : v;
    }
    return SL_OK;
}

int sl_tac_blend(sl_ctx *cx, int64_t n, int64_t nout, int64_t nterm, const int *col, int64_t n_share,
                 const double *share, int64_t n_w, const int64_t *n_je_w, const double *const *w, int64_t cap_W,
                 double *W)
{
    static const char *fn = "sl_tac_blend";
    int64_t i, t, s;
    if (n < 0 || nout < 0 || nterm < 0) return sl_fail(cx, SL_EARG, "interner Fehler: tac_blend");
    if (slc_pruef_len(cx, fn, "share", n_share, nterm) != SL_OK ||
        pruef_zeiger(cx, fn, "w", n_w, n_je_w, nterm, n) != SL_OK ||
        slc_pruef_prod(cx, fn, "W", n, nout, &s) != SL_OK || slc_pruef_cap(cx, fn, "W", cap_W, s) != SL_OK)
        return cx->status;
    for (t = 0; t < nterm; t++) if (col[t] < 1 || col[t] > nout) return sl_fail(cx, SL_EARG, "interner Fehler: tac_blend");
    int64_t k;
    for (k = 0; k < nout; k++) {   /* je Feld eine Summe über die Regeln dieser Spalte (Reihenfolge der Regeln) */
        for (i = 0; i < n; i++) {
            slc_acc o;
            slc_acc_init(&o, 0.0);
            for (t = 0; t < nterm; t++) if (col[t] == k + 1) slc_acc_add(&o, share[t] * w[t][i]);
            W[k * n + i] = slc_acc_val(&o);
        }
    }
    return SL_OK;
}

int sl_tac_glide(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel, int64_t k,
                 const double *f, int64_t n_t, const double *t, double s, double e, int64_t cap_W, double *W)
{
    static const char *fn = "sl_tac_glide";
    Mem mem;
    int64_t *r0, m0 = 0, m = 0, i, j, nk;
    double *M;
    int st;
    if (n < 1 || k < 0) return sl_fail(cx, SL_EARG, "interner Fehler: tac_glide");
    if (pruef_opt(cx, fn, "handel", handel, n_handel, n) != SL_OK || slc_pruef_len(cx, fn, "t", n_t, k) != SL_OK ||
        slc_pruef_prod(cx, fn, "W", n, k, &nk) != SL_OK || slc_pruef_cap(cx, fn, "W", cap_W, nk) != SL_OK)
        return cx->status;
    if ((st = perioden(cx, mem, n, day, unit, &r0, &m0, handel)) != SL_OK) return st;
    /* unique(c(1, Periodenenden)) */
    {
        int64_t *u = (int64_t *) mem.get(sizeof(int64_t) * (size_t) (m0 + 1));
        if (!u) return sl_fail(cx, SL_ENOMEM, "tac_glide: kein Speicher");
        u[m++] = 1;
        for (i = 0; i < m0; i++) if (r0[i] != 1) u[m++] = r0[i];
        r0 = u;
    }
    M = (double *) mem.get(sizeof(double) * (size_t) (m * k > 0 ? m * k : 1));
    if (!M) return sl_fail(cx, SL_ENOMEM, "tac_glide: kein Speicher");
    for (i = 0; i < m; i++) {
        const double d = day[r0[i] - 1];
        double p;
        if (e > s) { p = (d - s) / (e - s); p = pmin1(1, pmax1(0, p)); }
        else p = d >= s ? 1.0 : 0.0;
        for (j = 0; j < k; j++) M[j * m + i] = (1 - p) * f[j] + p * t[j];
    }
    return halten(cx, mem, n, m, r0, k, M, W);
}

int sl_tac_lag(sl_ctx *cx, int64_t n, const double *day, int64_t nw, const double *wday, int64_t k, int64_t n_Wall,
               const double *Wall, int64_t kh, int64_t n_handel, const int *handel, int64_t lag, int rebal_unit,
               int64_t ndca, int64_t n_dca_day, const double *dca_day, int regel, int64_t cap_W, double *W,
               int *change, int *ev, int64_t *switches, double *w0, int64_t *src)
{
    static const char *fn = "sl_tac_lag";
    Mem mem;
    int64_t *pos, i, j, c, *eff = NULL, sw = 0, ls;
    double *X, *col, *d, s;
    int st, sw_na = 0;
    if (n < 1 || nw < 0 || k < 1 || lag < 0 || (kh != 1 && kh != k) || rebal_unit < -1 || rebal_unit > 4 || ndca < 0
        || (regel != 0 && regel != 1) || (regel == 1 && kh != 1))
        return sl_fail(cx, SL_EARG, "interner Fehler: tac_lag");
    if (slc_pruef_prod(cx, fn, "Wall", nw, k, &ls) != SL_OK || slc_pruef_len(cx, fn, "Wall", n_Wall, ls) != SL_OK ||
        slc_pruef_prod(cx, fn, "handel", n, kh, &ls) != SL_OK ||
        pruef_opt(cx, fn, "handel", handel, n_handel, ls) != SL_OK ||
        slc_pruef_len(cx, fn, "dca_day", n_dca_day, ndca) != SL_OK ||
        slc_pruef_prod(cx, fn, "W", n, k, &ls) != SL_OK || slc_pruef_cap(cx, fn, "W", cap_W, ls) != SL_OK)
        return cx->status;
    pos = (int64_t *) mem.get(sizeof(int64_t) * (size_t) n);
    X = (double *) mem.get(sizeof(double) * (size_t) (n * k));
    col = (double *) mem.get(sizeof(double) * (size_t) n);
    d = (double *) mem.get(sizeof(double) * (size_t) (n > 1 ? (n - 1) * k : 1));
    if (!pos || !X || !col || !d) return sl_fail(cx, SL_ENOMEM, "tac_lag: kein Speicher");
    if ((st = sl_kal_match(cx, n, day, nw, wday, pos)) != SL_OK) return st;
    for (j = 0; j < k; j++) {                         /* Zielgewicht je Tag, fehlende Tage fortgeschrieben */
        for (i = 0; i < n; i++) col[i] = pos[i] > 0 ? Wall[j * nw + pos[i] - 1] : SLR_NA;
        if (j == 0 && src) {                          /* Herkunft der ersten Spalte (Zeilennamen) */
            int64_t first = -1, last = -1, nok = 0;
            for (i = 0; i < n; i++) if (!std::isnan(col[i])) { if (first < 0) first = i; nok++; }
            for (i = 0; i < n; i++) {
                if (!std::isnan(col[i])) last = i;
                src[i] = nok == 0 ? pos[i] : pos[last >= 0 ? last : first];
            }
        }
        if ((st = sl_kal_spalte(cx, n, col, SL_ROLLE_STUFE, SL_FUELL_LOCF, X + j * n, NULL)) != SL_OK) return st;
    }
    /* seit 1.7.0 (regel 1): ein Zielgewicht gilt erst ab einem Handelstag; an Tagen ohne Handel der Wert des letzten
     * Handelstags (davor der eigene), damit eine Entscheidung nur zu einem Schlusskurs entsteht (gleich für jede
     * Tabellenform) */
    if (regel == 1 && handel) {
        int64_t last = -1;
        for (i = 0; i < n; i++) {
            if (handel[i]) { last = i; continue; }
            if (last < 0) continue;
            for (j = 0; j < k; j++) X[j * n + i] = X[j * n + last];
            if (src) src[i] = src[last];
        }
    }
    if (lag > 0) {
        eff = (int64_t *) mem.get(sizeof(int64_t) * (size_t) (n * kh));
        if (!eff) return sl_fail(cx, SL_ENOMEM, "tac_lag: kein Speicher");
        if ((st = sl_kal_termin(cx, n, kh, handel ? n * kh : 0, handel, n, NULL, lag, n * kh, eff)) != SL_OK)
            return st;
        for (j = 0; j < k; j++) {
            const int64_t *e = eff + (kh == 1 ? 0 : j * n);
            for (i = 0; i < n; i++) {
                c = zahl_bis(n, e, i + 1);
                W[j * n + i] = X[j * n + (c > 1 ? c : 1) - 1];
                if (j == 0 && src) pos[i] = src[(c > 1 ? c : 1) - 1];
            }
        }
        if (src) memcpy(src, pos, sizeof(int64_t) * (size_t) n);
    } else memcpy(W, X, sizeof(double) * (size_t) (n * k));
    /* Wechsel: Summe |W[i] - W[i-1]| > 1e-10 */
    for (j = 0; j < k; j++)
        for (i = 1; i < n; i++) {
            const double a = W[j * n + i], b = W[j * n + i - 1];
            d[j * (n - 1) + i - 1] = std::fabs(a - b);
        }
    change[0] = 0;
    if (n > 1 && slc_r_rowsums(n - 1, k, d, 0, 0, col) != 0) return sl_fail(cx, SL_ENOMEM, "tac_lag: kein Speicher");
    for (i = 1; i < n; i++) {
        if (std::isnan(col[i - 1])) { change[i] = NA_INT; sw_na = 1; }
        else { change[i] = col[i - 1] > 1e-10; sw += change[i]; }
    }
    *switches = sw_na ? -1 : sw;
    for (i = 0; i < n; i++) ev[i] = change[i];
    if (rebal_unit >= 0) {                            /* regel 1: letzter Handelstag der Periode */
        int64_t *r0, m0 = 0;
        if ((st = perioden(cx, mem, n, day, rebal_unit, &r0, &m0, regel == 1 ? handel : NULL)) != SL_OK) return st;
        for (i = 0; i < m0; i++) ev[r0[i] - 1] = 1;
    }
    for (i = 0; i < ndca; i++) {                      /* Sparplantag auf die nächste Zeile (regel 1: Handelstag) */
        c = zahl_bis_d(n, day, dca_day[i] - 1e-9) + 1;
        if (regel == 1 && handel) while (c <= n && !handel[c - 1]) c++;
        if (c <= n) ev[c - 1] = 1;
    }
    ev[0] = 0;
    for (j = 0; j < k; j++) { const double v = W[j * n]; w0[j] = std::isnan(v) ? v : (v > TAC_W_MIN ? v : TAC_W_MIN); }
    s = sl_r_sum(k, w0, 0);
    for (j = 0; j < k; j++) w0[j] = w0[j] / s;
    return SL_OK;
}

} // extern "C"
