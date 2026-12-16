/* core/cabi_sze.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich SZE (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_sze_research.h"

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit benannten
 * Argumenten (Kern in core/slk_sze_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x,
 * cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Risikokennzahlen von scenario_risk (op 25): x = (r, q) je n, Quantile mit Toleranz, CVaR nach Rockafellar und Uryasev
 * -> out 8 (rv_scen_risk) */
SIMLEV_C_EXPORT int simlev_c_sze_scenario_risk(const double* x, int64_t n_x, double n, double alpha, double* out,
                                               int64_t cap_out) {
    const double par[2] = {n, alpha};
    return cabi::rv_run("sze_scenario_risk", 25, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_25(n_x, x, 2, par, cap_out, out, nullptr); });
}
