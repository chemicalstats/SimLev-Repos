/* r/src/b_pla_research.cpp -- .Call-Hüllen der Rechenarten des Bereichs PLA (Registrierung in init.cpp). */

#include "simlev_capi.h"
/* slk_pla_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne (auch aus den
 * eingebundenen Koepfen) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "slk_pla_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_pla_research.h), je Rechenart eine .Call-Huelle
// mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite in
// R/pla_planning.R und R/pla_sensitivity.R). Eigene Uebersetzungseinheit neben b_pla.cpp, damit die Einheit der
// Zielplanung (goal_dp, goal_forward) unveraendert bleibt.
// ---------------------------------------------------------------------------

// Raster von planning_goal (op 46): x = (R (S x K), Zahlungen (h)), regel 0 (Obergrenze), h Zahl der Zahlungen -> out 3
// + n_grid + 2 + K + 1 (goal_grid)
extern "C" SEXP C_pla_goal_grid(SEXP s_x, SEXP s_S, SEXP s_K, SEXP s_start, SEXP s_goal, SEXP s_n_grid, SEXP s_regel,
                                SEXP s_h, SEXP s_nout) {
  return sl::rv_call("pla_goal_grid", 46, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[7] = {sl::as_double(s_S), sl::as_double(s_K), sl::as_double(s_start), sl::as_double(s_goal),
        sl::as_double(s_n_grid), sl::as_double(s_regel), sl::as_double(s_h)};
    return simlev::rv_op_46(nx, x, 7, par, nout, out, nullptr);
  });
}

// gezeichnete Gitterwerte von .goal_keep (op 55 Art 13): x = Gitter (n) -> out n (1 gezeichnet, 0 nicht)
extern "C" SEXP C_pla_goal_keep(SEXP s_x, SEXP s_n, SEXP s_goal, SEXP s_start_value, SEXP s_nout) {
  return sl::rv_call("pla_goal_keep", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {13, sl::as_double(s_n), sl::as_double(s_goal), sl::as_double(s_start_value)};
    return simlev::rv_dash_13(nx, x, 4, par, nout, out);
  });
}

// Stueckzahl konstant und DCA-Ende von planning_lumpsum_vs_dca (op 61 Art 9): x = (worth, Kurse) je Anlage (m Zeilen),
// Startwerte (4 je Anlage), DCA-Ende (3), naeherung 1 erzwingt die Naeherung -> out 2
extern "C" SEXP C_pla_ls_dca_end(SEXP s_x, SEXP s_A, SEXP s_m, SEXP s_naeherung, SEXP s_nout) {
  return sl::rv_call("pla_ls_dca_end", 61, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {9, sl::as_double(s_A), sl::as_double(s_m), sl::as_double(s_naeherung)};
    return simlev::rv_ofps_9(nx, x, 4, par, nout, out);
  });
}

// a / b bzw. a / b - 1 von planning_lumpsum_vs_dca (op 61 Art 10): x = (a, b), minus_1 0/1 -> out nx / 2
extern "C" SEXP C_pla_ratio(SEXP s_x, SEXP s_minus_1, SEXP s_nout) {
  return sl::rv_call("pla_ratio", 61, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {10, sl::as_double(s_minus_1)};
    return simlev::rv_ofps_10(nx, x, 2, par, nout, out);
  });
}

// Starttermine von planning_lumpsum_vs_dca (op 61 Art 13): x = (Tage (n), Kurse (n x A)), last_ok letzter erlaubter
// Start -> out 1 + 2 n (Zahl m, Monatserste, erste Handelstage)
extern "C" SEXP C_pla_ls_start_dates(SEXP s_x, SEXP s_n, SEXP s_A, SEXP s_last_ok, SEXP s_nout) {
  return sl::rv_call("pla_ls_start_dates", 61, s_x, s_nout,
                     [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {13, sl::as_double(s_n), sl::as_double(s_A), sl::as_double(s_last_ok)};
    return simlev::rv_ofps_13(nx, x, 4, par, nout, out);
  });
}

// Zinsen der offenen Raten von planning_lumpsum_vs_dca (op 61 Art 12): x = (amount, rate, invested (n), Tage (n)),
// cash_rate in Prozent, M Zahl der Raten -> out 1
extern "C" SEXP C_pla_ls_open_interest(SEXP s_x, SEXP s_n, SEXP s_cash_rate, SEXP s_M, SEXP s_nout) {
  return sl::rv_call("pla_ls_open_interest", 61, s_x, s_nout,
                     [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {12, sl::as_double(s_n), sl::as_double(s_cash_rate), sl::as_double(s_M)};
    return simlev::rv_ofps_12(nx, x, 4, par, nout, out);
  });
}
