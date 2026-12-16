// core/slk_sze_research.h
// Rechenkerne der Szenarien: Risikokennzahlen von scenario_risk , reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_sze.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_sze.cpp).
// Kanonisch in core/; R und Python bauen aus
// Byte-fuer-Byte-Kopien in r/src/ bzw. python/src/core/ (core/sync.py
// --write/--check); Aenderungen nur in core/ vornehmen und danach kopieren.
// Reine Python-Kerne als Rueckfall gibt es seit 1.0.0 nicht mehr.
// Julia ruft die Kerne ueber die C-ABI-Huelle core/cabi_*.cpp auf (simlev_c_*) und baut aus der
// Byte-fuer-Byte-Kopie in julia/deps/core/ (libslc, julia/deps/build.jl); die frueheren Julia-Ports sind entfallen.
//
// Aufbau wie alle C++-Kerne (slk_iho_core.h): statische Funktionen ueber den Sichten
// simlev_host::NumVec/IntVec/NumMat und den Host-Makros SIMLEV_* (Fehler, NA,
// Anlegen der Ergebnisse), die die einbindende Huelle festlegt (R: simlev_capi.h,
// Python: _ext_common.h, Julia: cabi_*.cpp). Die Rechnung ist Zeile fuer Zeile die fruehere aus
// der damaligen R-Huelle research_core.cpp; fuer R setzen die Makros genau die frueheren Aufrufe ein, der
// Compiler erzeugt daher denselben Maschinencode wie vor der Teilung (geprueft per
// Disassemblierung).
//
// Inhalt:     rv_op_25.
#ifndef SLK_SZE_RESEARCH_H
#define SLK_SZE_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (ueber slk_gnu_research.h eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"

#include <vector>
#include <cmath>
#include <algorithm>
#include <numeric>
#include <limits>
#include <climits>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include "slc_gel_elem.h"
#include "slk_gnu_research.h"

namespace simlev {

// ---------------------------------------------------------------------------
// Seit 1.7.0: Kennzahlen von Szenarien und Abhaengigkeit der Sprachen (sze_scenario_risk, abh_dep_rollcor, abh_dep_block; bis 1.6.6 rechnete
// jede Sprache sie selbst: R sze_scenarios.R scenario_risk, abh_dependence.R dependence_analysis). Rechenfolge des R-Rumpfs
// von 1.6.6 mit denselben Bausteinen (sl_r_order, sl_r_cumsum, sl_r_sum, sl_r_var, sl_r_scale, roll_cov_p,
// rv_pw_block); Produkte und Differenzen zweier Eingaben nach IEEE (ein Zustand fehlend).
// ---------------------------------------------------------------------------

// scenario_risk: r Portfoliorendite je Szenario, q Wahrscheinlichkeit; out 8: mean, volatility, var, cvar, q05, q50,
// q95, prob_loss (R: sum(q[r < 0]); eine NA/NaN-Rendite ergibt NA)
static bool rv_scen_risk(int64_t n, const double* r, const double* q, double alpha, double* out) {
  std::vector<int64_t> o((size_t) (n > 0 ? n : 1));
  std::vector<double> qo((size_t) (n + 1)), ro((size_t) (n + 1)), cw((size_t) (n + 1)), t((size_t) (n + 1)),
      pr((size_t) (n + 1));
  int64_t no = 0;
  const int dec = 0;
  if (n > 0 && (slc_r_order(n, 1, r, &dec, 1, o.data(), &no) != 0 || no != n)) return false;
  for (int64_t i = 0; i < n; ++i) { qo[(size_t) i] = q[o[(size_t) i] - 1]; ro[(size_t) i] = r[o[(size_t) i] - 1]; }
  sl_r_cumsum(n, qo.data(), cw.data());
  auto qf = [&](double a) {
    const double g = a - 4 * std::numeric_limits<double>::epsilon() * a;
    for (int64_t i = 0; i < n; ++i) if (cw[(size_t) i] >= g) return ro[(size_t) i];
    return (double) SIMLEV_NA;
  };
  const double va = qf(alpha);
  for (int64_t i = 0; i < n; ++i) {
    const double prev = i == 0 ? 0.0 : cw[(size_t) (i - 1)];
    const double a = alpha - prev;
    const double b = a != a ? a : (a > 0 ? a : 0.0);                      // pmax(0, .)
    const double c = qo[(size_t) i];
    t[(size_t) i] = c != c ? c : (b != b ? b : (b < c ? b : c));           // pmin(q[o], .)
    pr[(size_t) i] = t[(size_t) i] * ro[(size_t) i];
  }
  const double num = -sl_r_sum(n, pr.data(), 0), den = sl_r_sum(n, t.data(), 0);
  for (int64_t i = 0; i < n; ++i) pr[(size_t) i] = q[i] * r[i];
  const double m = sl_r_sum(n, pr.data(), 0);
  for (int64_t i = 0; i < n; ++i) {
    const double d = r[i] - m;
    pr[(size_t) i] = q[i] * (d * d);
  }
  const double v = sl_r_sum(n, pr.data(), 0);
  int64_t k = 0;
  for (int64_t i = 0; i < n; ++i) {
    if (r[i] != r[i]) pr[(size_t) k++] = SIMLEV_NA;
    else if (r[i] < 0) pr[(size_t) k++] = q[i];
  }
  out[0] = m;
  out[1] = std::sqrt(v);
  out[2] = -va;
  out[3] = num / den;
  out[4] = qf(0.05);
  out[5] = qf(0.5);
  out[6] = qf(0.95);
  out[7] = sl_r_sum(k, pr.data(), 0);
  return true;
}

// op 25 (sze_scenario_risk; Belegung in core/README.md)
static inline bool rv_op_25(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_25";
  rv_len_(fn, "par", np, 2);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * n); rv_len_(fn, "out", nout, 8);
  return rv_scen_risk(n, x, x + n, par[1], out);
}
}  // namespace

#endif
