/* r/src/b_stu.cpp -- .Call-Hüllen des Bereichs STU (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_stu_research.h"

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_stu_research.h), je Rechenart eine .Call-Huelle
// mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite in
// R/stu_bootstrap.R und R/stu_sensitivity.R)
// ---------------------------------------------------------------------------

// Kennzahlen von bootstrap_study_metrics (op 56 Art 3): x = (Drawdowns (nd), Kaeufe (nb), Verkaeufe (ns)) -> out 4
// (Drawdown-Quantile 0,5 und 0,9, Kaeufe plus Verkaeufe, Merker NA/NaN)
extern "C" SEXP C_stu_study_dq(SEXP s_x, SEXP s_nd, SEXP s_nb, SEXP s_ns, SEXP s_nout) {
  return sl::rv_call("stu_study_dq", 56, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {3, sl::as_double(s_nd), sl::as_double(s_nb), sl::as_double(s_ns)};
    return simlev::rv_boot_3(nx, x, 4, par, nout, out);
  });
}

// Niveau einer Rate in Prozent p. a. ueber Kalendertage (op 56 Art 4): x = (Rate (m), Tage (m + 1)) -> out m + 1
extern "C" SEXP C_stu_rate_level(SEXP s_x, SEXP s_m, SEXP s_nout) {
  return sl::rv_call("stu_rate_level", 56, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {4, sl::as_double(s_m)};
    return simlev::rv_boot_4(nx, x, 2, par, nout, out);
  });
}

// bester Hebel (op 61 Art 7): which.max (1-basiert, 0 = kein Wert) und Merker Gleichstand (sl_near_eq3 mit tol) -> out
// 2
extern "C" SEXP C_stu_lev_best(SEXP s_x, SEXP s_tol, SEXP s_nout) {
  return sl::rv_call("stu_lev_best", 61, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {7, sl::as_double(s_tol)};
    return simlev::rv_ofps_7(nx, x, 2, par, nout, out);
  });
}

// Hebelreihe (op 61 Art 8): Werte <= 0 als SL_LEV_MIN -> out nx + 1 (Reihe, Merker NA ohne Wert <= 0) bzw. nx + 2 (dazu
// Merker Knock-out)
extern "C" SEXP C_stu_lev_series(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("stu_lev_series", 61, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {8};
    return simlev::rv_ofps_8(nx, x, 1, par, nout, out);
  });
}
