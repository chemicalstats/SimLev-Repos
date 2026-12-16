/* r/src/b_ueb_research.cpp -- .Call-Hüllen der Rechenarten des Bereichs UEB (Registrierung in init.cpp). */

#include "simlev_capi.h"
/* slk_ueb_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne (auch aus den
 * eingebundenen Koepfen, ueber slk_por_research.h die der Bereiche ABH, REG, POR mit ungenutztem Parameter
 * cx) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#pragma GCC diagnostic ignored "-Wunused-parameter"
#endif
#include "slk_ueb_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_ueb_research.h), je Rechenart bzw. Unterform
// eine .Call-Huelle mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h bzw. rv_call_cx unten; registriert
// in init.cpp; R-Seite in R/ueb_overfitting.R, R/ueb_analysis_tests.R, R/ueb_param_search.R, R/ueb_sensitivity.R
// und R/pz_ueb.R). Eigene Uebersetzungseinheit neben b_ueb.cpp, damit die Einheit der Ueberanpassungstests (PBO,
// Reality Check, Sharpe-Bootstrap, Walk-Forward) unveraendert bleibt.
// ---------------------------------------------------------------------------

namespace {

// Rahmen der Rechenarten mit Warnungen der Verteilungsbausteine (op 14, 15, 21, 22): wie sl::rv_call, f bekommt
// dazu den Kontext; die Warnungen gibt die Huelle nach der Rechnung aus (Rf_warningcall).
template <class F> SEXP rv_call_cx(const char* name, int op, SEXP s_x, SEXP s_nout, F&& f) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  SEXP res = sl::rv_call(name, op, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    return f(nx, x, nout, out, &cx);
  });
  if (cx.n_warn) {
    PROTECT(res);
    for (int i = 0; i < cx.n_warn; i++) Rf_warningcall(R_NilValue, "%s", cx.warn[i]);
    UNPROTECT(1);
  }
  return res;
}

}  // namespace

// Probabilistic Sharpe Ratio von sharpe_probabilistic und .of_psr (op 14): x = r (alle Werte, der Kern nimmt die
// endlichen), regel 1 Schwelle 1e-10 -> out 2 (psr, 1 = weniger als zwei endliche Werte oder sd nicht ueber der
// Schwelle); Warnungen der Verteilungsbausteine nach der Rechnung (Rf_warningcall)
extern "C" SEXP C_ueb_sharpe_psr(SEXP s_x, SEXP s_benchmark, SEXP s_ppy, SEXP s_regel, SEXP s_nout) {
  return rv_call_cx("ueb_sharpe_psr", 14, s_x, s_nout,
                    [&](int64_t nx, const double* x, int64_t nout, double* out, sl_ctx* cx) {
    const double par[3] = {sl::as_double(s_benchmark), sl::as_double(s_ppy), sl::as_double(s_regel)};
    return simlev::rv_op_14(nx, x, 3, par, nout, out, cx);
  });
}

// sharpe_min_track_record (op 15): x = r (endlich) -> out 7 (Merker wie op 14, sharpe, periods, needed_periods,
// needed_years, available_years, sufficient); Warnungen der Verteilungsbausteine nach der Rechnung (Rf_warningcall)
extern "C" SEXP C_ueb_sharpe_min_track(SEXP s_x, SEXP s_target, SEXP s_prob, SEXP s_ppy, SEXP s_regel, SEXP s_nout) {
  return rv_call_cx("ueb_sharpe_min_track", 15, s_x, s_nout,
                    [&](int64_t nx, const double* x, int64_t nout, double* out, sl_ctx* cx) {
    const double par[4] = {sl::as_double(s_target), sl::as_double(s_prob), sl::as_double(s_ppy),
        sl::as_double(s_regel)};
    return simlev::rv_op_15(nx, x, 4, par, nout, out, cx);
  });
}

// Kennzahl je Spalte von .of_col_metric (op 16 Form 0): x = R (n x N), metric 0 sharpe / 1 sortino / 2 geometric / 3
// mean -> out N + 2 (Kennzahlen, Zahl der log1p-NaN bei geometric, Zahl der NA-Varianzterme)
extern "C" SEXP C_ueb_col_metric(SEXP s_x, SEXP s_n, SEXP s_N, SEXP s_metric, SEXP s_nout) {
  return sl::rv_call("ueb_col_metric", 16, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {0, sl::as_double(s_n), sl::as_double(s_N), sl::as_double(s_metric)};
    return simlev::rv_op_16(nx, x, 4, par, nout, out, nullptr);
  });
}

// Kennzahl aus Summen-Statistiken von .of_metric (op 16 Form 1): x = (s1 (m1), Varianzterm bzw. sdn bzw. sl (m2), c1
// (m3)), n Zahl der Perioden -> out L + 1 (Kennzahlen, Zahl der NA-Varianzterme)
extern "C" SEXP C_ueb_of_metric(SEXP s_x, SEXP s_n, SEXP s_m1, SEXP s_m2, SEXP s_m3, SEXP s_metric, SEXP s_nout) {
  return sl::rv_call("ueb_of_metric", 16, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[6] = {1, sl::as_double(s_n), sl::as_double(s_m1), sl::as_double(s_m2), sl::as_double(s_m3),
        sl::as_double(s_metric)};
    return simlev::rv_op_16(nx, x, 6, par, nout, out, nullptr);
  });
}

// Standardabweichung je Spalte von .of_drop_flat (op 17): x = R (n x N) -> out 2 N (sd, Merker ohne Schwankung)
extern "C" SEXP C_ueb_col_sd(SEXP s_x, SEXP s_n, SEXP s_N, SEXP s_nout) {
  return sl::rv_call("ueb_col_sd", 17, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {sl::as_double(s_n), sl::as_double(s_N)};
    return simlev::rv_op_17(nx, x, 2, par, nout, out, nullptr);
  });
}

// sharpe_deflated (op 21): x = R (n x N), id gewaehlte Spalte (0 = beste), n_trials NaN = keine Angabe, effective,
// linear, bailey 0/1, var_sr NaN = keine Angabe, ersatz 0/1 -> out 11 (rv_dsr); Warnungen der Verteilungsbausteine nach
// der Rechnung (Rf_warningcall)
extern "C" SEXP C_ueb_sharpe_deflated(SEXP s_x, SEXP s_n, SEXP s_N, SEXP s_id, SEXP s_n_trials, SEXP s_effective,
                                      SEXP s_linear, SEXP s_bailey, SEXP s_ppy, SEXP s_var_sr, SEXP s_ersatz,
                                      SEXP s_nout) {
  return rv_call_cx("ueb_sharpe_deflated", 21, s_x, s_nout,
                    [&](int64_t nx, const double* x, int64_t nout, double* out, sl_ctx* cx) {
    const double par[10] = {sl::as_double(s_n), sl::as_double(s_N), sl::as_double(s_id), sl::as_double(s_n_trials),
        sl::as_double(s_effective), sl::as_double(s_linear), sl::as_double(s_bailey), sl::as_double(s_ppy),
        sl::as_double(s_var_sr), sl::as_double(s_ersatz)};
    return simlev::rv_op_21(nx, x, 10, par, nout, out, cx);
  });
}

// sharpe_haircut (op 22): x = Sharpe Ratios, T Perioden, M Zahl der Tests, normal 0/1, jaehrlich 1: x / sqrt(ppy) je
// Periode -> out 13 nx (rv_haircut); Warnungen der Verteilungsbausteine nach der Rechnung (Rf_warningcall)
extern "C" SEXP C_ueb_sharpe_haircut(SEXP s_x, SEXP s_T, SEXP s_ppy, SEXP s_M, SEXP s_normal, SEXP s_jaehrlich,
                                     SEXP s_nout) {
  return rv_call_cx("ueb_sharpe_haircut", 22, s_x, s_nout,
                    [&](int64_t nx, const double* x, int64_t nout, double* out, sl_ctx* cx) {
    const double par[5] = {sl::as_double(s_T), sl::as_double(s_ppy), sl::as_double(s_M), sl::as_double(s_normal),
        sl::as_double(s_jaehrlich)};
    return simlev::rv_op_22(nx, x, 5, par, nout, out, cx);
  });
}

// Plateau von .ps_plateau (op 35): x = (v (n), ptr (n + 1, 0-basierte Anfaenge), idx (m, 1-basiert)), lower_better,
// isint 0/1, art 1 gewichtet, regel 1 Gleichstand nach dem eigenen Wert -> out 4 n + 1 (rv_ps_plateau)
extern "C" SEXP C_ueb_param_plateau(SEXP s_x, SEXP s_n, SEXP s_m, SEXP s_lower_better, SEXP s_isint, SEXP s_art,
                                    SEXP s_regel, SEXP s_nout) {
  return sl::rv_call("ueb_param_plateau", 35, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[6] = {sl::as_double(s_n), sl::as_double(s_m), sl::as_double(s_lower_better),
        sl::as_double(s_isint), sl::as_double(s_art), sl::as_double(s_regel)};
    return simlev::rv_op_35(nx, x, 6, par, nout, out, nullptr);
  });
}

// Blocksummen von overfit_pbo (op 54): x = R (T x N), S Bloecke (Teiler von T), metric 0..3 -> out 5 S N + 5 N
// (pbo_blocks)
extern "C" SEXP C_ueb_pbo_blocks(SEXP s_x, SEXP s_T, SEXP s_N, SEXP s_S, SEXP s_metric, SEXP s_nout) {
  return sl::rv_call("ueb_pbo_blocks", 54, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {sl::as_double(s_T), sl::as_double(s_N), sl::as_double(s_S), sl::as_double(s_metric)};
    return simlev::rv_op_54(nx, x, 4, par, nout, out, nullptr);
  });
}

// Zeile der Linie beim besten Wert von .sens_best_line (op 55 Art 14): x = Werte (n), richtung 0 groesser besser / 1
// kleiner besser / 2 ohne -> out 1 (Zeile 1-basiert, 0 ohne Linie)
extern "C" SEXP C_ueb_best_line(SEXP s_x, SEXP s_n, SEXP s_richtung, SEXP s_nout) {
  return sl::rv_call("ueb_best_line", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {14, sl::as_double(s_n), sl::as_double(s_richtung)};
    return simlev::rv_dash_14(nx, x, 3, par, nout, out);
  });
}

// v[-1] / v[-n] - 1 von .ret_from, sharpe_test und param_search (op 59 Art 9) -> out nx - 1
extern "C" SEXP C_ueb_ratio_m1(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("ueb_ratio_m1", 59, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {9};
    return simlev::rv_da_9(nx, x, 1, par, nout, out);
  });
}

// ppy aus den Daten von sharpe_min_track_record (op 60 Art 2): x = Tage, nr Zahl der Renditen -> out 1 ((nr - 1) /
// Spanne in Jahren)
extern "C" SEXP C_ueb_ppy_dates(SEXP s_x, SEXP s_nr, SEXP s_nout) {
  return sl::rv_call("ueb_ppy_dates", 60, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {2, sl::as_double(s_nr)};
    return simlev::rv_optat_2(nx, x, 2, par, nout, out);
  });
}

// Spalten mit mindestens einem endlichen Wert von .of_returns (op 61 Art 0): x = R (n x N) -> out N + 1 (Zahl m,
// Spalten 1-basiert)
extern "C" SEXP C_ueb_finite_cols(SEXP s_x, SEXP s_n, SEXP s_N, SEXP s_nout) {
  return sl::rv_call("ueb_finite_cols", 61, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {0, sl::as_double(s_n), sl::as_double(s_N)};
    return simlev::rv_ofps_0(nx, x, 3, par, nout, out);
  });
}

// R - risk_free / 100 / ppy von .of_returns (op 61 Art 1) -> out nx
extern "C" SEXP C_ueb_excess(SEXP s_x, SEXP s_risk_free, SEXP s_ppy, SEXP s_nout) {
  return sl::rv_call("ueb_excess", 61, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {1, sl::as_double(s_risk_free), sl::as_double(s_ppy)};
    return simlev::rv_ofps_1(nx, x, 3, par, nout, out);
  });
}

// Kennzahlen von overfit_pbo (op 61 Art 2): x = (lambda, is_best, oos_best) je C -> out 4 (Regression 1/0, Zahl ohne
// Kennzahl, pbo, prob_loss)
extern "C" SEXP C_ueb_pbo_stats(SEXP s_x, SEXP s_C, SEXP s_nout) {
  return sl::rv_call("ueb_pbo_stats", 61, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {2, sl::as_double(s_C)};
    return simlev::rv_ofps_2(nx, x, 2, par, nout, out);
  });
}

// Druck von overfit_pbo (op 61 Art 3): x = (lambda (nl), oos_best (nb), oos_median (nb)) -> out 3 (Standardfehler,
// Median der Logits, Anteil OOS vor Median)
extern "C" SEXP C_ueb_pbo_print(SEXP s_x, SEXP s_nl, SEXP s_nb, SEXP s_pbo, SEXP s_n_combos, SEXP s_nout) {
  return sl::rv_call("ueb_pbo_print", 61, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[5] = {3, sl::as_double(s_nl), sl::as_double(s_nb), sl::as_double(s_pbo),
        sl::as_double(s_n_combos)};
    return simlev::rv_ofps_3(nx, x, 5, par, nout, out);
  });
}

// sort() von overfit_pbo (op 61 Art 5): x ohne NA -> out nx
extern "C" SEXP C_ueb_sort(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("ueb_sort", 61, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {5};
    return simlev::rv_ofps_5_6(nx, x, 1, par, nout, out);
  });
}

// order(x, decreasing, na.last) von .of_order (op 61 Art 6): decreasing 0/1, na_last 1 hinten / 0 vorne / -1 entfernen
// -> out nx + 2 (Zahl m, Zahl der Werte ohne NA, Indizes 1-basiert)
extern "C" SEXP C_ueb_order(SEXP s_x, SEXP s_decreasing, SEXP s_na_last, SEXP s_nout) {
  return sl::rv_call("ueb_order", 61, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {6, sl::as_double(s_decreasing), sl::as_double(s_na_last)};
    return simlev::rv_ofps_5_6(nx, x, 3, par, nout, out);
  });
}

// rho fehlt bzw. rho < 0 von sharpe_deflated (op 61 Art 11) -> out 2
extern "C" SEXP C_ueb_dsr_rho(SEXP s_rho, SEXP s_nout) {
  return sl::rv_call("ueb_dsr_rho", 61, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[2] = {11, sl::as_double(s_rho)};
    return simlev::rv_ofps_11(0, nullptr, 2, par, nout, out);
  });
}
