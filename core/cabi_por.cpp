/* core/cabi_por.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich POR (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_por_research.h"

/* ---- slk_por_research.h ---- */

/* Projektion: v und out je n, lo (nlo), hi (nhi); Längen hinter dem Feld, nlo = nhi = n geprüft im Kern */
SIMLEV_C_EXPORT int simlev_c_proj_box_simplex(const double* v, const double* lo, int64_t nlo, const double* hi,
                                              int64_t nhi, int64_t n, double* out) {
    return cabi::run([&] {
        if (n < 0 || n > INT_MAX) cabi::badcall("proj_box_simplex: Abmessungen passen nicht");
        simlev::proj_box_simplex(v, nlo, lo, nhi, hi, (int) n, out);
    });
}

SIMLEV_C_EXPORT int simlev_c_qp_box_simplex(const double* Q, int64_t nr, int64_t nc, const double* c, int64_t nc_c,
                                            const double* lo, int64_t nlo, const double* hi, int64_t nhi,
                                            const double* w0, int64_t nw0, double L, int64_t maxit, double tol,
                                            double* out) {
    return cabi::run([&] {
        if (nr < 0 || nc < 0 || nc > INT_MAX) cabi::badcall("qp_box_simplex: Abmessungen passen nicht");
        simlev::por_bereich_("qp_box_simplex", "maxit", (double) maxit, maxit >= INT_MIN && maxit <= INT_MAX,
                             "[-2147483648, 2147483647]");
        cabi::Vec w = simlev::qp_box_simplex(cabi::mat(Q, nr, (int) nc), cabi::vec(c, nc_c), cabi::vec(lo, nlo),
                                             cabi::vec(hi, nhi), cabi::vec(w0, nw0), L, (int) maxit, tol);
        cabi::put(out, nc, w.ptr, w.len, "qp_box_simplex", "w");
    });
}

/* Gewichte von .opt_core (seit 1.7.0; slk_por_research.h opt_weights): R T x N, S N x N, mu und budget N oder NULL,
 * par 7 (ppy, method, risk_free, risk_aversion, alpha, coarse, regel) -> w N, warn 8 (Zaehler), ci 2 (code, info); cx:
 * Text bei Code 4. Unpassende Argumente: Code 5 (BADCALL). Längen hinter dem Feld: n_R (T N), n_S (N N), n_mu und
 * n_budget (N bzw. 0 bei NULL), n_lo, n_hi (N), n_par (7), cap_warn (mindestens 8), cap_ci (mindestens 2); method
 * (par[1], 1..10), coarse (par[5], 0/1) und regel (par[6], 0/1) ganzzahlig; geprüft im Kern */
SIMLEV_C_EXPORT int simlev_c_opt_weights(const double* R, int64_t n_R, int64_t T, int64_t N, const double* S,
                                         int64_t n_S, const double* mu, int64_t n_mu, const double* lo, int64_t n_lo,
                                         const double* hi, int64_t n_hi, const double* budget, int64_t n_budget,
                                         const double* par, int64_t n_par, double* w, double* warn, int64_t cap_warn,
                                         int32_t* ci, int64_t cap_ci, sl_ctx* cx) {
    return cabi::run([&] {
        int64_t nw[8];
        int code = 0, info = 0;
        static const char* fn = "opt_weights";
        simlev::por_len_(fn, "par", n_par, 7);
        simlev::por_cap_(fn, "warn", cap_warn, 8);
        simlev::por_cap_(fn, "ci", cap_ci, 2);
        const int method = simlev::por_par_int_(fn, "par[1]", par[1], 1, 10);
        const int coarse = simlev::por_par_int_(fn, "par[5]", par[5], 0, 1);
        const int regel = simlev::por_par_int_(fn, "par[6]", par[6], 0, 1);
        if (N < 1 || N > INT_MAX ||
            !simlev::opt_weights(T, (int) N, n_R, R, n_S, S, par[0], n_mu, mu, method, n_lo, lo, n_hi, hi, par[2],
                                 par[3], n_budget, budget, par[4], coarse, regel, w, &code, 8, nw, &info, cx))
            cabi::badcall("opt_weights: Argumente passen nicht");
        for (int i = 0; i < 8; ++i) warn[i] = (double) nw[i];
        ci[0] = code; ci[1] = info;
    });
}

/* Effizienzgrenze (seit 1.7.0; slk_por_research.h frontier): R T x N, S N x N, lo, hi N, par 3 (ppy, n, risk_free) ->
 * W n x N, ret, vol, sharpe, keep (0/1) je n, m, avol je N, info 2 (nneg, code); cx: Text bei Code 4. Längen hinter dem
 * Feld: n_R (T N), n_S (N N), n_lo, n_hi (N), n_par (3), cap_W (mindestens n N), cap_info (mindestens 2); geprüft im
 * Kern */
SIMLEV_C_EXPORT int simlev_c_frontier(const double* R, int64_t n_R, int64_t T, int64_t N, const double* S, int64_t n_S,
                                      const double* lo, int64_t n_lo, const double* hi, int64_t n_hi, const double* par,
                                      int64_t n_par, double* W, int64_t cap_W, double* ret, double* vol, double* sh,
                                      int32_t* keep, double* m, double* avol, double* info, int64_t cap_info,
                                      sl_ctx* cx) {
    return cabi::run([&] {
        simlev::por_len_("frontier", "par", n_par, 3);
        simlev::por_cap_("frontier", "info", cap_info, 2);
        if (N < 1 || N > INT_MAX || !(par[1] >= 0) || par[1] > 9007199254740992.0)
            cabi::badcall("frontier: Argumente passen nicht");
        const int64_t n = (int64_t) par[1];
        std::vector<unsigned char> kp((size_t) n);
        int64_t nneg = 0;
        int code = 0;
        if (!simlev::frontier(T, (int) N, n_R, R, n_S, S, par[0], n_lo, lo, n_hi, hi, n, par[2], cap_W, W, ret, vol, sh,
                              kp.data(), m, avol, &nneg, &code, cx))
            cabi::badcall("frontier: Argumente passen nicht");
        for (int64_t k = 0; k < n; ++k) keep[k] = kp[k];
        info[0] = (double) nneg; info[1] = code;
    });
}

/* minimaler CVaR: R T x N (n_R), lo, hi, w0 je N, sc (nsc) -> out (cap_out mindestens N + 1); Längen hinter dem
 * Feld, geprüft im Kern. N höchstens 2^31 - 1: Spaltenzahl der Host-Sicht cabi::mat (int; Zeilen T als int64_t) */
SIMLEV_C_EXPORT int simlev_c_min_cvar_core(const double* R, int64_t n_R, int64_t T, int64_t N, double alpha,
                                           const double* lo, int64_t nlo, const double* hi, int64_t nhi,
                                           const double* w0, int64_t nw0, double zeta0, const double* sc, int64_t nsc,
                                           int64_t maxit, double* out, int64_t cap_out) {
    return cabi::run([&] {
        if (T < 0 || N < 0 || N > INT_MAX) cabi::badcall("min_cvar_core: Abmessungen passen nicht");
        simlev::por_len_("min_cvar_core", "R", n_R, T * N);
        simlev::por_cap_("min_cvar_core", "out", cap_out, N + 1);
        simlev::por_bereich_("min_cvar_core", "maxit", (double) maxit, maxit >= INT_MIN && maxit <= INT_MAX,
                             "[-2147483648, 2147483647]");
        cabi::Vec x = simlev::min_cvar_core(cabi::mat(R, T, (int) N), alpha, cabi::vec(lo, nlo),
                                            cabi::vec(hi, nhi), cabi::vec(w0, nw0), zeta0, cabi::vec(sc, nsc),
                                            (int) maxit);
        cabi::put(out, N + 1, x.ptr, x.len, "min_cvar_core", "x");   // seit 1.6.5: N Gewichte + Grenzmerker
    });
}
