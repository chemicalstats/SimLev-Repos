// core/slk_tak_research.h
// Rechenarten der Taktik (Fortschreiben der Teilausdruecke von Regeltexten, gleiche Anteile), reine Rechnung ohne
// R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_tak.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_tak.cpp).
// Kanonisch in core/; R und Python bauen aus
// Byte-fuer-Byte-Kopien in r/src/ bzw. python/src/core/ (core/sync.py
// --write/--check); Aenderungen nur in core/ vornehmen und danach kopieren.
// Julia ruft die Kerne ueber die C-ABI-Huelle core/cabi_tak.cpp auf (julia/src/b_tak.jl) und baut aus der
// Byte-fuer-Byte-Kopie in julia/deps/core/ (libslc, julia/deps/build.jl).
//
// Aufbau wie alle C++-Kerne (slk_iho_core.h): statische Funktionen ueber den Host-Makros SIMLEV_* (Fehler, NA),
// die die einbindende Huelle festlegt (R: simlev_capi.h, Python: _ext_common.h, Julia: cabi_iho.h). par[] in der Belegung aus
// core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
//
// Inhalt:     rv_tsp_2 (Fortschreiben auf alle Zeilen), rv_tsp_3 (gleiche Anteile 1 / n).
#ifndef SLK_TAK_RESEARCH_H
#define SLK_TAK_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (ueber slk_gnu_research.h eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slk_gnu_research.h"

namespace simlev {

// op 62 Art 2 (rv_tsp; tak_rule_win): Fortschreiben auf alle Zeilen
static inline bool rv_tsp_2(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_tsp";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 5);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx + 1);
  int64_t c = 0;
  for (int64_t i = 0; i < nx; ++i) {
    if (x[i] != 0.0) ++c;
    out[i + 1] = c == 0 ? SIMLEV_NA : (double) c;
  }
  out[0] = (double) c;
  return true;
}

// op 62 Art 3 (rv_tsp; tak_equal_shares): gleiche Anteile 1 / n
static inline bool rv_tsp_3(int64_t /* nx */, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_tsp";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 5);
  rv_len_(fn, "par", np, 2);
  rv_len_(fn, "out", nout, rv_i64_(fn, par, 1, 1, RV_N_MAX));
  const double q = 1.0 / (double) nout;
  for (int64_t i = 0; i < nout; ++i) out[i] = q;
  return true;
}
}  // namespace

#endif