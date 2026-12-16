/* core/cabi_stu.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich STU (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_stu_research.h"

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_stu_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Kennzahlen von bootstrap_study_metrics (op 56 Art 3): x = (Drawdowns (nd), Kaeufe (nb), Verkaeufe (ns)) -> out 4
 * (Drawdown-Quantile 0,5 und 0,9, Kaeufe plus Verkaeufe, Merker NA/NaN) */
SIMLEV_C_EXPORT int simlev_c_stu_study_dq(const double* x, int64_t n_x, double nd, double nb, double ns, double* out,
                                          int64_t cap_out) {
    const double par[4] = {3, nd, nb, ns};
    return cabi::rv_run("stu_study_dq", 56, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_boot_3(n_x, x, 4, par, cap_out, out); });
}

/* Niveau einer Rate in Prozent p. a. ueber Kalendertage (op 56 Art 4): x = (Rate (m), Tage (m + 1)) -> out m + 1 */
SIMLEV_C_EXPORT int simlev_c_stu_rate_level(const double* x, int64_t n_x, double m, double* out, int64_t cap_out) {
    const double par[2] = {4, m};
    return cabi::rv_run("stu_rate_level", 56, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_boot_4(n_x, x, 2, par, cap_out, out); });
}

/* bester Hebel (op 61 Art 7): which.max (1-basiert, 0 = kein Wert) und Merker Gleichstand (sl_near_eq3 mit tol) -> out
 * 2 */
SIMLEV_C_EXPORT int simlev_c_stu_lev_best(const double* x, int64_t n_x, double tol, double* out, int64_t cap_out) {
    const double par[2] = {7, tol};
    return cabi::rv_run("stu_lev_best", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_7(n_x, x, 2, par, cap_out, out); });
}

/* Hebelreihe (op 61 Art 8): Werte <= 0 als SL_LEV_MIN -> out nx + 1 (Reihe, Merker NA ohne Wert <= 0) bzw. nx + 2 (dazu
 * Merker Knock-out) */
SIMLEV_C_EXPORT int simlev_c_stu_lev_series(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {8};
    return cabi::rv_run("stu_lev_series", 61, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_ofps_8(n_x, x, 1, par, cap_out, out); });
}
