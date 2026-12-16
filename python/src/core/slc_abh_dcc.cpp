/* core/slc_abh_dcc.cpp – DCC(1,1): Filter und Schätzung des Korrelationsteils (SimLev core)
 * Verfahren:  Dynamische bedingte Korrelation nach Engle (2002) auf standardisierten Residuen
 *             z_t (Stufe 1: univariate GARCH, slc_gmo_garch.cpp):
 *               Q_t = (1 - a - b) Qbar + a z_{t-1} z_{t-1}' + b Q_{t-1},  Q_1 = Qbar,
 *               R_t = diag(Q_t)^{-1/2} Q_t diag(Q_t)^{-1/2},
 *               -l = 1/2 sum_t (log|R_t| + z_t' R_t^{-1} z_t - z_t' z_t).
 *             Der Filter ist der frühere eigene Kern dcc_filter (r/src/dependence_core_impl.h, nicht mehr
 *             vorhanden), Zeile für
 *             Zeile als C-ABI überführt: dieselbe Rechenfolge, dieselbe Cholesky-Zerlegung der
 *             kleinen Matrix (Pivot <= 1e-14: nicht positiv definit -> nll = 1e10, ok = 0,
 *             Korrelationen ab dieser Zeile NA).
 *             Schätzung (Stufe 2) ganz in C über die logistische Abbildung der eigenen R-Funktion
 *             dependence_dcc (r/R/abh_dependence.R): s = 0.999 plogis(th1), a = s plogis(th2), b = s - a
 *             (damit a, b > 0, a + b < 0.999); Start (qlogis(0.98/0.999), qlogis(0.03/0.98)).
 *             Bis 1.1.0 Nelder-Mead (höchstens 2000 Auswertungen, reltol 1e-10). BFGS mit
 *             analytischem Gradienten (dcc_fg_impl: Vorwärtsrekursion von dQ_t/da, dQ_t/db, Kettenregel
 *             über die logistische Abbildung), maxit 500, reltol 1e-12, gtol 1e-8, vom bisherigen
 *             Start. Die Likelihood hat oft mehrere lokale Minima (Grat kleines a / b nahe 1 gegen
 *             den Rand a -> 0); BFGS findet häufig ein besseres Becken als der bisherige Nelder-Mead,
 *             auf 160 simulierten Datensätzen in 2 bis 6 Fällen aber ein schlechteres (bewusst
 *             reiner BFGS ohne Nelder-Mead-Vorlauf). Scheitert
 *             BFGS (Start nicht endlich), läuft als Rückfall der bisherige Nelder-Mead.
 *             Ersetzt optim(Nelder-Mead) in dependence_dcc; zusammen mit slc_gmo_garch.cpp entfällt
 *             der zufällige gosolnp-Rückfall der GARCH-Stufe.
 * Quellen:    Engle, R. (2002). Dynamic conditional correlation: A simple class of multivariate
 *               generalized autoregressive conditional heteroskedasticity models. Journal of
 *               Business & Economic Statistics 20(3), 339–350.
 *             Nelder, J. A., Mead, R. (1965); Lagarias, J. C. u. a. (1998); Nocedal, J., Wright,
 *               S. J. (2006) (über slc_gop_opt.cpp). Griewank, A., Walther, A. (2008). Evaluating
 *               Derivatives, 2. Aufl., SIAM (Vorwärtsmodus). Magnus, J. R., Neudecker, H. (2019).
 *               Matrix Differential Calculus, 3. Aufl., Wiley (d log|R| = tr(R^-1 dR),
 *               d R^-1 = -R^-1 dR R^-1).
 *             Eigener SimLev-Code: dcc_filter (früher r/src/dependence_core_impl.h), dependence_dcc
 *               (r/R/abh_dependence.R).
 * Konstanten: keine; Verfahrensparameter wie dependence_dcc.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen (rugarch,
 *             Rsolnp nicht gelesen).
 * Prüforakel: der frühere eigene Weg dependence_dcc (optim, .dcc_filter).
 */
#include "slc_gkx_internal.h"
#include "slc_gsp_special.h"
#include "slc_models.h"
#include "slk_gnu_la.h"
#include "slc_gop_opt.h"

#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto DCC_CHOL_MIN = 1e-14;
static constexpr auto DCC_NLL_STRAFE = 1e10;
static constexpr auto DCC_LP_MIN = 1e-280;
static constexpr auto DCC_SUMME_MAX = 0.999;
static constexpr auto DCC_K_MIN = 2;
static constexpr auto DCC_START_A = 0.03;
static constexpr auto DCC_START_SUMME = 0.98;
static constexpr auto DCC_MAXIT = 500;
static constexpr auto DCC_RELTOL = 1e-12;
static constexpr auto DCC_NM_MAXFEV = 2000;
static constexpr auto DCC_NM_RELTOL = 1e-10;


/* Cholesky einer kleinen Matrix (zeilenweise k x k) wie chol_small im eigenen Kern; 0 = nicht PD */
static int chol_small(const double *A, double *L, int k)
{
    int i, j, m;
    for (i = 0; i < k * k; i++) L[i] = 0.0;
    for (i = 0; i < k; ++i) {
        for (j = 0; j <= i; ++j) {
            slc_sum s = A[i * k + j];
            for (m = 0; m < j; ++m) s -= L[i * k + m] * L[j * k + m];
            if (i == j) {
                if (s <= DCC_CHOL_MIN) return 0;
                L[i * k + i] = sqrt(s);
            } else {
                L[i * k + j] = s / L[j * k + j];
            }
        }
    }
    return 1;
}

/* Kern ohne Prüfung; work: 3 k^2 + k double */
static double dcc_run(int64_t n, int k, const double *Z, double a, double b, const double *Qbar, int keep,
                      double *Rt, int *okp, double *work)
{
    const int np = k * (k - 1) / 2;
    double *Q = work, *R = Q + k * k, *L = R + k * k, *y = L + k * k;
    slc_sum nll = 0.0;
    int ok = 1, i, j, m, p;
    int64_t t;
    for (i = 0; i < k; ++i) for (j = 0; j < k; ++j) Q[i * k + j] = Qbar[i + (size_t) k * j];
    if (keep && Rt) {
        const double na = slc_na_real();
        for (int64_t q = 0; q < n * np; q++) Rt[q] = na;
    }
    for (t = 0; t < n; ++t) {
        if (t > 0) {
            for (i = 0; i < k; ++i) for (j = 0; j < k; ++j)
                Q[i * k + j] = (1.0 - a - b) * Qbar[i + (size_t) k * j] +
                               a * Z[(t - 1) + (size_t) n * i] * Z[(t - 1) + (size_t) n * j] + b * Q[i * k + j];
        }
        for (i = 0; i < k; ++i) for (j = 0; j < k; ++j)
            R[i * k + j] = Q[i * k + j] / sqrt(Q[i * k + i] * Q[j * k + j]);
        if (!chol_small(R, L, k)) { ok = 0; break; }
        {
            slc_sum logdet = 0.0, quad = 0.0, zz = 0.0;
            for (i = 0; i < k; ++i) {                  /* L y = z (Vorwärtseinsetzen) */
                slc_sum s = Z[t + (size_t) n * i];
                for (m = 0; m < i; ++m) s -= L[i * k + m] * y[m];
                y[i] = s / L[i * k + i];
                quad += y[i] * y[i];
                zz += Z[t + (size_t) n * i] * Z[t + (size_t) n * i];
                logdet += 2.0 * sl_log(L[i * k + i]);
            }
            nll += 0.5 * (logdet + quad - zz);
        }
        if (keep && Rt) {
            p = 0;
            for (i = 0; i < k; ++i) for (j = i + 1; j < k; ++j) Rt[t + (size_t) n * p++] = R[i * k + j];
        }
    }
    if (!ok) nll = DCC_NLL_STRAFE;
    *okp = ok;
    return nll;
}

static int check_in(sl_ctx *cx, int64_t n, int k, const double *Z, const double *Qbar)
{
    if (n < 1 || k < 1) return sl_fail(cx, SL_ESMALL, "dcc: leere Eingabe (n = %lld, k = %d)", (long long) n, k);
    if (!slc_all_finite(n * k, Z)) return sl_fail(cx, SL_ENONFINITE, "dcc: Z enthält nicht endliche Werte");
    if (!slc_all_finite((int64_t) k * k, Qbar)) return sl_fail(cx, SL_ENONFINITE, "dcc: Qbar enthält nicht endliche Werte");
    return SL_OK;
}

/* Längen von Z (n k) und Qbar (k k), Produkte ohne Überlauf */
static int check_len(sl_ctx *cx, const char *fn, int64_t n, int k, int64_t n_Z, int64_t n_Qbar)
{
    int64_t s;
    if (slc_pruef_prod(cx, fn, "Z", n, k, &s) != SL_OK || slc_pruef_len(cx, fn, "Z", n_Z, s) != SL_OK ||
        slc_pruef_prod(cx, fn, "Qbar", k, k, &s) != SL_OK || slc_pruef_len(cx, fn, "Qbar", n_Qbar, s) != SL_OK)
        return cx->status;
    return SL_OK;
}

int sl_dcc_filter(sl_ctx *cx, int64_t n, int k, int64_t n_Z, const double *Z, double a, double b, int64_t n_Qbar,
                  const double *Qbar, int keep, double *nll, int64_t cap_Rt, double *Rt, int *ok)
{
    double *w;
    int64_t s;
    /* Rt: n k (k - 1) / 2 Plätze, nur bei keep beschrieben; NULL: 0 */
    if (check_len(cx, "sl_dcc_filter", n, k, n_Z, n_Qbar) != SL_OK ||
        slc_pruef_prod(cx, "sl_dcc_filter", "Rt", k, (int64_t) k - 1, &s) != SL_OK ||
        slc_pruef_prod(cx, "sl_dcc_filter", "Rt", n, keep ? s / 2 : 0, &s) != SL_OK ||
        (Rt ? slc_pruef_cap(cx, "sl_dcc_filter", "Rt", cap_Rt, s) : slc_pruef_len(cx, "sl_dcc_filter", "Rt", cap_Rt, 0))
            != SL_OK)
        return cx->status;
    int st = check_in(cx, n, k, Z, Qbar);
    if (st != SL_OK) return st;
    w = (double *) malloc((size_t) (3 * k * k + k) * sizeof(double));
    if (w == NULL) return sl_fail(cx, SL_ENOMEM, "dcc: kein Speicher");
    *nll = dcc_run(n, k, Z, a, b, Qbar, keep, Rt, ok, w);
    free(w);
    return SL_OK;
}

/* NLL und analytischer Gradient nach (a, b) in einem Durchlauf (Vorwärtsrekursion).
 *   dQ_t/da = -Qbar + z_{t-1} z_{t-1}' + b dQ_{t-1}/da,  dQ_t/db = -Qbar + Q_{t-1} + b dQ_{t-1}/db,
 *   dQ_1 = 0. Mit M = R^-1 - w w', w = R^-1 z_t, und dR_ij = dQ_ij / sqrt(q_ii q_jj)
 *   - R_ij (dq_ii / q_ii + dq_jj / q_jj) / 2 gilt d l_t = tr(M dR) / 2 = sum_ij N_ij dQ_ij / 2 mit
 *   N_ij = M_ij / sqrt(q_ii q_jj) (i != j), N_ii = (M_ii - 1 + w_i z_i) / q_ii, denn
 *   sum_j M_ij R_ij = (M R)_ii = 1 - w_i z_i (R w = z). R^-1 = L^-T L^-1 aus der Cholesky-Zerlegung.
 * Rechnung wie dcc_run (dieselbe Rekursion für Q, dieselbe Cholesky-Zerlegung und Schranke 1e-14),
 * aber mit zwei Beschleunigungen: R_ij = Q_ij / (r_i r_j) mit r_i = sqrt(q_ii) (k statt k^2 Wurzeln,
 * R_ii = 1 gesetzt) und log|R_t| = 2 log prod_i L_ii über ein laufendes Produkt, das vor dem
 * Unterlauf (< 1e-280; L_ii > 1e-7) und am Ende logarithmiert wird (ein Logarithmus für viele
 * Zeitpunkte statt k je Zeitpunkt). Der Wert weicht daher von dcc_run in den letzten Stellen ab.
 * Nicht positiv definit: +Inf (statt 1e10, damit die Liniensuche zurückgeht), Gradient NaN.
 * work: 6 k^2 + 3 k double. g: (dl/da, dl/db) (seit 1.6.4 stets mit Gradient; bis 1.6.3 dazu ein ungenutzter
 * Schalter want_g und die Hülle dcc_fg). */
#if defined(__GNUC__) || defined(__clang__)
#define DCC_FG_INLINE static inline __attribute__((always_inline))
#else
#define DCC_FG_INLINE static inline
#endif
DCC_FG_INLINE double dcc_fg_impl(int64_t n, int k, const double *Z, double a, double b, const double *Qbar,
                                 double *g, double *work)
{
    double *Q = work, *R = Q + k * k, *L = R + k * k, *y = L + k * k, *Da = y + k, *Db = Da + k * k,
           *Li = Db + k * k, *w = Li + k * k, *r = w + k;
    slc_sum qz = 0.0, lsum = 0.0;
    double lp = 1.0, ga = 0.0, gb = 0.0, nll;
    const double c0 = 1.0 - a - b;
    int i, j, m;
    int64_t t;
    for (i = 0; i < k; ++i) for (j = 0; j < k; ++j) {
        Q[i * k + j] = Qbar[i + (size_t) k * j];
        Da[i * k + j] = 0.0; Db[i * k + j] = 0.0;
    }
    for (t = 0; t < n; ++t) {
        const double *zt = Z + t;
        if (t > 0) {
            const double *zp = Z + (t - 1);
            for (i = 0; i < k; ++i) for (j = 0; j < k; ++j) {
                const double qb = Qbar[i + (size_t) k * j], zz = zp[(size_t) n * i] * zp[(size_t) n * j];
                Da[i * k + j] = (zz - qb) + b * Da[i * k + j];
                Db[i * k + j] = (Q[i * k + j] - qb) + b * Db[i * k + j];
                Q[i * k + j] = c0 * qb + a * zz + b * Q[i * k + j];
            }
        }
        for (i = 0; i < k; ++i) r[i] = sqrt(Q[i * k + i]);
        for (i = 0; i < k; ++i) for (j = 0; j < k; ++j)
            R[i * k + j] = (i == j) ? 1.0 : Q[i * k + j] / (r[i] * r[j]);
        if (!chol_small(R, L, k)) goto bad;
        {
            slc_sum quad = 0.0, zz = 0.0;
            for (i = 0; i < k; ++i) {
                slc_sum s = zt[(size_t) n * i];
                for (m = 0; m < i; ++m) s -= L[i * k + m] * y[m];
                y[i] = s / L[i * k + i];
                quad += y[i] * y[i];
                zz += zt[(size_t) n * i] * zt[(size_t) n * i];
                lp *= L[i * k + i];
                if (lp < DCC_LP_MIN) { lsum += sl_log(lp); lp = 1.0; }
            }
            qz += quad - zz;
        }
        if (t == 0) continue;                      /* dQ_1 = 0 */
        for (i = k - 1; i >= 0; --i) {             /* L' w = y */
            double s = y[i];
            for (m = i + 1; m < k; ++m) s -= L[m * k + i] * w[m];
            w[i] = s / L[i * k + i];
        }
        for (j = 0; j < k; ++j) {                  /* Li = L^-1 (unteres Dreieck) */
            Li[j * k + j] = 1.0 / L[j * k + j];
            for (i = j + 1; i < k; ++i) {
                double s = 0.0;
                for (m = j; m < i; ++m) s -= L[i * k + m] * Li[m * k + j];
                Li[i * k + j] = s / L[i * k + i];
            }
        }
        {
            double sa = 0.0, sb = 0.0;
            for (i = 0; i < k; ++i) for (j = i; j < k; ++j) {
                double ri = 0.0, nij;                  /* (R^-1)_ij = sum_{m >= j} Li_mi Li_mj */
                for (m = j; m < k; ++m) ri += Li[m * k + i] * Li[m * k + j];
                if (i == j) nij = (ri - w[i] * w[i] - 1.0 + w[i] * zt[(size_t) n * i]) / Q[i * k + i];
                else nij = 2.0 * (ri - w[i] * w[j]) / (r[i] * r[j]);
                sa += nij * Da[i * k + j]; sb += nij * Db[i * k + j];
            }
            ga += sa; gb += sb;
        }
    }
    nll = (lsum + sl_log(lp)) + 0.5 * qz;
    if (!isfinite(nll)) goto bad;
    g[0] = 0.5 * ga; g[1] = 0.5 * gb;
    return nll;
bad:
    g[0] = g[1] = NAN;
    return INFINITY;
}

typedef struct {
    int64_t n;
    int k;
    const double *Z, *Qbar;
    double *work;
    sl_ctx *cx;
    double xc[2], gc[2];
    int have;
} dcc_data;

static void dcc_par(sl_ctx *cx, const double *th, double *a, double *b)
{
    double p[2], s;
    sl_plogis(cx, 2, th, p);
    s = DCC_SUMME_MAX * p[0];
    *a = s * p[1];
    *b = s - *a;
}

static double dcc_obj(const double *th, void *data)
{
    dcc_data *d = (dcc_data *) data;
    double a, b;
    int ok;
    dcc_par(d->cx, th, &a, &b);
    return dcc_run(d->n, d->k, d->Z, a, b, d->Qbar, 0, NULL, &ok, d->work);
}

/* f und Gradient in theta (logistische Abbildung wie bisher); Kettenregel über
 * s = 0.999 p1, a = s p2, b = s - a mit p_i = plogis(th_i), dp_i/dth_i = plogis(th_i) plogis(-th_i)
 * (ohne Auslöschung in 1 - p). */
static double dcc_fg_th(dcc_data *d, const double *th, double *g)
{
    double v[4], p[4], a, b, s, gab[2], f;
    v[0] = th[0]; v[1] = th[1]; v[2] = -th[0]; v[3] = -th[1];
    sl_plogis(d->cx, 4, v, p);
    s = 0.999 * p[0];
    a = s * p[1];
    b = s - a;
    f = dcc_fg_impl(d->n, d->k, d->Z, a, b, d->Qbar, gab, d->work);
    g[0] = 0.999 * p[0] * p[2] * (gab[0] * p[1] + gab[1] * p[3]);
    g[1] = s * p[1] * p[3] * (gab[0] - gab[1]);
    return f;
}

static double dcc_fobj(const double *th, void *data)
{
    dcc_data *d = (dcc_data *) data;
    double f = dcc_fg_th(d, th, d->gc);
    d->xc[0] = th[0]; d->xc[1] = th[1];
    d->have = 1;
    return f;
}

static void dcc_fgr(const double *th, double *g, void *data)
{
    dcc_data *d = (dcc_data *) data;
    if (d->have && memcmp(d->xc, th, 2 * sizeof(double)) == 0) { g[0] = d->gc[0]; g[1] = d->gc[1]; }
    else (void) dcc_fg_th(d, th, g);
}

/* Schätzung vom Start th0 (BFGS, Rückfall Nelder-Mead); d.work und d.cx belegt. th: Endpunkt, *fmin, *code */
static int dcc_fit_from(sl_ctx *cx, dcc_data *d, int64_t n_parscale, const sl_opt_ctrl *ctrl, const double *th0,
                        double *th, double *fmin, int *code)
{
    sl_opt_ctrl c;
    sl_ctx sub;
    int st, iter, nfev;
    *fmin = INFINITY;
    th[0] = th0[0]; th[1] = th0[1];
    if (ctrl) c = *ctrl;
    else { sl_opt_ctrl_default(&c, SL_OPT_BFGS); c.maxit = DCC_MAXIT; c.reltol = DCC_RELTOL; }
    d->have = 0;
    sl_ctx_init(&sub);
    sub.interrupted = cx->interrupted; sub.host = cx->host;   /* Abbruchhaken erben (Fehler bleiben in sub) */
    /* parscale aus ctrl des Aufrufers (n_parscale Werte, am Eingang der Schätzung geprüft) */
    st = sl_minimize(&sub, SL_OPT_BFGS, 2, th, 0, NULL, 0, NULL, c.parscale ? n_parscale : 0, &c, dcc_fobj, dcc_fgr, d,
                     fmin, code, &iter, &nfev);
    if (st == SL_EINTR) return sl_fail(cx, SL_EINTR, "%s", sub.msg);
    if (st != SL_OK || !isfinite(*fmin)) {
        /* Rückfall wie bis 1.1.0: Nelder-Mead über dcc_run (nicht positiv definit: 1e10) */
        th[0] = th0[0]; th[1] = th0[1];
        sl_opt_ctrl_default(&c, SL_OPT_NM); c.maxfev = DCC_NM_MAXFEV; c.reltol = DCC_NM_RELTOL;
        st = sl_minimize(cx, SL_OPT_NM, 2, th, 0, NULL, 0, NULL, 0, &c, dcc_obj, NULL, d, fmin, code, &iter, &nfev);
    }
    return st;
}

/* Startraster (a, b) mit a + b < 0.999; seit 1.7.1 auch kleines a (0.003, 0.006) und b nahe 0 bis 0.4 (bei a nahe 0
 * liegt das beste Maximum oft dort; bis 1.7.0 a ab 0.01, b ab 0.5) */
static const double DCC_RASTER_A[] = {0.003, 0.006, 0.01, 0.03, 0.05, 0.1, 0.2, 0.3};
static const double DCC_RASTER_B[] = {1e-6, 0.1, 0.2, 0.3, 0.4, 0.5, 0.7, 0.8, 0.9, 0.95, 0.97};
static constexpr auto DCC_RASTER_A_BISHER = 0.01;   /* Raster bis 1.7.0: a ab 0.01, b ab 0.5 */
static constexpr auto DCC_RASTER_B_BISHER = 0.5;

static int dcc_fit_impl(sl_ctx *cx, int64_t n, int k, int64_t n_Z, const double *Z, int64_t n_Qbar, const double *Qbar,
                        int64_t n_parscale, const sl_opt_ctrl *ctrl, int raster, double *a, double *b, double *nll,
                        int *code, int64_t cap_theta, double *theta)
{
    dcc_data d;
    sl_ctx scratch;
    double th[2], th0[2], q[2], fmin = INFINITY;
    const char *fn = raster ? "sl_dcc_fit_raster" : "sl_dcc_fit";
    /* Längen einmal am Eingang der Schätzung (nicht je Schritt des Optimierers) */
    if (check_len(cx, fn, n, k, n_Z, n_Qbar) != SL_OK ||
        slc_pruef_len(cx, fn, "parscale", n_parscale, (ctrl != NULL && ctrl->parscale != NULL) ? 2 : 0) != SL_OK ||
        (theta ? slc_pruef_cap(cx, fn, "theta", cap_theta, 2) : slc_pruef_len(cx, fn, "theta", cap_theta, 0)) != SL_OK)
        return cx->status;
    int st = check_in(cx, n, k, Z, Qbar);
    if (st != SL_OK) return st;
    if (k < DCC_K_MIN) return sl_fail(cx, SL_ESMALL, "dcc: mindestens zwei Reihen");
    d.work = (double *) malloc((size_t) (6 * k * k + 3 * k) * sizeof(double));
    if (d.work == NULL) return sl_fail(cx, SL_ENOMEM, "dcc: kein Speicher");
    sl_ctx_init(&scratch);
    d.n = n; d.k = k; d.Z = Z; d.Qbar = Qbar; d.cx = &scratch; d.have = 0;
    q[0] = DCC_START_SUMME / DCC_SUMME_MAX; q[1] = DCC_START_A / DCC_START_SUMME;
    sl_qlogis(&scratch, 2, q, th0);
    /* BFGS mit analytischem Gradienten vom bisherigen Start */
    st = dcc_fit_from(cx, &d, n_parscale, ctrl, th0, th, &fmin, code);
    if (st == SL_OK && raster) {
        /* Startraster: ist ein Rasterpunkt echt besser als die Schätzung vom bisherigen Start, eine zweite Schätzung
         * vom besten Rasterpunkt (Gleichstand: der erste in Rasterfolge); das bessere Ergebnis zählt. Sonst bleibt die
         * Schätzung vom bisherigen Start unverändert. Seit 1.7.1 je Teil des Rasters: Teil 0 = Raster bis 1.7.0
         * (a >= 0.01 und b >= 0.5, Schätzung wie bisher), Teil 1 = die übrigen Punkte (kleines a oder b unter 0.5);
         * eine dritte Schätzung zählt nur, wenn sie echt besser ist (das Ergebnis ist nie schlechter als bis 1.7.0). */
        double fb[2] = {INFINITY, INFINITY}, ab[2] = {0, 0}, bb[2] = {0, 0}, g[2];
        const double f0 = fmin;
        for (size_t i = 0; i < sizeof DCC_RASTER_A / sizeof DCC_RASTER_A[0] && st == SL_OK; i++)
            for (size_t j = 0; j < sizeof DCC_RASTER_B / sizeof DCC_RASTER_B[0]; j++) {
                const double ra = DCC_RASTER_A[i], rb = DCC_RASTER_B[j];
                if (!(ra + rb < DCC_SUMME_MAX)) continue;
                const int teil = (ra >= DCC_RASTER_A_BISHER && rb >= DCC_RASTER_B_BISHER) ? 0 : 1;
                if (sl_interrupted(cx)) { st = SL_EINTR; break; }   /* je Rasterpunkt: eine Auswertung O(n k^2) */
                const double f = dcc_fg_impl(n, k, Z, ra, rb, Qbar, g, d.work);
                if (f < fb[teil]) { fb[teil] = f; ab[teil] = ra; bb[teil] = rb; }
            }
        for (int teil = 0; teil < 2 && st == SL_OK; teil++) {
            if (!(fb[teil] < f0)) continue;
            double t0[2], t1[2], f1;
            int c1;
            q[0] = (ab[teil] + bb[teil]) / DCC_SUMME_MAX; q[1] = ab[teil] / (ab[teil] + bb[teil]);
            sl_qlogis(&scratch, 2, q, t0);
            if (teil == 0) st = dcc_fit_from(cx, &d, n_parscale, ctrl, t0, t1, &f1, &c1);
            else {
                /* neuer Teil: scheitert die Schätzung dort, bleibt das bisherige Ergebnis (Abbruch durch den Nutzer
                 * wird gemeldet) */
                sl_ctx sub;
                sl_ctx_init(&sub);
                sub.interrupted = cx->interrupted; sub.host = cx->host;
                const int s1 = dcc_fit_from(&sub, &d, n_parscale, ctrl, t0, t1, &f1, &c1);
                if (s1 == SL_EINTR) st = sl_fail(cx, SL_EINTR, "%s", sub.msg);
                if (s1 != SL_OK) continue;
            }
            if (st == SL_OK && f1 < fmin) { th[0] = t1[0]; th[1] = t1[1]; fmin = f1; *code = c1; }
        }
    }
    free(d.work);
    if (st != SL_OK) return st;
    dcc_par(&scratch, th, a, b);
    *nll = fmin;
    if (theta) { theta[0] = th[0]; theta[1] = th[1]; }
    return SL_OK;
}

int sl_dcc_fit(sl_ctx *cx, int64_t n, int k, int64_t n_Z, const double *Z, int64_t n_Qbar, const double *Qbar,
               int64_t n_parscale, const sl_opt_ctrl *ctrl, double *a, double *b, double *nll, int *code,
               int64_t cap_theta, double *theta)
{
    return dcc_fit_impl(cx, n, k, n_Z, Z, n_Qbar, Qbar, n_parscale, ctrl, 0, a, b, nll, code, cap_theta, theta);
}

int sl_dcc_fit_raster(sl_ctx *cx, int64_t n, int k, int64_t n_Z, const double *Z, int64_t n_Qbar, const double *Qbar,
                      int64_t n_parscale, const sl_opt_ctrl *ctrl, double *a, double *b, double *nll, int *code,
                      int64_t cap_theta, double *theta)
{
    return dcc_fit_impl(cx, n, k, n_Z, Z, n_Qbar, Qbar, n_parscale, ctrl, 1, a, b, nll, code, cap_theta, theta);
}
