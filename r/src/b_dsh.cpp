/* r/src/b_dsh.cpp -- .Call-Hüllen des Bereichs DSH (Registrierung in init.cpp). */

#include "simlev_capi.h"
/* slk_dsh_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne (auch aus
 * slk_gnu_research.h) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "slk_dsh_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_dsh_research.h), je Rechenart eine .Call-Huelle
// mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite in
// R/dsh_plot_dashboard.R)
// ---------------------------------------------------------------------------

// Zahlungen je Tag von .dashboard_returns (op 55 Art 0): x = Zahlungen der a Anlagen hintereinander, n Tage, laengen
// Zahl der Zahlungen je Anlage (a Werte; par[3] ...) -> out n + 2 (Summe je Tag ueber die Anlagen mit Wiederverwendung
// der kuerzeren Laenge wie R, 1 = Zahlungen nach dem Starttag, Zahl der Warnungen der Wiederverwendung)
extern "C" SEXP C_dsh_flows_tag(SEXP s_x, SEXP s_n, SEXP s_a, SEXP s_laengen, SEXP s_nout) {
  return sl::rv_call("dsh_flows_tag", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    sl::NumVec laengen = sl::num_vec(s_laengen);
    std::vector<double> par((size_t) 3 + (size_t) laengen.size());
    par[0] = 0; par[1] = sl::as_double(s_n); par[2] = sl::as_double(s_a);
    for (int64_t i = 0; i < (int64_t) laengen.size(); ++i) par[(size_t) (3 + i)] = laengen.ptr[i];
    return simlev::rv_dash_0(nx, x, (int64_t) par.size(), par.data(), nout, out);
  });
}

// Gesamtrendite von plot.SimLevResult und _tot_ret (op 55 Art 1): sparplan 0/1 (mit Sparplan aus dem Index: index_ende
// - 1, sonst wert_ende / wert_start - 1) -> out 1
extern "C" SEXP C_dsh_total_return(SEXP s_sparplan, SEXP s_index_ende, SEXP s_wert_start, SEXP s_wert_ende,
                                   SEXP s_nout) {
  return sl::rv_call("dsh_total_return", 55, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[5] = {1, sl::as_double(s_sparplan), sl::as_double(s_index_ende), sl::as_double(s_wert_start),
        sl::as_double(s_wert_ende)};
    return simlev::rv_dash_1(0, nullptr, 5, par, nout, out);
  });
}

// Volatilitaet p. a. von plot.SimLevResult und _ann_vol (op 55 Art 2): sd * sqrt(ppy) -> out 1
extern "C" SEXP C_dsh_ann_vol(SEXP s_sd, SEXP s_ppy, SEXP s_nout) {
  return sl::rv_call("dsh_ann_vol", 55, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[3] = {2, sl::as_double(s_sd), sl::as_double(s_ppy)};
    return simlev::rv_dash_2(0, nullptr, 3, par, nout, out);
  });
}

// max(x) wie R von plot.SimLevResult und _max_r (op 55 Art 3) -> out 2 (Wert, 1 = x leer)
extern "C" SEXP C_dsh_max_r(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("dsh_max_r", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {3};
    return simlev::rv_dash_3(nx, x, 1, par, nout, out);
  });
}

// Startkapital von plot.SimLevResult und _stats_sections (op 55 Art 4): invested - sum(x) mit x = Zahlungen am Starttag
// -> out 1
extern "C" SEXP C_dsh_start_capital(SEXP s_x, SEXP s_invested, SEXP s_nout) {
  return sl::rv_call("dsh_start_capital", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {4, sl::as_double(s_invested)};
    return simlev::rv_dash_4(nx, x, 2, par, nout, out);
  });
}

// rollierende Renditen von plot.SimLevResult und _rolling_returns (op 55 Art 5): x = (Renditen (n - 1), Tage (n)),
// jahre Fenster in Jahren (> 0) -> out n + 5 (Fenster in Kalendertagen, erste Zeile, Zahl der Werte, Zahl und Einheit
// des Titels, Werte in Prozent)
extern "C" SEXP C_dsh_rolling(SEXP s_x, SEXP s_n, SEXP s_jahre, SEXP s_nout) {
  return sl::rv_call("dsh_rolling", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {5, sl::as_double(s_n), sl::as_double(s_jahre)};
    return simlev::rv_dash_5(nx, x, 3, par, nout, out);
  });
}

// Monatsrenditen von plot.SimLevResult und _monthly_matrix (op 55 Art 6): x = (Renditen, Jahre, Monate) je n, ny Zahl
// der Jahre -> out ny + 12 ny (Jahre, Matrix Jahre x 12 zeilenweise)
extern "C" SEXP C_dsh_monthly(SEXP s_x, SEXP s_n, SEXP s_ny, SEXP s_nout) {
  return sl::rv_call("dsh_monthly", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {6, sl::as_double(s_n), sl::as_double(s_ny)};
    return simlev::rv_dash_6(nx, x, 3, par, nout, out);
  });
}

// rollierende Korrelation von plot.SimLevResult und _correlation (op 55 Art 7): x = (rx, ry) je m -> out m + 3
// (Fenster, 1 = zeichenbar, Gesamtkorrelation, Werte)
extern "C" SEXP C_dsh_rolling_cor(SEXP s_x, SEXP s_m, SEXP s_nout) {
  return sl::rv_call("dsh_rolling_cor", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {7, sl::as_double(s_m)};
    return simlev::rv_dash_7(nx, x, 2, par, nout, out);
  });
}

// Tagesrenditen in Prozent von plot.SimLevResult und _panel_distribution (op 55 Art 8) -> out n + 2 (Werte, kleinste,
// groesste)
extern "C" SEXP C_dsh_daily_pct(SEXP s_x, SEXP s_n, SEXP s_nout) {
  return sl::rv_call("dsh_daily_pct", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {8, sl::as_double(s_n)};
    return simlev::rv_dash_8(nx, x, 2, par, nout, out);
  });
}

// Verteilung von plot.SimLevResult und _panel_distribution (op 55 Art 9): x = (Renditen (n), Grenzen (nb)) -> out 4 + 2
// nbe - 1 + 200 (Mittel, sd, 1 = sd > 0, Klassenbreite, Grenzen, Zahlen je Klasse, Normaldichte an 100 Stellen)
extern "C" SEXP C_dsh_distribution(SEXP s_x, SEXP s_n, SEXP s_nb, SEXP s_nout) {
  return sl::rv_call("dsh_distribution", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {9, sl::as_double(s_n), sl::as_double(s_nb)};
    return simlev::rv_dash_9(nx, x, 3, par, nout, out);
  });
}

// Betraege von plot.SimLevResult und _format_amount (op 55 Art 10): signif3 0/1 -> out 4 nx (Wert, Stellen, Einheit,
// Zustand)
extern "C" SEXP C_dsh_amount(SEXP s_x, SEXP s_signif3, SEXP s_nout) {
  return sl::rv_call("dsh_amount", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {10, sl::as_double(s_signif3)};
    return simlev::rv_dash_10(nx, x, 2, par, nout, out);
  });
}

// Strategievergleich von plot.SimLevResult und _comparison_rows (op 55 Art 11): x = je Strategie 4 Kennzahlen -> out 16
// (Werte, Differenz, Wertung)
extern "C" SEXP C_dsh_compare(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("dsh_compare", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {11};
    return simlev::rv_dash_11(nx, x, 1, par, nout, out);
  });
}

// Linien je Vorzeichen von plot.SimLevResult und _sign_lines (op 55 Art 12): x = (x (m), Werte (m)) -> out 1 + 3 (2 m -
// 1) (Zahl der Punkte, x, Linie >= 0, Linie < 0)
extern "C" SEXP C_dsh_sign_lines(SEXP s_x, SEXP s_m, SEXP s_nout) {
  return sl::rv_call("dsh_sign_lines", 55, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {12, sl::as_double(s_m)};
    return simlev::rv_dash_12(nx, x, 2, par, nout, out);
  });
}

// Laengen der Zahlungsreihen zusammenfassbar von .dashboard_returns und _chk_flows (op 65 Art 3): laengen Zahl der
// Zahlungen je Anlage (par[1] ...) -> out 1 (1 = der Reihe nach gleich oder 1)
extern "C" SEXP C_dsh_flows_ok(SEXP s_laengen, SEXP s_nout) {
  return sl::rv_call("dsh_flows_ok", 65, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    sl::NumVec laengen = sl::num_vec(s_laengen);
    std::vector<double> par((size_t) 1 + (size_t) laengen.size());
    par[0] = 3;
    for (int64_t i = 0; i < (int64_t) laengen.size(); ++i) par[(size_t) (1 + i)] = laengen.ptr[i];
    return simlev::rv_svix_3(0, nullptr, (int64_t) par.size(), par.data(), nout, out);
  });
}
