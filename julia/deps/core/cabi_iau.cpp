/* core/cabi_iau.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich IAU (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_iau_research.h"

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_iau_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Achsenteilung wie R's pretty (op 65 Art 0): lo, hi, n, min_n -> out (Status, Zahl der Einheiten, Zahl der Marken,
 * Marken; mindestens 3) */
SIMLEV_C_EXPORT int simlev_c_iau_r_pretty(double lo, double hi, double n, double min_n, double* out, int64_t cap_out) {
    const double par[5] = {0, lo, hi, n, min_n};
    return cabi::rv_run("iau_r_pretty", 65, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_svix_0(0, nullptr, 5, par, cap_out, out); });
}
