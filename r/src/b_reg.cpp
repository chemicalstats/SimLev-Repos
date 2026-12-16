/* r/src/b_reg.cpp -- .Call-Hüllen des Bereichs REG (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_por_research.h"
#include <vector>
#include <cstring>

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_reg_research.h), je Rechenart bzw. Unterform
// eine .Call-Huelle mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp;
// R-Seite in R/reg_regimes.R und R/reg_dependence.R)
// ---------------------------------------------------------------------------

// Auswahl von regime_states (op 43): x = (M (T x m), Enden (T), Tage (nd)), art 0 Spalte / 1 max.col, spalte, lag ->
// out nd + 1 (Werte, Merker Treffer; regime_pick)
extern "C" SEXP C_reg_regime_pick(SEXP s_x, SEXP s_T, SEXP s_m, SEXP s_nd, SEXP s_art, SEXP s_spalte, SEXP s_lag,
                                  SEXP s_nout) {
  return sl::rv_call("reg_regime_pick", 43, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[6] = {sl::as_double(s_T), sl::as_double(s_m), sl::as_double(s_nd), sl::as_double(s_art),
        sl::as_double(s_spalte), sl::as_double(s_lag)};
    return simlev::rv_op_43(nx, x, 6, par, nout, out, nullptr);
  });
}

// Mindestzahl der Perioden von regime_hmm (op 44 Form 1): T, d Spalten, k Zustaende -> out 3 (Mindestzahl, Zahl der
// Parameter, Merker weniger als 10 Datenwerte je Parameter; hmm_mindest)
extern "C" SEXP C_reg_hmm_mindest(SEXP s_T, SEXP s_d, SEXP s_k, SEXP s_nout) {
  return sl::rv_call("reg_hmm_mindest", 44, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[4] = {1, sl::as_double(s_T), sl::as_double(s_d), sl::as_double(s_k)};
    return simlev::rv_op_44(0, nullptr, 4, par, nout, out, nullptr);
  });
}

// ridge und Fenster von regime_hmm (op 44): x = X (T x d), ppy -> out d d + 1 bzw. d d + 3 (ridge, Fenster, loglik und
// BIC des Modells mit einem Zustand; hmm_prep)
extern "C" SEXP C_reg_hmm_prep(SEXP s_x, SEXP s_T, SEXP s_d, SEXP s_ppy, SEXP s_nout) {
  return sl::rv_call("reg_hmm_prep", 44, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {sl::as_double(s_T), sl::as_double(s_d), sl::as_double(s_ppy)};
    return simlev::rv_op_44(nx, x, 3, par, nout, out, nullptr);
  });
}

// Ordnung der Zustaende und Kennzahlen von regime_hmm (op 45): x = (mu (k x d), S (d x d x k), A (k x k), p0 (k),
// smoothed (T x k)), ppy, ll -> out k + k k + 2 k d + 3 k + 1 (hmm_order)
extern "C" SEXP C_reg_hmm_order(SEXP s_x, SEXP s_T, SEXP s_d, SEXP s_k, SEXP s_ppy, SEXP s_ll, SEXP s_nout) {
  return sl::rv_call("reg_hmm_order", 45, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[5] = {sl::as_double(s_T), sl::as_double(s_d), sl::as_double(s_k), sl::as_double(s_ppy),
        sl::as_double(s_ll)};
    return simlev::rv_op_45(nx, x, 5, par, nout, out, nullptr);
  });
}

// Startwert des HMM (op 47): x = (X (T x d), Klassen (T, nur art 0), ridge (d x d)), win, art 0 Klassen / 1 Rang -> out
// k d + d d k + k k + 1 (hmm_init)
extern "C" SEXP C_reg_hmm_init(SEXP s_x, SEXP s_T, SEXP s_d, SEXP s_k, SEXP s_win, SEXP s_art, SEXP s_nout) {
  return sl::rv_call("reg_hmm_init", 47, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[5] = {sl::as_double(s_T), sl::as_double(s_d), sl::as_double(s_k), sl::as_double(s_win),
        sl::as_double(s_art)};
    return simlev::rv_op_47(nx, x, 5, par, nout, out, nullptr);
  });
}

// Laeufe von TRUE mit Laenge >= min_run wie rle (op 58 Art 7) -> out 1 + 3 nx (Zahl m, Anfaenge, Enden, Laengen)
extern "C" SEXP C_reg_runs(SEXP s_x, SEXP s_min_run, SEXP s_nout) {
  return sl::rv_call("reg_runs", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {7, sl::as_double(s_min_run)};
    return simlev::rv_dep_7(nx, x, 2, par, nout, out);
  });
}

// Viterbi-Pfad aus lB, log(A), log(p0) (op 58 Art 9): x = (lB (T x k), A (k x k), p0 (k)) -> out T + 1 (Pfad, Merker
// NA/NaN)
extern "C" SEXP C_reg_viterbi(SEXP s_x, SEXP s_T, SEXP s_k, SEXP s_nout) {
  return sl::rv_call("reg_viterbi", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {9, sl::as_double(s_T), sl::as_double(s_k)};
    return simlev::rv_dep_9(nx, x, 3, par, nout, out);
  });
}

// which.max (op 58 Art 10; 1-basiert, 0 = kein Wert) -> out 1
extern "C" SEXP C_reg_which_max(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("reg_which_max", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {10};
    return simlev::rv_dep_10(nx, x, 1, par, nout, out);
  });
}

// cov2cor (op 65 Art 2, sl_r_cov2cor): x = V (p x p) -> out p p + 1 (Korrelationen, Merker der Warnung)
extern "C" SEXP C_reg_cov2cor(SEXP s_x, SEXP s_p, SEXP s_nout) {
  return sl::rv_call("reg_cov2cor", 65, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {2, sl::as_double(s_p)};
    return simlev::rv_svix_2(nx, x, 2, par, nout, out);
  });
}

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
// nur bei Erfolg (R-Seite .sl_draw). Warnungen des Kontexts nach der Rechnung (Rf_warningcall).
// ---------------------------------------------------------------------------
