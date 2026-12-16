/* core/cabi_gla.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich GLA (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_gla_research.h"

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_gla_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Residuen a - b (op 63 Art 12): x = (a, b) -> out nx / 2 */
SIMLEV_C_EXPORT int simlev_c_gla_lsfit_resid(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {12};
    return cabi::rv_run("gla_lsfit_resid", 63, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_bcsc_12(n_x, x, 1, par, cap_out, out); });
}
