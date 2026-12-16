// core/slk_abh_research.h
// Rechenkerne der Abhaengigkeit: Quantilsregression, Kendalls Tau, Bootstrap von tail_regression und CoVaR, reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_abh.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_abh.cpp).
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
//   quantile_reg_core  lineare Quantilsregression (MM-Algorithmus,
//                      Hunter & Lange 2000, mit exakter Ecken-Politur bzw.
//                      Austauschschritten bis zum Optimalitaetsnachweis)
//   kendall_tau_core   Kendalls Tau-b (ganzzahlig und double-double statt long double)
//
// Inhalt:     tail_reg_boot, covar_boot, rv_op_23, rv_op_24, rv_op_48, rv_op_49, rv_op_50, rv_dep_0 bis rv_dep_6,
//             rv_dep_8, rv_dep_14, rv_bcsc_5, rv_bcsc_7, rv_bcsc_8.
#ifndef SLK_ABH_RESEARCH_H
#define SLK_ABH_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (hier eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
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
#include "slk_gfe_research.h"
#include "slk_boo_research.h"

#define PIVOT_MIN_ABS (1e-300)
#define QRPICK_N0_MIN (1e-300)
#define QRPICK_REST_REL (1e-10)
#define QRLP_FTOL_REL (1e-9)
#define QRLP_S_MIN (1e-300)
#define QRLP_STALL_REL (1e-12)
#define QRLP_GEWINN_MIN (1e-11)
#define QRPOL_NULLRES_REL (1e-12)
#define QRPOL_LAMBDA_TOL (1e-9)
#define QREX_FORTSCHRITT_REL (1e-12)
#define QREG_TOL_MIN_ANFANG (1e-7)
#define QREG_PRUEF_REST 24
#define QREG_PRUEF_TAKT 25
#define QREG_SD_MIN (1e-12)
#define QREG_FIT_IT_MAX 2000
#define QREG_FIT_TOL (1e-10)
#define RC_LSFIT_TOL (1e-7)
#define ROLLCOR_P_MIN (1e-300)
#define DEP_S_MIN (1e-12)
namespace simlev {

// Laengen der Felder der Kerne dieser Datei (Meldungen wie die Pruefhilfen des Kerns, slc_gkx_internal.h): ist == soll
// bzw. ist >= soll; abh_prod_ bildet a b ohne Ueberlauf (negativer Faktor oder Ueberlauf: Fehler)
static inline void abh_len_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist != soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt %lld Werte", fn, feld, (long long) ist, (long long) soll);
}
static inline void abh_cap_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist < soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt mindestens %lld Werte", fn, feld, (long long) ist,
                (long long) soll);
}
static inline int64_t abh_prod_(const char* fn, const char* feld, int64_t a, int64_t b) {
  int64_t p = 0;
  if (a < 0 || b < 0 || __builtin_mul_overflow(a, b, &p))
    SIMLEV_FAIL("interner Fehler: %s: Laenge von %s nicht darstellbar (%lld x %lld)", fn, feld, (long long) a,
                (long long) b);
  return p;
}
// abh_bereich_ meldet einen Wert ausserhalb seines Bereichs (Text der Grenzen in bereich), etwa eine 64-Bit-Groesse vor
// der Umwandlung in int
static inline void abh_bereich_(const char* fn, const char* arg, double wert, bool innen, const char* bereich) {
  if (!innen) SIMLEV_FAIL("interner Fehler: %s: %s = %.17g außerhalb %s", fn, arg, wert, bereich);
}

// Zeigersicht auf eine spaltenweise nr x nc-Matrix (seit 1.7.0; bis 1.6.6 die Host-Sicht, mit denselben Zugriffen
// X(i, j) = a[i + nr j], nrow(), ncol()) fuer die quadratischen und linearen Programme und die Quantilsregression, damit
// auch Kerne ohne Host-Objekte sie rufen koennen. Zeilen (Beobachtungen, Perioden) als int64_t, Spalten (Regressoren,
// Anlagen) als int
struct qr_mat {
  const double* a; int64_t nr; int nc;
  double operator()(int64_t i, int64_t j) const { return a[i + nr * j]; }
  int64_t nrow() const { return nr; }
  int ncol() const { return nc; }
};

// Nebenbedingungen der Sharpe-Transformation (qp_gi_max_ratio) fuer y = kappa w, s = sum(y): Nummer 0 Gleichung
// e'y = beq, danach je feste Anlage i die Gleichung y_i - lo_i s = 0, dann die Ungleichungen y_i - lo_i s >= 0
// (Art 1) und hi_i s - y_i >= 0 (Art 2). Gleichungen mit Vorzeichen sgn (Schlupf nicht positiv beim Eintritt).
struct qp_gi_ratio_cons {
  int n; const double* e; double beq;
  std::vector<int> art, idx; std::vector<double> coef, sgn;
  int ne_;
  int count() const { return (int) art.size(); }
  int neq() const { return ne_; }
  bool is_eq(int c) const { return c < ne_; }
  static double sum(const double* v, int n) { slc_sum s = 0.0; for (int i = 0; i < n; ++i) s += v[i]; return s; }
  double raw(int c, const double* v, double s) const {          // n_c'v ohne Vorzeichen und rechte Seite (s = sum v)
    if (art[c] == 0) { slc_sum t = 0.0; for (int i = 0; i < n; ++i) t += e[i] * v[i]; return t; }
    const int i = idx[c];
    return art[c] == 1 ? v[i] - coef[c] * s : coef[c] * s - v[i];
  }
  void begin_eq(int c, const double* x) {
    const double t = raw(c, x, sum(x, n)) - (art[c] == 0 ? beq : 0.0);
    sgn[c] = (t > 0.0) ? -1.0 : 1.0;
  }
  double slack(int c, const double* x) const {
    return sgn[c] * (raw(c, x, sum(x, n)) - (art[c] == 0 ? beq : 0.0));
  }
  void jtn(int c, const double* J, double* d) const {             // d = J' n_c
    for (int k = 0; k < n; ++k) d[k] = sgn[c] * raw(c, J + (size_t) n * k, art[c] == 0 ? 0.0 : sum(J + (size_t) n * k, n));
  }
  double dot(int c, const double* z) const { return sgn[c] * raw(c, z, art[c] == 0 ? 0.0 : sum(z, n)); }
  int pick(const double* x, const char* in_act, double& sp) const {
    const double s = sum(x, n);
    int p = -1;
    double smin = -1e-15 * std::max(1.0, std::fabs(s));
    for (int c = ne_; c < count(); ++c) if (!in_act[c]) { const double t = raw(c, x, s); if (t < smin) { smin = t; p = c; } }
    if (p >= 0) sp = smin;
    return p;
  }
};

// ---------------------------------------------------------------------------
// Quantilsregression (MM-Algorithmus mit schrittweise kleinerem eps)
// ---------------------------------------------------------------------------

// Loest A x = b fuer symmetrisch positiv definites A (p x p) per Cholesky;
// faellt bei fehlender Definitheit auf Gauss-Elimination mit Pivotsuche zurueck.
static bool solve_spd(std::vector<double> A, std::vector<double>& b, int p) {
  std::vector<double> Lm(p * p, 0.0);
  bool ok = true;
  for (int i = 0; i < p && ok; ++i) for (int j = 0; j <= i; ++j) {
    slc_sum s = A[i * p + j];
    for (int k = 0; k < j; ++k) s -= Lm[i * p + k] * Lm[j * p + k];
    if (i == j) { if (s <= 0.0) { ok = false; break; } Lm[i * p + i] = std::sqrt(s); }
    else Lm[i * p + j] = s / Lm[j * p + j];
  }
  if (ok) {
    for (int i = 0; i < p; ++i) { slc_sum s = b[i]; for (int k = 0; k < i; ++k) s -= Lm[i * p + k] * b[k]; b[i] = s / Lm[i * p + i]; }
    for (int i = p - 1; i >= 0; --i) { slc_sum s = b[i]; for (int k = i + 1; k < p; ++k) s -= Lm[k * p + i] * b[k]; b[i] = s / Lm[i * p + i]; }
    return true;
  }
  for (int c = 0; c < p; ++c) {                                  // Gauss mit Pivot
    int piv = c; for (int r = c + 1; r < p; ++r) if (std::fabs(A[r * p + c]) > std::fabs(A[piv * p + c])) piv = r;
    if (std::fabs(A[piv * p + c]) < PIVOT_MIN_ABS) return false;
    if (piv != c) { for (int k = 0; k < p; ++k) std::swap(A[c * p + k], A[piv * p + k]); std::swap(b[c], b[piv]); }
    for (int r = c + 1; r < p; ++r) {
      const double f = A[r * p + c] / A[c * p + c];
      for (int k = c; k < p; ++k) A[r * p + k] -= f * A[c * p + k];
      b[r] -= f * b[c];
    }
  }
  for (int i = p - 1; i >= 0; --i) { slc_sum s = b[i]; for (int k = i + 1; k < p; ++k) s -= A[i * p + k] * b[k]; b[i] = s / A[i * p + i]; }
  return true;
}

// Zielfunktion sum rho_tau(y - X b)
static double qr_objective(const double* y, const qr_mat& X, const std::vector<double>& b, double tau) {
  const int64_t n = X.nrow();
  const int p = X.ncol();
  slc_sum acc = 0.0;
  for (int64_t i = 0; i < n; ++i) { slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * b[j];
    const double r = y[i] - fit; acc += r * (tau - (r < 0.0 ? 1.0 : 0.0)); }
  return acc;
}

// Gauss-Elimination mit Pivotsuche fuer eine allgemeine p x p-Matrix (zeilenweise).
static bool solve_general(std::vector<double> A, std::vector<double>& b, int p) {
  for (int c = 0; c < p; ++c) {
    int piv = c; for (int rr = c + 1; rr < p; ++rr) if (std::fabs(A[rr * p + c]) > std::fabs(A[piv * p + c])) piv = rr;
    if (std::fabs(A[piv * p + c]) < PIVOT_MIN_ABS) return false;
    if (piv != c) { for (int k = 0; k < p; ++k) std::swap(A[c * p + k], A[piv * p + k]); std::swap(b[c], b[piv]); }
    for (int rr = c + 1; rr < p; ++rr) {
      const double f = A[rr * p + c] / A[c * p + c];
      for (int k = c; k < p; ++k) A[rr * p + k] -= f * A[c * p + k];
      b[rr] -= f * b[c];
    }
  }
  for (int i = p - 1; i >= 0; --i) { slc_sum s = b[i]; for (int k = i + 1; k < p; ++k) s -= A[i * p + k] * b[k]; b[i] = s / A[i * p + i]; }
  return true;
}

// Basis einer Ecke: p linear unabhaengige Beobachtungen mit den kleinsten
// Residuen |y_i - x_i'beta| (Gram-Schmidt fuer die Unabhaengigkeit).
static std::vector<int64_t> qr_pick(const double* y, const qr_mat& X, const std::vector<double>& beta) {
  const int64_t n = X.nrow();
  const int p = X.ncol();
  std::vector<double> r(n);
  for (int64_t i = 0; i < n; ++i) { slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * beta[j]; r[i] = std::fabs(y[i] - fit); }
  std::vector<int64_t> ord(n); std::iota(ord.begin(), ord.end(), (int64_t) 0);
  std::stable_sort(ord.begin(), ord.end(), [&](int64_t a, int64_t b) { return r[a] < r[b]; });   // Gleichstand: frühere Beobachtung zuerst
  std::vector<int64_t> pick; std::vector<double> Q;
  for (int64_t idx = 0; idx < n && (int) pick.size() < p; ++idx) {
    const int64_t i = ord[idx];
    std::vector<double> v(p); slc_sum nv = 0.0, n0 = 0.0;
    for (int j = 0; j < p; ++j) { v[j] = X(i, j); n0 += v[j] * v[j]; }
    for (int q = 0; q < (int) pick.size(); ++q) { slc_sum d = 0.0; for (int j = 0; j < p; ++j) d += Q[q * p + j] * v[j];
      for (int j = 0; j < p; ++j) v[j] -= d * Q[q * p + j]; }
    for (int j = 0; j < p; ++j) nv += v[j] * v[j];
    if (nv <= QRPICK_REST_REL * std::max((double) n0, QRPICK_N0_MIN)) continue;
    nv = std::sqrt(nv); for (int j = 0; j < p; ++j) Q.push_back(v[j] / nv);
    pick.push_back(i);
  }
  return pick;
}

// Inverse einer p x p-Matrix (zeilenweise) per Gauss-Jordan mit Pivotsuche.
static bool invert_small(std::vector<double> A, std::vector<double>& Inv, int p) {
  Inv.assign(p * p, 0.0); for (int i = 0; i < p; ++i) Inv[i * p + i] = 1.0;
  for (int c = 0; c < p; ++c) {
    int piv = c; for (int r = c + 1; r < p; ++r) if (std::fabs(A[r * p + c]) > std::fabs(A[piv * p + c])) piv = r;
    if (std::fabs(A[piv * p + c]) < PIVOT_MIN_ABS) return false;
    if (piv != c) for (int k = 0; k < p; ++k) { std::swap(A[c * p + k], A[piv * p + k]); std::swap(Inv[c * p + k], Inv[piv * p + k]); }
    const double d = A[c * p + c];
    for (int k = 0; k < p; ++k) { A[c * p + k] /= d; Inv[c * p + k] /= d; }
    for (int r = 0; r < p; ++r) if (r != c && A[r * p + c] != 0.0) {
      const double f = A[r * p + c];
      for (int k = 0; k < p; ++k) { A[r * p + k] -= f * A[c * p + k]; Inv[r * p + k] -= f * Inv[c * p + k]; }
    }
  }
  return true;
}

// Optimalitaetsnachweis an einer entarteten Ecke: Das Teildifferential enthaelt
// 0 genau dann, wenn es lambda_j in [tau - 1, tau] (j in G = Basis und weitere
// Nullresiduen) gibt mit sum_j lambda_j x_j = v, v = -sum_{r_i != 0} psi_tau(r_i) x_i
// (Koenker 2005, Abschnitt 2.2). Geprueft als lineares Zulaessigkeitsproblem:
// gleiche Zeilen x_j werden zusammengefasst (k gleiche Zeilen: lambda in
// [k (tau - 1), k tau]), dann Phase 1 des Simplex-Verfahrens mit beschraenkten
// Variablen mu = lambda - k (tau - 1) in [0, k] und p Hilfsvariablen (Auswahl
// nach Dantzig, bei Stillstand Bland-Regel gegen Kreisen). Zulaessig, wenn die Summe der Hilfsvariablen auf 0 faellt
// (relativ 1e-9 zur Groessenordnung von v und der Erzeugenden).
static bool qr_subgrad_lp(const qr_mat& X, const std::vector<int64_t>& G, const std::vector<double>& v, double tau) {
  const int p = X.ncol();
  std::vector<int64_t> o(G);
  std::sort(o.begin(), o.end(), [&](int64_t a, int64_t b) { for (int j = 0; j < p; ++j) { if (X(a, j) != X(b, j)) return X(a, j) < X(b, j); } return a < b; });
  std::vector<double> A; std::vector<double> U;                 // A spaltenweise (Spalte q: A[q * p + i])
  for (int64_t t = 0; t < (int64_t) o.size(); ++t) {
    bool same = t > 0; for (int j = 0; j < p && same; ++j) same = X(o[t], j) == X(o[t - 1], j);
    if (same) { U.back() += 1.0; continue; }
    for (int j = 0; j < p; ++j) A.push_back(X(o[t], j));
    U.push_back(1.0);
  }
  const int64_t m = (int64_t) U.size(), nv = m + p;             // Variablen: m Erzeugende, dann p Hilfsvariablen
  std::vector<double> w(v), sgn(p);
  double S = 0.0;
  for (int i = 0; i < p; ++i) {
    slc_sum si = std::fabs(v[i]);
    slc_sum wi = w[i];
    for (int64_t q = 0; q < m; ++q) { wi -= (tau - 1.0) * U[q] * A[q * p + i]; si += U[q] * std::fabs(A[q * p + i]); }
    w[i] = wi;
    sgn[i] = w[i] >= 0.0 ? 1.0 : -1.0; S = std::max(S, (double) si);
  }
  const double ftol = QRLP_FTOL_REL * std::max(S, QRLP_S_MIN);
  auto col = [&](int64_t k, int i) { return k < m ? A[k * p + i] : (k - m == i ? sgn[i] : 0.0); };
  std::vector<int64_t> basis(p); std::vector<char> upper(nv, 0), inb(nv, 0);
  for (int i = 0; i < p; ++i) { basis[i] = m + i; inb[m + i] = 1; }
  std::vector<double> B(p * p), Bi, rhs(p), xB(p), pi(p), al(p);
  const int64_t maxit = 50 * nv + 1000;
  double obj_old = INFINITY; int64_t stall = 0;
  for (int64_t it = 0; it < maxit; ++it) {
    for (int i = 0; i < p; ++i) for (int r = 0; r < p; ++r) B[i * p + r] = col(basis[r], i);
    if (!invert_small(B, Bi, p)) return false;
    for (int i = 0; i < p; ++i) { slc_sum ri = w[i]; for (int64_t q = 0; q < m; ++q) if (upper[q]) ri -= U[q] * A[q * p + i]; rhs[i] = ri; }
    slc_sum obj = 0.0;
    for (int r = 0; r < p; ++r) { slc_sum s = 0.0; for (int i = 0; i < p; ++i) s += Bi[r * p + i] * rhs[i]; xB[r] = s;
      if (basis[r] >= m) obj += s; }
    if (obj <= ftol) return true;
    if (obj < obj_old - QRLP_STALL_REL * S) stall = 0; else ++stall;
    obj_old = std::min(obj_old, (double) obj);
    for (int i = 0; i < p; ++i) { slc_sum s = 0.0; for (int r = 0; r < p; ++r) if (basis[r] >= m) s += Bi[r * p + i]; pi[i] = s; }
    // Eintretende Variable: groesste Verbesserung je Einheit (Dantzig); nach
    // mehreren Schritten ohne Fortschritt kleinster zulaessiger Index (Bland)
    const bool bland = stall > 2 * p + 10;
    int64_t ent = -1; double dir = 0.0, dbest = 0.0;
    for (int64_t q = 0; q < m; ++q) if (!inb[q]) {
      slc_sum d = 0.0; for (int i = 0; i < p; ++i) d -= pi[i] * A[q * p + i];
      const double gain = upper[q] ? (double) d : -d;
      if (gain > QRLP_GEWINN_MIN && gain > dbest) { ent = q; dir = upper[q] ? -1.0 : 1.0; dbest = gain; if (bland) break; }
    }
    if (ent < 0) return false;                                    // Phase-1-Optimum > 0: unzulaessig
    double amax = 0.0;
    for (int r = 0; r < p; ++r) { slc_sum s = 0.0; for (int i = 0; i < p; ++i) s += Bi[r * p + i] * A[ent * p + i]; al[r] = dir * s; amax = std::max(amax, std::fabs(s)); }
    const double ptol = 1e-12 * std::max(amax, 1.0);
    double tmax = U[ent]; int leave = -1; bool to_upper = false;
    for (int r = 0; r < p; ++r) {
      const int64_t k = basis[r]; double lim;
      if (al[r] > ptol) lim = std::max(xB[r], 0.0) / al[r];
      else if (al[r] < -ptol && k < m) lim = std::max(U[k] - xB[r], 0.0) / -al[r];
      else continue;
      if (lim < tmax || (lim == tmax && leave >= 0 && k < basis[leave])) { tmax = lim; leave = r; to_upper = al[r] < 0.0; }
    }
    if (leave < 0) { upper[ent] = !upper[ent]; continue; }        // nur Schranke gewechselt
    const int64_t k = basis[leave];
    inb[k] = 0; if (k < m) upper[k] = to_upper;                   // Hilfsvariablen kehren nicht zurueck
    basis[leave] = ent; inb[ent] = 1; upper[ent] = 0;
  }
  return false;
}

// Ecken-Politur: Die exakte Loesung der Quantilsregression interpoliert p
// Beobachtungen (eine Ecke des linearen Programms). Aus den p Beobachtungen
// mit den kleinsten Residuen der MM-Naeherung (linear unabhaengig gewaehlt)
// wird die Ecke berechnet. Rueckgabe: 0 = keine bessere Ecke, 1 = Ecke
// besser als die Naeherung, 2 = Ecke nachweislich optimal (Subgradienten-
// bedingung: X_h' lambda = -sum_{i nicht in h} psi_tau(r_i) x_i mit
// lambda in [tau - 1, tau], Koenker 2005, Abschnitt 2.2; bei weiteren
// Nullresiduen ueber qr_subgrad_lp()).
static int qr_polish(const double* y, const qr_mat& X, const std::vector<double>& beta,
                     double tau, std::vector<double>& out) {
  const int64_t n = X.nrow();
  const int p = X.ncol();
  std::vector<int64_t> pick = qr_pick(y, X, beta);
  if ((int) pick.size() < p) return 0;
  std::vector<double> A(p * p), b(p);
  for (int a = 0; a < p; ++a) { b[a] = y[pick[a]]; for (int j = 0; j < p; ++j) A[a * p + j] = X(pick[a], j); }
  if (!solve_general(A, b, p)) return 0;
  const double f_mm = qr_objective(y, X, beta, tau), f_v = qr_objective(y, X, b, tau);
  if (!(f_v <= f_mm)) return 0;
  out = b;
  // Optimalitaetsnachweis
  std::vector<char> inh(n, 0); for (int a = 0; a < p; ++a) inh[pick[a]] = 1;
  std::vector<double> g(p, 0.0);
  double yscale = 0.0; for (int64_t i = 0; i < n; ++i) yscale = std::max(yscale, std::fabs(y[i]));
  std::vector<int64_t> Z;
  for (int64_t i = 0; i < n; ++i) if (!inh[i]) {
    slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * b[j];
    const double ri = y[i] - fit;
    if (std::fabs(ri) <= QRPOL_NULLRES_REL * (1.0 + yscale)) { Z.push_back(i); continue; }   // weiteres Nullresiduum
    const double psi = tau - (ri < 0.0 ? 1.0 : 0.0);
    for (int j = 0; j < p; ++j) g[j] += psi * X(i, j);
  }
  if (!Z.empty()) {                                               // entartete Ecke: Nachweis per LP
    std::vector<int64_t> G(pick.begin(), pick.end()); G.insert(G.end(), Z.begin(), Z.end());
    std::vector<double> v(p); for (int j = 0; j < p; ++j) v[j] = -g[j];
    return qr_subgrad_lp(X, G, v, tau) ? 2 : 1;
  }
  std::vector<double> At(p * p), lam(p);                          // X_h' lambda = -g
  for (int a = 0; a < p; ++a) for (int j = 0; j < p; ++j) At[j * p + a] = A[a * p + j];
  for (int j = 0; j < p; ++j) lam[j] = -g[j];
  if (!solve_general(At, lam, p)) return 1;
  for (int a = 0; a < p; ++a) if (lam[a] < tau - 1.0 - QRPOL_LAMBDA_TOL || lam[a] > tau + QRPOL_LAMBDA_TOL) return 1;
  return 2;
}

// Exakter Abschluss per Austauschschritten (Simplex-Verfahren auf den Ecken,
// wie Barrodale & Roberts 1974): An der Ecke mit Basis h (X_h b = y_h) ist
// D = X_h^{-1}; die Kante "Beobachtung a verlaesst die Basis" hat die Richtung
// s * D[, a] (s = +1 bzw. -1). Ihre Richtungsableitung ist exakt
//   (1 - tau) + lambda_a  bzw.  tau - lambda_a,   lambda = -D' g,
// zuzueglich der Beitraege weiterer Beobachtungen mit Residuum 0. Solange eine
// Kante abwaerts fuehrt, wird entlang der steilsten Kante bis zum Minimum der
// stueckweise linearen Zielfunktion gegangen (gewichteter Median der Knicke);
// die dort auf 0 fallende Beobachtung tritt in die Basis ein. Die Zielfunktion
// faellt dabei streng, ein Kreisen ist ausgeschlossen. Rueckgabe: 2 = keine
// Abstiegskante und Optimalitaet nachgewiesen (ohne weitere Nullresiduen
// ueber lambda, sonst ueber qr_subgrad_lp()), 1 = keine Abstiegskante,
// Nachweis gescheitert (entartete Ecke), 0 = Abbruch (Rundung, singulaere
// Basis). out = letzte Ecke.
static int qr_exchange(const double* y, const qr_mat& X, double tau, std::vector<int64_t> h,
                       std::vector<double>& out) {
  const int64_t n = X.nrow();
  const int p = X.ncol();
  if ((int64_t) h.size() != p) return 0;
  double yscale = 0.0; for (int64_t i = 0; i < n; ++i) yscale = std::max(yscale, std::fabs(y[i]));
  std::vector<double> A(p * p), D(p * p), b(p), r(n), g(p), lam(p), c(n), e(p);
  std::vector<char> inh(n);
  double f_old = INFINITY;
  const int64_t maxit = 20 * n + 100;
  for (int64_t it = 0; it < maxit; ++it) {
    for (int a = 0; a < p; ++a) { b[a] = y[h[a]]; for (int j = 0; j < p; ++j) A[a * p + j] = X(h[a], j); }
    if (!solve_general(A, b, p)) return 0;
    for (int col = 0; col < p; ++col) {                           // D = X_h^{-1} (D[j * p + a])
      std::fill(e.begin(), e.end(), 0.0); e[col] = 1.0;
      if (!solve_general(A, e, p)) return 0;
      for (int j = 0; j < p; ++j) D[j * p + col] = e[j];
    }
    std::fill(inh.begin(), inh.end(), 0); for (int a = 0; a < p; ++a) inh[h[a]] = 1;
    double fscale = yscale;
    slc_sum f = 0.0;
    for (int64_t i = 0; i < n; ++i) { slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * b[j];
      r[i] = y[i] - fit; fscale = std::max(fscale, std::fabs(fit)); f += r[i] * (tau - (r[i] < 0.0 ? 1.0 : 0.0)); }
    if (f > f_old + QREX_FORTSCHRITT_REL * (1.0 + std::fabs(f_old))) return 0;   // kein Fortschritt (Rundung)
    out = b; f_old = f;
    const double ztol = 1e-12 * (1.0 + fscale);
    std::fill(g.begin(), g.end(), 0.0);
    std::vector<int64_t> Z;
    for (int64_t i = 0; i < n; ++i) if (!inh[i]) {
      if (std::fabs(r[i]) <= ztol) { Z.push_back(i); continue; }
      const double psi = tau - (r[i] < 0.0 ? 1.0 : 0.0);
      for (int j = 0; j < p; ++j) g[j] += psi * X(i, j);
    }
    for (int a = 0; a < p; ++a) { slc_sum s = 0.0; for (int j = 0; j < p; ++j) s += D[j * p + a] * g[j]; lam[a] = -s; }
    const int64_t nz = (int64_t) Z.size();
    std::vector<double> K(nz * p);                                // x_j' D fuer Nullresiduen
    for (int64_t z = 0; z < nz; ++z) for (int a = 0; a < p; ++a) {
      slc_sum s = 0.0; for (int j = 0; j < p; ++j) s += X(Z[z], j) * D[j * p + a]; K[z * p + a] = s; }
    double best = -1e-9; int ba = -1, bs = 0;
    for (int a = 0; a < p; ++a) for (int s = 1; s >= -1; s -= 2) {
      slc_sum sl = s > 0 ? (1.0 - tau) + lam[a] : tau - lam[a];
      for (int64_t z = 0; z < nz; ++z) { const double cj = s * K[z * p + a]; sl += cj > 0.0 ? (1.0 - tau) * cj : -tau * cj; }
      if (sl < best) { best = sl; ba = a; bs = s; }
    }
    if (ba < 0) {                                                 // keine Abstiegskante
      if (p == 1 || nz == 0) return 2;
      std::vector<int64_t> G(h.begin(), h.end()); G.insert(G.end(), Z.begin(), Z.end());
      std::vector<double> v(p); for (int j = 0; j < p; ++j) v[j] = -g[j];
      return qr_subgrad_lp(X, G, v, tau) ? 2 : 1;
    }
    // Liniensuche entlang s * D[, a]: Knicke bei t_i = r_i / c_i > 0
    std::vector<std::pair<double, int64_t> > kinks;
    for (int64_t i = 0; i < n; ++i) if (!inh[i]) {
      slc_sum ci = 0.0; for (int j = 0; j < p; ++j) ci += X(i, j) * D[j * p + ba];
      c[i] = bs * ci;
      if (std::fabs(r[i]) <= ztol || c[i] == 0.0) continue;
      const double t = r[i] / c[i];
      if (t > 0.0) kinks.push_back(std::make_pair(t, i));
    }
    std::sort(kinks.begin(), kinks.end());
    slc_sum sl = best; int64_t inew = -1;
    for (int64_t k = 0; k < (int64_t) kinks.size(); ++k) { sl += std::fabs(c[kinks[k].second]); if (sl >= 0.0) { inew = kinks[k].second; break; } }
    if (inew < 0) return 0;
    h[ba] = inew;
  }
  return 0;
}

// Rechnung auf Zeigern (seit 1.7.0; bis 1.6.6 nur ueber die Host-Sichten): y n, X n x p spaltenweise, beta0 p; Ergebnis in
// beta (p), *optimal = Optimalitaet nachgewiesen. Rueckgabe 0 gut, 1 tau ausserhalb [0, 1], 2 singulaeres Gleichungssystem
// (beta dann unbestimmt). p = 0: 0 ohne Rechnung.
static int quantile_reg_p(int64_t n, int p, const double* y, const double* Xa, double tau, const double* beta0,
                          double sc, double tol, int maxit, double* beta_out, bool* optimal) {
  const qr_mat X = {Xa, n, p};
  std::vector<double> beta(beta0, beta0 + p), nb(p), A(p * p), c1(p, 0.0), r(n), w(n);
  *optimal = false;
  if (p == 0) return 0;
  // seit 1.6.4: tau in [0, 1] (bis 1.6.3 lieferte tau = NaN still Zahlen); die Aufrufer pruefen vorher
  if (!(tau >= 0.0 && tau <= 1.0)) return 1;
  bool proven = false;
  // Seit 1.6.6: zuerst direkt die Austauschschritte (qr_exchange, wie Barrodale &
  // Roberts 1974 mit Liniensuche ueber alle Knicke) ab der Ecke am Startwert; hat X eine konstante Spalte, wird deren
  // Koeffizient vorher um das tau-Quantil (Typ 7) der Residuen verschoben (Start nahe der Quantilsebene). Mit
  // Optimalitaetsnachweis ist das Ergebnis die optimale Ecke; sonst wie bis 1.6.5 (MM-Stufen, Politur, Austausch).
  {
    std::vector<double> bs(beta);
    int jc = -1;
    for (int j = 0; j < p && jc < 0; ++j) {
      const double x0 = X(0, j); bool cst = x0 != 0.0 && std::isfinite(x0);
      for (int64_t i = 1; i < n && cst; ++i) cst = X(i, j) == x0;
      if (cst) jc = j;
    }
    if (jc >= 0 && n > 0) {
      for (int64_t i = 0; i < n; ++i) { slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * bs[j]; r[i] = y[i] - fit; }
      const double qv = quantile7(r, tau);
      if (std::isfinite(qv)) bs[jc] += qv / X(0, jc);
    }
    std::vector<double> xb;
    if (qr_exchange(y, X, tau, qr_pick(y, X, bs), xb) == 2) {
      std::copy(xb.begin(), xb.end(), beta_out);
      *optimal = true;
      return 0;
    }
  }
  for (int j = 0; j < p; ++j) {
    slc_sum s = 0.0;
    for (int64_t i = 0; i < n; ++i) s += X(i, j);
    c1[j] = s * (tau - 0.5);
  }
  const double epss[4] = {1e-2, 1e-4, 1e-6, 1e-8};
  for (int e = 0; e < 4; ++e) {
    const double eps = sc * epss[e];
    bool early = false;
    for (int it = 0; it < maxit; ++it) {
      for (int64_t i = 0; i < n; ++i) { slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * beta[j];
        r[i] = y[i] - fit; w[i] = 1.0 / (2.0 * (eps + std::fabs(r[i]))); }
      std::fill(A.begin(), A.end(), 0.0);
      for (int j = 0; j < p; ++j) {
        slc_sum s = c1[j];
        for (int64_t i = 0; i < n; ++i) s += X(i, j) * w[i] * y[i];
        nb[j] = s;
        for (int k = 0; k <= j; ++k) { slc_sum a = 0.0; for (int64_t i = 0; i < n; ++i) a += X(i, j) * w[i] * X(i, k); A[j * p + k] = a; A[k * p + j] = a; }
      }
      if (!solve_spd(A, nb, p)) return 2;
      double dmax = 0.0, bmax = 0.0;
      for (int j = 0; j < p; ++j) { dmax = std::max(dmax, std::fabs(nb[j] - beta[j])); bmax = std::max(bmax, std::fabs(beta[j])); }
      // fruehe Stufen nur grob loesen; das Ergebnis haengt nicht davon ab, weil
      // am Ende die nachweislich optimale Ecke (oder die feinste Stufe) zaehlt
      const bool done = dmax <= (e < 3 ? std::max(tol, QREG_TOL_MIN_ANFANG) : tol) * (1.0 + bmax);
      beta = nb;
      if (done) break;
      if (it % QREG_PRUEF_TAKT == QREG_PRUEF_REST) {                                     // unterwegs: Ecke schon nachweislich optimal?
        std::vector<double> vb;
        if (qr_polish(y, X, beta, tau, vb) == 2) { beta = vb; proven = true; early = true; break; }
      }
    }
    if (early) break;
    // Ecke pruefen: nachweislich optimal -> fertig (exakt); sonst naechste Stufe
    std::vector<double> vb;
    const int st = qr_polish(y, X, beta, tau, vb);
    if (st == 2) { beta = vb; proven = true; break; }
    if (e == 3) {
      // kein Nachweis bis zur feinsten Stufe: exakter Abschluss per
      // Austauschschritten, ausgehend von der Ecke der MM-Naeherung
      const double f_mm = qr_objective(y, X, beta, tau);
      std::vector<double> xb;
      const int sx = qr_exchange(y, X, tau, qr_pick(y, X, beta), xb);
      if (sx == 2) { beta = xb; proven = true; }
      else if ((int) xb.size() == p && qr_objective(y, X, xb, tau) <= f_mm) beta = xb;
      else if (st == 1) beta = vb;
    }
  }
  std::copy(beta.begin(), beta.end(), beta_out);
  *optimal = proven;
  return 0;
}

// Laengen (geprueft vor jeder Arbeit): y X.nrow(), beta0 X.ncol() Werte
static auto quantile_reg_core(simlev_host::NumVec y, simlev_host::NumMat X, double tau, simlev_host::NumVec beta0, double sc, double tol, int maxit) {
  abh_len_("quantile_reg_core", "y", (int64_t) y.size(), (int64_t) X.nrow());
  abh_len_("quantile_reg_core", "beta0", (int64_t) beta0.size(), (int64_t) X.ncol());
  const int64_t n = X.nrow();
  const int p = X.ncol();
  if (p == 0) return SIMLEV_DONE(SIMLEV_NUM(0));
  std::vector<double> beta(p);
  bool proven = false;
  const int st = quantile_reg_p(n, p, y.begin(), X.begin(), tau, beta0.begin(), sc, tol, maxit, beta.data(), &proven);
  if (st == 1) SIMLEV_FAIL("Quantilsregression: tau muss in [0, 1] liegen.");
  if (st == 2) SIMLEV_FAIL("Quantilsregression: singul\u00e4res Gleichungssystem.");
  auto out = SIMLEV_COPY_VEC(beta.begin(), beta.end());
  SIMLEV_SET_FLAG(out, "optimal", proven);
  return SIMLEV_DONE(out);
}

// ---------------------------------------------------------------------------
// Kendalls Tau-b in O(n log n) (Knight 1966)
// ---------------------------------------------------------------------------

// Seit 1.6.6 ueber die eine Fassung des Kerns slc_kendall_tau_b (core/slc_abh_vine.cpp, auch fuer die Vine-Copulas):
// Sortieren nach (x, y), Bindungen in x, in (x, y) und in y ganzzahlig gezaehlt, Vertauschungen beim Sortieren von y
// (Mischen von unten), Zaehler und die Faktoren des Nenners exakt ganzzahlig; Wurzel und Division in doppelter
// double-Genauigkeit (Dekker 1971: Summe und Produkt ohne Rundungsfehler, ein Newton-Schritt fuer die Wurzel, eine
// Korrektur fuer den Quotienten; relativer Fehler vor dem Runden < 1e-30), erst das Ergebnis wird auf double
// gerundet: gleiche Ergebnisse auf allen Plattformen, korrekt gerundet ausser im Abstand < 1e-30 zu einer
// Rundungsgrenze. Bis 1.6.5 eine eigene, gleich rechnende Fassung hier (Sortieren mit std::sort, rekursives
// Mischen); die Bits sind dieselben.
// Seit 1.6.4: NaN/NA ergibt NA wie R .kendall (bis 1.6.3 sortierte std::sort mit NaN ohne strenge Ordnung, ein
// undefiniertes Verhalten, und lieferte still Zahlen); die Aufrufer filtern vorher. NA auch bei n < 2 und ohne
// Streuung. Laenge von y wie x (geprueft vor jeder Arbeit); die Arbeitsfelder ib, db (je 2 n) legt der Kern selbst an.
static double kendall_tau_core(simlev_host::NumVec x, simlev_host::NumVec y) {
  abh_len_("kendall_tau_core", "y", (int64_t) y.size(), (int64_t) x.size());
  const int64_t n = (int64_t) x.size();
  if (n < 2) return SIMLEV_NA;
  std::vector<int64_t> ib(2 * (size_t) n);
  std::vector<double> db(2 * (size_t) n);
  const double t = slc_kendall_tau_b(n, x.begin(), y.begin(), ib.data(), db.data());
  return t != t ? SIMLEV_NA : t;
}

// .qr_scale: X n x p; je Spalte ausser der Konstanten (erste bei intercept) m = Mittel (nur mit Konstante, sonst 0),
// s = sd bzw. max |x|, wenn sd nicht endlich oder nicht > 0; Z = (X - m) / s (Z darf X nicht ueberlappen)
static void qr_scale_p(int64_t n, int64_t p, const double* X, bool intercept, double* Z, double* m, double* s) {
  std::vector<double> a((size_t) n);
  for (int64_t j = 0; j < p; ++j) { m[j] = 0.0; s[j] = 1.0; }
  for (int64_t j = 0; j < p; ++j) {
    if (intercept && j == 0) continue;
    const double* v = X + n * j;
    if (intercept) m[j] = sl_r_mean(n, v);
    const double sj = rv_sd(n, v);
    if (std::isfinite(sj) && sj > 0) s[j] = sj;
    else { for (int64_t i = 0; i < n; ++i) a[(size_t) i] = std::fabs(v[i]); s[j] = rv_rmax(n, a.data()); }
  }
  for (int64_t i = 0; i < n * p; ++i) Z[i] = X[i];
  for (int64_t j = 0; j < p; ++j) {
    if (intercept && j == 0) continue;
    for (int64_t i = 0; i < n; ++i) {
      const double x = X[i + n * j], d = x - m[j];
      Z[i + n * j] = d / s[j];
    }
  }
}
// .qr_unscale: b = g / s, mit Konstante (p > 1) b1 = g1 - sum(b[-1] m[-1])
static void qr_unscale_p(int64_t p, const double* g, const double* m, const double* s, bool intercept, double* b) {
  for (int64_t j = 0; j < p; ++j) b[j] = g[j] / s[j];
  if (intercept && p > 1) {
    std::vector<double> w((size_t) (p - 1));
    for (int64_t j = 1; j < p; ++j) w[(size_t) (j - 1)] = b[j] * m[j];
    const double t = sl_r_sum(p - 1, w.data(), 0);
    b[0] = g[0] - t;
  }
}

// tail_regression, Bootstrap der Koeffizienten: y n, X1 n x p (erste Spalte die Konstante), tau nq, est p x nq
// (Punktschaetzung in Originalskala). Skalierung wie .qr_scale(X1, TRUE), Startwerte g0 = est in der Skala von Z1. Je
// Wiederholung eine Ziehung sl_boot_idx_stationary(n, n, block), je Quantil quantile_reg_p(yb, Z1[idx, ], tau, g0,
// max(sd(yb), 1e-12), 1e-10, 2000) und Rueckrechnung (.qr_unscale); scheitert ein Quantil, ist die ganze Wiederholung NA.
// *n_failed: Wiederholungen mit NA/NaN. se, lo, hi p x nq: sd, Quantil 0.05 und 0.95 je Zelle ohne NA/NaN (wie
// na.rm = TRUE). Allgemein gehalten (auch fuer weitere Quantilsregressionen mit Bootstrap).
// Laengen: n_X1 = n p, n_est = p nq, cap_se, cap_lo, cap_hi mindestens p nq (falsch: interner Fehler).
static bool tail_reg_boot(int64_t n, int64_t p, const double* y, int64_t n_X1, const double* X1, int64_t nq,
                          const double* tau, int64_t n_est, const double* est, double block, int64_t B, sl_rng* rs,
                          int64_t cap_se, double* se, int64_t cap_lo, double* lo, int64_t cap_hi, double* hi,
                          int64_t* n_failed, sl_ctx* cx) {
  if (n < 1 || p < 1 || nq < 1 || B < 0 || !(block > 0)) return false;
  {
    static const char* fn = "tail_reg_boot";
    // p (Regressoren) geht als int an die Regression
    abh_bereich_(fn, "p", (double) p, p <= INT_MAX, "[1, 2147483647]");
    abh_len_(fn, "X1", n_X1, abh_prod_(fn, "X1", n, p));
    const int64_t pq = abh_prod_(fn, "est", p, nq);
    abh_len_(fn, "est", n_est, pq);
    abh_cap_(fn, "se", cap_se, pq);
    abh_cap_(fn, "lo", cap_lo, pq);
    abh_cap_(fn, "hi", cap_hi, pq);
  }
  std::vector<double> Z((size_t) (n * p)), m((size_t) p), s((size_t) p), g0(est, est + p * nq), yb((size_t) n),
      Xb((size_t) (n * p)), beta((size_t) p), bu((size_t) p), A((size_t) (p * nq * B)), w((size_t) (p > 1 ? p - 1 : 1)),
      v((size_t) B);
  qr_scale_p(n, p, X1, true, Z.data(), m.data(), s.data());
  if (p > 1)
    for (int64_t k = 0; k < nq; ++k) {
      const double* e = est + p * k;
      for (int64_t j = 1; j < p; ++j) g0[(size_t) (j + p * k)] = e[j] * s[(size_t) j];
      for (int64_t j = 1; j < p; ++j) w[(size_t) (j - 1)] = e[j] * m[(size_t) j];
      const double t = sl_r_sum(p - 1, w.data(), 0);
      g0[(size_t) (p * k)] = e[0] + t;
    }
  std::vector<int32_t> idx((size_t) n);
  int64_t nf = 0;
  for (int64_t r = 0; r < B; ++r) {
    SIMLEV_CHECK_INTERRUPT();
    if (sl_boot_idx_stationary(cx, rs, n, n, block, idx.data()) != SL_OK) return false;
    for (int64_t i = 0; i < n; ++i) {
      const int64_t q = idx[(size_t) i] - 1;
      yb[(size_t) i] = y[q];
      for (int64_t j = 0; j < p; ++j) Xb[(size_t) (i + n * j)] = Z[(size_t) (q + n * j)];
    }
    const double sy = rv_sd(n, yb.data()), sc = sy != sy ? sy : (sy > QREG_SD_MIN ? sy : QREG_SD_MIN);
    double* Ar = A.data() + (size_t) (p * nq * r);
    bool fail = false;
    for (int64_t k = 0; k < nq && !fail; ++k) {
      bool opt = false;
      if (quantile_reg_p(n, (int) p, yb.data(), Xb.data(), tau[k], g0.data() + p * k, sc, QREG_FIT_TOL, QREG_FIT_IT_MAX, beta.data(),
                         &opt) != 0) { fail = true; break; }
      qr_unscale_p(p, beta.data(), m.data(), s.data(), true, Ar + p * k);
    }
    if (fail) for (int64_t i = 0; i < p * nq; ++i) Ar[i] = SIMLEV_NA;
    bool any = false;
    for (int64_t i = 0; i < p * nq && !any; ++i) any = Ar[i] != Ar[i];
    nf += any;
  }
  *n_failed = nf;
  const double p05 = 0.05, p95 = 0.95;
  for (int64_t c = 0; c < p * nq; ++c) {
    int64_t nv = 0;
    for (int64_t r = 0; r < B; ++r) { const double x = A[(size_t) (c + p * nq * r)]; if (x == x) v[(size_t) nv++] = x; }
    se[c] = rv_sd(nv, v.data());
    lo[c] = hi[c] = SIMLEV_NA;
    if (nv > 0 && (sl_r_quantile(nv, v.data(), 1, &p05, 7, lo + c) != SL_OK ||
                   sl_r_quantile(nv, v.data(), 1, &p95, 7, hi + c) != SL_OK)) return false;
  }
  return true;
}

// tail_covar: eine Quantilsregression wie quantile_regression(y, Xr, tau) (mit Konstante): endliche Zeilen, Pruefungen
// (zu wenige Zeilen, Rang), Skalierung (qr_scale_p), KQ-Start, quantile_reg_p (tol 1e-10, maxit 2000),
// Rueckrechnung. b p0 + 1 Werte. Rueckgabe 0 = ok, 1 = Optimalitaet nicht nachgewiesen (Warnung), 2 = Abbruch (die
// Sprache ruft dann quantile_regression selbst fuer die Meldung).
static int covar_qreg(int64_t n, const double* y, int64_t p0, const double* Xr, double tau, double* b) {
  const int64_t p = p0 + 1;
  std::vector<double> Xf((size_t) (n * p + 1)), Y((size_t) (n + 1)), Z((size_t) (n * p + 1)), mu((size_t) p),
      sd((size_t) p), c0((size_t) p), g((size_t) p);
  std::vector<int32_t> perm((size_t) p);
  int64_t m = 0;
  for (int64_t i = 0; i < n; ++i) {
    bool ok = std::isfinite(y[i]);
    for (int64_t j = 0; j < p0 && ok; ++j) ok = std::isfinite(Xr[i + n * j]);
    if (ok) Y[(size_t) m++] = y[i];
  }
  if (m < p) return 2;   // p <= 2^31 - 1: am Eingang von rv_tail_covar geprueft
  for (int64_t j = 0; j < p; ++j) {
    int64_t k = 0;
    for (int64_t i = 0; i < n; ++i) {
      bool ok = std::isfinite(y[i]);
      for (int64_t jj = 0; jj < p0 && ok; ++jj) ok = std::isfinite(Xr[i + n * jj]);
      if (ok) Xf[(size_t) (k++ + m * j)] = j == 0 ? 1.0 : Xr[i + n * (j - 1)];
    }
  }
  sl_ctx t;
  sl_ctx_init(&t);
  int rank = 0;
  // genutzte Teile: m p bzw. m Werte (Xf, Z, Y sind für n Zeilen angelegt)
  if (sl_lsfit(&t, m, (int) p, m * p, Xf.data(), m, Y.data(), 0, nullptr, RC_LSFIT_TOL, 1, c0.data(), nullptr, &rank,
               perm.data()) != SL_OK ||
      rank < p)
    return 2;
  qr_scale_p(m, p, Xf.data(), true, Z.data(), mu.data(), sd.data());
  sl_ctx_init(&t);
  if (sl_lsfit(&t, m, (int) p, m * p, Z.data(), m, Y.data(), 0, nullptr, RC_LSFIT_TOL, 1, c0.data(), nullptr, &rank,
               perm.data()) != SL_OK)
    return 2;
  const double sy = rv_sd(m, Y.data()), sc = sy != sy ? sy : (sy > QREG_SD_MIN ? sy : QREG_SD_MIN);
  bool opt = false;
  if (quantile_reg_p(m, (int) p, Y.data(), Z.data(), tau, c0.data(), sc, QREG_FIT_TOL, QREG_FIT_IT_MAX, g.data(), &opt) != 0) return 2;
  qr_unscale_p(p, g.data(), mu.data(), sd.data(), true, b);
  return opt ? 0 : 1;
}

// min() wie R: fehlend, sobald ein Wert fehlt, sonst das kleinste; leer: Inf
static double rv_rmin_r(int64_t n, const double* x) {
  double s = std::numeric_limits<double>::infinity();
  for (int64_t i = 0; i < n; ++i) {
    if (x[i] != x[i]) return x[i];
    if (x[i] < s) s = x[i];
  }
  return s;
}

// tail_covar (CoVaR nach Adrian & Brunnermeier): ys n Systemrendite, Xa n x na Anlagerenditen, M n x m Zustaende (m = 0:
// keine). Je Anlage drei Quantilsregressionen in der Folge von 1.6.6 (xi ~ M bei q und 0,5, ys ~ (xi, M) bei q), dann
// var_q, covar, dcv je Periode und die Zusammenfassung. out je Anlage 8 + 3 n: beta, var, covar, delta_covar,
// delta_covar_min, Status der drei Regressionen (0 ok, 1 Warnung, 2 Abbruch, -1 nicht gerechnet), var_q, covar, dcv.
// B: Bootstrap-Wiederholungen fuer Intervalle (vorgesehen; bis zur Korrekturstufe nur 0).
static bool rv_tail_covar(int64_t n, int64_t na, int64_t m, const double* ys, const double* Xa, const double* M, double q,
                          int64_t B, double* out) {
  if (B != 0) return false;
  // m (Zustaende) + 2 Regressoren gehen als int an die Regressionen (covar_qreg)
  abh_bereich_("rv_tail_covar", "m", (double) m, m >= 0 && m <= INT_MAX - 2, "[0, 2147483645]");
  const int64_t L = 8 + 3 * n;
  std::vector<double> bq((size_t) (m + 1)), bm((size_t) (m + 1)), bs((size_t) (m + 2)), Mi((size_t) (n * (m + 1) + 1)),
      Xs((size_t) (n * (m + 1) + 1)), mm((size_t) (n + 1));
  for (int64_t i = 0; i < na * L; ++i) out[i] = SIMLEV_NA;
  for (int64_t a = 0; a < na; ++a) for (int r = 0; r < 3; ++r) out[a * L + 5 + r] = -1;
  for (int64_t i = 0; i < n; ++i) Mi[(size_t) i] = 1.0;
  for (int64_t i = 0; i < n * m; ++i) Mi[(size_t) (n + i)] = M[i];
  for (int64_t a = 0; a < na; ++a) {
    double* o = out + a * L;
    const double* xi = Xa + n * a;
    int st;
    if ((st = covar_qreg(n, xi, m, M, q, bq.data())) == 2) { o[5] = 2; return true; }
    o[5] = st;
    if ((st = covar_qreg(n, xi, m, M, 0.5, bm.data())) == 2) { o[6] = 2; return true; }
    o[6] = st;
    for (int64_t i = 0; i < n; ++i) Xs[(size_t) i] = xi[i];
    for (int64_t i = 0; i < n * m; ++i) Xs[(size_t) (n + i)] = M[i];
    if ((st = covar_qreg(n, ys, m + 1, Xs.data(), q, bs.data())) == 2) { o[7] = 2; return true; }
    o[7] = st;
    double *vq = o + 8, *cv = o + 8 + n, *dc = o + 8 + 2 * n;
    std::vector<double> vm((size_t) (n + 1));
    slc_matmul(n, m + 1, 1, Mi.data(), bq.data(), vq);
    slc_matmul(n, m + 1, 1, Mi.data(), bm.data(), vm.data());
    if (m > 0) slc_matmul(n, m, 1, M, bs.data() + 2, mm.data());
    const double b0 = bs[0], b1 = bs[1];
    for (int64_t i = 0; i < n; ++i) {
      const double t = b1 * vq[i], c = b0 + t;
      cv[i] = m > 0 ? (c + mm[(size_t) i]) : c + 0.0;
      const double d = vq[i] - vm[(size_t) i];
      dc[i] = b1 * d;
    }
    o[0] = b1;
    o[1] = sl_r_mean(n, vq);
    o[2] = sl_r_mean(n, cv);
    o[3] = sl_r_mean(n, dc);
    o[4] = rv_rmin_r(n, dc);
  }
  return true;
}

// tail_covar, Bootstrap der Unsicherheit (seit 1.7.0): je Wiederholung eine Ziehung sl_boot_idx_stationary(n, n, block)
// der Zeilen (System, Anlagen und Zustaende gemeinsam) und rv_tail_covar auf der Stichprobe. Bricht eine der drei
// Regressionen einer Anlage ab, fehlt die Wiederholung fuer diese Anlage (Warnungen zaehlen nicht). out je Anlage 7:
// sd, Quantil 0.05 und 0.95 von beta, dieselben von delta_covar (ohne fehlende Wiederholungen; keine: NA) und die Zahl
// der fehlenden Wiederholungen. Laengen: n_Xa = n na, n_M = n m, cap_out mindestens 7 na (falsch: interner Fehler).
static bool covar_boot(int64_t n, int64_t na, int64_t m, const double* ys, int64_t n_Xa, const double* Xa, int64_t n_M,
                       const double* M, double q, double block, int64_t B, sl_rng* rs, int64_t cap_out, double* out,
                       sl_ctx* cx) {
  if (n < 1 || na < 1 || m < 0 || B < 1 || !(block > 0)) return false;
  {
    static const char* fn = "covar_boot";
    abh_len_(fn, "Xa", n_Xa, abh_prod_(fn, "Xa", n, na));
    abh_len_(fn, "M", n_M, abh_prod_(fn, "M", n, m));
    abh_cap_(fn, "out", cap_out, abh_prod_(fn, "out", 7, na));
  }
  const int64_t L = 8 + 3 * n;
  std::vector<double> yb((size_t) n), Xb((size_t) (n * na)), Mb((size_t) (n * m + 1)), ob((size_t) (na * L)),
      bt((size_t) (na * B)), dc((size_t) (na * B)), v((size_t) B);
  std::vector<int32_t> idx((size_t) n);
  for (int64_t r = 0; r < B; ++r) {
    SIMLEV_CHECK_INTERRUPT();
    if (sl_boot_idx_stationary(cx, rs, n, n, block, idx.data()) != SL_OK) return false;
    for (int64_t i = 0; i < n; ++i) {
      const int64_t s = idx[(size_t) i] - 1;
      yb[(size_t) i] = ys[s];
      for (int64_t a = 0; a < na; ++a) Xb[(size_t) (i + n * a)] = Xa[s + n * a];
      for (int64_t j = 0; j < m; ++j) Mb[(size_t) (i + n * j)] = M[s + n * j];
    }
    for (int64_t a = 0; a < na; ++a) {   // je Anlage einzeln: ein Abbruch betrifft nur diese Anlage
      double* o = ob.data() + a * L;
      if (!rv_tail_covar(n, 1, m, yb.data(), Xb.data() + n * a, Mb.data(), q, 0, o)) return false;
      const bool ab = o[5] == 2 || o[6] == 2 || o[7] == 2 || o[5] < 0 || o[6] < 0 || o[7] < 0;
      bt[(size_t) (a * B + r)] = ab ? SIMLEV_NA : o[0];
      dc[(size_t) (a * B + r)] = ab ? SIMLEV_NA : o[3];
    }
  }
  const double pq[2] = {0.05, 0.95};
  for (int64_t a = 0; a < na; ++a) {
    double* o = out + 7 * a;
    int64_t nf = 0;
    for (int s = 0; s < 2; ++s) {
      const double* A = (s == 0 ? bt.data() : dc.data()) + a * B;
      int64_t nv = 0;
      for (int64_t r = 0; r < B; ++r) if (A[r] == A[r]) v[(size_t) nv++] = A[r];
      if (s == 0) nf = B - nv;
      o[3 * s] = rv_sd(nv, v.data());
      o[3 * s + 1] = o[3 * s + 2] = SIMLEV_NA;
      if (nv > 0 && sl_r_quantile(nv, v.data(), 2, pq, 7, o + 3 * s + 1) != SL_OK) return false;
    }
    o[6] = (double) nf;
  }
  return true;
}

// rollierende Korrelation von dependence_analysis je Paar (Folge von combn): cv / sqrt(pmax(vx vy, 1e-300)) mit
// cv, vx, vy aus roll_cov_p (Fenster w); out n x npair, dahinter die Zahl der Fenster mit vx vy <= 1e-300.
static bool rv_dep_rollcor(int64_t n, int64_t d, const double* X, int64_t w, int regel, double* out) {
  if (w > INT_MAX) return false;   // Fensterlaenge als int an roll_cov_p (op 48 prueft [1, 2147483647])
  std::vector<double> cv((size_t) (n + 1)), vx((size_t) (n + 1)), vy((size_t) (n + 1));
  int64_t p = 0, nflach = 0;
  for (int64_t i = 0; i < d - 1; ++i)
    for (int64_t j = i + 1; j < d; ++j, ++p) {
      const double *x = X + n * i, *y = X + n * j;
      roll_cov_p(n, x, y, (int) w, cv.data());
      roll_cov_p(n, x, x, (int) w, vx.data());
      roll_cov_p(n, y, y, (int) w, vy.data());
      double* o = out + n * p;
      for (int64_t t = 0; t < n; ++t) {
        const double a = vx[(size_t) t], b = vy[(size_t) t], pv = a * b;
        if (regel == 1) {
          // seit 1.7.0: Fenster ohne Schwankung (eine der Reihen mit Standardabweichung <= SL_SD_FLACH) -> NA
          if (a == a && b == b && (std::sqrt(a > 0 ? a : 0.0) <= SL_SD_FLACH || std::sqrt(b > 0 ? b : 0.0) <= SL_SD_FLACH)) {
            o[t] = SIMLEV_NA; ++nflach; continue;
          }
        }
        const double pm = pv != pv ? pv : (ROLLCOR_P_MIN > pv ? ROLLCOR_P_MIN : pv);
        if (regel == 0 && pv == pv && pv <= ROLLCOR_P_MIN) ++nflach;
        const double sq = std::sqrt(pm), c = cv[(size_t) t];
        o[t] = c / sq;
      }
    }
  out[n * p] = (double) nflach;
  return true;
}

// Blocklaenge und Pruefung auf Schwankung von dependence_analysis: out d + 1: je Spalte 1, wenn die
// Standardabweichung nicht > 0 ist (regel 0), dahinter min(max(2, max(bl)), n / 10) mit bl je Paar =
// rv_pw_block(scale(x) scale(y)) (stationaer); NA, wenn eine Spalte ohne Schwankung ist.
static bool rv_dep_block(int64_t n, int64_t d, const double* X, double* out) {
  std::vector<double> a((size_t) (n + 1)), b((size_t) (n + 1)), z((size_t) (n + 1));
  bool flach = false;
  for (int64_t j = 0; j < d; ++j) {
    const double v = sl_r_var(n, X + n * j), sd = v != v ? v : std::sqrt(v);
    out[j] = sd > 0 ? 0.0 : 1.0;
    flach = flach || !(sd > 0);
  }
  out[d] = SIMLEV_NA;
  if (flach) return true;
  double mb = 0.0;
  bool erst = true;
  for (int64_t i = 0; i < d - 1; ++i)
    for (int64_t j = i + 1; j < d; ++j) {
      double ca, sa, cb, sb, o2[2];
      std::memcpy(a.data(), X + n * i, (size_t) n * sizeof(double));
      std::memcpy(b.data(), X + n * j, (size_t) n * sizeof(double));
      if (slc_r_scale(n, 1, a.data(), 1, &ca, 1, &sa) != 0 || slc_r_scale(n, 1, b.data(), 1, &cb, 1, &sb) != 0) return false;
      for (int64_t t = 0; t < n; ++t) z[(size_t) t] = a[(size_t) t] * b[(size_t) t];
      rv_pw_block(n, z.data(), o2);
      if (erst || o2[0] > mb) mb = o2[0];
      erst = false;
    }
  const double m2 = mb > 2 ? mb : 2.0, n10 = (double) n / 10;
  out[d] = n10 < m2 ? n10 : m2;
  return true;
}

// op 23 (abh_qr_scale; Belegung in core/README.md)
static inline bool rv_op_23(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_23";
  rv_len_(fn, "par", np, 3);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX), p = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, rv_n(n) * p); rv_len_(fn, "out", nout, n * p + 2 * p);
  qr_scale_p(n, p, x, par[2] != 0, out, out + n * p, out + n * p + p);
  return true;
}

// op 24 (abh_qr_unscale; Belegung in core/README.md)
static inline bool rv_op_24(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_24";
  rv_len_(fn, "par", np, 2);
  const int64_t p = rv_i64_(fn, par, 0, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 3 * p); rv_len_(fn, "out", nout, p);
  qr_unscale_p(p, x, x + p, x + 2 * p, par[1] != 0, out);
  return true;
}

// op 48 (abh_dep_rollcor; Belegung in core/README.md)
static inline bool rv_op_48(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_48";
  rv_len_(fn, "par", np, 4);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX), d = rv_i64_(fn, par, 1, 2, RV_N_MAX);
  const int64_t w = rv_i64_(fn, par, 2, 1, INT_MAX);
  const int regel = rv_int_(fn, par, 3, 0, 1);
  rv_len_(fn, "x", nx, rv_n(n) * d);
  int64_t ne = 0;
  if (__builtin_mul_overflow(d, d - 1, &ne)) rv_len_(fn, "out", nout, rv_l{0, true});
  rv_len_(fn, "out", nout, rv_n(n) * (ne / 2) + 1);
  return rv_dep_rollcor(n, d, x, w, regel, out);
}

// op 49 (abh_dep_block; Belegung in core/README.md)
static inline bool rv_op_49(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_49";
  rv_len_(fn, "par", np, 3);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX), d = rv_i64_(fn, par, 1, 2, RV_N_MAX);
  rv_par_(fn, par, 2, par[2] == 0, "{0}");
  rv_len_(fn, "x", nx, rv_n(n) * d); rv_len_(fn, "out", nout, d + 1);
  return rv_dep_block(n, d, x, out);
}

// op 50 (abh_tail_covar; Belegung in core/README.md)
static inline bool rv_op_50(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_50";
  rv_len_(fn, "par", np, 5);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX), na = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  const int64_t m = rv_i64_(fn, par, 2, 0, RV_N_MAX), B = rv_i64_(fn, par, 4, 0, 0);
  rv_len_(fn, "x", nx, rv_n(n) * (rv_n(1) + na + m)); rv_len_(fn, "out", nout, rv_n(na) * (8 + 3 * n));
  return rv_tail_covar(n, na, m, x, x + n, x + n + n * na, par[3], B, out);
}

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

// op 58 Art 0 (rv_dep; abh_pobs): .pobs: rank(x, "average") / (n + 1)
static inline bool rv_dep_0(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
  std::vector<double> v, rk;
  std::vector<int64_t> pos;
  for (int64_t i = 0; i < nx; ++i) if (x[i] == x[i]) { v.push_back(x[i]); pos.push_back(i); }
  const int64_t m = (int64_t) v.size();
  rk.resize((std::size_t) m);
  if (m > 0 && sl_r_rank(m, v.data(), 0, rk.data()) != 0) return false;
  double nxt = (double) m;                                    // NA zuletzt in ihrer Reihenfolge (na.last = TRUE)
  for (int64_t i = 0; i < nx; ++i) out[i] = -1;
  for (int64_t q = 0; q < m; ++q) out[pos[(std::size_t) q]] = rk[(std::size_t) q];
  for (int64_t i = 0; i < nx; ++i) if (out[i] == -1 && x[i] != x[i]) out[i] = ++nxt;
  const double d = (double) (nx + 1);
  for (int64_t i = 0; i < nx; ++i) out[i] = out[i] / d;
  return true;
}

// op 58 Art 1 (rv_dep; abh_threshold): Vergleich mit einer Schwelle: 0 x >= s, 1 x < s
static inline bool rv_dep_1(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, nx);
  rv_par_(fn, par, 2, par[2] == 0 || par[2] == 1, "{0, 1}");
  for (int64_t i = 0; i < nx; ++i)
    out[i] = x[i] != x[i] ? SIMLEV_NA : ((par[2] == 0 ? x[i] >= par[1] : x[i] < par[1]) ? 1.0 : 0.0);
  return true;
}

// op 58 Art 2 (rv_dep; abh_cut_code): cut(x, breaks) als Code (0 = NA)
static inline bool rv_dep_2(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 5);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), nb = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, n + nb); rv_len_(fn, "out", nout, n);
  std::vector<double> b(x + n, x + n + nb);
  std::sort(b.begin(), b.end());
  sl_r_bincode(n, x, nb, b.data(), par[3] != 0, par[4] != 0, out);
  for (int64_t i = 0; i < n; ++i) if (out[i] != out[i]) out[i] = 0;
  return true;
}

// op 58 Art 3 (rv_dep; abh_class_rows): Zeilen je Klasse 1..nl (Code 0 = NA zaehlt nicht)
static inline bool rv_dep_3(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 2);
  const int64_t nl = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "out", nout, nl);
  for (int64_t j = 0; j < nl; ++j) out[j] = 0;
  for (int64_t i = 0; i < nx; ++i) {
    const double c = x[i];
    if (c >= 1 && c <= (double) nl && c == std::floor(c)) out[(int64_t) c - 1] += 1;
  }
  return true;
}

// op 58 Art 4 (rv_dep; abh_qr_sd): max(sd(y), 1e-12) wie R
static inline bool rv_dep_4(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 1);
  const double s = rv_sd(nx, x);
  out[0] = s != s ? s : (s >= DEP_S_MIN ? s : DEP_S_MIN);
  return true;
}

// op 58 Art 5 (rv_dep; abh_tail_block): min(max(2, Blocklaenge von |y - mean(y)|), n / 10)
static inline bool rv_dep_5(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 1);
  double pw[2];
  rv_block_length(nx, 1, x, 1, false, pw);
  double b = pw[0];
  if (b == b) b = b > 2 ? b : 2.0;
  const double h = (double) nx / 10;
  out[0] = b != b ? b : (h < b ? h : b);
  return true;
}

// op 58 Art 6 (rv_dep; abh_log_diff): log(M) bzw. diff(log(M)) je Spalte
static inline bool rv_dep_6(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 4);
  const int64_t nr = rv_i64_(fn, par, 1, 0, RV_N_MAX), nc = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  const bool dif = par[3] != 0;
  rv_len_(fn, "x", nx, rv_n(nr) * nc);
  rv_len_(fn, "out", nout, dif ? (nr > 0 ? nr - 1 : 0) * nc : nr * nc);
  if (!dif) {
    for (int64_t i = 0; i < nx; ++i) out[i] = sl_r_log1(x[i]);
    return true;
  }
  for (int64_t j = 0; j < nc; ++j)
    for (int64_t i = 0; i + 1 < nr; ++i) {
      const double a = sl_r_log1(x[i + 1 + nr * j]), b = sl_r_log1(x[i + nr * j]);
      out[i + (nr - 1) * j] = a - b;
    }
  return true;
}

// op 58 Art 8 (rv_dep; abh_vine_ic): Vine: loglik, Parameter, AIC, BIC
static inline bool rv_dep_8(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 4);
  const int64_t ne = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * ne);
  const double ll = sl_r_sum(ne, x, 0);
  slc_sum k = 0;
  for (int64_t i = 0; i < ne; ++i) k += x[ne + i];
  out[0] = ll; out[1] = k;
  out[2] = 2 * k - 2 * ll;
  out[3] = sl_r_log1(par[2]) * k - 2 * ll;
  return true;
}

// op 58 Art 14 (rv_dep; abh_bic_aic_order): copula_fit criterion bic_aic (seit 1.7.1)
static inline bool rv_dep_14(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  // x = (AIC je Familie, BIC je Familie), par[1] = Zahl m der Familien; out[0] = 1 Unabhaengigkeit (keine Familie
  // mit BIC unter 0, dem Kriterium der Unabhaengigkeit; wie SL_COP_BIC_AIC in sl_vine_fit), sonst 0;
  // out[1 ...] = order(AIC) (stabil, fehlende zuletzt)
  rv_len_(fn, "par", np, 2);
  const int64_t m = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * m); rv_len_(fn, "out", nout, m + 1);
  bool ind = true;
  for (int64_t i = 0; i < m; ++i) if (x[m + i] < 0) ind = false;
  std::vector<int64_t> o((std::size_t) m);
  int64_t no = 0;
  const int dec = 0;
  if (slc_r_order(m, 1, x, &dec, 1, o.data(), &no) != SL_OK || no != m) return false;
  out[0] = ind ? 1.0 : 0.0;
  for (int64_t i = 0; i < m; ++i) out[1 + i] = (double) o[(std::size_t) i];
  return true;
}

// op 63 Art 5 (rv_bcsc; abh_pct_returns): 100 * expm1(x)
static inline bool rv_bcsc_5(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
  if (nx > 0) sl_r_math1(SL_R_EXPM1, nx, x, out);
  for (int64_t i = 0; i < nx; ++i) out[i] = 100 * out[i];
  return true;
}

// op 63 Art 7 (rv_bcsc; abh_equal_w): 1 / n
static inline bool rv_bcsc_7(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
  out[0] = 1 / par[1];
  return true;
}

// op 63 Art 8 (rv_bcsc; abh_tau_cor): sin(pi * x / 2) (Kendalls tau -> Korrelation)
static inline bool rv_bcsc_8(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
  for (int64_t i = 0; i < nx; ++i) out[i] = std::isnan(x[i]) ? x[i] : sl_sin(M_PI * x[i] / 2);
  return true;
}
}  // namespace

#endif
