/* r/src/b_ent_research.cpp -- .Call-Hüllen der Rechenarten des Bereichs ENT (Registrierung in init.cpp). */

#include "simlev_capi.h"
/* slk_ent_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne (auch aus den
 * eingebundenen Koepfen) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "slk_ent_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_ent_research.h), je Rechenart eine .Call-Huelle
// mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite in
// R/ent_bootstrap.R und R/ent_withdrawal.R). Eigene Uebersetzungseinheit neben b_ent.cpp, damit die Einheit der
// Entnahmesimulation unveraendert bleibt.
// ---------------------------------------------------------------------------

// gewichtete Quantile von .wquantile (op 32): x = (x (n1), w (n2), probs (n3)) -> out n3 + 2 (Werte, Code 1 Fehler von
// if / 2 Fehler von quantile, Merker der Laengenwarnung; rv_wquantile)
extern "C" SEXP C_ent_wquantile(SEXP s_x, SEXP s_n1, SEXP s_n2, SEXP s_n3, SEXP s_nout) {
  return sl::rv_call("ent_wquantile", 32, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {sl::as_double(s_n1), sl::as_double(s_n2), sl::as_double(s_n3)};
    return simlev::rv_op_32(nx, x, 3, par, nout, out, nullptr);
  });
}

// weighted.mean(x, w, na.rm) von .wmean (op 34): x = (x, w) je n, na_rm 0/1 -> out 1 (rv_wmean)
extern "C" SEXP C_ent_wmean(SEXP s_x, SEXP s_n, SEXP s_na_rm, SEXP s_nout) {
  return sl::rv_call("ent_wmean", 34, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {sl::as_double(s_n), sl::as_double(s_na_rm)};
    return simlev::rv_op_34(nx, x, 2, par, nout, out, nullptr);
  });
}

// exp_return-Standard aus stock_share von withdrawal_rule (op 57 Art 0) -> out 1
extern "C" SEXP C_ent_exp_return_std(SEXP s_stock_share, SEXP s_nout) {
  return sl::rv_call("ent_exp_return_std", 57, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[2] = {0, sl::as_double(s_stock_share)};
    return simlev::rv_wd_0(0, nullptr, 2, par, nout, out);
  });
}

// Anschaffungskosten der offenen Lots von withdrawal_simulation (op 57 Art 1): x = (Stueckzahlen, Kurse,
// Vorabpauschalen je Lot, Geld je Anlage), na Anlagen, sv Endwert, lots Zahl der Lots je Anlage (na Werte; par[3] ...)
// -> out 2 (Kosten, Prozent von sv)
extern "C" SEXP C_ent_cost_lots(SEXP s_x, SEXP s_na, SEXP s_sv, SEXP s_lots, SEXP s_nout) {
  return sl::rv_call("ent_cost_lots", 57, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    sl::NumVec lots = sl::num_vec(s_lots);
    std::vector<double> par((size_t) 3 + (size_t) lots.size());
    par[0] = 1; par[1] = sl::as_double(s_na); par[2] = sl::as_double(s_sv);
    for (int64_t i = 0; i < (int64_t) lots.size(); ++i) par[(size_t) (3 + i)] = lots.ptr[i];
    return simlev::rv_wd_1(nx, x, (int64_t) par.size(), par.data(), nout, out);
  });
}

// Anschaffungskosten aus Einzahlungen von withdrawal_simulation (op 57 Art 2): x = Zahlungen, start Startbetrag, sv
// Endwert -> out 2 (Kosten, Prozent von sv)
extern "C" SEXP C_ent_cost_flows(SEXP s_x, SEXP s_start, SEXP s_sv, SEXP s_nout) {
  return sl::rv_call("ent_cost_flows", 57, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {2, sl::as_double(s_start), sl::as_double(s_sv)};
    return simlev::rv_wd_2(nx, x, 3, par, nout, out);
  });
}

// alle gleich mit Toleranz (wie all(), NA moeglich) von withdrawal_simulation (op 57 Art 3) -> out 2 (1/0/NA, x[1] / 2)
extern "C" SEXP C_ent_all_equal(SEXP s_x, SEXP s_tol, SEXP s_nout) {
  return sl::rv_call("ent_all_equal", 57, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {3, sl::as_double(s_tol)};
    return simlev::rv_wd_3(nx, x, 2, par, nout, out);
  });
}

// Rest des Sparer-Pauschbetrags im ersten Planjahr von withdrawal_simulation (op 57 Art 4): betrag, genutzt -> out 2
// (Rest bzw. -1, 1 = genutzt)
extern "C" SEXP C_ent_saver_allowance(SEXP s_betrag, SEXP s_genutzt, SEXP s_nout) {
  return sl::rv_call("ent_saver_allowance", 57, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[3] = {4, sl::as_double(s_betrag), sl::as_double(s_genutzt)};
    return simlev::rv_wd_4(0, nullptr, 3, par, nout, out);
  });
}

// Inflation p. a. als Faktor je Periode von withdrawal_simulation (op 57 Art 5) -> out 1
extern "C" SEXP C_ent_infl_period(SEXP s_prozent, SEXP s_ppy, SEXP s_nout) {
  return sl::rv_call("ent_infl_period", 57, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[3] = {5, sl::as_double(s_prozent), sl::as_double(s_ppy)};
    return simlev::rv_wd_5(0, nullptr, 3, par, nout, out);
  });
}

// Einkommen je Planjahr von withdrawal_simulation (op 57 Art 6): x = (Beginn, Ende, Betrag) je n, ny = Laenge von out
// -> out ny
extern "C" SEXP C_ent_income_year(SEXP s_x, SEXP s_ny, SEXP s_n, SEXP s_nout) {
  return sl::rv_call("ent_income_year", 57, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {6, sl::as_double(s_ny), sl::as_double(s_n)};
    return simlev::rv_wd_6(nx, x, 3, par, nout, out);
  });
}

// Erschoepfungsjahr und Erfolg bis zum Horizont von withdrawal_simulation (op 57 Art 7): x = Perioden (m), bei mit_h 1
// dahinter Horizonte (m) -> out m bzw. 4 m
extern "C" SEXP C_ent_exhaust_year(SEXP s_x, SEXP s_ppy, SEXP s_m, SEXP s_mit_h, SEXP s_nout) {
  return sl::rv_call("ent_exhaust_year", 57, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {7, sl::as_double(s_ppy), sl::as_double(s_m), sl::as_double(s_mit_h)};
    return simlev::rv_wd_7(nx, x, 4, par, nout, out);
  });
}

// Schritt der Bisektion von withdrawal_max_rate (op 57 Art 8): x = (lower, upper) -> out 2 (weiter 1/0, Mitte)
extern "C" SEXP C_ent_bisect_step(SEXP s_x, SEXP s_tol, SEXP s_nout) {
  return sl::rv_call("ent_bisect_step", 57, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {8, sl::as_double(s_tol)};
    return simlev::rv_wd_8(nx, x, 2, par, nout, out);
  });
}

// Pfade, deren Horizont das Jahr y enthaelt, von summary() (op 57 Art 9): x = Horizonte -> out nx (1/0)
extern "C" SEXP C_ent_horizon_from(SEXP s_x, SEXP s_y, SEXP s_nout) {
  return sl::rv_call("ent_horizon_from", 57, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {9, sl::as_double(s_y)};
    return simlev::rv_wd_9(nx, x, 2, par, nout, out);
  });
}

// min(x, na.rm = TRUE) von .wd_min_narm und summary() (op 57 Art 10) -> out 2 (Wert, 1 = kein Wert)
extern "C" SEXP C_ent_min_narm(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("ent_min_narm", 57, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {10};
    return simlev::rv_wd_10(nx, x, 1, par, nout, out);
  });
}

// Kennzahlen gezogener Laufzeiten von summary() und print() eines Horizonts (op 57 Art 11) -> out 5 (Mittel, Median,
// 0,9-Quantil, kleinster, groesster Wert)
extern "C" SEXP C_ent_draw_stats(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("ent_draw_stats", 57, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {11};
    return simlev::rv_wd_11(nx, x, 1, par, nout, out);
  });
}

// Kirchensteuer als Anteil von withdrawal_simulation (op 57 Art 12): satz in Prozent, NaN = keine Angabe -> out 1
extern "C" SEXP C_ent_church_share(SEXP s_satz, SEXP s_nout) {
  return sl::rv_call("ent_church_share", 57, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[2] = {12, sl::as_double(s_satz)};
    return simlev::rv_wd_12(0, nullptr, 2, par, nout, out);
  });
}

// reale Renditen bzw. Jahresprodukte von .annual_real (op 57 Art 14): x = (R, I) je nr x nc -> out ny nc
extern "C" SEXP C_ent_real_returns(SEXP s_x, SEXP s_nr, SEXP s_nc, SEXP s_ppy, SEXP s_nout) {
  return sl::rv_call("ent_real_returns", 57, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {14, sl::as_double(s_nr), sl::as_double(s_nc), sl::as_double(s_ppy)};
    return simlev::rv_wd_14(nx, x, 4, par, nout, out);
  });
}

// Konsumzeilen der Zusammenfassung von summary() (op 57 Art 15): last letztes Jahr -> out mindestens m + 1 (Zahl m,
// Jahre 1, 10, 20, ..., last)
extern "C" SEXP C_ent_consumption_rows(SEXP s_last, SEXP s_nout) {
  return sl::rv_call("ent_consumption_rows", 57, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[2] = {15, sl::as_double(s_last)};
    return simlev::rv_wd_15(0, nullptr, 2, par, nout, out);
  });
}
