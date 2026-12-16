// core/slk_ent_research.h
// Rechenkerne der Entnahme , reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_ent_research.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_ent_research.cpp).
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
// Inhalt:     rv_op_32, rv_op_34; Rechenarten rv_wd_0 bis rv_wd_12, rv_wd_14, rv_wd_15.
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

// op 32 (ent_wquantile; Belegung in core/README.md)
static inline bool rv_op_32(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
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

// op 34 (ent_wmean; Belegung in core/README.md)
static inline bool rv_op_34(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_34";
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * n);
  out[0] = rv_wmean(n, x, x + n, par[1] != 0);
  return true;
}


// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

// op 57 Art 0 (rv_wd; ent_exp_return_std): exp_return-Standard aus stock_share
static inline bool rv_wd_0(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
  const double s = par[1];
  out[0] = 5.0 * s / 100 + 1.9 * (1 - s / 100);
  return true;
}

// op 57 Art 1 (rv_wd; ent_cost_lots): Anschaffungskosten der offenen Lots
static inline bool rv_wd_1(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_lmin_(fn, "par", np, 3);
  const int64_t na = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "par", np, 3 + na); rv_len_(fn, "out", nout, 2);
  rv_l nlc = rv_n(0);
  for (int64_t a = 0; a < na; ++a) nlc = nlc + rv_i64_(fn, par, 3 + a, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 3 * nlc + na);
  const int64_t nl = nlc.v;
  const double *u = x, *p = x + nl, *vp = x + 2 * nl, *cash = x + 3 * nl;
  std::vector<double> bs((size_t) na), up;
  int64_t o = 0;
  for (int64_t a = 0; a < na; ++a) {
    const int64_t k = (int64_t) par[3 + a];
    up.assign((size_t) k, 0.0);
    for (int64_t i = 0; i < k; ++i) up[(size_t) i] = u[o + i] * p[o + i];
    bs[(size_t) a] = sl_r_sum(k, up.data(), 0) + sl_r_sum(k, vp + o, 0) + cash[a];
    o += k;
  }
  const double basis = sl_r_sum(na, bs.data(), 0);
  out[0] = basis; out[1] = 100 * basis / par[2];
  return true;
}

// op 57 Art 2 (rv_wd; ent_cost_flows): Anschaffungskosten aus Einzahlungen
static inline bool rv_wd_2(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 2);
  std::vector<double> f((size_t) nx);
  for (int64_t i = 0; i < nx; ++i) f[(size_t) i] = bst_pmax(x[i], 0);
  const double inv = par[1] + sl_r_sum(nx, f.data(), 0);
  out[0] = inv; out[1] = 100 * inv / par[2];
  return true;
}

// op 57 Art 3 (rv_wd; ent_all_equal): alle gleich mit Toleranz (wie all(), NA moeglich)
static inline bool rv_wd_3(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 2); rv_lmin_(fn, "x", nx, 1); rv_len_(fn, "out", nout, 2);
  bool falsch = false, na = false;
  for (int64_t i = 0; i < nx; ++i) {
    const double d = std::fabs(x[i] - x[0]);
    if (d != d) na = true; else if (!(d < par[1])) falsch = true;
  }
  out[0] = falsch ? 0 : (na ? SIMLEV_NA : 1);
  out[1] = x[0] / 2;
  return true;
}

// op 57 Art 4 (rv_wd; ent_saver_allowance): Rest des Sparer-Pauschbetrags im ersten Planjahr
static inline bool rv_wd_4(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 3); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 2);
  const bool used = par[2] > 0;
  out[0] = used ? bst_max2(0, par[1] - par[2]) : -1;
  out[1] = used ? 1 : 0;
  return true;
}

// op 57 Art 5 (rv_wd; ent_infl_period): Inflation p. a. als Faktor je Periode
static inline bool rv_wd_5(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 3); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
  out[0] = sl_r_pow1(1 + par[1] / 100, 1 / par[2]);
  return true;
}

// op 57 Art 6 (rv_wd; ent_income_year): Einkommen je Planjahr
static inline bool rv_wd_6(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 3);
  const int64_t n = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 3 * n);
  rv_par_(fn, par, 1, par[1] == (double) nout, "{Länge von out}");
  const double ny = par[1];
  std::vector<slc_sum> so((size_t) nout);                  // Summen je Jahr nach der Summenregel
  for (int64_t e = 0; e < n; ++e) {
    const double s1 = bst_max2(1, std::ceil(x[e])), e1 = bst_min2(ny, std::floor(x[n + e]));
    if (!(s1 <= e1)) continue;
    for (int64_t k = (int64_t) s1; k <= (int64_t) e1; ++k) so[(size_t) (k - 1)] += x[2 * n + e];
  }
  for (int64_t k = 0; k < nout; ++k) out[k] = so[(size_t) k];
  return true;
}

// op 57 Art 7 (rv_wd; ent_exhaust_year): Erschoepfungsjahr, Erfolg bis zum Horizont
static inline bool rv_wd_7(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 4);
  const double ppy = par[1];
  const int64_t m = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  const bool mit_h = par[3] != 0;
  rv_len_(fn, "x", nx, mit_h ? 2 * m : m); rv_len_(fn, "out", nout, mit_h ? 4 * m : m);
  for (int64_t i = 0; i < m; ++i) {
    const double dy = std::ceil(x[i] / ppy);
    out[i] = dy;
    if (!mit_h) continue;
    const double H = x[m + i];
    const bool nd = dy != dy, frueh = !nd && dy <= H;
    out[m + i] = (nd || dy > H) ? 1 : 0;
    out[2 * m + i] = frueh ? 1 : 0;
    out[3 * m + i] = frueh ? dy : SIMLEV_NA;
  }
  return true;
}

// op 57 Art 8 (rv_wd; ent_bisect_step): Schritt der Bisektion
static inline bool rv_wd_8(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 2); rv_len_(fn, "out", nout, 2);
  out[0] = (x[1] - x[0] > par[1]) ? 1 : 0;
  out[1] = (x[0] + x[1]) / 2;
  return true;
}

// op 57 Art 9 (rv_wd; ent_horizon_from): Pfade, deren Horizont das Jahr y enthaelt
static inline bool rv_wd_9(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, nx);
  for (int64_t i = 0; i < nx; ++i) out[i] = x[i] >= par[1] ? 1 : 0;
  return true;
}

// op 57 Art 10 (rv_wd; ent_min_narm): min(x, na.rm = TRUE)
static inline bool rv_wd_10(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 2);
  double s = INFINITY;
  bool upd = false;
  for (int64_t i = 0; i < nx; ++i) {
    if (x[i] != x[i]) continue;
    if (!upd || x[i] < s) { s = x[i]; upd = true; }
  }
  out[0] = s; out[1] = upd ? 0 : 1;
  return true;
}

// op 57 Art 11 (rv_wd; ent_draw_stats): Kennzahlen gezogener Laufzeiten
static inline bool rv_wd_11(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 1); rv_lmin_(fn, "x", nx, 1); rv_len_(fn, "out", nout, 5);
  std::vector<int64_t> d((size_t) nx);
  double mn = x[0], mx = x[0];
  for (int64_t i = 0; i < nx; ++i) {
    if (!(x[i] == std::floor(x[i])) || std::fabs(x[i]) > 9.0e15) return false;
    d[(size_t) i] = (int64_t) x[i];
    if (x[i] < mn) mn = x[i];
    if (x[i] > mx) mx = x[i];
  }
  out[0] = sl_r_mean_int(nx, d.data());
  if (sl_r_median(nx, x, 0, 0, out + 1) != SL_OK) return false;
  const double p = 0.9;
  if (sl_r_quantile(nx, x, 1, &p, 7, out + 2) != SL_OK) return false;
  out[3] = mn; out[4] = mx;
  return true;
}

// op 57 Art 12 (rv_wd; ent_church_share): Kirchensteuer als Anteil (NaN = keine Angabe)
static inline bool rv_wd_12(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
  const double ct = par[1];
  out[0] = (ct == ct && ct > 0) ? ct / 100 : 0;
  return true;
}

// op 57 Art 14 (rv_wd; ent_real_returns): reale Renditen bzw. Jahresprodukte
static inline bool rv_wd_14(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 4);
  const int64_t nr = rv_i64_(fn, par, 1, 0, RV_N_MAX), nc = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  const int64_t ppy = rv_i64_(fn, par, 3, 1, RV_N_MAX);
  rv_len_(fn, "x", nx, rv_n(2) * nr * nc);
  const int64_t ny = ppy == 1 ? nr : nr / ppy;
  rv_len_(fn, "out", nout, ny * nc);
  std::vector<double> real((size_t) (nr * nc));
  for (int64_t i = 0; i < nr * nc; ++i) real[(size_t) i] = x[i] / x[nr * nc + i];
  if (ppy == 1) {
    for (int64_t i = 0; i < nr * nc; ++i) out[i] = real[(size_t) i];
    return true;
  }
  for (int64_t j = 0; j < nc; ++j)
    for (int64_t y = 0; y < ny; ++y) out[y + ny * j] = sl_r_prod(ppy, real.data() + j * nr + y * ppy, 0);
  return true;
}

// op 57 Art 15 (rv_wd; ent_consumption_rows): Konsumzeilen der Zusammenfassung (seit 1.7.0)
static inline bool rv_wd_15(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0);
  const int64_t last = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  int64_t m = 0;
  std::vector<double> y{1.0};
  for (int64_t j = 10; j < last; j += 10) y.push_back((double) j);
  if (last > 1) y.push_back((double) last);
  m = (int64_t) y.size();
  rv_lmin_(fn, "out", nout, m + 1);
  out[0] = (double) m;
  for (int64_t i = 0; i < nout - 1; ++i) out[i + 1] = i < m ? y[(size_t) i] : 0.0;
  return true;
}
}  // namespace

#endif
