/* core/slc_gmo_msgarch.cpp – MS-GARCH(1,1) mit Normalverteilung und univariates Gauß-HMM
 *                      (SimLev core)
 * Verfahren:  Modell nach Haas, Mittnik, Paolella (2004): K Regime mit je einem GARCH(1,1)- bzw.
 *             GJR-GARCH(1,1)-Varianzpfad, die parallel auf den Daten laufen; Mittelwert 0;
 *             Regimewechsel als Markov-Kette mit Übergangsmatrix P (Zeile = von). Likelihood über
 *             den Hamilton-Filter (Hamilton 1989): h[1,k] = h1, h[t,k] = omega_k + (alpha_k +
 *             gamma_k 1{y_{t-1} < 0}) y_{t-1}^2 + beta_k h[t-1,k], f_t = sum_k pred[t,k] phi_k,
 *             filt = pred phi / f_t, pred[t+1,j] = sum_i P[i,j] filt[t,i], loglik = sum log f_t.
 *             Der Filter ist der frühere eigene Kern simlev_ms_garch_filter (r/src/ms_garch_impl.c, nicht
 *             mehr vorhanden),
 *             Zeile für Zeile als C-ABI überführt (gleiche Rechenfolge und Klammerung); die
 *             Zielfunktion rechnet dieselben Schritte ohne die n x K-Felder.
 *             Umparametrisierung, stationäre Verteilung, Startwerte und Ablauf wie die eigene
 *             R-Funktion .ms_garch_fit (r/R/boo_ms_garch.R, eigener Code):
 *             .ms_garch_unpack/.ms_garch_pack, stationäre Verteilung (sl_msgarch_stat, seit 1.6.5 direkt gelöst), Startfamilie 1 aus
 *             dem Baum-Welch-EM des Gauß-HMM (Baum u. a. 1970; wie .hmm_em mit Start
 *             .hmm_init_rank, r/R/reg_regimes.R), Startfamilie 2 aus der Rangeinteilung der
 *             rollierenden Volatilität (.rolling_vol, Quantile, .assign_regimes,
 *             .estimate_trans_mat), je mit dem festen Raster (alpha, gamma, beta) und den
 *             Start-Übergangsmatrizen P0 und P99. Optimierung ganz in C mit BFGS (slc_gop_opt.cpp,
 *             maxit 500, reltol 1e-10; mit analytischem Gradienten, siehe ms_grad_w) von
 *             jedem Startpunkt; der beste Lauf gewinnt, bei Gleichstand der erste. Ergänzung in C:
 *             sl_msgarch_estimate_mt startet nach den beiden bisherigen Punkten (bester Rasterpunkt je
 *             Familie) auch von den übrigen Rasterpunkten; von denselben zwei Starts fand BFGS auf
 *             flachen, mehrgipfligen Likelihoods mitunter ein anderes lokales Maximum als optim.
 *             GJR je Regime mit gamma < 0, solange alpha + gamma > 0
 *             (Umparametrisierung (alpha/2, (alpha + gamma)/2, beta) wie in slc_gmo_garch.cpp; Glosten,
 *             Jagannathan, Runkle 1993), Raster dafür um zwei Punkte mit gamma < 0 ergänzt (GJR 20
 *             statt 12 Starts, sGARCH unverändert 12). Danach Regime aufsteigend nach unbedingter
 *             Varianz, letzter Filterlauf, Mischungsvarianz und Viterbi-Pfad (Viterbi 1967; wie
 *             .hmm_viterbi, erstes Maximum). Ein nicht endlicher Wert der Zielfunktion zählt als
 *             +Inf (statt des Strafwerts 1e10 in R).
 *             HMM: skalierter Vorwärts-Rückwärts-Schritt wie der eigene Kern hmm_fb_raw
 *             (slk_reg_research.h); M-Schritt mit gewichteten Mitteln und Varianzen
 *             (plus ridge), Abbruch bei |l - l_alt| < tol (1 + |l|).
 *             Quantile Typ 7 nach der dokumentierten Formel (1 - g) x_j + g x_{j+1}
 *             (Hyndman, Fan 1996); Rang mit Mittelrängen bei Bindungen; Einteilung in K gleich
 *             breite Intervalle der Ränge mit um 0.1 % der Spannweite erweiterten Rändern
 *             (dokumentiertes Verhalten von cut); Median als Mittel der beiden mittleren Werte.
 *             Summen über die Zeit kompensiert (Neumaier 1974), außer im überführten Filter.
 *             f und g in einem Durchlauf (ms_fc/ms_gc), Starts auf Wunsch parallel
 *             (sl_msgarch_estimate_mt, POSIX-Threads mit SLC_THREADS), Auswahl in fester Reihenfolge;
 *             Ergebnisse bitgleich zu 1.1.0 und unabhängig von der Zahl der Threads.
 * Quellen:    Haas, M., Mittnik, S., Paolella, M. S. (2004). A new approach to Markov-switching
 *               GARCH models. Journal of Financial Econometrics 2(4), 493–530.
 *             Hamilton, J. D. (1989). A new approach to the economic analysis of nonstationary
 *               time series and the business cycle. Econometrica 57(2), 357–384.
 *             Baum, L. E., Petrie, T., Soules, G., Weiss, N. (1970). A maximization technique
 *               occurring in the statistical analysis of probabilistic functions of Markov chains.
 *               The Annals of Mathematical Statistics 41(1), 164–171.
 *             Viterbi, A. J. (1967). Error bounds for convolutional codes and an asymptotically
 *               optimum decoding algorithm. IEEE Transactions on Information Theory 13(2), 260–269.
 *             Hyndman, R. J., Fan, Y. (1996). Sample quantiles in statistical packages. The
 *               American Statistician 50(4), 361–365.
 *             Neumaier, A. (1974). ZAMM 54(1), 39–51. Nocedal, Wright (2006) (BFGS, slc_gop_opt.cpp).
 *             Kim, C.-J. (1994). Dynamic linear models with Markov-switching. Journal of
 *               Econometrics 60(1–2), 1–22 (Rückwärtsschritt der Glättung, sl_msgarch_smooth).
 *             Glosten, L. R., Jagannathan, R., Runkle, D. E. (1993). The Journal of Finance
 *               48(5), 1779–1801 (Bereich der GJR-Parameter).
 *             Griewank, A., Walther, A. (2008). Evaluating Derivatives: Principles and Techniques
 *               of Algorithmic Differentiation, 2. Aufl., SIAM (Vorwärtsmodus; der Gradient ist
 *               von Hand nach der Kettenregel geschrieben, kein Werkzeug).
 *             Golub, G. H., Van Loan, C. F. (2013). Matrix Computations, 4. Aufl., Johns Hopkins
 *               University Press. Alg. 3.4.1 (LU mit Spaltenpivotsuche, Ableitung der stationären
 *               Verteilung).
 *             Eigener SimLev-Code: die früheren Dateien r/R/ms_garch.R, davor r/src/ms_garch_impl.c, und r/R/regimes.R (.hmm_em,
 *               .hmm_init_rank, .hmm_init_cl, .hmm_viterbi, .ldmvn), hmm_forward_backward und
 *               roll_mean_core (slk_gfe_research.h).
 * Konstanten: 2 pi wie im eigenen Filter (2.0 * pi, pi aus slc_constants.h); Verfahrensparameter
 *             wie .ms_garch_fit (Raster, P99, 0.9 bei leeren Zeilen, HMM 300 Schritte, tol 1e-7,
 *             Fenster 21, ridge 1e-10 + 1e-6 var).
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen (MSGARCH nicht
 *             gelesen).
 * Prüforakel: der bisherige eigene Fit .ms_garch_fit (optim-BFGS) und MSGARCH 2.51 (nur
 *             Plausibilität); SimLev 1.0.0 und MSGARCH-Vergleichswerte,
 *             Gradient gegen zentrale Differenzen; SimLev 1.1.0.
 */
#include "slc_gkx_internal.h"
#include "slc_models.h"
#include "slk_gnu_la.h"
#include "slc_gop_opt.h"
#include "slc_constants.h"
#include "slc_gpa_prep.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"

#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"
#ifdef SLC_THREADS
#include <pthread.h>
#endif

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto MS_K_MAX = 1000;
static constexpr auto MARKOV_PIVOT_MIN = 1e-13;
static constexpr auto MARKOV_NEG_TOL = 1e-12;
static constexpr auto MS_STAT_IT_MAX = 1000;
static constexpr auto MS_STAT_TOL = 1e-12;
static constexpr auto MS_GRAD_IT_MAX = 1000;
static constexpr auto MS_GRAD_TOL = 1e-12;
static constexpr auto MS_PTII_MIN = 0.05;
static constexpr auto MS_N_MIN = 10;
static constexpr auto MS_K_MAX_GRAD = 64;
static constexpr auto MS_MAXIT = 500;
static constexpr auto MS_RELTOL = 1e-10;
static constexpr auto MS_FIXP_DIAG = 0.9;
static constexpr auto MS_FIXP_REST = 0.1;
static constexpr auto MS_P99_DIAG = 0.99;
static constexpr auto MS_P99_REST = 0.01;
static constexpr auto HMM_A_DIAG = 0.9;
static constexpr auto HMM_K_MAX = 64;
static constexpr auto MS_RANG_FENSTER = 21;
static constexpr auto MS_RIDGE_ABS = 1e-10;
static constexpr auto MS_RIDGE_REL = 1e-6;
static constexpr auto MS_EM_MAXIT = 300;
static constexpr auto MS_EM_TOL = 1e-7;
static constexpr auto MS_VOL_FENSTER = 21;
static constexpr auto MS_TH_VERSATZ = 1e-10;
static constexpr auto MS_TRANS_GLAETT = 0.1;
static constexpr auto MS_S2_N_MIN = 30;
static constexpr auto MS_PERSISTENZ_MIN = 0.5;
static constexpr auto MS_O3_FAKTOR_2 = 0.7;
static constexpr auto MS_O3_FAKTOR_3 = 1.4;
static constexpr auto MS_ZWILLING_BLEIBEN = 0.9;
static constexpr auto MS_ZWILLING_WECHSEL = 0.1;
static constexpr auto MS_BESSER_REL = 1e-10;

#define TWO_PI (2.0 * SLC_PI)

static double var_c(int64_t n, const double *x);

/* ── Filter (überführt aus dem früheren ms_garch_impl.c) ──────────────── */

static void filter_run(const double *y, int64_t n, int K, const double *omega, const double *alpha,
                       const double *beta, const double *gamma, const double *P, const double *xi0,
                       double h1, double *h, double *pred, double *filt, double *lB, double *loglik)
{
    const double two_pi = TWO_PI;
    slc_sum ll = 0.0;
    int ok = 1, k, i, j;
    int64_t t;
    for (k = 0; k < K; k++) pred[(ptrdiff_t) n * k] = xi0[k];
    for (t = 0; t < n; t++) {
        if (t == 0) {
            for (k = 0; k < K; k++) h[(ptrdiff_t) n * k] = h1;
        } else {
            const double e = y[t - 1];
            const double e2 = e * e;
            const double ind = e < 0.0 ? 1.0 : 0.0;
            for (k = 0; k < K; k++) {
                const double a = alpha[k] + gamma[k] * ind;
                h[t + (ptrdiff_t) n * k] = omega[k] + a * e2 + beta[k] * h[t - 1 + (ptrdiff_t) n * k];
            }
        }
        {
            const double y2 = y[t] * y[t];
            slc_sum f = 0.0;
            for (k = 0; k < K; k++) {
                const double hk = h[t + (ptrdiff_t) n * k];
                const double q = (-0.5 * y2) / hk;
                const double phi = sl_exp(q) / sqrt(two_pi * hk);
                lB[t + (ptrdiff_t) n * k] = q - 0.5 * sl_log(two_pi * hk);
                filt[t + (ptrdiff_t) n * k] = pred[t + (ptrdiff_t) n * k] * phi;
                f += filt[t + (ptrdiff_t) n * k];
            }
            if (!isfinite(f) || f <= 0.0) ok = 0;
            else ll += sl_log(f);
            for (k = 0; k < K; k++) filt[t + (ptrdiff_t) n * k] = filt[t + (ptrdiff_t) n * k] / f;
        }
        if (t + 1 < n) {
            for (j = 0; j < K; j++) {
                slc_sum s = 0.0;
                for (i = 0; i < K; i++) s += P[i + (ptrdiff_t) K * j] * filt[t + (ptrdiff_t) n * i];
                pred[t + 1 + (ptrdiff_t) n * j] = s;
            }
        }
    }
    *loglik = ok ? (double) ll : -INFINITY;
}

/* dieselbe Log-Likelihood ohne die n x K-Felder (gleiche Rechenschritte); w: 4 K double */
static double ms_loglik(const double *y, int64_t n, int K, const double *omega, const double *alpha,
                        const double *beta, const double *gamma, const double *P, const double *xi0,
                        double h1, double *w)
{
    const double two_pi = TWO_PI;
    double *h = w, *pr = w + K, *fl = w + 2 * K, *pn = w + 3 * K;
    slc_sum ll = 0.0;
    int64_t t;
    int k, i, j;
    for (k = 0; k < K; k++) { pr[k] = xi0[k]; h[k] = h1; }
    for (t = 0; t < n; t++) {
        if (t > 0) {
            const double e = y[t - 1];
            const double e2 = e * e;
            const double ind = e < 0.0 ? 1.0 : 0.0;
            for (k = 0; k < K; k++) {
                const double a = alpha[k] + gamma[k] * ind;
                h[k] = omega[k] + a * e2 + beta[k] * h[k];
            }
        }
        {
            const double y2 = y[t] * y[t];
            slc_sum f = 0.0;
            for (k = 0; k < K; k++) {
                const double hk = h[k];
                const double q = (-0.5 * y2) / hk;
                const double phi = sl_exp(q) / sqrt(two_pi * hk);
                fl[k] = pr[k] * phi;
                f += fl[k];
            }
            if (!isfinite(f) || f <= 0.0) return -INFINITY;
            ll += sl_log(f);
            for (k = 0; k < K; k++) fl[k] = fl[k] / f;
        }
        if (t + 1 < n) {
            for (j = 0; j < K; j++) {
                slc_sum s = 0.0;
                for (i = 0; i < K; i++) s += P[i + (ptrdiff_t) K * j] * fl[i];
                pn[j] = s;
            }
            memcpy(pr, pn, (size_t) K * sizeof(double));
        }
    }
    return ll;
}

/* Längen der Regimeparameter alpha, beta, gamma (je K) und P (K x K) */
static int pruef_regime(sl_ctx *cx, const char *fn, int K, int64_t n_alpha, int64_t n_beta, int64_t n_gamma,
                        int64_t n_P)
{
    int64_t kk;
    if (slc_pruef_len(cx, fn, "alpha", n_alpha, K) != SL_OK || slc_pruef_len(cx, fn, "beta", n_beta, K) != SL_OK ||
        slc_pruef_len(cx, fn, "gamma", n_gamma, K) != SL_OK || slc_pruef_prod(cx, fn, "P", K, K, &kk) != SL_OK ||
        slc_pruef_len(cx, fn, "P", n_P, kk) != SL_OK)
        return cx->status;
    return SL_OK;
}

int sl_msgarch_filter(sl_ctx *cx, int64_t n, const double *y, int K, const double *omega, int64_t n_alpha,
                      const double *alpha, int64_t n_beta, const double *beta, int64_t n_gamma, const double *gamma,
                      int64_t n_P, const double *P, int64_t n_xi0, const double *xi0, double h1, int64_t cap_h,
                      double *h, int64_t cap_pred, double *pred, int64_t cap_filt, double *filt, int64_t cap_lB,
                      double *lB, double *loglik)
{
    static const char *fn = "sl_msgarch_filter";
    int64_t nk;
    if (n < 1) return sl_fail(cx, SL_ESMALL, "ms_garch_filter: 'y' darf nicht leer sein.");
    if (K < 1 || K > MS_K_MAX) return sl_fail(cx, SL_EARG, "ms_garch_filter: 'omega' muss 1 bis 1000 Werte haben (einen je Regime).");
    if (pruef_regime(cx, fn, K, n_alpha, n_beta, n_gamma, n_P) != SL_OK ||
        slc_pruef_len(cx, fn, "xi0", n_xi0, K) != SL_OK || slc_pruef_prod(cx, fn, "h", n, K, &nk) != SL_OK ||
        slc_pruef_cap(cx, fn, "h", cap_h, nk) != SL_OK || slc_pruef_cap(cx, fn, "pred", cap_pred, nk) != SL_OK ||
        slc_pruef_cap(cx, fn, "filt", cap_filt, nk) != SL_OK || slc_pruef_cap(cx, fn, "lB", cap_lB, nk) != SL_OK)
        return cx->status;
    filter_run(y, n, K, omega, alpha, beta, gamma, P, xi0, h1, h, pred, filt, lB, loglik);
    return SL_OK;
}

/* Geglättete Regimewahrscheinlichkeiten P(s_t = k | y_1 ... y_n) zur Schätzung (seit 1.7.1). Die Varianzpfade hängen
 * nur von den vergangenen Renditen ab, nicht vom Regimepfad (Haas, Mittnik, Paolella 2004); gegeben y ist das Modell
 * daher eine Markov-Kette mit bekannten Dichten, und der Rückwärtsschritt von Kim (1994) ist exakt:
 * xs[n] = filt[n], xs[t, i] = filt[t, i] sum_j P[i, j] xs[t + 1, j] / pred[t + 1, j]. Filter wie in der Schätzung:
 * h1 = Stichprobenvarianz von y, Start in der stationären Verteilung von P. Ausgaben xs und h je n x K (spaltenweise). */
int sl_msgarch_smooth(sl_ctx *cx, int64_t n, const double *y, int K, const double *omega, int64_t n_alpha,
                      const double *alpha, int64_t n_beta, const double *beta, int64_t n_gamma, const double *gamma,
                      int64_t n_P, const double *P, int64_t cap_xs, double *xs, int64_t cap_h, double *h)
{
    static const char *fn = "sl_msgarch_smooth";
    double ll = 0.0, *buf, *pred, *filt, *lB, *xi0;
    int64_t nk;
    int64_t t;
    int i, j;
    if (n < 2) return sl_fail(cx, SL_ESMALL, "MS-GARCH: mindestens zwei Renditen");
    if (K < 1 || K > MS_K_MAX) return sl_fail(cx, SL_EARG, "interner Fehler: MS-GARCH: K");
    if (pruef_regime(cx, fn, K, n_alpha, n_beta, n_gamma, n_P) != SL_OK ||
        slc_pruef_prod(cx, fn, "xs", n, K, &nk) != SL_OK || slc_pruef_cap(cx, fn, "xs", cap_xs, nk) != SL_OK ||
        slc_pruef_cap(cx, fn, "h", cap_h, nk) != SL_OK)
        return cx->status;
    buf = (double *) malloc(((size_t) 3 * n * K + K) * sizeof(double));
    if (buf == NULL) return sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher");
    pred = buf; filt = pred + (size_t) n * K; lB = filt + (size_t) n * K; xi0 = lB + (size_t) n * K;
    slc_msgarch_stat(K, P, xi0);
    filter_run(y, n, K, omega, alpha, beta, gamma, P, xi0, var_c(n, y), h, pred, filt, lB, &ll);
    if (!isfinite(ll)) {
        free(buf);
        return sl_fail(cx, SL_ECONV, "Log-Likelihood nicht endlich (Glättung).");
    }
    for (i = 0; i < K; i++) xs[n - 1 + (size_t) n * i] = filt[n - 1 + (size_t) n * i];
    for (t = n - 2; t >= 0; t--)
        for (i = 0; i < K; i++) {
            slc_sum s = 0.0;
            for (j = 0; j < K; j++) {
                const double pj = pred[t + 1 + (size_t) n * j];
                if (pj > 0.0) s += P[i + (size_t) K * j] * (xs[t + 1 + (size_t) n * j] / pj);
            }
            xs[t + (size_t) n * i] = filt[t + (size_t) n * i] * (double) s;
        }
    free(buf);
    return SL_OK;
}

/* ── Umparametrisierung, stationäre Verteilung (wie r/R/boo_ms_garch.R) ─────── */

int sl_msgarch_npar(int K, int gjr) { return K * (gjr ? 4 : 3) + K * (K - 1); }

void slc_msgarch_unpack(int K, int gjr, const double *th, double *om, double *al, double *be,
                        double *ga, double *P)
{
    const int np = gjr ? 4 : 3;
    int k, i, j, pos;
    for (k = 0; k < K; k++) {
        const int b = k * np;
        om[k] = sl_exp(th[b]);
        if (gjr) {
            /* (alpha/2, (alpha + gamma)/2, beta) = exp(.) / (1 + Summe); gamma < 0 zulässig, solange
             * alpha + gamma > 0 (bis 1.0.0: (alpha, gamma/2, beta), also gamma >= 0) */
            const double e1 = sl_exp(th[b + 1]), e2 = sl_exp(th[b + 2]), e3 = sl_exp(th[b + 3]);
            const double d = 1.0 + ((e1 + e2) + e3);
            al[k] = 2.0 * e1 / d; ga[k] = 2.0 * (e2 - e1) / d; be[k] = e3 / d;
        } else {
            const double e1 = sl_exp(th[b + 1]), e2 = sl_exp(th[b + 2]);
            const double d = 1.0 + (e1 + e2);
            al[k] = e1 / d; be[k] = e2 / d; ga[k] = 0.0;
        }
    }
    pos = K * np;
    for (i = 0; i < K; i++) {
        slc_sum s = 0.0;
        for (j = 0; j < K; j++) P[i + K * j] = (j == i) ? 1.0 : sl_exp(th[pos++]);
        for (j = 0; j < K; j++) s += P[i + K * j];
        for (j = 0; j < K; j++) P[i + K * j] = P[i + K * j] / s;
    }
}

void slc_msgarch_pack(int K, int gjr, const double *om, const double *al, const double *be,
                      const double *ga, const double *P, double *th)
{
    int k, i, j, p = 0;
    for (k = 0; k < K; k++) {
        const double g = gjr ? ga[k] : 0.0;
        const double r = 1.0 - al[k] - g / 2.0 - be[k];
        th[p++] = sl_log(om[k]);
        if (gjr) { th[p++] = sl_log((al[k] / 2.0) / r); th[p++] = sl_log(((al[k] + g) / 2.0) / r); }
        else th[p++] = sl_log(al[k] / r);
        th[p++] = sl_log(be[k] / r);
    }
    for (i = 0; i < K; i++) for (j = 0; j < K; j++) if (j != i) th[p++] = sl_log(P[i + K * j] / P[i + K * i]);
}

/* K in [1, 1000] (damit ist sl_msgarch_npar darstellbar) */
static int pruef_k(sl_ctx *cx, const char *fn, int K)
{
    return slc_pruef_bereich(cx, fn, "K", (double) K, K >= 1 && K <= MS_K_MAX, "[1, 1000]");
}

int sl_msgarch_unpack(sl_ctx *cx, int K, int gjr, int64_t n_theta, const double *theta, double *omega,
                      double *alpha, double *beta, double *gamma, int64_t cap_P, double *P)
{
    static const char *fn = "sl_msgarch_unpack";
    int64_t kk;
    if (pruef_k(cx, fn, K) != SL_OK || slc_pruef_len(cx, fn, "theta", n_theta, sl_msgarch_npar(K, gjr)) != SL_OK ||
        slc_pruef_prod(cx, fn, "P", K, K, &kk) != SL_OK || slc_pruef_cap(cx, fn, "P", cap_P, kk) != SL_OK)
        return cx->status;
    slc_msgarch_unpack(K, gjr, theta, omega, alpha, beta, gamma, P);
    return SL_OK;
}

int sl_msgarch_pack(sl_ctx *cx, int K, int gjr, const double *omega, int64_t n_alpha, const double *alpha,
                    int64_t n_beta, const double *beta, int64_t n_gamma, const double *gamma, int64_t n_P,
                    const double *P, int64_t cap_theta, double *theta)
{
    static const char *fn = "sl_msgarch_pack";
    if (pruef_k(cx, fn, K) != SL_OK || pruef_regime(cx, fn, K, n_alpha, n_beta, n_gamma, n_P) != SL_OK ||
        slc_pruef_cap(cx, fn, "theta", cap_theta, sl_msgarch_npar(K, gjr)) != SL_OK)
        return cx->status;
    slc_msgarch_pack(K, gjr, omega, alpha, beta, gamma, P, theta);
    return SL_OK;
}

/* seit 1.6.5: stationäre Verteilung einer Markov-Kette direkt aus
 * (I - P)' pi = 0 mit sum pi = 1 (letzte Gleichung durch Einsen ersetzt; LU mit Spaltenpivotsuche,
 * Golub, Van Loan 2013, Alg. 3.4.1; dieselbe Matrix wie für die Ableitung in ms_grad_core).
 * Rückgabe 1 bei Erfolg. 0 (pi unverändert), wenn das System singulär ist (Pivot <= 1e-13, z. B.
 * zerfallende Kette wie P = I), ohne Speicher oder wenn das Ergebnis keine Verteilung ist
 * (nicht endlich, Wert < -1e-12); die Aufrufer behalten dann die Potenziteration bis 1.6.4.
 * Werte in [-1e-12, 0) werden 0 (danach neu normiert). Bis 1.6.4 nur die Potenziteration ab der
 * Gleichverteilung mit höchstens 1000 (Bootstrap "regime": 2000) Schritten: bei trägen Regimen
 * deutlich daneben (P(stay) 0.9999/0.999: 0.773 statt 0.909). */
int slc_markov_stat_exact(int K, const double *P, double *pi)
{
    double buf[16 * 16 + 16], *A, *x;
    int piv[64], *pv, i, j, k, neg = 0, ok = 1;
    if (K < 1) return 0;
    if (K == 1) { pi[0] = 1.0; return 1; }
    A = K <= 16 ? buf : (double *) malloc(((size_t) K * K + K) * sizeof(double));
    pv = K <= 64 ? piv : (int *) malloc((size_t) K * sizeof(int));
    if (A == NULL || pv == NULL) { if (A != buf) free(A); if (pv != piv) free(pv); return 0; }
    x = A + (size_t) K * K;
    for (j = 0; j < K; j++) for (i = 0; i < K; i++)          /* A = (I - P)' mit letzter Zeile 1 */
        A[j + (size_t) K * i] = (j == K - 1) ? 1.0 : ((i == j ? 1.0 : 0.0) - P[i + (size_t) K * j]);
    for (k = 0; k < K && ok; k++) {
        int ip = k;
        double mx = fabs(A[k + (size_t) K * k]);
        for (i = k + 1; i < K; i++) if (fabs(A[i + (size_t) K * k]) > mx) { mx = fabs(A[i + (size_t) K * k]); ip = i; }
        pv[k] = ip;
        if (ip != k) for (j = 0; j < K; j++) { double tt = A[k + (size_t) K * j]; A[k + (size_t) K * j] = A[ip + (size_t) K * j]; A[ip + (size_t) K * j] = tt; }
        if (!(mx > MARKOV_PIVOT_MIN)) { ok = 0; break; }
        for (i = k + 1; i < K; i++) {
            const double l = A[i + (size_t) K * k] / A[k + (size_t) K * k];
            A[i + (size_t) K * k] = l;
            for (j = k + 1; j < K; j++) A[i + (size_t) K * j] -= l * A[k + (size_t) K * j];
        }
    }
    if (ok) {
        for (j = 0; j < K; j++) x[j] = (j == K - 1) ? 1.0 : 0.0;
        for (k = 0; k < K; k++) if (pv[k] != k) { double tt = x[k]; x[k] = x[pv[k]]; x[pv[k]] = tt; }
        for (i = 1; i < K; i++) { slc_sum s = x[i]; for (j = 0; j < i; j++) s -= A[i + (size_t) K * j] * x[j]; x[i] = s; }
        for (i = K - 1; i >= 0; i--) {
            slc_sum s = x[i];
            for (j = i + 1; j < K; j++) s -= A[i + (size_t) K * j] * x[j];
            x[i] = s / A[i + (size_t) K * i];
        }
        for (k = 0; k < K; k++) {
            if (!isfinite(x[k]) || x[k] < -MARKOV_NEG_TOL) { ok = 0; break; }
            if (x[k] < 0.0) { x[k] = 0.0; neg = 1; }
        }
    }
    if (ok) {
        slc_sum s = 0.0;
        if (neg) { for (k = 0; k < K; k++) s += x[k]; ok = s > 0.0; }
        if (ok) for (k = 0; k < K; k++) pi[k] = neg ? x[k] / s : x[k];
    }
    if (A != buf) free(A);
    if (pv != piv) free(pv);
    return ok;
}

/* Länge der Übergangsmatrix P (K x K) */
static int pruef_p(sl_ctx *cx, const char *fn, int K, int64_t n_P)
{
    int64_t kk;
    if (slc_pruef_prod(cx, fn, "P", K, K, &kk) != SL_OK || slc_pruef_len(cx, fn, "P", n_P, kk) != SL_OK)
        return cx->status;
    return SL_OK;
}

int sl_markov_stat_exact(sl_ctx *cx, int K, int64_t n_P, const double *P, double *pi, int *geloest)
{
    if (pruef_p(cx, "sl_markov_stat_exact", K, n_P) != SL_OK) return cx->status;
    *geloest = slc_markov_stat_exact(K, P, pi);
    return SL_OK;
}

void slc_msgarch_stat(int K, const double *P, double *pi)
{
    double p2[64], *q;
    int it, i, j, k;
    if (slc_markov_stat_exact(K, P, pi)) return;   /* seit 1.6.5 direkt */
    q = K <= 64 ? p2 : (double *) malloc((size_t) K * sizeof(double));
    /* seit 1.6.4: ohne Speicher NaN statt still der Gleichverteilung (nur K > 64) */
    if (q == NULL) { for (k = 0; k < K; k++) pi[k] = NAN; return; }
    for (k = 0; k < K; k++) pi[k] = 1.0 / K;
    for (it = 0; it < MS_STAT_IT_MAX; it++) {
        double mx = 0.0;
        for (j = 0; j < K; j++) {
            slc_sum s = 0.0;
            for (i = 0; i < K; i++) s += pi[i] * P[i + K * j];
            q[j] = s;
        }
        for (j = 0; j < K; j++) { double d = fabs(q[j] - pi[j]); if (!(d <= mx)) mx = d; }
        if (mx < MS_STAT_TOL) break;
        memcpy(pi, q, (size_t) K * sizeof(double));
    }
    if (q != p2) free(q);
}

int sl_msgarch_stat(sl_ctx *cx, int K, int64_t n_P, const double *P, double *pi)
{
    if (pruef_p(cx, "sl_msgarch_stat", K, n_P) != SL_OK) return cx->status;
    slc_msgarch_stat(K, P, pi);
    return SL_OK;
}

/* Lösung von A x = b (K x K spaltenweise, LU mit Spaltenpivot; A und b werden überschrieben, x in b);
 * 1 = gelöst, 0 = Pivot <= MARKOV_PIVOT_MIN (singulär) */
static int lu_solve_k(int K, double *A, double *b, int *pv)
{
    int i, j, k;
    for (k = 0; k < K; k++) {
        int ip = k;
        double mx = fabs(A[k + (size_t) K * k]);
        for (i = k + 1; i < K; i++) if (fabs(A[i + (size_t) K * k]) > mx) { mx = fabs(A[i + (size_t) K * k]); ip = i; }
        if (!(mx > MARKOV_PIVOT_MIN)) return 0;
        pv[k] = ip;
        if (ip != k) {
            for (j = 0; j < K; j++) { const double t = A[k + (size_t) K * j]; A[k + (size_t) K * j] = A[ip + (size_t) K * j]; A[ip + (size_t) K * j] = t; }
            { const double t = b[k]; b[k] = b[ip]; b[ip] = t; }
        }
        for (i = k + 1; i < K; i++) {
            const double l = A[i + (size_t) K * k] / A[k + (size_t) K * k];
            A[i + (size_t) K * k] = l;
            for (j = k + 1; j < K; j++) A[i + (size_t) K * j] -= l * A[k + (size_t) K * j];
            b[i] -= l * b[k];
        }
    }
    for (i = K - 1; i >= 0; i--) {
        slc_sum t = b[i];
        for (j = i + 1; j < K; j++) t -= A[i + (size_t) K * j] * b[j];
        b[i] = t / A[i + (size_t) K * i];
    }
    return 1;
}

/* seit 1.7.0: Erwartungen der parallelen Varianzpfade im stationären Zustand (Haas, Mittnik, Paolella 2004; z
 * symmetrisch mit E z^2 = 1, Regimekette unabhängig von z). Mit q[j, k] = E[h_k,t 1{s_t = j}], a_k = alpha_k +
 * gamma_k / 2 und d_i = q[i, i] gilt im stationären Zustand q[., k] = (I - beta_k P')^-1 (omega_k pi + a_k P' d);
 * mit r_k = (I - beta_k P)^-1 e_k folgt d = c + A d mit c_k = omega_k r_k' pi und A[k, i] = a_k (P r_k)_i.
 * Ausgabe H0[j + K k] = E[h_k,t | s_t = j] (pi_j = 0: unbedingtes Mittel von h_k), V = E[eps_t^2] = sum d.
 * Rückgabe 1, wenn alle d_k > 0 und alle H0 endlich und > 0 sind (dann ist der Spektralradius von A < 1 und das
 * Modell im zweiten Moment stationär), sonst 0 (Ausgaben unbestimmt). */
int slc_msgarch_uncvar(int K, const double *P, const double *pi, const double *om, const double *al, const double *be,
                       const double *ga, double *H0, double *V)
{
    double *M, *r, *A, *d, *y;
    int *pv, i, j, k, ok = 1;
    if (K < 1) return 0;
    M = (double *) malloc(((size_t) 2 * K * K + 3 * (size_t) K) * sizeof(double));
    pv = (int *) malloc((size_t) K * sizeof(int));
    if (M == NULL || pv == NULL) { free(M); free(pv); return 0; }
    A = M + (size_t) K * K; r = A + (size_t) K * K; d = r + K; y = d + K;
    for (k = 0; k < K && ok; k++) {
        const double a = al[k] + ga[k] / 2.0;
        slc_sum c = 0.0;
        for (j = 0; j < K; j++) for (i = 0; i < K; i++)                  /* (I - beta_k P) */
            M[i + (size_t) K * j] = (i == j ? 1.0 : 0.0) - be[k] * P[i + (size_t) K * j];
        for (i = 0; i < K; i++) r[i] = i == k ? 1.0 : 0.0;
        if (!lu_solve_k(K, M, r, pv)) { ok = 0; break; }
        for (i = 0; i < K; i++) c += r[i] * pi[i];
        d[k] = om[k] * c;
        for (i = 0; i < K; i++) {
            slc_sum s = 0.0;
            for (j = 0; j < K; j++) s += P[i + (size_t) K * j] * r[j];
            A[k + (size_t) K * i] = (k == i ? 1.0 : 0.0) - a * s;           /* I - A */
        }
    }
    if (ok) ok = lu_solve_k(K, A, d, pv);
    if (ok) for (k = 0; k < K; k++) if (!(d[k] > 0.0) || !isfinite(d[k])) ok = 0;
    for (k = 0; k < K && ok; k++) {
        const double a = al[k] + ga[k] / 2.0;
        slc_sum m = 0.0;
        for (j = 0; j < K; j++) {
            slc_sum s = 0.0;
            for (i = 0; i < K; i++) s += P[i + (size_t) K * j] * d[i];      /* (P' d)_j */
            y[j] = om[k] * pi[j] + a * s;
        }
        for (j = 0; j < K; j++) for (i = 0; i < K; i++)                  /* (I - beta_k P') */
            M[i + (size_t) K * j] = (i == j ? 1.0 : 0.0) - be[k] * P[j + (size_t) K * i];
        if (!lu_solve_k(K, M, y, pv)) { ok = 0; break; }
        for (j = 0; j < K; j++) m += y[j];
        for (j = 0; j < K; j++) {
            const double h = pi[j] > 0.0 ? y[j] / pi[j] : (double) m;
            if (!(h > 0.0) || !isfinite(h)) ok = 0;
            H0[j + (size_t) K * k] = h;
        }
    }
    if (ok) {
        slc_sum v = 0.0;
        for (k = 0; k < K; k++) v += d[k];
        *V = v;
    }
    free(M); free(pv);
    return ok;
}

int sl_msgarch_uncvar(sl_ctx *cx, int K, int64_t n_P, const double *P, int64_t n_pi, const double *pi, int64_t n_om,
                      const double *om, int64_t n_al, const double *al, int64_t n_be, const double *be, int64_t n_ga,
                      const double *ga, int64_t cap_H0, double *H0, double *V, int *ok)
{
    static const char *fn = "sl_msgarch_uncvar";
    if (pruef_p(cx, fn, K, n_P) != SL_OK || slc_pruef_len(cx, fn, "pi", n_pi, K) != SL_OK ||
        slc_pruef_len(cx, fn, "om", n_om, K) != SL_OK || slc_pruef_len(cx, fn, "al", n_al, K) != SL_OK ||
        slc_pruef_len(cx, fn, "be", n_be, K) != SL_OK || slc_pruef_len(cx, fn, "ga", n_ga, K) != SL_OK ||
        slc_pruef_cap(cx, fn, "H0", cap_H0, n_P) != SL_OK)
        return cx->status;
    *ok = slc_msgarch_uncvar(K, P, pi, om, al, be, ga, H0, V);
    return SL_OK;
}

/* Arbeitsfeld der Zielfunktion: om, al, be, ga, xi0 (je K), P (K^2), Filter (4 K) */
typedef struct {
    int64_t n;
    int K, gjr;
    const double *y;
    double h1;
    double *w;
    double *gw;   /* Arbeitsfeld des Gradienten */
} ms_data;

static double ms_nll_w(const ms_data *d, const double *th)
{
    const int K = d->K;
    double *om = d->w, *al = om + K, *be = al + K, *ga = be + K, *xi0 = ga + K, *P = xi0 + K, *fw = P + K * K;
    double ll;
    int k;
    slc_msgarch_unpack(K, d->gjr, th, om, al, be, ga, P);
    for (k = 0; k < K; k++)
        if (!isfinite(om[k]) || !isfinite(al[k]) || !isfinite(be[k]) || !isfinite(ga[k])) return INFINITY;
    for (k = 0; k < K * K; k++) if (!isfinite(P[k])) return INFINITY;
    slc_msgarch_stat(K, P, xi0);
    ll = ms_loglik(d->y, d->n, K, om, al, be, ga, P, xi0, d->h1, fw);
    return isfinite(ll) ? -ll : INFINITY;
}

/* Länge des Arbeitsfelds des analytischen Gradienten (ms_grad_w) */
static size_t ms_gw_len(int K, int gjr)
{
    const size_t G = (size_t) sl_msgarch_npar(K, gjr), nP = (size_t) K * (K - 1), Kz = (size_t) K;
    return 3 * Kz + Kz * 4 + 4 * Kz * G + 2 * G + 2 * Kz * nP + 4 * Kz + 5 * Kz + Kz * Kz;
}
#if defined(__GNUC__)

/* analytischer Gradient der negativen Log-Likelihood (dieselbe Funktion wie ms_nll_w), vorwärts
 * mitdifferenziert (Vorwärtsmodus der Kettenregel):
 *   Parameter je Regime k: omega = exp(t0); sGARCH (alpha, beta) = s(t1, t2), GJR (alpha/2,
 *   (alpha + gamma)/2, beta) = s(t1, t2, t3) mit s = Softmax mit 1 im Nenner, ds_i/dt_j = s_i (d_ij - s_j);
 *   Übergangsmatrix je Zeile i: P_ij = exp(t_ij) / (1 + sum_m exp(t_im)) (P_ii mit 1 im Zähler),
 *   dP_ij/dt_im = P_ij (d_jm - P_im).
 *   Stationäre Verteilung pi (seit 1.6.5 direkt wie sl_msgarch_stat, sonst Potenziteration): exakte Ableitung
 *   aus dpi (I - P) = pi dP, sum dpi = 0; an der Grenze von 1000 Schritten die mitgeführte Ableitung der
 *   Iteration (Einzelheiten unten).
 *   Varianz: dh_t = d omega + d a_t y_{t-1}^2 + d beta h_{t-1} + beta dh_{t-1}, a_t = alpha + gamma 1{y_{t-1} < 0}
 *   (alpha bzw. alpha + gamma), dh_1 = 0 (h1 fest).
 *   Filter: phi_k = N(y_t; 0, h_k), d log phi_k = c_k dh_k mit c_k = (y_t^2 / h_k - 1) / (2 h_k);
 *   f = sum_k pr_k phi_k, d log f = sum_k [(phi_k / f) dpr_k + post_k c_k dh_k] mit post_k = pr_k phi_k / f;
 *   dpost_k = (phi_k / f) dpr_k + post_k c_k dh_k - post_k d log f;
 *   pr_{t+1,j} = sum_i P_ij post_i, dpr_{t+1,j} = sum_i (P_ij dpost_i + dP_ij post_i).
 * Rückgabe 0; bei nicht endlicher Likelihood -1 (g = NaN). gw: ms_gw_len(K, gjr) double.
 * nll (darf NULL sein) erhält dieselbe negative Log-Likelihood wie ms_nll_w (dieselben Rechenschritte in
 * derselben Reihenfolge, die Summe der log f_t läuft mit; bitgleich geprüft); NaN, wenn der
 * Gradient nicht berechnet wurde (dann gilt ms_nll_w). */
#define MS_INLINE inline __attribute__((always_inline))
#else
#define MS_INLINE inline
#endif
static MS_INLINE int ms_grad_core(const ms_data *d, const double *th, double *g, double *gw, double *nll, const int K,
                                  const int gjr)
{
    const int np = gjr ? 4 : 3, G = K * np + K * (K - 1), nP = K * (K - 1), off = K * np;
    const int64_t n = d->n;
    const double *y = d->y;
    const double two_pi = TWO_PI;
    double *om = d->w, *al = om + K, *be = al + K, *ga = be + K, *xi0 = ga + K, *P = xi0 + K;
    double *S = gw, *dh = S + 3 * K, *dpr = dh + 4 * K, *dps = dpr + (size_t) K * G, *dpn = dps + (size_t) K * G,
           *dfl = dpn + (size_t) K * G, *dll = dfl + (size_t) K * G, *dlf = dll + G, *dpi = dlf + G,
           *dq = dpi + (size_t) K * nP, *h = dq + (size_t) K * nP, *pr = h + K, *post = pr + K, *wk = post + K,
           *pi = wk + K, *q = pi + K, *ck = q + K, *pn = ck + K, *phi = pn + K, *Pm = phi + K;
    slc_sum ll = 0.0;
    double dsa[64][2][3], dsb[64][3];   /* Ableitungen der Anteile, je Regime fest */
    int64_t t;
    int k, i, j, m, a, it, conv;
    slc_msgarch_unpack(K, gjr, th, om, al, be, ga, P);
    for (k = 0; k < K; k++)
        if (!isfinite(om[k]) || !isfinite(al[k]) || !isfinite(be[k]) || !isfinite(ga[k])) goto bad;
    for (k = 0; k < K * K; k++) if (!isfinite(P[k])) goto bad;
    /* Anteile s je Regime (aus theta wie in sl_msgarch_unpack) */
    for (k = 0; k < K; k++) {
        const int b = k * np;
        if (gjr) {
            const double e1 = sl_exp(th[b + 1]), e2 = sl_exp(th[b + 2]), e3 = sl_exp(th[b + 3]);
            const double dd = 1.0 + ((e1 + e2) + e3);
            S[3 * k] = e1 / dd; S[3 * k + 1] = e2 / dd; S[3 * k + 2] = e3 / dd;
        } else {
            const double e1 = sl_exp(th[b + 1]), e2 = sl_exp(th[b + 2]);
            const double dd = 1.0 + (e1 + e2);
            S[3 * k] = e1 / dd; S[3 * k + 1] = e2 / dd; S[3 * k + 2] = 0.0;
        }
    }
    /* d a_t / d theta und d beta / d theta je Regime vor der Zeitschleife (dieselben Ausdrücke wie bisher in
     * der Schleife, also dieselben Werte): GJR a = 2 s1 (y >= 0) bzw. 2 s2 (y < 0), beta = s3; sGARCH a = s1,
     * beta = s2 */
    for (k = 0; k < K; k++) {
        const double *sk = S + 3 * k;
        int ia;
        if (gjr) {
            for (ia = 0; ia < 2; ia++) for (j = 0; j < 3; j++) dsa[k][ia][j] = 2.0 * sk[ia] * ((ia == j ? 1.0 : 0.0) - sk[j]);
            for (j = 0; j < 3; j++) dsb[k][j] = sk[2] * ((j == 2 ? 1.0 : 0.0) - sk[j]);
        } else {
            for (j = 0; j < 2; j++) {
                dsa[k][0][j] = sk[0] * ((j == 0 ? 1.0 : 0.0) - sk[j]);
                dsb[k][j] = sk[1] * ((j == 1 ? 1.0 : 0.0) - sk[j]);
            }
        }
    }
    /* stationäre Verteilung wie sl_msgarch_stat (dieselben Schritte, also derselbe Wert wie in ms_nll_w),
     * mit Ableitung nach den P-Parametern. Erreicht die Potenziteration die Grenze von 1000 Schritten
     * (fast zerlegbares P, Eigenwert nahe 1), ist die gerechnete Näherung noch merklich von der exakten
     * Verteilung entfernt; dann gilt die mitgeführte Ableitung der Iteration, d(pi P) = dpi P + pi dP.
     * Bricht sie vorher ab (konvergiert), gilt die exakte Ableitung aus dpi (I - P) = pi dP mit
     * sum dpi = 0 (letzte Spalte von I - P durch Einsen ersetzt, LU mit Spaltenpivotsuche; Golub, Van
     * Loan 2013, Alg. 3.4.1): Die mitgeführte Ableitung ist dort unbrauchbar, weil die Iteration je nach
     * Startpunkt schon nach 0 Schritten endet (z. B. symmetrisches P).
     * zuerst nur pi (wie sl_msgarch_stat); die mitgeführte Ableitung läuft nur, wenn die Grenze erreicht
     * wird, dann mit derselben Iteration von vorn (gleiche pi, gleiche Ableitung wie bisher). */
    /* seit 1.6.5: pi direkt wie sl_msgarch_stat; nur ohne direkte Lösung die Iteration wie bis 1.6.4 */
    conv = slc_markov_stat_exact(K, P, pi);
    if (!conv) {
        for (k = 0; k < K; k++) pi[k] = 1.0 / K;
        for (it = 0; it < MS_GRAD_IT_MAX; it++) {
            double mx = 0.0;
            for (j = 0; j < K; j++) {
                slc_sum s2 = 0.0;
                for (i = 0; i < K; i++) s2 += pi[i] * P[i + K * j];
                q[j] = s2;
            }
            for (j = 0; j < K; j++) { double dd = fabs(q[j] - pi[j]); if (!(dd <= mx)) mx = dd; }
            if (mx < MS_GRAD_TOL) break;
            memcpy(pi, q, (size_t) K * sizeof(double));
        }
        conv = it < 1000;
    }
    for (k = 0; k < K * nP; k++) dpi[k] = 0.0;
    if (!conv) for (k = 0; k < K; k++) pi[k] = 1.0 / K;
    for (it = conv ? MS_GRAD_IT_MAX : 0; it < MS_GRAD_IT_MAX; it++) {
        double mx = 0.0;
        for (j = 0; j < K; j++) {
            slc_sum s2 = 0.0;
            for (i = 0; i < K; i++) s2 += pi[i] * P[i + K * j];
            q[j] = s2;
        }
        for (j = 0; j < K; j++) { double dd = fabs(q[j] - pi[j]); if (!(dd <= mx)) mx = dd; }
        if (mx < MS_GRAD_TOL) break;
        for (j = 0; j < K; j++) {
            for (a = 0; a < nP; a++) {
                const int r = a / (K - 1), c0 = a % (K - 1), mm = c0 < r ? c0 : c0 + 1;
                double s2 = 0.0;
                for (i = 0; i < K; i++) s2 += dpi[i * nP + a] * P[i + K * j];
                s2 += pi[r] * P[r + K * j] * ((j == mm ? 1.0 : 0.0) - P[r + K * mm]);
                dq[j * nP + a] = s2;
            }
        }
        memcpy(pi, q, (size_t) K * sizeof(double));
        memcpy(dpi, dq, (size_t) K * nP * sizeof(double));
    }
    if (nP > 0 && conv) {
        double *A = Pm;
        int *piv = (int *) (void *) q;   /* K int passen in K double */
        for (j = 0; j < K; j++) for (i = 0; i < K; i++)      /* A = (I - P)' mit letzter Zeile 1 */
            A[j + K * i] = (j == K - 1) ? 1.0 : ((i == j ? 1.0 : 0.0) - P[i + K * j]);
        for (k = 0; k < K; k++) {                           /* LU mit Zeilentausch, A = L U */
            int ip = k;
            double mx = fabs(A[k + K * k]);
            for (i = k + 1; i < K; i++) if (fabs(A[i + K * k]) > mx) { mx = fabs(A[i + K * k]); ip = i; }
            piv[k] = ip;
            if (ip != k) for (j = 0; j < K; j++) { double tt = A[k + K * j]; A[k + K * j] = A[ip + K * j]; A[ip + K * j] = tt; }
            if (A[k + K * k] == 0.0) goto bad;
            for (i = k + 1; i < K; i++) {
                const double l = A[i + K * k] / A[k + K * k];
                A[i + K * k] = l;
                for (j = k + 1; j < K; j++) A[i + K * j] -= l * A[k + K * j];
            }
        }
        for (a = 0; a < nP; a++) {
            const int r = a / (K - 1), c0 = a % (K - 1), mm = c0 < r ? c0 : c0 + 1;
            double *x = dq + (size_t) a * K;
            for (j = 0; j < K; j++) x[j] = (j == K - 1) ? 0.0 : pi[r] * P[r + K * j] * ((j == mm ? 1.0 : 0.0) - P[r + K * mm]);
            for (k = 0; k < K; k++) if (piv[k] != k) { double tt = x[k]; x[k] = x[piv[k]]; x[piv[k]] = tt; }
            for (i = 1; i < K; i++) { slc_sum s = x[i]; for (j = 0; j < i; j++) s -= A[i + K * j] * x[j]; x[i] = s; }
            for (i = K - 1; i >= 0; i--) {
                slc_sum s = x[i];
                for (j = i + 1; j < K; j++) s -= A[i + K * j] * x[j];
                x[i] = s / A[i + K * i];
            }
            for (k = 0; k < K; k++) dpi[k * nP + a] = x[k];
        }
    }
    /* Filter mit Ableitungen */
    for (k = 0; k < K; k++) {
        pr[k] = pi[k]; h[k] = d->h1;
        for (a = 0; a < 4; a++) dh[4 * k + a] = 0.0;
        for (a = 0; a < G; a++) dpr[(size_t) k * G + a] = 0.0;
        for (a = 0; a < nP; a++) dpr[(size_t) k * G + off + a] = dpi[k * nP + a];
    }
    for (a = 0; a < G; a++) dll[a] = 0.0;
    for (t = 0; t < n; t++) {
        if (t > 0) {
            const double e = y[t - 1];
            const double e2 = e * e;
            const double ind = e < 0.0 ? 1.0 : 0.0;
            for (k = 0; k < K; k++) {
                const double ak = al[k] + ga[k] * ind, hp = h[k], bk = be[k];
                double *D = dh + 4 * k;
                D[0] = om[k] + bk * D[0];
                if (gjr) {
                    /* a = 2 s1 (y >= 0) bzw. 2 s2 (y < 0), beta = s3 */
                    const int ia = ind > 0.0 ? 1 : 0;
                    for (j = 0; j < 3; j++) D[1 + j] = dsa[k][ia][j] * e2 + dsb[k][j] * hp + bk * D[1 + j];
                } else {
                    for (j = 0; j < 2; j++) D[1 + j] = dsa[k][0][j] * e2 + dsb[k][j] * hp + bk * D[1 + j];
                }
                h[k] = om[k] + ak * e2 + bk * hp;
            }
        }
        {
            const double y2 = y[t] * y[t];
            slc_sum f = 0.0;
            for (k = 0; k < K; k++) {
                const double hk = h[k];
                const double qq = (-0.5 * y2) / hk;
                phi[k] = sl_exp(qq) / sqrt(two_pi * hk);
                post[k] = pr[k] * phi[k];
                f += post[k];
                ck[k] = (y2 / hk - 1.0) / (2.0 * hk);
            }
            if (!isfinite(f) || f <= 0.0) goto bad;
            ll += sl_log(f);   /* wie ms_loglik */
            for (k = 0; k < K; k++) { wk[k] = phi[k] / f; post[k] = post[k] / f; }
            for (a = 0; a < G; a++) dlf[a] = 0.0;
            for (k = 0; k < K; k++) {
                double *F = dfl + (size_t) k * G;
                const double *R = dpr + (size_t) k * G;
                const double pc = post[k] * ck[k];
                for (a = 0; a < G; a++) F[a] = wk[k] * R[a];
                for (j = 0; j < np; j++) F[k * np + j] += pc * dh[4 * k + j];
                for (a = 0; a < G; a++) dlf[a] += F[a];
            }
            for (a = 0; a < G; a++) dll[a] += dlf[a];
            for (k = 0; k < K; k++) {
                double *F = dfl + (size_t) k * G, *Q = dps + (size_t) k * G;
                for (a = 0; a < G; a++) Q[a] = F[a] - post[k] * dlf[a];
            }
        }
        if (t + 1 < n) {
            for (j = 0; j < K; j++) {
                double *Q = dpn + (size_t) j * G;
                slc_sum s2 = 0.0;
                for (a = 0; a < G; a++) Q[a] = 0.0;
                for (i = 0; i < K; i++) {
                    const double pij = P[i + K * j];
                    const double *Rp = dps + (size_t) i * G;
                    for (a = 0; a < G; a++) Q[a] += pij * Rp[a];
                    s2 += pij * post[i];
                }
                pn[j] = s2;
                /* dP_ij / dt_im = P_ij (d_jm - P_im), Parameter (i, m) an off + i (K - 1) + Rang von m */
                for (i = 0; i < K; i++) {
                    for (m = 0; m < K; m++) {
                        if (m == i) continue;
                        Q[off + i * (K - 1) + (m < i ? m : m - 1)] +=
                            post[i] * P[i + K * j] * ((j == m ? 1.0 : 0.0) - P[i + K * m]);
                    }
                }
            }
            memcpy(pr, pn, (size_t) K * sizeof(double));
            memcpy(dpr, dpn, (size_t) K * G * sizeof(double));
        }
    }
    for (a = 0; a < G; a++) g[a] = -dll[a];
    if (nll) *nll = isfinite(ll) ? -ll : INFINITY;
    return 0;
bad:
    for (a = 0; a < G; a++) g[a] = NAN;
    if (nll) *nll = NAN;
    return -1;
}

/* eigene Übersetzung für die häufigen Fälle K = 2, 3 (sGARCH, GJR), damit der Übersetzer die kurzen
 * Schleifen über Regime und Parameter auflöst; dieselbe Rechnung in derselben Reihenfolge (bitgleich). */
static int ms_grad_w(const ms_data *d, const double *th, double *g, double *gw, double *nll)
{
    if (d->K == 2) return d->gjr ? ms_grad_core(d, th, g, gw, nll, 2, 1) : ms_grad_core(d, th, g, gw, nll, 2, 0);
    if (d->K == 3) return d->gjr ? ms_grad_core(d, th, g, gw, nll, 3, 1) : ms_grad_core(d, th, g, gw, nll, 3, 0);
    return ms_grad_core(d, th, g, gw, nll, d->K, d->gjr);
}

/* f und g in einem Durchlauf für BFGS (wie fg_cache in slc_gmo_garch.cpp): Jede Anfrage nach f rechnet mit
 * ms_grad_w auch g und bewahrt beides auf; die Anfrage nach g am selben Punkt (BFGS fragt sie nach erfüllter
 * Abnahmebedingung, gemessen bei 92 % der Punkte) und eine zweite nach f lesen nur den Speicher. f ist
 * bitgleich zu ms_nll_w (siehe ms_grad_w), g zu ms_gr; nur die Zahl der Durchläufe sinkt. */
typedef struct { ms_data *d; double *xc, *gc, fc; int np, have; double b, *xt, *gt; } ms_cache;   /* b, xt, gt: seit 1.6.6 */

static double ms_fc(const double *th, void *data)
{
    ms_cache *k = (ms_cache *) data;
    double f;
    if (k->have && memcmp(k->xc, th, (size_t) k->np * sizeof(double)) == 0) return k->fc;
    ms_grad_w(k->d, th, k->gc, k->d->gw, &f);
    if (isnan(f)) f = ms_nll_w(k->d, th);
    memcpy(k->xc, th, (size_t) k->np * sizeof(double));
    k->fc = f; k->have = 1;
    return f;
}

static void ms_gc(const double *th, double *g, void *data)
{
    ms_cache *k = (ms_cache *) data;
    if (k->have && memcmp(k->xc, th, (size_t) k->np * sizeof(double)) == 0) memcpy(g, k->gc, (size_t) k->np * sizeof(double));
    else ms_grad_w(k->d, th, g, k->d->gw, NULL);
}

/* Seit 1.6.6: Untergrenze b der Bleibewahrscheinlichkeit über
 * P = b I + (1 - b) Pt(theta), Pt wie sl_msgarch_unpack (je Zeile i: Pt_ii = 1 / S, Pt_im = exp(t_im) / S,
 * S = 1 + sum_m exp(t_im)); damit P_ii in (b, 1). Abbildung auf die bisherigen Parameter theta' mit P(theta') = P
 * (Zielfunktion, Gradient und Auspacken bleiben unverändert): t'_im = log(1 - b) + t_im - log(b S + 1 - b),
 * dt'_im / dt_in = d_mn - v_n mit v_n = b exp(t_in) / (b S + 1 - b), also g_n = g'_n - v_n sum_m g'_m.
 * GARCH-Teil unverändert. v (NULL oder K (K - 1) Werte) erhält v_n. */
static void ms_phi(int K, int gjr, double b, const double *th, double *tp, double *v)
{
    const int off = K * (gjr ? 4 : 3);
    int i, m, pos = off;
    memcpy(tp, th, (size_t) off * sizeof(double));
    for (i = 0; i < K; i++) {
        slc_sum S = 1.0;
        double den;
        for (m = 0; m < K - 1; m++) S += sl_exp(th[pos + m]);
        den = b * S + 1.0 - b;
        for (m = 0; m < K - 1; m++) {
            tp[pos + m] = sl_log(1.0 - b) + th[pos + m] - sl_log(den);
            if (v != NULL) v[pos - off + m] = b * sl_exp(th[pos + m]) / den;
        }
        pos += K - 1;
    }
}

/* Umkehrung für Startpunkte: theta' (bisherige Parameter) -> theta mit Untergrenze b; Pt_ii = (P_ii - b) / (1 - b),
 * höchstens auf 0.05 angehoben (Start mit P_ii < b + 0.05 (1 - b)), Pt_im = P_im / (1 - b) */
static void ms_phi_inv(int K, int gjr, double b, const double *tp, double *th)
{
    const int off = K * (gjr ? 4 : 3);
    int i, m, pos = off;
    memcpy(th, tp, (size_t) off * sizeof(double));
    for (i = 0; i < K; i++) {
        slc_sum S = 1.0;
        double pii, ptii;
        for (m = 0; m < K - 1; m++) S += sl_exp(tp[pos + m]);
        pii = 1.0 / S;
        ptii = (pii - b) / (1.0 - b);
        if (!(ptii >= MS_PTII_MIN)) ptii = MS_PTII_MIN;
        for (m = 0; m < K - 1; m++) th[pos + m] = sl_log((sl_exp(tp[pos + m]) / S) / (1.0 - b) / ptii);
        pos += K - 1;
    }
}

static void ms_chain(const ms_cache *k, const double *gp, double *g)
{
    const int K = k->d->K, off = K * (k->d->gjr ? 4 : 3);
    double *v = k->gt + k->np;   /* Arbeitsfeld v (K (K - 1)) hinter gt */
    int i, m, pos = off;
    memcpy(g, gp, (size_t) off * sizeof(double));
    for (i = 0; i < K; i++) {
        double sg = 0.0;
        for (m = 0; m < K - 1; m++) sg += gp[pos + m];
        for (m = 0; m < K - 1; m++) g[pos + m] = gp[pos + m] - v[pos - off + m] * sg;
        pos += K - 1;
    }
}

/* f und g mit Untergrenze (b > 0); b = 0: ms_fc/ms_gc unverändert */
static double ms_fcb(const double *th, void *data)
{
    ms_cache *k = (ms_cache *) data;
    double f;
    if (!(k->b > 0.0)) return ms_fc(th, data);
    if (k->have && memcmp(k->xc, th, (size_t) k->np * sizeof(double)) == 0) return k->fc;
    ms_phi(k->d->K, k->d->gjr, k->b, th, k->xt, k->gt + k->np);
    ms_grad_w(k->d, k->xt, k->gt, k->d->gw, &f);
    if (isnan(f)) f = ms_nll_w(k->d, k->xt);
    ms_chain(k, k->gt, k->gc);
    memcpy(k->xc, th, (size_t) k->np * sizeof(double));
    k->fc = f; k->have = 1;
    return f;
}

static void ms_gcb(const double *th, double *g, void *data)
{
    ms_cache *k = (ms_cache *) data;
    if (!(k->b > 0.0)) { ms_gc(th, g, data); return; }
    if (k->have && memcmp(k->xc, th, (size_t) k->np * sizeof(double)) == 0) { memcpy(g, k->gc, (size_t) k->np * sizeof(double)); return; }
    ms_phi(k->d->K, k->d->gjr, k->b, th, k->xt, k->gt + k->np);
    ms_grad_w(k->d, k->xt, k->gt, k->d->gw, NULL);
    ms_chain(k, k->gt, g);
}

static int ms_data_init(sl_ctx *cx, ms_data *d, int64_t n, const double *y, int K, int gjr, double h1)
{
    d->n = n; d->K = K; d->gjr = gjr; d->y = y; d->h1 = h1;
    d->gw = NULL;
    d->w = (double *) malloc((size_t) (5 * K + K * K + 4 * K) * sizeof(double));
    if (d->w == NULL) return sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher");
    return SL_OK;
}

/* Arbeitsfeld des Gradienten anlegen (nur für Fit und sl_msgarch_grad) */
static int ms_data_grad(sl_ctx *cx, ms_data *d)
{
    d->gw = (double *) malloc(ms_gw_len(d->K, d->gjr) * sizeof(double));
    if (d->gw == NULL) { free(d->w); d->w = NULL; return sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher"); }
    return SL_OK;
}

static void ms_data_free(ms_data *d) { free(d->w); free(d->gw); }

static int check_ms(sl_ctx *cx, int64_t n, const double *y, int K, int Kmin)
{
    if (K < Kmin || K > MS_K_MAX) return sl_fail(cx, SL_EARG, "MS-GARCH: Anzahl Regime muss zwischen %d und 1000 liegen (erhalten: %d)", Kmin, K);
    if (n < MS_N_MIN || y == NULL)
        return sl_fail(cx, SL_ESMALL, "MS-GARCH: zu wenige Beobachtungen (n = %lld, mindestens 10)", (long long) n);
    if (!slc_all_finite(n, y)) return sl_fail(cx, SL_ENONFINITE, "MS-GARCH: Reihe enthält nicht endliche Werte");
    return SL_OK;
}

int sl_msgarch_nll(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, int64_t n_theta, const double *theta,
                   double h1, double *nll)
{
    ms_data d;
    int st = check_ms(cx, n, y, K, 1);
    if (st != SL_OK) return st;
    if (slc_pruef_len(cx, "sl_msgarch_nll", "theta", n_theta, sl_msgarch_npar(K, gjr)) != SL_OK) return cx->status;
    if (isnan(h1)) h1 = var_c(n, y);              /* h1 = NaN: Stichprobenvarianz */
    st = ms_data_init(cx, &d, n, y, K, gjr, h1);
    if (st != SL_OK) return st;
    *nll = ms_nll_w(&d, theta);
    ms_data_free(&d);
    return SL_OK;
}

int sl_msgarch_grad(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, int64_t n_theta, const double *theta,
                    double h1, double *nll, int64_t cap_grad, double *grad)
{
    ms_data d;
    int st = check_ms(cx, n, y, K, 1);
    if (st != SL_OK) return st;
    if (K > MS_K_MAX_GRAD) return sl_fail(cx, SL_EARG, "MS-GARCH: höchstens 64 Regime");
    if (slc_pruef_len(cx, "sl_msgarch_grad", "theta", n_theta, sl_msgarch_npar(K, gjr)) != SL_OK ||
        slc_pruef_cap(cx, "sl_msgarch_grad", "grad", cap_grad, sl_msgarch_npar(K, gjr)) != SL_OK)
        return cx->status;
    if (isnan(h1)) h1 = var_c(n, y);              /* h1 = NaN: Stichprobenvarianz */
    st = ms_data_init(cx, &d, n, y, K, gjr, h1);
    if (st != SL_OK) return st;
    st = ms_data_grad(cx, &d);
    if (st != SL_OK) return st;
    *nll = ms_nll_w(&d, theta);
    ms_grad_w(&d, theta, grad, d.gw, NULL);
    ms_data_free(&d);
    return SL_OK;
}

/* BFGS von den Startpunkten, auf Wunsch parallel (Threads, Schalter SLC_THREADS beim Übersetzen; ohne ihn
 * und bei nthreads <= 1 nacheinander wie bisher). Jeder Start läuft unabhängig mit eigenem Arbeitsfeld und
 * liefert dasselbe Ergebnis wie nacheinander; ausgewählt wird danach in der festen Reihenfolge der Starts (der
 * beste gewinnt, bei Gleichstand der erste), Fehler und Warnungen gelten in derselben Reihenfolge. Damit hängt
 * das Ergebnis nicht von der Zahl der Threads ab (bitgleich geprüft). Benutzerabbruch fragt nur
 * der aufrufende Thread ab (die Hüllen von R und Python dürfen nur dort zurückrufen); er hält die übrigen über
 * eine gemeinsame Marke an. */
typedef struct {
    int64_t n;
    int K, gjr, np, nstart;
    const double *y, *starts;
    double h1, b;             /* b: Untergrenze der Bleibewahrscheinlichkeit (seit 1.6.6; 0 = keine) */
    const sl_opt_ctrl *c;
    int64_t n_parscale;       /* Länge von c->parscale (vor dem Start der Threads geprüft) */
    sl_ctx *main_cx;          /* Abbruchabfrage des aufrufenden Threads */
    double *xs, *fs;          /* je Start: Ergebnis (np Werte) und NLL */
    int *cds, *sts, *run;     /* je Start: Code, Status, 0 = nicht gelaufen, 1 = ausgelassen, 2 = gelaufen */
    sl_ctx *cxs;              /* je Start: Fehlertext und Warnungen */
    int next, stop_at, intr;  /* nächster Start; Starts ab stop_at nicht mehr nehmen (Fehler davor); Abbruch */
#ifdef SLC_THREADS
    pthread_mutex_t mu;
#endif
} ms_pool;

static void pool_lock(ms_pool *p)
{
#ifdef SLC_THREADS
    pthread_mutex_lock(&p->mu);
#else
    (void) p;
#endif
}

static void pool_unlock(ms_pool *p)
{
#ifdef SLC_THREADS
    pthread_mutex_unlock(&p->mu);
#else
    (void) p;
#endif
}

static int pool_stopped(void *host)
{
    ms_pool *p = (ms_pool *) host;
    int r;
    pool_lock(p); r = p->intr; pool_unlock(p);
    return r;
}

static int pool_interrupted_main(void *host)
{
    ms_pool *p = (ms_pool *) host;
    sl_ctx *mc = p->main_cx;
    if (mc->interrupted != NULL && mc->interrupted(mc->host)) { pool_lock(p); p->intr = 1; pool_unlock(p); return 1; }
    return pool_stopped(host);
}

/* ein Arbeiter: holt Starts, bis keiner mehr da ist; is_main: aufrufender Thread */
static void pool_work(ms_pool *p, int is_main)
{
    ms_data d;
    ms_cache k;
    sl_ctx tmp;
    double *buf;
    sl_ctx_init(&tmp);
    if (ms_data_init(&tmp, &d, p->n, p->y, p->K, p->gjr, p->h1) != SL_OK) return;
    if (ms_data_grad(&tmp, &d) != SL_OK) return;
    buf = (double *) malloc((4 * (size_t) p->np + (size_t) p->K * p->K) * sizeof(double));
    if (buf == NULL) { ms_data_free(&d); return; }
    k.d = &d; k.xc = buf; k.gc = buf + p->np; k.np = p->np;
    k.b = p->b; k.xt = buf + 2 * (size_t) p->np; k.gt = buf + 3 * (size_t) p->np;
    for (;;) {
        int s, iter, nfev;
        double *x;
        sl_ctx *cx;
        pool_lock(p);
        s = p->intr ? p->nstart : p->next++;
        if (s >= p->stop_at) s = p->nstart;
        pool_unlock(p);
        if (s >= p->nstart) break;
        x = p->xs + (size_t) p->np * s;
        cx = p->cxs + s;
        sl_ctx_init(cx);
        cx->interrupted = is_main ? pool_interrupted_main : pool_stopped; cx->host = p;
        memcpy(x, p->starts + (size_t) p->np * s, (size_t) p->np * sizeof(double));
        k.have = 0;
        if (!isfinite(ms_fcb(x, &k))) { p->run[s] = 1; continue; }   /* Start ohne endliche Likelihood auslassen */
        /* parscale aus ctrl des Aufrufers (n_parscale Werte) */
        p->sts[s] = sl_minimize(cx, SL_OPT_BFGS, p->np, x, 0, NULL, 0, NULL,
                                (p->c && p->c->parscale) ? p->n_parscale : 0, p->c, ms_fcb, ms_gcb, &k, p->fs + s,
                                p->cds + s, &iter, &nfev);
        p->run[s] = 2;
        if (p->sts[s] != SL_OK) { pool_lock(p); if (s + 1 < p->stop_at) p->stop_at = s + 1; pool_unlock(p); }   /* wie bisher: kein späterer Start */
    }
    free(buf); ms_data_free(&d);
}
#ifdef SLC_THREADS

static void *pool_thread(void *arg) { pool_work((ms_pool *) arg, 0); return NULL; }
#endif

/* seit 1.6.6: mit Untergrenze b der Bleibewahrscheinlichkeit (b = 0 wie bisher); starts und theta in den Parametern
 * mit Untergrenze (ms_phi). Längen n_starts, n_parscale, cap_theta wie sl_msgarch_fit, geprüft vor dem Start der
 * Threads (Meldung mit dem Namen fn der aufrufenden Funktion). */
static int ms_fit_b(sl_ctx *cx, const char *fn, int64_t n, const double *y, int K, int gjr, int nstart,
                    int64_t n_starts, const double *starts, double h1, int64_t n_parscale, const sl_opt_ctrl *ctrl,
                    int64_t cap_theta, double *theta, double *nll, int *code, int nthreads, double b)
{
    sl_opt_ctrl c;
    ms_pool p;
    const int np = sl_msgarch_npar(K, gjr);
    double best = INFINITY;
    int st = SL_OK, s, i, have = 0, nt;
    st = check_ms(cx, n, y, K, 1);
    if (st != SL_OK) return st;
    if (isnan(h1)) h1 = var_c(n, y);              /* h1 = NaN: Stichprobenvarianz */
    if (nstart < 1) return sl_fail(cx, SL_EARG, "MS-GARCH: keine Startpunkte");
    if (ctrl) c = *ctrl;
    else { sl_opt_ctrl_default(&c, SL_OPT_BFGS); c.maxit = MS_MAXIT; c.reltol = MS_RELTOL; }
    if (K > MS_K_MAX_GRAD) return sl_fail(cx, SL_EARG, "MS-GARCH: höchstens 64 Regime");    /* Gradient */
    {
        int64_t ns;
        if (slc_pruef_prod(cx, fn, "starts", np, nstart, &ns) != SL_OK ||
            slc_pruef_len(cx, fn, "starts", n_starts, ns) != SL_OK ||
            slc_pruef_len(cx, fn, "parscale", n_parscale, (ctrl != NULL && ctrl->parscale != NULL) ? np : 0) != SL_OK ||
            slc_pruef_cap(cx, fn, "theta", cap_theta, np) != SL_OK)
            return cx->status;
    }
    memset(&p, 0, sizeof p);
    p.n = n; p.K = K; p.gjr = gjr; p.np = np; p.nstart = nstart; p.y = y; p.starts = starts; p.h1 = h1; p.c = &c; p.b = b;
    p.n_parscale = n_parscale;
    p.main_cx = cx; p.stop_at = nstart;
    p.xs = (double *) malloc((size_t) np * nstart * sizeof(double) + (size_t) nstart * sizeof(double));
    p.cds = (int *) calloc(3 * (size_t) nstart, sizeof(int));
    p.cxs = (sl_ctx *) malloc((size_t) nstart * sizeof(sl_ctx));
    if (p.xs == NULL || p.cds == NULL || p.cxs == NULL) { free(p.xs); free(p.cds); free(p.cxs); return sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher"); }
    p.fs = p.xs + (size_t) np * nstart; p.sts = p.cds + nstart; p.run = p.sts + nstart;
    nt = nthreads < 1 ? 1 : nthreads;
    if (nt > nstart) nt = nstart;
#ifdef SLC_THREADS
    if (nt > sl_nprocs()) nt = sl_nprocs();   /* seit 1.6.4 Sicherheitsgrenze Zahl der Prozessoren */
    pthread_t *th = nt > 1 ? (pthread_t *) malloc((size_t) nt * sizeof(pthread_t)) : NULL;
    if (th != NULL) {
        int nw = 0;
        pthread_mutex_init(&p.mu, NULL);
        for (i = 0; i < nt - 1; i++) if (pthread_create(&th[nw], NULL, pool_thread, &p) == 0) nw++;
        pool_work(&p, 1);
        for (i = 0; i < nw; i++) pthread_join(th[i], NULL);
        pthread_mutex_destroy(&p.mu);
        free(th);
    } else
#endif
        pool_work(&p, 1);
    /* Auswahl in fester Reihenfolge; Fehler und Warnungen wie nacheinander */
    *code = -1;
    for (s = 0; s < nstart; s++) {
        for (i = 0; i < p.cxs[s].n_warn && p.run[s] != 0; i++) sl_warn(cx, "%s", p.cxs[s].warn[i]);
        if (p.run[s] == 0) {   /* nicht gelaufen: Benutzerabbruch oder kein Speicher für ein Arbeitsfeld */
            st = p.intr ? sl_fail(cx, SL_EINTR, "Benutzerabbruch") : sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher");
            break;
        }
        if (p.run[s] == 1) continue;
        if (p.sts[s] != SL_OK) { st = sl_fail(cx, p.sts[s], "%s", p.cxs[s].msg); break; }
        if (!have || p.fs[s] < best) { memcpy(theta, p.xs + (size_t) np * s, (size_t) np * sizeof(double)); best = p.fs[s]; *code = p.cds[s]; have = 1; }
    }
    free(p.xs); free(p.cds); free(p.cxs);
    if (st != SL_OK) return st;
    if (!have) return sl_fail(cx, SL_ENONFINITE, "MS-GARCH: Log-Likelihood an allen Startpunkten nicht endlich");
    *nll = best;
    return SL_OK;
}

int sl_msgarch_fit(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, int nstart, int64_t n_starts,
                   const double *starts, double h1, int64_t n_parscale, const sl_opt_ctrl *ctrl,
                   int64_t cap_theta, double *theta, double *nll, int *code)
{
    return ms_fit_b(cx, "sl_msgarch_fit", n, y, K, gjr, nstart, n_starts, starts, h1, n_parscale, ctrl, cap_theta,
                    theta, nll, code, 1, 0.0);
}

/* ── kleine Hilfen ───────────────────────────────────────────────────────── */

/* Stichprobenvarianz um das eigene Mittel (slc_mean, slc_var_m aus slk_gnu_la.h, seit 1.6.4) */
static double var_c(int64_t n, const double *x)
{
    if (n < 2) return NAN;
    return slc_var_m(n, x, slc_mean(n, x));
}

/* stabile Reihenfolge (wie order): idx 0-basiert */
static int order_k(int K, const double *key, int *ord)
{
    int i, j;
    for (i = 0; i < K; i++) ord[i] = i;
    for (i = 1; i < K; i++) {               /* Einfügen, stabil */
        int v = ord[i];
        for (j = i - 1; j >= 0 && key[ord[j]] > key[v]; j--) ord[j + 1] = ord[j];
        ord[j + 1] = v;
    }
    return 0;
}

/* Zeilen mit Nullen oder nicht endlichen Werten: 0.9 auf der Diagonale, Rest gleich verteilt */
static void fix_P(int K, double *P)
{
    int i, j;
    for (i = 0; i < K; i++) {
        int bad = 0;
        for (j = 0; j < K; j++) if (!isfinite(P[i + K * j]) || P[i + K * j] == 0.0) bad = 1;
        if (bad) { for (j = 0; j < K; j++) P[i + K * j] = MS_FIXP_REST / (K - 1); P[i + K * i] = MS_FIXP_DIAG; }
    }
}

/* Rasterpunkte einer Familie (Varianzen s2k aufsteigend, Start-Übergangsmatrizen P0 und P99, je MS_NG
 * Rasterpunkte): out = bester Punkt (kleinste NLL, bei Gleichstand der erste; wie .ms_garch_fit),
 * rest = die übrigen 2 MS_NG - 1 in Rasterreihenfolge (siehe sl_msgarch_starts).
 * bei GJR zwei Rasterpunkte mehr mit gamma < 0 (alpha + gamma > 0), hinter den bisherigen drei. */
#define MS_NG_S 3
#define MS_NG_G 5
#define MS_NG(gjr) ((gjr) ? MS_NG_G : MS_NG_S)
/* Rueckgabe 0, ohne Speicher -1 (seit 1.6.4: bis 1.6.3 kehrte best_start still zurueck und der Aufrufer
 * zaehlte den nicht beschriebenen Start mit) */
static int best_start(const ms_data *d, const double *s2k, const double *P0, double *out, double *rest)
{
    static const double gs[MS_NG_S][3] = {{0.05, 0.0, 0.90}, {0.10, 0.0, 0.85}, {0.03, 0.0, 0.95}};
    static const double gg[MS_NG_G][3] = {{0.03, 0.06, 0.90}, {0.05, 0.10, 0.82}, {0.02, 0.04, 0.94},
                                          {0.06, -0.03, 0.90}, {0.12, -0.05, 0.80}};
    const int K = d->K, np = sl_msgarch_npar(K, d->gjr), ng = MS_NG(d->gjr);
    const double (*grid)[3] = d->gjr ? gg : gs;
    double om[64], al[64], be[64], ga[64], P99[64 * 64], best = INFINITY;
    double *all = (double *) malloc(2 * (size_t) ng * (size_t) np * sizeof(double));
    int pst, g, k, i, j, have = 0, ib = 0, c = 0, r = 0;
    if (all == NULL) return -1;
    for (i = 0; i < K; i++) for (j = 0; j < K; j++) P99[i + K * j] = (i == j) ? MS_P99_DIAG : MS_P99_REST / (K - 1);
    for (pst = 0; pst < 2; pst++) for (g = 0; g < ng; g++) {
        double v, *th = all + (size_t) np * c;
        for (k = 0; k < K; k++) {
            al[k] = grid[g][0]; ga[k] = grid[g][1]; be[k] = grid[g][2];
            om[k] = s2k[k] * (1.0 - grid[g][0] - grid[g][1] / 2.0 - grid[g][2]);
        }
        slc_msgarch_pack(K, d->gjr, om, al, be, ga, pst == 0 ? P0 : P99, th);
        v = ms_nll_w(d, th);
        if (!have || v < best) { ib = c; best = v; have = 1; }
        c++;
    }
    memcpy(out, all + (size_t) np * ib, (size_t) np * sizeof(double));
    for (c = 0; c < 2 * ng; c++) if (c != ib) memcpy(rest + (size_t) np * r++, all + (size_t) np * c, (size_t) np * sizeof(double));
    free(all);
    return 0;
}

/* Startzuordnung .hmm_init_rank: cl (1 … K); seit 1.7.0 Median, Ränge und cut über die R-Bausteine (slc_gnu_rbase.h,
 * slc_gnu_rbase2.h) wie hmm_init in slk_por_research.h */
static int init_rank(int64_t n, const double *x, int K, int win, int32_t *cl, double *work)
{
    double *x2 = work, *vol = work + n, *rk = work + 2 * (size_t) n, *code = work + 3 * (size_t) n;
    double med = NAN, *br;
    int64_t i, nv = 0;
    int leer = 0, rc;
    for (i = 0; i < n; i++) x2[i] = x[i] * x[i];
    sl_roll_mean(n, x2, win, NAN, vol);
    for (i = 0; i < n; i++) { vol[i] = sqrt(vol[i]); if (!isnan(vol[i])) nv++; }
    if (nv == 0) return -1;
    if (K < 2) { for (i = 0; i < n; i++) cl[i] = 1; return 0; }
    if (sl_r_median(n, vol, 1, 0, &med) != 0) return -1;
    for (i = 0; i < n; i++) if (isnan(vol[i])) vol[i] = med;
    if (sl_r_rank(n, vol, 0, rk) != 0) return -1;
    br = (double *) malloc(((size_t) K + 1) * sizeof(double));
    if (br == NULL) return -1;
    rc = sl_r_cut_n(n, rk, (int64_t) K + 1, 1, 0, br, code, &leer);
    free(br);
    if (rc != SL_CUT_OK || leer) return -1;
    for (i = 0; i < n; i++) cl[i] = (int32_t) code[i];
    return 0;
}

/* skalierter Vorwärts-Rückwärts-Schritt (slc_models.h; seit 1.6.3 auch für hmm_fb_raw in slk_por_research.h) */
void slc_hmm_fb(int64_t T, int K, const double *B, const double *A, int64_t lda, const double *p0, double *al,
                double *be, double *ga, double *xi, double *cs, double *tmp)
{
    int64_t t;
    int i, j;
    slc_sum s = 0.0;
    for (j = 0; j < K * K; j++) xi[j] = 0.0;
    for (j = 0; j < K; j++) { tmp[j] = p0[j] * B[(size_t) T * j]; s += tmp[j]; }
    cs[0] = s; for (j = 0; j < K; j++) al[(size_t) T * j] = tmp[j] / s;
    for (t = 1; t < T; ++t) {
        s = 0.0;
        for (j = 0; j < K; ++j) {
            slc_sum v = 0.0;
            for (i = 0; i < K; ++i) v += al[t - 1 + (size_t) T * i] * A[i + (size_t) lda * j];
            tmp[j] = v * B[t + (size_t) T * j]; s += tmp[j];
        }
        cs[t] = s; for (j = 0; j < K; ++j) al[t + (size_t) T * j] = tmp[j] / s;
    }
    for (j = 0; j < K; ++j) be[T - 1 + (size_t) T * j] = 1.0;
    for (t = T - 2; t >= 0; --t) {
        for (j = 0; j < K; ++j) tmp[j] = B[t + 1 + (size_t) T * j] * be[t + 1 + (size_t) T * j];
        for (i = 0; i < K; ++i) {
            slc_sum v = 0.0;
            for (j = 0; j < K; ++j) v += A[i + (size_t) lda * j] * tmp[j];
            be[t + (size_t) T * i] = v / cs[t + 1];
        }
    }
    for (t = 0; t < T; ++t) {
        slc_sum rs = 0.0;
        for (j = 0; j < K; ++j) { ga[t + (size_t) T * j] = al[t + (size_t) T * j] * be[t + (size_t) T * j]; rs += ga[t + (size_t) T * j]; }
        for (j = 0; j < K; ++j) ga[t + (size_t) T * j] /= rs;
    }
    {
        slc_acc *xs = (slc_acc *) calloc((size_t) K * K, sizeof(slc_acc));   /* Summenregel je Element */
        if (xs == NULL) { for (j = 0; j < K * K; j++) xi[j] = NAN; return; }   /* ohne Speicher NaN */
        for (t = 0; t < T - 1; ++t) {
            for (j = 0; j < K; ++j) tmp[j] = B[t + 1 + (size_t) T * j] * be[t + 1 + (size_t) T * j];
            for (i = 0; i < K; ++i) for (j = 0; j < K; ++j) {
                const double v = al[t + (size_t) T * i] * tmp[j] * A[i + (size_t) lda * j] / cs[t + 1];
                slc_acc_add(&xs[i + K * j], v);
            }
        }
        for (j = 0; j < K * K; j++) xi[j] = slc_acc_val(&xs[j]);
        free(xs);
    }
}

int sl_hmm_fb(sl_ctx *cx, int64_t T, int K, int64_t n_B, const double *B, int64_t n_A, const double *A, int64_t lda,
              const double *p0, int64_t cap_al, double *al, int64_t cap_be, double *be, int64_t cap_ga, double *ga,
              int64_t cap_xi, double *xi, double *cs, double *tmp)
{
    static const char *fn = "sl_hmm_fb";
    int64_t tk, ak, kk;
    if (slc_pruef_bereich(cx, fn, "T", (double) T, T >= 1, "[1, Inf)") != SL_OK ||
        slc_pruef_bereich(cx, fn, "K", (double) K, K >= 1, "[1, Inf)") != SL_OK ||
        slc_pruef_bereich(cx, fn, "lda", (double) lda, lda >= K, "[K, Inf)") != SL_OK ||
        slc_pruef_prod(cx, fn, "B", T, K, &tk) != SL_OK || slc_pruef_len(cx, fn, "B", n_B, tk) != SL_OK ||
        slc_pruef_prod(cx, fn, "A", lda, K, &ak) != SL_OK || slc_pruef_len(cx, fn, "A", n_A, ak) != SL_OK ||
        slc_pruef_cap(cx, fn, "al", cap_al, tk) != SL_OK || slc_pruef_cap(cx, fn, "be", cap_be, tk) != SL_OK ||
        slc_pruef_cap(cx, fn, "ga", cap_ga, tk) != SL_OK || slc_pruef_prod(cx, fn, "xi", K, K, &kk) != SL_OK ||
        slc_pruef_cap(cx, fn, "xi", cap_xi, kk) != SL_OK)
        return cx->status;
    slc_hmm_fb(T, K, B, A, lda, p0, al, be, ga, xi, cs, tmp);
    return SL_OK;
}

/* E-Schritt: lB, B; Rückgabe ll (NaN bei Fehler) */
static double estep(int64_t n, int K, const double *x, const double *mu, const double *S, const double *A,
                    const double *p0, double *lB, double *B, double *al, double *be, double *ga,
                    double *xi, double *cs, double *tmp)
{
    slc_acc a1, a2;
    int64_t t;
    int j;
    for (j = 0; j < K; j++) {
        const double L = sqrt(S[j]);
        if (!(L > 0.0) || !isfinite(L)) return NAN;
        /* seit 1.6.4 log(L) und 0.5 log(2 pi) einmal je Regime (bis 1.6.3 je Beobachtung, gleiche Werte) */
        const double lL = sl_log(L), lc = 0.5 * 1.0 * sl_log(TWO_PI);
        for (t = 0; t < n; t++) {
            const double z = (x[t] - mu[j]) / L;
            lB[t + (size_t) n * j] = -0.5 * (z * z) - lL - lc;
        }
    }
    slc_acc_init(&a2, 0.0);
    for (t = 0; t < n; t++) {
        double m = lB[t];
        for (j = 1; j < K; j++) { double v = lB[t + (size_t) n * j]; m = (v > m || isnan(m)) ? v : m; }
        for (j = 0; j < K; j++) B[t + (size_t) n * j] = sl_exp(lB[t + (size_t) n * j] - m);
        slc_acc_add(&a2, m);
    }
    slc_hmm_fb(n, K, B, A, K, p0, al, be, ga, xi, cs, tmp);
    slc_acc_init(&a1, 0.0);
    for (t = 0; t < n; t++) slc_acc_add(&a1, sl_log(cs[t]));
    return slc_acc_val(&a1) + slc_acc_val(&a2);
}

/* EM ab Startzuordnung; lB (n x K) am Ende zu den gelieferten Parametern; 0 = ok, -1 Fehler */
static int hmm_em_core(int64_t n, const double *x, int K, const int32_t *cl, double ridge, int max_iter,
                       double tol, double *mu, double *S, double *A, double *ll_out, int *iter_out,
                       double *lB_out)
{
    double *buf, *lB, *B, *al, *be, *ga, *xi, *cs, *tmp, *p0, ll = NAN, ll_old = -INFINITY;
    int it = 0, j, i, ok = 0;
    int64_t t;
    const double off = 0.1 / (K - 1 > 1 ? K - 1 : 1);
    buf = (double *) malloc(((size_t) 5 * n * K + (size_t) K * K + n + 2 * (size_t) K) * sizeof(double));
    if (buf == NULL) return -2;
    lB = buf; B = lB + (size_t) n * K; al = B + (size_t) n * K; be = al + (size_t) n * K; ga = be + (size_t) n * K;
    xi = ga + (size_t) n * K; cs = xi + K * K; tmp = cs + n; p0 = tmp + K;
    /* .hmm_init_cl */
    for (j = 0; j < K; j++) {
        slc_acc a;
        int64_t c = 0;
        double m, v;
        slc_acc_init(&a, 0.0);
        for (t = 0; t < n; t++) if (cl[t] == j + 1) { slc_acc_add(&a, x[t]); c++; }
        if (c < 2) goto done;
        m = slc_acc_val(&a) / c;
        slc_acc_init(&a, 0.0);
        for (t = 0; t < n; t++) if (cl[t] == j + 1) { double d = x[t] - m; slc_acc_add(&a, d * d); }
        v = slc_acc_val(&a) / (c - 1);
        mu[j] = m; S[j] = v + ridge;
    }
    for (i = 0; i < K; i++) for (j = 0; j < K; j++) A[i + K * j] = off + (i == j ? HMM_A_DIAG - off : 0.0);
    for (j = 0; j < K; j++) p0[j] = 1.0 / K;
    for (it = 1; it <= max_iter; it++) {
        ll = estep(n, K, x, mu, S, A, p0, lB, B, al, be, ga, xi, cs, tmp);
        if (!isfinite(ll)) goto done;
        for (j = 0; j < K; j++) p0[j] = ga[(size_t) n * j];
        for (i = 0; i < K; i++) {
            slc_sum rs = 0.0;
            for (j = 0; j < K; j++) rs += xi[i + K * j];
            for (j = 0; j < K; j++) A[i + K * j] = xi[i + K * j] / rs;
        }
        for (j = 0; j < K; j++) {
            slc_acc sw, sx, sv;
            double w, m;
            slc_acc_init(&sw, 0.0); slc_acc_init(&sx, 0.0);
            for (t = 0; t < n; t++) { w = ga[t + (size_t) n * j]; slc_acc_add(&sw, w); slc_acc_add(&sx, x[t] * w); }
            m = slc_acc_val(&sx) / slc_acc_val(&sw);
            slc_acc_init(&sv, 0.0);
            for (t = 0; t < n; t++) { double d = x[t] - m; slc_acc_add(&sv, d * d * ga[t + (size_t) n * j]); }
            mu[j] = m;
            S[j] = slc_acc_val(&sv) / slc_acc_val(&sw) + ridge;
        }
        if (fabs(ll - ll_old) < tol * (1.0 + fabs(ll))) break;
        ll_old = ll;
    }
    if (it > max_iter) it = max_iter;
    ll = estep(n, K, x, mu, S, A, p0, lB, B, al, be, ga, xi, cs, tmp);
    if (!isfinite(ll)) goto done;
    for (j = 0; j < K; j++) if (!isfinite(mu[j]) || !(S[j] > 0.0) || !isfinite(S[j])) goto done;
    for (j = 0; j < K * K; j++) if (!isfinite(A[j])) goto done;
    if (lB_out) memcpy(lB_out, lB, (size_t) n * K * sizeof(double));
    ok = 1;
done:
    free(buf);
    *ll_out = ll;
    *iter_out = it;
    return ok ? 0 : -1;
}

int sl_hmm_em_univ(sl_ctx *cx, int64_t n, const double *x, int K, int win, int max_iter, double tol,
                   double *mu, double *S, int64_t cap_A, double *A, double *ll, int *iter)
{
    double *work, ridge;
    int32_t *cl;
    int r;
    if (K < 2 || K > HMM_K_MAX) return sl_fail(cx, SL_EARG, "HMM: Anzahl Zustände muss zwischen 2 und 64 liegen (erhalten: %d)", K);
    if (slc_pruef_cap(cx, "sl_hmm_em_univ", "A", cap_A, (int64_t) K * K) != SL_OK) return cx->status;
    if (n < 2 * K || x == NULL)
        return sl_fail(cx, SL_ESMALL, "HMM: zu wenige Beobachtungen (n = %lld)", (long long) n);
    if (!slc_all_finite(n, x)) return sl_fail(cx, SL_ENONFINITE, "HMM: Reihe enthält nicht endliche Werte");
    if (win < 1 || max_iter < 1 || !(tol >= 0.0)) return sl_fail(cx, SL_EARG, "HMM: ungültige Steuerwerte");
    work = (double *) malloc(4 * (size_t) n * sizeof(double) + (size_t) n * sizeof(int32_t));
    if (work == NULL) return sl_fail(cx, SL_ENOMEM, "HMM: kein Speicher");
    cl = (int32_t *) (work + 4 * (size_t) n);
    if (init_rank(n, x, K, win, cl, work) != 0) { free(work); return sl_fail(cx, SL_ENOMEM, "HMM: Startzuordnung nicht bestimmbar"); }
    ridge = 1e-10 + 1e-6 * var_c(n, x);
    r = hmm_em_core(n, x, K, cl, ridge, max_iter, tol, mu, S, A, ll, iter, NULL);
    free(work);
    if (r == -2) return sl_fail(cx, SL_ENOMEM, "HMM: kein Speicher");
    if (r != 0) return sl_fail(cx, SL_ECONV, "HMM: EM ohne endliches Ergebnis");
    return SL_OK;
}

int sl_hmm_viterbi(sl_ctx *cx, int64_t n, int K, int64_t n_lB, const double *lB, int64_t n_lA, const double *lA,
                   const double *lp0, int32_t *path)
{
    static const char *fn = "sl_hmm_viterbi";
    double *dl, *nd;
    int64_t nk, kk;
    int32_t *bp;
    int64_t t;
    int i, j;
    if (n < 1 || K < 1) return sl_fail(cx, SL_ESMALL, "Viterbi: leere Eingabe");
    if (slc_pruef_prod(cx, fn, "lB", n, K, &nk) != SL_OK || slc_pruef_len(cx, fn, "lB", n_lB, nk) != SL_OK ||
        slc_pruef_prod(cx, fn, "lA", K, K, &kk) != SL_OK || slc_pruef_len(cx, fn, "lA", n_lA, kk) != SL_OK)
        return cx->status;
    dl = (double *) malloc(2 * (size_t) K * sizeof(double));
    bp = (int32_t *) malloc((size_t) n * K * sizeof(int32_t));
    if (dl == NULL || bp == NULL) { free(dl); free(bp); return sl_fail(cx, SL_ENOMEM, "Viterbi: kein Speicher"); }
    nd = dl + K;
    for (j = 0; j < K; j++) { dl[j] = lp0[j] + lB[(size_t) n * j]; bp[(size_t) n * j] = 0; }
    for (t = 1; t < n; t++) {
        for (j = 0; j < K; j++) {
            int im = -1;
            double mx = 0.0;
            for (i = 0; i < K; i++) {
                const double c = dl[i] + lA[i + K * j];
                if (isnan(c)) continue;
                if (im < 0 || c > mx) { im = i; mx = c; }
            }
            if (im < 0) { im = 0; mx = NAN; }
            bp[t + (size_t) n * j] = im;
            nd[j] = mx + lB[t + (size_t) n * j];
        }
        memcpy(dl, nd, (size_t) K * sizeof(double));
    }
    {
        int im = -1;
        double mx = 0.0;
        for (j = 0; j < K; j++) { if (isnan(dl[j])) continue; if (im < 0 || dl[j] > mx) { im = j; mx = dl[j]; } }
        path[n - 1] = im < 0 ? 0 : im;
    }
    for (t = n - 1; t > 0; t--) path[t - 1] = bp[t + (size_t) n * path[t]];
    for (t = 0; t < n; t++) path[t] += 1;
    free(dl); free(bp);
    return SL_OK;
}

/* ── Startpunkte und ganzer Fit ─────────────────────────────────────────── */

/* Quantil Typ 7 der sortierten Werte xs (n), p in [0, 1] */
static double q7(int64_t n, const double *xs, double p)
{
    const double index = 1.0 + (n - 1 > 0 ? n - 1 : 0) * p;
    const int64_t lo = (int64_t) floor(index), hi = (int64_t) ceil(index);
    double qs = xs[lo - 1];
    const double h = index - lo;
    if (index > lo && xs[hi - 1] != qs) qs = (1.0 - h) * qs + h * xs[hi - 1];
    return qs;
}

int sl_msgarch_maxstart(void) { return SL_MSGARCH_MAXSTART; }

int sl_msgarch_starts(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, double h1, int all_pts,
                      int *nstart, int64_t cap_starts, double *starts)
{
    ms_data d;
    const int np = sl_msgarch_npar(K, gjr);
    int nr = 0;
    double *rest = NULL;
    double *work = NULL, mu[64], S[64], A[64 * 64], ll, s2k[64], tmp[64] = {0}, P0[64 * 64];
    int32_t *cl = NULL, *reg = NULL;
    int64_t t;
    int st, it, ord[64], i, j, k, ns = 0, r;
    st = check_ms(cx, n, y, K, 2);
    if (st != SL_OK) return st;
    if (isnan(h1)) h1 = var_c(n, y);              /* h1 = NaN: Stichprobenvarianz */
    if (K > MS_K_MAX_GRAD) return sl_fail(cx, SL_EARG, "MS-GARCH: höchstens 64 Regime");
    if (slc_pruef_cap(cx, "sl_msgarch_starts", "starts", cap_starts, (int64_t) np * SL_MSGARCH_MAXSTART) != SL_OK)
        return cx->status;
    st = ms_data_init(cx, &d, n, y, K, gjr, h1);
    if (st != SL_OK) return st;
    work = (double *) malloc(4 * (size_t) n * sizeof(double) + 2 * (size_t) n * sizeof(int32_t));
    if (work == NULL) { ms_data_free(&d); return sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher"); }
    cl = (int32_t *) (work + 4 * (size_t) n);
    reg = cl + n;
    rest = (double *) malloc(2 * (2 * (size_t) MS_NG(gjr) - 1) * (size_t) np * sizeof(double));
    if (rest == NULL) { free(work); ms_data_free(&d); return sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher"); }
    /* Familie 1: HMM-EM wie regime_hmm (Rangeinteilung, Fenster 21), bei Abbruch nur Familie 2 */
    if (init_rank(n, y, K, MS_RANG_FENSTER, cl, work) == 0) {
        const double ridge = MS_RIDGE_ABS + MS_RIDGE_REL * var_c(n, y);
        r = hmm_em_core(n, y, K, cl, ridge, MS_EM_MAXIT, MS_EM_TOL, mu, S, A, &ll, &it, NULL);
        if (r == -2) { st = sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher"); goto out; }
        if (r == 0) {
            int good = 1;
            for (k = 0; k < K; k++) if (!isfinite(S[k]) || !(S[k] > 0.0)) good = 0;
            for (k = 0; k < K * K; k++) if (!isfinite(A[k])) good = 0;
            if (good) {
                order_k(K, S, ord);
                for (k = 0; k < K; k++) s2k[k] = S[ord[k]];
                for (i = 0; i < K; i++) for (j = 0; j < K; j++) P0[i + K * j] = A[ord[i] + K * ord[j]];
                fix_P(K, P0);
                if (best_start(&d, s2k, P0, starts + (size_t) np * ns, rest + (size_t) np * nr) != 0) {
                    st = sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher");
                    goto out;
                }
                ns++; nr += 2 * MS_NG(gjr) - 1;
            }
        }
    }
    if (sl_interrupted(cx)) { st = SL_EINTR; goto out; }
    /* Familie 2: Regime aus Quantilen der rollierenden Volatilität (Bruttorenditen y + 1) */
    {
        double *x1 = work, *vol = work + n, *xs = work + 2 * (size_t) n, th[65];
        int64_t *idx = (int64_t *) malloc(2 * (size_t) n * sizeof(int64_t));
        if (idx == NULL) { st = sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher"); goto out; }
        for (t = 0; t < n; t++) x1[t] = y[t] + 1.0;
        st = sl_rolling_vol(cx, n, x1, MS_VOL_FENSTER, vol);
        if (st != SL_OK) { free(idx); goto out; }
        slc_sort_index(n, vol, idx, idx + n);
        for (t = 0; t < n; t++) xs[t] = vol[idx[t]];
        free(idx);
        for (k = 0; k <= K; k++) th[k] = q7(n, xs, k == K ? 1.0 : k * (1.0 / K));
        th[K] = th[K] + MS_TH_VERSATZ;
        st = sl_assign_regimes(cx, n, vol, K + 1, th, reg);
        if (st != SL_OK) goto out;
        st = sl_estimate_trans_mat(cx, n, reg, K, MS_TRANS_GLAETT, (int64_t) (sizeof P0 / sizeof P0[0]), P0);
        if (st != SL_OK) goto out;
        fix_P(K, P0);
        for (k = 0; k < K; k++) {
            int64_t c = 0;
            for (t = 0; t < n; t++) if (reg[t] == k + 1) xs[c++] = y[t];
            s2k[k] = c < MS_S2_N_MIN ? h1 : var_c(c, xs);
        }
        for (k = 0; k < K; k++) tmp[k] = s2k[k];
        order_k(K, tmp, ord);
        for (k = 0; k < K; k++) s2k[k] = tmp[ord[k]];
        for (i = 0; i < K; i++) for (j = 0; j < K; j++) A[i + K * j] = P0[ord[i] + K * ord[j]];
        memcpy(P0, A, (size_t) K * K * sizeof(double));
        if (best_start(&d, s2k, P0, starts + (size_t) np * ns, rest + (size_t) np * nr) != 0) {
            st = sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher");
            goto out;
        }
        ns++; nr += 2 * MS_NG(gjr) - 1;
    }
    /* danach die übrigen Rasterpunkte beider Familien (BFGS von denselben Starts findet
     * auf flachen, mehrgipfligen Likelihoods teils andere lokale Maxima als optim) */
    if (all_pts) {
        memcpy(starts + (size_t) np * ns, rest, (size_t) np * nr * sizeof(double));
        ns += nr;
    }
    st = SL_OK;
out:
    free(work); ms_data_free(&d); free(rest);
    *nstart = ns;
    return st;
}

/* Fit mit allen Startpunkten wie bis 1.6.5; seit 1.6.6 mit Untergrenze 0.5 der
 * Bleibewahrscheinlichkeit: Hat die beste Lösung ein Regime mit P(bleiben) < 0.5 (ein Zustand, der im Mittel keine
 * zwei Tage hält, ist ein Sprungzustand und kein Regime; Haas, Mittnik, Paolella 2004 deuten die Regime als
 * persistente Zustände), läuft der Fit von denselben Starts erneut mit P = 0.5 I + 0.5 Pt (ms_phi) und dessen beste
 * Lösung gilt. Sonst bitgleich wie bisher. theta in den bisherigen Parametern; starts: Arbeitsfeld
 * (SL_MSGARCH_MAXSTART np Werte). */
static int ms_fit_rule(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, double h1, int nthreads, double *starts,
                       double *theta, double *nll, int *code)
{
    const int np = sl_msgarch_npar(K, gjr);
    double om[64], al[64], be[64], ga[64], P[64 * 64];
    int st, ns = 0, k, s, low = 0;
    st = sl_msgarch_starts(cx, n, y, K, gjr, h1, 1, &ns, (int64_t) SL_MSGARCH_MAXSTART * np, starts);
    if (st != SL_OK) return st;
    st = ms_fit_b(cx, "sl_msgarch_estimate_mt", n, y, K, gjr, ns, (int64_t) np * ns, starts, h1, 0, NULL, np, theta,
                  nll, code, nthreads, 0.0);
    if (st != SL_OK) return st;
    if (!isfinite(*nll) || !slc_all_finite(np, theta)) return SL_OK;
    slc_msgarch_unpack(K, gjr, theta, om, al, be, ga, P);
    for (k = 0; k < K; k++) if (!(P[k + K * k] >= MS_PERSISTENZ_MIN)) low = 1;
    if (!low) return SL_OK;
    {
        double *sc = (double *) malloc(((size_t) ns + 1) * (size_t) np * sizeof(double)), nllc;
        int codec, i;
        sl_ctx c2;
        if (sc == NULL) return sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher");
        sl_ctx_init(&c2); c2.interrupted = cx->interrupted; c2.host = cx->host;
        for (s = 0; s < ns; s++) ms_phi_inv(K, gjr, MS_PERSISTENZ_MIN, starts + (size_t) np * s, sc + (size_t) np * s);
        st = ms_fit_b(&c2, "sl_msgarch_estimate_mt", n, y, K, gjr, ns, (int64_t) np * ns, sc, h1, 0, NULL, np,
                      sc + (size_t) np * ns, &nllc, &codec, nthreads, MS_PERSISTENZ_MIN);
        if (st == SL_EINTR) { free(sc); return sl_fail(cx, SL_EINTR, "%s", c2.msg); }
        /* ohne Ergebnis (kein Start mit endlicher Likelihood): Lösung ohne Untergrenze wie bisher */
        if (st == SL_OK && isfinite(nllc) && slc_all_finite(np, sc + (size_t) np * ns)) {
            ms_phi(K, gjr, 0.5, sc + (size_t) np * ns, theta, NULL); *nll = nllc; *code = codec;
            for (i = 0; i < c2.n_warn; i++) sl_warn(cx, "%s", c2.warn[i]);
        }
        free(sc);
    }
    return SL_OK;
}

int sl_msgarch_estimate_mt(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, double *omega,
                           double *alpha, double *beta, double *gamma, int64_t cap_P, double *P, int32_t *regimes,
                           double *s2, double *loglik, int *code, int nthreads)
{
    const int np = sl_msgarch_npar(K, gjr);
    double *starts = NULL, *theta = NULL, *buf = NULL, h1, nll, om[64], al[64], be[64], ga[64], Pu[64 * 64],
           unc[64] = {0}, xi0[64], lA[64 * 64], lp0[64], ll;
    int64_t t;
    int st, ord[64], i, j, k;
    st = check_ms(cx, n, y, K, 2);
    if (st != SL_OK) return st;
    if (K > MS_K_MAX_GRAD) return sl_fail(cx, SL_EARG, "MS-GARCH: höchstens 64 Regime");
    if (slc_pruef_cap(cx, "sl_msgarch_estimate_mt", "P", cap_P, (int64_t) K * K) != SL_OK) return cx->status;
    h1 = var_c(n, y);
    starts = (double *) malloc((SL_MSGARCH_MAXSTART + 1) * (size_t) np * sizeof(double));
    if (starts == NULL) return sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher");
    theta = starts + (size_t) SL_MSGARCH_MAXSTART * np;
    st = ms_fit_rule(cx, n, y, K, gjr, h1, nthreads, starts, theta, &nll, code);
    if (st != SL_OK) goto out;
    /* seit 1.6.6: K = 3 zusätzlich zwei Starts aus der K = 2-Lösung (je ein
       Regime geteilt: omega 0.7- bzw. 1.4-fach, Bleiben 0.9 p bzw. Wechsel zum Zwilling 0.1 p, p = P(bleiben) der
       K = 2-Lösung), mit Untergrenze 0.5; ersetzen das Ergebnis nur, wenn die NLL um mehr als 1e-10 |NLL| kleiner
       ist. Von den bisherigen Starts blieb der Fit bei SMI (sGARCH) in einem lokalen Optimum (1.37 schlechter). */
    if (K == 3 && isfinite(nll) && slc_all_finite(np, theta)) {
        const int np2 = sl_msgarch_npar(2, gjr);
        double *st2 = (double *) malloc(((size_t) SL_MSGARCH_MAXSTART + 1) * (size_t) np2 * sizeof(double) + 6 * (size_t) np * sizeof(double));
        if (st2 == NULL) { st = sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher"); goto out; }
        {
            double *th2 = st2 + (size_t) SL_MSGARCH_MAXSTART * np2, *x3 = th2 + np2, *xc = x3 + 2 * (size_t) np, *tb = xc + 2 * (size_t) np;
            double nll2, nllx, o2[2], a2[2], b2[2], g2[2], P2[4], o3[3], a3[3], b3[3], g3[3], P3[9];
            int code2, codex, r, i, j;
            sl_ctx c2;
            sl_ctx_init(&c2); c2.interrupted = cx->interrupted; c2.host = cx->host;
            st = ms_fit_rule(&c2, n, y, 2, gjr, h1, nthreads, st2, th2, &nll2, &code2);
            if (st == SL_OK && isfinite(nll2) && slc_all_finite(np2, th2)) {
                slc_msgarch_unpack(2, gjr, th2, o2, a2, b2, g2, P2);
                for (r = 0; r < 2; r++) {                /* Regime r geteilt in die Zustände 1 und 2, das andere Zustand 0 */
                    const int o = 1 - r, map[3] = {o, r, r};
                    const double pr = P2[r + 2 * r];
                    for (i = 0; i < 3; i++) { o3[i] = o2[map[i]] * (i == 1 ? MS_O3_FAKTOR_2 : (i == 2 ? MS_O3_FAKTOR_3 : 1.0)); a3[i] = a2[map[i]]; b3[i] = b2[map[i]]; g3[i] = g2[map[i]]; }
                    for (i = 0; i < 3; i++) for (j = 0; j < 3; j++) {
                        double v;
                        if (i == 0) v = (j == 0) ? P2[o + 2 * o] : P2[o + 2 * r] / 2.0;
                        else v = (j == 0) ? P2[r + 2 * o] : (j == i ? MS_ZWILLING_BLEIBEN * pr : MS_ZWILLING_WECHSEL * pr);
                        P3[i + 3 * j] = v;
                    }
                    slc_msgarch_pack(3, gjr, o3, a3, b3, g3, P3, tb);
                    ms_phi_inv(3, gjr, MS_PERSISTENZ_MIN, tb, x3 + (size_t) np * r);
                }
                if (slc_all_finite(2 * np, x3)) {
                    sl_ctx c3;
                    sl_ctx_init(&c3); c3.interrupted = cx->interrupted; c3.host = cx->host;
                    st = ms_fit_b(&c3, "sl_msgarch_estimate_mt", n, y, 3, gjr, 2, 2 * (int64_t) np, x3, h1, 0, NULL,
                                  np, xc, &nllx, &codex, nthreads, MS_PERSISTENZ_MIN);
                    if (st == SL_OK && isfinite(nllx) && slc_all_finite(np, xc) && nllx < nll - MS_BESSER_REL * fabs(nll)) {
                        ms_phi(3, gjr, 0.5, xc, theta, NULL);
                        nll = nllx; *code = codex;
                        for (i = 0; i < c3.n_warn; i++) sl_warn(cx, "%s", c3.warn[i]);
                    }
                    if (st == SL_EINTR) memcpy(c2.msg, c3.msg, sizeof c2.msg);
                }
            }
            if (st == SL_EINTR) { free(st2); st = sl_fail(cx, SL_EINTR, "%s", c2.msg); goto out; }
            st = SL_OK;
        }
        free(st2);
    }
    if (!isfinite(nll) || !slc_all_finite(np, theta)) {
        st = sl_fail(cx, SL_ECONV, "Log-Likelihood nicht endlich (Optimierer-Code %d).", *code);
        goto out;
    }
    slc_msgarch_unpack(K, gjr, theta, om, al, be, ga, Pu);
    for (k = 0; k < K; k++) unc[k] = om[k] / (1.0 - al[k] - ga[k] / 2.0 - be[k]);
    order_k(K, unc, ord);
    for (k = 0; k < K; k++) { omega[k] = om[ord[k]]; alpha[k] = al[ord[k]]; beta[k] = be[ord[k]]; gamma[k] = ga[ord[k]]; }
    for (i = 0; i < K; i++) for (j = 0; j < K; j++) P[i + K * j] = Pu[ord[i] + K * ord[j]];
    slc_msgarch_stat(K, P, xi0);
    buf = (double *) malloc(4 * (size_t) n * K * sizeof(double));
    if (buf == NULL) { st = sl_fail(cx, SL_ENOMEM, "MS-GARCH: kein Speicher"); goto out; }
    {
        double *h = buf, *pred = h + (size_t) n * K, *filt = pred + (size_t) n * K, *lB = filt + (size_t) n * K;
        filter_run(y, n, K, omega, alpha, beta, gamma, P, xi0, h1, h, pred, filt, lB, &ll);
        if (!isfinite(ll)) { st = sl_fail(cx, SL_ECONV, "Log-Likelihood nicht endlich (letzter Filterlauf)."); goto out; }
        for (t = 0; t < n; t++) {
            slc_sum v = pred[t] * h[t];
            for (k = 1; k < K; k++) v += pred[t + (size_t) n * k] * h[t + (size_t) n * k];
            s2[t] = v;
        }
        for (k = 0; k < K * K; k++) lA[k] = sl_log(P[k]);
        for (k = 0; k < K; k++) lp0[k] = sl_log(xi0[k]);
        st = sl_hmm_viterbi(cx, n, K, (int64_t) n * K, lB, (int64_t) K * K, lA, lp0, regimes);
        if (st != SL_OK) goto out;
    }
    *loglik = ll;
out:
    free(starts); free(buf);
    return st;
}

/* Regime über Schwellen und Übergangsmatrix mit Laplace-Glättung (ohne Zufall): Starts von MS-GARCH
 * (sl_msgarch_starts) und Bootstrap mit Volatilitätsregimen (slc_boo_bst.cpp). */

/* Länge eines Felds n x k (Eingabe genau, Ausgabe mindestens); n oder k negativ ist ein Fehler */
static int pruef_matrix(sl_ctx *cx, const char *fn, const char *feld, int64_t n, int k, int64_t laenge, int ausgabe)
{
    int64_t s;
    if (slc_pruef_prod(cx, fn, feld, n, k, &s) != SL_OK) return cx->status;
    return ausgabe ? slc_pruef_cap(cx, fn, feld, laenge, s) : slc_pruef_len(cx, fn, feld, laenge, s);
}

int sl_assign_regimes(sl_ctx *cx, int64_t n, const double *vol, int nth, const double *thresh, int32_t *reg)
{
    const int K = nth - 1;
    int64_t i;
    int k;
    if (K < 1) return sl_fail(cx, SL_EARG, "mindestens zwei Schwellen");
    /* seit 1.7.0: fehlende Volatilität ist ein Fehler (bis 1.6.6 still im höchsten Regime) */
    for (i = 0; i < n; i++)
        if (isnan(vol[i]))
            return sl_fail(cx, SL_ENONFINITE, "Regime: Volatilität in Zeile %lld fehlt (Lücke in den Renditen)",
                           (long long) (i + 1));
    for (i = 0; i < n; i++) {
        reg[i] = K;
        for (k = 0; k < K; k++) if (vol[i] >= thresh[k] && vol[i] < thresh[k + 1]) { reg[i] = k + 1; break; }
    }
    return SL_OK;
}

int sl_estimate_trans_mat(sl_ctx *cx, int64_t n, const int32_t *regimes, int K, double alpha, int64_t cap_P,
                          double *P)
{
    int64_t t;
    int i, j;
    if (K < 1) return sl_fail(cx, SL_EARG, "K muss >= 1 sein");
    if (pruef_matrix(cx, "sl_estimate_trans_mat", "P", K, K, cap_P, 1) != SL_OK) return cx->status;
    for (i = 0; i < K * K; i++) P[i] = 0.0;
    for (t = 1; t < n; t++) {
        const int a = regimes[t - 1] - 1, b = regimes[t] - 1;
        if (a >= 0 && a < K && b >= 0 && b < K) P[a + K * b] += 1.0;
    }
    for (i = 0; i < K; i++) {
        slc_sum s = 0.0;
        for (j = 0; j < K; j++) { P[i + K * j] += alpha; s += P[i + K * j]; }
        /* seit 1.6.5: Zeile ohne Übergang (nur mit alpha = 0) gleichverteilt statt NaN */
        for (j = 0; j < K; j++) P[i + K * j] = s > 0.0 ? P[i + K * j] / s : 1.0 / K;
    }
    return SL_OK;
}
