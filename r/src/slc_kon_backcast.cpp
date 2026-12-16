/* core/slc_kon_backcast.cpp – Rückrechnung: backcast_fit und backcast (SimLev core)
 * Verfahren:  Rechenteil der eigenen R-Funktionen backcast_fit und backcast (r/R/kon_backcast.R); die Sprachen prüfen,
 *             wandeln um, setzen Meldungen und bauen die Ergebnisse.
 *             Vorbereitung (sl_backcast_prep): dd_t = Kalendertage seit der Vorzeile (dd_1 = 1), Indexrendite
 *               x_t = I_t / I_{t-1} - 1 (x_1 = NA), um lag Zeilen verschoben; TER linear ter/100 dd/B_T oder
 *               geometrisch (1 + ter/100)^(dd/B_T) - 1 (sl_pow1m); fin = (1 - L) rate/100 dd/B_r,
 *               sp = m(L)/100 dd/B_r mit m(L) = max(L - 1, 0) + max(-L, 0), dr = dd/100/365.
 *             Modellrendite (sl_backcast_mr, dieselbe Formel wie die Zielfunktion), mit theta = (drag, spread,
 *             beta) in Prozent p. a. bzw. als Faktor:
 *               r_t = ((beta L) x_t + c1_t) - c2_t - spread sp_t - drag dr_t   (Strukturmodell),
 *               r_t = (a dd_t + b x_t) - spread sp_t - drag dr_t                  (lineare Regression; a je
 *                                                                                  Kalendertag seit 1.7.0),
 *               r_t = c1_t - spread sp_t - drag dr_t                              (Basis gegeben, Spline).
 *             Die eine Zielfunktion (bc_fg; sl_backcast_obj, _grid, _fit1, _fit):
 *               rr_t = r_t, rr_1 = 0, nicht endlich -> 0, ls_t = sum_{s <= t} log1p(max(rr_s, -0.999999)),
 *               e_lvl_j = (ls(p_j) - ls(p_1)) - (lp_j - lp_1),
 *               e_ret_j = (ls(p_{j+h}) - ls(p_j)) - (lp_{j+h} - lp_j)   (h = horizon),
 *             Verlust rmse, mse, mae, median (der Beträge) oder max über die endlichen Fehler (keiner: +Inf),
 *             hybrid sqrt(w mean(e_ret^2) / c_ret + (1 - w) mean(e_lvl^2) / c_lvl) mit den Einheiten (seit 1.7.0)
 *             c_lvl = mean_j (u_j - u_1)^2, c_ret = mean_j (u_{j+h} - u_j)^2, u_j = Summe von dr über die Zeilen
 *             2 ... p_j (Wirkung von drag = 1 Prozent p. a.; beide Terme in (Prozent p. a. drag)^2, das Gewicht
 *             wirkt wie ein Anteil; bis 1.6.6 c = 1). Summen, kumulierte Summe und Mittel
 *             kompensiert (Neumaier 1974) in double; seit 1.7.0 für alle Suchwege (Gitter, Brent, BFGS, ohne
 *             Parameter). Die Werte weichen daher von den long-double-Summen von R in den letzten Stellen ab.
 *             Gradient analytisch (Kettenregel): d ls_t / d theta_k = sum_{s <= t} u_ks / (1 + rr_s)
 *             mit u_drag = -dr, u_spread = -sp, u_beta = L x (0 für s = 1, nicht endliche rr_s und
 *             rr_s < -0.999999); dF = sum_j q_j de_j mit q = e / (n F) (rmse), 2 e / n (mse),
 *             w e_ret / (n_ret c_ret F) bzw. (1 - w) e_lvl / (n_lvl c_lvl F) (hybrid). Für mae, median und max ist F nicht
 *             überall differenzierbar; sl_backcast_fit nimmt dort zentrale Differenzen (sl_minimize ohne
 *             Gradient, dieselbe Schleife wie .sl_optim), sl_backcast_obj gibt den Gradienten des aktiven Zweigs.
 *             Suche: Gitter (je Punkt ein Wert, erstes Minimum), Brent (sl_fmin, tol vom Aufrufer, danach ein
 *             weiterer Zielwert am Minimum wie optimize), projizierter BFGS (slc_gop_opt.cpp) mit den Steuerwerten von
 *             .sl_optim für "L-BFGS-B" (maxit 100, reltol 1e7 eps, gtol 1e-8, xtol eps).
 *             Kennzahlen des Gitters (sl_backcast_metric_table): je Spalte a = |x ohne NA|: median, mean,
 *             mean(a a), Wurzel, max, |letzter endlicher Wert|; je Kennzahl erstes Minimum.
 *             Diagnosen (sl_backcast_diag): Log-Niveau mit den Summenregeln von R (sl_r_cumsum), Renditen
 *             expm1(diff), tracking_error = sd(ret_s - ret_p) sqrt(ppy) 100 (ppy über sl_kal_ppy, Regel 0;
 *             ohne Zeitspanne 252), CAGR, Abweichungen, Korrelation (sl_r_cov wie cor).
 *             Lag-Suche (sl_backcast_lag): k = -2..2, Korrelation der verschobenen Indexrendite mit der
 *             Produktrendite über gemeinsame endliche Werte (mindestens 30), erstes Maximum von sign(L) cor.
 *             Verkettung (sl_backcast_chain): echte Renditen ab dem Verkettungstag, Lücken nach fill (über
 *             sl_kal_spalte; "model": Modellrenditen auf die echten Endpunkte angepasst), Niveau über
 *             kumulierte Log-Renditen (sl_r_sum, sl_r_cumsum wie R).
 *             Seit 1.7.0 rechnen die Hüllen nur auf den Handelszeilen (Index oder Produkt handelt); die Verkettung
 *             mit handel trägt in Zeilen ohne Handel den Vorwert. Hinweis bei R² = cor² der Renditen unter 0,9
 *             (Merker der Diagnosen; die Regression liefert den bedingten Erwartungswert, ihre Schwankung ist um
 *             sqrt(R²) zu klein). spread ist bei m(L) = 0 (0 < L <= 1) nicht bestimmbar.
 *             Kursrenditen über die gemeinsame Renditefunktion sl_ret_quot (slc_gre_ret.cpp), fehlende Werte nach IEEE.
 * Quellen:    Nocedal, J., Wright, S. J. (2006). Numerical Optimization, 2. Aufl., Springer
 *               (über slc_gop_opt.cpp). Brent, R. P. (1973). Algorithms for Minimization without Derivatives,
 *               Prentice-Hall (über slc_gop_opt_fmin.cpp). Neumaier, A. (1974). Rundungsfehleranalyse einiger
 *               Verfahren zur Summation endlicher Summen. ZAMM 54(1), 39–51.
 *             Eigener SimLev-Code: backcast_fit, backcast und Helfer (frühere Datei r/R/backcast.R), Regeln von SimLev 1.6.6.
 * Konstanten: -0.999999 wie .bc_errors; 252 Perioden je Jahr ohne Zeitspanne wie .bc_diagnostics; R² 0,9 für den
 *             Hinweis eigene Festlegung (Schwankung mehr als 5 % zu klein, sqrt(0,9) = 0,949).
 * Reinraum:   geschrieben nur nach den genannten Quellen und dem eigenen SimLev-Code; kein Code
 *             und keine Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: backcast_fit und backcast aus SimLev 1.6.6 (R); Zufallsfamilie bc_fuzz.R.
 */
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_gop_opt.h"
#include "slc_models.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gnu_num.h"
#include "slc_gka_kal.h"
#include "slc_gre_ret.h"

#include <float.h>
#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto BC_OPT_MAXIT = 100;
static constexpr auto BC_RAND_REL = 1e-6;
static constexpr auto BC_LAG_N_MIN = 30;
static constexpr auto BC_R2_HINWEIS = 0.9;


#define BC_FLOOR (-0.999999)

typedef struct {
    int64_t m, nobs;
    int objective, loss, horizon, nfit, fit[3], want_lvl, want_ret;
    const double *x, *c1, *c2, *sp, *dr, *logp;
    const int32_t *pos;
    double lev, hw, par[3], cA, cB;   /* cA, cB: Einheiten des hybriden Ziels (1 ohne Normierung) */
    double *rr, *w, *D, *e, *q, *a;   /* Arbeitsfelder */
} bc_prob;

static int cmp_double(const void *pa, const void *pb)
{
    const double x = *(const double *) pa, y = *(const double *) pb;
    return (x > y) - (x < y);
}

/* Kursrenditen nur über die gemeinsame Renditefunktion (slc_gre_ret.cpp): Kette out[k] = v[k + 1] / v[k] - 1 (k < m)
 * bzw. ein Paar b / a - 1 (fehlende Werte nach IEEE); Argumente fest, kein Fehler möglich */
static void bc_kette(sl_ctx *cx, int64_t m, const double *v, double *out)
{
    if (m > 0) (void) sl_ret_quot(cx, m, m, v + 1, 1, m, v, 1, SL_RET_EINFACH, 0, NULL, 0, out, NULL);
}
static double bc_paar(sl_ctx *cx, double b, double a)
{
    double r = SLR_NA;
    (void) sl_ret_quot(cx, 1, 1, &b, 0, 1, &a, 0, SL_RET_EINFACH, 0, NULL, 0, &r, NULL);
    return r;
}

/* Modellrendite einer Zeile (eine Formel für Zielfunktion und sl_backcast_mr) */
static inline double bc_r(const double *x, const double *c1, const double *c2, double lev, const double *sp,
                          const double *dr, const double *par, int64_t t)
{
    double r;
    if (x) r = ((par[2] * lev) * x[t] + c1[t]) - (c2 ? c2[t] : 0.0);
    else r = c1[t];
    return (r - par[1] * sp[t]) - par[0] * dr[t];
}

/* Summand des Log-Niveaus (Zeile 1 und nicht endliche Renditen 0, Untergrenze -0.999999) */
static inline double bc_lr(double r, int erste)
{
    if (erste || !isfinite(r)) r = 0.0;
    if (r < BC_FLOOR) r = BC_FLOOR;
    return sl_log1p(r);
}

/* Summand des Log-Niveaus der Verkettung: log1p(max(endlich ? r : 0, -0.999999)) */
static inline double bc_lk(double r)
{
    if (!isfinite(r)) r = 0.0;
    return sl_log1p(r < BC_FLOOR ? BC_FLOOR : r);
}

/* max wie R: fehlend, sobald ein Wert fehlt, sonst größter Wert (leer: -Inf) */
static double bc_rmax(int64_t n, const double *v)
{
    int64_t i;
    double s = -INFINITY;
    for (i = 0; i < n; i++) {
        if (isnan(v[i])) return v[i];
        if (v[i] > s) s = v[i];
    }
    return s;
}

/* Verlust über e[0..L) (nur endliche Werte); q (L Werte, darf NULL sein): dF/de_j */
static double bc_loss(int loss, int64_t L, const double *e, double *q, double *a)
{
    slc_acc s;
    int64_t i, n = 0;
    double v;
    for (i = 0; i < L; i++) if (isfinite(e[i])) n++;
    if (q) for (i = 0; i < L; i++) q[i] = 0.0;
    if (n == 0) return INFINITY;
    slc_acc_init(&s, 0.0);
    switch (loss) {
    case 1: case 2:
        for (i = 0; i < L; i++) if (isfinite(e[i])) slc_acc_add(&s, e[i] * e[i]);
        v = slc_acc_val(&s) / n;
        if (loss == 1) {
            v = sqrt(v);
            if (q && v > 0.0) for (i = 0; i < L; i++) if (isfinite(e[i])) q[i] = e[i] / (n * v);
        } else if (q) {
            for (i = 0; i < L; i++) if (isfinite(e[i])) q[i] = 2.0 * e[i] / n;
        }
        return v;
    case 3:
        for (i = 0; i < L; i++) if (isfinite(e[i])) {
            slc_acc_add(&s, fabs(e[i]));
            if (q) q[i] = (double) ((e[i] > 0.0) - (e[i] < 0.0)) / n;
        }
        return slc_acc_val(&s) / n;
    case 4: {
        int64_t j = 0, lo, hi;
        double mlo, mhi;
        for (i = 0; i < L; i++) if (isfinite(e[i])) a[j++] = fabs(e[i]);
        qsort(a, (size_t) n, sizeof(double), cmp_double);
        lo = (n - 1) / 2; hi = n / 2;
        mlo = a[lo]; mhi = a[hi];
        v = (lo == hi) ? mlo : 0.5 * (mlo + mhi);
        if (q) {   /* aktiver Zweig: erste Fehler mit dem Betrag der Rangstellen */
            int dl = 0, dh = (lo == hi);
            for (i = 0; i < L && !(dl && dh); i++) if (isfinite(e[i])) {
                const double ae = fabs(e[i]), sg = (double) ((e[i] > 0.0) - (e[i] < 0.0));
                if (!dl && ae == mlo) { q[i] += (lo == hi ? 1.0 : 0.5) * sg; dl = 1; }
                else if (!dh && ae == mhi) { q[i] += 0.5 * sg; dh = 1; }
            }
        }
        return v;
    }
    default: {
        int64_t im = -1;
        v = -1.0;
        for (i = 0; i < L; i++) if (isfinite(e[i]) && fabs(e[i]) > v) { v = fabs(e[i]); im = i; }
        if (q && im >= 0) q[im] = (double) ((e[im] > 0.0) - (e[im] < 0.0));
        return v;
    }
    }
}

/* Wert und (g != NULL) Gradient nach den nfit gefitteten Parametern. Fehler in p->e: Niveau e[0..no), Rendite
 * e[no..no + nr) mit nr = max(no - h, 0); gerechnet, wenn das Ziel sie braucht oder want_lvl/want_ret gesetzt ist. */
static double bc_fg(bc_prob *p, const double *th, double *g)
{
    const int64_t m = p->m, no = p->nobs;
    const int h = p->horizon, nf = p->nfit;
    const int64_t nr = no > h ? no - h : 0;
    double par[3], *rr = p->rr, *w = p->w, *D = p->D, *e = p->e, *q = p->q, val;
    slc_acc ls;
    int64_t t, j, o;
    int k;
    memcpy(par, p->par, sizeof par);
    for (k = 0; k < nf; k++) par[p->fit[k]] = th[k];
    for (t = 0; t < m; t++) {
        const double r = bc_r(p->x, p->c1, p->c2, p->lev, p->sp, p->dr, par, t);
        if (t == 0 || !isfinite(r)) { rr[t] = 0.0; w[t] = 0.0; }
        else if (r < BC_FLOOR) { rr[t] = BC_FLOOR; w[t] = 0.0; }
        else { rr[t] = r; w[t] = 1.0 / (1.0 + r); }
    }
    /* kumulierte Summe an den Beobachtungen; Ableitungen nur dort gespeichert (D[k * no + j]) */
    {
        double dk[3] = {0.0, 0.0, 0.0};
        slc_acc_init(&ls, 0.0);
        for (t = 0, o = 0; t < m && o < no; t++) {
            slc_acc_add(&ls, sl_log1p(rr[t]));
            if (g && w[t] != 0.0) for (k = 0; k < nf; k++) {
                const int c = p->fit[k];
                const double u = c == 0 ? -p->dr[t] : c == 1 ? -p->sp[t] : p->lev * p->x[t];
                dk[k] += u * w[t];
            }
            while (o < no && p->pos[o] - 1 == t) {
                p->a[o] = slc_acc_val(&ls);
                if (g) for (k = 0; k < nf; k++) D[k * no + o] = dk[k];
                o++;
            }
        }
    }
    if (p->objective != 2 || p->want_lvl)
        for (j = 0; j < no; j++) e[j] = (p->a[j] - p->a[0]) - (p->logp[j] - p->logp[0]);
    if (p->objective != 1 || p->want_ret)
        for (j = 0; j < nr; j++) e[no + j] = (p->a[j + h] - p->a[j]) - (p->logp[j + h] - p->logp[j]);
    if (p->objective != 3) {
        const int64_t n = p->objective == 1 ? no : nr;
        double *qq = g ? q : NULL;
        val = bc_loss(p->loss, n, p->objective == 1 ? e : e + no, qq, p->a + no);
        if (g) {
            for (k = 0; k < nf; k++) {
                slc_acc s;
                slc_acc_init(&s, 0.0);
                for (j = 0; j < n; j++) if (q[j] != 0.0) {
                    const double de = p->objective == 1 ? D[k * no + j] - D[k * no]
                                                         : D[k * no + j + h] - D[k * no + j];
                    slc_acc_add(&s, q[j] * de);
                }
                g[k] = slc_acc_val(&s);
            }
        }
    } else {
        /* hybrides Ziel: seit 1.7.0 beide mittleren Quadrate in Einheiten der Wirkung von drag (cA, cB aus bc_setup;
         * hnorm 1: ohne Normierung wie bis 1.6.6, cA = cB = 1) */
        slc_acc sa, sb;
        double A, B;
        slc_acc_init(&sa, 0.0); slc_acc_init(&sb, 0.0);
        for (j = 0; j < nr; j++) slc_acc_add(&sa, e[no + j] * e[no + j]);
        for (j = 0; j < no; j++) slc_acc_add(&sb, e[j] * e[j]);
        A = nr ? slc_acc_val(&sa) / nr : NAN;          /* mean(numeric(0)) = NaN wie in R */
        B = slc_acc_val(&sb) / no;
        val = sqrt(p->hw * (A / p->cA) + (1.0 - p->hw) * (B / p->cB));
        if (g) for (k = 0; k < nf; k++) {
            slc_acc s;
            slc_acc_init(&s, 0.0);
            if (val > 0.0 && isfinite(val)) {
                for (j = 0; j < no; j++)
                    slc_acc_add(&s, (1.0 - p->hw) * e[j] / (no * p->cB * val) * (D[k * no + j] - D[k * no]));
                for (j = 0; j < nr; j++)
                    slc_acc_add(&s, p->hw * e[no + j] / (nr * p->cA * val) * (D[k * no + j + h] - D[k * no + j]));
            }
            g[k] = slc_acc_val(&s);
        }
    }
    if (!isfinite(val)) {
        if (g) for (k = 0; k < nf; k++) g[k] = NAN;
        return isnan(val) ? val : INFINITY;
    }
    return val;
}

/* Einheiten des hybriden Ziels (seit 1.7.0): u_j = Summe von dr über die Zeilen 2 ... pos_j (Wirkung von drag = 1 auf
 * das Log-Niveau ohne den Faktor 1 / (1 + r)); cB = mean_j (u_j - u_1)^2 über die nobs Niveaufehler, cA = mean_j
 * (u_{j+h} - u_j)^2 über die Renditefehler. Beide Terme zählen damit in (Prozent p. a. drag)^2; nicht positive oder
 * nicht endliche Einheiten bleiben 1. Arbeitsfeld p->a (nobs Werte). */
static void bc_einheiten(bc_prob *p)
{
    const int64_t no = p->nobs;
    const int h = p->horizon;
    const int64_t nr = no > h ? no - h : 0;
    slc_acc u, s;
    int64_t t, o, j;
    double v;
    slc_acc_init(&u, 0.0);
    for (t = 0, o = 0; t < p->m && o < no; t++) {
        if (t > 0) slc_acc_add(&u, p->dr[t]);
        while (o < no && p->pos[o] - 1 == t) p->a[o++] = slc_acc_val(&u);
    }
    slc_acc_init(&s, 0.0);
    for (j = 0; j < no; j++) slc_acc_add(&s, (p->a[j] - p->a[0]) * (p->a[j] - p->a[0]));
    v = slc_acc_val(&s) / no;
    if (v > 0.0 && isfinite(v)) p->cB = v;
    if (nr > 0) {
        slc_acc_init(&s, 0.0);
        for (j = 0; j < nr; j++) slc_acc_add(&s, (p->a[j + h] - p->a[j]) * (p->a[j + h] - p->a[j]));
        v = slc_acc_val(&s) / nr;
        if (v > 0.0 && isfinite(v)) p->cA = v;
    }
}

static int bc_setup(sl_ctx *cx, bc_prob *p, int64_t m, const double *x, const double *c1, const double *c2, double lev,
                    const double *sp, const double *dr, int64_t nobs, const int32_t *pos, const double *logp,
                    int objective, int loss, int horizon, double hw, int hnorm, const double *par, int nfit,
                    const int32_t *fit)
{
    int64_t j;
    int k;
    if (m < 1 || nobs < 1 || c1 == NULL || sp == NULL || dr == NULL || pos == NULL || logp == NULL || par == NULL)
        return sl_fail(cx, SL_EARG, "backcast: leere Eingabe");
    if (objective < 1 || objective > 3 || loss < 1 || loss > 5)
        return sl_fail(cx, SL_EARG, "backcast: objective (1 bis 3) oder loss (1 bis 5) ungültig");
    if (horizon < 1) return sl_fail(cx, SL_EARG, "backcast: horizon muss >= 1 sein");
    if (hnorm != 0 && hnorm != 1) return sl_fail(cx, SL_EARG, "interner Fehler: backcast hnorm (0 oder 1)");
    if (nfit < 0 || nfit > 3 || (nfit > 0 && fit == NULL)) return sl_fail(cx, SL_EARG, "backcast: 0 bis 3 Parameter");
    for (j = 0; j < nobs; j++)
        if (pos[j] < 1 || pos[j] > m || (j > 0 && pos[j] <= pos[j - 1]))
            return sl_fail(cx, SL_EARG, "backcast: Beobachtungspositionen müssen aufsteigend in 1..%lld liegen",
                           (long long) m);
    for (k = 0; k < nfit; k++) {
        if (fit[k] < 1 || fit[k] > 3) return sl_fail(cx, SL_EARG, "backcast: Parameterindex %d ungültig (1 drag, 2 spread, 3 beta)", fit[k]);
        if (fit[k] == 3 && x == NULL) return sl_fail(cx, SL_EARG, "backcast: beta nur im Strukturmodell");
        for (j = 0; j < k; j++) if (fit[j] == fit[k]) return sl_fail(cx, SL_EARG, "backcast: Parameter doppelt");
    }
    memset(p, 0, sizeof *p);
    p->m = m; p->nobs = nobs; p->objective = objective; p->loss = loss; p->horizon = horizon; p->nfit = nfit;
    for (k = 0; k < nfit; k++) p->fit[k] = fit[k] - 1;
    p->x = x; p->c1 = c1; p->c2 = c2; p->sp = sp; p->dr = dr; p->logp = logp; p->pos = pos;
    p->lev = lev; p->hw = hw;
    for (k = 0; k < 3; k++) p->par[k] = par[k];
    p->rr = (double *) malloc(((size_t) 2 * m + (size_t) (3 + 2 + 2 + 3) * nobs) * sizeof(double));
    if (p->rr == NULL) return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher");
    p->w = p->rr + m; p->D = p->w + m; p->e = p->D + 3 * (size_t) nobs; p->q = p->e + 2 * (size_t) nobs;
    p->a = p->q + 2 * (size_t) nobs;   /* nobs Werte ls an den Beobachtungen, dahinter 2 nobs für median */
    p->cA = p->cB = 1.0;
    if (objective == 3 && hnorm == 0) bc_einheiten(p);
    return SL_OK;
}

#define BC_PROB_ARGS m, x, c1, c2, lev, sp, dr, nobs, pos, logp, objective, loss, horizon, hw, hnorm

/* Längen des Problems am Eingang der Schätzung (c1 trägt m, pos trägt nobs; x und c2 dürfen NULL sein) und der
 * Parameterwerte (3); die Zielfunktion je Schritt (bc_fg) prüft nicht */
static int bc_pruef(sl_ctx *cx, const char *fn, int64_t m, int64_t n_x, const double *x, int64_t n_c2, const double *c2,
                    int64_t n_sp, int64_t n_dr, int64_t nobs, int64_t n_logp, const char *fpar, int64_t n_par)
{
    if (slc_pruef_len(cx, fn, "x", n_x, x != NULL ? m : 0) != SL_OK ||
        slc_pruef_len(cx, fn, "c2", n_c2, c2 != NULL ? m : 0) != SL_OK ||
        slc_pruef_len(cx, fn, "sp", n_sp, m) != SL_OK ||
        slc_pruef_len(cx, fn, "dr", n_dr, m) != SL_OK || slc_pruef_len(cx, fn, "logp", n_logp, nobs) != SL_OK ||
        slc_pruef_len(cx, fn, fpar, n_par, 3) != SL_OK)
        return cx->status;
    return SL_OK;
}

/* Platz eines Ausgabefelds: mindestens soll (vom Aufrufer 0 für ein erlaubtes NULL); NULL hat Platz 0 */
static int bc_cap(sl_ctx *cx, const char *fn, const char *feld, int64_t cap, const void *ptr, int64_t soll)
{
    if (slc_pruef_cap(cx, fn, feld, cap, soll) != SL_OK) return cx->status;
    return ptr != NULL ? SL_OK : slc_pruef_len(cx, fn, feld, cap, 0);
}

int sl_backcast_obj(sl_ctx *cx, int64_t m, int64_t n_x, const double *x, const double *c1, int64_t n_c2,
                    const double *c2, double lev, int64_t n_sp, const double *sp, int64_t n_dr, const double *dr,
                    int64_t nobs, const int32_t *pos, int64_t n_logp, const double *logp, int objective, int loss,
                    int horizon, double hw, int hnorm, int64_t n_par, const double *par, int nfit, const int32_t *fit,
                    double *f, double *g, double *e_lvl, int64_t cap_e_ret, double *e_ret)
{
    bc_prob p;
    double th[3];
    int k, st;
    if (bc_pruef(cx, "sl_backcast_obj", m, n_x, x, n_c2, c2, n_sp, n_dr, nobs, n_logp, "par", n_par) != SL_OK ||
        bc_cap(cx, "sl_backcast_obj", "e_ret", cap_e_ret, e_ret, e_ret != NULL && nobs > horizon ? nobs - horizon : 0)
        != SL_OK)
        return cx->status;
    st = bc_setup(cx, &p, BC_PROB_ARGS, par, nfit, fit);
    if (st != SL_OK) return st;
    p.want_lvl = e_lvl != NULL; p.want_ret = e_ret != NULL;
    for (k = 0; k < nfit; k++) th[k] = par[fit[k] - 1];
    *f = bc_fg(&p, th, (g && nfit > 0) ? g : NULL);
    if (e_lvl) memcpy(e_lvl, p.e, (size_t) nobs * sizeof(double));
    if (e_ret && nobs > horizon) memcpy(e_ret, p.e + nobs, (size_t) (nobs - horizon) * sizeof(double));
    free(p.rr);
    return SL_OK;
}

int sl_backcast_loss(sl_ctx *cx, int64_t n, const double *e, int loss, double *value)
{
    double *a;
    if (n < 0 || loss < 1 || loss > 5) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_loss");
    a = (double *) malloc((size_t) (n > 0 ? n : 1) * sizeof(double));
    if (a == NULL) return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher");
    *value = bc_loss(loss, n, e, NULL, a);
    free(a);
    return SL_OK;
}

/* erstes Minimum (1-basiert, NA/NaN übergangen; 0 = keins) wie which.min */
static int64_t bc_which_min(int64_t n, const double *v, int64_t step)
{
    int64_t i, b = 0;
    for (i = 0; i < n; i++) {
        const double x = v[i * step];
        if (isnan(x)) continue;
        if (b == 0 || x < v[(b - 1) * step]) b = i + 1;
    }
    return b;
}

/* min wie R: fehlend, sobald ein Wert fehlt, sonst kleinster Wert */
static double bc_rmin(int64_t n, const double *v)
{
    int64_t i;
    double s = INFINITY;
    for (i = 0; i < n; i++) {
        if (isnan(v[i])) return v[i];
        if (v[i] < s) s = v[i];
    }
    return s;
}

/* sechs Kennzahlen einer Fehlerspalte x (n Werte); work n Werte */
static int bc_metric_col(int64_t n, const double *x, double *work, double *out)
{
    int64_t i, k = 0, last = -1;
    double mx = -INFINITY, med = 0.0, mq;
    int st;
    for (i = 0; i < n; i++) if (!isnan(x[i])) { work[k++] = fabs(x[i]); if (work[k - 1] > mx) mx = work[k - 1]; }
    for (i = 0; i < n; i++) if (isfinite(x[i])) last = i;
    st = sl_r_median(k, work, 0, 0, &med);
    if (st == SL_ENOMEM) return st;
    out[0] = med;
    out[1] = sl_r_mean(k, work);
    for (i = 0; i < k; i++) work[i] = work[i] * work[i];
    mq = sl_r_mean(k, work);
    out[2] = mq;
    out[3] = sqrt(mq);
    out[4] = mx;
    out[5] = last >= 0 ? fabs(x[last]) : SLR_NA;
    return SL_OK;
}

int sl_backcast_metric_table(sl_ctx *cx, int64_t n, int64_t G, int64_t n_err, const double *err, int64_t cap_best,
                             int32_t *best, int64_t cap_M, double *M)
{
    int64_t j, s;
    int k;
    double *work, *MM;
    if (n < 0 || G < 1 || err == NULL || best == NULL) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_metric_table");
    /* die besten Spalten (bis G) stehen im 32-Bit-Feld best */
    if (slc_pruef_bereich(cx, "sl_backcast_metric_table", "G", (double) G, G <= INT32_MAX, "[1, 2147483647]")
            != SL_OK ||
        slc_pruef_prod(cx, "sl_backcast_metric_table", "err", n, G, &s) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_metric_table", "err", n_err, s) != SL_OK ||
        slc_pruef_cap(cx, "sl_backcast_metric_table", "best", cap_best, 6) != SL_OK ||
        slc_pruef_prod(cx, "sl_backcast_metric_table", "M", 6, G, &s) != SL_OK ||
        bc_cap(cx, "sl_backcast_metric_table", "M", cap_M, M, M != NULL ? s : 0) != SL_OK)
        return cx->status;
    work = (double *) malloc((size_t) (n + 1) * sizeof(double));
    MM = M ? M : (double *) malloc((size_t) (6 * G) * sizeof(double));
    if (work == NULL || MM == NULL) { free(work); if (!M) free(MM); return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher"); }
    for (j = 0; j < G; j++) {
        if (bc_metric_col(n, err + j * n, work, MM + 6 * j) != SL_OK) {
            free(work); if (!M) free(MM);
            return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher");
        }
        if ((((j) + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) {
            free(work); if (!M) free(MM);
            return SL_EINTR;
        }
    }
    for (k = 0; k < 6; k++) best[k] = (int32_t) bc_which_min(G, MM + k, 6);
    free(work);
    if (!M) free(MM);
    return SL_OK;
}

int sl_backcast_grid(sl_ctx *cx, int64_t m, int64_t n_x, const double *x, const double *c1, int64_t n_c2,
                     const double *c2, double lev, int64_t n_sp, const double *sp, int64_t n_dr, const double *dr,
                     int64_t nobs, const int32_t *pos, int64_t n_logp, const double *logp, int objective, int loss,
                     int horizon, double hw, int hnorm, int64_t n_par0, const double *par0, int which, int64_t ng,
                     const double *grid, int metrics, double *vals, int64_t *ibest, double *vmin, int64_t cap_mbest,
                     int32_t *mbest, int *rand)
{
    bc_prob p;
    const int32_t fit1[1] = {which};
    double *col = NULL, *work = NULL, *M = NULL, gmin = INFINITY, gmax = -INFINITY;
    int64_t i, j;
    int st;
    if (which < 1 || which > 3 || ng < 1 || grid == NULL || vals == NULL) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_grid");
    if (bc_pruef(cx, "sl_backcast_grid", m, n_x, x, n_c2, c2, n_sp, n_dr, nobs, n_logp, "par0", n_par0) != SL_OK ||
        bc_cap(cx, "sl_backcast_grid", "mbest", cap_mbest, mbest, metrics ? 6 : 0) != SL_OK ||
        (metrics && slc_pruef_bereich(cx, "sl_backcast_grid", "ng", (double) ng, ng <= INT32_MAX, "[1, 2147483647]")
                        != SL_OK))   /* Gitterindizes im 32-Bit-Feld mbest */
        return cx->status;
    st = bc_setup(cx, &p, BC_PROB_ARGS, par0, 1, fit1);
    if (st != SL_OK) return st;
    p.want_lvl = metrics != 0;
    if (metrics) {
        col = (double *) malloc((size_t) (2 * nobs + 1) * sizeof(double));
        M = (double *) malloc((size_t) (6 * ng) * sizeof(double));
        if (col == NULL || M == NULL) { free(col); free(M); free(p.rr); return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher"); }
        work = col + nobs;
    }
    for (i = 0; i < ng; i++) {
        vals[i] = bc_fg(&p, grid + i, NULL);
        if (metrics) {
            for (j = 0; j < nobs; j++) col[j] = 0 - sl_expm1(p.e[j]);   /* relative Abweichung 1 - sim/real */
            if (bc_metric_col(nobs, col, work, M + 6 * i) != SL_OK) { free(col); free(M); free(p.rr); return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher"); }
        }
        if (grid[i] < gmin) gmin = grid[i];
        if (grid[i] > gmax) gmax = grid[i];
        if (((i + 1) & 0xFF) == 0 && sl_interrupted(cx)) { free(col); free(M); free(p.rr); return SL_EINTR; }
    }
    free(p.rr);
    *ibest = bc_which_min(ng, vals, 1);
    *vmin = bc_rmin(ng, vals);
    if (metrics) {
        int k;
        for (k = 0; k < 6; k++) mbest[k] = (int32_t) bc_which_min(ng, M + k, 6);
    }
    free(col); free(M);
    if (*ibest == 0) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_grid ohne Zielwert");
    if (rand) *rand = grid[*ibest - 1] == gmin || grid[*ibest - 1] == gmax;
    return SL_OK;
}

typedef struct { bc_prob *p; int64_t nbad; } bc1_data;

static double bc_f1(double t, void *data)
{
    bc1_data *d = (bc1_data *) data;
    const double v = bc_fg(d->p, &t, NULL);
    if (!isfinite(v)) { d->nbad++; return DBL_MAX; }   /* wie optimize: "NA/Inf replaced by maximum positive value" */
    return v;
}

int sl_backcast_fit1(sl_ctx *cx, int64_t m, int64_t n_x, const double *x, const double *c1, int64_t n_c2,
                     const double *c2, double lev, int64_t n_sp, const double *sp, int64_t n_dr, const double *dr,
                     int64_t nobs, const int32_t *pos, int64_t n_logp, const double *logp, int objective, int loss,
                     int horizon, double hw, int hnorm, int64_t n_par0, const double *par0, int which, double lo,
                     double hi, double tol, double *par, double *value, int64_t *nbad, int *rand)
{
    bc_prob p;
    bc1_data d;
    const int32_t fit1[1] = {which};
    double t;
    int st;
    if (which < 1 || which > 3 || !(lo < hi) || !(tol > 0)) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_fit1");
    if (bc_pruef(cx, "sl_backcast_fit1", m, n_x, x, n_c2, c2, n_sp, n_dr, nobs, n_logp, "par0", n_par0) != SL_OK)
        return cx->status;
    st = bc_setup(cx, &p, BC_PROB_ARGS, par0, 1, fit1);
    if (st != SL_OK) return st;
    d.p = &p; d.nbad = 0;
    t = sl_fmin(lo, hi, bc_f1, &d, tol);
    *par = t;
    *value = bc_fg(&p, &t, NULL);
    free(p.rr);
    if (nbad) *nbad = d.nbad;
    if (rand) *rand = t <= lo + 1e-6 * (hi - lo) || t >= hi - 1e-6 * (hi - lo);
    return SL_OK;
}

typedef struct { bc_prob *p; double xc[3], gc[3]; int have, use_g; } bc_data;

static double bc_obj(const double *th, void *data)
{
    bc_data *d = (bc_data *) data;
    double f;
    if (!d->use_g) return bc_fg(d->p, th, NULL);
    f = bc_fg(d->p, th, d->gc);
    memcpy(d->xc, th, (size_t) d->p->nfit * sizeof(double));
    d->have = 1;
    return f;
}

static void bc_gr(const double *th, double *g, void *data)
{
    bc_data *d = (bc_data *) data;
    const size_t sz = (size_t) d->p->nfit * sizeof(double);
    if (d->have && memcmp(d->xc, th, sz) == 0) memcpy(g, d->gc, sz);
    else (void) bc_fg(d->p, th, g);
}

int sl_backcast_fit(sl_ctx *cx, int64_t m, int64_t n_x, const double *x, const double *c1, int64_t n_c2,
                    const double *c2, double lev, int64_t n_sp, const double *sp, int64_t n_dr, const double *dr,
                    int64_t nobs, const int32_t *pos, int64_t n_logp, const double *logp, int objective, int loss,
                    int horizon, double hw, int hnorm, int64_t n_par0, const double *par0, int nfit, const int32_t *fit,
                    int64_t n_lo, const double *lo, int64_t n_hi, const double *hi, int64_t n_parscale,
                    const struct sl_opt_ctrl *ctrl, double *par, double *value, int *code, int *rand)
{
    bc_prob p;
    bc_data d;
    sl_opt_ctrl c;
    double th[3], fmin;
    int k, st, iter, nfev;
    if (nfit < 1) return sl_fail(cx, SL_EARG, "backcast: mindestens ein Parameter");
    if (lo == NULL || hi == NULL) return sl_fail(cx, SL_EARG, "backcast: Schranken fehlen");
    if (bc_pruef(cx, "sl_backcast_fit", m, n_x, x, n_c2, c2, n_sp, n_dr, nobs, n_logp, "par0", n_par0) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_fit", "lo", n_lo, nfit) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_fit", "hi", n_hi, nfit) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_fit", "parscale", n_parscale,
                      (ctrl != NULL && ctrl->parscale != NULL) ? nfit : 0) != SL_OK)
        return cx->status;
    st = bc_setup(cx, &p, BC_PROB_ARGS, par0, nfit, fit);
    if (st != SL_OK) return st;
    for (k = 0; k < nfit; k++) th[k] = par0[fit[k] - 1];
    d.p = &p; d.have = 0;
    d.use_g = (objective == 3 || loss <= 2);    /* glatte Verluste: analytisch; sonst Differenzen */
    if (ctrl) c = *ctrl;
    else { sl_opt_ctrl_default(&c, SL_OPT_PBFGS); c.maxit = BC_OPT_MAXIT; c.reltol = 1e7 * 2.220446049250313080847e-16; }
    /* lo, hi und parscale vom Aufrufer mit den übergebenen Längen (am Eingang gegen nfit geprüft) */
    st = sl_minimize(cx, SL_OPT_PBFGS, nfit, th, n_lo, lo, n_hi, hi, c.parscale ? n_parscale : 0, &c, bc_obj,
                     d.use_g ? bc_gr : NULL, &d, &fmin, code, &iter, &nfev);
    free(p.rr);
    if (st != SL_OK) return st;
    for (k = 0; k < nfit; k++) par[k] = th[k];
    *value = fmin;
    if (rand) {
        *rand = 0;
        for (k = 0; k < nfit; k++)
            if (th[k] <= lo[k] + BC_RAND_REL * (hi[k] - lo[k]) || th[k] >= hi[k] - BC_RAND_REL * (hi[k] - lo[k])) *rand |= 1 << k;
    }
    return SL_OK;
}

/* ── Vorbereitung, Modellrenditen, Lag, Fenster, Regressionspaare, Parametersatz ───────────────────────── */

int sl_backcast_prep(sl_ctx *cx, int64_t n, const double *idx, int64_t n_day, const double *day, int64_t n_ter,
                     const double *ter, int64_t n_rate, const double *rate, double leverage, int geometric,
                     double ter_basis, double rate_basis, int64_t lag, double *x, double *dd, double *ter_cost,
                     double *fin, double *sp_unit, double *dr_unit)
{
    int64_t i;
    double *x0, mlev;
    if (n < 1) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_prep");
    if (slc_pruef_len(cx, "sl_backcast_prep", "day", n_day, n) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_prep", "ter", n_ter, n) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_prep", "rate", n_rate, n) != SL_OK)
        return cx->status;
    x0 = (double *) malloc((size_t) n * sizeof(double));
    if (x0 == NULL) return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher");
    mlev = (leverage - 1 > 0 ? leverage - 1 : 0.0) + (-leverage > 0 ? -leverage : 0.0);
    for (i = 0; i < n; i++) dd[i] = i == 0 ? 1.0 : day[i] - day[i - 1];
    x0[0] = SLR_NA;
    bc_kette(cx, n - 1, idx, x0 + 1);
    for (i = 0; i < n; i++) {   /* Verschiebung wie .shift: lag > 0 verzögert */
        const int64_t s = i - lag;
        x[i] = (s >= 0 && s < n) ? x0[s] : SLR_NA;
    }
    free(x0);
    for (i = 0; i < n; i++) {
        ter_cost[i] = geometric ? sl_pow1m(ter[i] / 100, dd[i] / ter_basis) : ter[i] / 100 * dd[i] / ter_basis;
        fin[i] = (1 - leverage) * rate[i] / 100 * dd[i] / rate_basis;
        sp_unit[i] = mlev / 100 * dd[i] / rate_basis;
        dr_unit[i] = dd[i] / 100 / 365;
        SL_POLL(cx, i);
    }
    return SL_OK;
}

int sl_backcast_mr(sl_ctx *cx, int64_t n, int modell, int64_t n_x, const double *x, int64_t n_c1, const double *c1,
                   int64_t n_c2, const double *c2, double lev, int64_t n_ab, const double *ab, const double *sp,
                   int64_t n_dr, const double *dr, int64_t n_par, const double *par, double *r)
{
    int64_t t;
    if (n < 0 || modell < 0 || modell > 2 || sp == NULL || dr == NULL || par == NULL ||
        (modell == 0 && (x == NULL || c1 == NULL)) || (modell == 1 && (x == NULL || ab == NULL || c1 == NULL)) || (modell == 2 && c1 == NULL))
        return sl_fail(cx, SL_EARG, "interner Fehler: backcast_mr");
    /* Parameter (3) und Achsenabschnitt/Steigung (2) kommen aus einer früheren Schätzung zurück: Längen genau */
    if (slc_pruef_len(cx, "sl_backcast_mr", "x", n_x, x != NULL ? n : 0) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_mr", "c1", n_c1, c1 != NULL ? n : 0) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_mr", "c2", n_c2, c2 != NULL ? n : 0) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_mr", "ab", n_ab, ab != NULL ? 2 : 0) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_mr", "dr", n_dr, n) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_mr", "par", n_par, 3) != SL_OK)
        return cx->status;
    for (t = 0; t < n; t++) {
        if (modell == 1) {   /* seit 1.7.0 Achsenabschnitt je Kalendertag: a dd_t + b x_t (c1 = dd; bis 1.6.6 a + b x_t) */
            const double b = ab[0] * c1[t] + ab[1] * x[t];
            r[t] = (b - par[1] * sp[t]) - par[0] * dr[t];
        } else {
            r[t] = bc_r(modell == 0 ? x : NULL, c1, c2, lev, sp, dr, par, t);
        }
        SL_POLL(cx, t);
    }
    return SL_OK;
}

int sl_backcast_lag(sl_ctx *cx, int64_t n, const double *x, int64_t n_prod, const double *prod, double lev,
                    int64_t cap_cors, double *cors, int64_t cap_sd0, int *sd0, int *lag, int *code)
{
    int64_t i, j;
    int k, b = -1;
    double *pr, *xa, *ya, bv = 0.0;
    if (slc_pruef_len(cx, "sl_backcast_lag", "prod", n_prod, n) != SL_OK ||
        slc_pruef_cap(cx, "sl_backcast_lag", "cors", cap_cors, 5) != SL_OK ||
        slc_pruef_cap(cx, "sl_backcast_lag", "sd0", cap_sd0, 5) != SL_OK)
        return cx->status;
    pr = (double *) malloc((size_t) (3 * n + 1) * sizeof(double));
    if (pr == NULL) return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher");
    xa = pr + n; ya = xa + n;
    pr[0] = SLR_NA;
    bc_kette(cx, n - 1, prod, pr + 1);
    for (k = -2; k <= 2; k++) {
        int64_t m = 0;
        int z = 0, st;
        for (i = 0; i < n; i++) {
            const int64_t s = i - k;
            const double xs = (s >= 0 && s < n) ? x[s] : SLR_NA;
            if (isfinite(xs) && isfinite(pr[i])) { xa[m] = xs; ya[m] = pr[i]; m++; }
        }
        sd0[k + 2] = 0;
        if (m < BC_LAG_N_MIN) { cors[k + 2] = SLR_NA; continue; }
        st = sl_r_cov(cx, m, 1, m, xa, 1, m, ya, 4, 0, 1, 1, cors + k + 2, &z);
        if (st != SL_OK) { free(pr); return st; }
        sd0[k + 2] = z;
    }
    free(pr);
    for (j = 0; j < 5; j++) {
        const double v = (lev > 0 ? 1.0 : -1.0) * cors[j];
        if (isnan(v)) continue;
        if (b < 0 || v > bv) { b = (int) j; bv = v; }
    }
    *code = b < 0;
    *lag = b < 0 ? 0 : b - 2;
    return SL_OK;
}

int sl_backcast_window(sl_ctx *cx, int64_t n, const double *prod, int64_t n_idx, const double *idx, int64_t n_day,
                       const double *day, double start, double end, int64_t n_handel, const int *handel, int64_t lo,
                       int64_t hi, int64_t *w0, int64_t *w1, int64_t cap_pos, int32_t *pos, int64_t cap_logp,
                       double *logp, int64_t *nobs, int *code)
{
    int64_t i, k = 0, nh = 0, a = 0, b = 0;
    if (n < 1 || handel != NULL) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_window");
    if (slc_pruef_len(cx, "sl_backcast_window", "idx", n_idx, n) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_window", "day", n_day, n) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_window", "handel", n_handel, handel != NULL ? n : 0) != SL_OK)
        return cx->status;
    /* Die relativen Positionen der Zeilen lo..hi (bis hi - lo + 1) stehen im 32-Bit-Feld pos: ein vorgegebenes Fenster
     * (lo >= 1) wird hier am Eingang geprüft, das Fit-Fenster (lo <= 0), sobald es feststeht (vor dem ersten Schreiben) */
    if (lo >= 1 && lo <= hi && hi <= n &&
        slc_pruef_bereich(cx, "sl_backcast_window", "hi - lo + 1", (double) (hi - lo + 1), hi - lo + 1 <= INT32_MAX,
                          "[1, 2147483647]") != SL_OK)
        return cx->status;
    for (i = 0; i < n; i++) {   /* heutige Regel: Produkt und Index vorhanden (eine Maske kommt als handel) */
        const int h = !isnan(prod[i]) && !isnan(idx[i]) && !(day[i] < start) && !(day[i] > end);
        if (h) { nh++; if (!a) a = i + 1; b = i + 1; }
    }
    *w0 = a; *w1 = b;
    *code = nh < 20;
    if (lo <= 0) { lo = a; hi = b; }
    if (nh == 0 || lo < 1 || hi > n || lo > hi) { *nobs = 0; return SL_OK; }
    /* Platz für die Zeilen lo..hi, sobald das Fenster feststeht (vor dem ersten Schreiben) */
    if (slc_pruef_bereich(cx, "sl_backcast_window", "hi - lo + 1", (double) (hi - lo + 1), hi - lo + 1 <= INT32_MAX,
                          "[1, 2147483647]") != SL_OK ||
        slc_pruef_cap(cx, "sl_backcast_window", "pos", cap_pos, hi - lo + 1) != SL_OK ||
        slc_pruef_cap(cx, "sl_backcast_window", "logp", cap_logp, hi - lo + 1) != SL_OK)
        return cx->status;
    for (i = lo - 1; i < hi; i++) {
        const int h = !isnan(prod[i]) && !isnan(idx[i]) && !(day[i] < start) && !(day[i] > end);
        if (h) { pos[k] = (int32_t) (i - lo + 2); logp[k] = sl_log(prod[i]); k++; }
    }
    *nobs = k;
    return SL_OK;
}

int sl_backcast_regpairs(sl_ctx *cx, int64_t n, const double *prod, int64_t n_x, const double *x, int64_t n_dd,
                         const double *dd, int64_t nobs, const int32_t *pos, int64_t lo, double *y, double *xx,
                         double *ddo, int64_t *nok)
{
    int64_t j, k = 0;
    if (n < 1 || lo < 1 || (ddo != NULL && dd == NULL)) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_regpairs");
    if (slc_pruef_len(cx, "sl_backcast_regpairs", "x", n_x, n) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_regpairs", "dd", n_dd, dd != NULL ? n : 0) != SL_OK)
        return cx->status;
    for (j = 0; j < nobs; j++) {
        const int64_t o = pos[j] + lo - 1;   /* Zeile 1-basiert */
        double yy;
        if (o <= 1 || o > n) continue;
        yy = bc_paar(cx, prod[o - 1], prod[o - 2]);
        if (isfinite(yy) && isfinite(x[o - 1]) && !isnan(prod[o - 2])) {
            y[k] = yy; xx[k] = x[o - 1];
            if (ddo) ddo[k] = dd[o - 1];
            k++;
        }
    }
    *nok = k;
    return SL_OK;
}

int sl_backcast_fitset(sl_ctx *cx, int regel, int modell, double lev, int nfit, const int32_t *fit, int64_t cap_out,
                       int32_t *out, int *nout, int64_t cap_codes, int *codes, int *ncodes)
{
    int k, n = 0, hat[4] = {0, 0, 0, 0}, nc = 0, drop[4] = {0, 0, 0, 0};
    if (regel != 0 || nfit < 0 || nfit > 3) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_fitset");
    if (slc_pruef_cap(cx, "sl_backcast_fitset", "out", cap_out, 3) != SL_OK ||
        slc_pruef_cap(cx, "sl_backcast_fitset", "codes", cap_codes, 3) != SL_OK)
        return cx->status;
    for (k = 0; k < nfit; k++) { if (fit[k] < 1 || fit[k] > 3) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_fitset"); hat[fit[k]] = 1; }
    if (modell != 0 && hat[3]) { codes[nc++] = 4; drop[3] = 1; }
    /* seit 1.7.0: spread bei m(L) = max(L - 1, 0) + max(-L, 0) = 0 (0 < L <= 1) nicht bestimmbar (bis 1.6.6 nur L = 1;
     * für 0 < L < 1 lief die Schätzung an den Rand) */
    if (lev > 0 && lev <= 1 && hat[2]) { codes[nc++] = 5; drop[2] = 1; }
    else if (hat[1] && hat[2]) { codes[nc++] = 6; drop[2] = 1; }
    for (k = 0; k < nfit; k++) if (!drop[fit[k]]) out[n++] = fit[k];
    *nout = n; *ncodes = nc;
    return SL_OK;
}

/* ── Diagnosen ─────────────────────────────────────────────────────────────────────────────────────── */

int sl_backcast_diag(sl_ctx *cx, int64_t m, const double *r, int64_t nobs, const int32_t *pos, int64_t n_logp,
                     const double *logp, int64_t n_day_obs, const double *day_obs, int64_t cap_out, double *out,
                     double *rel, int *flags)
{
    int64_t i, j;
    double *lr, *ls, *so, *po, *rs, *rp, *df, yrs, ppy, v = 0.0, c = SLR_NA, mx;
    int sd0 = 0, st;
    if (m < 1 || nobs < 1) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_diag");
    if (slc_pruef_len(cx, "sl_backcast_diag", "logp", n_logp, nobs) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_diag", "day_obs", n_day_obs, nobs) != SL_OK ||
        slc_pruef_cap(cx, "sl_backcast_diag", "out", cap_out, 9) != SL_OK)
        return cx->status;
    for (j = 0; j < nobs; j++) if (pos[j] < 1 || pos[j] > m) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_diag");
    lr = (double *) malloc(((size_t) 2 * m + (size_t) 5 * nobs) * sizeof(double));
    if (lr == NULL) return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher");
    ls = lr + m; so = ls + m; po = so + nobs; rs = po + nobs; rp = rs + nobs; df = rp + nobs;
    for (i = 0; i < m; i++) lr[i] = bc_lr(r[i], i == 0);
    sl_r_cumsum(m, lr, ls);   /* Summenregel von R (kompensiert (Neumaier)) */
    for (j = 0; j < nobs; j++) {
        so[j] = ls[pos[j] - 1] - ls[pos[0] - 1];
        po[j] = logp[j] - logp[0];
    }
    yrs = (day_obs[nobs - 1] - day_obs[0]) / 365.25;
    for (j = 0; j + 1 < nobs; j++) {
        rs[j] = sl_expm1(so[j + 1] - so[j]);
        rp[j] = sl_expm1(po[j + 1] - po[j]);
        df[j] = rs[j] - rp[j];
    }
    if (yrs > 0) { st = sl_kal_ppy(cx, nobs, day_obs, 0, NULL, 0, &ppy); if (st != SL_OK) { free(lr); return st; } }
    else ppy = 252;
    st = sl_r_cov(cx, nobs - 1, 1, nobs - 1, df, 1, 0, NULL, 4, 0, 0, 1, &v, &sd0);
    if (st != SL_OK) { free(lr); return st; }
    sd0 = 0;
    if (nobs - 1 > 2) {
        st = sl_r_cov(cx, nobs - 1, 1, nobs - 1, rs, 1, nobs - 1, rp, 4, 0, 1, 1, &c, &sd0);
        if (st != SL_OK) { free(lr); return st; }
    }
    for (j = 0; j < nobs; j++) {
        rel[j] = 0 - sl_expm1(so[j] - po[j]);
        rs[j] = fabs(rel[j]);
    }
    mx = bc_rmax(nobs, rs);
    for (j = 0; j < nobs; j++) df[j] = (so[j] - po[j]) * (so[j] - po[j]);
    out[0] = yrs;
    out[1] = sqrt(v) * sqrt(ppy) * 100;
    out[2] = yrs > 0 ? (sl_expm1(so[nobs - 1] / yrs) - sl_expm1(po[nobs - 1] / yrs)) * 100 : SLR_NA;
    out[3] = yrs > 0 ? sl_expm1(so[nobs - 1] / yrs) * 100 : SLR_NA;
    out[4] = yrs > 0 ? sl_expm1(po[nobs - 1] / yrs) * 100 : SLR_NA;
    out[5] = sl_expm1(so[nobs - 1] - po[nobs - 1]) * 100;
    out[6] = mx * 100;
    out[7] = sqrt(sl_r_mean(nobs, df)) * 100;
    out[8] = c;
    /* Merker: Bit 0 Standardabweichung 0 (cor); Bit 1 (seit 1.7.0) R² = cor² der Renditen unter BC_R2_HINWEIS */
    *flags = (sd0 ? 1 : 0) | ((isfinite(c) && c * c < BC_R2_HINWEIS) ? 2 : 0);
    free(lr);
    return SL_OK;
}

/* ── Verkettung ────────────────────────────────────────────────────────────────────────────────────── */

int sl_backcast_k0(sl_ctx *cx, int64_t n, const double *prod, int64_t n_day, const double *day, int modus,
                   double sday, int64_t *k0, int64_t *last_obs, int *code)
{
    int64_t i, first = 0, last = 0, k = 0;
    if (n < 1 || modus < 0 || modus > 2) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_k0");
    if (slc_pruef_len(cx, "sl_backcast_k0", "day", n_day, n) != SL_OK) return cx->status;
    for (i = 0; i < n; i++) if (!isnan(prod[i])) { if (!first) first = i + 1; last = i + 1; }
    *last_obs = last; *code = 0;
    if (modus == 0 || !first) { *k0 = 0; return SL_OK; }
    if (modus == 1) { *k0 = first; return SL_OK; }
    for (i = 0; i < n; i++) if (!isnan(prod[i]) && day[i] >= sday) { k = i + 1; break; }
    *k0 = k; *code = k == 0;
    return SL_OK;
}

static int chain_kern(sl_ctx *cx, int64_t n, const double *prod, const double *idx, const double *r_mod,
                      const double *resid, int64_t k0, int fill, double rebase, double *value, double *ret,
                      double *model, int *source, int64_t *last_obs, int64_t *f0)
{
    int64_t i, j, first_idx = 0, last = 0, km = 0, ns, fz;
    double *ro, *la, *lm, *cl, *cm, *pf, *lv, *cs;
    int st = SL_OK;
    if (n < 1 || k0 < 0 || k0 > n || (fill != 1 && fill != 3 && fill != 5 && fill != 8))
        return sl_fail(cx, SL_EARG, "interner Fehler: backcast_chain");
    for (i = 0; i < n; i++) if (!isnan(idx[i])) { first_idx = i + 1; break; }
    for (i = 0; i < n; i++) if (!isnan(prod[i])) last = i + 1;
    if (!first_idx) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_chain ohne Indexwert");
    ro = (double *) malloc((size_t) (8 * n) * sizeof(double));
    if (ro == NULL) return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher");
    la = ro + n; lm = la + n; cl = lm + n; cm = cl + n; pf = cm + n; lv = pf + n; cs = lv + n;
    /* seit 1.7.0 Reststreuung (resid, n Werte, sonst NULL): zur Modellrendite der Reihe value addiert, model ohne */
    for (i = 0; i < n; i++) { ro[i] = resid ? r_mod[i] + resid[i] : r_mod[i]; source[i] = 0; }
    *last_obs = last;
    if (k0 > 0) {
        const int64_t a = k0 - 1;
        ns = n - a;
        if (fill == 8) {
            double *lr = cl, *stp = cm;   /* Arbeitsfelder, danach neu belegt */
            int64_t pp = -1, lastp = -1;
            for (j = 0; j < ns; j++) {
                lv[j] = isnan(prod[a + j]) ? SLR_NA : sl_log(prod[a + j]);
                lr[j] = bc_lk(r_mod[a + j]);
            }
            for (j = 0; j < ns; j++) if (!isnan(prod[a + j])) {
                if (pp >= 0 && j - pp > 1) {
                    const int64_t L = j - pp;
                    double adj, s;
                    s = sl_r_sum(L, lr + pp + 1, 0);
                    adj = ((lv[j] - lv[pp]) - s) / (double) L;
                    for (i = 0; i < L; i++) stp[i] = lr[pp + 1 + i] + adj;
                    sl_r_cumsum(L, stp, cs);
                    for (i = 0; i < L - 1; i++) lv[pp + 1 + i] = lv[pp] + cs[i];
                }
                pp = j; lastp = j;
            }
            for (j = lastp + 1; j < ns; j++) lv[j] = lv[lastp];
            for (j = 0; j < ns; j++) pf[j] = sl_exp(lv[j]);
        } else {
            st = sl_kal_spalte(cx, ns, prod + a, SL_ROLLE_KURS, fill, pf, NULL);
            if (st != SL_OK) { free(ro); return st; }
        }
        for (j = 0; j < ns; j++) source[a + j] = isnan(prod[a + j]) ? 2 : 1;
        for (i = last; i < n; i++) source[i] = 2;
        bc_kette(cx, ns - 1, pf, ro + a + 1);
        ro[a] = resid ? r_mod[a] + resid[a] : r_mod[a];
    }
    for (i = 0; i < n; i++) { la[i] = bc_lk(ro[i]); lm[i] = bc_lk(r_mod[i]); }
    fz = k0 > 0 ? (first_idx < k0 ? first_idx : k0) : first_idx;
    for (i = 0; i < fz; i++) la[i] = 0;
    for (i = 0; i < first_idx; i++) lm[i] = 0;
    sl_r_cumsum(n, la, cl);
    sl_r_cumsum(n, lm, cm);
    if (k0 > 0) {
        if (k0 >= first_idx) km = k0;
        else for (i = first_idx - 1; i < n; i++) if (!isnan(prod[i])) { km = i + 1; break; }
        for (i = 0; i < n; i++) {
            value[i] = prod[k0 - 1] * sl_exp(cl[i] - cl[k0 - 1]);
            model[i] = km > 0 ? prod[km - 1] * sl_exp(cm[i] - cm[km - 1]) : SLR_NA;
        }
    } else {
        for (i = 0; i < n; i++) { value[i] = 100 * sl_exp(cl[i]); model[i] = 100 * sl_exp(cm[i]); }
    }
    for (i = 0; i + 1 < fz; i++) value[i] = SLR_NA;
    for (i = 0; i + 1 < first_idx; i++) model[i] = SLR_NA;
    for (i = 0; i < n; i++) if (source[i] == 1) value[i] = prod[i];
    if (!isnan(rebase)) {
        const double s = rebase / value[fz - 1];
        for (i = 0; i < n; i++) { value[i] = value[i] * s; model[i] = model[i] * s; }
    }
    ret[0] = SLR_NA;
    bc_kette(cx, n - 1, value, ret + 1);
    *f0 = fz;
    free(ro);
    return st;
}

/* Reststreuung (seit 1.7.0): Residuen e = Produktrendite - Modellrendite aufeinanderfolgender Zeilen lo ... hi
 * (1-basiert, beide Kurse vorhanden, endlich) bilden den Vorrat (pool_n); die Rückrechnungszeilen sind 2 ... k0 (k0 > 0:
 * bis zur Verkettungszeile) bzw. 2 ... n (ohne Verkettung) mit endlicher Modellrendite (back_n). Ohne draws nur die
 * Zahlen; mit draws (back_n Indizes 1 ... pool_n, gleichmäßig mit Zurücklegen gezogen) out[t] = Vorrat[draws[j]] in den
 * Rückrechnungszeilen, sonst 0. */
int sl_backcast_resid(sl_ctx *cx, int64_t n, const double *prod, int64_t n_r_mod, const double *r_mod, int64_t lo,
                      int64_t hi, int64_t k0, int64_t n_draws, const int32_t *draws, int64_t *pool_n, int64_t *back_n,
                      double *out)
{
    int64_t i, np = 0, nb = 0, ende = k0 > 0 ? k0 : n;
    double *pool;
    if (n < 1 || lo < 1 || hi > n || lo > hi || k0 < 0 || k0 > n || (draws != NULL && out == NULL))
        return sl_fail(cx, SL_EARG, "interner Fehler: backcast_resid");
    if (slc_pruef_len(cx, "sl_backcast_resid", "r_mod", n_r_mod, n) != SL_OK) return cx->status;
    {   /* draws: eine Ziehung je Rückrechnungszeile mit endlicher Modellrendite (back_n, vor der Arbeit gezählt) */
        int64_t soll = 0;
        if (draws != NULL) for (i = 1; i < ende; i++) soll += isfinite(r_mod[i]) ? 1 : 0;
        if (slc_pruef_len(cx, "sl_backcast_resid", "draws", n_draws, soll) != SL_OK) return cx->status;
    }
    pool = (double *) malloc((size_t) n * sizeof(double));
    if (pool == NULL) return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher");
    for (i = lo; i < hi; i++) {   /* Zeile i + 1 (1-basiert) mit Vorzeile i */
        double e;
        if (isnan(prod[i]) || isnan(prod[i - 1]) || !isfinite(r_mod[i])) continue;
        e = bc_paar(cx, prod[i], prod[i - 1]) - r_mod[i];
        if (isfinite(e)) pool[np++] = e;
    }
    for (i = 1; i < ende; i++) if (isfinite(r_mod[i])) nb++;
    *pool_n = np; *back_n = nb;
    if (draws != NULL) {
        int64_t j = 0;
        for (i = 0; i < n; i++) out[i] = 0.0;
        for (i = 1; i < ende; i++) {
            if (!isfinite(r_mod[i])) continue;
            if (draws[j] < 1 || draws[j] > np) { free(pool); return sl_fail(cx, SL_EARG, "interner Fehler: backcast_resid"); }
            out[i] = pool[draws[j++] - 1];
        }
    }
    free(pool);
    return SL_OK;
}

/* seit 1.7.0 mit handel (nf Zeilen 0/1, m = Zahl der Einsen): prod, idx, r_mod und k0 beziehen sich auf die m
 * Handelszeilen; gerechnet wird dort (chain_kern), die Ausgaben haben nf Zeilen. Zeilen ohne Handel tragen value und
 * model der letzten Handelszeile davor (davor NA), source 2 nach dem Verkettungstag, sonst 0; ret aus value (dort 0).
 * last_obs und f0 zählen die nf Zeilen. Ohne handel: nf = m Zeilen wie bis 1.6.6. */
int sl_backcast_chain(sl_ctx *cx, int64_t nf, int64_t n_prod, const double *prod, int64_t n_idx, const double *idx,
                      int64_t n_r_mod, const double *r_mod, const int *handel, int64_t n_resid, const double *resid,
                      int64_t k0, int fill, double rebase, double *value, double *ret, double *model, int *source,
                      int64_t *last_obs, int64_t *f0)
{
    int64_t i, j, m = 0, lo = 0, fo = 0, *zeile;
    double *v, *rt, *md;
    int *sc, st;
    /* Zahl der Zeilen von prod, idx, r_mod und resid: Handelszeilen (ohne handel nf), vor der Arbeit gezählt */
    if (handel == NULL) m = nf;
    else {
        for (i = 0; i < nf; i++) m += handel[i] != 0;
        if (m < 1) return sl_fail(cx, SL_EARG, "interner Fehler: backcast_chain ohne Handelszeile");
    }
    if (slc_pruef_len(cx, "sl_backcast_chain", "prod", n_prod, m) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_chain", "idx", n_idx, m) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_chain", "r_mod", n_r_mod, m) != SL_OK ||
        slc_pruef_len(cx, "sl_backcast_chain", "resid", n_resid, resid != NULL ? m : 0) != SL_OK)
        return cx->status;
    if (handel == NULL) return chain_kern(cx, nf, prod, idx, r_mod, resid, k0, fill, rebase, value, ret, model, source,
                                          last_obs, f0);
    v = (double *) malloc((size_t) (3 * m) * sizeof(double));
    sc = (int *) malloc((size_t) m * sizeof(int));
    zeile = (int64_t *) malloc((size_t) m * sizeof(int64_t));
    if (v == NULL || sc == NULL || zeile == NULL) {
        free(v); free(sc); free(zeile);
        return sl_fail(cx, SL_ENOMEM, "backcast: kein Speicher");
    }
    rt = v + m; md = rt + m;
    st = chain_kern(cx, m, prod, idx, r_mod, resid, k0, fill, rebase, v, rt, md, sc, &lo, &fo);
    if (st == SL_OK) {
        for (i = 0, j = 0; i < nf; i++) if (handel[i]) zeile[j++] = i;
        for (i = 0, j = -1; i < nf; i++) {
            if (handel[i]) {
                j++;
                value[i] = v[j]; model[i] = md[j]; source[i] = sc[j];
            } else if (j < 0) {
                value[i] = SLR_NA; model[i] = SLR_NA; source[i] = 0;
            } else {
                value[i] = v[j]; model[i] = md[j]; source[i] = (k0 > 0 && j + 1 >= k0) ? 2 : 0;
            }
        }
        ret[0] = SLR_NA;
        bc_kette(cx, nf - 1, value, ret + 1);
        *last_obs = lo > 0 ? zeile[lo - 1] + 1 : 0;
        *f0 = fo > 0 ? zeile[fo - 1] + 1 : 0;
    }
    free(v); free(sc); free(zeile);
    return st;
}
