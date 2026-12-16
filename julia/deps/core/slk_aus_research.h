// core/slk_aus_research.h
// Rechenkerne der Auswertung , reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_aus.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_aus.cpp).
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
// Inhalt:     rv_twr, rv_oa_ymd; Rechenarten des Bereichs: rv_op_37 (result_index, .dashboard_returns), rv_da_0 bis
//             rv_da_4 (.da_deflate, .da_mwrr, Kaeufe und Verkaeufe, Saisonalitaet, Drawdown-Linie), rv_optat_3 und
//             rv_optat_4 (Jahresenden, Matrix und Zusammenfassung von result_heatmap); Bindungen r/src/b_aus.cpp,
//             python/src/_ext_aus.cpp, core/cabi_aus.cpp (Julia julia/src/b_aus.jl).
#ifndef SLK_AUS_RESEARCH_H
#define SLK_AUS_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (ueber slc_gnu_num.h eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gka_rbase.h"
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
#include "slk_kon_research.h"   // rv_dep_rminmax (min()/max() wie R), sl_r_median (op 60 Art 3 und 4)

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
    if (a > 0) slc_r_rowsums(n, a, F, 0, 0, fl); else for (int64_t i = 0; i < n; ++i) fl[i] = 0.0;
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

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

// op 37 (aus_twr; Belegung in core/README.md)
static inline bool rv_op_37(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_37";
  rv_len_(fn, "par", np, 5);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX), a = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_par_(fn, par, 2, par[2] == 0 || par[2] == (double) n, "{0, par[0]}");
  const int64_t nt = (int64_t) par[2];
  const int art = rv_int_(fn, par, 3, 0, 1);
  rv_len_(fn, "x", nx, n + rv_n(n) * a + nt);
  rv_len_(fn, "out", nout, art == 0 ? 2 * n : (n > 1 ? n - 1 : 0) + 2 * n);
  return rv_twr(n, a, nt, x, x + n, x + n + n * a, par[4], art, out);
}

// op 59 Art 0 (rv_da; aus_da_deflate): .da_deflate: Faktor und reale Reihen
static inline bool rv_da_0(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_da";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 10);
  rv_len_(fn, "par", np, 6);
  const int64_t n = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  rv_par_(fn, par, 2, par[2] == 0 || par[2] == (double) n, "{0, par[1]}");
  rv_par_(fn, par, 3, par[3] == 0 || par[3] == (double) n, "{0, par[1]}");
  rv_par_(fn, par, 4, par[4] == 0 || par[4] == (double) n, "{0, par[1]}");
  const int64_t nc = (int64_t) par[2], nw = (int64_t) par[3], nf = (int64_t) par[4];
  rv_len_(fn, "x", nx, 2 * n + nc + nw + nf); rv_len_(fn, "out", nout, 2 + 2 * n + nw + nf);
  const double* d = x; const double* c = x + n; const double* v = c + nc; const double* w = v + n;
  const double* fl = w + nw;
  double* f = out + 2;
  if (nc == 0) {
    const double b = 1 + par[5] / 100;
    for (int64_t i = 0; i < n; ++i) f[i] = sl_r_pow1(b, (d[i] - d[0]) / 365.25);
  } else {
    for (int64_t i = 0; i < n; ++i) f[i] = c[i];
  }
  bool na = false;
  int64_t k = 0;
  for (int64_t i = 0; i < n; ++i) {
    if (f[i] != f[i]) na = true;
    else if (k == 0) k = i + 1;
  }
  for (int64_t q = 2 + n; q < nout; ++q) out[q] = 0;
  out[0] = na ? 1.0 : 0.0; out[1] = (double) k;
  if (na) return true;
  const double c0 = f[0];
  for (int64_t i = 0; i < n; ++i) f[i] = f[i] / c0;
  double* o = out + 2 + n;
  for (int64_t i = 0; i < n; ++i) o[i] = v[i] / f[i];
  for (int64_t i = 0; i < nw; ++i) o[n + i] = w[i] / f[i];
  for (int64_t i = 0; i < nf; ++i) o[n + nw + i] = fl[i] / f[i];
  return true;
}

// op 59 Art 1 (rv_da; aus_da_mwrr): .da_mwrr: CAGR oder Eingaben von .xirr_rate
static inline bool rv_da_1(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_da";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 10);
  rv_len_(fn, "par", np, 4);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), nf = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * n + nf); rv_len_(fn, "out", nout, 5 + 2 * n);
  const double* d = x; const double* w = x + n; const double* fl = w + n;
  const double start = par[3];
  double* t = out + 5; double* a = out + 5 + n;
  for (int64_t q = 0; q < nout; ++q) out[q] = 0;
  out[1] = SIMLEV_NA;
  if (n < 2) return true;                                     // Code 0: NA
  for (int64_t i = 0; i < n; ++i) t[i] = (d[i] - d[0]) / 365.25;
  const double horizon = t[n - 1], end = w[n - 1];
  out[2] = horizon; out[3] = end;
  int64_t m = 0;
  for (int64_t i = 1; i < n; ++i) {
    const double z = nf == n ? fl[i] : 0.0;
    if (z == z && z != 0) { t[m] = t[i]; a[m] = z; ++m; }
  }
  if (m == 0) {
    for (int64_t i = 0; i < n; ++i) t[i] = 0;
    const double c[3] = {start, horizon, end};
    bool falsch = false, na = false;
    for (int q = 0; q < 3; ++q) {
      if (c[q] != c[q]) na = true;
      else if (!(q < 2 ? c[q] > 0 : c[q] >= 0)) falsch = true;
    }
    if (falsch) return true;                                  // Code 0: NA
    if (na) { out[0] = 3; return true; }                      // Code 3: Bedingung NA (Fehler von if)
    out[0] = 1; out[1] = sl_cagr_q(end / start, horizon);
    return true;
  }
  for (int64_t q = m; q > 0; --q) { t[q] = t[q - 1]; a[q] = a[q - 1]; }
  t[0] = 0; a[0] = start;
  for (int64_t q = m + 1; q < n; ++q) { t[q] = 0; a[q] = 0; }
  out[0] = 2; out[4] = (double) (m + 1);                      // Code 2: .xirr_rate mit m + 1 Zahlungen
  return true;
}

// op 59 Art 2 (rv_da; aus_da_trades): sum(buys) + sum(sells)
static inline bool rv_da_2(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_da";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 10);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
  const int64_t nb = rv_i64_(fn, par, 1, 0, (double) nx);
  out[0] = sl_r_sum(nb, x, 0) + sl_r_sum(nx - nb, x + nb, 0);
  return true;
}

// op 59 Art 3 (rv_da; aus_season_means): colMeans(M[, 1:12], na.rm = TRUE)
static inline bool rv_da_3(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_da";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 10);
  rv_len_(fn, "par", np, 2);
  const int64_t nr = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "out", nout, 12); rv_len_(fn, "x", nx, 12 * nr);
  slc_r_colsums(nr, 12, x, 1, 1, out);
  return true;
}

// op 59 Art 4 (rv_da; aus_dd_line): v / cummax(v) - 1
static inline bool rv_da_4(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_da";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 10);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
  sl_r_cummax(nx, x, out);
  for (int64_t i = 0; i < nx; ++i) out[i] = x[i] / out[i] - 1;
  return true;
}

// op 60 Art 3 (rv_optat; aus_heatmap_ends): result_heatmap: Jahresenden
static inline bool rv_optat_3(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_optat";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
  rv_len_(fn, "par", np, 3);
  const int64_t m = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  rv_len_(fn, "x", nx, 3 * m); rv_len_(fn, "out", nout, 2 * m + 6);
  const double* d = x; const double* fl = x + m; const double* v = x + 2 * m;
  for (int64_t q = 0; q < nout; ++q) out[q] = 0;
  bool jan1 = m > 1;
  std::vector<int64_t> yr((size_t) m);
  std::vector<int> mon((size_t) m);
  for (int64_t i = 0; i < m; ++i) {
    int64_t y; int mo, dd;
    rv_oa_ymd(d[i], &y, &mo, &dd);
    mon[(size_t) i] = mo;
    if (!(mo == 1 && dd == 1)) jan1 = false;
  }
  std::vector<double> dt((size_t) m);
  for (int64_t i = 0; i < m; ++i) {
    dt[(size_t) i] = jan1 ? d[i] - 1 : d[i];
    int mo, dd;
    rv_oa_ymd(dt[(size_t) i], &yr[(size_t) i], &mo, &dd);
  }
  std::vector<double> gaps;
  double prev = d[0];
  for (int64_t i = 1; i < m; ++i) if (fl[i] == 0) { gaps.push_back(d[i] - prev); prev = d[i]; }
  const int64_t ng = (int64_t) gaps.size();
  const double mx = rv_dep_rminmax(ng, gaps.data(), true);
  const double tol = mx < 7 ? mx : 7.0;                       // min(7, max(gaps)) ohne NA
  bool coarse = false;
  if (ng > 0) {
    double md;
    sl_r_median(ng, gaps.data(), 0, 0, &md);
    coarse = md > 7;
  }
  std::vector<int64_t> ys(yr);                                // !anyDuplicated(yr)
  std::sort(ys.begin(), ys.end());
  bool annual = true;
  for (size_t i = 1; i < ys.size(); ++i) if (ys[i] == ys[i - 1]) annual = false;
  const double dec31 = (double) sl_r_days_from_civil(yr[(size_t) (m - 1)], 12, 31);
  const bool last_ok = dec31 - dt[(size_t) (m - 1)] < tol;
  double* ye = out + 4; double* ve = out + 4 + (m + 1);
  int64_t kk = 0;
  int64_t y0; int mo0, d0;
  rv_oa_ymd(d[0], &y0, &mo0, &d0);
  if (!coarse && mo0 == 1 && d0 == 1) { ye[kk] = (double) (yr[0] - 1); ve[kk] = v[0]; ++kk; }
  for (int64_t i = 0; i < m; ++i) {
    if (i + 1 < m && yr[(size_t) (i + 1)] == yr[(size_t) i]) continue;
    const bool ok = (coarse && !annual) ? mon[(size_t) i] == 12 : (i + 1 < m || last_ok);
    if (ok) { ye[kk] = (double) yr[(size_t) i]; ve[kk] = v[i]; ++kk; }
  }
  double ny = 0;
  if (kk > 0) ny = rv_dep_rminmax(kk, ye, true) - rv_dep_rminmax(kk, ye, false);
  out[0] = ng == 0 ? 1 : 0;
  out[1] = ny;
  out[2] = ny < 1 ? 0 : (par[2] < ny ? par[2] : ny);
  out[3] = (double) kk;
  return true;
}

// op 60 Art 4 (rv_optat; aus_heatmap_matrix): result_heatmap: Matrix und Zusammenfassung
static inline bool rv_optat_4(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_optat";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
  rv_len_(fn, "par", np, 4);
  const int64_t k = rv_i64_(fn, par, 1, 1, RV_N_MAX), ny = rv_i64_(fn, par, 2, 1, RV_N_MAX);
  const int64_t H = rv_i64_(fn, par, 3, 1, (double) ny);
  rv_len_(fn, "x", nx, 2 * k); rv_len_(fn, "out", nout, rv_n(ny) * H + 5 * H + ny + 1);
  const double* ye = x; const double* ve = x + k;
  const double y0 = rv_dep_rminmax(k, ye, false);
  std::vector<double> base((size_t) (ny + 1), SIMLEV_NA);
  for (int64_t i = 0; i < k; ++i) {
    const double p = ye[i] - y0;
    if (!(p >= 0 && p <= (double) ny)) return false;
    base[(size_t) p] = ve[i];
  }
  double* M = out;
  for (int64_t q = 0; q < ny * H; ++q) M[q] = SIMLEV_NA;
  for (int64_t i = 0; i < ny; ++i) {
    const int64_t hm = std::min(H, ny - i);
    for (int64_t h = 1; h <= hm; ++h) {
      const double a = base[(size_t) i], b = base[(size_t) (i + h)];
      if (a == a && b == b) M[i + ny * (h - 1)] = sl_cagr_q(b / a, (double) h);
    }
  }
  double* s = out + ny * H;
  int64_t leer = 0;
  std::vector<double> c;
  std::vector<int64_t> neg;
  for (int64_t j = 0; j < H; ++j) {
    c.clear(); neg.clear();
    for (int64_t i = 0; i < ny; ++i) {
      const double a = M[i + ny * j];
      if (a == a) { c.push_back(a); neg.push_back(a < 0 ? 1 : 0); }
    }
    const int64_t nc = (int64_t) c.size();
    if (nc == 0) ++leer;
    s[j] = rv_dep_rminmax(nc, c.data(), false);
    double md;
    sl_r_median(nc, c.data(), 1, 0, &md);
    s[H + j] = md;
    s[2 * H + j] = rv_dep_rminmax(nc, c.data(), true);
    s[3 * H + j] = sl_r_mean_int(nc, neg.data());
    s[4 * H + j] = (double) nc;
  }
  double* yrs = out + ny * H + 5 * H;
  for (int64_t i = 0; i < ny; ++i) yrs[i] = y0 + (double) (i + 1);
  out[nout - 1] = (double) leer;
  return true;
}

}  // namespace

#endif
