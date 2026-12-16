/* core/slc_boo_boot.cpp – Bootstrap-Kerne mit Zufall aus einem übergebenen Strom (SimLev core)
 * Verfahren:  Die eigenen Bootstrap-Kerne von SimLev (frühere Datei r/src/bootstrap_core_impl.h, C++ über
 *             Host-Sichten) als reines C; Rechnung und Reihenfolge der Ziehungen wie dort, gezogen
 *             wird nur aus dem übergebenen Strom sl_rng *: ganze Zahl in [0, n)
 *             mit sl_rint (Lemire 2019) statt floor(runif(0, n)), geometrisch mit sl_rgeom
 *             (Inversion), normal mit sl_rnorm (Inversion), gleichverteilt mit sl_unif01.
 *             Indexkerne (Quellzeilen 1-basiert):
 *               iid (Efron 1979); Blöcke fester Länge, fortlaufend (Künsch 1989) bzw. zirkulär
 *               (Politis, Romano 1992); stationär mit geometrischen Blocklängen vom Mittel L
 *               (Politis, Romano 1994); Volatilitätsregime als Markov-Kette über diskretisierte
 *               Regime mit iid-Ziehung im Regime (eigenes Verfahren von SimLev); empirische Ränder
 *               (Mischung linker Rand, Kern, rechter Rand; eigenes Verfahren).
 *             Wertkerne: Wild-Bootstrap mit gemeinsamem Gewicht je Zeile (Wu 1986; Rademacher nach
 *               Liu 1988; Zweipunktverteilung nach Mammen 1993; Standardnormal), Reset/Spiegelung
 *               (eigenes Verfahren), EVT mit GPD-Rändern per Inversion
 *               x = sigma ((1 - u)^(-xi) - 1)/xi über expm1(-xi log u) (u und 1 - u gleich
 *               verteilt; xi = 0 oder xi log u unterläuft: -sigma log u), Kopplung der übrigen Reihen über das
 *               historische Verhältnis (McNeil, Frey 2000 für die Ränder), GARCH(1,1)/GJR mit
 *               gefilterter historischer Simulation (Barone-Adesi, Giannopoulos, Vosper 1999;
 *               Bollerslev 1986; Glosten, Jagannathan, Runkle 1993), Markov-Switching-(AR-)GJR-
 *               GARCH(-M) mit zeitvariablen Übergängen (Haas, Mittnik, Paolella 2004; Diebold,
 *               Lee, Weinbach 1994).
 *             Ohne Zufall: Regime über Schwellen (sl_assign_regimes), Übergangsmatrix mit
 *               Laplace-Glättung (sl_estimate_trans_mat); die rollierende Volatilität steht in slc_gfe_boot.cpp.
 *             Ungültige Indizes in den Eingaben ergeben einen Fehler (früher nicht geprüft).
 * Quellen:    Efron, B. (1979). Bootstrap methods: Another look at the jackknife. The Annals of
 *               Statistics 7(1), 1–26.
 *             Künsch, H. R. (1989). The jackknife and the bootstrap for general stationary
 *               observations. The Annals of Statistics 17(3), 1217–1241.
 *             Politis, D. N., Romano, J. P. (1992). A circular block-resampling procedure for
 *               stationary data. In: LePage, Billard (Hrsg.), Exploring the Limits of Bootstrap,
 *               Wiley, 263–270.
 *             Politis, D. N., Romano, J. P. (1994). The stationary bootstrap. Journal of the American
 *               Statistical Association 89(428), 1303–1313.
 *             Wu, C. F. J. (1986). Jackknife, bootstrap and other resampling methods in regression
 *               analysis. The Annals of Statistics 14(4), 1261–1295.
 *             Liu, R. Y. (1988). Bootstrap procedures under some non-i.i.d. models. The Annals of
 *               Statistics 16(4), 1696–1708.
 *             Mammen, E. (1993). Bootstrap and wild bootstrap for high dimensional linear models.
 *               The Annals of Statistics 21(1), 255–285.
 *             Barone-Adesi, G., Giannopoulos, K., Vosper, L. (1999). VaR without correlations for
 *               portfolios of derivative securities. Journal of Futures Markets 19(5), 583–602.
 *             McNeil, A. J., Frey, R. (2000). Estimation of tail-related risk measures for
 *               heteroscedastic financial time series: An extreme value approach. Journal of
 *               Empirical Finance 7(3–4), 271–300.
 *             Bollerslev (1986); Glosten, Jagannathan, Runkle (1993); Haas, Mittnik, Paolella
 *               (2004); Diebold, F. X., Lee, J.-H., Weinbach, G. C. (1994). Regime switching with
 *               time-varying transition probabilities. In: Hargreaves (Hrsg.), Nonstationary Time
 *               Series Analysis and Cointegration, Oxford University Press, 283–302.
 *             Lemire, D. (2019); Devroye, L. (1986) (Ziehungen, über slc_gzu_sample.cpp).
 *             Eigener SimLev-Code: frühere Datei r/src/bootstrap_core_impl.h.
 * Konstanten: Mammen-Gewichte (1 - sqrt 5)/2, (1 + sqrt 5)/2 mit P = (sqrt 5 + 1)/(2 sqrt 5),
 *             zur Laufzeit aus sqrt(5) wie im eigenen Kern; Untergrenze der Varianz 1e-14.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: die früheren eigenen Kerne (statistisch, anderer Generator).
 */
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"

#include <float.h>
#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto BOOT_L_MIN = 1.0;
static constexpr auto STATDIST_IT_MAX = 2000;
static constexpr auto STATDIST_TOL = 1e-12;
static constexpr auto WILD_P_HALB = 0.5;
static constexpr auto MSB_ZEILENSUMME_TOL = 1e-6;
static constexpr auto MSB_TVTP_TOL = 1e-12;
static constexpr auto MSB_LOG_START = -1e300;
static constexpr auto MSB_X_MAX = 10.0;
static constexpr auto MSB_X_MIN = -0.99;
static constexpr auto MSB_TRANS_MIN = 1e-10;
/* seit 1.7.1: Warnung, wenn die mittlere Varianz eines Pfads (Varianz des jeweiligen Regimes, ohne Schock) die
   Stichprobenvarianz um mehr als das MSB_VOL_FAKTOR^2-Fache übersteigt, also die Volatilität um mehr als das 2-Fache
   (Text b1.ms_pfad_hoch). Eigene Festlegung: gut geschätzte Modelle bleiben darunter (das unruhigste Regime hat meist
   1,3- bis 1,8-mal die Stichprobenvolatilität), Randlösungen mit Persistenz nahe 1 liegen weit darüber. */
static constexpr auto MSB_VOL_FAKTOR = 2.0;
static constexpr auto RESET_V_MAX = 2.0;
/* seit 1.7.1: jedes Segment, auch das erste, wird mit Wahrscheinlichkeit RESET_P_SPIEGEL gespiegelt (bis 1.7.0 begann jeder
   Pfad ungespiegelt und wechselte an jedem Bruch: Tag t war nur mit (1 - (1 - 2 p_break)^t) / 2 gespiegelt, die Pfaddrift
   hing am Anfang der Daten) */
static constexpr auto RESET_P_SPIEGEL = 0.5;


#define VFLOOR 1e-14

static int64_t draw_int(sl_rng *r, int64_t n) { return sl_rint(r, n); }

/* Zahl der Quellzeilen, deren Nummern (1-basiert) in ein 32-Bit-Indexfeld geschrieben werden: höchstens 2^31 - 1,
 * einmal am Eingang geprüft (nicht je Ziehung); bereich ist der Text der Grenzen (die untere ist vorher geprüft) */
static int pruef_idx32(sl_ctx *cx, const char *fn, const char *arg, int64_t n, const char *bereich)
{
    return slc_pruef_bereich(cx, fn, arg, (double) n, n <= INT32_MAX, bereich);
}

static int check_idx(sl_ctx *cx, int64_t n, const int32_t *idx, int64_t lim, const char *what)
{
    int64_t i;
    for (i = 0; i < n; i++)
        if (idx[i] < 1 || idx[i] > lim)
            return sl_fail(cx, SL_EARG, "interner Fehler: %s enthält einen Index außerhalb 1 ... %lld", what,
                           (long long) lim);
    return SL_OK;
}

/* Längen der Kopplung (cross_cols trägt m): je Feld m Werte, z_cross n_src x m */
static int pruef_kopplung(sl_ctx *cx, const char *fn, int m, int64_t n_src, int64_t n_cmu, int64_t n_com, int64_t n_cal,
                          int64_t n_cbe, int64_t n_cratio, int64_t n_cs2, int64_t n_z_cross)
{
    int64_t nz;
    if (slc_pruef_len(cx, fn, "cmu", n_cmu, m) != SL_OK || slc_pruef_len(cx, fn, "com", n_com, m) != SL_OK ||
        slc_pruef_len(cx, fn, "cal", n_cal, m) != SL_OK || slc_pruef_len(cx, fn, "cbe", n_cbe, m) != SL_OK ||
        slc_pruef_len(cx, fn, "cratio", n_cratio, m) != SL_OK || slc_pruef_len(cx, fn, "cs2", n_cs2, m) != SL_OK ||
        slc_pruef_prod(cx, fn, "z_cross", n_src, m, &nz) != SL_OK ||
        slc_pruef_len(cx, fn, "z_cross", n_z_cross, nz) != SL_OK)
        return cx->status;
    return SL_OK;
}

/* Länge eines Felds n x k (Eingabe genau, Ausgabe mindestens); n oder k negativ ist ein Fehler */
static int pruef_matrix(sl_ctx *cx, const char *fn, const char *feld, int64_t n, int k, int64_t laenge, int ausgabe)
{
    int64_t s;
    if (slc_pruef_prod(cx, fn, feld, n, k, &s) != SL_OK) return cx->status;
    return ausgabe ? slc_pruef_cap(cx, fn, feld, laenge, s) : slc_pruef_len(cx, fn, feld, laenge, s);
}

/* ── Indexkerne ── */

int sl_boot_idx_iid(sl_ctx *cx, sl_rng *r, int64_t n_src, int64_t n_out, int32_t *idx)
{
    int64_t i;
    if (n_src < 1) return sl_fail(cx, SL_EARG, "Keine Quellzeilen");
    if (n_out < 0) return sl_fail(cx, SL_EARG, "n_out muss >= 0 sein");
    if (pruef_idx32(cx, "sl_boot_idx_iid", "n_src", n_src, "[1, 2147483647]") != SL_OK) return cx->status;
    for (i = 0; i < n_out; i++) idx[i] = (int32_t) (draw_int(r, n_src) + 1);
    return SL_OK;
}

int sl_boot_idx_block(sl_ctx *cx, sl_rng *r, int64_t n_src, int64_t n_out, int block_length, int circular,
                      int32_t *idx)
{
    int64_t i = 0, n_start, start, len, t;
    if (n_src < 1) return sl_fail(cx, SL_EARG, "Keine Quellzeilen");
    if (block_length <= 0) return sl_fail(cx, SL_EARG, "block_length muss positiv sein");
    if (block_length > n_src)
        return sl_fail(cx, SL_EARG, "block_length (%d) ist größer als die Historie (%lld Zeilen)", block_length,
                       (long long) n_src);
    if (n_out < 0) return sl_fail(cx, SL_EARG, "n_out muss >= 0 sein");
    if (pruef_idx32(cx, "sl_boot_idx_block", "n_src", n_src, "[1, 2147483647]") != SL_OK) return cx->status;
    n_start = circular ? n_src : (n_src - block_length + 1);
    while (i < n_out) {
        start = draw_int(r, n_start);
        len = block_length < n_out - i ? block_length : n_out - i;
        for (t = 0; t < len; t++) {   /* Zeile (start + t) mod n_src, fortlaufend ohne Division */
            idx[i + t] = (int32_t) (start + 1);
            if (++start == n_src) start = 0;
        }
        i += len;
    }
    return SL_OK;
}

int sl_boot_idx_stationary(sl_ctx *cx, sl_rng *r, int64_t n_src, int64_t n_out, double L, int32_t *idx)
{
    double p, g;
    int64_t i = 0, len, start, t;
    int st;
    if (n_src < 1) return sl_fail(cx, SL_EARG, "Keine Quellzeilen");
    /* seit 1.6.4: L endlich; bis 1.6.3 ergab L = Inf (int) NaN und einen Ganzzahlueberlauf */
    if (!(L >= BOOT_L_MIN && L <= DBL_MAX)) return sl_fail(cx, SL_EARG, "L muss eine endliche Zahl >= 1 sein");
    if (n_out < 0) return sl_fail(cx, SL_EARG, "n_out muss >= 0 sein");
    if (pruef_idx32(cx, "sl_boot_idx_stationary", "n_src", n_src, "[1, 2147483647]") != SL_OK) return cx->status;
    p = 1.0 / L;
    while (i < n_out) {
        if (p >= 1.0) len = 1;
        else {
            st = sl_rgeom(cx, r, 1, p, &g);
            if (st != SL_OK) return st;
            len = !(g < (double) n_out) ? n_out : (int64_t) g + 1;   /* NaN wie zu gross (keine Umwandlung von NaN) */
        }
        start = draw_int(r, n_src);
        if (len > n_out - i) len = n_out - i;
        for (t = 0; t < len; t++) {   /* Zeile (start + t) mod n_src, fortlaufend ohne Division */
            idx[i + t] = (int32_t) (start + 1);
            if (++start == n_src) start = 0;
        }
        i += len;
    }
    return SL_OK;
}

/* stationäre Verteilung: seit 1.6.5 direkt (sl_markov_stat_exact, slc_gmo_msgarch.cpp),
 * nur bei singulärem System die Potenziteration wie bis 1.6.4 (höchstens 2000 Schritte) */
static void stationary_dist(int K, const double *P, double *pi, double *nw)
{
    int it, i, j;
    if (slc_markov_stat_exact(K, P, pi)) return;
    for (j = 0; j < K; j++) pi[j] = 1.0 / K;
    for (it = 0; it < STATDIST_IT_MAX; it++) {
        slc_sum s = 0.0, diff = 0.0;
        for (j = 0; j < K; j++) { slc_sum t = 0.0; for (i = 0; i < K; i++) t += pi[i] * P[i + K * j]; nw[j] = t; s += nw[j]; }
        for (j = 0; j < K; j++) { nw[j] /= s; diff += fabs(nw[j] - pi[j]); }
        memcpy(pi, nw, (size_t) K * sizeof(double));
        if (diff < STATDIST_TOL) break;
    }
}

static int draw_from(sl_rng *r, const double *p, int K)
{
    double u = sl_unif01(r);
    slc_sum c = 0.0;
    int k;
    for (k = 0; k < K; k++) { c += p[k]; if (u <= c) return k; }
    return K - 1;
}

int sl_boot_idx_regime(sl_ctx *cx, sl_rng *r, int64_t n, const int32_t *regimes, int K, int64_t n_trans,
                       const double *trans, int64_t n_out, int32_t *idx)
{
    int64_t *cnt, *off, *pool, i, t;
    int k, cur;
    double *pi, *nw, *row;
    slc_sum s = 0.0;
    if (K < 1) return sl_fail(cx, SL_EARG, "Übergangsmatrix ist leer");
    if (n_out < 0) return sl_fail(cx, SL_EARG, "n_out muss >= 0 sein");
    if (n < 0) return sl_fail(cx, SL_EARG, "n muss >= 0 sein");   /* seit 1.6.4 eigene Meldung */
    if (pruef_idx32(cx, "sl_boot_idx_regime", "n", n, "[0, 2147483647]") != SL_OK) return cx->status;
    if (pruef_matrix(cx, "sl_boot_idx_regime", "trans", K, K, n_trans, 0) != SL_OK) return cx->status;
    if (!slc_all_finite((int64_t) K * K, trans)) return sl_fail(cx, SL_ENONFINITE, "Übergangsmatrix enthält nicht endliche Werte");
    cnt = (int64_t *) calloc((size_t) (2 * ((int64_t) K + 1) + n + 1), sizeof(int64_t));
    pi = (double *) malloc(3 * (size_t) K * sizeof(double));
    if (cnt == NULL || pi == NULL) { free(cnt); free(pi); return sl_fail(cx, SL_ENOMEM, "Bootstrap: kein Speicher"); }
    off = cnt + (K + 1); pool = off + (K + 1);
    nw = pi + K; row = nw + K;
    for (i = 0; i < n; i++) { int g = regimes[i] - 1; if (g >= 0 && g < K) cnt[g]++; }
    off[0] = 0;
    for (k = 0; k < K; k++) off[k + 1] = off[k] + cnt[k];
    for (k = 0; k < K; k++) cnt[k] = 0;
    for (i = 0; i < n; i++) { int g = regimes[i] - 1; if (g >= 0 && g < K) pool[off[g] + cnt[g]++] = i; }
    if (off[K] == 0) { free(cnt); free(pi); return sl_fail(cx, SL_EARG, "Keine Beobachtungen in den Regimen"); }
    stationary_dist(K, trans, pi, nw);
    for (k = 0; k < K; k++) if (off[k + 1] == off[k]) pi[k] = 0.0;
    for (k = 0; k < K; k++) s += pi[k];
    for (k = 0; k < K; k++) pi[k] = s > 0 ? pi[k] / s : 1.0 / K;
    cur = draw_from(r, pi, K);
    for (t = 0; t < n_out; t++) {
        int g = cur;
        if (off[g + 1] == off[g]) for (k = 0; k < K; k++) if (off[k + 1] > off[k]) { g = k; break; }
        idx[t] = (int32_t) (pool[off[g] + draw_int(r, off[g + 1] - off[g])] + 1);
        for (k = 0; k < K; k++) row[k] = trans[cur + K * k];
        cur = draw_from(r, row, K);
    }
    free(cnt); free(pi);
    return SL_OK;
}

int sl_boot_idx_tails(sl_ctx *cx, sl_rng *r, int64_t n_out, double p_l, double p_r, int64_t nb,
                      const int32_t *bulk_idx, int64_t nl, const int32_t *left_idx, int64_t nr,
                      const int32_t *right_idx, int32_t *idx)
{
    int64_t t;
    int st;
    if (nb == 0) return sl_fail(cx, SL_EARG, "Keine Bulk-Beobachtungen");
    if (n_out < 0) return sl_fail(cx, SL_EARG, "n_out muss >= 0 sein");
    /* seit 1.6.4: Anzahlen >= 0 und Indizes >= 1 (bis 1.6.3 gab der Kern z. B. -3 als Zeile zurueck) */
    if (nb < 0 || nl < 0 || nr < 0) return sl_fail(cx, SL_EARG, "interner Fehler: negative Anzahl von Indizes");
    if ((st = check_idx(cx, nb, bulk_idx, INT32_MAX, "bulk_idx")) != SL_OK) return st;
    if ((st = check_idx(cx, nl, left_idx, INT32_MAX, "left_idx")) != SL_OK) return st;
    if ((st = check_idx(cx, nr, right_idx, INT32_MAX, "right_idx")) != SL_OK) return st;
    for (t = 0; t < n_out; t++) {
        double u = sl_unif01(r);
        if (u < p_l && nl > 0) idx[t] = left_idx[draw_int(r, nl)];
        /* seit 1.6.5: ein leerer linker Rand fällt in die Mitte (bis 1.6.4 in den rechten Rand) */
        else if (u >= p_l && u < p_l + p_r && nr > 0) idx[t] = right_idx[draw_int(r, nr)];
        else idx[t] = bulk_idx[draw_int(r, nb)];
    }
    return SL_OK;
}

/* ── Wertkerne ── */

int sl_boot_wild(sl_ctx *cx, sl_rng *r, int64_t n, int k, int64_t n_ret, const double *ret, int type, int64_t cap_out,
                 double *out)
{
    const double s5 = sqrt(5.0);
    const double mp = (s5 + 1.0) / (2.0 * s5), mneg = -(s5 - 1.0) / 2.0, mpos = (s5 + 1.0) / 2.0;
    double *mu;
    int64_t i;
    int j, st;
    if (type < 0 || type > 2) return sl_fail(cx, SL_EARG, "wild_type muss 0, 1 oder 2 sein (erhalten: %d)", type);
    if (k < 0) return sl_fail(cx, SL_EARG, "k muss >= 0 sein");   /* seit 1.6.4 eigene Meldung */
    if (n < 1) return sl_fail(cx, SL_ESMALL, "Keine Quellzeilen");
    if (pruef_matrix(cx, "sl_boot_wild", "ret", n, k, n_ret, 0) != SL_OK ||
        pruef_matrix(cx, "sl_boot_wild", "out", n, k, cap_out, 1) != SL_OK)
        return cx->status;
    mu = (double *) malloc(((size_t) k + 1) * sizeof(double));
    if (mu == NULL) return sl_fail(cx, SL_ENOMEM, "Bootstrap: kein Speicher");
    for (j = 0; j < k; j++) mu[j] = slc_mean_ix(n, ret + (size_t) n * j, NULL);   /* Mittelregel */
    for (i = 0; i < n; i++) {
        double w;
        if (type == 0) w = (sl_unif01(r) < WILD_P_HALB) ? -1.0 : 1.0;
        else if (type == 1) w = (sl_unif01(r) < mp) ? mneg : mpos;
        else {
            st = sl_rnorm(cx, r, 1, 0.0, 1.0, &w);
            if (st != SL_OK) { free(mu); return st; }
        }
        for (j = 0; j < k; j++) out[i + (size_t) n * j] = mu[j] + (ret[i + (size_t) n * j] - mu[j]) * w;
    }
    free(mu);
    return SL_OK;
}

int sl_boot_reset_check(sl_ctx *cx, int64_t n, int k, int64_t n_ret, const double *ret, double *mu, int *code,
                        int64_t *row, int *col)
{
    int64_t t;
    int j;
    *code = 0; *row = 0; *col = 0;
    if (n < 0) return sl_fail(cx, SL_EARG, "n muss >= 0 sein");
    if (k < 0) return sl_fail(cx, SL_EARG, "k muss >= 0 sein");
    if (pruef_matrix(cx, "sl_boot_reset_check", "ret", n, k, n_ret, 0) != SL_OK) return cx->status;
    for (j = 0; j < k; j++) {
        const double m = n > 0 ? slc_mean_ix(n, ret + (size_t) n * j, NULL) : 0.0;   /* Mittelregel */
        if (mu) mu[j] = m;
        for (t = 0; t < n && *code == 0; t++) {
            const double v = ret[t + (size_t) n * j];
            if (v >= RESET_V_MAX) { *code = 1; *row = t + 1; *col = j + 1; }
            else if (!(2.0 * m - v > 0.0)) { *code = 2; *row = t + 1; *col = j + 1; }
        }
    }
    return SL_OK;
}

int sl_boot_reset(sl_ctx *cx, sl_rng *r, int64_t n, int k, int64_t n_ret, const double *ret, double p_break,
                  int64_t cap_out, double *out)
{
    int64_t t, row;
    int j, flipped = 0, code, col, st;
    double *mu;
    if (!(p_break >= 0.0 && p_break <= 1.0)) return sl_fail(cx, SL_EARG, "p_break muss in [0, 1] liegen");
    /* seit 1.6.4: bis 1.6.3 meldete der Kern bei n < 0 bzw. k < 0 Erfolg, ohne out zu beschreiben */
    if (n < 0) return sl_fail(cx, SL_EARG, "n muss >= 0 sein");
    if (k < 0) return sl_fail(cx, SL_EARG, "k muss >= 0 sein");
    if (pruef_matrix(cx, "sl_boot_reset", "ret", n, k, n_ret, 0) != SL_OK ||
        pruef_matrix(cx, "sl_boot_reset", "out", n, k, cap_out, 1) != SL_OK)
        return cx->status;
    mu = (double *) malloc(((size_t) k + 1) * sizeof(double));
    if (mu == NULL) return sl_fail(cx, SL_ENOMEM, "Bootstrap: kein Speicher");
    /* seit 1.7.0: Spiegelung um das Spaltenmittel mu (2 mu - v) statt um 1 (2 - v; die Pfade verloren die Drift der
       Daten); eine Bruttorendite >= 2 oder ein Spiegelbild <= 0 ist ein Fehler (bis 1.6.6 still verworfene Pfade) */
    if ((st = sl_boot_reset_check(cx, n, k, n_ret, ret, mu, &code, &row, &col)) != SL_OK) { free(mu); return st; }
    if (code) {
        free(mu);
        return sl_fail(cx, SL_EARG, "reset: Bruttorendite in Zeile %lld, Spalte %d %s", (long long) row, col,
                       code == 1 ? "ist >= 2 (Tagesrendite ab +100 %)" : "ergibt gespiegelt einen Wert <= 0");
    }
    /* Segmentanfang an Tag 1 und mit p_break vor jedem weiteren Tag; je Segment ein Münzwurf (Zufallsstrom: Tag 1 eine
       Ziehung, danach je Tag die Bruchprüfung und nur bei einem Bruch die Ziehung für das neue Segment) */
    for (t = 0; t < n; t++) {
        if (t == 0 || sl_unif01(r) < p_break) flipped = sl_unif01(r) < RESET_P_SPIEGEL;
        for (j = 0; j < k; j++) {
            const double v = ret[t + (size_t) n * j];
            out[t + (size_t) n * j] = flipped ? 2.0 * mu[j] - v : v;
        }
    }
    free(mu);
    return SL_OK;
}

/* GPD-Ziehung per Inversion */
static double rgpd(sl_rng *r, double scale, double shape)
{
    const double u = sl_unif01(r), lu = sl_log(u), x = -shape * lu;
    /* seit 1.6.5: Grenzfall nur bei shape = 0 oder unterlaufendem shape log u (bis 1.6.4 schon
     * bei |shape| < 1e-10, relativer Fehler bis 1.8e-9) */
    if (shape == 0.0 || fabs(x) < DBL_MIN) return -scale * lu;
    return scale * sl_expm1(x) / shape;
}
typedef struct { double x; int64_t pos; int32_t id; } evt_rand;

/* Randtage einer Seite aufsteigend nach der Überschreitung (gleiche Werte in der Reihenfolge des Pools) */

static int evt_cmp(const void *a, const void *b)
{
    const evt_rand *p = (const evt_rand *) a, *q = (const evt_rand *) b;
    if (p->x < q->x) return -1;
    if (p->x > q->x) return 1;
    return (p->pos > q->pos) - (p->pos < q->pos);
}

static int evt_sort(int64_t m, const int32_t *pool, const double *ret, int base, int64_t n, double thresh, int left,
                    double *ex, int32_t *ord)
{
    int64_t i;
    evt_rand *w;
    if (m == 0) return SL_OK;
    w = (evt_rand *) malloc((size_t) m * sizeof(evt_rand));
    if (w == NULL) return SL_ENOMEM;
    for (i = 0; i < m; i++) {
        const double v = ret[(pool[i] - 1) + (size_t) n * base];
        w[i].x = left ? thresh - v : v - thresh;
        w[i].pos = i; w[i].id = pool[i];
    }
    qsort(w, (size_t) m, sizeof(evt_rand), evt_cmp);
    for (i = 0; i < m; i++) { ex[i] = w[i].x; ord[i] = w[i].id; }
    free(w);
    return SL_OK;
}

/* Randtag mit der Überschreitung, die der gezogenen am nächsten liegt; bei gleichem Abstand der mit der kleineren
 * Überschreitung, bei gleichen Überschreitungen der erste im Pool */
static int evt_naechster(int64_t m, const double *ex, const int32_t *ord, double x)
{
    int64_t lo = 0, hi = m, c;
    while (lo < hi) { const int64_t mid = lo + (hi - lo) / 2; if (ex[mid] < x) lo = mid + 1; else hi = mid; }
    if (lo >= m) c = m - 1;
    else if (lo == 0) c = 0;
    else c = (x - ex[lo - 1] <= ex[lo] - x) ? lo - 1 : lo;
    while (c > 0 && ex[c - 1] == ex[c]) c--;
    return ord[c];
}

int sl_boot_evt(sl_ctx *cx, sl_rng *r, int64_t n, int k, int64_t n_ret, const double *ret, int base, int joint,
                int64_t n_out, double p_l, double thresh_l, double scale_l, double shape_l, int64_t nl,
                const int32_t *pool_l, double p_r, double thresh_r, double scale_r, double shape_r, int64_t nr,
                const int32_t *pool_r, int64_t nb, const int32_t *bulk_idx, int64_t cap_out, double *out,
                int32_t *idx)
{
    int64_t t;
    int c, st;
    double *ex = NULL;
    int32_t *ord = NULL;
    if (nb == 0) return sl_fail(cx, SL_EARG, "Keine Bulk-Beobachtungen");
    if (base < 0 || base >= k) return sl_fail(cx, SL_EARG, "interner Fehler: Basisreihe außerhalb 0 ... %d", k - 1);
    if (joint != 0 && joint != 1) return sl_fail(cx, SL_EARG, "interner Fehler: joint muss 0 oder 1 sein");
    if (pruef_matrix(cx, "sl_boot_evt", "ret", n, k, n_ret, 0) != SL_OK ||
        pruef_matrix(cx, "sl_boot_evt", "out", n_out, k, cap_out, 1) != SL_OK)
        return cx->status;
    if ((st = check_idx(cx, nl, pool_l, n, "pool_l")) != SL_OK) return st;
    if ((st = check_idx(cx, nr, pool_r, n, "pool_r")) != SL_OK) return st;
    if ((st = check_idx(cx, nb, bulk_idx, n, "bulk_idx")) != SL_OK) return st;
    /* seit 1.7.0 mit mehreren Reihen: der Randtag ist der historische Tag mit der Überschreitung, die der gezogenen am
       nächsten liegt (bis 1.6.6 ein zufälliger Randtag, gleich wie stark die gezogene Krise ist); die übrigen Reihen
       kommen mit joint unverändert aus diesem Tag, sonst über das Verhältnis zur Basisreihe. Eine Reihe: Randtag
       zufällig wie bisher (nur für Zusatzreihen und Quellzeilen). */
    if (k > 1 && nl + nr > 0) {
        ex = (double *) malloc(((size_t) nl + nr) * sizeof(double));
        ord = (int32_t *) malloc(((size_t) nl + nr) * sizeof(int32_t));
        if (ex == NULL || ord == NULL) { free(ex); free(ord); return sl_fail(cx, SL_ENOMEM, "Bootstrap: kein Speicher"); }
        if (evt_sort(nl, pool_l, ret, base, n, thresh_l, 1, ex, ord) != SL_OK ||
            evt_sort(nr, pool_r, ret, base, n, thresh_r, 0, ex + nl, ord + nl) != SL_OK) {
            free(ex); free(ord);
            return sl_fail(cx, SL_ENOMEM, "Bootstrap: kein Speicher");
        }
    }
    for (t = 0; t < n_out; t++) {
        const double u = sl_unif01(r);
        const int left = (u < p_l), right = (!left && p_r > 0 && u < p_l + p_r);
        if ((left && nl > 0) || (right && nr > 0)) {
            const double x = left ? rgpd(r, scale_l, shape_l) : rgpd(r, scale_r, shape_r);
            const double rb = left ? thresh_l - x : thresh_r + x;
            int j;
            if (ex == NULL) j = left ? pool_l[draw_int(r, nl)] - 1 : pool_r[draw_int(r, nr)] - 1;
            else j = (left ? evt_naechster(nl, ex, ord, x) : evt_naechster(nr, ex + nl, ord + nl, x)) - 1;
            for (c = 0; c < k; c++)
                out[t + (size_t) n_out * c] = (c == base) ? rb :
                    (joint ? ret[j + (size_t) n * c] : rb * ret[j + (size_t) n * c] / ret[j + (size_t) n * base]);
            idx[t] = j + 1;
        } else {
            const int j = bulk_idx[draw_int(r, nb)] - 1;
            for (c = 0; c < k; c++) out[t + (size_t) n_out * c] = ret[j + (size_t) n * c];
            idx[t] = j + 1;
        }
    }
    free(ex); free(ord);
    return SL_OK;
}

/* Nicht-Basisreihen (GARCH(1,1) je Reihe, gekoppelt über ratio oder eigenständig) */
typedef struct {
    int m;
    int64_t n_src;
    const int32_t *col, *ratio;
    const double *mu, *om, *al, *be, *z;
    double *s2, *eps;
} cross_state;

static int cross_init(sl_ctx *cx, cross_state *cs, int m, int64_t n_src, int k, int base, const int32_t *cols,
                      const double *mu, const double *om, const double *al, const double *be,
                      const int32_t *ratio, const double *s2_init, const double *z)
{
    int c;
    cs->m = m; cs->n_src = n_src; cs->col = cols; cs->ratio = ratio;
    cs->mu = mu; cs->om = om; cs->al = al; cs->be = be; cs->z = z;
    cs->s2 = (double *) malloc(2 * ((size_t) m + 1) * sizeof(double));
    if (cs->s2 == NULL) return sl_fail(cx, SL_ENOMEM, "Bootstrap: kein Speicher");
    cs->eps = cs->s2 + m + 1;
    for (c = 0; c < m; c++) {
        if (cols[c] < 0 || cols[c] >= k || cols[c] == base) {
            free(cs->s2);
            return sl_fail(cx, SL_EARG, "interner Fehler: Spalte der Kopplung außerhalb 0 ... %d", k - 1);
        }
        /* seit 1.7.0: Varianzparameter und Startvarianz > 0 (bis 1.6.6 lief eine gekoppelte Reihe mit Startvarianz 0
           nach einer Randlösung der Schätzung ohne eigene Streuung) */
        if (!(om[c] > 0.0) || !(s2_init[c] > 0.0)) {
            free(cs->s2);
            return sl_fail(cx, SL_EARG, "interner Fehler: gekoppelte Reihe %d mit omega oder Startvarianz <= 0", c + 1);
        }
        cs->s2[c] = s2_init[c];
        cs->eps[c] = 0.0;
    }
    return SL_OK;
}

static void cross_step(cross_state *cs, double *out, int64_t n_out, int64_t t, double base_ret, int tstar)
{
    int c;
    for (c = 0; c < cs->m; c++) {
        /* seit 1.6.5: erster Tag mit der Startvarianz s2_init (bis 1.6.4 schon fortgeschrieben mit eps = 0) */
        double s2 = t == 0 ? cs->s2[c] : cs->om[c] + cs->al[c] * cs->eps[c] * cs->eps[c] + cs->be[c] * cs->s2[c], e, g;
        if (s2 < VFLOOR) s2 = VFLOOR;
        cs->s2[c] = s2;
        e = sqrt(s2) * cs->z[tstar + (size_t) cs->n_src * c];
        cs->eps[c] = e;
        g = 1.0 + cs->mu[c] + e;
        out[t + (size_t) n_out * cs->col[c]] = cs->ratio[c] ? base_ret * g : g;
    }
}

int sl_boot_garch(sl_ctx *cx, sl_rng *r, int64_t n_out, int base, int k, double mu, double omega,
                  double alpha, double beta, double gamma, double s2_init, int64_t n_src,
                  const double *z_base, int64_t nv, const int32_t *valid, int m, const int32_t *cross_cols,
                  int64_t n_cmu, const double *cmu, int64_t n_com, const double *com, int64_t n_cal, const double *cal,
                  int64_t n_cbe, const double *cbe, int64_t n_cratio, const int32_t *cratio, int64_t n_cs2,
                  const double *cs2, int64_t n_z_cross, const double *z_cross, int64_t cap_out, double *out,
                  int32_t *idx)
{
    static const char *fn = "sl_boot_garch";
    cross_state cs;
    double s2 = s2_init, eps = 0.0;
    int64_t t;
    int st;
    if (!(omega > 0)) return sl_fail(cx, SL_EARG, "omega muss > 0 sein");   /* seit 1.6.4 auch NaN */
    if (nv == 0) return sl_fail(cx, SL_EARG, "Keine gültigen Residuen");
    if (base < 0 || base >= k) return sl_fail(cx, SL_EARG, "interner Fehler: Basisreihe außerhalb 0 ... %d", k - 1);
    if (pruef_kopplung(cx, fn, m, n_src, n_cmu, n_com, n_cal, n_cbe, n_cratio, n_cs2, n_z_cross) != SL_OK ||
        pruef_matrix(cx, fn, "out", n_out, k, cap_out, 1) != SL_OK)
        return cx->status;
    if ((st = check_idx(cx, nv, valid, n_src, "valid")) != SL_OK) return st;
    /* seit 1.6.4: gezogene Residuen endlich (bis 1.6.3 rechnete der Kern mit NaN in z_base still weiter) */
    for (t = 0; t < nv; t++)
        if (!isfinite(z_base[valid[t] - 1])) return sl_fail(cx, SL_ENONFINITE, "z_base enthält nicht endliche Werte");
    if ((st = cross_init(cx, &cs, m, n_src, k, base, cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross)) != SL_OK) return st;
    for (t = 0; t < n_out; t++) {
        const double ind = (eps < 0.0) ? 1.0 : 0.0;
        double rb;
        int ts;
        /* seit 1.6.5: der erste Tag hat die Langfrist-Varianz s2_init; bis 1.6.4
         * rechnete schon er omega + beta s2_init mit eps = 0 (Varianz rund alpha zu niedrig) */
        if (t > 0) s2 = omega + (alpha + gamma * ind) * eps * eps + beta * s2;
        if (s2 < VFLOOR) s2 = VFLOOR;
        ts = valid[draw_int(r, nv)] - 1;
        eps = sqrt(s2) * z_base[ts];
        rb = 1.0 + mu + eps;
        out[t + (size_t) n_out * base] = rb;
        cross_step(&cs, out, n_out, t, rb, ts);
        idx[t] = ts + 1;
    }
    free(cs.s2);
    return SL_OK;
}

int sl_boot_ms_garch(sl_ctx *cx, sl_rng *r, int64_t n_out, int base, int k, int K, const double *mu,
                     int64_t n_omega, const double *omega, int64_t n_alpha, const double *alpha, int64_t n_beta,
                     const double *beta, int64_t n_gamma, const double *gamma, int64_t n_phi, const double *phi,
                     int64_t n_lambda, const double *lambda, int64_t n_trans, const double *trans, int64_t n_delta,
                     const double *delta, int64_t n_unc_var, const double *unc_var, int64_t n_stat_prob,
                     const double *stat_prob, int64_t n_h_start, const double *h_start, double vref,
                     int64_t n_pool_off, const int32_t *pool_off, int64_t n_pool_idx, const int32_t *pool_idx,
                     int64_t n_src, const double *z_base, int m, const int32_t *cross_cols,
                     int64_t n_cmu, const double *cmu, int64_t n_com, const double *com, int64_t n_cal,
                     const double *cal, int64_t n_cbe, const double *cbe, int64_t n_cratio, const int32_t *cratio,
                     int64_t n_cs2, const double *cs2, int64_t n_z_cross, const double *z_cross, int64_t cap_out,
                     double *out, int32_t *idx, int32_t *regime, int32_t *hoch)
{
    static const char *fn = "sl_boot_ms_garch";
    cross_state cs;
    double *pr, *h, *H0, V = 0.0, eps = 0.0, prev = 0.0;
    slc_sum vsum = 0.0;
    int64_t t;
    int i, j, st, rg, tvtp = 0;
    if (K < 1) return sl_fail(cx, SL_EARG, "Anzahl Regime muss >= 1 sein");
    if (base < 0 || base >= k) return sl_fail(cx, SL_EARG, "interner Fehler: Basisreihe außerhalb 0 ... %d", k - 1);
    /* Längen; pool_idx hat pool_off[K] Werte (die Grenzen selbst prüft der Kern unten) */
    if (slc_pruef_len(cx, fn, "omega", n_omega, K) != SL_OK || slc_pruef_len(cx, fn, "alpha", n_alpha, K) != SL_OK ||
        slc_pruef_len(cx, fn, "beta", n_beta, K) != SL_OK || slc_pruef_len(cx, fn, "gamma", n_gamma, K) != SL_OK ||
        slc_pruef_len(cx, fn, "phi", n_phi, K) != SL_OK || slc_pruef_len(cx, fn, "lambda", n_lambda, K) != SL_OK ||
        pruef_matrix(cx, fn, "trans", K, K, n_trans, 0) != SL_OK ||
        pruef_matrix(cx, fn, "delta", K, K, n_delta, 0) != SL_OK ||
        slc_pruef_len(cx, fn, "unc_var", n_unc_var, K) != SL_OK ||
        slc_pruef_len(cx, fn, "stat_prob", n_stat_prob, K) != SL_OK ||
        pruef_matrix(cx, fn, "h_start", h_start ? K : 0, K, n_h_start, 0) != SL_OK ||
        slc_pruef_len(cx, fn, "pool_off", n_pool_off, (int64_t) K + 1) != SL_OK ||
        slc_pruef_len(cx, fn, "pool_idx", n_pool_idx, pool_off[K]) != SL_OK ||
        pruef_kopplung(cx, fn, m, n_src, n_cmu, n_com, n_cal, n_cbe, n_cratio, n_cs2, n_z_cross) != SL_OK ||
        pruef_matrix(cx, fn, "out", n_out, k, cap_out, 1) != SL_OK)
        return cx->status;
    /* seit 1.6.4: Modellparameter ohne NaN (bis 1.6.3 zog der Kern dann still aus der letzten Marktphase) */
    if (!slc_all_finite((int64_t) K * K, trans)) return sl_fail(cx, SL_ENONFINITE, "Übergangsmatrix enthält nicht endliche Werte");
    if (!slc_all_finite((int64_t) K * K, delta)) return sl_fail(cx, SL_ENONFINITE, "delta enthält nicht endliche Werte");
    if (!slc_all_finite(K, stat_prob)) return sl_fail(cx, SL_ENONFINITE, "stat_prob enthält nicht endliche Werte");
    if (!slc_all_finite(K, omega)) return sl_fail(cx, SL_ENONFINITE, "omega enthält nicht endliche Werte");
    if (h_start != NULL) {
        if (!slc_all_finite((int64_t) K * K, h_start)) return sl_fail(cx, SL_ENONFINITE, "h_start enthält nicht endliche Werte");
        for (i = 0; i < K * K; i++) if (!(h_start[i] > 0)) return sl_fail(cx, SL_EARG, "h_start[%d] <= 0", i + 1);
    }
    for (i = 0; i < K; i++) {
        slc_sum rs = 0.0;
        for (j = 0; j < K; j++) rs += trans[i + K * j];
        if (fabs(rs - 1.0) > MSB_ZEILENSUMME_TOL) return sl_fail(cx, SL_EARG, "Zeile %d der Uebergangsmatrix summiert nicht auf 1", i + 1);
        if (!(unc_var[i] > 0)) return sl_fail(cx, SL_EARG, "unc_var[%d] <= 0", i + 1);
    }
    if (pool_off[0] != 0) return sl_fail(cx, SL_EARG, "interner Fehler: Grenzen der Regime-Pools");
    for (i = 0; i < K; i++) if (pool_off[i + 1] < pool_off[i]) return sl_fail(cx, SL_EARG, "interner Fehler: Grenzen der Regime-Pools");
    if ((st = check_idx(cx, pool_off[K], pool_idx, n_src, "pools")) != SL_OK) return st;
    if (pool_off[K] == 0) return sl_fail(cx, SL_EARG, "Keine Beobachtungen in den Regime-Pools");
    for (i = 0; i < K; i++) for (j = 0; j < K; j++) if (fabs(delta[i + K * j]) > MSB_TVTP_TOL) tvtp = 1;
    pr = (double *) malloc(((size_t) K * K + 2 * (size_t) K) * sizeof(double));
    if (pr == NULL) return sl_fail(cx, SL_ENOMEM, "Bootstrap: kein Speicher");
    h = pr + K; H0 = h + K;
    if ((st = cross_init(cx, &cs, m, n_src, k, base, cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross)) != SL_OK) {
        free(pr);
        return st;
    }
    /* seit 1.7.0: das geschätzte Modell (Haas, Mittnik, Paolella 2004) mit K parallelen Varianzpfaden, die alle mit
       demselben Schock fortgeschrieben werden; der Pfad des aktuellen Regimes bestimmt die Rendite. Seit 1.7.1 Start
       aus den Daten: h_k = h_start[Start-Regime + K k] (sl_bst_ms_info: Mittel der gefilterten Varianzpfade, gewichtet
       mit den geglätteten Wahrscheinlichkeiten des Start-Regimes); 1.7.0 im stationären Zustand des Modells
       (bei Persistenz nahe 1 beliebig groß), bis 1.6.6 ein einziger Varianzpfad mit Glättung 0,5/0,5 beim
       Regimewechsel und der Ein-Regime-Langfristvarianz. Ohne h_start (NULL, direkter Aufruf) der stationäre Zustand
       wie in 1.7.0: h_k = E[h_k | Start-Regime] (sl_msgarch_uncvar; ohne stationäre Lösung unc_var je Regime). */
    if (h_start != NULL) memcpy(H0, h_start, (size_t) K * K * sizeof(double));
    else if (!slc_msgarch_uncvar(K, trans, stat_prob, omega, alpha, beta, gamma, H0, &V))
        for (j = 0; j < K; j++) for (i = 0; i < K; i++) H0[j + (size_t) K * i] = unc_var[i];
    rg = draw_from(r, stat_prob, K);
    for (i = 0; i < K; i++) h[i] = H0[rg + (size_t) K * i];
    for (t = 0; t < n_out; t++) {
        double ind, sig, mm, ex, rb;
        int g, ts;
        if (t > 0) {
            const int old = rg;
            if (tvtp) {
                double x = h[old] / unc_var[old] - 1.0, mx = MSB_LOG_START;
                slc_sum se = 0.0;
                if (x > MSB_X_MAX) x = MSB_X_MAX;
                if (x < MSB_X_MIN) x = MSB_X_MIN;
                for (j = 0; j < K; j++) {
                    const double b = trans[old + K * j] > MSB_TRANS_MIN ? trans[old + K * j] : MSB_TRANS_MIN;
                    pr[j] = sl_log(b) + delta[old + K * j] * x;
                    if (pr[j] > mx) mx = pr[j];
                }
                for (j = 0; j < K; j++) { pr[j] = sl_exp(pr[j] - mx); se += pr[j]; }
                for (j = 0; j < K; j++) pr[j] /= se;
            } else {
                for (j = 0; j < K; j++) pr[j] = trans[old + K * j];
            }
            rg = draw_from(r, pr, K);
            ind = (eps < 0.0) ? 1.0 : 0.0;
            for (i = 0; i < K; i++) {
                h[i] = omega[i] + (alpha[i] + gamma[i] * ind) * eps * eps + beta[i] * h[i];
                if (h[i] < VFLOOR) h[i] = VFLOOR;
            }
        }
        sig = sqrt(h[rg] < VFLOOR ? VFLOOR : h[rg]);
        vsum += h[rg] < VFLOOR ? VFLOOR : h[rg];
        g = rg;
        if (pool_off[g + 1] == pool_off[g]) for (i = 0; i < K; i++) if (pool_off[i + 1] > pool_off[i]) { g = i; break; }
        ts = pool_idx[pool_off[g] + draw_int(r, pool_off[g + 1] - pool_off[g])] - 1;
        eps = sig * z_base[ts];
        mm = mu[rg] + phi[rg] * prev + lambda[rg] * sig;
        ex = mm + eps;
        rb = 1.0 + ex;
        out[t + (size_t) n_out * base] = rb;
        prev = ex;
        cross_step(&cs, out, n_out, t, rb, ts);
        idx[t] = ts + 1;
        regime[t] = rg + 1;
    }
    /* mittlere Varianz des Pfads über dem MSB_VOL_FAKTOR^2-Fachen der Stichprobenvarianz (vref <= 0 oder fehlend: aus) */
    *hoch = (vref > 0 && n_out > 0 && (double) vsum / n_out > (MSB_VOL_FAKTOR * MSB_VOL_FAKTOR) * vref) ? 1 : 0;
    free(pr); free(cs.s2);
    return SL_OK;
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
