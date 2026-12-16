/* core/cabi_abh.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich ABH (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_por_research.h"

/* *optimal: -1 ohne Ergebnis (p = 0), sonst 0/1; out mit p Werten */
SIMLEV_C_EXPORT int simlev_c_quantile_reg_core(const double* y, int64_t ny, const double* X, int64_t n, int64_t p,
                                               double tau, const double* b0, int64_t nb0, double sc, double tol,
                                               int64_t maxit, double* out, int* optimal) {
    return cabi::run([&] {
        cabi::Vec b = simlev::quantile_reg_core(cabi::vec(y, ny), cabi::mat(X, (int) n, (int) p), tau, cabi::vec(b0, nb0),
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
 * B -> se, lo, hi (je p x nq), *n_failed. */
SIMLEV_C_EXPORT int simlev_c_tail_reg_boot(sl_rng* rs, const double* y, const double* X1, int64_t n, int64_t p,
                                           const double* tau, int64_t nq, const double* est, double block, int64_t B,
                                           double* se, double* lo, double* hi, int64_t* n_failed, sl_ctx* cx) {
    return cabi::run([&] {
        if (!simlev::tail_reg_boot(n, p, y, X1, nq, tau, est, block, B, rs, se, lo, hi, n_failed, cx))
            cabi::badcall("tail_reg_boot: Argumente passen nicht");
    });
}

/* tail_covar, Bootstrap (seit 1.7.0; covar_boot): Zustand rs, ys (n), Xa (n x na), M (n x m), q, block, B -> out (7 je
 * Anlage). */
SIMLEV_C_EXPORT int simlev_c_tail_covar_boot(sl_rng* rs, const double* ys, const double* Xa, int64_t n, int64_t na,
                                             const double* M, int64_t m, double q, double block, int64_t B, double* out,
                                             sl_ctx* cx) {
    return cabi::run([&] {
        if (!simlev::covar_boot(n, na, m, ys, Xa, M, q, block, B, rs, out, cx))
            cabi::badcall("tail_covar_boot: Argumente passen nicht");
    });
}

SIMLEV_C_EXPORT int simlev_c_kendall_tau_core(const double* x, const double* y, int64_t n, double* out) {
    return cabi::run([&] { *out = simlev::kendall_tau_core(cabi::vec(x, n), cabi::vec(y, n)); });
}
