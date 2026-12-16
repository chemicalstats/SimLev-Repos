/* core/slc_abh_vine.cpp – Vine-Copulas (SimLev core, seit 1.6.6)
 *
 * Verfahren:
 *   Reguläre Vine auf d Reihen (Aas et al. 2009; Czado 2019, Kap. 5): Bäume T_1 ... T_{d-1}; T_1 hat die Reihen als
 *     Knoten, T_t die Kanten von T_{t-1}; zwei Knoten von T_t sind nur verbindbar, wenn ihre Kanten in T_{t-1} einen
 *     Knoten teilen (Nähebedingung). Kante (a, b | D) trägt die Paar-Copula C(u_{a|D}, u_{b|D}) (vereinfachende
 *     Annahme); Daten der Knoten von T_{t+1}: u_{a|D,b} = h1(u_{a|D} | u_{b|D}), u_{b|D,a} = h2(u_{b|D} | u_{a|D})
 *     (core/slc_abh_cop.h), auf [1e-10, 1 - 1e-10] begrenzt.
 *   Kandidaten je Baum in fester Nummerierung: T_1 Paare (i, j), i < j, lexikografisch; T_t Paare (p, q), p < q, der
 *     Kanten von T_{t-1} mit gemeinsamem Knoten; Copula-Reihenfolge var1 = bedingte Reihe aus p, var2 aus q. Die
 *     gewählten Kanten eines Baums tragen die Nummern in dieser Reihenfolge.
 *   Baumwahl: R-Vine nach Dißmann et al. (2013): maximaler Spannbaum (Kruskal) über |tau| (Kendalls tau-b der
 *     Knotendaten), Kanten sortiert nach (|tau| absteigend, Kandidatennummer aufsteigend); C-Vine (Czado, Schepsmeier &
 *     Min 2012): Wurzel je Baum der Knoten mit der größten Summe |tau| zu den übrigen (Gleichstand: kleinste Nummer)
 *     oder die vorgegebene Wurzelfolge; D-Vine: Pfad in T_1 mit größter Summe |tau| (bis SL_VINE_DEXACT Reihen exakt
 *     mit dynamischer Programmierung über Teilmengen nach Held & Karp 1962, unter gleich guten der lexikografisch
 *     kleinste; darüber nächster Nachbar von jedem Start mit 2-opt, Hinweis) oder der vorgegebene Pfad.
 *   Gekürzte Bäume (t > trunc; Brechmann, Czado & Aas 2012): Unabhängigkeit, Struktur ohne tau (alle Gewichte 0).
 *   Schätzung sequentiell Baum für Baum (Aas et al. 2009): je Kante Auswahl unter den Kandidaten nach AIC oder BIC
 *     (sl_cop_select; Unabhängigkeit immer Kandidat mit Kriterium 0, feste Reihenfolge Familie 0 ... 9, Rotation 0,
 *     180, 90, 270, nur ein echt kleineres Kriterium ersetzt); Rotation SL_VINE_ROT_AUTO: 0/180 bei tau >= 0, sonst
 *     90/270; optional Unabhängigkeitstest (Genest & Favre 2007), bei p > Niveau Unabhängigkeit
 *     ohne Anpassung. Kante mit nicht bestimmbarem tau (konstante Knotendaten): Unabhängigkeit. Seit 1.7.0 gelten
 *     Log-Likelihood, AIC und BIC einer Kante an den gezeigten Parametern (SL_COP_FIT_ZEIGEN: t mit nu > 500 an
 *     (rho, 500), wie copula_fit); edge der Kante ist das Bitfeld von sl_cop_fit.
 *   Kendalls tau-b: ganzzahlige Zählung in O(n log n) (Knight 1966), Quotient in doppelter double-Genauigkeit
 *     (Dekker 1971); seit 1.6.6 die eine Fassung (slc_kendall_tau_b), auch für kendall_tau_core
 *     (core/slk_por_research.h) und damit .kendall der Sprachen.
 *   R-Vine-Matrix (Dißmann et al. 2013, Abschnitt 2): durch Abschälen von oben: die bedingte Reihe der obersten Kante
 *     mit der kleineren Nummer kommt auf die Diagonale (Spalte 1), dann die Elternkante ohne sie, usw.; Spalte i,
 *     Zeile k > i: Partner im Baum d - k + 1.
 *   Ziehreihenfolge mit Stress (Skizze CO §5): jede Ziehreihenfolge einer Vine ist ein Pfad von
 *     der obersten Kante abwärts über je eine Elternkante bis T_1 (2^(d-1) Reihenfolgen; Cooke, Kurowicka & Wilson
 *     2015). Die Stress-Reihe mit dem schmalsten Band steht vorn; unter den übrigen Pfaden der mit den frühesten
 *     Positionen der weiteren Stress-Reihen (absteigend sortierte Positionen lexikografisch klein; dynamische
 *     Programmierung über die Kanten, Gleichstand: erste Elternkante).
 *   Simulation (inverse Rosenblatt-Transformation; Aas et al. 2009, Dißmann et al. 2013, Czado 2019, Kap. 6): je
 *     Ziehung w ~ U(0, 1)^d in Ziehreihenfolge o_1 ... o_d; u_{o_1} = w_1 (Stress: lo + (hi - lo) w_1); für o_j die
 *     Kanten e_1 ... e_{j-1} mit o_j bedingt und Menge in {o_1 ... o_j}: von w_j abwärts j - 1 Umkehrungen h^-1,
 *     danach vorwärts die h-Werte der Partner, die spätere Reihen brauchen. Blockweise (zeilenweise Ziehung, Treffer in
 *     Ziehreihenfolge), je Zeile ohne Zustand: Ergebnis unabhängig von Threads und Blockgröße; verworfene Ziehungen
 *     verbrauchen alle d Zahlen.
 * Quellen:    Aas, K., Czado, C., Frigessi, A., Bakken, H. (2009). Pair-copula constructions of multiple dependence.
 *               Insurance: Mathematics and Economics 44(2), 182–198.
 *             Brechmann, E. C., Czado, C., Aas, K. (2012). Truncated regular vines in high dimensions with
 *               application to financial data. Canadian Journal of Statistics 40(1), 68–85.
 *             Cooke, R. M., Kurowicka, D., Wilson, K. (2015). Sampling, conditionalizing, counting, merging, searching
 *               regular vines. Journal of Multivariate Analysis 138, 4–18.
 *             Czado, C. (2019). Analyzing Dependent Data with Vine Copulas. Springer (Lecture Notes in Statistics 222).
 *             Czado, C., Schepsmeier, U., Min, A. (2012). Maximum likelihood estimation of mixed C-vines with
 *               application to exchange rates. Statistical Modelling 12(3), 229–255.
 *             Dißmann, J., Brechmann, E. C., Czado, C., Kurowicka, D. (2013). Selecting and estimating regular vine
 *               copulae and application to financial returns. Computational Statistics & Data Analysis 59, 52–69.
 *             Genest, C., Favre, A.-C. (2007). Journal of Hydrologic Engineering 12(4), 347–368.
 *             Held, M., Karp, R. M. (1962). A dynamic programming approach to sequencing problems. Journal of the
 *               Society for Industrial and Applied Mathematics 10(1), 196–210.
 *             Knight, W. R. (1966). Journal of the American Statistical Association 61(314), 436–439.
 *             Kruskal, J. B. (1956). On the shortest spanning subtree of a graph and the traveling salesman problem.
 *               Proceedings of the American Mathematical Society 7(1), 48–50.
 * Konstanten: Blockgröße 4096 Zeilen (kleiner bei großem d), Obergrenze 5e7 Ziehungen (wie scenario_copula).
 * Reinraum:   eigener SimLev-Code nach den Quellen; kein Code aus VineCopula, vinecopulib oder pyvinecopulib.
 * Prüforakel: VineCopula, rvinecopulib, pyvinecopulib (Baumwahl, Log-Likelihood, Simulation; nur Tests).
 */
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_abh_cop.h"
#include "slc_abh_vine.h"
#include "slc_gpa_prep.h"

#include <float.h>
#include <stdlib.h>
#include <string.h>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto VINE_DPATH_TOL = 1e-12;
static constexpr auto VINE_BLOCK_MIN = 256;
static constexpr auto VINE_BLOCK_SPEICHER = 4e6;
static constexpr auto VINE_DR_MAX = 5e7;


static const double UMAX_ = 1 - SL_COP_UMIN;
static inline double clamp_(double u) { return u < SL_COP_UMIN ? SL_COP_UMIN : (u > UMAX_ ? UMAX_ : u); }

/* ── Mengen als Bitfelder (W Wörter) ── */

static inline void ms_set(uint64_t *m, int i) { m[i >> 6] |= (uint64_t) 1 << (i & 63); }
static inline int ms_has(const uint64_t *m, int i) { return (int) ((m[i >> 6] >> (i & 63)) & 1u); }
static int ms_eq(const uint64_t *a, const uint64_t *b, int W)
{
    int i;
    for (i = 0; i < W; i++) if (a[i] != b[i]) return 0;
    return 1;
}
static int ms_sub(const uint64_t *a, const uint64_t *b, int W)   /* a Teilmenge von b */
{
    int i;
    for (i = 0; i < W; i++) if (a[i] & ~b[i]) return 0;
    return 1;
}

/* ── Kendalls tau-b: die eine Fassung des Kerns (auch kendall_tau_core in slk_por_research.h, seit 1.6.6) ── */

typedef struct { double hi, lo; } dd_t;
static inline dd_t fast_two_sum_(double a, double b) { dd_t r; r.hi = a + b; r.lo = b - (r.hi - a); return r; }
static inline void split_(double a, double *hi, double *lo) { double c = 134217729.0 * a; *hi = c - (c - a); *lo = a - *hi; }
static inline dd_t two_prod_(double a, double b)
{
    double ah, al, bh, bl;
    dd_t r;
    r.hi = a * b;
    split_(a, &ah, &al); split_(b, &bh, &bl);
    r.lo = ((ah * bh - r.hi) + ah * bl + al * bh) + al * bl;
    return r;
}
static inline dd_t from_ll_(long long v) { dd_t r; r.hi = (double) v; r.lo = (double) (v - (long long) r.hi); return r; }
static double kt_ratio_(long long num, long long A, long long B)
{
    const dd_t a = from_ll_(A), b = from_ll_(B), z = from_ll_(num);
    dd_t p = two_prod_(a.hi, b.hi), q, sq, t;
    double s0, t0, rem;
    p = fast_two_sum_(p.hi, p.lo + ((a.hi * b.lo + a.lo * b.hi) + a.lo * b.lo));
    s0 = sqrt(p.hi);
    q = two_prod_(s0, s0);
    sq = fast_two_sum_(s0, (((p.hi - q.hi) - q.lo) + p.lo) / (2.0 * s0));
    t0 = z.hi / sq.hi;
    t = two_prod_(t0, sq.hi);
    rem = (((z.hi - t.hi) - t.lo) - t0 * sq.lo) + z.lo;
    return t0 + rem / sq.hi;
}

/* Indizes stabil nach (x, y) aufsteigend sortieren (Mischen von unten) */
static void sort_xy_(int64_t n, const double *x, const double *y, int64_t *a, int64_t *b)
{
    int64_t w, lo, i, j, k, mid, hi;
    int64_t *src = a, *dst = b, *t;
    for (i = 0; i < n; i++) a[i] = i;
    for (w = 1; w < n; w *= 2) {
        for (lo = 0; lo < n; lo += 2 * w) {
            mid = lo + w < n ? lo + w : n; hi = lo + 2 * w < n ? lo + 2 * w : n;
            i = lo; j = mid; k = lo;
            while (i < mid && j < hi) {
                int64_t p = src[i], q = src[j];
                if (x[q] < x[p] || (x[q] == x[p] && y[q] < y[p])) { dst[k++] = q; j++; }
                else { dst[k++] = p; i++; }
            }
            while (i < mid) dst[k++] = src[i++];
            while (j < hi) dst[k++] = src[j++];
        }
        t = src; src = dst; dst = t;
    }
    if (src != a) memcpy(a, src, sizeof(int64_t) * (size_t) n);
}

/* Fehlstände beim Sortieren von y (Mischen von unten; gleiche Zahl wie merge_count) */
static long long inv_count_(int64_t n, double *y, double *buf)
{
    int64_t w, lo, i, j, k, mid, hi;
    double *src = y, *dst = buf, *t;
    long long s = 0;
    for (w = 1; w < n; w *= 2) {
        for (lo = 0; lo < n; lo += 2 * w) {
            mid = lo + w < n ? lo + w : n; hi = lo + 2 * w < n ? lo + 2 * w : n;
            i = lo; j = mid; k = lo;
            while (i < mid && j < hi) {
                if (src[j] < src[i]) { dst[k++] = src[j++]; s += mid - i; }
                else dst[k++] = src[i++];
            }
            while (i < mid) dst[k++] = src[i++];
            while (j < hi) dst[k++] = src[j++];
        }
        t = src; src = dst; dst = t;
    }
    if (src != y) memcpy(y, src, sizeof(double) * (size_t) n);
    return s;
}

/* tau-b; NaN bei weniger als 2 Werten, NaN in den Daten oder ohne Streuung. ib: 2 n, db: 2 n (slc_gkx_internal.h) */
double slc_kendall_tau_b(int64_t n, const double *x, const double *y, int64_t *ib, double *db)
{
    long long n1 = 0, n2 = 0, n3 = 0, tx = 1, txy = 1, ty = 1, sw, n0, num, A, B;
    int64_t i;
    double *ys = db, *buf = db + n;
    if (n < 2) return NAN;
    for (i = 0; i < n; i++) if (isnan(x[i]) || isnan(y[i])) return NAN;
    sort_xy_(n, x, y, ib, ib + n);
    for (i = 0; i < n; i++) ys[i] = y[ib[i]];
    for (i = 1; i < n; i++) {
        if (x[ib[i]] == x[ib[i - 1]]) { ++tx; if (y[ib[i]] == y[ib[i - 1]]) ++txy; else { n3 += txy * (txy - 1) / 2; txy = 1; } }
        else { n1 += tx * (tx - 1) / 2; n3 += txy * (txy - 1) / 2; tx = 1; txy = 1; }
    }
    n1 += tx * (tx - 1) / 2; n3 += txy * (txy - 1) / 2;
    sw = inv_count_(n, ys, buf);
    for (i = 1; i < n; i++) { if (ys[i] == ys[i - 1]) ++ty; else { n2 += ty * (ty - 1) / 2; ty = 1; } }
    n2 += ty * (ty - 1) / 2;
    n0 = (long long) n * (n - 1) / 2;
    num = (n0 - n1) - n2 + n3 - 2 * sw; A = n0 - n1; B = n0 - n2;
    if (A <= 0 || B <= 0) return NAN;
    return kt_ratio_(num, A, B);
}

/* ── Vine im Speicher ── */

typedef struct {
    int tree, a, b;          /* Baum (1-basiert), var1, var2 (0-basiert) */
    int l, r;                /* Endpunkte im eigenen Baum (lokale Knotennummern) */
    int pl, pr;              /* Elternkanten (global), Baum 1: -1 */
    int fam, rot, npar, edge, row, col;
    double par[2], tau, ll, aic, bic, lam[2];
    uint64_t *cs, *gs;       /* Gesamt- und Bedingungsmenge */
} ve_t;

typedef struct {
    int d, W, ne;
    int *toff;               /* toff[t] = erste Kante von Baum t (t = 1 ... d - 1), toff[d] = ne */
    ve_t *E;
    uint64_t *pool;
} vine_t;

static void vine_free_(vine_t *V)
{
    free(V->E); free(V->pool); free(V->toff);
    memset(V, 0, sizeof *V);
}

static int vine_alloc_(vine_t *V, int d)
{
    int t, i;
    memset(V, 0, sizeof *V);
    V->d = d; V->W = (d + 63) / 64; V->ne = d * (d - 1) / 2;
    V->E = (ve_t *) calloc((size_t) V->ne, sizeof(ve_t));
    V->pool = (uint64_t *) calloc((size_t) V->ne * 2 * (size_t) V->W, sizeof(uint64_t));
    V->toff = (int *) calloc((size_t) d + 1, sizeof(int));
    if (!V->E || !V->pool || !V->toff) { vine_free_(V); return 0; }
    for (i = 0; i < V->ne; i++) {
        V->E[i].cs = V->pool + (size_t) i * 2 * V->W; V->E[i].gs = V->E[i].cs + V->W;
        V->E[i].pl = V->E[i].pr = -1; V->E[i].row = V->E[i].col = -1;
    }
    V->toff[1] = 0;
    for (t = 2; t <= d; t++) V->toff[t] = V->toff[t - 1] + (d - t + 1);
    return 1;
}

/* Kante in Baum t mit x bedingt und Gesamtmenge = m (exakt) bzw. Teilmenge von m (sub = 1); -1, wenn keine */
static int find_edge_(const vine_t *V, int t, int x, const uint64_t *m, int sub)
{
    int i;
    for (i = V->toff[t]; i < V->toff[t + 1]; i++) {
        const ve_t *e = &V->E[i];
        if ((e->a == x || e->b == x) && (sub ? ms_sub(e->cs, m, V->W) : ms_eq(e->cs, m, V->W))) return i;
    }
    return -1;
}

/* Matrix (0-basierte Einträge, -1 leer) aus einer Ziehreihenfolge o[0 .. d-1] (o[0] zuerst gezogen); setzt row/col
 * der Kanten; 0, wenn die Reihenfolge nicht zur Vine passt */
static int build_matrix_(vine_t *V, const int *o, int *M)
{
    const int d = V->d, W = V->W;
    uint64_t *R = (uint64_t *) calloc((size_t) W, sizeof(uint64_t));
    int i, t, ok = 1;
    if (!R) return 0;
    for (i = 0; i < d * d; i++) M[i] = -1;
    for (i = 0; i < d; i++) ms_set(R, o[i]);
    for (i = 0; i < d && ok; i++) {          /* Spalte i: M[i,i] = o[d-1-i], R = {o[0 .. d-1-i]} */
        const int v = o[d - 1 - i];
        M[i + i * d] = v;
        for (t = 1; t <= d - 1 - i; t++) {
            int e = find_edge_(V, t, v, R, 1), k = d - t;
            if (e < 0) { ok = 0; break; }
            M[k + i * d] = V->E[e].a == v ? V->E[e].b : V->E[e].a;
            V->E[e].row = k; V->E[e].col = i;
        }
        R[v >> 6] &= ~((uint64_t) 1 << (v & 63));
    }
    free(R);
    return ok;
}

/* Standard-Ziehreihenfolge: Abschälen von oben, die kleinere Nummer auf die Diagonale */
static void default_order_(const vine_t *V, int *o)
{
    const int d = V->d;
    int i, cur = V->ne - 1;   /* oberste Kante (Baum d - 1) */
    for (i = 0; i < d - 1; i++) {
        const ve_t *e = &V->E[cur];
        int x = e->a < e->b ? e->a : e->b, y = e->a < e->b ? e->b : e->a;
        o[d - 1 - i] = x;
        if (i == d - 2) { o[0] = y; break; }
        /* Elternkante ohne x */
        cur = ms_has(V->E[e->pl].cs, x) ? e->pr : e->pl;
    }
}

/* ── Kandidaten je Kante ── */

static int rotrank_(int r) { return r == 0 ? 0 : r == 180 ? 1 : r == 90 ? 2 : 3; }
static int radial_(int f) { return f == SL_COP_INDEP || f == SL_COP_GAUSS || f == SL_COP_T || f == SL_COP_FRANK; }

static int expand_(int nc, const int *cfam, const int *crot, double tau, int *of, int *orot)
{
    int k = 0, i, j;
    of[k] = SL_COP_INDEP; orot[k] = 0; k++;
    for (i = 0; i < nc; i++) {
        int f = cfam[i], r = crot[i];
        if (r == SL_VINE_ROT_AUTO) {
            if (radial_(f)) { of[k] = f; orot[k] = 0; k++; }
            else if (tau >= 0) { of[k] = f; orot[k] = 0; k++; of[k] = f; orot[k] = 180; k++; }
            else { of[k] = f; orot[k] = 90; k++; of[k] = f; orot[k] = 270; k++; }
        } else { of[k] = f; orot[k] = r; k++; }
    }
    /* sortieren (Einfügen; wenige Einträge) und doppelte entfernen */
    for (i = 1; i < k; i++) {
        int f = of[i], r = orot[i];
        j = i - 1;
        while (j >= 0 && (of[j] > f || (of[j] == f && rotrank_(orot[j]) > rotrank_(r)))) { of[j + 1] = of[j]; orot[j + 1] = orot[j]; j--; }
        of[j + 1] = f; orot[j + 1] = r;
    }
    j = 0;
    for (i = 0; i < k; i++) if (i == 0 || of[i] != of[j - 1] || orot[i] != orot[j - 1]) { of[j] = of[i]; orot[j] = orot[i]; j++; }
    return j;
}

static void set_indep_(ve_t *e)
{
    e->fam = SL_COP_INDEP; e->rot = 0; e->npar = 0; e->edge = 0;
    e->par[0] = e->par[1] = NAN; e->ll = 0.0; e->aic = 0.0; e->bic = 0.0; e->lam[0] = e->lam[1] = 0.0;
}

/* ── D-Vine: Pfad in T_1 ── */

/* exakt (Held-Karp): g[S * d + v] = größte Summe eines Pfads ab v durch genau S */
static int dpath_exact_(int d, const double *w, int *path)
{
    const int64_t NS = (int64_t) 1 << d;
    double *g = (double *) malloc(sizeof(double) * (size_t) (NS * d));
    int64_t S;
    int v, u, i;
    if (!g) return 0;
    for (S = 1; S < NS; S++) {
        for (v = 0; v < d; v++) {
            double best = -INFINITY;
            int64_t S1;
            if (!((S >> v) & 1)) { g[S * d + v] = -INFINITY; continue; }
            S1 = S & ~((int64_t) 1 << v);
            if (S1 == 0) { g[S * d + v] = 0.0; continue; }
            for (u = 0; u < d; u++) if ((S1 >> u) & 1) {
                double c = w[v * d + u] + g[S1 * d + u];
                if (c > best) best = c;
            }
            g[S * d + v] = best;
        }
    }
    {
        int64_t Sall = NS - 1, Sc;
        double bv = -INFINITY;
        int cur = 0;
        for (v = 0; v < d; v++) if (g[Sall * d + v] > bv) { bv = g[Sall * d + v]; cur = v; }
        path[0] = cur; Sc = Sall;
        for (i = 1; i < d; i++) {
            int64_t S1 = Sc & ~((int64_t) 1 << cur);
            int nx = -1;
            for (u = 0; u < d; u++) if ((S1 >> u) & 1) {
                if (w[cur * d + u] + g[S1 * d + u] == g[Sc * d + cur]) { nx = u; break; }
            }
            if (nx < 0) { free(g); return 0; }
            path[i] = nx; Sc = S1; cur = nx;
        }
    }
    free(g);
    return 1;
}

static double path_sum_(int d, const double *w, const int *p)
{
    slc_sum s = 0.0;
    int i;
    for (i = 0; i + 1 < d; i++) s += w[p[i] * d + p[i + 1]];
    return s;
}

/* genähert: nächster Nachbar von jedem Start, dann 2-opt (erste Verbesserung über 1e-12); bester Pfad (echt größere
 * Summe), Richtung mit kleinerem Anfang */
static int dpath_approx_(int d, const double *w, int *path)
{
    int *p = (int *) malloc(sizeof(int) * (size_t) d * 2), *vis = p + d;
    double best = -INFINITY;
    int s, i, j;
    if (!p) return 0;
    for (s = 0; s < d; s++) {
        int cur = s, imp;
        for (i = 0; i < d; i++) vis[i] = 0;
        p[0] = s; vis[s] = 1;
        for (i = 1; i < d; i++) {
            int nx = -1;
            double bw = -INFINITY;
            for (j = 0; j < d; j++) if (!vis[j] && w[cur * d + j] > bw) { bw = w[cur * d + j]; nx = j; }
            p[i] = nx; vis[nx] = 1; cur = nx;
        }
        do {
            imp = 0;
            for (i = 0; i < d - 1 && !imp; i++) for (j = i + 1; j < d && !imp; j++) {
                slc_sum old = 0.0, neu = 0.0;
                if (i > 0) { old += w[p[i - 1] * d + p[i]]; neu += w[p[i - 1] * d + p[j]]; }
                if (j < d - 1) { old += w[p[j] * d + p[j + 1]]; neu += w[p[i] * d + p[j + 1]]; }
                if (neu - old > VINE_DPATH_TOL) {
                    int a = i, b = j;
                    while (a < b) { int t = p[a]; p[a] = p[b]; p[b] = t; a++; b--; }
                    imp = 1;
                }
            }
        } while (imp);
        {
            double sm = path_sum_(d, w, p);
            if (sm > best) { best = sm; memcpy(path, p, sizeof(int) * (size_t) d); }
        }
    }
    if (path[0] > path[d - 1]) for (i = 0, j = d - 1; i < j; i++, j--) { int t = path[i]; path[i] = path[j]; path[j] = t; }
    free(p);
    return 1;
}

/* ── Anpassung ── */

typedef struct {
    sl_ctx *cx;
    vine_t *V;
    int64_t n;
    const double *U;
    double *hprev;           /* h-Werte der Kanten des vorigen Baums: Kante k (lokal) -> hprev + 2 k n (var1), + n (var2) */
} fitw_t;

/* Daten der Reihe x im Knoten j von Baum t */
static const double *node_data_(fitw_t *F, int t, int j, int x)
{
    const ve_t *e;
    if (t == 1) return F->U + (int64_t) x * F->n;
    e = &F->V->E[F->V->toff[t - 1] + j];
    return F->hprev + (2 * (int64_t) j + (x == e->a ? 0 : 1)) * F->n;
}

static int uf_find_(int *p, int x) { while (p[x] != x) { p[x] = p[p[x]]; x = p[x]; } return x; }

/* Aufgaben (Kante, Kandidat) eines Baums: dynamisch verteilt (Zähler), jede schreibt nur ihr Ergebnis; Teil 0 (aufrufender
 * Thread) fragt den Benutzerabbruch ab und hält die übrigen an */
typedef struct {
    int64_t n;
    const int *fam, *rot;
    const double **dx, **dy;
    double *res;
    sl_ctx *cx, *main;
    int *st;
    int ntask, next, stop;
} ftask_t;

static int next_task_(int *ctr)
{
#if defined(__GNUC__) || defined(__clang__)
    return __atomic_fetch_add(ctr, 1, __ATOMIC_RELAXED);
#else
    return (*ctr)++;   /* ohne GNU-Erweiterungen nur einsträngig (sl_par_run ohne SLC_THREADS) */
#endif
}

static void ftask_run_(void *arg, int64_t lo, int64_t hi, int part)
{
    ftask_t *T = (ftask_t *) arg;
    (void) lo; (void) hi;
    for (;;) {
        int q;
        if (part == 0 && sl_interrupted(T->main)) {
#if defined(__GNUC__) || defined(__clang__)
            __atomic_store_n(&T->stop, 1, __ATOMIC_RELAXED);
#else
            T->stop = 1;
#endif
        }
#if defined(__GNUC__) || defined(__clang__)
        if (__atomic_load_n(&T->stop, __ATOMIC_RELAXED)) return;
#else
        if (T->stop) return;
#endif
        q = next_task_(&T->next);
        if (q >= T->ntask) return;
        T->st[q] = sl_cop_fit(&T->cx[q], T->fam[q], T->rot[q], SL_COP_FIT_ZEIGEN, T->n, T->dx[q], T->n, T->dy[q], 1,
                              SL_COP_R_LEN, T->res + (int64_t) q * SL_COP_R_LEN);
    }
}

int sl_vine_fit(sl_ctx *cx, int64_t n, int d, int64_t n_U, const double *U, int nc, const int *cfam, int64_t n_crot,
                const int *crot, int structure, int trunc, int crit, double level, int64_t n_order, const int *order,
                int nthreads, int64_t cap_matrix, int *matrix, int64_t cap_e_int, int *e_int, int64_t cap_e_given,
                int *e_given, int64_t cap_e_dbl, double *e_dbl, int64_t cap_taumat, double *taumat, int64_t cap_info,
                int *info)
{
    vine_t V;
    fitw_t F;
    int ne, t, i, j, st = SL_OK, gmax, flag = 0;
    int *cp = NULL, *cq = NULL, *cxv = NULL, *cyv = NULL, *sel = NULL, *ord = NULL, *uf = NULL, *idx = NULL,
        *tmpi = NULL, *M = NULL, *path = NULL;
    double *ctau = NULL, *cw = NULL, *db = NULL, *hcur = NULL, *wmat = NULL, *tres = NULL;
    int *eoff = NULL, *ecnt = NULL, *tfam = NULL, *trot = NULL, *tst = NULL;
    const double **tdx = NULL, **tdy = NULL;
    sl_ctx *tcx = NULL;
    int64_t maxtask;
    int64_t *ib = NULL;
    uint64_t *om = NULL;
    memset(&F, 0, sizeof F);   /* seit 1.6.6: ende gibt F.hprev frei, auch nach frühem goto */
    {   /* Längen vor jedem Zugriff (info wird gleich beschrieben); ne = d (d - 1) / 2 Kanten */
        static const char *fn = "sl_vine_fit";
        int64_t s, dd, ne2, gm = d - 2 > 1 ? d - 2 : 1;
        if (slc_pruef_prod(cx, fn, "U", n, d, &s) != SL_OK || slc_pruef_len(cx, fn, "U", n_U, s) != SL_OK ||
            slc_pruef_len(cx, fn, "crot", n_crot, nc) != SL_OK ||
            slc_pruef_len(cx, fn, "order", n_order, order ? d : 0) != SL_OK ||
            slc_pruef_prod(cx, fn, "matrix", d, d, &dd) != SL_OK ||
            slc_pruef_cap(cx, fn, "matrix", cap_matrix, dd) != SL_OK ||
            slc_pruef_prod(cx, fn, "e_int", d, d - 1, &ne2) != SL_OK ||
            slc_pruef_prod(cx, fn, "e_int", ne2 / 2, SL_VINE_I_LEN, &s) != SL_OK ||
            slc_pruef_cap(cx, fn, "e_int", cap_e_int, s) != SL_OK ||
            slc_pruef_prod(cx, fn, "e_given", ne2 / 2, gm, &s) != SL_OK ||
            slc_pruef_cap(cx, fn, "e_given", cap_e_given, s) != SL_OK ||
            slc_pruef_prod(cx, fn, "e_dbl", ne2 / 2, SL_VINE_D_LEN, &s) != SL_OK ||
            slc_pruef_cap(cx, fn, "e_dbl", cap_e_dbl, s) != SL_OK ||
            slc_pruef_cap(cx, fn, "taumat", cap_taumat, dd) != SL_OK ||
            slc_pruef_cap(cx, fn, "info", cap_info, 2) != SL_OK)
            return cx->status;
    }
    info[0] = info[1] = 0;
    if (n < 2 || d < 2 || nc < 0 || structure < 0 || structure > 2 || trunc < 0 || trunc > d - 1 ||
        (crit != SL_COP_AIC && crit != SL_COP_BIC && crit != SL_COP_BIC_AIC))
        return sl_fail(cx, SL_EARG, "vine_fit: Argumente ungueltig");
    for (i = 0; i < nc; i++)
        if (sl_cop_npar(cfam[i]) < 0 || cfam[i] == SL_COP_INDEP ||
            !(crot[i] == SL_VINE_ROT_AUTO || crot[i] == 0 || crot[i] == 90 || crot[i] == 180 || crot[i] == 270) ||
            (crot[i] > 0 && radial_(cfam[i])))
            return sl_fail(cx, SL_EARG, "vine_fit: Kandidat ungueltig");
    if (order) {
        int *seen = (int *) calloc((size_t) d, sizeof(int));
        if (!seen) return sl_fail(cx, SL_ENOMEM, "vine_fit: kein Speicher");
        for (i = 0; i < d; i++) {
            if (order[i] < 1 || order[i] > d || seen[order[i] - 1]) { free(seen); return sl_fail(cx, SL_EARG, "vine_fit: order ungueltig"); }
            seen[order[i] - 1] = 1;
        }
        free(seen);
    }
    if (!vine_alloc_(&V, d)) return sl_fail(cx, SL_ENOMEM, "vine_fit: kein Speicher");
    ne = V.ne;
    gmax = d - 2 > 1 ? d - 2 : 1;
    cp = (int *) malloc(sizeof(int) * (size_t) ne * 7);
    ctau = (double *) malloc(sizeof(double) * (size_t) ne * 2);
    ib = (int64_t *) malloc(sizeof(int64_t) * (size_t) (2 * n));
    db = (double *) malloc(sizeof(double) * (size_t) (2 * n));
    uf = (int *) malloc(sizeof(int) * (size_t) (3 * d + 2));
    M = (int *) malloc(sizeof(int) * (size_t) d * d);
    wmat = (double *) calloc((size_t) d * d, sizeof(double));
    om = (uint64_t *) calloc((size_t) V.W, sizeof(uint64_t));
    maxtask = (int64_t) (d - 1) * (2 * nc + 3);   /* höchstens d - 1 Kanten je Baum */
    eoff = (int *) malloc(sizeof(int) * (size_t) (2 * d + 2)); ecnt = eoff ? eoff + d + 1 : NULL;
    tfam = (int *) malloc(sizeof(int) * (size_t) (3 * maxtask)); trot = tfam ? tfam + maxtask : NULL; tst = tfam ? tfam + 2 * maxtask : NULL;
    tdx = (const double **) malloc(sizeof(double *) * (size_t) (2 * maxtask)); tdy = tdx ? tdx + maxtask : NULL;
    tres = (double *) malloc(sizeof(double) * (size_t) (maxtask * SL_COP_R_LEN));
    tcx = (sl_ctx *) malloc(sizeof(sl_ctx) * (size_t) maxtask);
    if (!cp || !ctau || !ib || !db || !uf || !M || !wmat || !om || !eoff || !tfam || !tdx || !tres || !tcx) {
        st = sl_fail(cx, SL_ENOMEM, "vine_fit: kein Speicher"); goto ende;
    }
    cq = cp + ne; cxv = cq + ne; cyv = cxv + ne; sel = cyv + ne; idx = sel + ne; tmpi = idx + ne;
    cw = ctau + ne;
    ord = uf + d; path = ord + d;
    F.cx = cx; F.V = &V; F.n = n; F.U = U; F.hprev = NULL;

    for (t = 1; t <= d - 1; t++) {
        const int m = d - t + 1, me = m - 1, tr = trunc > 0 && t > trunc;
        int nk = 0, ns = 0, k;
        /* Kandidaten */
        if (t == 1) {
            for (i = 0; i < d; i++) for (j = i + 1; j < d; j++) { cp[nk] = i; cq[nk] = j; cxv[nk] = i; cyv[nk] = j; nk++; }
        } else {
            for (i = 0; i < m; i++) for (j = i + 1; j < m; j++) {
                const ve_t *p = &V.E[V.toff[t - 1] + i], *q = &V.E[V.toff[t - 1] + j];
                if (p->l == q->l || p->l == q->r || p->r == q->l || p->r == q->r) {
                    cp[nk] = i; cq[nk] = j;
                    cxv[nk] = ms_has(q->cs, p->a) ? p->b : p->a;
                    cyv[nk] = ms_has(p->cs, q->a) ? q->b : q->a;
                    nk++;
                }
            }
        }
        /* tau der Kandidaten (Baum 1 immer: Matrix taumat; sonst für R- und C-Vine) */
        for (k = 0; k < nk; k++) ctau[k] = NAN;
        if (t == 1 || (!tr && structure != SL_VINE_DVINE)) {
            for (k = 0; k < nk; k++) {
                ctau[k] = slc_kendall_tau_b(n, node_data_(&F, t, cp[k], cxv[k]), node_data_(&F, t, cq[k], cyv[k]), ib, db);
                if (sl_interrupted(cx)) { st = SL_EINTR; goto ende; }
            }
        }
        for (k = 0; k < nk; k++) cw[k] = tr || isnan(ctau[k]) ? 0.0 : fabs(ctau[k]);
        if (t == 1) {
            for (i = 0; i < d; i++) taumat[i + i * d] = 1.0;
            for (k = 0; k < nk; k++) {
                taumat[cp[k] + cq[k] * d] = taumat[cq[k] + cp[k] * d] = ctau[k];
                wmat[cp[k] * d + cq[k]] = wmat[cq[k] * d + cp[k]] = cw[k];
            }
        }
        /* Auswahl der Kanten */
        if (structure == SL_VINE_RVINE) {
            /* Kruskal: Kandidaten nach (Gewicht absteigend, Nummer aufsteigend), Einfügen von unten (stabil) */
            int w, lo, a, b, c, *src = idx, *dst = tmpi, *tt;
            for (k = 0; k < nk; k++) idx[k] = k;
            for (w = 1; w < nk; w *= 2) {
                for (lo = 0; lo < nk; lo += 2 * w) {
                    int mid = lo + w < nk ? lo + w : nk, hi = lo + 2 * w < nk ? lo + 2 * w : nk, x = lo, y = mid, z = lo;
                    while (x < mid && y < hi) {
                        if (cw[src[y]] > cw[src[x]]) dst[z++] = src[y++];
                        else dst[z++] = src[x++];
                    }
                    while (x < mid) dst[z++] = src[x++];
                    while (y < hi) dst[z++] = src[y++];
                }
                tt = src; src = dst; dst = tt;
            }
            for (i = 0; i < m; i++) uf[i] = i;
            for (k = 0; k < nk && ns < me; k++) {
                c = src[k]; a = uf_find_(uf, cp[c]); b = uf_find_(uf, cq[c]);
                if (a != b) { uf[a] = b; sel[ns++] = c; }
            }
        } else if (structure == SL_VINE_CVINE) {
            int root = 0;
            if (order) {
                if (t == 1) root = order[0] - 1;
                else {
                    memset(om, 0, sizeof(uint64_t) * (size_t) V.W);
                    for (i = 0; i < t; i++) ms_set(om, order[i] - 1);
                    root = -1;
                    for (i = 0; i < m; i++) if (ms_eq(V.E[V.toff[t - 1] + i].cs, om, V.W)) { root = i; break; }
                    if (root < 0) { st = sl_fail(cx, SL_EARG, "vine_fit: Wurzelfolge passt nicht"); goto ende; }
                }
            } else {
                double bs = -1.0;
                for (i = 0; i < m; i++) {
                    slc_sum s = 0.0;
                    for (k = 0; k < nk; k++) if (cp[k] == i || cq[k] == i) s += cw[k];
                    if (s > bs) { bs = s; root = i; }
                }
            }
            for (k = 0; k < nk; k++) if (cp[k] == root || cq[k] == root) sel[ns++] = k;
        } else {
            if (t == 1) {
                if (order) for (i = 0; i < d; i++) path[i] = order[i] - 1;
                else if (d <= SL_VINE_DEXACT) { if (!dpath_exact_(d, wmat, path)) { st = sl_fail(cx, SL_ENOMEM, "vine_fit: kein Speicher"); goto ende; } }
                else { if (!dpath_approx_(d, wmat, path)) { st = sl_fail(cx, SL_ENOMEM, "vine_fit: kein Speicher"); goto ende; } info[0] = 1; }
                for (k = 0; k < nk; k++) {
                    for (i = 0; i + 1 < d; i++)
                        if ((path[i] == cp[k] && path[i + 1] == cq[k]) || (path[i] == cq[k] && path[i + 1] == cp[k])) { sel[ns++] = k; break; }
                }
            } else for (k = 0; k < nk; k++) sel[ns++] = k;
        }
        if (ns != me) { st = sl_fail(cx, SL_EARG, "vine_fit: Baum %d unvollstaendig", t); goto ende; }
        /* Kanten anlegen (sel aufsteigend: Kruskal liefert sie ungeordnet) */
        for (i = 1; i < ns; i++) { int v = sel[i]; j = i - 1; while (j >= 0 && sel[j] > v) { sel[j + 1] = sel[j]; j--; } sel[j + 1] = v; }
        for (k = 0; k < me; k++) {
            const int c = sel[k];
            ve_t *e = &V.E[V.toff[t] + k];
            e->tree = t; e->a = cxv[c]; e->b = cyv[c]; e->l = cp[c]; e->r = cq[c];
            if (t == 1) { ms_set(e->cs, e->a); ms_set(e->cs, e->b); }
            else {
                const ve_t *p = &V.E[V.toff[t - 1] + cp[c]], *q = &V.E[V.toff[t - 1] + cq[c]];
                e->pl = V.toff[t - 1] + cp[c]; e->pr = V.toff[t - 1] + cq[c];
                for (i = 0; i < V.W; i++) { e->cs[i] = p->cs[i] | q->cs[i]; e->gs[i] = p->cs[i] & q->cs[i]; }
            }
            e->tau = tr ? NAN : ctau[c];
        }
        /* Anpassung je Kante: alle (Kante, Kandidat) eines Baums als Aufgaben auf Threads (sl_cop_fit mit einem Thread,
         * eigener Kontext je Aufgabe), danach Auswahl je Kante in Kandidatenreihenfolge wie sl_cop_select */
        {
            int nt_task = 0, q;
            for (k = 0; k < me; k++) {
                ve_t *e = &V.E[V.toff[t] + k];
                const double *dx, *dy;
                eoff[k] = nt_task; ecnt[k] = 0;
                if (tr) { set_indep_(e); continue; }
                dx = node_data_(&F, t, e->l, e->a); dy = node_data_(&F, t, e->r, e->b);
                if (isnan(e->tau)) e->tau = slc_kendall_tau_b(n, dx, dy, ib, db);
                if (isnan(e->tau)) { set_indep_(e); continue; }
                if (level > 0) {
                    double stt, pv;
                    sl_cop_indep_test(n, e->tau, &stt, &pv);
                    if (pv > level) { set_indep_(e); continue; }
                }
                ecnt[k] = expand_(nc, cfam, crot, e->tau, tfam + nt_task, trot + nt_task);
                for (q = 0; q < ecnt[k]; q++) { tdx[nt_task + q] = dx; tdy[nt_task + q] = dy; }
                nt_task += ecnt[k];
            }
            if (nt_task > 0) {
                ftask_t T;
                T.n = n; T.fam = tfam; T.rot = trot; T.dx = tdx; T.dy = tdy; T.res = tres; T.cx = tcx; T.st = tst;
                T.ntask = nt_task; T.next = 0; T.stop = 0; T.main = cx;
                for (q = 0; q < nt_task; q++) { sl_ctx_init(&tcx[q]); tst[q] = -1; }
                sl_par_run(sl_par_threads(nthreads, nt_task, 1), sl_par_threads(nthreads, nt_task, 1), ftask_run_, &T);
                for (q = 0; q < nt_task; q++) {   /* Meldungen in Aufgabenreihenfolge */
                    int w;
                    for (w = 0; w < tcx[q].n_warn; w++) sl_warn(cx, "%s", tcx[q].warn[w]);
                    if (tst[q] < 0) { st = SL_EINTR; goto ende; }
                    if (tst[q] != SL_OK) { st = sl_fail(cx, tst[q], "%s", tcx[q].msg); goto ende; }
                }
                if (T.stop) { st = SL_EINTR; goto ende; }
            }
            for (k = 0; k < me; k++) {
                ve_t *e = &V.E[V.toff[t] + k];
                int best = 0;
                double bc = INFINITY;
                if (ecnt[k] == 0) continue;
                for (q = 0; q < ecnt[k]; q++) {
                    const double c = tres[(int64_t) (eoff[k] + q) * SL_COP_R_LEN + (crit == SL_COP_AIC ? SL_COP_R_AIC : SL_COP_R_BIC)];
                    if (q == 0 || c < bc) { best = q; bc = c; }
                }
                /* seit 1.7.1 SL_COP_BIC_AIC: ohne Unabhängigkeit nach BIC (Kandidat 0) die Familie mit kleinstem AIC
                 * unter den übrigen Kandidaten (Gleichstand: der frühere) */
                if (crit == SL_COP_BIC_AIC && best > 0) {
                    best = 1; bc = tres[(int64_t) (eoff[k] + 1) * SL_COP_R_LEN + SL_COP_R_AIC];
                    for (q = 2; q < ecnt[k]; q++) {
                        const double c = tres[(int64_t) (eoff[k] + q) * SL_COP_R_LEN + SL_COP_R_AIC];
                        if (c < bc) { best = q; bc = c; }
                    }
                }
                {
                    const double *r = tres + (int64_t) (eoff[k] + best) * SL_COP_R_LEN;
                    e->fam = tfam[eoff[k] + best]; e->rot = trot[eoff[k] + best];
                    e->par[0] = r[SL_COP_R_PAR1]; e->par[1] = r[SL_COP_R_PAR2];
                    e->npar = (int) r[SL_COP_R_K]; e->ll = -r[SL_COP_R_NLL]; e->aic = r[SL_COP_R_AIC]; e->bic = r[SL_COP_R_BIC];
                    e->edge = (int) r[SL_COP_R_EDGE]; if (r[SL_COP_R_FLAG] != 0) flag = 1;
                    e->lam[0] = e->lam[1] = 0.0;
                    if (e->npar > 0) {
                        st = sl_cop_tail(cx, e->fam, e->rot, (int64_t) (sizeof e->par / sizeof e->par[0]), e->par,
                                         (int64_t) (sizeof e->lam / sizeof e->lam[0]), e->lam);
                        if (st != SL_OK) goto ende;
                    }
                    if (e->fam == SL_COP_INDEP) set_indep_(e);   /* +0 statt -0 in der Log-Likelihood */
                }
            }
        }
        /* h-Werte für den nächsten Baum */
        if (t < d - 1 && !(trunc > 0 && t + 1 > trunc)) {
            hcur = (double *) malloc(sizeof(double) * (size_t) (2 * (int64_t) me * n));
            if (!hcur) { st = sl_fail(cx, SL_ENOMEM, "vine_fit: kein Speicher"); goto ende; }
            for (k = 0; k < me; k++) {
                const ve_t *e = &V.E[V.toff[t] + k];
                const double *dx = node_data_(&F, t, e->l, e->a), *dy = node_data_(&F, t, e->r, e->b);
                double *h1 = hcur + 2 * (int64_t) k * n, *h2 = h1 + n;
                int64_t q;
                if (e->fam == SL_COP_INDEP) {
                    for (q = 0; q < n; q++) { h1[q] = clamp_(dx[q]); h2[q] = clamp_(dy[q]); }
                } else {
                    int fl = 0;
                    st = slc_cop_eval_innen(cx, e->fam, e->rot, e->par, n, dx, dy, SL_COP_H1, nthreads, h1,
                                            &fl);
                    if (st == SL_OK)
                        st = slc_cop_eval_innen(cx, e->fam, e->rot, e->par, n, dx, dy, SL_COP_H2, nthreads, h2,
                                                &fl);
                    if (st != SL_OK) goto ende;
                    if (fl) flag = 1;
                    for (q = 0; q < n; q++) { h1[q] = clamp_(h1[q]); h2[q] = clamp_(h2[q]); }
                }
            }
        }
        free(F.hprev); F.hprev = hcur; hcur = NULL;
    }
    /* Matrix aus der Standard-Ziehreihenfolge */
    default_order_(&V, ord);
    if (!build_matrix_(&V, ord, M)) { st = sl_fail(cx, SL_EARG, "vine_fit: Matrix nicht aufbaubar"); goto ende; }
    for (i = 0; i < d * d; i++) matrix[i] = M[i] < 0 ? 0 : M[i] + 1;
    for (i = 0; i < ne; i++) {
        const ve_t *e = &V.E[i];
        int *ei = e_int + (int64_t) i * SL_VINE_I_LEN, *eg = e_given + (int64_t) i * gmax, g = 0, v;
        double *ed = e_dbl + (int64_t) i * SL_VINE_D_LEN;
        ei[SL_VINE_I_TREE] = e->tree; ei[SL_VINE_I_VAR1] = e->a + 1; ei[SL_VINE_I_VAR2] = e->b + 1;
        ei[SL_VINE_I_FAM] = e->fam; ei[SL_VINE_I_ROT] = e->rot; ei[SL_VINE_I_NPAR] = e->npar; ei[SL_VINE_I_EDGE] = e->edge;
        ei[SL_VINE_I_ROW] = e->row + 1; ei[SL_VINE_I_COL] = e->col + 1;
        for (j = 0; j < gmax; j++) eg[j] = 0;
        for (v = 0; v < d; v++) if (ms_has(e->gs, v)) eg[g++] = v + 1;
        ed[SL_VINE_D_PAR1] = e->par[0]; ed[SL_VINE_D_PAR2] = e->par[1]; ed[SL_VINE_D_TAU] = e->tau;
        ed[SL_VINE_D_LL] = e->ll; ed[SL_VINE_D_AIC] = e->aic; ed[SL_VINE_D_BIC] = e->bic;
        ed[SL_VINE_D_LAML] = e->lam[0]; ed[SL_VINE_D_LAMU] = e->lam[1];
    }
    info[1] = flag;
ende:
    free(F.hprev); free(hcur);
    free(cp); free(ctau); free(ib); free(db); free(uf); free(M); free(wmat); free(om);
    free(eoff); free(tfam); free(tdx); free(tres); free(tcx);
    vine_free_(&V);
    return st;
}

/* ── Vine aus der Matrix (Simulation, Ziehreihenfolge) ── */

/* M 1-basiert; Kanten je Baum nach dem ungeordneten Paar sortiert, Eltern aus den Mengen; 0 bei ungültiger Matrix */
static int vine_from_matrix_(vine_t *V, int d, const int *M)
{
    int i, k, t, j, *cnt = NULL, *seen = NULL, ok = 1;
    if (!vine_alloc_(V, d)) return -1;
    cnt = (int *) calloc((size_t) d + 1, sizeof(int));
    seen = (int *) calloc((size_t) d, sizeof(int));
    if (!cnt || !seen) { free(cnt); free(seen); vine_free_(V); return -1; }
    /* Diagonale: Permutation; unter der Diagonale die übrigen Reihen der Restmenge */
    for (i = 0; i < d && ok; i++) {
        int v = M[i + i * d];
        if (v < 1 || v > d || seen[v - 1]) ok = 0; else seen[v - 1] = 1;
        for (k = 0; k < i && ok; k++) if (M[k + i * d] != 0) ok = 0;
    }
    for (i = 0; i < d - 1 && ok; i++) {
        for (j = 0; j < d; j++) seen[j] = 0;
        for (k = i + 1; k < d; k++) seen[M[k + k * d] - 1] = 1;
        for (k = i + 1; k < d && ok; k++) {
            int v = M[k + i * d];
            if (v < 1 || v > d || seen[v - 1] != 1) ok = 0; else seen[v - 1] = 2;
        }
    }
    if (ok) {
        for (i = 0; i < d - 1; i++) for (k = i + 1; k < d; k++) {
            int tt = d - k, a = M[i + i * d] - 1, b = M[k + i * d] - 1, x = a < b ? a : b, y = a < b ? b : a, pos, q;
            ve_t *e;
            /* in Baum tt nach (x, y) sortiert einfügen */
            pos = V->toff[tt] + cnt[tt];
            while (pos > V->toff[tt]) {
                ve_t *f = &V->E[pos - 1];
                int fx = f->a < f->b ? f->a : f->b, fy = f->a < f->b ? f->b : f->a;
                if (fx < x || (fx == x && fy < y)) break;
                {   /* verschieben (Mengen mitnehmen) */
                    uint64_t *c0 = V->E[pos].cs, *g0 = V->E[pos].gs;
                    V->E[pos] = *f; memcpy(c0, f->cs, sizeof(uint64_t) * (size_t) V->W * 2);
                    V->E[pos].cs = c0; V->E[pos].gs = g0;
                }
                pos--;
            }
            e = &V->E[pos];
            {
                uint64_t *c0 = e->cs, *g0 = e->gs;
                memset(e, 0, sizeof *e); e->cs = c0; e->gs = g0;
                memset(c0, 0, sizeof(uint64_t) * (size_t) V->W * 2);
            }
            e->tree = tt; e->a = a; e->b = b; e->pl = e->pr = -1; e->row = k; e->col = i;
            ms_set(e->cs, a); ms_set(e->cs, b);
            for (q = k + 1; q < d; q++) { ms_set(e->gs, M[q + i * d] - 1); ms_set(e->cs, M[q + i * d] - 1); }
            cnt[tt]++;
        }
        for (t = 1; t < d; t++) if (cnt[t] != d - t) ok = 0;
    }
    /* Eltern: Kanten des Baums t - 1 mit Menge D + {a} bzw. D + {b}; Nähebedingung */
    if (ok) {
        uint64_t *m = (uint64_t *) malloc(sizeof(uint64_t) * (size_t) V->W);
        if (!m) { free(cnt); free(seen); vine_free_(V); return -1; }
        for (t = 2; t < d && ok; t++) for (i = V->toff[t]; i < V->toff[t + 1] && ok; i++) {
            ve_t *e = &V->E[i];
            int p1, p2, w;
            memcpy(m, e->gs, sizeof(uint64_t) * (size_t) V->W); ms_set(m, e->a);
            p1 = -1;
            for (w = V->toff[t - 1]; w < V->toff[t]; w++) if (ms_eq(V->E[w].cs, m, V->W)) { p1 = w; break; }
            memcpy(m, e->gs, sizeof(uint64_t) * (size_t) V->W); ms_set(m, e->b);
            p2 = -1;
            for (w = V->toff[t - 1]; w < V->toff[t]; w++) if (ms_eq(V->E[w].cs, m, V->W)) { p2 = w; break; }
            if (p1 < 0 || p2 < 0) { ok = 0; break; }
            e->pl = p1 < p2 ? p1 : p2; e->pr = p1 < p2 ? p2 : p1;
            e->l = e->pl - V->toff[t - 1]; e->r = e->pr - V->toff[t - 1];
        }
        free(m);
    }
    free(cnt); free(seen);
    if (!ok) { vine_free_(V); return 0; }
    return 1;
}

/* Stress-Reihenfolge (dynamische Programmierung über die Kanten); o[0] zuerst */
static int stress_order_(const vine_t *V, int s1, const char *isst, int *o)
{
    const int d = V->d, ne = V->ne;
    int *ordp = NULL, *start = NULL, *ok = NULL, *cand = NULL, *ka = NULL, *kb = NULL, i, t, r = 1;
    int64_t tot = 0;
    start = (int *) malloc(sizeof(int) * (size_t) (ne + 1));
    ok = (int *) calloc((size_t) ne, sizeof(int));
    if (!start || !ok) { free(start); free(ok); return 0; }
    for (i = 0; i < ne; i++) { start[i] = (int) tot; tot += V->E[i].tree + 1; }
    ordp = (int *) malloc(sizeof(int) * (size_t) (tot + 1));
    cand = (int *) malloc(sizeof(int) * (size_t) (4 * d + 4));
    if (!ordp || !cand) { r = 0; goto ende; }
    ka = cand + d + 1; kb = ka + d + 1;
    for (t = 1; t < d; t++) for (i = V->toff[t]; i < V->toff[t + 1]; i++) {
        const ve_t *e = &V->E[i];
        int *dst = ordp + start[i], h, have = 0;
        if (!ms_has(e->cs, s1)) continue;
        if (t == 1) { dst[0] = s1; dst[1] = e->a == s1 ? e->b : e->a; ok[i] = 1; continue; }
        for (h = 0; h < 2; h++) {
            int pc = h == 0 ? e->pl : e->pr, drop, len = t + 1, na = 0, nb = 0, x, y, better;
            if (!ok[pc]) continue;
            drop = ms_has(V->E[pc].cs, e->a) ? e->b : e->a;
            memcpy(cand, ordp + start[pc], sizeof(int) * (size_t) t); cand[t] = drop;
            if (!have) { memcpy(dst, cand, sizeof(int) * (size_t) len); have = 1; continue; }
            /* Schlüssel: Positionen der Stress-Reihen absteigend */
            for (x = len - 1; x >= 0; x--) if (isst[cand[x]]) ka[na++] = x;
            for (x = len - 1; x >= 0; x--) if (isst[dst[x]]) kb[nb++] = x;
            better = 0;
            for (y = 0; y < na && y < nb; y++) { if (ka[y] != kb[y]) { better = ka[y] < kb[y]; break; } }
            if (better) memcpy(dst, cand, sizeof(int) * (size_t) len);
        }
        ok[i] = have;
    }
    if (!ok[ne - 1]) { r = 0; goto ende; }
    memcpy(o, ordp + start[ne - 1], sizeof(int) * (size_t) d);
ende:
    free(start); free(ok); free(ordp); free(cand);
    return r;
}

/* Ziehreihenfolge zu Matrix und Stress (0-basiert in o) */
static int order_of_(sl_ctx *cx, const vine_t *V, const int *M, int ns, const int *s_idx, const double *s_lo,
                     const double *s_hi, int *o, int *s1out)
{
    const int d = V->d;
    int i;
    *s1out = -1;
    if (ns <= 0) { for (i = 0; i < d; i++) o[i] = M[(d - 1 - i) + (d - 1 - i) * d] - 1; return SL_OK; }
    {
        char *isst = (char *) calloc((size_t) d, 1);
        int s1 = s_idx[0] - 1;
        double bw = s_hi[0] - s_lo[0];
        if (!isst) return sl_fail(cx, SL_ENOMEM, "vine: kein Speicher");
        for (i = 0; i < ns; i++) {
            isst[s_idx[i] - 1] = 1;
            if (s_hi[i] - s_lo[i] < bw) { bw = s_hi[i] - s_lo[i]; s1 = s_idx[i] - 1; }
        }
        if (!stress_order_(V, s1, isst, o)) { free(isst); return sl_fail(cx, SL_EARG, "vine: keine Ziehreihenfolge"); }
        free(isst);
        *s1out = s1;
    }
    return SL_OK;
}

static int check_stress_(int d, int ns, const int *s_idx, const double *s_lo, const double *s_hi)
{
    int i, j;
    if (ns < 0 || ns > d) return 0;
    for (i = 0; i < ns; i++) {
        if (s_idx[i] < 1 || s_idx[i] > d || !(s_lo[i] >= 0 && s_hi[i] <= 1 && s_lo[i] < s_hi[i])) return 0;
        for (j = 0; j < i; j++) if (s_idx[j] == s_idx[i]) return 0;
    }
    return 1;
}

int sl_vine_paare(sl_ctx *cx, int d, int64_t *ne)
{
    if (d < 2) return sl_fail(cx, SL_EARG, "interner Fehler: sl_vine_paare: d = %d außerhalb [2, Inf)", d);
    if (!ne) return sl_fail(cx, SL_EARG, "interner Fehler: sl_vine_paare: ne ist NULL");
    *ne = (int64_t) d * (d - 1) / 2;   /* d <= INT_MAX: kein Überlauf in int64_t */
    return SL_OK;
}

int sl_vine_order(sl_ctx *cx, int d, int64_t n_matrix, const int *matrix, int ns, const int *s_idx, int64_t n_s_lo,
                  const double *s_lo, int64_t n_s_hi, const double *s_hi, int *order)
{
    vine_t V;
    int *o, i, st, s1, r;
    int64_t dd;
    if (slc_pruef_prod(cx, "sl_vine_order", "matrix", d, d, &dd) != SL_OK ||
        slc_pruef_len(cx, "sl_vine_order", "matrix", n_matrix, dd) != SL_OK ||
        slc_pruef_len(cx, "sl_vine_order", "s_lo", n_s_lo, ns) != SL_OK ||
        slc_pruef_len(cx, "sl_vine_order", "s_hi", n_s_hi, ns) != SL_OK)
        return cx->status;
    if (d < 2 || !check_stress_(d, ns, s_idx, s_lo, s_hi)) return sl_fail(cx, SL_EARG, "vine_order: Argumente ungueltig");
    r = vine_from_matrix_(&V, d, matrix);
    if (r < 0) return sl_fail(cx, SL_ENOMEM, "vine_order: kein Speicher");
    if (r == 0) return sl_fail(cx, SL_EARG, "vine_order: Matrix ungueltig");
    o = (int *) malloc(sizeof(int) * (size_t) d);
    if (!o) { vine_free_(&V); return sl_fail(cx, SL_ENOMEM, "vine_order: kein Speicher"); }
    st = order_of_(cx, &V, matrix, ns, s_idx, s_lo, s_hi, o, &s1);
    if (st == SL_OK) for (i = 0; i < d; i++) order[i] = o[i] + 1;
    free(o);
    vine_free_(&V);
    return st;
}

/* ── Simulation ── */

enum { VS_INIT = 0, VS_COPYW = 1, VS_INV = 2, VS_FWD = 3, VS_TEST = 4 };
typedef struct { int kind, e, what, ku, kv, out, col, var; } vstep_t;

/* Schlüssel des Werts u_{x | G} (G = Bedingungsmenge der Kante e in Baum t): Baum 1 die Reihe x, sonst die Ausgabe
 * der Kante in Baum t - 1 mit Menge G + {x} auf der Seite x */
static int key_of_(const vine_t *V, int x, const ve_t *e, uint64_t *m)
{
    int f;
    if (e->tree == 1) return x;
    memcpy(m, e->gs, sizeof(uint64_t) * (size_t) V->W); ms_set(m, x);
    f = find_edge_(V, e->tree - 1, x, m, 0);
    if (f < 0) return -1;
    return V->d + 2 * f + (V->E[f].a == x ? 0 : 1);
}

int sl_vine_sim(sl_ctx *cx, int d, int64_t n_matrix, const int *matrix, int64_t n_e_var1, const int *e_var1,
                int64_t n_e_var2, const int *e_var2, int64_t n_e_fam, const int *e_fam, int64_t n_e_rot,
                const int *e_rot, int64_t n_e_par, const double *e_par, sl_rng *rs, int64_t N, int ns,
                const int *s_idx, int64_t n_s_lo, const double *s_lo, int64_t n_s_hi, const double *s_hi, int nthreads,
                int64_t cap_Uout, double *Uout, int64_t *hits, double *drawn, int *flag)
{
    vine_t V;
    int ne, nkey, i, j, st = SL_OK, r, s1 = -1, nsteps = 0, nslot = 0, B;
    int *o = NULL, *pidx = NULL, *keyslot = NULL, *needed = NULL, *act = NULL;
    char *isst = NULL;
    double *slots = NULL, *Wb = NULL, *lo = NULL, *hi = NULL;
    vstep_t *P = NULL;
    uint64_t *Sm = NULL, *m = NULL;
    int64_t nh = 0;
    double dr = 0.0;
    *hits = 0; *drawn = 0.0; *flag = 0;
    {   /* Felder einer früheren Anpassung gegen die Abmessungen: Matrix d x d, je Kante ne Werte (Parameter 2 ne),
         * Bänder ns, Ausgabe N d (Produkt ohne Überlauf) */
        static const char *fn = "sl_vine_sim";
        int64_t dd, ne2, s;
        if (slc_pruef_prod(cx, fn, "matrix", d, d, &dd) != SL_OK ||
            slc_pruef_len(cx, fn, "matrix", n_matrix, dd) != SL_OK ||
            slc_pruef_prod(cx, fn, "e_var1", d, d - 1, &ne2) != SL_OK ||
            slc_pruef_len(cx, fn, "e_var1", n_e_var1, ne2 / 2) != SL_OK ||
            slc_pruef_len(cx, fn, "e_var2", n_e_var2, ne2 / 2) != SL_OK ||
            slc_pruef_len(cx, fn, "e_fam", n_e_fam, ne2 / 2) != SL_OK ||
            slc_pruef_len(cx, fn, "e_rot", n_e_rot, ne2 / 2) != SL_OK ||
            slc_pruef_len(cx, fn, "e_par", n_e_par, ne2) != SL_OK ||
            slc_pruef_len(cx, fn, "s_lo", n_s_lo, ns) != SL_OK || slc_pruef_len(cx, fn, "s_hi", n_s_hi, ns) != SL_OK ||
            slc_pruef_prod(cx, fn, "Uout", N, d, &s) != SL_OK || slc_pruef_cap(cx, fn, "Uout", cap_Uout, s) != SL_OK)
            return cx->status;
    }
    if (d < 2 || N < 0 || !check_stress_(d, ns, s_idx, s_lo, s_hi)) return sl_fail(cx, SL_EARG, "vine_sim: Argumente ungueltig");
    r = vine_from_matrix_(&V, d, matrix);
    if (r < 0) return sl_fail(cx, SL_ENOMEM, "vine_sim: kein Speicher");
    if (r == 0) return sl_fail(cx, SL_EARG, "vine_sim: Matrix ungueltig");
    ne = V.ne; nkey = d + 2 * ne;
    o = (int *) malloc(sizeof(int) * (size_t) d);
    pidx = (int *) malloc(sizeof(int) * (size_t) d * d);
    keyslot = (int *) malloc(sizeof(int) * (size_t) nkey);
    needed = (int *) calloc((size_t) nkey, sizeof(int));
    isst = (char *) calloc((size_t) d, 1);
    lo = (double *) malloc(sizeof(double) * (size_t) d * 2);
    P = (vstep_t *) malloc(sizeof(vstep_t) * (size_t) (4 * ne + 2 * d + 4));
    Sm = (uint64_t *) calloc((size_t) V.W * 2, sizeof(uint64_t));
    if (!o || !pidx || !keyslot || !needed || !isst || !lo || !P || !Sm) { st = sl_fail(cx, SL_ENOMEM, "vine_sim: kein Speicher"); goto ende; }
    hi = lo + d; m = Sm + V.W;
    /* Familien der Kanten über das ungeordnete Paar */
    for (i = 0; i < d * d; i++) pidx[i] = -1;
    for (i = 0; i < ne; i++) {
        int a = e_var1[i] - 1, b = e_var2[i] - 1;
        if (a < 0 || a >= d || b < 0 || b >= d || a == b || pidx[a * d + b] >= 0) { st = sl_fail(cx, SL_EARG, "vine_sim: Kanten ungueltig"); goto ende; }
        pidx[a * d + b] = pidx[b * d + a] = i;
    }
    for (i = 0; i < ne; i++) {
        ve_t *e = &V.E[i];
        int q = pidx[e->a * d + e->b];
        double par[2];
        if (q < 0) { st = sl_fail(cx, SL_EARG, "vine_sim: Kante fehlt"); goto ende; }
        if (e_var1[q] - 1 != e->a) { int tmp = e->a; e->a = e->b; e->b = tmp; }
        e->fam = e_fam[q]; e->rot = e_rot[q]; par[0] = e_par[2 * q]; par[1] = e_par[2 * q + 1];
        e->par[0] = par[0]; e->par[1] = par[1];
        if (!slc_cop_valid(e->fam, e->rot, e->fam == SL_COP_INDEP ? NULL : par)) {
            st = sl_fail(cx, SL_EARG, "vine_sim: Familie ungueltig"); goto ende;
        }
    }
    for (i = 0; i < ns; i++) { isst[s_idx[i] - 1] = 1; lo[s_idx[i] - 1] = s_lo[i]; hi[s_idx[i] - 1] = s_hi[i]; }
    st = order_of_(cx, &V, matrix, ns, s_idx, s_lo, s_hi, o, &s1);
    if (st != SL_OK) goto ende;
    /* Programm */
    P[nsteps].kind = VS_INIT; P[nsteps].var = o[0]; P[nsteps].out = o[0]; P[nsteps].col = 0; nsteps++;
    ms_set(Sm, o[0]);
    for (j = 1; j < d; j++) {
        const int v = o[j];
        int et[2048], *ep = et, tt;
        ms_set(Sm, v);
        if (j > 2048) { ep = (int *) malloc(sizeof(int) * (size_t) j); if (!ep) { st = sl_fail(cx, SL_ENOMEM, "vine_sim: kein Speicher"); goto ende; } }
        for (tt = 1; tt <= j; tt++) {
            ep[tt - 1] = find_edge_(&V, tt, v, Sm, 1);
            if (ep[tt - 1] < 0) { if (ep != et) free(ep); st = sl_fail(cx, SL_EARG, "vine_sim: Reihenfolge passt nicht"); goto ende; }
        }
        {   /* w_j an u_{v | Rest der obersten Kante} */
            const ve_t *e = &V.E[ep[j - 1]];
            P[nsteps].kind = VS_COPYW; P[nsteps].col = j; P[nsteps].out = d + 2 * ep[j - 1] + (e->a == v ? 0 : 1); nsteps++;
        }
        for (tt = j; tt >= 1; tt--) {
            const ve_t *e = &V.E[ep[tt - 1]];
            const int p = e->a == v ? e->b : e->a, z = d + 2 * ep[tt - 1] + (e->a == v ? 0 : 1);
            int kc = key_of_(&V, p, e, m), ko = key_of_(&V, v, e, m);
            if (kc < 0 || ko < 0) { if (ep != et) free(ep); st = sl_fail(cx, SL_EARG, "vine_sim: Wert fehlt"); goto ende; }
            P[nsteps].kind = VS_INV; P[nsteps].e = ep[tt - 1]; P[nsteps].out = ko;
            if (e->a == v) { P[nsteps].what = SL_COP_HINV1; P[nsteps].ku = z; P[nsteps].kv = kc; }
            else { P[nsteps].what = SL_COP_HINV2; P[nsteps].ku = kc; P[nsteps].kv = z; }
            nsteps++;
        }
        if (isst[v] && v != s1) { P[nsteps].kind = VS_TEST; P[nsteps].var = v; P[nsteps].out = -1; nsteps++; }
        for (tt = 1; tt <= j; tt++) {
            const ve_t *e = &V.E[ep[tt - 1]];
            const int p = e->a == v ? e->b : e->a;
            int ka = key_of_(&V, e->a, e, m), kb = key_of_(&V, e->b, e, m);
            if (ka < 0 || kb < 0) { if (ep != et) free(ep); st = sl_fail(cx, SL_EARG, "vine_sim: Wert fehlt"); goto ende; }
            P[nsteps].kind = VS_FWD; P[nsteps].e = ep[tt - 1]; P[nsteps].ku = ka; P[nsteps].kv = kb;
            P[nsteps].what = e->a == p ? SL_COP_H1 : SL_COP_H2;
            P[nsteps].out = d + 2 * ep[tt - 1] + (e->a == p ? 0 : 1);
            nsteps++;
        }
        if (ep != et) free(ep);
    }
    /* nötige Schritte (rückwärts) und Speicherplätze */
    for (i = 0; i < d; i++) needed[i] = 1;
    for (i = nsteps - 1; i >= 0; i--) {
        vstep_t *s = &P[i];
        if (s->kind == VS_FWD) {
            if (!needed[s->out]) { s->kind = -1; continue; }
            needed[s->ku] = needed[s->kv] = 1;
        } else if (s->kind == VS_INV) needed[s->ku] = needed[s->kv] = 1;
    }
    for (i = 0; i < nkey; i++) keyslot[i] = -1;
    for (i = 0; i < nsteps; i++) if (P[i].kind == VS_INIT || P[i].kind == VS_COPYW || P[i].kind == VS_INV || P[i].kind == VS_FWD)
        if (keyslot[P[i].out] < 0) keyslot[P[i].out] = nslot++;
    B = 4096;
    while (B > VINE_BLOCK_MIN && (double) B * nslot > VINE_BLOCK_SPEICHER) B /= 2;
    slots = (double *) malloc(sizeof(double) * (size_t) B * (size_t) nslot);
    Wb = (double *) malloc(sizeof(double) * (size_t) B * (size_t) d);
    act = (int *) malloc(sizeof(int) * (size_t) B);
    if (!slots || !Wb || !act) { st = sl_fail(cx, SL_ENOMEM, "vine_sim: kein Speicher"); goto ende; }
    while (nh < N) {
        const int64_t rows = ns <= 1 ? (N - nh < B ? N - nh : B) : B;
        int64_t q, mrow = rows;
        if (sl_interrupted(cx)) { st = SL_EINTR; goto ende; }
        for (q = 0; q < rows * d; q++) Wb[q] = sl_unif01(rs);
        for (q = 0; q < rows; q++) act[q] = (int) q;
        dr += (double) rows;
        for (i = 0; i < nsteps && mrow > 0; i++) {
            const vstep_t *s = &P[i];
            if (s->kind < 0) continue;
            if (s->kind == VS_INIT) {
                double *out = slots + (size_t) keyslot[s->out] * B;
                if (s1 >= 0) { const double a = lo[s1], b = hi[s1]; for (q = 0; q < mrow; q++) out[q] = a + (b - a) * Wb[(int64_t) act[q] * d]; }
                else for (q = 0; q < mrow; q++) out[q] = Wb[(int64_t) act[q] * d];
            } else if (s->kind == VS_COPYW) {
                double *out = slots + (size_t) keyslot[s->out] * B;
                for (q = 0; q < mrow; q++) out[q] = Wb[(int64_t) act[q] * d + s->col];
            } else if (s->kind == VS_TEST) {
                const double *u = slots + (size_t) keyslot[s->var] * B, a = lo[s->var], b = hi[s->var];
                int64_t w = 0, z;
                for (q = 0; q < mrow; q++) if (u[q] >= a && u[q] <= b) {
                    if (w != q) { for (z = 0; z < nslot; z++) slots[(size_t) z * B + w] = slots[(size_t) z * B + q]; act[w] = act[q]; }
                    w++;
                }
                mrow = w;
            } else {
                const ve_t *e = &V.E[s->e];
                const double *u = slots + (size_t) keyslot[s->ku] * B, *v = slots + (size_t) keyslot[s->kv] * B;
                double *out = slots + (size_t) keyslot[s->out] * B;
                if (e->fam == SL_COP_INDEP) {
                    const double *src = (s->what == SL_COP_HINV1 || s->what == SL_COP_H1) ? u : v;
                    for (q = 0; q < mrow; q++) out[q] = clamp_(src[q]);
                } else {
                    int fl = 0;
                    st = slc_cop_eval_innen(cx, e->fam, e->rot, e->par, mrow, u, v, s->what, nthreads, out,
                                            &fl);
                    if (st != SL_OK) goto ende;
                    if (fl) *flag = 1;
                    if (s->kind == VS_FWD) for (q = 0; q < mrow; q++) out[q] = clamp_(out[q]);
                }
            }
        }
        for (q = 0; q < mrow && nh < N; q++, nh++)
            for (j = 0; j < d; j++) Uout[(int64_t) j * N + nh] = slots[(size_t) keyslot[j] * B + q];
        if (nh < N && dr >= VINE_DR_MAX) break;
        if (ns > 1 && slc_verwerfung_aussichtslos((double) nh, (double) N, dr, VINE_DR_MAX)) break;   /* seit 1.7.0 */
    }
    *hits = nh; *drawn = dr;
ende:
    free(o); free(pidx); free(keyslot); free(needed); free(isst); free(lo); free(P); free(Sm);
    free(slots); free(Wb); free(act);
    vine_free_(&V);
    return st;
}
