/* core/cabi_ind.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich IND (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_ind_core.h"
#include "slk_ind_research.h"

/* Eine Methode: X (m x k, spaltenweise), trading (m x k, 0/1) oder NULL, day (m) oder NULL, par (n_par, NaN = nicht
 * gesetzt) -> out (m x n_out), info (4: Anlauf, laengster Abschnitt, ppy, seit 1.6.6 Zeilen
 * ohne Schwankung). Laengen hinter dem Feld: n_X (m x k), n_trading (m x k), n_day (m), je NULL: 0; cap_out
 * (mindestens m x n_out), cap_info (mindestens 4); geprueft im Kern */
SIMLEV_C_EXPORT int simlev_c_indicator(int fam, int method, const double* X, int64_t n_X, int64_t m, int k,
                                       const int32_t* trading, int64_t n_trading, const double* day, int64_t n_day,
                                       const double* par, int n_par, double* out, int64_t cap_out, int n_out,
                                       double* info, int64_t cap_info) {
    return cabi::run([&] {
        if (m < 0 || k < 1 || n_par < 0 || n_out < 1) cabi::badcall("indicator: Abmessungen passen nicht");
        simlev::ind::Call c;
        c.fam = fam; c.method = method;
        c.n_X = n_X; c.X = X; c.m = m; c.k = k;
        c.n_trading = n_trading; c.trading = trading; c.n_day = n_day; c.day = day;
        c.par = par; c.n_par = n_par;
        c.cap_out = cap_out; c.out = out; c.n_out = n_out;
        c.cap_info = cap_info; c.info = info;
        simlev::ind::run(c);
    });
}

/* Seit 1.7.0 (slk_ind_signal.h): Signale von signal_volatility. x (n), handel (n, 0/1) oder NULL (alle Zeilen), nwin,
 * ppy (NaN: Standard der Vektorform), threshold, band, lag, tol (Gleichstandsregel 1, bis 1.6.6 0) -> buy, sell (n, 0/1),
 * nfehl (1; Zahl der fehlenden Renditen, oder NULL). Laenge hinter dem Feld: n_handel (n, NULL: 0); geprueft im Kern */
SIMLEV_C_EXPORT int simlev_c_sig_cond(const double* x, int64_t n, const int32_t* handel, int64_t n_handel, int nwin,
                                      double ppy, double threshold, double band, int64_t lag, double tol, int32_t* buy,
                                      int32_t* sell, int64_t* nfehl) {
    return cabi::run([&] {
        if (n < 0) cabi::badcall("sig_cond: Laenge negativ");
        simlev::ind::sig_volatility(x, n, n_handel, handel, nwin, ppy, threshold, band, lag, tol, buy, sell, nfehl);
    });
}

/* Seit 1.7.0 (slk_ind_signal.h): Schwankung einer Anlage fuer tactical_rotation(weighting = "inverse_vol"). x (n),
 * handel (n, 0/1; Maske mit Regel positiv) oder NULL, nwin -> vol (n), neg (1: Zahl der Kurse < 0). Laenge hinter dem
 * Feld: n_handel (n, NULL: 0); geprueft im Kern */
SIMLEV_C_EXPORT int simlev_c_ind_rotvol(const double* x, int64_t n, const int32_t* handel, int64_t n_handel, int nwin,
                                        double* vol, int64_t* neg) {
    return cabi::run([&] {
        if (n < 0) cabi::badcall("ind_rotvol: Laenge negativ");
        simlev::ind::rot_vol(x, n, n_handel, handel, nwin, vol, neg);
    });
}

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_ind_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Langfristige Varianz (op 11, .sa_lrv): x = (a, b) je n Werte, L (Lag, ohne Pruefung) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_ind_sa_lrv(const double* x, int64_t n_x, double n, double L, double* out, int64_t cap_out) {
    const double par[2] = {n, L};
    return cabi::rv_run("ind_sa_lrv", 11, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_11(n_x, x, 2, par, cap_out, out, nullptr); });
}

/* Newey-West-Kovarianz (op 12, .hac_cov): x = Y (T x k), lag (NaN = Standard) -> out k k + 1 (zuletzt 1 = trunc(lag) >=
 * T) */
SIMLEV_C_EXPORT int simlev_c_ind_hac_cov(const double* x, int64_t n_x, double T, double k, double lag, double* out,
                                         int64_t cap_out) {
    const double par[3] = {T, k, lag};
    return cabi::rv_run("ind_hac_cov", 12, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_12(n_x, x, 3, par, cap_out, out, nullptr); });
}

/* Spalten ohne Schwankung (op 66): x = X (n x d), kurse 0 Werte (Renditen) / 1 Kurse -> out d (1 = ohne Schwankung) */
SIMLEV_C_EXPORT int simlev_c_ind_flach(const double* x, int64_t n_x, double n, double d, double kurse, double* out,
                                       int64_t cap_out) {
    const double par[3] = {n, d, kurse};
    return cabi::rv_run("ind_flach", 66, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_66(n_x, x, 3, par, cap_out, out, nullptr); });
}

/* Klassen von cut(seq_len(T), k) (op 58 Art 11): T, k -> out T + 1 (zuletzt 1 = cut scheitert) */
SIMLEV_C_EXPORT int simlev_c_ind_cut_seq(double T, double k, double* out, int64_t cap_out) {
    const double par[3] = {11, T, k};
    return cabi::rv_run("ind_cut_seq", 58, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_dep_11(0, nullptr, 3, par, cap_out, out); });
}

/* min(x) bzw. max(x) wie R (op 58 Art 13): is_max 0 min / 1 max -> out 1 */
SIMLEV_C_EXPORT int simlev_c_ind_rminmax(const double* x, int64_t n_x, double is_max, double* out, int64_t cap_out) {
    const double par[2] = {13, is_max};
    return cabi::rv_run("ind_rminmax", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_13(n_x, x, 2, par, cap_out, out); });
}

/* Bereiche wie cutb() von signal_analysis (op 60 Art 1): x = (Signal (n), Grenzen (nb)), k Klassen -> out 3 + 2 n + nb
 * */
SIMLEV_C_EXPORT int simlev_c_ind_cutb(const double* x, int64_t n_x, double n, double k, double nb, double* out,
                                      int64_t cap_out) {
    const double par[4] = {1, n, k, nb};
    return cabi::rv_run("ind_cutb", 60, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_optat_1(n_x, x, 4, par, cap_out, out); });
}

/* EMA der Signale (op 62 Art 0): x = v, n, wie_ema 0 .sig_ema / 1 .ema -> out nx */
SIMLEV_C_EXPORT int simlev_c_ind_sig_ema(const double* x, int64_t n_x, double n, double wie_ema, double* out,
                                         int64_t cap_out) {
    const double par[3] = {0, n, wie_ema};
    return cabi::rv_run("ind_sig_ema", 62, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_tsp_0(n_x, x, 3, par, cap_out, out); });
}
