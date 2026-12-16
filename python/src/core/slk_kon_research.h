// core/slk_kon_research.h
// Rechenkerne der Datenaufbereitung (research_vec), reine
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
// Inhalt:     rv_mean_cnt, rv_dep_rminmax, rv_op_40.
#ifndef SLK_KON_RESEARCH_H
#define SLK_KON_RESEARCH_H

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
// mean(<logisch>) mit cnt wahren von n Werten (ganzzahlige Summe genau, / n in double; wie sl_r_mean_int)
static inline double rv_mean_cnt(int64_t cnt, int64_t n) { return (double) cnt / (double) n; }

// .ls_summary: Gleichstand |adv| <= tol max(1, |adv|) (sl_near_eq3, NA bei NA), Gewinne adv > 0 ohne Gleichstand,
// Verluste adv < 0 ohne Gleichstand (dreiwertig wie R's &). out 6: Anteil der Gewinne (mean einer logischen Folge,
// NA bei NA), mean, median, Mittel der Gewinne, Mittel der Verluste (NA ohne Treffer bzw. bei NA unter den Treffern),
// Merker 1 bzw. 2 = R bricht beim Mittel der Gewinne bzw. Verluste ab (if (any(·)) ohne TRUE, aber mit NA: "missing
// value where TRUE/FALSE needed").
static void rv_ls_summary(int64_t n, const double* adv, double tol, double* out) {
  std::vector<signed char> win((std::size_t) n), lose((std::size_t) n);
  int64_t cw = 0;
  bool wna = false;
  for (int64_t i = 0; i < n; ++i) {
    const int e = sl_near_eq3(adv[i], 0.0, tol);                 // 1, 0, -1 (NA)
    const int nt = e < 0 ? -1 : !e;                               // !tie
    const int gt = std::isnan(adv[i]) ? -1 : adv[i] > 0, lt = std::isnan(adv[i]) ? -1 : adv[i] < 0;
    auto und = [](int x, int y) { return (x == 0 || y == 0) ? 0 : (x < 0 || y < 0) ? -1 : 1; };
    win[(std::size_t) i] = (signed char) und(gt, nt); lose[(std::size_t) i] = (signed char) und(lt, nt);
    if (win[(std::size_t) i] < 0) wna = true; else cw += win[(std::size_t) i];
  }
  out[0] = wna ? SIMLEV_NA : rv_mean_cnt(cw, n);
  out[1] = sl_r_mean(n, adv);
  double med = SIMLEV_NA;
  if (sl_r_median(n, adv, 0, 0, &med) != 0) med = SIMLEV_NA;
  out[2] = med;
  out[5] = 0;
  auto teil = [&](const std::vector<signed char>& f, double* o, double code) {
    bool any_t = false, any_na = false;
    std::vector<double> v;
    for (int64_t i = 0; i < n; ++i) {
      if (f[(std::size_t) i] == 1) { any_t = true; v.push_back(adv[i]); }
      else if (f[(std::size_t) i] < 0) { any_na = true; v.push_back(SIMLEV_NA); }
    }
    if (any_t) *o = sl_r_mean((int64_t) v.size(), v.data());
    else { *o = SIMLEV_NA; if (any_na && out[5] == 0) out[5] = code; }
  };
  teil(win, out + 3, 1);
  if (out[5] == 0) teil(lose, out + 4, 2); else out[4] = SIMLEV_NA;
}

// op 58: uebrige Rechnungen von dependence, regimes und vine, par[0] = Art (Beschreibung bei research_vec). Bausteine
// wie in R: rank() ueber sl_r_rank, cut()/.bincode ueber sl_r_cut_n/sl_r_bincode, order() ueber sl_r_order, sum()
// ueber sl_r_sum, sd() ueber rv_sd, log() ueber sl_r_log1, Blocklaenge ueber rv_block_length (op 31), Viterbi ueber
// sl_hmm_viterbi; max()/min() wie R (fehlend, sobald ein Wert fehlt, sonst das erste Extrem).
static double rv_dep_rminmax(int64_t n, const double* x, bool is_max) {
  double v = is_max ? -INFINITY : INFINITY;
  bool nan = false, upd = false;
  for (int64_t i = 0; i < n; ++i) {
    const double a = x[i];
    if (a != a) {
      if (!nan) { v = a; nan = true; }
      continue;
    }
    if (nan) continue;
    if (!upd || (is_max ? a > v : a < v)) { v = a; upd = true; }
  }
  return v;
}

// research_vec op 40
static inline bool rv_op_40(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  if (np != 2 || nout != 6 || (int64_t) par[0] != nx || nx < 0) return false;
  rv_ls_summary(nx, x, par[1], out);
  return true;
}
}  // namespace

#endif
