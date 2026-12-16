/* core/cabi_gnu.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich GNU (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_gnu_research.h"

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_gnu_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Schiefe und Kurtosis (op 38): x, na_rm 0/1, excess 0/1, regel 0/1 (Rauschschwelle) -> out 4 (Schiefe, Kurtosis, je
 * Merker NA) */
SIMLEV_C_EXPORT int simlev_c_gnu_moments(const double* x, int64_t n_x, double na_rm, double excess, double regel,
                                         double* out, int64_t cap_out) {
    const double par[3] = {na_rm, excess, regel};
    return cabi::rv_run("gnu_moments", 38, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_38(n_x, x, 3, par, cap_out, out, nullptr); });
}

/* (1 + a)^b - 1 (op 39 Form 1): x = (a, b) mit na bzw. nb Werten, extra ohne Wirkung -> out max(na, nb) (0, wenn eines
 * leer ist) */
SIMLEV_C_EXPORT int simlev_c_gnu_pow1m(const double* x, int64_t n_x, double na, double nb, double extra, double* out,
                                       int64_t cap_out) {
    const double par[4] = {1, na, nb, extra};
    return cabi::rv_run("gnu_pow1m", 39, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_39(n_x, x, 4, par, cap_out, out, nullptr); });
}

/* a^(1 / b) - 1 (op 39 Form 2): x = (a, b) mit na bzw. nb Werten, extra ohne Wirkung -> out max(na, nb) */
SIMLEV_C_EXPORT int simlev_c_gnu_cagr_q(const double* x, int64_t n_x, double na, double nb, double extra, double* out,
                                        int64_t cap_out) {
    const double par[4] = {2, na, nb, extra};
    return cabi::rv_run("gnu_cagr_q", 39, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_39(n_x, x, 4, par, cap_out, out, nullptr); });
}

/* log(1 - a^2) (op 39 Form 3): x = a mit na Werten, nb = 0, extra ohne Wirkung -> out na + 1 (zuletzt die Zahl der NaN)
 * */
SIMLEV_C_EXPORT int simlev_c_gnu_log1mr2(const double* x, int64_t n_x, double na, double nb, double extra, double* out,
                                         int64_t cap_out) {
    const double par[4] = {3, na, nb, extra};
    return cabi::rv_run("gnu_log1mr2", 39, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_39(n_x, x, 4, par, cap_out, out, nullptr); });
}

/* prod(1 + a) - 1 (op 39 Form 4): x = a mit na Werten, nb = 0, extra ohne Wirkung -> out 1 */
SIMLEV_C_EXPORT int simlev_c_gnu_geo_ret(const double* x, int64_t n_x, double na, double nb, double extra, double* out,
                                         int64_t cap_out) {
    const double par[4] = {4, na, nb, extra};
    return cabi::rv_run("gnu_geo_ret", 39, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_39(n_x, x, 4, par, cap_out, out, nullptr); });
}

/* prod(1 + a)^(1 / yrs) - 1 (op 39 Form 5): x = a mit na Werten, nb = 0 -> out 1 */
SIMLEV_C_EXPORT int simlev_c_gnu_geo_ann(const double* x, int64_t n_x, double na, double nb, double yrs, double* out,
                                         int64_t cap_out) {
    const double par[4] = {5, na, nb, yrs};
    return cabi::rv_run("gnu_geo_ann", 39, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_39(n_x, x, 4, par, cap_out, out, nullptr); });
}

/* Vergleich |a - b| <= tol max(1, |a|, |b|) (op 39 Form 6): x = (a, b) mit na bzw. nb Werten -> out max(na, nb) (1, 0,
 * NA) */
SIMLEV_C_EXPORT int simlev_c_gnu_near_eq(const double* x, int64_t n_x, double na, double nb, double tol, double* out,
                                         int64_t cap_out) {
    const double par[4] = {6, na, nb, tol};
    return cabi::rv_run("gnu_near_eq", 39, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_39(n_x, x, 4, par, cap_out, out, nullptr); });
}

/* Hinweise der Handelstage (op 62 Art 1): vektor 0 (x Tagesnummern, k) bzw. 1 (c4, w) -> out 3 */
SIMLEV_C_EXPORT int simlev_c_gnu_werktage(const double* x, int64_t n_x, double vektor, double k, double c4, double w,
                                          double* out, int64_t cap_out) {
    const double par[5] = {1, vektor, k, c4, w};
    return cabi::rv_run("gnu_werktage", 62, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_tsp_1(n_x, x, 5, par, cap_out, out); });
}

/* Wochenendtage (Sa, So) zu Tagesnummern x, nur mit einem Sonntag (op 65 Art 1) -> out nx (0/1) */
SIMLEV_C_EXPORT int simlev_c_gnu_weekend(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {1};
    return cabi::rv_run("gnu_weekend", 65, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_svix_1(n_x, x, 1, par, cap_out, out); });
}
