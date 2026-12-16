/* core/cabi_gfe.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich GFE (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_iho_core.h"
#include "slk_gfe_research.h"

SIMLEV_C_EXPORT int simlev_c_roll_mean_core(const double* x, int64_t m, int n, double* out) {
    return cabi::run([&] {
        cabi::Vec r = simlev::roll_mean_core(cabi::vec(x, m), n);
        cabi::put(out, m, r.ptr, r.len, "roll_mean_core", "out");
    });
}

SIMLEV_C_EXPORT int simlev_c_roll_cov_core(const double* x, int64_t mx, const double* y, int64_t my, int n,
                                           double* out) {
    return cabi::run([&] {
        cabi::Vec r = simlev::roll_cov_core(cabi::vec(x, mx), cabi::vec(y, my), n);
        cabi::put(out, mx, r.ptr, r.len, "roll_cov_core", "out");
    });
}

/* Rollierendes Maximum (seit 1.6.3; slk_por_research.h, roll_max_core): out[i] = max(x[max(0, i - w + 1) .. i])
 * fuer m Werte, NaN als -Inf; zero 0 (erstes Auftreten, R) bzw. 1 (-0 < +0, Julia). out (m) gehoert dem Aufrufer,
 * der Kern schreibt direkt hinein. w < 1 oder zero nicht 0/1: Code 5 (BADCALL), out unveraendert. */
SIMLEV_C_EXPORT int simlev_c_roll_max_core(const double* x, int64_t m, int64_t w, int zero, double* out) {
    return cabi::run([&] {
        if (m < 0) cabi::badcall("roll_max_core: Laenge negativ");
        if (simlev::roll_max_core(m, x, w, zero, out) != 0)
            cabi::badcall("roll_max_core: Fenster muss >= 1 und zero 0 oder 1 sein");
    });
}
