/* core/cabi_por.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich POR (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_por_research.h"

/* ---- slk_por_research.h ---- */

SIMLEV_C_EXPORT int simlev_c_proj_box_simplex(const double* v, const double* lo, const double* hi, int64_t n,
                                              double* out) {
    return cabi::run([&] { simlev::proj_box_simplex(v, lo, hi, (int) n, out); });
}

SIMLEV_C_EXPORT int simlev_c_qp_box_simplex(const double* Q, int64_t nr, int64_t nc, const double* c, int64_t nc_c,
                                            const double* lo, int64_t nlo, const double* hi, int64_t nhi,
                                            const double* w0, int64_t nw0, double L, int64_t maxit, double tol,
                                            double* out) {
    return cabi::run([&] {
        cabi::Vec w = simlev::qp_box_simplex(cabi::mat(Q, (int) nr, (int) nc), cabi::vec(c, nc_c), cabi::vec(lo, nlo),
                                             cabi::vec(hi, nhi), cabi::vec(w0, nw0), L, (int) maxit, tol);
        cabi::put(out, nc, w.ptr, w.len, "qp_box_simplex", "w");
    });
}

/* Gewichte von .opt_core (seit 1.7.0; slk_por_research.h opt_weights): R T x N, S N x N, mu und budget N oder NULL,
 * par 7 (ppy, method, risk_free, risk_aversion, alpha, coarse, regel) -> w N, warn 8 (Zaehler), ci 2 (code, info); cx:
 * Text bei Code 4. Unpassende Argumente: Code 5 (BADCALL). */
SIMLEV_C_EXPORT int simlev_c_opt_weights(const double* R, int64_t T, int64_t N, const double* S, const double* mu,
                                         const double* lo, const double* hi, const double* budget, const double* par,
                                         double* w, double* warn, int32_t* ci, sl_ctx* cx) {
    return cabi::run([&] {
        int64_t nw[8];
        int code = 0, info = 0;
        if (N < 1 || N > INT_MAX ||
            !simlev::opt_weights(T, (int) N, R, S, par[0], mu, (int) par[1], lo, hi, par[2], par[3], budget, par[4],
                                 (int) par[5], (int) par[6], w, &code, nw, &info, cx))
            cabi::badcall("opt_weights: Argumente passen nicht");
        for (int i = 0; i < 8; ++i) warn[i] = (double) nw[i];
        ci[0] = code; ci[1] = info;
    });
}

/* Effizienzgrenze (seit 1.7.0; slk_por_research.h frontier): R T x N, S N x N, lo, hi N, par 3 (ppy, n, risk_free) ->
 * W n x N, ret, vol, sharpe, keep (0/1) je n, m, avol je N, info 2 (nneg, code); cx: Text bei Code 4. */
SIMLEV_C_EXPORT int simlev_c_frontier(const double* R, int64_t T, int64_t N, const double* S, const double* lo,
                                      const double* hi, const double* par, double* W, double* ret, double* vol, double* sh,
                                      int32_t* keep, double* m, double* avol, double* info, sl_ctx* cx) {
    return cabi::run([&] {
        if (N < 1 || N > INT_MAX || !(par[1] >= 0) || par[1] > INT_MAX) cabi::badcall("frontier: Argumente passen nicht");
        const int64_t n = (int64_t) par[1];
        std::vector<unsigned char> kp((size_t) n);
        int64_t nneg = 0;
        int code = 0;
        if (!simlev::frontier(T, (int) N, R, S, par[0], lo, hi, n, par[2], W, ret, vol, sh, kp.data(), m, avol, &nneg, &code, cx))
            cabi::badcall("frontier: Argumente passen nicht");
        for (int64_t k = 0; k < n; ++k) keep[k] = kp[k];
        info[0] = (double) nneg; info[1] = code;
    });
}

SIMLEV_C_EXPORT int simlev_c_min_cvar_core(const double* R, int64_t T, int64_t N, double alpha, const double* lo,
                                           int64_t nlo, const double* hi, int64_t nhi, const double* w0, int64_t nw0,
                                           double zeta0, const double* sc, int64_t nsc, int64_t maxit, double* out) {
    return cabi::run([&] {
        cabi::Vec x = simlev::min_cvar_core(cabi::mat(R, (int) T, (int) N), alpha, cabi::vec(lo, nlo),
                                            cabi::vec(hi, nhi), cabi::vec(w0, nw0), zeta0, cabi::vec(sc, nsc),
                                            (int) maxit);
        cabi::put(out, N + 1, x.ptr, x.len, "min_cvar_core", "x");   // seit 1.6.5: N Gewichte + Grenzmerker
    });
}
