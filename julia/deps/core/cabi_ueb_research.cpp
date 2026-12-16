/* core/cabi_ueb_research.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich UEB (Rahmen
 * core/cabi_iho.h); eigene Uebersetzungseinheit neben cabi_ueb.cpp, damit die Einheit der Ueberanpassungstests
 * (PBO, Reality Check, Sharpe-Bootstrap, Walk-Forward) unveraendert bleibt */
#include "cabi_iho.h"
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

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_ueb_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). op 14, 15, 21, 22 mit
 * Kontext cx als letztem Argument (darf NULL sein): Warnungen der Verteilungsbausteine, die Julia danach wie bei
 * den slc-Kernen ausgibt (DependenceCore._cabi_ctx). */

/* Probabilistic Sharpe Ratio von sharpe_probabilistic und .of_psr (op 14): x = r (alle Werte, der Kern nimmt die
 * endlichen), regel 1 Schwelle 1e-10 -> out 2 (psr, 1 = weniger als zwei endliche Werte oder sd nicht ueber der
 * Schwelle); cx (sl_ctx, darf NULL sein): Warnungen der Verteilungsbausteine */
SIMLEV_C_EXPORT int simlev_c_ueb_sharpe_psr(const double* x, int64_t n_x, double benchmark, double ppy, double regel,
                                            double* out, int64_t cap_out, sl_ctx* cx) {
    const double par[3] = {benchmark, ppy, regel};
    return cabi::rv_run("ueb_sharpe_psr", 14, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_14(n_x, x, 3, par, cap_out, out, cx); });
}

/* sharpe_min_track_record (op 15): x = r (endlich) -> out 7 (Merker wie op 14, sharpe, periods, needed_periods,
 * needed_years, available_years, sufficient); cx (sl_ctx, darf NULL sein): Warnungen der Verteilungsbausteine */
SIMLEV_C_EXPORT int simlev_c_ueb_sharpe_min_track(const double* x, int64_t n_x, double target, double prob,
                                                  double ppy, double regel, double* out, int64_t cap_out, sl_ctx* cx) {
    const double par[4] = {target, prob, ppy, regel};
    return cabi::rv_run("ueb_sharpe_min_track", 15, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_15(n_x, x, 4, par, cap_out, out, cx); });
}

/* Kennzahl je Spalte von .of_col_metric (op 16 Form 0): x = R (n x N), metric 0 sharpe / 1 sortino / 2 geometric / 3
 * mean -> out N + 2 (Kennzahlen, Zahl der log1p-NaN bei geometric, Zahl der NA-Varianzterme) */
SIMLEV_C_EXPORT int simlev_c_ueb_col_metric(const double* x, int64_t n_x, double n, double N, double metric,
                                            double* out, int64_t cap_out) {
    const double par[4] = {0, n, N, metric};
    return cabi::rv_run("ueb_col_metric", 16, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_16(n_x, x, 4, par, cap_out, out, nullptr); });
}

/* Kennzahl aus Summen-Statistiken von .of_metric (op 16 Form 1): x = (s1 (m1), Varianzterm bzw. sdn bzw. sl (m2), c1
 * (m3)), n Zahl der Perioden -> out L + 1 (Kennzahlen, Zahl der NA-Varianzterme) */
SIMLEV_C_EXPORT int simlev_c_ueb_of_metric(const double* x, int64_t n_x, double n, double m1, double m2, double m3,
                                           double metric, double* out, int64_t cap_out) {
    const double par[6] = {1, n, m1, m2, m3, metric};
    return cabi::rv_run("ueb_of_metric", 16, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_16(n_x, x, 6, par, cap_out, out, nullptr); });
}

/* Standardabweichung je Spalte von .of_drop_flat (op 17): x = R (n x N) -> out 2 N (sd, Merker ohne Schwankung) */
SIMLEV_C_EXPORT int simlev_c_ueb_col_sd(const double* x, int64_t n_x, double n, double N, double* out,
                                        int64_t cap_out) {
    const double par[2] = {n, N};
    return cabi::rv_run("ueb_col_sd", 17, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_17(n_x, x, 2, par, cap_out, out, nullptr); });
}

/* sharpe_deflated (op 21): x = R (n x N), id gewaehlte Spalte (0 = beste), n_trials NaN = keine Angabe, effective,
 * linear, bailey 0/1, var_sr NaN = keine Angabe, ersatz 0/1 -> out 11 (rv_dsr); cx (sl_ctx, darf NULL sein): Warnungen
 * der Verteilungsbausteine */
SIMLEV_C_EXPORT int simlev_c_ueb_sharpe_deflated(const double* x, int64_t n_x, double n, double N, double id,
                                                 double n_trials, double effective, double linear, double bailey,
                                                 double ppy, double var_sr, double ersatz, double* out,
                                                 int64_t cap_out, sl_ctx* cx) {
    const double par[10] = {n, N, id, n_trials, effective, linear, bailey, ppy, var_sr, ersatz};
    return cabi::rv_run("ueb_sharpe_deflated", 21, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_21(n_x, x, 10, par, cap_out, out, cx); });
}

/* sharpe_haircut (op 22): x = Sharpe Ratios, T Perioden, M Zahl der Tests, normal 0/1, jaehrlich 1: x / sqrt(ppy) je
 * Periode -> out 13 nx (rv_haircut); cx (sl_ctx, darf NULL sein): Warnungen der Verteilungsbausteine */
SIMLEV_C_EXPORT int simlev_c_ueb_sharpe_haircut(const double* x, int64_t n_x, double T, double ppy, double M,
                                                double normal, double jaehrlich, double* out, int64_t cap_out,
                                                sl_ctx* cx) {
    const double par[5] = {T, ppy, M, normal, jaehrlich};
    return cabi::rv_run("ueb_sharpe_haircut", 22, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_22(n_x, x, 5, par, cap_out, out, cx); });
}

/* Plateau von .ps_plateau (op 35): x = (v (n), ptr (n + 1, 0-basierte Anfaenge), idx (m, 1-basiert)), lower_better,
 * isint 0/1, art 1 gewichtet, regel 1 Gleichstand nach dem eigenen Wert -> out 4 n + 1 (rv_ps_plateau) */
SIMLEV_C_EXPORT int simlev_c_ueb_param_plateau(const double* x, int64_t n_x, double n, double m, double lower_better,
                                               double isint, double art, double regel, double* out, int64_t cap_out) {
    const double par[6] = {n, m, lower_better, isint, art, regel};
    return cabi::rv_run("ueb_param_plateau", 35, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_35(n_x, x, 6, par, cap_out, out, nullptr); });
}

/* Blocksummen von overfit_pbo (op 54): x = R (T x N), S Bloecke (Teiler von T), metric 0..3 -> out 5 S N + 5 N
 * (pbo_blocks) */
SIMLEV_C_EXPORT int simlev_c_ueb_pbo_blocks(const double* x, int64_t n_x, double T, double N, double S,
                                            double metric, double* out, int64_t cap_out) {
    const double par[4] = {T, N, S, metric};
    return cabi::rv_run("ueb_pbo_blocks", 54, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_54(n_x, x, 4, par, cap_out, out, nullptr); });
}

/* Zeile der Linie beim besten Wert von .sens_best_line (op 55 Art 14): x = Werte (n), richtung 0 groesser besser / 1
 * kleiner besser / 2 ohne -> out 1 (Zeile 1-basiert, 0 ohne Linie) */
SIMLEV_C_EXPORT int simlev_c_ueb_best_line(const double* x, int64_t n_x, double n, double richtung, double* out,
                                           int64_t cap_out) {
    const double par[3] = {14, n, richtung};
    return cabi::rv_run("ueb_best_line", 55, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dash_14(n_x, x, 3, par, cap_out, out); });
}

/* v[-1] / v[-n] - 1 von .ret_from, sharpe_test und param_search (op 59 Art 9) -> out nx - 1 */
SIMLEV_C_EXPORT int simlev_c_ueb_ratio_m1(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {9};
    return cabi::rv_run("ueb_ratio_m1", 59, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_da_9(n_x, x, 1, par, cap_out, out); });
}

/* ppy aus den Daten von sharpe_min_track_record (op 60 Art 2): x = Tage, nr Zahl der Renditen -> out 1 ((nr - 1) /
 * Spanne in Jahren) */
SIMLEV_C_EXPORT int simlev_c_ueb_ppy_dates(const double* x, int64_t n_x, double nr, double* out, int64_t cap_out) {
    const double par[2] = {2, nr};
    return cabi::rv_run("ueb_ppy_dates", 60, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_optat_2(n_x, x, 2, par, cap_out, out); });
}

/* Spalten mit mindestens einem endlichen Wert von .of_returns (op 61 Art 0): x = R (n x N) -> out N + 1 (Zahl m,
 * Spalten 1-basiert) */
SIMLEV_C_EXPORT int simlev_c_ueb_finite_cols(const double* x, int64_t n_x, double n, double N, double* out,
                                             int64_t cap_out) {
    const double par[3] = {0, n, N};
    return cabi::rv_run("ueb_finite_cols", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_0(n_x, x, 3, par, cap_out, out); });
}

/* R - risk_free / 100 / ppy von .of_returns (op 61 Art 1) -> out nx */
SIMLEV_C_EXPORT int simlev_c_ueb_excess(const double* x, int64_t n_x, double risk_free, double ppy, double* out,
                                        int64_t cap_out) {
    const double par[3] = {1, risk_free, ppy};
    return cabi::rv_run("ueb_excess", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_1(n_x, x, 3, par, cap_out, out); });
}

/* Kennzahlen von overfit_pbo (op 61 Art 2): x = (lambda, is_best, oos_best) je C -> out 4 (Regression 1/0, Zahl ohne
 * Kennzahl, pbo, prob_loss) */
SIMLEV_C_EXPORT int simlev_c_ueb_pbo_stats(const double* x, int64_t n_x, double C, double* out, int64_t cap_out) {
    const double par[2] = {2, C};
    return cabi::rv_run("ueb_pbo_stats", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_2(n_x, x, 2, par, cap_out, out); });
}

/* Druck von overfit_pbo (op 61 Art 3): x = (lambda (nl), oos_best (nb), oos_median (nb)) -> out 3 (Standardfehler,
 * Median der Logits, Anteil OOS vor Median) */
SIMLEV_C_EXPORT int simlev_c_ueb_pbo_print(const double* x, int64_t n_x, double nl, double nb, double pbo,
                                           double n_combos, double* out, int64_t cap_out) {
    const double par[5] = {3, nl, nb, pbo, n_combos};
    return cabi::rv_run("ueb_pbo_print", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_3(n_x, x, 5, par, cap_out, out); });
}

/* Histogramm der Logits der Grafik von overfit_pbo (op 61 Art 4): x = Logits, nb Klassen -> out 4 + nb (lo, hi, Breite,
 * groesste Zahl, Zahlen je Klasse) */
SIMLEV_C_EXPORT int simlev_c_ueb_logit_hist(const double* x, int64_t n_x, double nb, double* out, int64_t cap_out) {
    const double par[2] = {4, nb};
    return cabi::rv_run("ueb_logit_hist", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_4(n_x, x, 2, par, cap_out, out); });
}

/* sort() von overfit_pbo (op 61 Art 5): x ohne NA -> out nx */
SIMLEV_C_EXPORT int simlev_c_ueb_sort(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {5};
    return cabi::rv_run("ueb_sort", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_5_6(n_x, x, 1, par, cap_out, out); });
}

/* order(x, decreasing, na.last) von .of_order (op 61 Art 6): decreasing 0/1, na_last 1 hinten / 0 vorne / -1 entfernen
 * -> out nx + 2 (Zahl m, Zahl der Werte ohne NA, Indizes 1-basiert) */
SIMLEV_C_EXPORT int simlev_c_ueb_order(const double* x, int64_t n_x, double decreasing, double na_last, double* out,
                                       int64_t cap_out) {
    const double par[3] = {6, decreasing, na_last};
    return cabi::rv_run("ueb_order", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_5_6(n_x, x, 3, par, cap_out, out); });
}

/* rho fehlt bzw. rho < 0 von sharpe_deflated (op 61 Art 11) -> out 2 */
SIMLEV_C_EXPORT int simlev_c_ueb_dsr_rho(double rho, double* out, int64_t cap_out) {
    const double par[2] = {11, rho};
    return cabi::rv_run("ueb_dsr_rho", 61, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_ofps_11(0, nullptr, 2, par, cap_out, out); });
}
