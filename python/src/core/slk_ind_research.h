// core/slk_ind_research.h
// Rechenkerne der Indikatoren und Signale (research_vec), reine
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
// Inhalt:     rv_oa_unique, rv_tsp_ema, rv_op_11, rv_op_66.
#ifndef SLK_IND_RESEARCH_H
#define SLK_IND_RESEARCH_H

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

// op 60: uebrige Rechnungen von optimize und analysis_tests, par[0] = Art (Beschreibung bei research_vec). Bausteine
// wie in R: quantile() ueber sl_r_quantile, seq() ueber sl_r_seq_out, .bincode ueber sl_r_bincode, findInterval() ueber
// sl_r_findinterval, median() ueber sl_r_median, mean() logischer Werte ueber sl_r_mean_int, colMeans()/rowSums()/sum()
// ueber sl_r_colsums/sl_r_rowsums/sl_r_sum, round() ueber sl_r_fround, .cagr_q ueber sl_cagr_q, min()/max() wie R ueber
// rv_dep_rminmax, Kalender ueber sl_r_civil_from_days/sl_r_days_from_civil.

// unique() fuer Doubles wie R (erstes Vorkommen; -0 = 0; fehlende Werte ein Wert), danach wahlweise sort() (fehlende
// entfallen, aufsteigend, stabil)
static std::vector<double> rv_oa_unique(int64_t n, const double* x, bool sortieren) {
  std::vector<int64_t> ix;
  int64_t ina = -1;
  for (int64_t i = 0; i < n; ++i) {
    if (x[i] == x[i]) ix.push_back(i);
    else if (ina < 0) ina = i;
  }
  std::stable_sort(ix.begin(), ix.end(), [x](int64_t a, int64_t b) { return x[a] < x[b]; });
  std::vector<int64_t> rep;                                       // erstes Vorkommen je Wert, aufsteigend nach Wert
  for (size_t q = 0; q < ix.size(); ++q) if (q == 0 || !(x[ix[q]] == x[ix[q - 1]])) rep.push_back(ix[q]);
  std::vector<double> u;
  if (sortieren) {
    for (int64_t i : rep) u.push_back(x[i]);
    return u;
  }
  if (ina >= 0) rep.push_back(ina);
  std::sort(rep.begin(), rep.end());
  for (int64_t i : rep) u.push_back(x[i]);
  return u;
}

// op 62: uebrige Rechnungen von signals, tactical, planning und tax_tariff, par[0] = Art (Beschreibung bei
// research_vec). Bausteine wie in R: mean() ueber sl_r_mean, filter(method = "recursive") ueber sl_r_filter_rec, sum()
// ueber sl_r_sum.

// EMA auf v[s, e): Start mit dem Mittel der ersten n Werte (davor NA), danach filter(a v, 1 - a, "recursive") mit
// a = 2 / (n + 1); ohne Platz fuer n Werte bleibt alles NA (out vorher mit NA belegt)
static bool rv_tsp_ema(const double* v, int64_t s, int64_t e, int64_t n, double* out) {
  const int64_t m = e - s;
  if (n < 1 || n > m) return true;
  out[s + n - 1] = sl_r_mean(n, v + s);
  if (n < m) {
    const double a = 2.0 / ((double) n + 1.0), b = 1.0 - a;
    std::vector<double> ax((size_t) (m - n));
    for (int64_t i = 0; i < m - n; ++i) ax[(size_t) i] = a * v[s + n + i];
    const double ini = out[s + n - 1];
    if (sl_r_filter_rec(m - n, ax.data(), 1, &b, &ini, out + s + n) != 0) return false;
  }
  return true;
}

// research_vec op 11
static inline bool rv_op_11(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  if (np != 2) return false;
  const int64_t n = (int64_t) par[0];
  if (n < 0 || nx != 2 * n || nout != 1) return false;
  std::vector<double> w((size_t) n);
  out[0] = sl_num_lrv(n, x, x + n, par[1], w.data());
  return true;
}

// research_vec op 66: Spalten ohne Schwankung (sl_num_flach)
static inline bool rv_op_66(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  if (np != 3) return false;
  const int64_t n = (int64_t) par[0], d = (int64_t) par[1];
  const int art = (int) par[2];
  if (n < 0 || d < 0 || nx != n * d || nout != d || (art != 0 && art != 1)) return false;
  std::vector<double> w((size_t) (n > 0 ? n : 1));
  for (int64_t j = 0; j < d; ++j) {
    const double* c = x + n * j;
    if (art == 1) { out[j] = sl_num_flach_kurse(n, c, w.data()); continue; }
    int64_t k = 0;
    for (int64_t i = 0; i < n; ++i) if (std::isfinite(c[i])) w[(size_t) k++] = c[i];
    out[j] = sl_num_flach(k, w.data());
  }
  return true;
}
}  // namespace

#endif
