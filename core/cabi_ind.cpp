/* core/cabi_ind.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich IND (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_ind_core.h"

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
