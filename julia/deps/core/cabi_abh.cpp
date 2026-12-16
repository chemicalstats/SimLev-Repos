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
