/* core/cabi_pla_research.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich PLA (Rahmen
 * core/cabi_iho.h); eigene Uebersetzungseinheit neben cabi_pla.cpp, damit die Einheit der Zielplanung (goal_dp,
 * goal_forward) unveraendert bleibt */
#include "cabi_iho.h"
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

/* Rechenarten des Bereichs, je Rechenart eine Funktion mit benannten Argumenten (Kern
 * in core/slk_pla_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x, cap_out (Laenge von
 * out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Raster von planning_goal (op 46): x = (R (S x K), Zahlungen (h)), regel 0 (Obergrenze), h Zahl der Zahlungen -> out 3
 * + n_grid + 2 + K + 1 (goal_grid) */
SIMLEV_C_EXPORT int simlev_c_pla_goal_grid(const double* x, int64_t n_x, double S, double K, double start,
                                           double goal, double n_grid, double regel, double h, double* out,
                                           int64_t cap_out) {
    const double par[7] = {S, K, start, goal, n_grid, regel, h};
    return cabi::rv_run("pla_goal_grid", 46, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_46(n_x, x, 7, par, cap_out, out, nullptr); });
}

/* gezeichnete Gitterwerte von .goal_keep (op 55 Art 13): x = Gitter (n) -> out n (1 gezeichnet, 0 nicht) */
SIMLEV_C_EXPORT int simlev_c_pla_goal_keep(const double* x, int64_t n_x, double n, double goal, double start_value,
                                           double* out, int64_t cap_out) {
    const double par[4] = {13, n, goal, start_value};
    return cabi::rv_run("pla_goal_keep", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_13(n_x, x, 4, par, cap_out, out); });
}

/* Stueckzahl konstant und DCA-Ende von planning_lumpsum_vs_dca (op 61 Art 9): x = (worth, Kurse) je Anlage (m Zeilen),
 * Startwerte (4 je Anlage), DCA-Ende (3), naeherung 1 erzwingt die Naeherung -> out 2 */
SIMLEV_C_EXPORT int simlev_c_pla_ls_dca_end(const double* x, int64_t n_x, double A, double m, double naeherung,
                                            double* out, int64_t cap_out) {
    const double par[4] = {9, A, m, naeherung};
    return cabi::rv_run("pla_ls_dca_end", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_9(n_x, x, 4, par, cap_out, out); });
}

/* a / b bzw. a / b - 1 von planning_lumpsum_vs_dca (op 61 Art 10): x = (a, b), minus_1 0/1 -> out nx / 2 */
SIMLEV_C_EXPORT int simlev_c_pla_ratio(const double* x, int64_t n_x, double minus_1, double* out, int64_t cap_out) {
    const double par[2] = {10, minus_1};
    return cabi::rv_run("pla_ratio", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_10(n_x, x, 2, par, cap_out, out); });
}

/* Starttermine von planning_lumpsum_vs_dca (op 61 Art 13): x = (Tage (n), Kurse (n x A)), last_ok letzter erlaubter
 * Start -> out 1 + 2 n (Zahl m, Monatserste, erste Handelstage) */
SIMLEV_C_EXPORT int simlev_c_pla_ls_start_dates(const double* x, int64_t n_x, double n, double A, double last_ok,
                                                double* out, int64_t cap_out) {
    const double par[4] = {13, n, A, last_ok};
    return cabi::rv_run("pla_ls_start_dates", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_13(n_x, x, 4, par, cap_out, out); });
}

/* Zinsen der offenen Raten von planning_lumpsum_vs_dca (op 61 Art 12): x = (amount, rate, invested (n), Tage (n)),
 * cash_rate in Prozent, M Zahl der Raten -> out 1 */
SIMLEV_C_EXPORT int simlev_c_pla_ls_open_interest(const double* x, int64_t n_x, double n, double cash_rate, double M,
                                                  double* out, int64_t cap_out) {
    const double par[4] = {12, n, cash_rate, M};
    return cabi::rv_run("pla_ls_open_interest", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_12(n_x, x, 4, par, cap_out, out); });
}
