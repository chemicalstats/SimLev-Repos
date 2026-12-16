/* core/cabi_boo_research.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich BOO (Rahmen
 * core/cabi_iho.h); eigene Uebersetzungseinheit, damit die Einheiten der Bootstrap-Rechnung unveraendert bleiben */
#include "cabi_iho.h"
#include "slk_boo_research.h"

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_boo_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Blocklaenge nach Politis und White von bootstrap_block_length und .pw_block (op 31): x = X (T x k, spaltenweise),
 * umformung 0 keine / 1 Betrag / 2 Quadrat der Abweichung vom Mittel, endlich 0/1 (nur endliche Werte je Spalte) -> out
 * 2 k (je Spalte stationary, circular; rv_block_length) */
SIMLEV_C_EXPORT int simlev_c_boo_block_length(const double* x, int64_t n_x, double T, double k, double umformung,
                                              double endlich, double* out, int64_t cap_out) {
    const double par[4] = {T, k, umformung, endlich};
    return cabi::rv_run("boo_block_length", 31, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_31(n_x, x, 4, par, cap_out, out, nullptr); });
}

/* Wahrscheinlichkeit mit Gewichten von bootstrap_probability (op 33 Form 0): x = (v (n1, 1/0/NA), w (n2)), richtung
 * 0..2 (ohne Wirkung), intervall 0/1 (Wilson-Intervall 95 % dahinter) -> out 6 bzw. 8 (rv_wprob_v, rv_wilson) */
SIMLEV_C_EXPORT int simlev_c_boo_wprob(const double* x, int64_t n_x, double n1, double n2, double richtung,
                                       double intervall, double* out, int64_t cap_out) {
    const double par[5] = {0, n1, n2, richtung, intervall};
    return cabi::rv_run("boo_wprob", 33, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_33(n_x, x, 5, par, cap_out, out, nullptr); });
}

/* Gepaarter Vergleich von summary() einer Studie (op 33 Form 1): x = (a, b, w je n1), n2 = n1, richtung 0 groesser / 1
 * kleiner / 2 neutral, intervall 0/1 (Wilson-Intervall 95 % dahinter) -> out 10 bzw. 12 (rv_wprob_paired, rv_wilson) */
SIMLEV_C_EXPORT int simlev_c_boo_wprob_paired(const double* x, int64_t n_x, double n1, double n2, double richtung,
                                              double intervall, double* out, int64_t cap_out) {
    const double par[5] = {1, n1, n2, richtung, intervall};
    return cabi::rv_run("boo_wprob_paired", 33, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_33(n_x, x, 5, par, cap_out, out, nullptr); });
}

/* Effektive Stichprobengroesse von .calculate_ess (op 42): x = (q (nq), d (nd)), method 0..14 (Verfahren), n, tm 0/1
 * (mit Uebergangsmatrix) -> out 1 (rv_ess) */
SIMLEV_C_EXPORT int simlev_c_boo_ess(const double* x, int64_t n_x, double method, double n, double nq, double nd,
                                     double tm, double* out, int64_t cap_out) {
    const double par[5] = {method, n, nq, nd, tm};
    return cabi::rv_run("boo_ess", 42, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_42(n_x, x, 5, par, cap_out, out, nullptr); });
}

/* Gewichte w / sum(w) * length(w) (op 56 Art 0) -> out nx */
SIMLEV_C_EXPORT int simlev_c_boo_weights(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {0};
    return cabi::rv_run("boo_weights", 56, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_boot_0(n_x, x, 1, par, cap_out, out); });
}

/* Versuche von bootstrap() (op 56 Art 1): x = (Versuche (n), Erfolg 1/0 (n)) -> out 5 (Versuche, Erfolge, ungueltige,
 * Anteil, Prozent) */
SIMLEV_C_EXPORT int simlev_c_boo_tries(const double* x, int64_t n_x, double n, double* out, int64_t cap_out) {
    const double par[2] = {1, n};
    return cabi::rv_run("boo_tries", 56, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_boot_1(n_x, x, 2, par, cap_out, out); });
}

/* haeufigste Laenge, bei Gleichstand die kleinste (op 56 Art 2) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_boo_mode_len(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {2};
    return cabi::rv_run("boo_mode_len", 56, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_boot_2(n_x, x, 1, par, cap_out, out); });
}

/* automatische Blocklaenge von .resolve_auto (op 56 Art 5): x = Bruttorenditen (T x k, spaltenweise), spalte 0
 * stationary / 1 circular -> out 1 */
SIMLEV_C_EXPORT int simlev_c_boo_auto_block(const double* x, int64_t n_x, double T, double k, double spalte,
                                            double* out, int64_t cap_out) {
    const double par[4] = {5, T, k, spalte};
    return cabi::rv_run("boo_auto_block", 56, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_boot_5(n_x, x, 4, par, cap_out, out); });
}

/* Stichprobenmittel (Mittelregel; Drift garch) (op 56 Art 6) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_boo_mean_sample(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {6};
    return cabi::rv_run("boo_mean_sample", 56, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_boot_6(n_x, x, 1, par, cap_out, out); });
}

/* Pruefung des Verfahrens reset (op 56 Art 7, sl_boot_reset_check): x = Bruttorenditen (n x k, spaltenweise) -> out 3
 * (Code, Zeile, Spalte) */
SIMLEV_C_EXPORT int simlev_c_boo_reset_check(const double* x, int64_t n_x, double n, double k, double* out,
                                             int64_t cap_out) {
    const double par[3] = {7, n, k};
    return cabi::rv_run("boo_reset_check", 56, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_boot_7(n_x, x, 3, par, cap_out, out); });
}

/* bootstrap_pooled (op 62 Art 4): x = Laendergewichte (nc) oder leer, years, ppy, periods und L (NaN = nicht gesetzt)
 * -> out nc + 2 (L, Pfadlaenge, Laendergewichte / Summe) */
SIMLEV_C_EXPORT int simlev_c_boo_pooled_setup(const double* x, int64_t n_x, double nc, double years, double ppy,
                                              double periods, double L, double* out, int64_t cap_out) {
    const double par[6] = {4, nc, years, ppy, periods, L};
    return cabi::rv_run("boo_pooled_setup", 62, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_tsp_4(n_x, x, 6, par, cap_out, out); });
}
