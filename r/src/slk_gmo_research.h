// core/slk_gmo_research.h
// Rechenarten der Modelle (Bereich der Kerndichte), reine Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_gmo.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_gmo.cpp).
// Kanonisch in core/; R und Python bauen aus
// Byte-fuer-Byte-Kopien in r/src/ bzw. python/src/core/ (core/sync.py
// --write/--check); Aenderungen nur in core/ vornehmen und danach kopieren.
// Julia ruft die Kerne ueber die C-ABI-Huelle core/cabi_gmo.cpp auf (julia/src/b_gmo.jl) und baut aus der
// Byte-fuer-Byte-Kopie in julia/deps/core/ (libslc, julia/deps/build.jl).
//
// Aufbau wie alle C++-Kerne (slk_iho_core.h): statische Funktionen ueber den Host-Makros SIMLEV_* (Fehler, NA),
// die die einbindende Huelle festlegt (R: simlev_capi.h, Python: _ext_common.h, Julia: cabi_iho.h). par[] in der Belegung aus
// core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
//
// Inhalt:     rv_bcsc_13 (Bereich der Kerndichte).
#ifndef SLK_GMO_RESEARCH_H
#define SLK_GMO_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (ueber slk_gnu_research.h eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slk_gnu_research.h"

#include <cmath>

namespace simlev {

// op 63 Art 13 (rv_bcsc; gmo_kde_range): Bereich der Kerndichte: min - cut bw, max + cut bw
static inline bool rv_bcsc_13(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 2);
  bool ok = nx > 0;
  for (int64_t i = 0; i < nx && ok; ++i) ok = std::isfinite(x[i]);
  if (!ok) { out[0] = 0; out[1] = 1; return true; }
  double lo = x[0], hi = x[0];
  for (int64_t i = 1; i < nx; ++i) { if (x[i] < lo) lo = x[i]; if (x[i] > hi) hi = x[i]; }
  const double cb = par[1] * par[2];
  out[0] = lo - cb;
  out[1] = hi + cb;
  return true;
}
}  // namespace

#endif
