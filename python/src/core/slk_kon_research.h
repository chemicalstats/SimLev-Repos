// core/slk_kon_research.h
// Rechenkerne der Datenaufbereitung , reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_kon.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_kon.cpp).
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
// Inhalt:     rv_mean_cnt, rv_ls_summary, rv_dep_rminmax; Rechenarten des Bereichs: rv_op_40 (.ls_summary), rv_dep_12
//             (order), rv_da_5 (Zeitraum von series_align), rv_da_6 (Bezugszeile von series_deflate), rv_da_7
//             (Preisindex vor seinem ersten Datum), rv_da_10 (Anteil wahrer Werte), rv_bcsc_0 bis rv_bcsc_4 (Produkt,
//             Werte <= 0 als NA, r_squared, drag_per_day, erste Stelle mit Wert); Bindungen r/src/b_kon.cpp,
//             python/src/_ext_kon.cpp, core/cabi_kon.cpp (Julia julia/src/b_kon.jl).
#ifndef SLK_KON_RESEARCH_H
#define SLK_KON_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (hier eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gkx_internal.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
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

// op 58: uebrige Rechnungen von dependence, regimes und vine, par[0] = Art (Belegung in core/README.md; Art 12 steht
// unten, Art 11 und 13 in slk_ind_research.h, die uebrigen in slk_abh_research.h und slk_reg_research.h). Bausteine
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

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

// op 40 (kon_ls_summary; Belegung in core/README.md)
static inline bool rv_op_40(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_40";
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 6);
  rv_len_(fn, "x", nx, rv_i64_(fn, par, 0, 0, RV_N_MAX));
  rv_ls_summary(nx, x, par[1], out);
  return true;
}

// op 58 Art 12 (rv_dep; kon_order_stable): order(x) (stabil, fehlende zuletzt)
static inline bool rv_dep_12(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
  std::vector<int64_t> o((std::size_t) nx);
  int64_t no = 0;
  const int dec = 0;
  if (nx > 0 && (slc_r_order(nx, 1, x, &dec, 1, o.data(), &no) != SL_OK || no != nx)) return false;
  for (int64_t i = 0; i < nx; ++i) out[i] = (double) o[(std::size_t) i];
  return true;
}

// op 59 Art 5 (rv_da; kon_align_period): Zeitraum von series_align
static inline bool rv_da_5(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_da";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 10);
  rv_len_(fn, "par", np, 7); rv_len_(fn, "out", nout, 2);
  const int64_t k = rv_i64_(fn, par, 1, 1, RV_N_MAX), ns = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  const int64_t ne = rv_i64_(fn, par, 3, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * k + ns + ne);
  const bool common = par[4] != 0;
  double lo = rv_dep_rminmax(k, x, common), hi = rv_dep_rminmax(k, x + k, !common);
  if (par[5] != 0) {
    std::vector<double> z(x + 2 * k, x + 2 * k + ns);
    z.insert(z.begin(), lo);
    lo = rv_dep_rminmax((int64_t) z.size(), z.data(), true);
  }
  if (par[6] != 0) {
    std::vector<double> z(x + 2 * k + ns, x + 2 * k + ns + ne);
    z.insert(z.begin(), hi);
    hi = rv_dep_rminmax((int64_t) z.size(), z.data(), false);
  }
  out[0] = lo; out[1] = hi;
  return true;
}

// op 59 Art 6 (rv_da; kon_deflate_ref): Bezugszeile von series_deflate
static inline bool rv_da_6(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_da";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 10);
  rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 2);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), nb = rv_i64_(fn, par, 2, 0, 1);
  rv_len_(fn, "x", nx, 2 * n + nb);
  const double* c = x; const double* d = x + n;
  int64_t k = 0, b = 0;
  for (int64_t i = 0; i < n && k == 0; ++i) if (c[i] == c[i]) k = i + 1;
  if (nb == 0) b = k;
  else {
    const double bd = x[2 * n];
    double best = 0;
    for (int64_t i = 0; i < n; ++i) {
      const double z = std::fabs(d[i] - bd);
      if (z == z && (b == 0 || z < best)) { b = i + 1; best = z; }
    }
  }
  out[0] = (double) k; out[1] = (double) b;
  return true;
}

// op 59 Art 7 (rv_da; kon_index_before): Preisindex vor seinem ersten Datum NA
static inline bool rv_da_7(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_da";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 10);
  rv_len_(fn, "par", np, 3);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), m = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * n + m); rv_len_(fn, "out", nout, n + 2);
  const double* v = x; const double* d = x + n; const double* fd = x + 2 * n;
  double lo = INFINITY, hi = -INFINITY;
  for (int64_t i = 0; i < m; ++i) {
    if (fd[i] != fd[i]) continue;
    if (fd[i] < lo) lo = fd[i];
    if (fd[i] > hi) hi = fd[i];
  }
  for (int64_t i = 0; i < n; ++i) out[i] = d[i] < lo ? SIMLEV_NA : v[i];
  out[n] = lo; out[n + 1] = hi;
  return true;
}

// op 59 Art 10 (rv_da; kon_share_true): length(b) > 0 && mean(b) >= Schwelle
static inline bool rv_da_10(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_da";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 10);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
  int64_t s = 0;
  for (int64_t i = 0; i < nx; ++i) s += x[i] != 0 ? 1 : 0;
  out[0] = nx > 0 && rv_mean_cnt(s, nx) >= par[1] ? 1.0 : 0.0;
  return true;
}

// op 63 Art 0 (rv_bcsc; kon_mul): a * b (b der Laenge n oder 1)
static inline bool rv_bcsc_0(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 2);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "out", nout, n);
  if (!(n > 0 && nx == n + 1)) rv_len_(fn, "x", nx, 2 * n);
  const bool eins = nx != 2 * n;
  for (int64_t i = 0; i < n; ++i) out[i] = x[i] * x[n + (eins ? 0 : i)];
  return true;
}

// op 63 Art 1 (rv_bcsc; kon_nonpos_na): Werte <= 0 als NA (NA/NaN bleiben)
static inline bool rv_bcsc_1(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
  for (int64_t i = 0; i < nx; ++i) out[i] = (x[i] == x[i] && x[i] <= 0) ? SIMLEV_NA : x[i];
  return true;
}

// op 63 Art 2 (rv_bcsc; kon_r_squared): r_squared: c * c bei m - 1 > 2, sonst NA
static inline bool rv_bcsc_2(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 1); rv_len_(fn, "out", nout, 1);
  out[0] = par[1] - 1 > 2 ? x[0] * x[0] : SIMLEV_NA;
  return true;
}

// op 63 Art 3 (rv_bcsc; kon_drag_day): drag_per_day: drag / 100 / 365 * 100
static inline bool rv_bcsc_3(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "x", nx, 1); rv_len_(fn, "out", nout, 1);
  out[0] = x[0] / 100 / 365 * 100;
  return true;
}

// op 63 Art 4 (rv_bcsc; kon_first_valid): erste Stelle mit Wert (1-basiert, 0 = keine)
static inline bool rv_bcsc_4(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 1);
  out[0] = 0;
  for (int64_t i = 0; i < nx; ++i) if (x[i] == x[i]) { out[0] = (double) (i + 1); break; }
  return true;
}
}  // namespace

#endif
