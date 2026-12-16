// core/slk_ind_research.h
// Rechenkerne der Indikatoren und Signale , reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_ind.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_ind.cpp).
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
// Inhalt:     rv_oa_unique, rv_tsp_ema, rv_nw_cov; Rechenarten des Bereichs: rv_op_11 (.sa_lrv), rv_op_66 (Spalten ohne
//             Schwankung), rv_op_12 (.hac_cov), rv_dep_11 (Klassen von cut(seq_len(T), k)), rv_dep_13 (min/max wie R),
//             rv_optat_1 (Bereiche von signal_analysis), rv_tsp_0 (EMA der Signale); Bindungen r/src/b_ind.cpp,
//             python/src/_ext_ind.cpp, core/cabi_ind.cpp (Julia julia/src/b_ind.jl).
#ifndef SLK_IND_RESEARCH_H
#define SLK_IND_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (hier eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gkx_internal.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gnu_num.h"
#include "slc_gla_linalg.h"
#include "slk_gnu_research.h"
#include "slk_kon_research.h"

#include <vector>
#include <cmath>
#include <algorithm>
#include <numeric>
#include <limits>
#include <climits>
#include <cstring>
#include <cstdio>
#include <cstdlib>

namespace simlev {

// Baustein fuer op 60 (rv_oa_unique); op 60 Art 1 (rv_optat_1) steht unten, die uebrigen Arten in slk_ueb_research.h,
// slk_aus_research.h und slk_por_research.h (Meldungen rv_optat): uebrige Rechnungen von
// optimize und analysis_tests, par[0] = Art (Belegung in core/README.md). Bausteine dort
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

// Baustein fuer op 62 (rv_tsp_ema); op 62 Art 0 (rv_tsp_0) steht unten, die uebrigen Arten in slk_gnu_research.h,
// slk_tak_research.h, slk_boo_research.h und slk_sim_research.h (Meldungen rv_tsp): uebrige Rechnungen von
// signals, tactical, planning und tax_tariff, par[0] = Art (Belegung in core/README.md). Bausteine dort wie in R: mean() ueber sl_r_mean, filter(method = "recursive") ueber sl_r_filter_rec, sum()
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
    if (slc_r_filter_rec(m - n, ax.data(), 1, &b, &ini, out + s + n) != 0) return false;
  }
  return true;
}

// .hac_cov (Newey-West, Bartlett): Y T x k; lag NaN: floor(4 (T/100)^(2/9)). out k x k; *oob = 1, wenn trunc(lag) >= T
// (R bricht dort mit "subscript out of bounds" ab; die Sprache meldet es)
static void rv_nw_cov(int64_t T, int64_t k, const double* Y, double lag, double* out, int* oob) {
  if (lag != lag) lag = std::floor(4 * sl_r_pow1((double) T / 100, 2.0 / 9.0));
  const int64_t nl = lag >= 1 ? (int64_t) lag : 0;
  *oob = nl >= T ? 1 : 0;
  if (*oob) { for (int64_t i = 0; i < k * k; ++i) out[i] = SIMLEV_NA; return; }
  std::vector<double> cm((size_t) k), Yc((size_t) (T * k)), A, B, G((size_t) (k * k));
  slc_r_colsums(T, k, Y, 0, 1, cm.data());
  for (int64_t j = 0; j < k; ++j)
    for (int64_t i = 0; i < T; ++i) { const double x = Y[i + T * j]; Yc[(size_t) (i + T * j)] = x - cm[(size_t) j]; }
  slc_crossprod(T, k, k, Yc.data(), Yc.data(), out);
  const double dT = (double) T;
  for (int64_t i = 0; i < k * k; ++i) out[i] = out[i] / dT;
  for (int64_t l = 1; l <= nl; ++l) {
    const int64_t m = T - l;
    A.assign((size_t) (m * k), 0.0); B.assign((size_t) (m * k), 0.0);
    for (int64_t j = 0; j < k; ++j)
      for (int64_t i = 0; i < m; ++i) { A[(size_t) (i + m * j)] = Yc[(size_t) (l + i + T * j)]; B[(size_t) (i + m * j)] = Yc[(size_t) (i + T * j)]; }
    slc_crossprod(m, k, k, A.data(), B.data(), G.data());
    for (int64_t i = 0; i < k * k; ++i) G[(size_t) i] = G[(size_t) i] / dT;
    const double w = 1 - (double) l / (lag + 1);
    for (int64_t c = 0; c < k; ++c)
      for (int64_t r = 0; r < k; ++r) {
        const double g1 = G[(size_t) (r + k * c)], g2 = G[(size_t) (c + k * r)], s = g1 + g2;
        const double t = w * s, o = out[r + k * c];
        out[r + k * c] = o + t;
      }
  }
}

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

// op 11 (ind_sa_lrv; Belegung in core/README.md)
static inline bool rv_op_11(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_11";
  rv_len_(fn, "par", np, 2);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * n); rv_len_(fn, "out", nout, 1);
  std::vector<double> w((size_t) n);
  out[0] = slc_num_lrv(n, x, x + n, par[1], w.data());
  return true;
}

// op 66 (ind_flach; Belegung in core/README.md): Spalten ohne Schwankung (sl_num_flach)
static inline bool rv_op_66(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_66";
  rv_len_(fn, "par", np, 3);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX), d = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  const int art = rv_int_(fn, par, 2, 0, 1);
  rv_len_(fn, "x", nx, rv_n(n) * d); rv_len_(fn, "out", nout, d);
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

// op 12 (ind_hac_cov; Belegung in core/README.md)
static inline bool rv_op_12(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_12";
  rv_len_(fn, "par", np, 3);
  const int64_t T = rv_i64_(fn, par, 0, 1, RV_N_MAX), k = rv_i64_(fn, par, 1, 1, INT_MAX);
  rv_len_(fn, "x", nx, rv_n(T) * k); rv_len_(fn, "out", nout, k * k + 1);
  int oob = 0;
  rv_nw_cov(T, k, x, par[2], out, &oob);
  out[k * k] = oob;
  return true;
}

// op 58 Art 11 (rv_dep; ind_cut_seq): cut(seq_len(T), k): Klassen, Code 1 = cut scheitert
static inline bool rv_dep_11(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 3);
  const int64_t T = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  const double k = par[2];
  rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, T + 1);
  for (int64_t t = 0; t < T; ++t) out[t] = 0;
  out[T] = 1;
  if (T < 1 || !(k >= 2) || !(k + 1 < 2147483648.0)) return true;
  const int64_t nb = (int64_t) (k + 1);
  std::vector<double> v((std::size_t) T), br((std::size_t) nb);
  for (int64_t t = 0; t < T; ++t) v[(std::size_t) t] = (double) (t + 1);
  int leer = 0;
  if (sl_r_cut_n(T, v.data(), nb, 1, 0, br.data(), out, &leer) != SL_CUT_OK || leer) {
    for (int64_t t = 0; t < T; ++t) out[t] = 0;
    return true;
  }
  out[T] = 0;
  return true;
}

// op 58 Art 13 (rv_dep; ind_rminmax): min() bzw. max() wie R
static inline bool rv_dep_13(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
  rv_par_(fn, par, 1, par[1] == 0 || par[1] == 1, "{0, 1}");
  out[0] = rv_dep_rminmax(nx, x, par[1] != 0);
  return true;
}

// op 60 Art 1 (rv_optat; ind_cutb): Bereiche wie cutb() von signal_analysis
static inline bool rv_optat_1(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_optat";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
  rv_len_(fn, "par", np, 4);
  const int64_t n = rv_i64_(fn, par, 1, 1, RV_N_MAX), nb = rv_i64_(fn, par, 3, 0, RV_N_MAX);
  const double k = par[2];
  rv_len_(fn, "x", nx, n + nb); rv_len_(fn, "out", nout, 3 + 2 * n + nb);
  rv_par_(fn, par, 2, nb > 0 || k >= 1, "[1, Inf) ohne Grenzen");
  const int64_t L = n + 1 + nb;
  for (int64_t q = 0; q < nout; ++q) out[q] = 0;
  std::vector<double> br;
  if (nb > 0) {
    br.assign(x + n, x + n + nb);
  } else {
    for (int64_t i = 0; i < n; ++i) if (x[i] != x[i]) return false;   // ohne NA (complete.cases)
    const std::vector<double> u = rv_oa_unique(n, x, true);
    if ((double) u.size() <= k) {
      br.push_back(-INFINITY);
      for (size_t i = 1; i < u.size(); ++i) br.push_back(u[i]);
      br.push_back(INFINITY);
    } else {
      const int64_t np1 = (int64_t) std::ceil(k + 1);
      std::vector<double> p((size_t) np1), q((size_t) np1);
      // seit 1.7.1 Wahrscheinlichkeiten i / (np1 - 1) (bis 1.7.0 seq(0, 1, length.out = np1): 3 * 0.2 ergab
      // 0.6000000000000001, und ein affin umgerechnetes Signal konnte anders eingeteilt werden)
      for (int64_t i = 0; i < np1; ++i) p[(size_t) i] = (double) i / (double) (np1 - 1);
      if (sl_r_quantile(n, x, np1, p.data(), 7, q.data()) != 0) return false;
      br = rv_oa_unique(np1, q.data(), false);
    }
  }
  const int64_t m0 = (int64_t) br.size();
  if (m0 < 1 || m0 > L) return false;
  br[0] = -INFINITY; br[(size_t) (m0 - 1)] = INFINITY;
  std::vector<double> sb;
  for (double b : br) if (b == b) sb.push_back(b);
  std::stable_sort(sb.begin(), sb.end(), [](double a, double b) { return a < b; });
  bool doppelt = false;
  for (size_t i = 1; i < sb.size(); ++i) if (sb[i] == sb[i - 1]) doppelt = true;
  double* ob = out + 2;
  if (doppelt || sb.size() < 2) {                             // Fehler von cut wie bisher: Grenzen vor sort()
    out[0] = 1; out[1] = (double) m0;
    for (int64_t i = 0; i < m0; ++i) ob[i] = br[(size_t) i];
    return true;
  }
  const int64_t m = (int64_t) sb.size();
  out[1] = (double) m;
  for (int64_t i = 0; i < m; ++i) ob[i] = sb[(size_t) i];
  double* code = out + 2 + L;
  sl_r_bincode(n, x, m, sb.data(), 0, 1, code);
  for (int64_t i = 0; i < n; ++i) if (code[i] != code[i]) code[i] = 0;
  return true;
}

// op 62 Art 0 (rv_tsp; ind_sig_ema): EMA der Signale (.sig_ema bzw. .ema)
static inline bool rv_tsp_0(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_tsp";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 5);
  rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, nx);
  for (int64_t i = 0; i < nx; ++i) out[i] = SIMLEV_NA;
  const double nd = par[1];
  if (!(std::fabs(nd) < 9e15)) return true;                   // NA oder riesig: kein Platz, alles NA
  const int64_t n = (int64_t) std::trunc(nd);
  bool inf = par[2] != 0.0;
  for (int64_t i = 0; i < nx && !inf; ++i) inf = std::isinf(x[i]);
  int64_t f = 0;
  while (f < nx && std::isnan(x[f])) ++f;
  if (inf) return rv_tsp_ema(x, f < nx ? f : 0, nx, n, out);  // wie .ema: ab dem ersten vorhandenen Wert
  if (f == nx) return true;
  int64_t e = f;
  while (e < nx && !std::isnan(x[e])) ++e;                    // bis vor den naechsten fehlenden Wert
  return rv_tsp_ema(x, f, e, n, out);
}
}  // namespace

#endif
