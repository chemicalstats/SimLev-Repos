/* core/cabi_tak.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich TAK (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_tak_research.h"

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_tak_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* gleiche Anteile 1 / n von tactical_blend (op 62 Art 3) -> out n */
SIMLEV_C_EXPORT int simlev_c_tak_equal_shares(double n, double* out, int64_t cap_out) {
    const double par[2] = {3, n};
    return cabi::rv_run("tak_equal_shares", 62, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_tsp_3(0, nullptr, 2, par, cap_out, out); });
}
