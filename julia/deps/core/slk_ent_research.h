// core/slk_ent_research.h
// Rechenkerne der Entnahme (research_vec), reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_iba.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_iba.cpp).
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
// Inhalt:     rv_op_32, rv_op_34, rv_op_39.
#ifndef SLK_ENT_RESEARCH_H
#define SLK_ENT_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (hier eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gkx_internal.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_num.h"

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
#include "slk_boo_research.h"

namespace simlev {

// weighted.mean(x, w, na.rm) (stats:::weighted.mean.default): sum((x * w)[w != 0]) / sum(w) nach x[!is.na(x)]
static double rv_wmean(int64_t n, const double* x, const double* w, bool narm) {
  std::vector<double> pr, wo;
  for (int64_t i = 0; i < n; ++i) {
    if (narm && x[i] != x[i]) continue;
    wo.push_back(w[i]);
    const double u = x[i] * w[i];
    if (w[i] != w[i]) pr.push_back(SIMLEV_NA);          // NA-Index
    else if (w[i] != 0) pr.push_back(u);
  }
  const double num = sl_r_sum((int64_t) pr.size(), pr.data(), 0), den = sl_r_sum((int64_t) wo.size(), wo.data(), 0);
  return num / den;
}

// research_vec op 32
static inline bool rv_op_32(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_32";
  rv_len_(fn, "par", np, 3);
  const int64_t n1 = rv_i64_(fn, par, 0, 0, RV_N_MAX), n2 = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  const int64_t n3 = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, n1 + n2 + n3); rv_len_(fn, "out", nout, n3 + 2);
  int code = 0, lw = 0;
  if (!rv_wquantile(n1, x, n2, x + n1, n3, x + n1 + n2, out, &code, &lw)) return false;
  out[n3] = code; out[n3 + 1] = lw;
  return true;
}

// research_vec op 34
static inline bool rv_op_34(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_34";
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * n);
  out[0] = rv_wmean(n, x, x + n, par[1] != 0);
  return true;
}

// research_vec op 39
static inline bool rv_op_39(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_39";
  rv_len_(fn, "par", np, 4);
  const int w = rv_int_(fn, par, 0, 1, 6);
  const int64_t na = rv_i64_(fn, par, 1, 0, RV_N_MAX), nb = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, na + nb);
  const double* a = x; const double* b = x + na;
  const int64_t L = (na > 0 && nb > 0) ? std::max(na, nb) : 0;
  switch (w) {
    case 1: case 2:
      rv_len_(fn, "out", nout, L);
      if (na == 1 && nb == 1) out[0] = w == 1 ? sl_pow1m(a[0], b[0]) : sl_cagr_q(a[0], b[0]);
      else for (int64_t i = 0; i < L; ++i)
        out[i] = w == 1 ? sl_r_pow1(1 + a[i % na], b[i % nb]) - 1 : sl_r_pow1(a[i % na], 1 / b[i % nb]) - 1;
      return true;
    case 3: {
      rv_par_(fn, par, 2, nb == 0, "{0}"); rv_len_(fn, "out", nout, na + 1);
      int64_t nan = 0;
      if (na == 1) out[0] = sl_log1mr2_n(a[0], &nan);
      else for (int64_t i = 0; i < na; ++i) {
        const double r = a[i], z = (1 - r) * (1 + r), y = sl_r_log1(z);
        if (y != y && z == z) ++nan;
        out[i] = y;
      }
      out[na] = (double) nan;
      return true;
    }
    case 4: case 5: {
      rv_par_(fn, par, 2, nb == 0, "{0}"); rv_len_(fn, "out", nout, 1);
      std::vector<double> wk((size_t) na);
      out[0] = w == 4 ? sl_geo_ret(na, a, wk.data()) : sl_geo_ann(na, a, par[3], wk.data());
      return true;
    }
    case 6:
      rv_len_(fn, "out", nout, L);
      for (int64_t i = 0; i < L; ++i) {
        const int e = sl_near_eq3(a[i % na], b[i % nb], par[3]);
        out[i] = e < 0 ? SIMLEV_NA : (double) e;
      }
      return true;
    default:
      return false;
  }
}
}  // namespace

#endif
