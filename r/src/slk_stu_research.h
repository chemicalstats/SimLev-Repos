// core/slk_stu_research.h
// Rechenarten der Studien (Kennzahlen und Raten der Bootstrap-Studie, bester Hebel und Hebelreihe der
// Sensitivitaet), reine Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_stu.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_stu.cpp).
// Kanonisch in core/; R und Python bauen aus
// Byte-fuer-Byte-Kopien in r/src/ bzw. python/src/core/ (core/sync.py
// --write/--check); Aenderungen nur in core/ vornehmen und danach kopieren.
// Julia ruft die Kerne ueber die C-ABI-Huelle core/cabi_stu.cpp auf (julia/src/b_stu.jl) und baut aus der
// Byte-fuer-Byte-Kopie in julia/deps/core/ (libslc, julia/deps/build.jl).
//
// Aufbau wie alle C++-Kerne (slk_iho_core.h): statische Funktionen ueber den Host-Makros SIMLEV_* (Fehler, NA),
// die die einbindende Huelle festlegt (R: simlev_capi.h, Python: _ext_common.h, Julia: cabi_iho.h). par[] in der Belegung aus
// core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
//
// Inhalt:     rv_boot_3 (Kennzahlen der Studie), rv_boot_4 (Niveau einer Rate), rv_ofps_7 (bester Hebel),
//             rv_ofps_8 (Hebelreihe), SL_LEV_MIN.
#ifndef SLK_STU_RESEARCH_H
#define SLK_STU_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (ueber slk_gnu_research.h eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"
#include "slk_gnu_research.h"

#include <vector>
#include <cmath>

namespace simlev {

static const double SL_LEV_MIN = 1e-8;            // Hebelreihe: Werte <= 0 als 1e-8 (Kurs muss positiv sein)

// op 56 Art 3 (rv_boot; stu_study_dq): Kennzahlen: Drawdown-Quantile 0,5/0,9, Handel
static inline bool rv_boot_3(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_boot";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
  rv_len_(fn, "par", np, 4); rv_len_(fn, "out", nout, 4);
  const int64_t nd = rv_i64_(fn, par, 1, 0, RV_N_MAX), nb = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  const int64_t ns = rv_i64_(fn, par, 3, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, nd + nb + ns);
  bool na = false;
  for (int64_t i = 0; i < nd; ++i) if (x[i] != x[i]) { na = true; break; }
  out[0] = out[1] = SIMLEV_NA; out[3] = na ? 1 : 0;
  if (!na && nd > 0) {
    const double p[2] = {0.5, 0.9};
    if (sl_r_quantile(nd, x, 2, p, 7, out) != SL_OK) return false;
  }
  out[2] = sl_r_sum(nb, x + nd, 0) + sl_r_sum(ns, x + nd + nb, 0);
  return true;
}

// op 56 Art 4 (rv_boot; stu_rate_level): Niveau einer Rate in Prozent p. a. ueber Kalendertage
static inline bool rv_boot_4(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_boot";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
  rv_len_(fn, "par", np, 2);
  const int64_t m = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * m + 1); rv_len_(fn, "out", nout, m + 1);
  const double* t = x + m;
  std::vector<double> f((size_t) m + 1);
  f[0] = 1;
  for (int64_t i = 0; i < m; ++i) f[(size_t) i + 1] = sl_r_pow1(1 + x[i] / 100, (t[i + 1] - t[i]) / 365.25);
  sl_r_cumprod(m + 1, f.data(), out);
  return true;
}

// op 61 Art 7 (rv_ofps; stu_lev_best): bester Hebel: which.max und Gleichstand
static inline bool rv_ofps_7(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 2);
  int64_t w = -1;
  for (int64_t i = 0; i < nx; ++i)
    if (x[i] == x[i] && (w < 0 || x[i] > x[w])) w = i;
  out[0] = (double) (w + 1); out[1] = 0;
  if (w < 0) return true;
  int64_t k = 0;
  for (int64_t i = 0; i < nx; ++i) if (sl_near_eq3(x[i], x[w], par[1]) == 1) ++k;
  out[1] = k > 1 ? 1.0 : 0.0;
  return true;
}

// op 61 Art 8 (rv_ofps; stu_lev_series): Hebelreihe: Werte <= 0 als SL_LEV_MIN
static inline bool rv_ofps_8(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 1);
  if (nout != nx + 2) rv_len_(fn, "out", nout, nx + 1);
  bool le = false, na = false;
  for (int64_t i = 0; i < nx; ++i) {
    if (x[i] != x[i]) na = true;
    else if (x[i] <= 0) le = true;
    out[i] = x[i] <= 0 ? SL_LEV_MIN : x[i];
  }
  out[nx] = !le && na ? 1.0 : 0.0;
  if (nout == nx + 2) out[nx + 1] = le ? 1.0 : 0.0;          // seit 1.7.0: Knock-out (ein Wert <= 0)
  return true;
}
}  // namespace

#endif