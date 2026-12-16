/* core/cabi_ent_research.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich ENT (Rahmen
 * core/cabi_iho.h); eigene Uebersetzungseinheit neben cabi_ent.cpp, damit die Einheit der Entnahmesimulation
 * unveraendert bleibt */
#include "cabi_iho.h"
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

/* Rechenarten des Bereichs, je Rechenart eine Funktion mit benannten Argumenten (Kern
 * in core/slk_ent_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x, cap_out (Laenge von
 * out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* gewichtete Quantile von .wquantile (op 32): x = (x (n1), w (n2), probs (n3)) -> out n3 + 2 (Werte, Code 1 Fehler von
 * if / 2 Fehler von quantile, Merker der Laengenwarnung; rv_wquantile) */
SIMLEV_C_EXPORT int simlev_c_ent_wquantile(const double* x, int64_t n_x, double n1, double n2, double n3,
                                           double* out, int64_t cap_out) {
    const double par[3] = {n1, n2, n3};
    return cabi::rv_run("ent_wquantile", 32, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_32(n_x, x, 3, par, cap_out, out, nullptr); });
}

/* weighted.mean(x, w, na.rm) von .wmean (op 34): x = (x, w) je n, na_rm 0/1 -> out 1 (rv_wmean) */
SIMLEV_C_EXPORT int simlev_c_ent_wmean(const double* x, int64_t n_x, double n, double na_rm, double* out,
                                       int64_t cap_out) {
    const double par[2] = {n, na_rm};
    return cabi::rv_run("ent_wmean", 34, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_34(n_x, x, 2, par, cap_out, out, nullptr); });
}

/* exp_return-Standard aus stock_share von withdrawal_rule (op 57 Art 0) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_ent_exp_return_std(double stock_share, double* out, int64_t cap_out) {
    const double par[2] = {0, stock_share};
    return cabi::rv_run("ent_exp_return_std", 57, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_wd_0(0, nullptr, 2, par, cap_out, out); });
}

/* Anschaffungskosten der offenen Lots von withdrawal_simulation (op 57 Art 1): x = (Stueckzahlen, Kurse,
 * Vorabpauschalen je Lot, Geld je Anlage), na Anlagen, sv Endwert, lots Zahl der Lots je Anlage (na Werte; par[3] ...)
 * -> out 2 (Kosten, Prozent von sv); lots: Laenge n_lots, negativ bzw. NULL bei Laenge > 0 wie x Code 5 */
SIMLEV_C_EXPORT int simlev_c_ent_cost_lots(const double* x, int64_t n_x, double na, double sv, const double* lots,
                                           int64_t n_lots, double* out, int64_t cap_out) {
    return cabi::rv_run("ent_cost_lots", 57, true, x, n_x, out, cap_out, [&] {
        if (n_lots < 0) cabi::badcall("%s: Laenge negativ", "ent_cost_lots");
        if (n_lots > 0 && !lots)
            cabi::badcall("%s: Feld NULL bei Laenge > 0 (lots %lld Werte)", "ent_cost_lots", (long long) n_lots);
        std::vector<double> par((size_t) 3 + (size_t) n_lots);
        par[0] = 1; par[1] = na; par[2] = sv;
        for (int64_t i = 0; i < (int64_t) n_lots; ++i) par[(size_t) (3 + i)] = lots[i];
        return simlev::rv_wd_1(n_x, x, (int64_t) par.size(), par.data(), cap_out, out);
    });
}

/* Anschaffungskosten aus Einzahlungen von withdrawal_simulation (op 57 Art 2): x = Zahlungen, start Startbetrag, sv
 * Endwert -> out 2 (Kosten, Prozent von sv) */
SIMLEV_C_EXPORT int simlev_c_ent_cost_flows(const double* x, int64_t n_x, double start, double sv, double* out,
                                            int64_t cap_out) {
    const double par[3] = {2, start, sv};
    return cabi::rv_run("ent_cost_flows", 57, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_wd_2(n_x, x, 3, par, cap_out, out); });
}

/* alle gleich mit Toleranz (wie all(), NA moeglich) von withdrawal_simulation (op 57 Art 3) -> out 2 (1/0/NA, x[1] / 2)
 * */
SIMLEV_C_EXPORT int simlev_c_ent_all_equal(const double* x, int64_t n_x, double tol, double* out, int64_t cap_out) {
    const double par[2] = {3, tol};
    return cabi::rv_run("ent_all_equal", 57, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_wd_3(n_x, x, 2, par, cap_out, out); });
}

/* Rest des Sparer-Pauschbetrags im ersten Planjahr von withdrawal_simulation (op 57 Art 4): betrag, genutzt -> out 2
 * (Rest bzw. -1, 1 = genutzt) */
SIMLEV_C_EXPORT int simlev_c_ent_saver_allowance(double betrag, double genutzt, double* out, int64_t cap_out) {
    const double par[3] = {4, betrag, genutzt};
    return cabi::rv_run("ent_saver_allowance", 57, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_wd_4(0, nullptr, 3, par, cap_out, out); });
}

/* Inflation p. a. als Faktor je Periode von withdrawal_simulation (op 57 Art 5) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_ent_infl_period(double prozent, double ppy, double* out, int64_t cap_out) {
    const double par[3] = {5, prozent, ppy};
    return cabi::rv_run("ent_infl_period", 57, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_wd_5(0, nullptr, 3, par, cap_out, out); });
}

/* Einkommen je Planjahr von withdrawal_simulation (op 57 Art 6): x = (Beginn, Ende, Betrag) je n, ny = Laenge von out
 * -> out ny */
SIMLEV_C_EXPORT int simlev_c_ent_income_year(const double* x, int64_t n_x, double ny, double n, double* out,
                                             int64_t cap_out) {
    const double par[3] = {6, ny, n};
    return cabi::rv_run("ent_income_year", 57, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_wd_6(n_x, x, 3, par, cap_out, out); });
}

/* Erschoepfungsjahr und Erfolg bis zum Horizont von withdrawal_simulation (op 57 Art 7): x = Perioden (m), bei mit_h 1
 * dahinter Horizonte (m) -> out m bzw. 4 m */
SIMLEV_C_EXPORT int simlev_c_ent_exhaust_year(const double* x, int64_t n_x, double ppy, double m, double mit_h,
                                              double* out, int64_t cap_out) {
    const double par[4] = {7, ppy, m, mit_h};
    return cabi::rv_run("ent_exhaust_year", 57, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_wd_7(n_x, x, 4, par, cap_out, out); });
}

/* Schritt der Bisektion von withdrawal_max_rate (op 57 Art 8): x = (lower, upper) -> out 2 (weiter 1/0, Mitte) */
SIMLEV_C_EXPORT int simlev_c_ent_bisect_step(const double* x, int64_t n_x, double tol, double* out, int64_t cap_out) {
    const double par[2] = {8, tol};
    return cabi::rv_run("ent_bisect_step", 57, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_wd_8(n_x, x, 2, par, cap_out, out); });
}

/* Pfade, deren Horizont das Jahr y enthaelt, von summary() (op 57 Art 9): x = Horizonte -> out nx (1/0) */
SIMLEV_C_EXPORT int simlev_c_ent_horizon_from(const double* x, int64_t n_x, double y, double* out, int64_t cap_out) {
    const double par[2] = {9, y};
    return cabi::rv_run("ent_horizon_from", 57, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_wd_9(n_x, x, 2, par, cap_out, out); });
}

/* min(x, na.rm = TRUE) von .wd_min_narm und summary() (op 57 Art 10) -> out 2 (Wert, 1 = kein Wert) */
SIMLEV_C_EXPORT int simlev_c_ent_min_narm(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {10};
    return cabi::rv_run("ent_min_narm", 57, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_wd_10(n_x, x, 1, par, cap_out, out); });
}

/* Kennzahlen gezogener Laufzeiten von summary() und print() eines Horizonts (op 57 Art 11) -> out 5 (Mittel, Median,
 * 0,9-Quantil, kleinster, groesster Wert) */
SIMLEV_C_EXPORT int simlev_c_ent_draw_stats(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {11};
    return cabi::rv_run("ent_draw_stats", 57, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_wd_11(n_x, x, 1, par, cap_out, out); });
}

/* Kirchensteuer als Anteil von withdrawal_simulation (op 57 Art 12): satz in Prozent, NaN = keine Angabe -> out 1 */
SIMLEV_C_EXPORT int simlev_c_ent_church_share(double satz, double* out, int64_t cap_out) {
    const double par[2] = {12, satz};
    return cabi::rv_run("ent_church_share", 57, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_wd_12(0, nullptr, 2, par, cap_out, out); });
}

/* reale Renditen bzw. Jahresprodukte von .annual_real (op 57 Art 14): x = (R, I) je nr x nc -> out ny nc */
SIMLEV_C_EXPORT int simlev_c_ent_real_returns(const double* x, int64_t n_x, double nr, double nc, double ppy,
                                              double* out, int64_t cap_out) {
    const double par[4] = {14, nr, nc, ppy};
    return cabi::rv_run("ent_real_returns", 57, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_wd_14(n_x, x, 4, par, cap_out, out); });
}

/* Konsumzeilen der Zusammenfassung von summary() (op 57 Art 15): last letztes Jahr -> out mindestens m + 1 (Zahl m,
 * Jahre 1, 10, 20, ..., last) */
SIMLEV_C_EXPORT int simlev_c_ent_consumption_rows(double last, double* out, int64_t cap_out) {
    const double par[2] = {15, last};
    return cabi::rv_run("ent_consumption_rows", 57, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_wd_15(0, nullptr, 2, par, cap_out, out); });
}
