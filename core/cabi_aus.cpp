/* core/cabi_aus.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich AUS (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_aus_research.h"

/* Rechenarten des Bereichs, je Rechenart eine Funktion mit benannten Argumenten
 * (Kern in core/slk_aus_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x, cap_out (Laenge
 * von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Index und Tagesrenditen aus Depotwert und Zahlungen (op 37, result_index und .dashboard_returns): x = (w (n), F (n x
 * a), t (nt, 0 oder n)), art 0 result_index / 1 .dashboard_returns, base -> out 2 n bzw. (n - 1) + 2 n */
SIMLEV_C_EXPORT int simlev_c_aus_twr(const double* x, int64_t n_x, double n, double a, double nt, double art,
                                     double base, double* out, int64_t cap_out) {
    const double par[5] = {n, a, nt, art, base};
    return cabi::rv_run("aus_twr", 37, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_37(n_x, x, 5, par, cap_out, out, nullptr); });
}

/* .da_deflate (op 59 Art 0): x = (Tage (n), Preisindex (nc, 0 oder n), Werte (n), Depotwert (nw), Zahlungen (nf)),
 * inflation (bei nc = 0) -> out 2 + 2 n + nw + nf (Merker NA, erste Zeile mit Wert, Faktor, reale Reihen) */
SIMLEV_C_EXPORT int simlev_c_aus_da_deflate(const double* x, int64_t n_x, double n, double nc, double nw, double nf,
                                            double inflation, double* out, int64_t cap_out) {
    const double par[6] = {0, n, nc, nw, nf, inflation};
    return cabi::rv_run("aus_da_deflate", 59, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_da_0(n_x, x, 6, par, cap_out, out); });
}

/* .da_mwrr (op 59 Art 1): x = (Tage (n), Depotwert (n), Zahlungen (nf)), start -> out 5 + 2 n (Code, CAGR, Horizont,
 * Endwert, Zahl der Zahlungen, Zeiten, Betraege von .xirr_rate) */
SIMLEV_C_EXPORT int simlev_c_aus_da_mwrr(const double* x, int64_t n_x, double n, double nf, double start, double* out,
                                         int64_t cap_out) {
    const double par[4] = {1, n, nf, start};
    return cabi::rv_run("aus_da_mwrr", 59, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_da_1(n_x, x, 4, par, cap_out, out); });
}

/* sum(buys) + sum(sells) (op 59 Art 2): x = (buys (nb), sells) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_aus_da_trades(const double* x, int64_t n_x, double nb, double* out, int64_t cap_out) {
    const double par[2] = {2, nb};
    return cabi::rv_run("aus_da_trades", 59, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_da_2(n_x, x, 2, par, cap_out, out); });
}

/* colMeans(M[, 1:12], na.rm = TRUE) (op 59 Art 3): x = M (nr x 12, spaltenweise) -> out 12 */
SIMLEV_C_EXPORT int simlev_c_aus_season_means(const double* x, int64_t n_x, double nr, double* out, int64_t cap_out) {
    const double par[2] = {3, nr};
    return cabi::rv_run("aus_season_means", 59, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_da_3(n_x, x, 2, par, cap_out, out); });
}

/* v / cummax(v) - 1 (op 59 Art 4) -> out nx */
SIMLEV_C_EXPORT int simlev_c_aus_dd_line(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {4};
    return cabi::rv_run("aus_dd_line", 59, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_da_4(n_x, x, 1, par, cap_out, out); });
}

/* Jahresenden von result_heatmap (op 60 Art 3): x = (Tage (m), filled (m), Werte (m)), max_years -> out 2 m + 6 (ohne
 * Luecken, Jahre, Haltedauer, Zahl k, Jahresenden, Werte) */
SIMLEV_C_EXPORT int simlev_c_aus_heatmap_ends(const double* x, int64_t n_x, double m, double max_years, double* out,
                                              int64_t cap_out) {
    const double par[3] = {3, m, max_years};
    return cabi::rv_run("aus_heatmap_ends", 60, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_optat_3(n_x, x, 3, par, cap_out, out); });
}

/* Matrix und Zusammenfassung von result_heatmap (op 60 Art 4): x = (Jahresenden (k), Werte (k)), ny Jahre, H
 * Haltedauern -> out ny H + 5 H + ny + 1 */
SIMLEV_C_EXPORT int simlev_c_aus_heatmap_matrix(const double* x, int64_t n_x, double k, double ny, double H,
                                                double* out, int64_t cap_out) {
    const double par[4] = {4, k, ny, H};
    return cabi::rv_run("aus_heatmap_matrix", 60, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_optat_4(n_x, x, 4, par, cap_out, out); });
}
