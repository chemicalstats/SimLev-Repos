// core/slk_gnu_research.h
// Gemeinsame Hilfen der Rechenkerne: Quantil Typ 7, Varianz, Standardabweichung, Maxima, reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_abh.cpp, r/src/b_iba.cpp, r/src/b_por.cpp und r/src/b_ueb.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_abh.cpp, python/src/_ext_iba.cpp, python/src/_ext_por.cpp und python/src/_ext_ueb.cpp).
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
// Inhalt:     quantile7, rv_var, rv_sd, rv_rmax, bst_pmax.
#ifndef SLK_GNU_RESEARCH_H
#define SLK_GNU_RESEARCH_H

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
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gla_linalg.h"
#include "slc_models.h"
#include "slc_gnu_num.h"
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

// Quantil Typ 7 (wie stats::quantile Standard) einer Kopie von x; leer NA. Seit 1.6.3 ueber slc_quantile7
// (slc_gkx_internal.h, auch fuer die Bandbreite in slc_gmo_kde.cpp).
static double quantile7(std::vector<double> x, double p) {
  if (x.empty()) return SIMLEV_NA;
  return slc_quantile7(x.data(), (int64_t) x.size(), p);
}
// var(x) bzw. sd(x) wie stats::var/.sl_sd (use = "everything"): NA bei NA/NaN, sonst sl_r_var
static double rv_var(int64_t n, const double* x) {
  for (int64_t i = 0; i < n; ++i) if (x[i] != x[i]) return SIMLEV_NA;
  return sl_r_var(n, x);
}
static double rv_sd(int64_t n, const double* x) { const double v = rv_var(n, x); return v != v ? v : std::sqrt(v); }

// ---------------------------------------------------------------------------
// Seit 1.7.0: Skalierung der Quantilsregression (.qr_scale, .qr_unscale) und die Bootstrap-Schleifen von sharpe_test,
// overfit_reality_check und tail_regression (bis 1.6.6 rechnete jede Sprache sie selbst, mit einem Kernaufruf je
// Wiederholung). Rechenfolge und Bausteine wie die R-Ruempfe von 1.6.6 (sl_r_mean, sl_r_sum, rv_sd = .sl_sd,
// sl_r_quantile Typ 7, sl_matmul, R's round ueber sl_r_fround); fehlende Werte nach IEEE
// (ein Zustand). Gezogen wird nur aus dem uebergebenen Strom, je Wiederholung genau eine Ziehung (auch wenn die Stichprobe
// entartet ist); die Huellen rechnen auf einer Kopie des Zustands und schreiben ihn nur bei Erfolg zurueck.
// ---------------------------------------------------------------------------

// R's max(x) bzw. pmax ueber die Werte einer Zeile (na.rm = FALSE): fehlend, sobald ein Wert fehlt; leer -Inf
static double rv_rmax(int64_t n, const double* x) {
  double m = -INFINITY;
  for (int64_t i = 0; i < n; ++i) {
    if (x[i] != x[i]) return SIMLEV_NA;
    if (x[i] > m) m = x[i];
  }
  return m;
}
// pmax(x, c) / pmin(x, c) mit fester Zahl c: NaN bleibt
static inline double bst_pmax(double x, double c) { return x != x ? x : (x > c ? x : c); }
}  // namespace

#endif
