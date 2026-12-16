/* core/cabi_gmo.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich GMO (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_gmo_research.h"

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_gmo_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Bereich der Kerndichte min(x) - cut bw, max(x) + cut bw (op 63 Art 13) -> out 2 */
SIMLEV_C_EXPORT int simlev_c_gmo_kde_range(const double* x, int64_t n_x, double cut, double bw, double* out,
                                           int64_t cap_out) {
    const double par[3] = {13, cut, bw};
    return cabi::rv_run("gmo_kde_range", 63, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_bcsc_13(n_x, x, 3, par, cap_out, out); });
}
