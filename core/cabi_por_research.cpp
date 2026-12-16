/* core/cabi_por_research.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich POR (Rahmen
 * core/cabi_iho.h); eigene Uebersetzungseinheit neben cabi_por.cpp, damit die Einheit der Optimierung
 * (Effizienzgrenze, min_cvar) unveraendert bleibt */
#include "cabi_iho.h"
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

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_por_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* p.adjust(p, method, n = M) von .of_p_adjust und .of_p_adjust_log (op 19): x = p bzw. log p, verfahren 1 bonferroni /
 * 2 holm / 3 BY, log_p 0/1 -> out nx (rv_p_adjust) */
SIMLEV_C_EXPORT int simlev_c_por_p_adjust(const double* x, int64_t n_x, double M, double verfahren, double log_p,
                                          double* out, int64_t cap_out) {
    const double par[3] = {M, verfahren, log_p};
    return cabi::rv_run("por_p_adjust", 19, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_19(n_x, x, 3, par, cap_out, out, nullptr); });
}

/* Rang mit Toleranz und erster Punkt am Hoechstwert von .of_rank_tol und .of_which_max_tol (op 20): x = v, j
 * (1-basiert, 0 = keiner), tol -> out 2 (Rang, Index; 0 = NA, -1 = kein Wert; rv_rank_tol) */
SIMLEV_C_EXPORT int simlev_c_por_rank_tol(const double* x, int64_t n_x, double j, double tol, double* out,
                                          int64_t cap_out) {
    const double par[2] = {j, tol};
    return cabi::rv_run("por_rank_tol", 20, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_20(n_x, x, 2, par, cap_out, out, nullptr); });
}

/* historischer CVaR von .cvar_hist (op 26): x = r -> out 2 (Wert, Merker 1 NA/NaN, 2 alpha ausserhalb;
 * sl_num_cvar_hist) */
SIMLEV_C_EXPORT int simlev_c_por_cvar_hist(const double* x, int64_t n_x, double alpha, double* out, int64_t cap_out) {
    const double par[1] = {alpha};
    return cabi::rv_run("por_cvar_hist", 26, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_26(26, n_x, x, 1, par, cap_out, out, nullptr); });
}

/* CDaR der kumulierten, nicht aufgezinsten Rendite von .cdar_hist (op 27): x = r -> out 2 (Wert, Merker 1 NA/NaN, 2
 * alpha ausserhalb; sl_num_cdar_hist) */
SIMLEV_C_EXPORT int simlev_c_por_cdar_hist(const double* x, int64_t n_x, double alpha, double* out, int64_t cap_out) {
    const double par[1] = {alpha};
    return cabi::rv_run("por_cdar_hist", 27, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_26(27, n_x, x, 1, par, cap_out, out, nullptr); });
}

/* Kennzahlen eines Gewichtsvektors von .opt_summary (op 28): x = (w (N), S (N x N), R (T x N; ohne bei nur_gewichte 1))
 * -> out 8 + 2 N + 1 (rv_pf_summary) */
SIMLEV_C_EXPORT int simlev_c_por_opt_summary(const double* x, int64_t n_x, double T, double N, double ppy,
                                             double risk_free, double alpha, double nur_gewichte, double* out,
                                             int64_t cap_out) {
    const double par[6] = {T, N, ppy, risk_free, alpha, nur_gewichte};
    return cabi::rv_run("por_opt_summary", 28, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_28(n_x, x, 6, par, cap_out, out, nullptr); });
}

/* Risikobeitraege von portfolio_risk_contributions (op 29): x = (w, S) bei measure 0 volatility bzw. (w, R) bei 1 cvar
 * -> out 3 N + 5 (rv_risk_contrib) */
SIMLEV_C_EXPORT int simlev_c_por_risk_contrib(const double* x, int64_t n_x, double T, double N, double measure,
                                              double alpha, double* out, int64_t cap_out) {
    const double par[4] = {T, N, measure, alpha};
    return cabi::rv_run("por_risk_contrib", 29, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_29(n_x, x, 4, par, cap_out, out, nullptr); });
}

/* Kennzahlen einer Aufteilung von portfolio_cpcv (op 30): x = r, regel 0 -> out 4 (rv_cpcv_metrics) */
SIMLEV_C_EXPORT int simlev_c_por_cpcv_metrics(const double* x, int64_t n_x, double ppy, double regel, double* out,
                                              int64_t cap_out) {
    const double par[2] = {ppy, regel};
    return cabi::rv_run("por_cpcv_metrics", 30, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_30(n_x, x, 2, par, cap_out, out, nullptr); });
}

/* Zusammenfassung von portfolio_cpcv (op 41): x = (Verfahren, Aufteilung, sharpe, volatility, cdar) je n -> out 9 M + 1
 * (rv_cpcv_summary) */
SIMLEV_C_EXPORT int simlev_c_por_cpcv_summary(const double* x, int64_t n_x, double n, double M, double* out,
                                              int64_t cap_out) {
    const double par[2] = {n, M};
    return cabi::rv_run("por_cpcv_summary", 41, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_41(n_x, x, 2, par, cap_out, out, nullptr); });
}

/* Punkt "Max. Sharpe" der Effizienzgrenze von .front_best und .front_flat (op 51): x = (sharpe, expected_return) je n
 * -> out 2 (Punkt 1-basiert, 0 = keiner; 1 = Sharpe Ratio auf der ganzen Grenze gleich) */
SIMLEV_C_EXPORT int simlev_c_por_front_best(const double* x, int64_t n_x, double n, double* out, int64_t cap_out) {
    const double par[1] = {n};
    return cabi::rv_run("por_front_best", 51, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_51(n_x, x, 1, par, cap_out, out, nullptr); });
}

/* Anlagen ohne Schwankung von .opt_core bzw. .opt_flat (op 52): x = S (N x N), verfahren 0 alle / 1..10 wie
 * opt_weights, regel 0/1 -> out N (1 = ohne Schwankung) */
SIMLEV_C_EXPORT int simlev_c_por_opt_flat(const double* x, int64_t n_x, double N, double verfahren, double regel,
                                          double* out, int64_t cap_out) {
    const double par[3] = {N, verfahren, regel};
    return cabi::rv_run("por_opt_flat", 52, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_52(n_x, x, 3, par, cap_out, out, nullptr); });
}

/* Standard-block von portfolio_optimize(resample) (op 53) -> out 1 (boot_block_std) */
SIMLEV_C_EXPORT int simlev_c_por_block_std(double T, double* out, int64_t cap_out) {
    const double par[1] = {T};
    return cabi::rv_run("por_block_std", 53, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_op_53(0, nullptr, 1, par, cap_out, out, nullptr); });
}

/* which.min bzw. which.max von _which_min und _which_max (op 59 Art 8): maximum 0 min / 1 max -> out 1 (1-basiert, 0 =
 * keiner) */
SIMLEV_C_EXPORT int simlev_c_por_which_minmax(const double* x, int64_t n_x, double maximum, double* out,
                                              int64_t cap_out) {
    const double par[2] = {8, maximum};
    return cabi::rv_run("por_which_minmax", 59, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_da_8(n_x, x, 2, par, cap_out, out); });
}

/* Resampling von portfolio_optimize (op 60 Art 5): x = wb (B x N, spaltenweise) -> out N (colMeans(wb), w / sum(w)) */
SIMLEV_C_EXPORT int simlev_c_por_resample_mean(const double* x, int64_t n_x, double B, double N, double* out,
                                               int64_t cap_out) {
    const double par[3] = {5, B, N};
    return cabi::rv_run("por_resample_mean", 60, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_optat_5(n_x, x, 3, par, cap_out, out); });
}

/* Termine und Fensteranfang von portfolio_rolling (op 60 Art 6): x = (Tage (n), Zeilen (m)), window in Jahren -> out 1
 * + 2 m (Zahl der Termine, Zeilen, Fensteranfang) */
SIMLEV_C_EXPORT int simlev_c_por_rolling_dates(const double* x, int64_t n_x, double n, double m, double window,
                                               double* out, int64_t cap_out) {
    const double par[4] = {6, n, m, window};
    return cabi::rv_run("por_rolling_dates", 60, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_optat_6(n_x, x, 4, par, cap_out, out); });
}

/* Gewichte je Termin und Umschlag von portfolio_rolling (op 60 Art 7): x = M (m x N, spaltenweise) -> out 1 + m N + m
 * (gleiches Gewicht, Gewichte mit NA-Zeilen gleich gewichtet, Umschlag je Termin) */
SIMLEV_C_EXPORT int simlev_c_por_rolling_weights(const double* x, int64_t n_x, double m, double N, double* out,
                                                 int64_t cap_out) {
    const double par[3] = {7, m, N};
    return cabi::rv_run("por_rolling_weights", 60, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_optat_7(n_x, x, 3, par, cap_out, out); });
}

/* (x - mu) ^ 2 von scenario_entropy_pooling (op 63 Art 6) -> out nx */
SIMLEV_C_EXPORT int simlev_c_por_sq_dev(const double* x, int64_t n_x, double mu, double* out, int64_t cap_out) {
    const double par[2] = {6, mu};
    return cabi::rv_run("por_sq_dev", 63, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_bcsc_6(n_x, x, 2, par, cap_out, out); });
}
