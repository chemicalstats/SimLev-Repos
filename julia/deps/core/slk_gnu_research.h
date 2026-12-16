// core/slk_gnu_research.h
// Gemeinsame Hilfen der Rechenkerne: Quantil Typ 7, Varianz, Standardabweichung, Maxima, reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_abh.cpp, r/src/b_gnu.cpp, r/src/b_por.cpp und r/src/b_ueb.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_abh.cpp, python/src/_ext_gnu.cpp, python/src/_ext_por.cpp und python/src/_ext_ueb.cpp).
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
// Inhalt:     quantile7, rv_var, rv_sd, rv_rmax, bst_pmax; Pruefhilfen der Rechenarten rv_len_, rv_lmin_, rv_par_,
//             rv_i64_, rv_int_, rv_l (seit 1.8.3); Rechenarten des Bereichs: rv_op_38 (Schiefe und Kurtosis), rv_op_39
//             (Renditeformeln), rv_tsp_1 (Hinweise der Handelstage), rv_bcsc_9 (Raenge je Spalte), rv_bcsc_10
//             (symmetrische Matrix), rv_svix_1 (Wochenendtage); Bindungen r/src/b_gnu.cpp, python/src/_ext_gnu.cpp,
//             core/cabi_gnu.cpp (Julia julia/src/b_gnu.jl).
#ifndef SLK_GNU_RESEARCH_H
#define SLK_GNU_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (hier eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gkx_internal.h"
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

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
#define TSP_FENSTER_FAKTOR 20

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
// Gemeinsame Bausteine rv_rmax und bst_pmax. Die Skalierung der Quantilsregression (.qr_scale, .qr_unscale) und die
// Bootstrap-Schleifen (seit 1.7.0; bis 1.6.6 rechnete jede Sprache sie selbst, mit einem Kernaufruf je
// Wiederholung) stehen nicht hier: tail_regression in slk_abh_research.h, sharpe_test und overfit_reality_check
// in slk_ueb_research.h. Fuer diese Schleifen gilt: Rechenfolge und Bausteine wie die R-Ruempfe von 1.6.6
// (sl_r_mean, sl_r_sum, rv_sd = .sl_sd, sl_r_quantile Typ 7, sl_matmul, R's round ueber sl_r_fround); fehlende
// Werte nach IEEE (ein Zustand). Gezogen wird nur aus dem uebergebenen Strom, je Wiederholung genau eine Ziehung
// (auch wenn die Stichprobe entartet ist); die Huellen rechnen auf einer Kopie des Zustands und schreiben ihn nur
// bei Erfolg zurueck.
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

// ---------------------------------------------------------------------------
// Pruefhilfen der Rechenarten der Research-Koepfe (rv_op_*, rv_<kuerzel>_<art>), einmal am
// Eingang jeder Art (Meldungen wie die Pruefhilfen des Kerns, slc_gkx_internal.h): rv_len_ ist == soll, rv_lmin_
// ist >= soll; rv_i64_ bzw. rv_int_ wandeln par[i] erst um, wenn der Wert ganzzahlig in [lo, hi] liegt (NaN,
// Unendlich, Bruch und Ueberlauf sind ein interner Fehler); rv_par_ meldet eine andere Bedingung an par[i] mit dem Text
// ihres Bereichs. Abmessungen aus par[] sind hoechstens RV_N_MAX (2^53, in double genau). Produkte zweier Abmessungen
// bildet rv_l ohne Ueberlauf (rv_n(a) * b + c ...); ein Ueberlauf ist beim Vergleich ein interner Fehler.
// ---------------------------------------------------------------------------
#define RV_N_MAX 9007199254740992.0
#define RV_TESTS_MAX 1e8                                              // groesste Zahl der Tests (p-Wert-Korrektur)
static inline void rv_len_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist != soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt %lld Werte", fn, feld, (long long) ist, (long long) soll);
}
static inline void rv_lmin_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist < soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt mindestens %lld Werte", fn, feld, (long long) ist,
                (long long) soll);
}
static inline void rv_par_(const char* fn, const double* par, int64_t i, bool innen, const char* bereich) {
  if (!innen) SIMLEV_FAIL("interner Fehler: %s: par[%lld] = %.17g außerhalb %s", fn, (long long) i, par[i], bereich);
}
static inline int64_t rv_i64_(const char* fn, const double* par, int64_t i, double lo, double hi) {
  const double v = par[i];
  if (!(v >= lo && v <= hi && v == std::floor(v)))
    SIMLEV_FAIL("interner Fehler: %s: par[%lld] = %.17g außerhalb [%.17g, %.17g]", fn, (long long) i, v, lo, hi);
  return (int64_t) v;
}
static inline int rv_int_(const char* fn, const double* par, int64_t i, int lo, int hi) {
  const double v = par[i];
  if (!(v >= lo && v <= hi && v == std::floor(v)))
    SIMLEV_FAIL("interner Fehler: %s: par[%lld] = %.17g außerhalb [%d, %d]", fn, (long long) i, v, lo, hi);
  return (int) v;
}
// Abmessung mit Merker fuer einen Ueberlauf (Faktoren sind nicht negativ)
struct rv_l { int64_t v; bool ueber; };
static inline rv_l rv_n(int64_t a) { return rv_l{a, a < 0}; }
static inline rv_l operator*(rv_l a, rv_l b) {
  rv_l r{0, a.ueber || b.ueber};
  if (!r.ueber && __builtin_mul_overflow(a.v, b.v, &r.v)) r.ueber = true;
  return r;
}
static inline rv_l operator+(rv_l a, rv_l b) {
  rv_l r{0, a.ueber || b.ueber};
  if (!r.ueber && __builtin_add_overflow(a.v, b.v, &r.v)) r.ueber = true;
  return r;
}
static inline rv_l operator*(rv_l a, int64_t b) { return a * rv_n(b); }
static inline rv_l operator*(int64_t a, rv_l b) { return rv_n(a) * b; }
static inline rv_l operator+(rv_l a, int64_t b) { return a + rv_n(b); }
static inline rv_l operator+(int64_t a, rv_l b) { return rv_n(a) + b; }
static inline void rv_len_(const char* fn, const char* feld, int64_t ist, rv_l soll) {
  if (soll.ueber) SIMLEV_FAIL("interner Fehler: %s: Laenge von %s nicht darstellbar", fn, feld);
  rv_len_(fn, feld, ist, soll.v);
}

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

// op 38 (gnu_moments; Belegung in core/README.md)
static inline bool rv_op_38(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_38";
  rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 4);
  rv_par_(fn, par, 2, par[2] == 0 || par[2] == 1, "{0, 1}");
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

// op 39 (gnu_pow1m, gnu_cagr_q, gnu_log1mr2, gnu_geo_ret, gnu_geo_ann, gnu_near_eq; Belegung in core/README.md)
static inline bool rv_op_39(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_39";
  rv_len_(fn, "par", np, 4);
  const int w = rv_int_(fn, par, 0, 1, 6);
  const int64_t na = rv_i64_(fn, par, 1, 0, RV_N_MAX), nb = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, na + nb);
  const double* a = x; const double* b = x + na;
  const int64_t L = (na > 0 && nb > 0) ? std::max(na, nb) : 0;
  switch (w) {
    case 1: case 2:
      rv_len_(fn, "out", nout, L);
      if (na == 1 && nb == 1) out[0] = w == 1 ? sl_pow1m(a[0], b[0]) : sl_cagr_q(a[0], b[0]);
      else for (int64_t i = 0; i < L; ++i)
        out[i] = w == 1 ? sl_r_pow1(1 + a[i % na], b[i % nb]) - 1 : sl_r_pow1(a[i % na], 1 / b[i % nb]) - 1;
      return true;
    case 3: {
      rv_par_(fn, par, 2, nb == 0, "{0}"); rv_len_(fn, "out", nout, na + 1);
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
      rv_par_(fn, par, 2, nb == 0, "{0}"); rv_len_(fn, "out", nout, 1);
      std::vector<double> wk((size_t) na);
      out[0] = w == 4 ? sl_geo_ret(na, a, wk.data()) : sl_geo_ann(na, a, par[3], wk.data());
      return true;
    }
    case 6:
      rv_len_(fn, "out", nout, L);
      for (int64_t i = 0; i < L; ++i) {
        const int e = sl_near_eq3(a[i % na], b[i % nb], par[3]);
        out[i] = e < 0 ? SIMLEV_NA : (double) e;
      }
      return true;
    default:
      return false;
  }
}

// op 62 Art 1 (rv_tsp; gnu_werktage): Hinweise der Handelstage
static inline bool rv_tsp_1(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_tsp";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 5);
  rv_len_(fn, "par", np, 5); rv_len_(fn, "out", nout, 3);
  if (par[1] == 0.0) {                                        // Tabelle: Werktage nach Datum, k = par[2]
    double nw = 0;
    for (int64_t i = 0; i < nx; ++i) {
      if (std::isnan(x[i])) { nw = SIMLEV_NA; break; }
      double w = std::fmod(std::floor(x[i]) + 4.0, 7.0);
      if (w < 0) w += 7.0;
      if (w >= 1 && w <= 5) nw += 1;
    }
    const double k = par[2];
    out[0] = (k > 0 && TSP_FENSTER_FAKTOR * k > nw) ? 1.0 : 0.0;
    out[1] = nw;
    out[2] = SIMLEV_NA;
  } else {                                                    // Vektor: c4 = par[3], w = par[4]
    const double c4 = par[3], w = par[4];
    const bool mu = w >= 4 && 5 * c4 >= 4 * w;
    out[0] = mu ? 1.0 : 0.0;
    out[1] = w;
    out[2] = w >= 4 ? (mu ? 1.0 : 0.0) : SIMLEV_NA;
  }
  return true;
}

// op 63 Art 9 (rv_bcsc; gnu_rank_cols): rank(v, na.last = "keep") je Spalte
static inline bool rv_bcsc_9(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 3);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), m = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, rv_n(n) * m); rv_len_(fn, "out", nout, nx);
  std::vector<double> v, rk;
  std::vector<int64_t> pos;
  for (int64_t j = 0; j < m; ++j) {
    v.clear(); pos.clear();
    for (int64_t i = 0; i < n; ++i) {
      const double z = x[i + n * j];
      if (z == z) { v.push_back(z); pos.push_back(i); } else out[i + n * j] = SIMLEV_NA;
    }
    const int64_t k = (int64_t) v.size();
    rk.resize((std::size_t) k);
    if (k > 0 && sl_r_rank(k, v.data(), 0, rk.data()) != 0) return false;
    for (int64_t q = 0; q < k; ++q) out[pos[(std::size_t) q] + n * j] = rk[(std::size_t) q];
  }
  return true;
}

// op 63 Art 10 (rv_bcsc; gnu_cor_sym): r + t(r) - diag(diag(r)) (r unten gefuellt)
static inline bool rv_bcsc_10(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 2);
  const int64_t k = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  rv_len_(fn, "x", nx, rv_n(k) * k); rv_len_(fn, "out", nout, k * k + 1);
  for (int64_t j = 0; j < k; ++j)
    for (int64_t i = 0; i < k; ++i)
      out[1 + i + k * j] = (x[i + k * j] + x[j + k * i]) - (i == j ? x[i + k * i] : 0.0);
  // k = 1: diag(v) ist in R die Einheitsmatrix der Groesse as.integer(v); nur 1 <= v < 2 passt (sonst Fehler)
  out[0] = (k == 1 && !(x[0] >= 1 && x[0] < 2)) ? 1.0 : 0.0;
  return true;
}

// op 65 Art 1 (rv_svix; gnu_weekend): Wochenendtage (Sa, So), nur mit einem Sonntag
static inline bool rv_svix_1(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_svix";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 3);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
  bool so = false;
  for (int64_t i = 0; i < nx; ++i) {
    double w = std::fmod(std::floor(x[i]) + 4.0, 7.0);        // 0 Sonntag ... 6 Samstag (wie R %%)
    if (w < 0) w += 7.0;
    out[i] = w;
    if (w == 0) so = true;
  }
  for (int64_t i = 0; i < nx; ++i) out[i] = (so && (out[i] == 0 || out[i] == 6)) ? 1.0 : 0.0;
  return true;
}
}  // namespace

#endif
