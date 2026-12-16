/* r/src/b_reg.cpp -- .Call-Hüllen des Bereichs REG (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_por_research.h"
#include <vector>
#include <cstring>

// ---------------------------------------------------------------------------
// .Call-Huellen (registriert in init.cpp; R-Seite in R/reg_cores.R)
// ---------------------------------------------------------------------------

// Baum-Welch-EM (simlev::hmm_em): X (Tn x d), k, mu (k x d), S (d x d x k als Vektor), A (k x k), Zahl der
// Iterationen, tol, ridge (d x d) -> NULL bei Fehler, sonst list(mu, S, A, p0, ll, filtered, smoothed, lB, iter)
extern "C" SEXP C_hmm_em_core(SEXP s_X, SEXP s_k, SEXP s_mu, SEXP s_S, SEXP s_A, SEXP s_n, SEXP s_tol, SEXP s_ridge) {
  return sl::call([&]() -> SEXP {
    sl::NumMat X = sl::num_mat(s_X);
    const int64_t Tn = X.nrow();
    const int d = X.ncol(), k = sl::as_int(s_k);
    sl::NumVec mu0 = sl::num_vec(s_mu), S0 = sl::num_vec(s_S), A0 = sl::num_vec(s_A), ridge = sl::num_vec(s_ridge);
    if (k < 1 || Tn < 1 || d < 1 || mu0.size() != (R_xlen_t) k * d || S0.size() != (R_xlen_t) d * d * k ||
        A0.size() != (R_xlen_t) k * k || ridge.size() != (R_xlen_t) d * d)
      sl::stop("hmm_em: Abmessungen passen nicht");
    sl::NumMat mu = sl::new_mat(k, d), A = sl::new_mat(k, k), filt = sl::new_mat(Tn, k), smooth = sl::new_mat(Tn, k),
               lB = sl::new_mat(Tn, k);
    sl::NumVec S = sl::new_num(S0.size()), p0 = sl::new_num(k);
    std::copy(mu0.begin(), mu0.end(), mu.ptr); std::copy(S0.begin(), S0.end(), S.ptr); std::copy(A0.begin(), A0.end(), A.ptr);
    double ll = 0.0;
    int iter = 0, abbruch = 0;
    if (simlev::hmm_em(Tn, d, k, (int64_t) XLENGTH(X.sexp), X.ptr, (int64_t) XLENGTH(mu.sexp), mu.ptr,
                       (int64_t) XLENGTH(S.sexp), S.ptr, (int64_t) XLENGTH(A.sexp), A.ptr, (int64_t) XLENGTH(p0.sexp),
                       p0.ptr, sl::as_int(s_n), sl::as_double(s_tol), (int64_t) XLENGTH(ridge.sexp), ridge.ptr, &ll,
                       (int64_t) XLENGTH(filt.sexp), filt.ptr, (int64_t) XLENGTH(smooth.sexp), smooth.ptr,
                       (int64_t) XLENGTH(lB.sexp), lB.ptr, &iter, &abbruch))
      return R_NilValue;
    return sl::named_list("mu", mu, "S", S, "A", A, "p0", p0, "ll", ll, "filtered", filt, "smoothed", smooth, "lB", lB,
                          "iter", iter, "abbruch", abbruch);
  });
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression (slk_por_research.h).
// Zufallszustand raw(32) wie die slc-Huellen (huelle_r.h): Rechnung auf einer Kopie, Rueckgabe list(Ergebnis, Zustand)
// nur bei Erfolg (R-Seite .sl_draw). Warnungen des Kontexts nach der Rechnung wie C_research_vec.
// ---------------------------------------------------------------------------
