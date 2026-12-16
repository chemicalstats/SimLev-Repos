/* core/cabi_kon.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich KON (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_kon_research.h"

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_kon_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Zusammenfassung von planning_lumpsum_vs_dca (op 40, .ls_summary): x = adv (n Werte), tol -> out 6 */
SIMLEV_C_EXPORT int simlev_c_kon_ls_summary(const double* x, int64_t n_x, double n, double tol, double* out,
                                            int64_t cap_out) {
    const double par[2] = {n, tol};
    return cabi::rv_run("kon_ls_summary", 40, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_40(n_x, x, 2, par, cap_out, out, nullptr); });
}

/* order(x) (stabil, fehlende zuletzt; op 58 Art 12) -> out nx (1-basiert) */
SIMLEV_C_EXPORT int simlev_c_kon_order_stable(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {12};
    return cabi::rv_run("kon_order_stable", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_12(n_x, x, 1, par, cap_out, out); });
}

/* Zeitraum von series_align (op 59 Art 5): x = (Anfaenge (k), Enden (k), start (ns), end (ne)), common 0/1, mit_start
 * 0/1, mit_end 0/1 -> out 2 (von, bis) */
SIMLEV_C_EXPORT int simlev_c_kon_align_period(const double* x, int64_t n_x, double k, double ns, double ne,
                                              double common, double mit_start, double mit_end, double* out,
                                              int64_t cap_out) {
    const double par[7] = {5, k, ns, ne, common, mit_start, mit_end};
    return cabi::rv_run("kon_align_period", 59, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_da_5(n_x, x, 7, par, cap_out, out); });
}

/* Bezugszeile von series_deflate (op 59 Art 6): x = (Werte (n), Tage (n), Bezugstag (nb, 0 oder 1)) -> out 2 (erste
 * Zeile mit Wert, Bezugszeile; 1-basiert) */
SIMLEV_C_EXPORT int simlev_c_kon_deflate_ref(const double* x, int64_t n_x, double n, double nb, double* out,
                                             int64_t cap_out) {
    const double par[3] = {6, n, nb};
    return cabi::rv_run("kon_deflate_ref", 59, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_da_6(n_x, x, 3, par, cap_out, out); });
}

/* Preisindex vor seinem ersten Datum NA (op 59 Art 7): x = (Werte (n), Tage (n), Tage des Index (m)) -> out n + 2
 * (Werte, erster und letzter Tag des Index) */
SIMLEV_C_EXPORT int simlev_c_kon_index_before(const double* x, int64_t n_x, double n, double m, double* out,
                                              int64_t cap_out) {
    const double par[3] = {7, n, m};
    return cabi::rv_run("kon_index_before", 59, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_da_7(n_x, x, 3, par, cap_out, out); });
}

/* length(b) > 0 && mean(b) >= schwelle (op 59 Art 10): x = b (0/1) -> out 1 (1/0) */
SIMLEV_C_EXPORT int simlev_c_kon_share_true(const double* x, int64_t n_x, double schwelle, double* out, int64_t cap_out) {
    const double par[2] = {10, schwelle};
    return cabi::rv_run("kon_share_true", 59, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_da_10(n_x, x, 2, par, cap_out, out); });
}

/* a * b (op 63 Art 0): x = (a (n), b (n oder 1)) -> out n */
SIMLEV_C_EXPORT int simlev_c_kon_mul(const double* x, int64_t n_x, double n, double* out, int64_t cap_out) {
    const double par[2] = {0, n};
    return cabi::rv_run("kon_mul", 63, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_bcsc_0(n_x, x, 2, par, cap_out, out); });
}

/* Werte <= 0 als NA, NA/NaN bleiben (op 63 Art 1) -> out nx */
SIMLEV_C_EXPORT int simlev_c_kon_nonpos_na(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {1};
    return cabi::rv_run("kon_nonpos_na", 63, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_bcsc_1(n_x, x, 1, par, cap_out, out); });
}

/* r_squared (op 63 Art 2): x = (Korrelation c), m -> out 1 (c * c bei m - 1 > 2, sonst NA) */
SIMLEV_C_EXPORT int simlev_c_kon_r_squared(const double* x, int64_t n_x, double m, double* out, int64_t cap_out) {
    const double par[2] = {2, m};
    return cabi::rv_run("kon_r_squared", 63, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_bcsc_2(n_x, x, 2, par, cap_out, out); });
}

/* drag_per_day (op 63 Art 3): x = (drag) -> out 1 (drag / 100 / 365 * 100) */
SIMLEV_C_EXPORT int simlev_c_kon_drag_day(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {3};
    return cabi::rv_run("kon_drag_day", 63, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_bcsc_3(n_x, x, 1, par, cap_out, out); });
}

/* erste Stelle mit Wert (op 63 Art 4) -> out 1 (1-basiert, 0 = keine) */
SIMLEV_C_EXPORT int simlev_c_kon_first_valid(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {4};
    return cabi::rv_run("kon_first_valid", 63, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_bcsc_4(n_x, x, 1, par, cap_out, out); });
}
