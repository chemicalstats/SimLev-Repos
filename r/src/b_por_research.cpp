/* r/src/b_por_research.cpp -- .Call-Hüllen der Rechenarten des Bereichs POR (Registrierung in init.cpp). */

#include "simlev_capi.h"
/* slk_por_research.h mit allen Research-Koepfen: die hier nicht gerufenen statischen Kerne und die ungenutzten
 * Parameter der Koepfe anderer Bereiche bleiben ohne Warnung */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#pragma GCC diagnostic ignored "-Wunused-parameter"
#endif
#include "slk_por_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_por_research.h), je Rechenart bzw. Unterform
// eine .Call-Huelle mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite
// in R/por_optimize.R, R/por_scenarios.R, R/pz_por.R und R/pz_ueb.R). Eigene Uebersetzungseinheit neben b_por.cpp,
// damit die Einheit der Optimierung (Effizienzgrenze, min_cvar) unveraendert bleibt.
// ---------------------------------------------------------------------------

// p.adjust(p, method, n = M) von .of_p_adjust und .of_p_adjust_log (op 19): x = p bzw. log p, verfahren 1 bonferroni /
// 2 holm / 3 BY, log_p 0/1 -> out nx (rv_p_adjust)
extern "C" SEXP C_por_p_adjust(SEXP s_x, SEXP s_M, SEXP s_verfahren, SEXP s_log_p, SEXP s_nout) {
  return sl::rv_call("por_p_adjust", 19, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {sl::as_double(s_M), sl::as_double(s_verfahren), sl::as_double(s_log_p)};
    return simlev::rv_op_19(nx, x, 3, par, nout, out, nullptr);
  });
}

// Rang mit Toleranz und erster Punkt am Hoechstwert von .of_rank_tol und .of_which_max_tol (op 20): x = v, j
// (1-basiert, 0 = keiner), tol -> out 2 (Rang, Index; 0 = NA, -1 = kein Wert; rv_rank_tol)
extern "C" SEXP C_por_rank_tol(SEXP s_x, SEXP s_j, SEXP s_tol, SEXP s_nout) {
  return sl::rv_call("por_rank_tol", 20, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {sl::as_double(s_j), sl::as_double(s_tol)};
    return simlev::rv_op_20(nx, x, 2, par, nout, out, nullptr);
  });
}

// historischer CVaR von .cvar_hist (op 26): x = r -> out 2 (Wert, Merker 1 NA/NaN, 2 alpha ausserhalb;
// sl_num_cvar_hist)
extern "C" SEXP C_por_cvar_hist(SEXP s_x, SEXP s_alpha, SEXP s_nout) {
  return sl::rv_call("por_cvar_hist", 26, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {sl::as_double(s_alpha)};
    return simlev::rv_op_26(26, nx, x, 1, par, nout, out, nullptr);
  });
}

// CDaR der kumulierten, nicht aufgezinsten Rendite von .cdar_hist (op 27): x = r -> out 2 (Wert, Merker 1 NA/NaN, 2
// alpha ausserhalb; sl_num_cdar_hist)
extern "C" SEXP C_por_cdar_hist(SEXP s_x, SEXP s_alpha, SEXP s_nout) {
  return sl::rv_call("por_cdar_hist", 27, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {sl::as_double(s_alpha)};
    return simlev::rv_op_26(27, nx, x, 1, par, nout, out, nullptr);
  });
}

// Kennzahlen eines Gewichtsvektors von .opt_summary (op 28): x = (w (N), S (N x N), R (T x N; ohne bei nur_gewichte 1))
// -> out 8 + 2 N + 1 (rv_pf_summary)
extern "C" SEXP C_por_opt_summary(SEXP s_x, SEXP s_T, SEXP s_N, SEXP s_ppy, SEXP s_risk_free, SEXP s_alpha,
                                  SEXP s_nur_gewichte, SEXP s_nout) {
  return sl::rv_call("por_opt_summary", 28, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[6] = {sl::as_double(s_T), sl::as_double(s_N), sl::as_double(s_ppy), sl::as_double(s_risk_free),
        sl::as_double(s_alpha), sl::as_double(s_nur_gewichte)};
    return simlev::rv_op_28(nx, x, 6, par, nout, out, nullptr);
  });
}

// Risikobeitraege von portfolio_risk_contributions (op 29): x = (w, S) bei measure 0 volatility bzw. (w, R) bei 1 cvar
// -> out 3 N + 5 (rv_risk_contrib)
extern "C" SEXP C_por_risk_contrib(SEXP s_x, SEXP s_T, SEXP s_N, SEXP s_measure, SEXP s_alpha, SEXP s_nout) {
  return sl::rv_call("por_risk_contrib", 29, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {sl::as_double(s_T), sl::as_double(s_N), sl::as_double(s_measure), sl::as_double(s_alpha)};
    return simlev::rv_op_29(nx, x, 4, par, nout, out, nullptr);
  });
}

// Kennzahlen einer Aufteilung von portfolio_cpcv (op 30): x = r, regel 0 -> out 4 (rv_cpcv_metrics)
extern "C" SEXP C_por_cpcv_metrics(SEXP s_x, SEXP s_ppy, SEXP s_regel, SEXP s_nout) {
  return sl::rv_call("por_cpcv_metrics", 30, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {sl::as_double(s_ppy), sl::as_double(s_regel)};
    return simlev::rv_op_30(nx, x, 2, par, nout, out, nullptr);
  });
}

// Zusammenfassung von portfolio_cpcv (op 41): x = (Verfahren, Aufteilung, sharpe, volatility, cdar) je n -> out 9 M + 1
// (rv_cpcv_summary)
extern "C" SEXP C_por_cpcv_summary(SEXP s_x, SEXP s_n, SEXP s_M, SEXP s_nout) {
  return sl::rv_call("por_cpcv_summary", 41, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {sl::as_double(s_n), sl::as_double(s_M)};
    return simlev::rv_op_41(nx, x, 2, par, nout, out, nullptr);
  });
}

// Punkt "Max. Sharpe" der Effizienzgrenze von .front_best und .front_flat (op 51): x = (sharpe, expected_return) je n
// -> out 2 (Punkt 1-basiert, 0 = keiner; 1 = Sharpe Ratio auf der ganzen Grenze gleich)
extern "C" SEXP C_por_front_best(SEXP s_x, SEXP s_n, SEXP s_nout) {
  return sl::rv_call("por_front_best", 51, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {sl::as_double(s_n)};
    return simlev::rv_op_51(nx, x, 1, par, nout, out, nullptr);
  });
}

// Anlagen ohne Schwankung von .opt_core bzw. .opt_flat (op 52): x = S (N x N), verfahren 0 alle / 1..10 wie
// opt_weights, regel 0/1 -> out N (1 = ohne Schwankung)
extern "C" SEXP C_por_opt_flat(SEXP s_x, SEXP s_N, SEXP s_verfahren, SEXP s_regel, SEXP s_nout) {
  return sl::rv_call("por_opt_flat", 52, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {sl::as_double(s_N), sl::as_double(s_verfahren), sl::as_double(s_regel)};
    return simlev::rv_op_52(nx, x, 3, par, nout, out, nullptr);
  });
}

// Standard-block von portfolio_optimize(resample) (op 53) -> out 1 (boot_block_std)
extern "C" SEXP C_por_block_std(SEXP s_T, SEXP s_nout) {
  return sl::rv_call("por_block_std", 53, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[1] = {sl::as_double(s_T)};
    return simlev::rv_op_53(0, nullptr, 1, par, nout, out, nullptr);
  });
}

// Resampling von portfolio_optimize (op 60 Art 5): x = wb (B x N, spaltenweise) -> out N (colMeans(wb), w / sum(w))
extern "C" SEXP C_por_resample_mean(SEXP s_x, SEXP s_B, SEXP s_N, SEXP s_nout) {
  return sl::rv_call("por_resample_mean", 60, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {5, sl::as_double(s_B), sl::as_double(s_N)};
    return simlev::rv_optat_5(nx, x, 3, par, nout, out);
  });
}

// Termine und Fensteranfang von portfolio_rolling (op 60 Art 6): x = (Tage (n), Zeilen (m)), window in Jahren -> out 1
// + 2 m (Zahl der Termine, Zeilen, Fensteranfang)
extern "C" SEXP C_por_rolling_dates(SEXP s_x, SEXP s_n, SEXP s_m, SEXP s_window, SEXP s_nout) {
  return sl::rv_call("por_rolling_dates", 60, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {6, sl::as_double(s_n), sl::as_double(s_m), sl::as_double(s_window)};
    return simlev::rv_optat_6(nx, x, 4, par, nout, out);
  });
}

// Gewichte je Termin und Umschlag von portfolio_rolling (op 60 Art 7): x = M (m x N, spaltenweise) -> out 1 + m N + m
// (gleiches Gewicht, Gewichte mit NA-Zeilen gleich gewichtet, Umschlag je Termin)
extern "C" SEXP C_por_rolling_weights(SEXP s_x, SEXP s_m, SEXP s_N, SEXP s_nout) {
  return sl::rv_call("por_rolling_weights", 60, s_x, s_nout,
                     [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {7, sl::as_double(s_m), sl::as_double(s_N)};
    return simlev::rv_optat_7(nx, x, 3, par, nout, out);
  });
}

// (x - mu) ^ 2 von scenario_entropy_pooling (op 63 Art 6) -> out nx
extern "C" SEXP C_por_sq_dev(SEXP s_x, SEXP s_mu, SEXP s_nout) {
  return sl::rv_call("por_sq_dev", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {6, sl::as_double(s_mu)};
    return simlev::rv_bcsc_6(nx, x, 2, par, nout, out);
  });
}

// sqrt(x) (NaN bleibt x) von .sl_sd (op 63 Art 11) -> out nx
extern "C" SEXP C_por_sqrt(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("por_sqrt", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {11};
    return simlev::rv_bcsc_11(nx, x, 1, par, nout, out);
  });
}
