/* core/cabi_abh.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich ABH (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_por_research.h"

/* *optimal: -1 ohne Ergebnis (p = 0), sonst 0/1; out mit p Werten. Längen hinter dem Feld: ny = n, n_X = n p,
 * nb0 = p; geprüft im Kern. n geht als int64_t an die Host-Sicht (cabi::mat), p (Spalten) und maxit als int: vorher
 * Bereichsprüfung */
SIMLEV_C_EXPORT int simlev_c_quantile_reg_core(const double* y, int64_t ny, const double* X, int64_t n_X, int64_t n,
                                               int64_t p, double tau, const double* b0, int64_t nb0, double sc,
                                               double tol, int64_t maxit, double* out, int* optimal) {
    return cabi::run([&] {
        simlev::abh_len_("quantile_reg_core", "X", n_X, simlev::abh_prod_("quantile_reg_core", "X", n, p));
        simlev::abh_bereich_("quantile_reg_core", "p", (double) p, p <= INT_MAX, "[0, 2147483647]");
        simlev::abh_bereich_("quantile_reg_core", "maxit", (double) maxit, maxit >= INT_MIN && maxit <= INT_MAX,
                             "[-2147483648, 2147483647]");
        cabi::Vec b = simlev::quantile_reg_core(cabi::vec(y, ny), cabi::mat(X, n, (int) p), tau, cabi::vec(b0, nb0),
                                                sc, tol, (int) maxit);
        if (!cabi::alloc().has_flag) {
            *optimal = -1;
            return;
        }
        cabi::put(out, p, b.ptr, b.len, "quantile_reg_core", "beta");
        *optimal = cabi::alloc().flag ? 1 : 0;
    });
}

/* tail_regression, Bootstrap (seit 1.7.0; tail_reg_boot): Zustand rs, y (n), X1 (n x p), tau (nq), est (p x nq), block,
 * B -> se, lo, hi (je p x nq), *n_failed. Längen hinter dem Feld: n_X1 (n p), n_est (p nq), cap_se, cap_lo, cap_hi
 * (mindestens p nq); geprüft im Kern */
SIMLEV_C_EXPORT int simlev_c_tail_reg_boot(sl_rng* rs, const double* y, const double* X1, int64_t n_X1, int64_t n,
                                           int64_t p, const double* tau, int64_t nq, const double* est, int64_t n_est,
                                           double block, int64_t B, double* se, int64_t cap_se, double* lo,
                                           int64_t cap_lo, double* hi, int64_t cap_hi, int64_t* n_failed, sl_ctx* cx) {
    return cabi::run([&] {
        if (!simlev::tail_reg_boot(n, p, y, n_X1, X1, nq, tau, n_est, est, block, B, rs, cap_se, se, cap_lo, lo, cap_hi,
                                   hi, n_failed, cx))
            cabi::badcall("tail_reg_boot: Argumente passen nicht");
    });
}

/* tail_covar, Bootstrap (seit 1.7.0; covar_boot): Zustand rs, ys (n), Xa (n x na), M (n x m), q, block, B -> out (7 je
 * Anlage). Längen hinter dem Feld: n_Xa (n na), n_M (n m), cap_out (mindestens 7 na); geprüft im Kern */
SIMLEV_C_EXPORT int simlev_c_tail_covar_boot(sl_rng* rs, const double* ys, const double* Xa, int64_t n_Xa, int64_t n,
                                             int64_t na, const double* M, int64_t n_M, int64_t m, double q,
                                             double block, int64_t B, double* out, int64_t cap_out, sl_ctx* cx) {
    return cabi::run([&] {
        if (!simlev::covar_boot(n, na, m, ys, n_Xa, Xa, n_M, M, q, block, B, rs, cap_out, out, cx))
            cabi::badcall("tail_covar_boot: Argumente passen nicht");
    });
}

/* Kendalls tau-b: x (n), y (ny); Länge hinter dem Feld, ny = n geprüft im Kern */
SIMLEV_C_EXPORT int simlev_c_kendall_tau_core(const double* x, int64_t n, const double* y, int64_t ny, double* out) {
    return cabi::run([&] { *out = simlev::kendall_tau_core(cabi::vec(x, n), cabi::vec(y, ny)); });
}

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit
 * benannten Argumenten (Kern in core/slk_abh_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem
 * Feld: n_x, cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* .qr_scale (op 23): x = X (n x p, spaltenweise), intercept 0/1 -> out n p + 2 p (Z, m, s; qr_scale_p) */
SIMLEV_C_EXPORT int simlev_c_abh_qr_scale(const double* x, int64_t n_x, double n, double p, double intercept,
                                          double* out, int64_t cap_out) {
    const double par[3] = {n, p, intercept};
    return cabi::rv_run("abh_qr_scale", 23, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_23(n_x, x, 3, par, cap_out, out, nullptr); });
}

/* .qr_unscale (op 24): x = (g, m, s) je p, intercept 0/1 -> out p (qr_unscale_p) */
SIMLEV_C_EXPORT int simlev_c_abh_qr_unscale(const double* x, int64_t n_x, double p, double intercept, double* out,
                                            int64_t cap_out) {
    const double par[2] = {p, intercept};
    return cabi::rv_run("abh_qr_unscale", 24, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_24(n_x, x, 2, par, cap_out, out, nullptr); });
}

/* Rollierende Korrelation von dependence_analysis (op 48): x = X (n x d), Fenster w, regel 0/1 -> out n d (d - 1) / 2 +
 * 1 (je Paar die Reihe, zuletzt die Zahl der Fenster ohne Schwankung; rv_dep_rollcor) */
SIMLEV_C_EXPORT int simlev_c_abh_dep_rollcor(const double* x, int64_t n_x, double n, double d, double w,
                                             double regel, double* out, int64_t cap_out) {
    const double par[4] = {n, d, w, regel};
    return cabi::rv_run("abh_dep_rollcor", 48, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_48(n_x, x, 4, par, cap_out, out, nullptr); });
}

/* Pruefung auf Schwankung und Blocklaenge von dependence_analysis (op 49): x = X (n x d), regel 0 -> out d + 1 (Merker
 * je Spalte, Blocklaenge; rv_dep_block) */
SIMLEV_C_EXPORT int simlev_c_abh_dep_block(const double* x, int64_t n_x, double n, double d, double regel,
                                           double* out, int64_t cap_out) {
    const double par[3] = {n, d, regel};
    return cabi::rv_run("abh_dep_block", 49, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_49(n_x, x, 3, par, cap_out, out, nullptr); });
}

/* tail_covar (op 50): x = (ys (n), Xa (n x na), M (n x m)), Quantil q, B 0 -> out na (8 + 3 n) (rv_tail_covar) */
SIMLEV_C_EXPORT int simlev_c_abh_tail_covar(const double* x, int64_t n_x, double n, double na, double m, double q,
                                            double B, double* out, int64_t cap_out) {
    const double par[5] = {n, na, m, q, B};
    return cabi::rv_run("abh_tail_covar", 50, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_50(n_x, x, 5, par, cap_out, out, nullptr); });
}

/* .pobs (op 58 Art 0): rank(x, "average") / (n + 1), NA zuletzt -> out nx */
SIMLEV_C_EXPORT int simlev_c_abh_pobs(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {0};
    return cabi::rv_run("abh_pobs", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_0(n_x, x, 1, par, cap_out, out); });
}

/* Vergleich mit einer Schwelle (op 58 Art 1): s, below 0 (x >= s) / 1 (x < s) -> out nx (1, 0, NA) */
SIMLEV_C_EXPORT int simlev_c_abh_threshold(const double* x, int64_t n_x, double s, double below, double* out,
                                           int64_t cap_out) {
    const double par[3] = {1, s, below};
    return cabi::rv_run("abh_threshold", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_1(n_x, x, 3, par, cap_out, out); });
}

/* cut(x, breaks) als Code (op 58 Art 2): x = (Werte (n), Grenzen (nb)), right 0/1, include_lowest 0/1 -> out n (Code 0
 * = NA) */
SIMLEV_C_EXPORT int simlev_c_abh_cut_code(const double* x, int64_t n_x, double n, double nb, double right,
                                          double include_lowest, double* out, int64_t cap_out) {
    const double par[5] = {2, n, nb, right, include_lowest};
    return cabi::rv_run("abh_cut_code", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_2(n_x, x, 5, par, cap_out, out); });
}

/* Zeilen je Klasse 1..nl (op 58 Art 3, Code 0 = NA zaehlt nicht) -> out nl */
SIMLEV_C_EXPORT int simlev_c_abh_class_rows(const double* x, int64_t n_x, double nl, double* out, int64_t cap_out) {
    const double par[2] = {3, nl};
    return cabi::rv_run("abh_class_rows", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_3(n_x, x, 2, par, cap_out, out); });
}

/* max(sd(y), 1e-12) wie R (op 58 Art 4) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_abh_qr_sd(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {4};
    return cabi::rv_run("abh_qr_sd", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_4(n_x, x, 1, par, cap_out, out); });
}

/* min(max(2, Blocklaenge von |y - mean(y)|), n / 10) (op 58 Art 5) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_abh_tail_block(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {5};
    return cabi::rv_run("abh_tail_block", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_5(n_x, x, 1, par, cap_out, out); });
}

/* log(M) bzw. diff(log(M)) je Spalte (op 58 Art 6): x = M (nr x nc), diff 0/1 -> out nr nc bzw. (nr - 1) nc */
SIMLEV_C_EXPORT int simlev_c_abh_log_diff(const double* x, int64_t n_x, double nr, double nc, double diff,
                                          double* out, int64_t cap_out) {
    const double par[4] = {6, nr, nc, diff};
    return cabi::rv_run("abh_log_diff", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_6(n_x, x, 4, par, cap_out, out); });
}

/* Vine (op 58 Art 8): x = (loglik (ne), Parameterzahl (ne)), n Beobachtungen -> out 4 (loglik, Parameter, AIC, BIC) */
SIMLEV_C_EXPORT int simlev_c_abh_vine_ic(const double* x, int64_t n_x, double ne, double n, double* out,
                                         int64_t cap_out) {
    const double par[3] = {8, ne, n};
    return cabi::rv_run("abh_vine_ic", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_8(n_x, x, 3, par, cap_out, out); });
}

/* copula_fit criterion bic_aic (op 58 Art 14): x = (AIC (m), BIC (m)) -> out m + 1 (1 Unabhaengigkeit, dann order(AIC))
 * */
SIMLEV_C_EXPORT int simlev_c_abh_bic_aic_order(const double* x, int64_t n_x, double m, double* out, int64_t cap_out) {
    const double par[2] = {14, m};
    return cabi::rv_run("abh_bic_aic_order", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_14(n_x, x, 2, par, cap_out, out); });
}

/* Renditen in Prozent 100 * expm1(x) (op 63 Art 5) -> out nx */
SIMLEV_C_EXPORT int simlev_c_abh_pct_returns(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {5};
    return cabi::rv_run("abh_pct_returns", 63, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_bcsc_5(n_x, x, 1, par, cap_out, out); });
}

/* gleiche Gewichte 1 / n (op 63 Art 7) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_abh_equal_w(double n, double* out, int64_t cap_out) {
    const double par[2] = {7, n};
    return cabi::rv_run("abh_equal_w", 63, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_bcsc_7(0, nullptr, 2, par, cap_out, out); });
}

/* Korrelation aus Kendalls tau sin(pi x / 2) (op 63 Art 8) -> out nx */
SIMLEV_C_EXPORT int simlev_c_abh_tau_cor(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {8};
    return cabi::rv_run("abh_tau_cor", 63, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_bcsc_8(n_x, x, 1, par, cap_out, out); });
}
