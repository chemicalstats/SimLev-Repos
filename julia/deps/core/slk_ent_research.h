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

// Gleitkomma wie im Pilot (slk_iho_core.h): Abbruch bei -ffast-math; kein
// Zusammenziehen von a * b + c zu fma. Das Pragma steht nur dort, wo der Compiler
// fma ueberhaupt erzeugen kann (__FP_FAST_FMA, etwa aarch64 oder -mfma): auf
// x86-64 ohne FMA ist -ffp-contract=off wirkungslos, das GCC-Pragma optimize
// veraendert dort aber die Codeerzeugung der ganzen Datei (geprueft), und R soll
// denselben Maschinencode wie vor der Teilung ausfuehren. Python baut immer mit
// -ffp-contract=off (setup.py) und setzt SIMLEV_FP_CONTRACT_BY_FLAG; Julia ebenso
// (julia/deps/build.jl, C-ABI-Huelle in libslc).

#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_gel_rbase.h"
#include "slc_gka_rbase.h"
#include "slc_gla_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gop_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gla_linalg.h"
#include "slc_models.h"
#include "slc_gnu_num.h"
#include "slc_gka_kal.h"
#include "slc_kon_kal.h"
#include "slc_por_pf.h"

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
  if (np != 3) return false;
  const int64_t n1 = (int64_t) par[0], n2 = (int64_t) par[1], n3 = (int64_t) par[2];
  if (n1 < 0 || n2 < 0 || n3 < 0 || nx != n1 + n2 + n3 || nout != n3 + 2) return false;
  int code = 0, lw = 0;
  if (!rv_wquantile(n1, x, n2, x + n1, n3, x + n1 + n2, out, &code, &lw)) return false;
  out[n3] = code; out[n3 + 1] = lw;
  return true;
}

// research_vec op 34
static inline bool rv_op_34(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  if (np != 2 || nout != 1) return false;
  if ((int64_t) par[0] < 0 || nx != 2 * (int64_t) par[0]) return false;
  out[0] = rv_wmean((int64_t) par[0], x, x + (int64_t) par[0], par[1] != 0);
  return true;
}

// research_vec op 39
static inline bool rv_op_39(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  if (np != 4) return false;
  const int w = (int) par[0]; const int64_t na = (int64_t) par[1], nb = (int64_t) par[2];
  if (na < 0 || nb < 0 || nx != na + nb) return false;
  const double* a = x; const double* b = x + na;
  const int64_t L = (na > 0 && nb > 0) ? std::max(na, nb) : 0;
  switch (w) {
    case 1: case 2:
      if (nout != L) return false;
      if (na == 1 && nb == 1) out[0] = w == 1 ? sl_pow1m(a[0], b[0]) : sl_cagr_q(a[0], b[0]);
      else for (int64_t i = 0; i < L; ++i)
        out[i] = w == 1 ? sl_r_pow1(1 + a[i % na], b[i % nb]) - 1 : sl_r_pow1(a[i % na], 1 / b[i % nb]) - 1;
      return true;
    case 3: {
      if (nb != 0 || nout != na + 1) return false;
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
      if (nb != 0 || nout != 1) return false;
      std::vector<double> wk((size_t) na);
      out[0] = w == 4 ? sl_geo_ret(na, a, wk.data()) : sl_geo_ann(na, a, par[3], wk.data());
      return true;
    }
    case 6:
      if (nout != L) return false;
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
