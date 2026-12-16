// core/slk_aus_research.h
// Rechenkerne der Auswertung (research_vec), reine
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
// Inhalt:     rv_oa_ymd, rv_op_37, rv_op_38.
#ifndef SLK_AUS_RESEARCH_H
#define SLK_AUS_RESEARCH_H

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

// Index und Tagesrenditen aus Depotwert und Zahlungen. art 0 (result_index): fl = rowSums(F) (Summenregel), Index
// = t (nt == n) bzw. Altweg g = c(1, (w[-1] - fl[-1]) / w[-n]), nicht endlich -> 1, cumprod (double); out 2 n:
// base * Index, fl. art 1 (.dashboard_returns, fl in F mit a = 1): Renditen t[-1] / t[-n] - 1 (nt == n) bzw.
// (w[-1] - w[-n] - fl[-1]) / w[-n], nicht endlich -> 0; invested = w[1] + cumsum(c(0, fl[-1])); Index t bzw.
// cumprod(c(1, 1 + r)); out (n - 1) + 2 n (ohne Werte bei n = 0; n = 1: keine Rendite).
static bool rv_twr(int64_t n, int64_t a, int64_t nt, const double* w, const double* F, const double* t, double base,
                   int art, double* out) {
  if (art == 0) {
    double* idx = out;
    double* fl = out + n;
    if (a > 0) sl_r_rowsums(n, a, F, 0, 0, fl); else for (int64_t i = 0; i < n; ++i) fl[i] = 0.0;
    if (nt == n) {
      for (int64_t i = 0; i < n; ++i) idx[i] = t[i];
    } else if (n > 0) {
      std::vector<double> g((std::size_t) n);
      g[0] = 1;
      for (int64_t i = 1; i < n; ++i) {
        const double v = (w[i] - fl[i]) / w[i - 1];
        g[(std::size_t) i] = std::isfinite(v) ? v : 1.0;
      }
      sl_r_cumprod(n, g.data(), idx);
    }
    for (int64_t i = 0; i < n; ++i) idx[i] = base * idx[i];
    return true;
  }
  if (art != 1 || a != 1) return false;
  const double* fl = F;
  const int64_t nr = n > 1 ? n - 1 : 0;
  double* r = out;
  double* inv = out + nr;
  double* tw = inv + n;
  for (int64_t i = 0; i < nr; ++i) {
    double v;
    if (nt == n) v = (t[i + 1] / t[i]) - 1;
    else {
      const double d1 = w[i + 1] - w[i];
      const double d2 = d1 - fl[i + 1];
      v = d2 / w[i];
    }
    r[i] = std::isfinite(v) ? v : 0.0;
  }
  if (n > 0) {
    std::vector<double> c((std::size_t) n), cs((std::size_t) n);
    c[0] = 0;
    for (int64_t i = 1; i < n; ++i) c[(std::size_t) i] = fl[i];
    sl_r_cumsum(n, c.data(), cs.data());
    for (int64_t i = 0; i < n; ++i) inv[i] = w[0] + cs[(std::size_t) i];
    if (nt == n) for (int64_t i = 0; i < n; ++i) tw[i] = t[i];
    else {
      c[0] = 1;
      for (int64_t i = 1; i < n; ++i) c[(std::size_t) i] = 1 + r[i - 1];
      sl_r_cumprod(n, c.data(), tw);
    }
  }
  return true;
}

// Kalenderjahr, Monat und Tag eines Datums (Tage seit 1970-01-01; Bruchteile wie format() abgerundet)
static void rv_oa_ymd(double day, int64_t* y, int* m, int* d) {
  sl_r_civil_from_days((int64_t) std::floor(day), y, m, d);
}

// research_vec op 37
static inline bool rv_op_37(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  if (np != 5) return false;
  const int64_t n = (int64_t) par[0], a = (int64_t) par[1], nt = (int64_t) par[2];
  const int art = (int) par[3];
  if (n < 0 || a < 0 || !(nt == 0 || nt == n) || nx != n + n * a + nt) return false;
  if (nout != (art == 0 ? 2 * n : (n > 1 ? n - 1 : 0) + 2 * n)) return false;
  return rv_twr(n, a, nt, x, x + n, x + n + n * a, par[4], art, out);
}

// research_vec op 38
static inline bool rv_op_38(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  if (np != 3 || nout != 4 || nx < 0 || !(par[2] == 0 || par[2] == 1)) return false;
  std::vector<double> v;
  v.reserve((size_t) nx);
  bool na = false;
  for (int64_t i = 0; i < nx; ++i) {
    if (x[i] != x[i]) { na = true; if (par[0] != 0) continue; }
    v.push_back(x[i]);
  }
  const int64_t n = (int64_t) v.size();
  double sk = SIMLEV_NA, ku = SIMLEV_NA;
  int ls = 1, lk = 1;
  if (!(na && par[0] == 0) && n >= 3) {
    const double m = sl_r_mean(n, v.data()), sd = std::sqrt(sl_r_var(n, v.data()));
    if (std::isfinite(sd) && sd != 0) {
      std::vector<double> w(2 * (size_t) n);
      const double sd0 = par[2] == 1 ? sl_num_sd_eff(n, v.data(), sd) : sd;
      sl_num_moments(n, v.data(), m, sd0 == 0 ? 0.0 : sd, par[1] != 0, &sk, &ls, &ku, &lk, w.data());
    }
  }
  out[0] = ls ? SIMLEV_NA : sk; out[1] = lk ? SIMLEV_NA : ku; out[2] = ls; out[3] = lk;
  return true;
}
}  // namespace

#endif
