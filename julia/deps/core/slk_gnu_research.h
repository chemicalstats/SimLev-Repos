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
// Inhalt:     quantile7, rv_var, rv_sd, rv_rmax, bst_pmax; Pruefhilfen des Verteilers rv_len_, rv_lmin_, rv_par_,
//             rv_i64_, rv_int_, rv_l (seit 1.8.3).
#ifndef SLK_GNU_RESEARCH_H
#define SLK_GNU_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (hier eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gkx_internal.h"
#include "slc_gnu_rbase.h"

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
// Pruefhilfen des Verteilers research_vec (core/slk_iba_verteiler.h) und der rv_op_* der Research-Koepfe, einmal am
// Eingang jeder Art (Meldungen wie die Pruefhilfen des Kerns, slc_gkx_internal.h): rv_len_ ist == soll, rv_lmin_
// ist >= soll; rv_i64_ bzw. rv_int_ wandeln par[i] erst um, wenn der Wert ganzzahlig in [lo, hi] liegt (NaN,
// Unendlich, Bruch und Ueberlauf sind ein interner Fehler); rv_par_ meldet eine andere Bedingung an par[i] mit dem Text
// ihres Bereichs. Abmessungen aus par[] sind hoechstens RV_N_MAX (2^53, in double genau). Produkte zweier Abmessungen
// bildet rv_l ohne Ueberlauf (rv_n(a) * b + c ...); ein Ueberlauf ist beim Vergleich ein interner Fehler.
// ---------------------------------------------------------------------------
#define RV_N_MAX 9007199254740992.0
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
}  // namespace

#endif
