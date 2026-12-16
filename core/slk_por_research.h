// core/slk_por_research.h
// Rechenkerne der Portfolio-Optimierung: Projektion, QP, CVaR, Gewichte, Effizienzgrenze, reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_iba.cpp und r/src/b_por.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_iba.cpp und python/src/_ext_por.cpp).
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
//   proj_box_simplex   exakte Projektion auf {w : sum w = 1, lo <= w <= hi}
//                      (Knickpunkt-Verfahren, statt Bisektion)
//   qp_box_simplex     min 0.5 w'Qw + c'w auf dem beschraenkten Simplex
//                      (FISTA mit adaptivem Neustart, O'Donoghue & Candes 2015)
//   qp_max_ratio_p     groesster Quotient (m'w - rf) / sqrt(w'Qw) auf dem beschraenkten Simplex als ein
//                      quadratisches Programm (seit 1.6.6; max_sharpe, max_diversification; seit 1.7.0 nur fuer
//                      opt_weights, auf Zeigern wie qp_box_simplex_p, min_cvar_p und min_cdar_p)
//   min_cvar_core      minimaler CVaR (geglaettete Rockafellar-Uryasev-
//                      Formulierung, FISTA mit Schrittweitensuche)
//   opt_weights, frontier  (seit 1.7.0) Gewichte eines Optimierungsschritts (.opt_core: alle Verfahren samt der Suche
//                      entlang der Effizienzgrenze) und die Effizienzgrenze von portfolio_frontier
//
// Inhalt:     rv_pmin, rv_rho_linear, rv_p_adjust, rv_rank_tol, rv_nw_cov, boot_block_std, rv_svix_pretty, rv_op_12,
//             rv_op_19, rv_op_20, rv_op_26, rv_op_28, rv_op_29, rv_op_30, rv_op_51, rv_op_52, rv_op_53, rv_op_41.
#ifndef SLK_POR_RESEARCH_H
#define SLK_POR_RESEARCH_H

// Gleitkomma wie im Pilot (slk_iho_core.h): Abbruch bei -ffast-math; kein
// Zusammenziehen von a * b + c zu fma. Das Pragma steht nur dort, wo der Compiler
// fma ueberhaupt erzeugen kann (__FP_FAST_FMA, etwa aarch64 oder -mfma): auf
// x86-64 ohne FMA ist -ffp-contract=off wirkungslos, das GCC-Pragma optimize
// veraendert dort aber die Codeerzeugung der ganzen Datei (geprueft), und R soll
// denselben Maschinencode wie vor der Teilung ausfuehren. Python baut immer mit
// -ffp-contract=off (setup.py) und setzt SIMLEV_FP_CONTRACT_BY_FLAG; Julia ebenso
// (julia/deps/build.jl, C-ABI-Huelle in libslc).
#if defined(__FAST_MATH__)
#error "Gemeinsame Kerne duerfen nicht mit -ffast-math uebersetzt werden (Bitgleichheit)."
#endif
#if defined(__clang__)
#pragma STDC FP_CONTRACT OFF
#elif defined(_MSC_VER)
#pragma fp_contract (off)
#elif defined(__GNUC__) && (defined(__FP_FAST_FMA) || defined(__FP_FAST_FMAF)) && !defined(SIMLEV_FP_CONTRACT_BY_FLAG)
#pragma GCC optimize ("fp-contract=off")
#endif

#include "slk_iho_core.h"
#include "slc.h"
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
#if !defined(SIMLEV_NA) || !defined(SIMLEV_FAIL) || !defined(SIMLEV_NUM)
#error "Vor diesem Kern den Host einbinden: R simlev_capi.h, Python _ext_common.h (siehe slk_iho_core.h)."
#endif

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
#include "slk_kon_research.h"
#include "slk_ind_research.h"
#include "slk_sim_research.h"
#include "slk_aus_research.h"
#include "slk_boo_research.h"
#include "slk_abh_research.h"
#include "slk_reg_research.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
#define QPGI_S_MIN_REL (1e-13)
#define PF_RISIKO0_REL (1e-12)   /* Gesamtrisiko gilt als 0, wenn |Risiko| <= 1e-12 x Summe der Beträge seiner Summanden */
#define QPGI_ZN_MIN_REL (1e-12)
#define QPBS_L_MIN (1e-12)
#define SOFTPLUS_LINEAR_AB 30.0
#define LP_PIVOT_MIN (1e-13)
#define LP_REFAKTOR_TAKT 50
#define LP_DJ_TOL (1e-12)
#define LP_STALL_TOL (1e-14)
#define CVAR_LP_RUNDEN_MAX 1000
#define CVAR_LP_SCHNITT_TOL (1e-12)
#define CVAR_K_RUNDUNG_TOL (1e-12)
#define CVAR_LP_ZIEL_TOL (1e-9)
#define MINCVAR_LS_MAX 60
#define MINCVAR_LS_TOL (1e-15)
#define MINCVAR_DMAX_TOL (1e-9)
#define MINCDAR_GN_MIN (1e-12)
#define QP_IT_MAX 20000
#define SHARPE_GITTER_N 30
#define SHARPE_QP_TOL (1e-10)
#define SHARPE_SKALA_MAX 1e12
#define SHARPE_SKALA_MIN (1e-12)
#define SHARPE_QP_TOL_FEIN (1e-11)
#define SHARPE_GOLD_IT_MAX 25
#define OPTW_QP_TOL (1e-12)
#define OPTW_CVAR_IT_MAX 2000
#define OPTW_NULL_TOL (1e-12)
#define FRONTIER_QP_TOL (1e-12)
#define BOOT_BLOCK_MIN 2.0
#define DASH_TAGE_JAHR 365.25   /* Kalendertage je Jahr: Fenster und Annualisierung der rollierenden Renditen */
#define DASH_MONATE_JAHR 12     /* Titel der rollierenden Renditen: ganze Jahre bzw. Monate */
#define GOAL_PLOT_TEIL 20       /* Ausschnitt der Zielplanung: untere Grenze goal / 20 bzw. start_value / 20 */
#define DEP_S_MIN (1e-12)
#define TSP_FENSTER_FAKTOR 20
#define SVIX_PRETTY_HOCH 1.5
#define SVIX_PRETTY_U5 0.5
#define SVIX_PRETTY_ZELLE_MAX 10
namespace simlev {

// Laengen der Felder der Kerne dieser Datei (Meldungen wie die Pruefhilfen des Kerns, slc_gkx_internal.h): ist == soll
// bzw. ist >= soll; por_prod_ bildet a b ohne Ueberlauf (negativer Faktor oder Ueberlauf: Fehler)
static inline void por_len_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist != soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt %lld Werte", fn, feld, (long long) ist, (long long) soll);
}
static inline void por_cap_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist < soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt mindestens %lld Werte", fn, feld, (long long) ist,
                (long long) soll);
}
static inline int64_t por_prod_(const char* fn, const char* feld, int64_t a, int64_t b) {
  int64_t p = 0;
  if (a < 0 || b < 0 || __builtin_mul_overflow(a, b, &p))
    SIMLEV_FAIL("interner Fehler: %s: Laenge von %s nicht darstellbar (%lld x %lld)", fn, feld, (long long) a,
                (long long) b);
  return p;
}
// Ganzzahliger Steuerwert aus par[] (Methode, Merker): endlich, ganzzahlig und in [lo, hi] vor der Umwandlung, sonst
// interner Fehler
// por_bereich_ meldet einen Wert ausserhalb seines Bereichs (Text der Grenzen in bereich), etwa eine 64-Bit-Groesse vor
// der Umwandlung in int
static inline void por_bereich_(const char* fn, const char* arg, double wert, bool innen, const char* bereich) {
  if (!innen) SIMLEV_FAIL("interner Fehler: %s: %s = %.17g außerhalb %s", fn, arg, wert, bereich);
}
static inline int por_par_int_(const char* fn, const char* arg, double x, int lo, int hi) {
  if (!(x >= lo && x <= hi && x == std::floor(x)))
    SIMLEV_FAIL("interner Fehler: %s: %s = %.17g außerhalb [%d, %d]", fn, arg, x, lo, hi);
  return (int) x;
}



// ---------------------------------------------------------------------------
// Hilfen
// ---------------------------------------------------------------------------

// Projektion auf den Simplex mit Grenzen. g(t) = sum_i clip(v_i - t, lo_i, hi_i)
// faellt stueckweise linear in t; gesucht ist g(t) = 1. Die Knickpunkte sind
// v_i - hi_i (Komponente verlaesst die Obergrenze) und v_i - lo_i (erreicht die
// Untergrenze). Ergebnis ist exakt bis auf Rundung. Innere Fassung ohne Laengenpruefung (je Iteration der Loeser);
// Einstieg fuer die Sprachen: proj_box_simplex.
static void proj_box_simplex_p(const double* v, const double* lo, const double* hi, int n, double* out) {
  slc_sum slo = 0.0, shi = 0.0;
  for (int i = 0; i < n; ++i) { slo += lo[i]; shi += hi[i]; }
  if (shi <= 1.0) { for (int i = 0; i < n; ++i) out[i] = hi[i]; return; }
  if (slo >= 1.0) { for (int i = 0; i < n; ++i) out[i] = lo[i]; return; }
  std::vector<std::pair<double, int> > bp(2 * n);
  for (int i = 0; i < n; ++i) { bp[2 * i] = std::make_pair(v[i] - hi[i], +1); bp[2 * i + 1] = std::make_pair(v[i] - lo[i], -1); }
  std::sort(bp.begin(), bp.end());
  double t = bp[0].first, g = shi, t_star = bp[0].first;
  int k = 0;                                   // Anzahl freier Komponenten (Steigung -k)
  bool found = false;
  for (int j = 0; j < 2 * n; ++j) {
    const double tn = bp[j].first;
    const double gn = g - k * (tn - t);
    if (gn <= 1.0 && k > 0) { t_star = t + (g - 1.0) / k; found = true; break; }
    g = gn; t = tn; k += bp[j].second;
  }
  if (!found) t_star = t + (k > 0 ? (g - 1.0) / k : 0.0);
  for (int i = 0; i < n; ++i) out[i] = std::min(hi[i], std::max(lo[i], v[i] - t_star));
}

// Einstieg fuer die Sprachen: v und out je n Werte; Laengen n_lo = n_hi = n (falsch: interner Fehler), dann
// proj_box_simplex_p.
static void proj_box_simplex(const double* v, int64_t n_lo, const double* lo, int64_t n_hi, const double* hi, int n,
                             double* out) {
  por_len_("proj_box_simplex", "lo", n_lo, n);
  por_len_("proj_box_simplex", "hi", n_hi, n);
  proj_box_simplex_p(v, lo, hi, n, out);
}

// ---------------------------------------------------------------------------
// Projektion und quadratisches Programm
// ---------------------------------------------------------------------------

// Seit 1.6.6: duales Verfahren der aktiven Menge nach Goldfarb & Idnani (1983) fuer min 0.5 x'Gx + a'x unter
// linearen Nebenbedingungen n_c'x = b_c (Gleichungen, zuerst) und n_c'x >= b_c (G symmetrisch positiv definit,
// n x n spaltenweise). Die Nebenbedingungen liefert eine Klasse Cons (Anzahl, Gleichungen, Schlupf n_c'x - b_c,
// J'n_c, n_c'z, Wahl der am staerksten verletzten), so dass die Normalen nicht ausgeschrieben werden muessen:
// qp_gi_box_cons (e'x = beq, lo <= x <= hi) und qp_gi_ratio_cons (Sharpe-Transformation, siehe qp_gi_max_ratio).
// Ablauf wie im Aufsatz: Start im unbeschraenkten Minimum x = -G^-1 a (G = L L', J = L^-T), zuerst die Gleichungen
// (Richtung so, dass der Schlupf nicht positiv ist; sie verlassen die aktive Menge nie), dann je Schritt die am
// staerksten verletzte Ungleichung; Schrittrichtung z = J2 J2' n und r = R^-1 J1' n aus der QR-Zerlegung
// J' N = (R; 0) der aktiven Normalen, Teilschritt (Ungleichung verlaesst die aktive Menge, Multiplikator faellt auf 0)
// bzw. voller Schritt (neue Nebenbedingung aktiv); J und R werden mit Givens-Drehungen nachgefuehrt.
// Rueckgabe 0 = Optimum (x, aktive Menge in in_act), 1 = G nicht positiv definit (relativer Cholesky-Pivot <= 1e-13
// des groessten Diagonalelements), 2 = kein Abschluss (Schrittgrenze, Rundung, unzulaessig).
// Toleranzen (eigene Wahl): verletzt bei Schlupf < Cons::viol (Box: -1e-15, Gewichte sind Anteile), z gilt als 0 bei
// z'n <= 1e-12 |J'n|^2.
template <class Cons>
static int qp_gi_core(int n, const double* G, const double* a, Cons& cs, double* x, std::vector<char>& in_act) {
  if (n <= 0) return 2;
  double gmax = 0.0;
  for (int i = 0; i < n; ++i) gmax = std::max(gmax, G[i + (size_t) n * i]);
  if (!(gmax > 0.0) || !std::isfinite(gmax)) return 1;
  std::vector<double> Lc((size_t) n * n, 0.0), J((size_t) n * n, 0.0), R((size_t) n * n, 0.0);
  for (int j = 0; j < n; ++j) {                                   // G = L L' (L spaltenweise, unteres Dreieck)
    slc_sum s = G[j + (size_t) n * j];
    for (int k = 0; k < j; ++k) s -= Lc[j + (size_t) n * k] * Lc[j + (size_t) n * k];
    if (!(s > QPGI_S_MIN_REL * gmax)) return 1;
    const double d = std::sqrt(s);
    Lc[j + (size_t) n * j] = d;
    for (int i = j + 1; i < n; ++i) {
      slc_sum t = G[i + (size_t) n * j];
      for (int k = 0; k < j; ++k) t -= Lc[i + (size_t) n * k] * Lc[j + (size_t) n * k];
      Lc[i + (size_t) n * j] = t / d;
    }
  }
  for (int j = 0; j < n; ++j) {                                   // J = L^-T: Spalte j von J = Zeile j von L^-1
    // L^-1 e_j (Vorwaertseinsetzen); (L^-1)[i, j] steht in J[j, i]
    for (int i = 0; i < n; ++i) {
      slc_sum s = (i == j) ? 1.0 : 0.0;
      for (int k = j; k < i; ++k) s -= Lc[i + (size_t) n * k] * J[j + (size_t) n * k];
      J[j + (size_t) n * i] = (i < j) ? 0.0 : s / Lc[i + (size_t) n * i];
    }
  }
  std::vector<double> d(n), z(n), r(n + 1), u(n + 1);
  std::vector<int> act(n + 1);
  for (int k = 0; k < n; ++k) { slc_sum s = 0.0; for (int i = 0; i < n; ++i) s += J[i + (size_t) n * k] * a[i]; d[k] = s; }
  for (int i = 0; i < n; ++i) { slc_sum s = 0.0; for (int k = 0; k < n; ++k) s += J[i + (size_t) n * k] * d[k]; x[i] = -s; }
  const int nc = cs.count(), neq = cs.neq();
  in_act.assign(nc, 0);
  auto rot_j = [&](int k1, int k2, double cs_, double sn) {
    for (int i = 0; i < n; ++i) {
      const double t1 = J[i + (size_t) n * k1], t2 = J[i + (size_t) n * k2];
      J[i + (size_t) n * k1] = cs_ * t1 + sn * t2; J[i + (size_t) n * k2] = -sn * t1 + cs_ * t2;
    }
  };
  int q = 0;
  auto drop = [&](int l) {                                        // Nebenbedingung an Stelle l verlassen
    in_act[act[l]] = 0;
    for (int k = l; k < q - 1; ++k) {
      act[k] = act[k + 1]; u[k] = u[k + 1];
      for (int i = 0; i <= k + 1; ++i) R[i + (size_t) n * k] = R[i + (size_t) n * (k + 1)];
    }
    --q;
    for (int k = l; k < q; ++k) {                                 // Hessenberg -> Dreieck
      const double aa = R[k + (size_t) n * k], bb = R[k + 1 + (size_t) n * k];
      if (bb == 0.0) continue;
      const double h = sl_hypot(aa, bb), cs_ = aa / h, sn = bb / h;
      for (int c = k; c < q; ++c) {
        const double t1 = R[k + (size_t) n * c], t2 = R[k + 1 + (size_t) n * c];
        R[k + (size_t) n * c] = cs_ * t1 + sn * t2; R[k + 1 + (size_t) n * c] = -sn * t1 + cs_ * t2;
      }
      R[k + 1 + (size_t) n * k] = 0.0;
      rot_j(k, k + 1, cs_, sn);
    }
    for (int i = q; i < n; ++i) R[i + (size_t) n * q] = 0.0;
  };
  const int maxstep = 50 * (nc + 1) + 200;
  int steps = 0, ne = 0;
  for (;;) {
    int p = -1; double sp = 0.0;
    if (ne < neq) { p = ne++; cs.begin_eq(p, x); sp = cs.slack(p, x); }
    else {
      p = cs.pick(x, in_act.data(), sp);
      if (p < 0) break;
    }
    slc_sum up = 0.0;
    for (;;) {
      if (++steps > maxstep) return 2;
      cs.jtn(p, J.data(), d.data());
      slc_sum dd = 0.0; for (int k = 0; k < n; ++k) dd += d[k] * d[k];
      for (int i = 0; i < n; ++i) { slc_sum s = 0.0; for (int k = q; k < n; ++k) s += J[i + (size_t) n * k] * d[k]; z[i] = s; }
      for (int k = q - 1; k >= 0; --k) {
        slc_sum s = d[k]; for (int c = k + 1; c < q; ++c) s -= R[k + (size_t) n * c] * r[c];
        r[k] = s / R[k + (size_t) n * k];
      }
      double t1 = INFINITY; int l = -1;
      for (int k = 0; k < q; ++k) if (!cs.is_eq(act[k]) && r[k] > 0.0) { const double tk = u[k] / r[k]; if (tk < t1) { t1 = tk; l = k; } }
      const double zn = cs.dot(p, z.data());
      const double t2 = (zn > QPGI_ZN_MIN_REL * dd) ? -sp / zn : INFINITY;
      if (!std::isfinite(t1) && !std::isfinite(t2)) return 2;     // unzulaessig (kommt bei geprueften Grenzen nicht vor)
      if (!std::isfinite(t2)) {                                   // nur dualer Schritt
        for (int k = 0; k < q; ++k) u[k] -= t1 * r[k];
        up += t1; drop(l); continue;
      }
      const double t = std::min(t1, t2);
      for (int i = 0; i < n; ++i) x[i] += t * z[i];
      for (int k = 0; k < q; ++k) u[k] -= t * r[k];
      up += t;
      if (t2 <= t1) {                                             // voller Schritt: p wird aktiv
        for (int k = n - 1; k > q; --k) {
          if (d[k] == 0.0) continue;
          const double h = sl_hypot(d[k - 1], d[k]), cs_ = d[k - 1] / h, sn = d[k] / h;
          d[k - 1] = h; d[k] = 0.0;
          rot_j(k - 1, k, cs_, sn);
        }
        for (int i = 0; i <= q; ++i) R[i + (size_t) n * q] = d[i];
        act[q] = p; u[q] = up; in_act[p] = 1; ++q;
        break;
      }
      drop(l);                                                    // Teilschritt
      sp = cs.slack(p, x);
    }
  }
  return 0;
}

// Nebenbedingungen des Box-Simplex: 0 Gleichung e'x = beq (Normale eq_sgn * e), 1..n x_i >= lo_i,
// n+1..2n -x_i >= -hi_i
struct qp_gi_box_cons {
  int n; const double* lo; const double* hi; double beq; double eq_sgn;
  int count() const { return 2 * n + 1; }
  int neq() const { return 1; }
  bool is_eq(int c) const { return c == 0; }
  void begin_eq(int, const double* x) {                           // Richtung so, dass der Schlupf nicht positiv ist
    slc_sum s = 0.0; for (int i = 0; i < n; ++i) s += x[i];
    eq_sgn = (s - beq > 0.0) ? -1.0 : 1.0;
  }
  double slack(int c, const double* x) const {
    if (c == 0) { slc_sum s = 0.0; for (int i = 0; i < n; ++i) s += x[i]; return eq_sgn * (s - beq); }
    return c <= n ? x[c - 1] - lo[c - 1] : hi[c - n - 1] - x[c - n - 1];
  }
  void jtn(int c, const double* J, double* d) const {             // d = J' n_c
    for (int k = 0; k < n; ++k) {
      if (c == 0) { slc_sum s = 0.0; for (int i = 0; i < n; ++i) s += J[i + (size_t) n * k]; d[k] = eq_sgn * s; }
      else if (c <= n) d[k] = J[c - 1 + (size_t) n * k];
      else d[k] = -J[c - n - 1 + (size_t) n * k];
    }
  }
  double dot(int c, const double* z) const {
    slc_sum zn = 0.0;
    if (c == 0) { for (int i = 0; i < n; ++i) zn += z[i]; zn = eq_sgn * zn; }
    else zn = c <= n ? z[c - 1] : -z[c - n - 1];
    return zn;
  }
  int pick(const double* x, const char* in_act, double& sp) const {  // am staerksten verletzte Schranke, sonst -1
    int p = -1;
    double smin = -1e-15;
    for (int c = 1; c <= 2 * n; ++c) if (!in_act[c]) { const double s = slack(c, x); if (s < smin) { smin = s; p = c; } }
    if (p >= 0) sp = smin;
    return p;
  }
};

// Box-Simplex: min 0.5 x'Gx + a'x unter e'x = beq und lo <= x <= hi. Nach dem Verfahren: aktive Schranken genau
// gesetzt und die freien Variablen aus dem Gleichungssystem der aktiven Menge neu (Abschluss unten).
static int qp_gi_solve(int n, const double* G, const double* a, double beq, const double* lo, const double* hi,
                       double* x) {
  qp_gi_box_cons cs{n, lo, hi, beq, 1.0};
  std::vector<char> in_act;
  const int st = qp_gi_core(n, G, a, cs, x, in_act);
  if (st != 0) return st;
  for (int i = 0; i < n; ++i) {                                   // aktive Schranken genau setzen
    if (in_act[1 + i]) x[i] = lo[i]; else if (in_act[1 + n + i]) x[i] = hi[i];
  }
  // Abschluss: freie Variablen (keine Schranke aktiv) aus dem Gleichungssystem der aktiven Menge neu, damit die
  // Gleichung und die aktiven Schranken ohne die Rundung der Schritte gelten (sonst bleiben z. B. 1e-14 statt 0 und
  // verschieben Vergleiche der Aufrufer): min 0.5 x_F'G_FF x_F + (a_F + G_FA x_A)'x_F unter sum x_F = beq - sum x_A,
  // x_F = -G_FF^-1 (c_F + nu 1) (Cholesky von G_FF, Hauptuntermatrix von G); nur uebernommen, wenn die Schranken
  // dabei bis 1e-12 gelten
  {
    std::vector<int> fr;
    for (int i = 0; i < n; ++i) if (!in_act[1 + i] && !in_act[1 + n + i]) fr.push_back(i);
    const int m = (int) fr.size();
    slc_sum rest = beq;
    for (int i = 0; i < n; ++i) if (in_act[1 + i] || in_act[1 + n + i]) rest -= x[i];
    std::vector<double> xf(m);
    bool ok = true;
    if (m == 1) xf[0] = rest;
    else if (m > 1) {
      std::vector<double> C((size_t) m * m, 0.0), cf(m), u1(m, 1.0);
      for (int jj = 0; jj < m && ok; ++jj) {
        const int j = fr[jj];
        slc_sum s = G[j + (size_t) n * j];
        for (int k = 0; k < jj; ++k) s -= C[jj + (size_t) m * k] * C[jj + (size_t) m * k];
        if (!(s > 0.0)) { ok = false; break; }
        const double dg = std::sqrt(s);
        C[jj + (size_t) m * jj] = dg;
        for (int ii = jj + 1; ii < m; ++ii) {
          slc_sum t = G[fr[ii] + (size_t) n * j];
          for (int k = 0; k < jj; ++k) t -= C[ii + (size_t) m * k] * C[jj + (size_t) m * k];
          C[ii + (size_t) m * jj] = t / dg;
        }
      }
      if (ok) {
        for (int ii = 0; ii < m; ++ii) {
          const int i = fr[ii];
          slc_sum s = a[i];
          for (int k = 0; k < n; ++k) if (in_act[1 + k] || in_act[1 + n + k]) s += G[i + (size_t) n * k] * x[k];
          cf[ii] = s;
        }
        auto chsolve = [&](std::vector<double>& v) {              // v := G_FF^-1 v
          for (int ii = 0; ii < m; ++ii) { slc_sum s = v[ii]; for (int k = 0; k < ii; ++k) s -= C[ii + (size_t) m * k] * v[k]; v[ii] = s / C[ii + (size_t) m * ii]; }
          for (int ii = m - 1; ii >= 0; --ii) { slc_sum s = v[ii]; for (int k = ii + 1; k < m; ++k) s -= C[k + (size_t) m * ii] * v[k]; v[ii] = s / C[ii + (size_t) m * ii]; }
        };
        chsolve(cf); chsolve(u1);                                 // cf = G^-1 c_F, u1 = G^-1 1
        slc_sum s1 = 0.0, sc = 0.0;
        for (int ii = 0; ii < m; ++ii) { s1 += u1[ii]; sc += cf[ii]; }
        const double nu = -(rest + sc) / s1;
        for (int ii = 0; ii < m; ++ii) xf[ii] = -(cf[ii] + nu * u1[ii]);
      }
    }
    for (int ii = 0; ii < m && ok; ++ii) { const int i = fr[ii]; ok = std::isfinite(xf[ii]) && xf[ii] >= lo[i] - 1e-12 && xf[ii] <= hi[i] + 1e-12; }
    if (ok) for (int ii = 0; ii < m; ++ii) x[fr[ii]] = xf[ii];
  }
  for (int i = 0; i < n; ++i) { if (x[i] < lo[i]) x[i] = lo[i]; if (x[i] > hi[i]) x[i] = hi[i]; if (!std::isfinite(x[i])) return 2; }
  return 0;
}

// Box-Simplex-QP min 0.5 w'Qw + c'w unter sum w = 1, lo <= w <= hi mit Goldfarb-Idnani: feste Anlagen (lo = hi)
// vorab eingesetzt; sum lo >= 1 bzw. sum hi <= 1 wie proj_box_simplex. Rueckgabe wie qp_gi_solve.
static int qp_gi_box_simplex(const qr_mat& Q, const double* cvec, const double* lo, const double* hi, std::vector<double>& w) {
  const int N = Q.ncol();
  w.assign(N, 0.0);
  slc_sum slo = 0.0, shi = 0.0;
  for (int i = 0; i < N; ++i) { slo += lo[i]; shi += hi[i]; }
  if (shi <= 1.0) { for (int i = 0; i < N; ++i) w[i] = hi[i]; return 0; }
  if (slo >= 1.0) { for (int i = 0; i < N; ++i) w[i] = lo[i]; return 0; }
  std::vector<int> fr; slc_sum beq = 1.0;
  for (int i = 0; i < N; ++i) { if (lo[i] == hi[i]) { w[i] = lo[i]; beq -= lo[i]; } else fr.push_back(i); }
  const int n = (int) fr.size();
  if (n == 0) return 2;
  std::vector<double> G((size_t) n * n), a(n), l(n), h(n), x(n);
  for (int jj = 0; jj < n; ++jj) {
    const int j = fr[jj];
    for (int ii = 0; ii < n; ++ii) G[ii + (size_t) n * jj] = 0.5 * (Q(fr[ii], j) + Q(j, fr[ii]));
    slc_sum s = cvec[j];
    for (int k = 0; k < N; ++k) if (lo[k] == hi[k] && lo[k] != 0.0) s += Q(j, k) * lo[k];
    a[jj] = s; l[jj] = lo[j]; h[jj] = hi[j];
  }
  const int st = qp_gi_solve(n, G.data(), a.data(), beq, l.data(), h.data(), x.data());
  if (st != 0) return st;
  for (int jj = 0; jj < n; ++jj) w[fr[jj]] = x[jj];
  return 0;
}

// Seit 1.6.6: Portfolio mit dem groessten Quotienten (m'w - rf) / sqrt(w'Qw) auf {sum w = 1, lo <= w <= hi}
// (max_sharpe; max_diversification mit m = Volatilitaeten, rf = 0) als ein quadratisches Programm nach Cornuejols &
// Tuetuencue (2007, Abschnitt 8.2): mit y = kappa w, kappa = 1 / (m'w - rf) > 0 und der Ueberrendite e = m - rf
//   min y'Qy  unter  e'y = 1,  y_i - lo_i sum(y) >= 0,  hi_i sum(y) - y_i >= 0;  w = y / sum(y).
// Feste Anlagen (lo_i = hi_i) als Gleichung y_i - lo_i sum(y) = 0. Obergrenzen >= 1 entfallen: aus den
// Untergrenzen folgt sum(y) (1 - sum lo) >= 0, also sum(y) >= 0, y_i >= 0 und y_i <= sum(y). Die Gleichung ist
// skaliert, e'y = E mit E = groesste Ueberrendite auf der Menge (gierig: lo, dann der Rest nach absteigender
// Ueberrendite bis hi, Gleichstand kleinere Nummer), damit sum(y) >= 1 und die Toleranzen wie bei Gewichten gelten.
// Rueckgabe 0 = Optimum in w; 3 = keine Ueberrendite > 0 (E <= 0, das Programm ist unloesbar), 1 und 2 wie
// qp_gi_core; dann suchen die Aufrufer wie bisher entlang der Effizienzgrenze. Abschluss: aktive Untergrenzen,
// Obergrenzen und feste Anlagen genau gesetzt, die freien Gewichte y_F / sum(y_F) mal dem Rest bis 1.
static int qp_gi_max_ratio(const qr_mat& Q, const double* m, double rf, const double* lo, const double* hi,
                           std::vector<double>& w) {
  const int n = Q.ncol();
  w.assign(n, 0.0);
  if (n <= 0) return 2;
  slc_sum slo = 0.0, shi = 0.0;
  for (int i = 0; i < n; ++i) { slo += lo[i]; shi += hi[i]; }
  if (shi <= 1.0) { for (int i = 0; i < n; ++i) w[i] = hi[i]; return 0; }      // wie qp_gi_box_simplex
  if (slo >= 1.0) { for (int i = 0; i < n; ++i) w[i] = lo[i]; return 0; }
  std::vector<double> e(n);
  for (int i = 0; i < n; ++i) { e[i] = m[i] - rf; if (!std::isfinite(e[i]) || !std::isfinite(lo[i])) return 2; }
  // groesste Ueberrendite auf der Menge (gierig)
  std::vector<int> o(n); std::iota(o.begin(), o.end(), 0);
  std::stable_sort(o.begin(), o.end(), [&](int a, int b) { return e[a] > e[b]; });
  slc_sum rest = 1.0, E = 0.0;
  for (int i = 0; i < n; ++i) rest -= lo[i];
  for (int k = 0; k < n; ++k) {
    const int i = o[k];
    const double add = std::max(0.0, std::min(hi[i] - lo[i], (double) rest));
    E += e[i] * (lo[i] + add); rest -= add;
  }
  if (!(E > 0.0) || !std::isfinite(E)) return 3;
  qp_gi_ratio_cons cs;
  cs.n = n; cs.e = e.data(); cs.beq = E;
  cs.art.push_back(0); cs.idx.push_back(-1); cs.coef.push_back(0.0);
  for (int i = 0; i < n; ++i) if (lo[i] == hi[i]) { cs.art.push_back(1); cs.idx.push_back(i); cs.coef.push_back(lo[i]); }
  cs.ne_ = (int) cs.art.size();
  for (int i = 0; i < n; ++i) if (lo[i] != hi[i]) { cs.art.push_back(1); cs.idx.push_back(i); cs.coef.push_back(lo[i]); }
  for (int i = 0; i < n; ++i) if (lo[i] != hi[i] && hi[i] < 1.0) { cs.art.push_back(2); cs.idx.push_back(i); cs.coef.push_back(hi[i]); }
  cs.sgn.assign(cs.art.size(), 1.0);
  std::vector<double> G((size_t) n * n), a(n, 0.0), y(n);
  for (int j = 0; j < n; ++j) for (int i = 0; i < n; ++i) G[i + (size_t) n * j] = 0.5 * (Q(i, j) + Q(j, i));
  std::vector<char> in_act;
  const int st = qp_gi_core(n, G.data(), a.data(), cs, y.data(), in_act);
  if (st != 0) return st;
  // Abschluss
  std::vector<char> fest(n, 0);
  slc_sum rem = 1.0;
  for (int c = 1; c < cs.count(); ++c) if (in_act[c]) {
    const int i = cs.idx[c];
    if (fest[i]) continue;
    fest[i] = 1; w[i] = cs.coef[c]; rem -= w[i];
  }
  slc_sum sF = 0.0, s = 0.0;
  for (int i = 0; i < n; ++i) { s += y[i]; if (!fest[i]) sF += y[i]; }
  if (!(s > 0.0) || !std::isfinite(s)) return 2;
  int kmax = -1;
  for (int i = 0; i < n; ++i) if (!fest[i]) {
    w[i] = sF > 0.0 ? (y[i] / sF) * rem : y[i] / s;
    if (w[i] < lo[i]) w[i] = lo[i];
    if (w[i] > hi[i]) w[i] = hi[i];
    if (kmax < 0 || w[i] > w[kmax]) kmax = i;
  }
  for (int i = 0; i < n; ++i) if (!std::isfinite(w[i])) return 2;
  // Summe 1 bis auf die Rundung eines Gewichts (sonst verschiebt die Normierung der Aufrufer w / sum(w) auch die
  // genau gesetzten Grenzen): Rest 1 - sum(w) aus der kompensierten Summe (Neumaier) beim groessten freien Gewicht
  if (kmax >= 0) {
    slc_acc a1;
    slc_acc_init(&a1, 0.0);
    for (int i = 0; i < n; ++i) slc_acc_add(&a1, w[i]);
    w[kmax] += (1.0 - a1.s) - a1.c;
    if (w[kmax] < lo[kmax]) w[kmax] = lo[kmax];
    if (w[kmax] > hi[kmax]) w[kmax] = hi[kmax];
  }
  return 0;
}

// Auf Zeigern (seit 1.7.0): Q nr x n spaltenweise (nr >= n), m, lo, hi je n; Gewichte in w (n). Rueckgabe 0 = Optimum,
// sonst der Code von qp_gi_max_ratio (1 nicht positiv definit, 2 kein Abschluss, 3 keine Ueberrendite > 0) und NA in
// allen Elementen von w; dann suchen die Aufrufer wie bisher.
static int qp_max_ratio_p(int nr, int n, const double* Q, const double* m, double rf, const double* lo, const double* hi,
                          double* w) {
  std::vector<double> wv;
  const int st = qp_gi_max_ratio(qr_mat{Q, nr, n}, m, rf, lo, hi, wv);
  for (int i = 0; i < n; ++i) w[i] = st != 0 ? SIMLEV_NA : wv[i];
  return st;
}

// Seit 1.6.6: L nicht positiv (NaN) = "selbst waehlen": zuerst Goldfarb-Idnani (qp_gi_box_simplex); ist Q
// nicht positiv definit oder kommt das Verfahren nicht zum Abschluss, FISTA wie bisher mit L = groesster Eigenwert
// von Q (sl_eigen_sym, wie bisher die Aufrufer ueber .sl_eigen_sym), mindestens 1e-12. Mit L > 0 FISTA wie bis 1.6.5.
// Auf Zeigern (seit 1.7.0): Q nr x n spaltenweise (nr >= n), cvec, lo, hi, w0 je n; Ergebnis in w (n). Rueckgabe 0 gut,
// 1 = sl_eigen_sym gescheitert (Text in cx->msg; die Host-Huelle gibt ihn wie bisher als Fehler aus).
static int qp_box_simplex_p(int nr, int n, const double* Qa, const double* cvec, const double* lo, const double* hi,
                            const double* w0, double L, int maxit, double tol, double* wout, sl_ctx* cx) {
  const qr_mat Q = {Qa, nr, n};
  if (!(L > 0.0)) {
    std::vector<double> wg;
    if (qp_gi_box_simplex(Q, cvec, lo, hi, wg) == 0) { for (int i = 0; i < n; ++i) wout[i] = wg[i]; return 0; }
    std::vector<double> A((size_t) n * n), ev(n > 0 ? n : 1);
    for (int j = 0; j < n; ++j) for (int i = 0; i < n; ++i) A[i + (size_t) n * j] = Q(i, j);
    if (n > 0 && sl_eigen_sym(cx, n, (int64_t) A.size(), A.data(), 0, ev.data(), 0, NULL) != SL_OK) return 1;
    L = n > 0 ? ev[0] : 0.0;
    if (!(L >= QPBS_L_MIN)) L = (L != L) ? L : QPBS_L_MIN;                  // wie max(values, 1e-12) (NaN bleibt)
  }
  std::vector<double> w(n), y(n), wn(n), g(n), tmp(n);
  proj_box_simplex_p(w0, lo, hi, n, w.data());
  y = w;
  double t = 1.0;
  for (int it = 0; it < maxit; ++it) {
    for (int i = 0; i < n; ++i) {
      double s = cvec[i];
      for (int j = 0; j < n; ++j) s += Q(i, j) * y[j];
      g[i] = s;
      tmp[i] = y[i] - s / L;
    }
    proj_box_simplex_p(tmp.data(), lo, hi, n, wn.data());
    double dmax = 0.0, dir = 0.0;
    for (int i = 0; i < n; ++i) { dmax = std::max(dmax, std::fabs(wn[i] - w[i])); dir += g[i] * (wn[i] - w[i]); }
    if (dmax < tol) { w = wn; break; }
    if (dir > 0.0) { t = 1.0; y = wn; w = wn; continue; }      // Neustart
    const double tn = (1.0 + std::sqrt(1.0 + 4.0 * t * t)) / 2.0;
    const double mom = (t - 1.0) / tn;
    for (int i = 0; i < n; ++i) y[i] = wn[i] + mom * (wn[i] - w[i]);
    w = wn; t = tn;
  }
  for (int i = 0; i < n; ++i) wout[i] = w[i];
  return 0;
}

// Einstieg fuer die Sprachen (Host-Sichten): wie qp_box_simplex_p, Fehler von sl_eigen_sym mit SIMLEV_FAIL.
// Laengen (geprueft vor jeder Arbeit): Q quadratisch (so viele Zeilen wie Spalten), cvec, lo, hi, w0 je Q.ncol() Werte.
static auto qp_box_simplex(simlev_host::NumMat Q, simlev_host::NumVec cvec, simlev_host::NumVec lo, simlev_host::NumVec hi, simlev_host::NumVec w0, double L, int maxit, double tol) {
  const int n = Q.ncol();
  {
    static const char* fn = "qp_box_simplex";
    if (Q.nrow() != n)
      SIMLEV_FAIL("interner Fehler: %s: Q hat %lld statt %d Zeilen", fn, (long long) Q.nrow(), n);
    // Zeilenzahl von Q (Strukturgroesse) als int an qp_box_simplex_p
    por_bereich_(fn, "nr", (double) Q.nrow(), Q.nrow() <= INT_MAX, "[0, 2147483647]");
    por_len_(fn, "cvec", (int64_t) cvec.size(), n);
    por_len_(fn, "lo", (int64_t) lo.size(), n);
    por_len_(fn, "hi", (int64_t) hi.size(), n);
    por_len_(fn, "w0", (int64_t) w0.size(), n);
  }
  std::vector<double> w(n);
  sl_ctx cx; sl_ctx_init(&cx);
  if (qp_box_simplex_p((int) Q.nrow(), n, Q.begin(), cvec.begin(), lo.begin(), hi.begin(), w0.begin(), L, maxit, tol,
                       w.data(), &cx) != 0)
    SIMLEV_FAIL("%s", cx.msg);
  return SIMLEV_COPY(w.begin(), w.end());
}

// ---------------------------------------------------------------------------
// Minimaler CVaR
// ---------------------------------------------------------------------------

static inline double softplus(double z) { return z > SOFTPLUS_LINEAR_AB ? z : sl_log1p(sl_exp(z)); }
// seit 1.6.4 fuer z < 0 exp(z) einmal (derselbe Wert wie zwei Aufrufe)
static inline double logistic(double z) {
  if (z >= 0.0) return 1.0 / (1.0 + sl_exp(-z));
  const double e = sl_exp(z);
  return e / (1.0 + e);
}

// ---------------------------------------------------------------------------
// Lineares Programm fuer min_cvar und min_cdar (seit 1.6.6)
// ---------------------------------------------------------------------------

// Revidiertes primales Simplex-Verfahren mit beschraenkten Variablen und verallgemeinerten oberen Schranken (GUB;
// Dantzig & Van Slyke 1967): min c'x unter A x = b (r Kopplungszeilen), sum_{j in S} x_j = c_S je Menge S (jede
// Variable in hoechstens einer Menge), lb <= x <= ub. Je Menge ist genau eine Basisvariable der Schluessel; die
// Arbeitsbasis W (r x r) enthaelt die uebrigen Basisvariablen mit den Spalten A_j - A_Schluessel (Mitglieder) bzw.
// A_j (ohne Menge); die Schluessel folgen aus den Mengengleichungen. W^-1 dicht (zeilenweise), je Tausch per
// Pivotschritt nachgefuehrt, alle 50 Schritte neu (Gauss-Jordan mit Spaltenpivot). Faellt ein Schluessel auf seine
// Schranke, wird zuerst ein Mitglied derselben Menge aus W Schluessel (W^-1 = E W^-1 mit einer Zeilenumformung), dann
// verlaesst der alte Schluessel W wie jede Basisvariable; ohne Mitglied in W wird die eintretende Variable Schluessel.
// Eintretende Variable nach Dantzig (groesster reduzierter Preis), nach 2 r + 10 Schritten ohne Abnahme des Zielwerts
// die Regel von Bland (1977); Quotiententest mit Schrankentausch der eintretenden Variablen. Spalten duenn als
// (Zeile, Wert). Startbasis vom Aufrufer (zulaessig). Toleranzen (eigene Wahl, Daten auf Betrag <= 1 skaliert):
// reduzierter Preis 1e-12, Pivot 1e-11 relativ zur groessten Aenderung. Variablen und Mengen wachsen mit der Zahl der
// Szenarien (Nummern int64_t), Zeilen r = N + 1 (int).
struct BkLp {
  int r = 0;
  std::vector<double> b, cost, lb, ub, x, Winv, cS;
  std::vector<std::vector<std::pair<int, double> > > col;
  std::vector<int> stat;                 // stat: -1 in W, -2 Schluessel, 0 untere, 1 obere Schranke, 2 frei (0)
  std::vector<int64_t> head, set_of, key;
  std::vector<std::vector<int64_t> > members;
  int64_t add_col(double c, double l, double u, int64_t s) {
    col.emplace_back(); cost.push_back(c); lb.push_back(l); ub.push_back(u); x.push_back(0.0); stat.push_back(0);
    set_of.push_back(s); if (s >= 0) members[s].push_back((int64_t) cost.size() - 1);
    return (int64_t) cost.size() - 1;
  }
  int64_t add_set(double c) {
    cS.push_back(c); members.emplace_back(); key.push_back(-1);
    return (int64_t) cS.size() - 1;
  }
  void set_nonbasic(int64_t j, int s) { stat[j] = s; x[j] = s == 0 ? lb[j] : (s == 1 ? ub[j] : 0.0); }
  void abar(int64_t j, double* out) const {                       // A_j bzw. A_j - A_Schluessel
    std::fill(out, out + r, 0.0);
    for (const auto& e : col[j]) out[e.first] += e.second;
    const int64_t s = set_of[j];
    if (s >= 0 && key[s] != j) for (const auto& e : col[key[s]]) out[e.first] -= e.second;
  }
  bool refactor() {
    std::vector<double> Wm((size_t) r * r), a(r);
    for (int k = 0; k < r; ++k) { abar(head[k], a.data()); for (int i = 0; i < r; ++i) Wm[(size_t) i * r + k] = a[i]; }
    Winv.assign((size_t) r * r, 0.0);
    for (int i = 0; i < r; ++i) Winv[(size_t) i * r + i] = 1.0;
    for (int c = 0; c < r; ++c) {
      int piv = c; double mx = std::fabs(Wm[(size_t) c * r + c]);
      for (int i = c + 1; i < r; ++i) if (std::fabs(Wm[(size_t) i * r + c]) > mx) { mx = std::fabs(Wm[(size_t) i * r + c]); piv = i; }
      if (!(mx > LP_PIVOT_MIN)) return false;
      if (piv != c) for (int k = 0; k < r; ++k) { std::swap(Wm[(size_t) c * r + k], Wm[(size_t) piv * r + k]); std::swap(Winv[(size_t) c * r + k], Winv[(size_t) piv * r + k]); }
      const double dv = Wm[(size_t) c * r + c];
      for (int k = 0; k < r; ++k) { Wm[(size_t) c * r + k] /= dv; Winv[(size_t) c * r + k] /= dv; }
      for (int i = 0; i < r; ++i) if (i != c) {
        const double f = Wm[(size_t) i * r + c];
        if (f == 0.0) continue;
        for (int k = 0; k < r; ++k) { Wm[(size_t) i * r + k] -= f * Wm[(size_t) c * r + k]; Winv[(size_t) i * r + k] -= f * Winv[(size_t) c * r + k]; }
      }
    }
    // rhs = b - sum_S c_S A_key - sum_{nicht Basis} x_j Abar_j; x_W = W^-1 rhs; Schluessel aus den Mengengleichungen
    std::vector<double> rhs(b);
    for (int64_t s = 0; s < (int64_t) cS.size(); ++s)
      for (const auto& e : col[key[s]]) rhs[e.first] -= cS[s] * e.second;
    for (int64_t j = 0; j < (int64_t) cost.size(); ++j) if (stat[j] >= 0 && x[j] != 0.0) { abar(j, a.data()); for (int i = 0; i < r; ++i) rhs[i] -= a[i] * x[j]; }
    for (int k = 0; k < r; ++k) { slc_sum s = 0.0; for (int i = 0; i < r; ++i) s += Winv[(size_t) k * r + i] * rhs[i]; x[head[k]] = s; }
    for (int64_t s = 0; s < (int64_t) cS.size(); ++s) {
      slc_sum v = cS[s]; for (int64_t j : members[s]) if (j != key[s]) v -= x[j];
      x[key[s]] = v;
    }
    return true;
  }
  void duals(std::vector<double>& pi) const {                     // pi' = cbar_W' W^-1
    pi.assign(r, 0.0);
    for (int k = 0; k < r; ++k) {
      const int64_t j = head[k], s = set_of[j];
      const double ck = cost[j] - (s >= 0 ? cost[key[s]] : 0.0);
      if (ck == 0.0) continue;
      for (int i = 0; i < r; ++i) pi[i] += ck * Winv[(size_t) k * r + i];
    }
  }
  double ra(int64_t j, const std::vector<double>& pi) const { slc_sum v = cost[j]; for (const auto& e : col[j]) v -= pi[e.first] * e.second; return v; }
  // 0 = Optimum, 1 = unbeschraenkt, 2 = Schrittgrenze, 3 = Basis singulaer
  int solve(int64_t maxit) {
    const int64_t n = (int64_t) cost.size(), nS = (int64_t) cS.size();
    if (!refactor()) return 3;
    std::vector<double> pi, sig(nS), al(r), rho(nS, 0.0), a(r);
    std::vector<int64_t> touched; std::vector<char> mark(nS, 0);
    int64_t stall = 0;
    for (int64_t it = 0; it < maxit; ++it) {
      SIMLEV_CHECK_INTERRUPT();                                  // je Simplexschritt (O(Spalten + r^2), ab etwa 0,1 ms)
      if (it > 0 && it % LP_REFAKTOR_TAKT == 0 && !refactor()) return 3;
      duals(pi);
      for (int64_t s = 0; s < nS; ++s) sig[s] = ra(key[s], pi);
      const bool bland = stall > 2 * r + 10;
      int64_t q = -1; double dq = 0.0, best = 0.0;
      for (int64_t j = 0; j < n; ++j) {
        if (stat[j] < 0) continue;
        const double dj = ra(j, pi) - (set_of[j] >= 0 ? sig[set_of[j]] : 0.0);
        double gain = 0.0;
        if (stat[j] == 0) { if (dj < -LP_DJ_TOL && ub[j] > lb[j]) gain = -dj; }
        else if (stat[j] == 1) { if (dj > LP_DJ_TOL && ub[j] > lb[j]) gain = dj; }
        else if (std::fabs(dj) > LP_DJ_TOL) gain = std::fabs(dj);
        if (gain > best) { best = gain; q = j; dq = dj; if (bland) break; }
      }
      if (q < 0) return 0;
      const double dir = dq < 0.0 ? 1.0 : -1.0;
      const int64_t sq = set_of[q];
      abar(q, a.data());
      double amax = 0.0;
      for (int k = 0; k < r; ++k) { slc_sum s = 0.0; for (int i = 0; i < r; ++i) s += Winv[(size_t) k * r + i] * a[i]; al[k] = s; amax = std::max(amax, std::fabs(s)); }
      // Aenderungen je Schritt: W-Basis -dir al, Schluessel rho (Mengen mit Mitgliedern in W bzw. der Menge von q)
      for (int64_t s : touched) { rho[s] = 0.0; mark[s] = 0; }
      touched.clear();
      for (int k = 0; k < r; ++k) { const int64_t s = set_of[head[k]]; if (s >= 0) { if (!mark[s]) { mark[s] = 1; touched.push_back(s); } rho[s] += dir * al[k]; } }
      if (sq >= 0) { if (!mark[sq]) { mark[sq] = 1; touched.push_back(sq); } rho[sq] -= dir; }
      amax = std::max(amax, 1.0);
      const double ptol = 1e-11 * amax;
      double theta = ub[q] - lb[q]; int leave = -1, to = 0; int64_t lkey = -1; double lpiv = 0.0;
      if (!(theta < INFINITY)) theta = INFINITY;
      auto test = [&](int64_t h, double rate, double piv, int pos, int64_t ks) {
        double lim;
        if (rate < -ptol && lb[h] > -INFINITY) lim = std::max(x[h] - lb[h], 0.0) / -rate;
        else if (rate > ptol && ub[h] < INFINITY) lim = std::max(ub[h] - x[h], 0.0) / rate;
        else return;
        const int64_t hold = leave >= 0 ? head[leave] : (lkey >= 0 ? key[lkey] : INT64_MAX);
        bool take = lim < theta;
        if (!take && lim == theta && (leave >= 0 || lkey >= 0)) take = bland ? h < hold : std::fabs(piv) > std::fabs(lpiv);
        if (take) { theta = lim; leave = pos; lkey = ks; to = rate < 0.0 ? 0 : 1; lpiv = piv; }
      };
      for (int k = 0; k < r; ++k) test(head[k], -dir * al[k], al[k], k, -1);
      for (int64_t s : touched) if (rho[s] != 0.0) test(key[s], rho[s], rho[s], -1, s);
      if (!(theta < INFINITY)) return 1;
      for (int k = 0; k < r; ++k) x[head[k]] += -dir * al[k] * theta;
      for (int64_t s : touched) x[key[s]] += rho[s] * theta;
      x[q] += dir * theta;
      if (std::fabs(dq) * theta > LP_STALL_TOL) stall = 0; else ++stall;
      if (leave < 0 && lkey < 0) { set_nonbasic(q, stat[q] == 0 ? 1 : 0); continue; }
      if (lkey >= 0) {                                            // Schluessel faellt auf seine Schranke
        const int64_t s = lkey, kold = key[s];
        int pj = -1;
        for (int k = 0; k < r; ++k) if (set_of[head[k]] == s) { pj = k; break; }
        if (pj < 0) {                                             // kein Mitglied in W: q wird Schluessel
          if (sq != s) return 3;
          key[s] = q; stat[q] = -2; set_nonbasic(kold, to);
          continue;
        }
        // Mitglied an Stelle pj wird Schluessel: Zeile pj von W^-1 := -(Zeile pj + Zeilen der uebrigen Mitglieder)
        std::vector<double> rowp(Winv.begin() + (size_t) pj * r, Winv.begin() + (size_t) (pj + 1) * r);
        for (int k = 0; k < r; ++k) if (k != pj && set_of[head[k]] == s) for (int i = 0; i < r; ++i) rowp[i] += Winv[(size_t) k * r + i];
        for (int i = 0; i < r; ++i) Winv[(size_t) pj * r + i] = -rowp[i];
        const int64_t jn = head[pj];
        key[s] = jn; stat[jn] = -2; head[pj] = kold; stat[kold] = -1;
        abar(q, a.data());
        for (int k = 0; k < r; ++k) { slc_sum v = 0.0; for (int i = 0; i < r; ++i) v += Winv[(size_t) k * r + i] * a[i]; al[k] = v; }
        leave = pj;
      }
      const int64_t hl = head[leave];
      const double pv = al[leave];
      if (!(std::fabs(pv) > 0.0)) return 3;
      set_nonbasic(hl, to);
      stat[q] = -1; head[leave] = q;
      for (int i = 0; i < r; ++i) Winv[(size_t) leave * r + i] /= pv;
      for (int k = 0; k < r; ++k) if (k != leave && al[k] != 0.0) {
        const double f = al[k];
        for (int i = 0; i < r; ++i) Winv[(size_t) k * r + i] -= f * Winv[(size_t) leave * r + i];
      }
    }
    return 2;
  }
};

// Exakte Rockafellar-Uryasev-Formulierung von min_cvar (Rockafellar & Uryasev 2000) bzw. min_cdar (Chekhlov,
// Uryasev & Zabarankin 2005) als lineares Programm, geloest ueber das duale Programm mit N + 1 Kopplungszeilen:
//   primal  min zeta + c sum_s u_s,  u_s >= a_j'w - zeta (j Stueck von Szenario s), u >= 0, sum w = 1, lo <= w <= hi,
//           c = 1 / (alpha T); CVaR: je Szenario ein Stueck a = -r_s (Verlust); CDaR: Stuecke a = Y_k - Y_s
//           (k <= s, Y kumulierte Renditen ab Y_0 = 0), Drawdown D_s(w) = max_k a'w
//   dual    max lambda + lo'p - hi'q  unter  sum_j x_j a_j - lambda 1 - p + q = 0,  sum_j x_j = 1,
//           je Szenario sum_{j in s} x_j + y_s = c (GUB-Menge), x, y, p, q >= 0
// w sind die Simplex-Multiplikatoren der ersten N Zeilen (zeta = -Multiplikator der Zeile N). CDaR mit
// Spaltenerzeugung: Start mit dem Hochpunkt je Szenario am Startgewicht; nach jedem Optimum fuer jedes Szenario mit
// D_s(w) ueber dem besten vorhandenen Stueck (1e-12) das Stueck des aktuellen Hochpunkts dazu, bis keines fehlt
// (endlich; das Optimum des Teilprogramms ist dann das des ganzen). Startbasis zulaessig ohne Phase 1: x = c fuer die
// groessten Verluste am Startgewicht (Schluessel), ein Szenario mit dem Rest in W, lambda in W, q_i = lambda - g_i fuer
// i != argmax g in W, sonst y_s Schluessel. Renditen vorab auf Betrag <= 1 skaliert (Ziel homogen, gleiche Gewichte).
// Rueckgabe true mit w, sonst false (der Aufrufer rechnet dann wie bisher).
static bool cvar_cdar_lp(const qr_mat& Rm, double alpha, const double* lo, const double* hi, bool cdar,
                         std::vector<double>& w) {
  const int64_t T = Rm.nrow();
  const int N = Rm.ncol();
  if (T < 1 || N < 1 || !(alpha > 0.0) || !(alpha <= 1.0)) return false;
  const int64_t nY = cdar ? T + 1 : T;
  std::vector<double> Y((size_t) nY * N, 0.0);
  double sc = 0.0;
  for (int i = 0; i < N; ++i) {
    double mn = 0.0, mx = 0.0;
    slc_sum cu = 0.0;
    for (int64_t s = 0; s < T; ++s) {
      const double v = Rm(s, i);
      if (!std::isfinite(v)) return false;
      if (cdar) { cu += v; Y[(size_t) (s + 1) * N + i] = cu; mn = std::min(mn, (double) cu); mx = std::max(mx, (double) cu); }
      else { Y[(size_t) s * N + i] = -v; sc = std::max(sc, std::fabs(v)); }
    }
    if (cdar) sc = std::max(sc, mx - mn);
  }
  if (!(sc > 0.0) || !std::isfinite(sc)) return false;
  for (auto& v : Y) v /= sc;
  const double c = 1.0 / (alpha * T);
  std::vector<double> w0(N), eq(N, 1.0 / N);
  proj_box_simplex_p(eq.data(), lo, hi, N, w0.data());
  std::vector<int64_t> kbest(T, 0); std::vector<double> Dv(T);
  auto drawdowns = [&](const std::vector<double>& v) {           // Hochpunkt je Szenario (letzter bei Gleichstand)
    double pk = -INFINITY; int64_t am = 0;
    for (int64_t k = 0; k <= T; ++k) {
      slc_sum a = 0.0; for (int i = 0; i < N; ++i) a += Y[(size_t) k * N + i] * v[i];
      if (a >= pk) { pk = a; am = k; }
      if (k > 0) { kbest[k - 1] = am; Dv[k - 1] = pk - a; }
    }
  };
  BkLp lp; lp.r = N + 1; lp.b.assign(N + 1, 0.0); lp.b[N] = 1.0;
  std::vector<int64_t> ys(T), first(T);
  std::vector<double> av(N);
  auto add_piece = [&](int64_t s, int64_t k) {                            // CVaR a = Y[s]; CDaR a = Y[k] - Y[s + 1]
    if (!cdar) for (int i = 0; i < N; ++i) av[i] = Y[(size_t) s * N + i];
    else for (int i = 0; i < N; ++i) av[i] = Y[(size_t) k * N + i] - Y[(size_t) (s + 1) * N + i];
    const int64_t j = lp.add_col(0.0, 0.0, INFINITY, s);
    for (int i = 0; i < N; ++i) if (av[i] != 0.0) lp.col[j].push_back(std::make_pair(i, av[i]));
    lp.col[j].push_back(std::make_pair(N, 1.0));
    return j;
  };
  if (cdar) drawdowns(w0);
  std::vector<double> loss(T);
  for (int64_t s = 0; s < T; ++s) {
    lp.add_set(c);
    ys[s] = lp.add_col(0.0, 0.0, INFINITY, s);
    first[s] = add_piece(s, cdar ? kbest[s] : 0);
    if (cdar) loss[s] = Dv[s];
    else { slc_sum a = 0.0; for (int i = 0; i < N; ++i) a += Y[(size_t) s * N + i] * w0[i]; loss[s] = a; }
  }
  const int64_t jl = lp.add_col(-1.0, -INFINITY, INFINITY, -1);  // lambda
  for (int i = 0; i < N; ++i) lp.col[jl].push_back(std::make_pair(i, -1.0));
  std::vector<int64_t> jp(N), jq(N);
  for (int i = 0; i < N; ++i) {
    jp[i] = lp.add_col(-lo[i], 0.0, INFINITY, -1); lp.col[jp[i]].push_back(std::make_pair(i, -1.0));
    jq[i] = lp.add_col(hi[i], 0.0, INFINITY, -1); lp.col[jq[i]].push_back(std::make_pair(i, 1.0));
  }
  // Startbasis
  std::vector<int64_t> ord(T); std::iota(ord.begin(), ord.end(), (int64_t) 0);
  std::stable_sort(ord.begin(), ord.end(), [&](int64_t a2, int64_t b2) { return loss[a2] > loss[b2]; });
  int64_t K = (int64_t) std::floor(alpha * T + 1e-12); if (K > T) K = T;
  double rest = 1.0 - K * c;
  if (rest < 0.0) rest = 0.0;
  int64_t sb;                                                     // Szenario mit dem Rest (in W)
  if (K < T && rest > 0.0) sb = ord[K]; else { sb = ord[K > 0 ? K - 1 : 0]; if (K > 0) { rest = c; --K; } else rest = 1.0; }
  for (int64_t s = 0; s < T; ++s) { lp.key[s] = ys[s]; lp.stat[ys[s]] = -2; }
  std::vector<double> g(N, 0.0);
  for (int64_t t = 0; t < K; ++t) {
    const int64_t s = ord[t], j = first[s];
    lp.key[s] = j; lp.stat[j] = -2; lp.set_nonbasic(ys[s], 0);
    for (const auto& e : lp.col[j]) if (e.first < N) g[e.first] += c * e.second;
  }
  { const int64_t j = first[sb]; lp.x[j] = rest; for (const auto& e : lp.col[j]) if (e.first < N) g[e.first] += rest * e.second; }
  int i0 = 0; for (int i = 1; i < N; ++i) if (g[i] > g[i0]) i0 = i;
  lp.head.assign(N + 1, -1);
  lp.head[N] = first[sb]; lp.stat[first[sb]] = -1;
  lp.head[i0] = jl; lp.stat[jl] = -1;
  for (int i = 0; i < N; ++i) if (i != i0) { lp.head[i] = jq[i]; lp.stat[jq[i]] = -1; }
  std::vector<double> pi;
  const int64_t maxit = 50 * (int64_t) (N + 1) + 20 * T + 1000;
  for (int round = 0; ; ++round) {
    if (round >= CVAR_LP_RUNDEN_MAX || lp.solve(maxit) != 0) return false;
    lp.duals(pi);
    w.assign(pi.begin(), pi.begin() + N);
    if (!cdar) break;
    drawdowns(w);
    int64_t added = 0;
    for (int64_t s = 0; s < T; ++s) {
      double bestv = -INFINITY;
      for (int64_t j : lp.members[s]) if (j != ys[s]) { slc_sum a = 0.0; for (const auto& e : lp.col[j]) if (e.first < N) a += e.second * w[e.first]; bestv = std::max(bestv, (double) a); }
      if (!(Dv[s] > bestv + CVAR_LP_SCHNITT_TOL)) continue;
      add_piece(s, kbest[s]); ++added;
    }
    if (!added) break;
  }
  // Selbstpruefung: Zielwert des dualen Programms = RU-Wert am Ergebnis (starke Dualitaet), sonst Rueckfall
  {
    slc_sum ob = 0.0; for (size_t j = 0; j < lp.cost.size(); ++j) ob -= lp.cost[j] * lp.x[j];
    std::vector<double> Ls(T);
    if (cdar) Ls = Dv;
    else for (int64_t s = 0; s < T; ++s) { slc_sum a = 0.0; for (int i = 0; i < N; ++i) a += Y[(size_t) s * N + i] * w[i]; Ls[s] = a; }
    std::sort(Ls.begin(), Ls.end(), std::greater<double>());
    const int64_t K1 = std::min((int64_t) std::floor(alpha * T + CVAR_K_RUNDUNG_TOL), T);
    slc_sum f = 0.0;
    for (int64_t t = 0; t < K1; ++t) f += c * Ls[t];
    if (K1 < T) f += (1.0 - K1 * c) * Ls[K1];
    if (!(std::fabs(f - ob) <= CVAR_LP_ZIEL_TOL * (1.0 + std::fabs(f)))) return false;
  }
  for (int i = 0; i < N; ++i) { if (!std::isfinite(w[i])) return false; w[i] = std::min(hi[i], std::max(lo[i], w[i])); }
  return true;
}

// Rueckgabe seit 1.6.5: N Gewichte und als (N + 1)-ter Wert 1, wenn die letzte Glaettungsstufe die
// Schrittgrenze maxit erreicht hat (ohne Abbruch durch dmax < 1e-9), sonst 0; die Gewichte bitgleich wie bis 1.6.4.
// Seit 1.6.6 zuerst das exakte lineare Programm (cvar_cdar_lp; Merker 0); nur
// wenn es nicht zum Abschluss kommt, die geglaettete Rechnung wie bisher.
// Auf Zeigern (seit 1.7.0): R T x N spaltenweise, lo, hi, w0 je N, scales nsc Glaettungsstufen; Ergebnis x (N + 1).
static void min_cvar_p(int64_t T, int N, const double* Ra, double alpha, const double* lo, const double* hi, const double* w0,
                       double zeta0, int nsc, const double* scales, int maxit, double* xout) {
  const qr_mat R = {Ra, T, N};
  {
    std::vector<double> wl;
    if (cvar_cdar_lp(R, alpha, lo, hi, false, wl)) { for (int i = 0; i < N; ++i) xout[i] = wl[i]; xout[N] = 0.0; return; }
  }
  const double aT = alpha * T;
  std::vector<double> x(N + 1), yv(N + 1), xn(N + 1), g(N + 1), tmp(N + 1), loss(T);
  for (int i = 0; i < N; ++i) x[i] = w0[i];
  x[N] = zeta0;
  double limit = 0.0;
  auto port_loss = [&](const std::vector<double>& z) {      // -R w
    for (int64_t s = 0; s < T; ++s) {                               // Summenregel je Szenario, Indexreihenfolge i
      slc_sum a = 0.0;
      for (int i = 0; i < N; ++i) { const double wi = z[i]; if (wi != 0.0) a -= R(s, i) * wi; }
      loss[s] = a;
    }
  };
  for (int k = 0; k < nsc; ++k) {
    const double sc = scales[k];
    auto f = [&](const std::vector<double>& z) {
      port_loss(z); slc_sum acc = 0.0;
      for (int64_t s = 0; s < T; ++s) acc += softplus((loss[s] - z[N]) / sc);
      return z[N] + sc * acc / aT;
    };
    // Gradient und Wert am selben Punkt (seit 1.6.4; bis 1.6.3 grad und danach f, also port_loss zweimal):
    // je s dieselben Ausdruecke, beide Summen in derselben Folge wie in f bzw. grad
    auto grad_f = [&](const std::vector<double>& z, std::vector<double>& gr) {
      port_loss(z); std::fill(gr.begin(), gr.end(), 0.0); slc_sum sp = 0.0, acc = 0.0;
      for (int64_t s = 0; s < T; ++s) {
        const double u = (loss[s] - z[N]) / sc;
        acc += softplus(u);
        const double p = logistic(u); loss[s] = p; sp += p;
      }
      for (int i = 0; i < N; ++i) { double a = 0.0; for (int64_t s = 0; s < T; ++s) a += R(s, i) * loss[s]; gr[i] = -a / aT; }
      gr[N] = 1.0 - sp / aT;
      return z[N] + sc * acc / aT;
    };
    yv = x; double t = 1.0, L = 1.0 / (alpha * sc);
    limit = 1.0;
    for (int it = 0; it < maxit; ++it) {
      SIMLEV_CHECK_INTERRUPT();                                 // je Schritt (Gradient und Liniensuche, O(T N))
      const double fy = grad_f(yv, g); L /= 2.0;
      for (int ls = 0; ls < MINCVAR_LS_MAX; ++ls) {
        for (int i = 0; i <= N; ++i) tmp[i] = yv[i] - g[i] / L;
        proj_box_simplex_p(tmp.data(), lo, hi, N, xn.data()); xn[N] = tmp[N];
        double lin = 0.0, sq = 0.0;
        for (int i = 0; i <= N; ++i) { const double dx = xn[i] - yv[i]; lin += g[i] * dx; sq += dx * dx; }
        if (f(xn) <= fy + lin + L / 2.0 * sq + MINCVAR_LS_TOL) break;
        L *= 2.0;
      }
      double dmax = 0.0, dir = 0.0;
      for (int i = 0; i <= N; ++i) { dmax = std::max(dmax, std::fabs(xn[i] - x[i])); dir += g[i] * (xn[i] - x[i]); }
      if (dmax < MINCVAR_DMAX_TOL) { x = xn; limit = 0.0; break; }
      if (dir > 0.0) { t = 1.0; yv = xn; x = xn; continue; }
      const double tn = (1.0 + std::sqrt(1.0 + 4.0 * t * t)) / 2.0, mom = (t - 1.0) / tn;
      for (int i = 0; i <= N; ++i) yv[i] = xn[i] + mom * (xn[i] - x[i]);
      x = xn; t = tn;
    }
  }
  x[N] = nsc > 0 ? limit : 0.0;
  for (int i = 0; i <= N; ++i) xout[i] = x[i];
}

// Einstieg fuer die Sprachen (Host-Sichten): wie min_cvar_p; Laengen (geprueft vor jeder Arbeit): lo, hi, w0 je
// R.ncol() Werte.
static auto min_cvar_core(simlev_host::NumMat R, double alpha, simlev_host::NumVec lo, simlev_host::NumVec hi, simlev_host::NumVec w0, double zeta0, simlev_host::NumVec scales, int maxit) {
  const int N = R.ncol();
  {
    static const char* fn = "min_cvar_core";
    por_len_(fn, "lo", (int64_t) lo.size(), N);
    por_len_(fn, "hi", (int64_t) hi.size(), N);
    por_len_(fn, "w0", (int64_t) w0.size(), N);
  }
  // Zahl der Glaettungsstufen als int
  por_bereich_("min_cvar_core", "nsc", (double) scales.size(), (int64_t) scales.size() <= INT_MAX, "[0, 2147483647]");
  std::vector<double> x((size_t) N + 1);
  min_cvar_p(R.nrow(), N, R.begin(), alpha, lo.begin(), hi.begin(), w0.begin(), zeta0, (int) scales.size(), scales.begin(), maxit,
             x.data());
  return SIMLEV_COPY(x.begin(), x.end());
}

// ---------------------------------------------------------------------------
// Minimaler CDaR
// ---------------------------------------------------------------------------

// CDaR einer Renditereihe: Drawdowns der kumulierten (nicht aufgezinsten) Rendite, Mittel der Drawdowns ab dem
// (1 - alpha)-Quantil; seit 1.7.0 die Formel von .cdar_hist (sl_num_cdar_hist, core/slc_gnu_num.h; bis 1.6.6 eigene Summen in
// double und quantile7). D: Arbeitsfeld mit mindestens 3 T + 2 Plaetzen.
static double cdar_of(const std::vector<double>& r, double alpha, std::vector<double>& D) {
  int code = 0;
  return sl_num_cdar_hist((int64_t) r.size(), r.data(), alpha, D.data(), &code);
}

// Seit 1.6.6 zuerst das exakte lineare Programm (cvar_cdar_lp mit
// Spaltenerzeugung); nur wenn es nicht zum Abschluss kommt, der projizierte Subgradient wie bisher.
// Auf Zeigern (seit 1.7.0): R T x N spaltenweise, lo, hi je N; Ergebnis wout (N).
static void min_cdar_p(int64_t T, int N, const double* Ra, double alpha, const double* lo, const double* hi, int iters,
                       double* wout) {
  const qr_mat R = {Ra, T, N};
  {
    std::vector<double> wl;
    if (cvar_cdar_lp(R, alpha, lo, hi, true, wl)) { for (int i = 0; i < N; ++i) wout[i] = wl[i]; return; }
  }
  // kumulierte Renditen je Anlage, Zeile 0 = 0
  std::vector<double> CR((size_t) (T + 1) * N, 0.0);
  slc_sum sabs = 0.0;
  for (int i = 0; i < N; ++i) { slc_sum c = 0.0; for (int64_t s = 0; s < T; ++s) { c += R(s, i); CR[(s + 1) * N + i] = c; sabs += std::fabs(R(s, i)); } }
  const double sc = sabs / ((double) T * N) * std::sqrt((double) T);
  std::vector<double> w(N), best(N), tmp(N), g(N), r(T), D((size_t) 3 * T + 2), C(T + 1), Dt(T);
  std::vector<int64_t> arg(T + 1);
  std::vector<double> eq(N, 1.0 / N);
  proj_box_simplex_p(eq.data(), lo, hi, N, w.data());
  auto port = [&](const std::vector<double>& z) {
    for (int64_t s = 0; s < T; ++s) { slc_sum a = 0.0; for (int i = 0; i < N; ++i) a += R(s, i) * z[i]; r[s] = a; }
  };
  port(w); double fbest = cdar_of(r, alpha, D); best = w;
  // seit 1.6.4: lauter Nullrenditen (sc = 0): kein Schritt, Ergebnis der Start (bis dahin Schrittweite Inf,
  // Inf * 0 = NaN und std::sort ueber NaN in proj_box_simplex; Ergebnis zufaellig derselbe Start)
  if (sc == 0.0) { for (int i = 0; i < N; ++i) wout[i] = best[i]; return; }
  const double sqN = std::sqrt((double) N);
  for (int it = 1; it <= iters; ++it) {
    SIMLEV_CHECK_INTERRUPT();                                   // je Subgradientenschritt (O(T N))
    double pk = -INFINITY; int64_t am = 0;
    for (int64_t s = 0; s <= T; ++s) {
      slc_sum a = 0.0; for (int i = 0; i < N; ++i) a += CR[s * N + i] * w[i];
      C[s] = a;
      if (a >= pk) { pk = a; am = s; }
      arg[s] = am;
      if (s > 0) Dt[s - 1] = pk - a;
    }
    const double v = quantile7(Dt, 1.0 - alpha);
    std::fill(g.begin(), g.end(), 0.0); int64_t m = 0;
    for (int64_t s = 0; s < T; ++s) if (Dt[s] >= v) {
      const int64_t ti = s + 1, pi = arg[ti];
      for (int i = 0; i < N; ++i) g[i] += CR[pi * N + i] - CR[ti * N + i];
      ++m;
    }
    double gn = 0.0;
    for (int i = 0; i < N; ++i) { g[i] /= m; gn += g[i] * g[i]; }
    const double step = 0.5 / (sc * std::sqrt((double) it)) / std::max(MINCDAR_GN_MIN, std::sqrt(gn) / sqN);
    for (int i = 0; i < N; ++i) tmp[i] = w[i] - step * g[i] / sqN;
    proj_box_simplex_p(tmp.data(), lo, hi, N, w.data());
    port(w); const double f = cdar_of(r, alpha, D);
    if (f < fbest) { fbest = f; best = w; }
  }
  for (int i = 0; i < N; ++i) wout[i] = best[i];
}

// ---------------------------------------------------------------------------
// Gewichte eines Optimierungsschritts und Effizienzgrenze (seit 1.7.0; bis 1.6.6 .opt_core und portfolio_frontier
// je Sprache mit einem Kernaufruf je quadratischem Programm)
// ---------------------------------------------------------------------------

// Zustand von .opt_core: S N x N (annualisiert), Grenzen, Zaehler der Rohwarnungen und Codes
struct opt_ctx {
  int N; const double* S; const double* lo; const double* hi;
  int64_t* nwarn; int* code; sl_ctx* cx;
  bool rand_warned = false;
};

// which.max wie R: erstes Maximum, NA/NaN uebergangen; -1 = keines
static int opt_which_max(const std::vector<double>& x) {
  int k = -1;
  for (int i = 0; i < (int) x.size(); ++i) if (!std::isnan(x[i]) && (k < 0 || x[i] > x[k])) k = i;
  return k;
}

// .qp_simplex(f S, cvec, lo, hi, w0, tol) mit L = NaN, maxit 20000 (w0 NULL = 1/N); false = Fehler von sl_eigen_sym
static bool opt_qp(opt_ctx& o, double f, const double* cvec, const double* w0, double tol, std::vector<double>& w) {
  const int N = o.N;
  std::vector<double> Q((size_t) N * N), s0(N);
  for (size_t i = 0; i < Q.size(); ++i) Q[i] = f * o.S[i];
  for (int i = 0; i < N; ++i) s0[i] = w0 ? w0[i] : 1.0 / N;
  w.assign(N, 0.0);
  if (qp_box_simplex_p(N, N, Q.data(), cvec, o.lo, o.hi, s0.data(), std::numeric_limits<double>::quiet_NaN(), QP_IT_MAX, tol, w.data(), o.cx) != 0) {
    *o.code = 4; return false;
  }
  return true;
}

// sharpe_of = (sum(w mm) - rf) / sqrt(w'Sw); negative quadratische Form: NaN und R-Warnung "NaNs produced" (gezaehlt
// vor bzw. nach dem Hinweis c.sharpe_rand)
static double opt_sharpe(opt_ctx& o, const std::vector<double>& w, const double* mm, double rf) {
  const int N = o.N;
  std::vector<double> a(N), t(N);
  double q;
  for (int i = 0; i < N; ++i) a[i] = w[i] * mm[i];
  slc_matmul(1, N, N, w.data(), o.S, t.data());
  slc_matmul(1, N, 1, t.data(), w.data(), &q);
  if (q < 0) ++o.nwarn[o.rand_warned ? 2 : 1];
  return (sl_r_sum(N, a.data(), 0) - rf) / std::sqrt(q);
}

// best_sharpe von .opt_core: quadratisches Programm (qp_max_ratio_p), sonst die Suche entlang der Effizienzgrenze wie
// bis 1.6.6 (Raster, Randverlaengerung, goldener Schnitt). false bei Abbruch (*code 4, 5, 6).
static bool opt_best_sharpe(opt_ctx& o, const double* mm, double rf, std::vector<double>& best, int* info) {
  const int N = o.N;
  best.assign(N, 0.0);
  const int st = qp_max_ratio_p(N, N, o.S, mm, rf, o.lo, o.hi, best.data());
  if (st == 0) return true;
  if (st == 3) *info |= 1;
  std::vector<double> neg(N);
  for (int i = 0; i < N; ++i) neg[i] = -mm[i];
  std::vector<double> lg(30);
  sl_r_seq_out(sl_log(500.0), sl_log(0.05), 30, lg.data());
  std::vector<std::vector<double> > ws;
  std::vector<double> sh;
  for (int k = 0; k < SHARPE_GITTER_N; ++k) {
    std::vector<double> w;
    if (!opt_qp(o, sl_exp(lg[k]), neg.data(), k ? ws[k - 1].data() : nullptr, SHARPE_QP_TOL, w)) return false;
    ws.push_back(w);
  }
  for (int k = 0; k < SHARPE_GITTER_N; ++k) sh.push_back(opt_sharpe(o, ws[k], mm, rf));
  int k = opt_which_max(sh);
  if (k < 0) { *o.code = 5; return false; }                         // R: if (k == 1L || ...) mit integer(0)
  if (k == 0 || k == (int) lg.size() - 1) {
    double md = SIMLEV_NA; bool any = false;                         // max(diag(S)) wie R (NaN bleibt nicht endlich)
    for (int i = 0; i < N; ++i) {
      const double d = o.S[(size_t) i * N + i];
      if (std::isnan(d)) { md = d; any = true; break; }
      if (!any || d > md) { md = d; any = true; }
    }
    const bool up = k == 0;
    for (;;) {
      const double x = up ? lg.front() + sl_log(10.0) : lg.back() - sl_log(10.0);
      if (!std::isfinite(md) || sl_exp(x) * md > SHARPE_SKALA_MAX || sl_exp(x) * md < SHARPE_SKALA_MIN) {
        o.nwarn[0] = 1; o.rand_warned = true; break;
      }
      const std::vector<double> w0 = up ? ws.front() : ws.back();
      std::vector<double> wn;
      if (!opt_qp(o, sl_exp(x), neg.data(), w0.data(), SHARPE_QP_TOL, wn)) return false;
      const double sn = opt_sharpe(o, wn, mm, rf);
      const double s0 = up ? sh.front() : sh.back();
      if (up) { lg.insert(lg.begin(), x); ws.insert(ws.begin(), wn); sh.insert(sh.begin(), sn); }
      else { lg.push_back(x); ws.push_back(wn); sh.push_back(sn); }
      if (!(sn > s0)) break;
    }
    k = opt_which_max(sh);
  }
  const int n = (int) lg.size();
  double a = lg[std::min(n, k + 2) - 1], b = lg[std::max(1, k) - 1];
  const std::vector<double> w0 = ws[k];
  const double gr = (std::sqrt(5.0) - 1) / 2;
  double x1 = b - gr * (b - a), x2 = a + gr * (b - a);
  std::vector<double> w1, w2;
  if (!opt_qp(o, sl_exp(x1), neg.data(), w0.data(), SHARPE_QP_TOL_FEIN, w1)) return false;
  double s1 = opt_sharpe(o, w1, mm, rf);
  if (!opt_qp(o, sl_exp(x2), neg.data(), w0.data(), SHARPE_QP_TOL_FEIN, w2)) return false;
  double s2 = opt_sharpe(o, w2, mm, rf);
  for (int i = 0; i < SHARPE_GOLD_IT_MAX; ++i) {
    if (std::isnan(s1) || std::isnan(s2)) { *o.code = 6; return false; }   // R: if (f1$s > f2$s) mit NA
    if (s1 > s2) {
      b = x2; x2 = x1; w2 = w1; s2 = s1; x1 = b - gr * (b - a);
      if (!opt_qp(o, sl_exp(x1), neg.data(), w0.data(), SHARPE_QP_TOL_FEIN, w1)) return false;
      s1 = opt_sharpe(o, w1, mm, rf);
    } else {
      a = x1; x1 = x2; w1 = w2; s1 = s2; x2 = a + gr * (b - a);
      if (!opt_qp(o, sl_exp(x2), neg.data(), w0.data(), SHARPE_QP_TOL_FEIN, w2)) return false;
      s2 = opt_sharpe(o, w2, mm, rf);
    }
  }
  const int j = opt_which_max(std::vector<double>{sh[k], s1, s2});
  best = j == 0 ? ws[k] : j == 1 ? w1 : w2;
  return true;
}

// .opt_core ab fertiger Kovarianz (seit 1.7.0). R T x N (fuer m ohne mu, min_cvar, min_cdar), S N x N annualisiert und
// endlich (die Pruefungen stehen vorher in der Sprache), mu N in Prozent nach Namen (NA erlaubt, wenn die Methode m nicht
// braucht) oder NULL: m = colMeans(R) ppy. method 1 equal, 2 inverse_vol, 3 min_variance, 4 mean_variance, 5 max_sharpe,
// 6 max_diversification, 7 risk_parity, 8 hrp, 9 min_cvar, 10 min_cdar. budget N (geprueft: >= 0, Summe > 0) oder NULL;
// Normierung und Teilmenge der Budgets > 0 hier. risk_free in Prozent. coarse 0/1 (min_cvar). regel: 0 = max_sharpe ohne
// Ueberrendite > 0 sucht wie bis 1.6.6; 1 (seit 1.7.0) = dann das Minimum-Varianz-Portfolio (die maximale Sharpe Ratio
// ist ohne Ueberrendite > 0 nicht sinnvoll definiert; info Bit 0, die Sprache warnt). w N nach
// w[|w| < 1e-12] = 0 und w / sum(w). *code: 0; 1/2 Risikoparitaet: NA in while bzw. if; 3 HRP: Abstand nicht endlich;
// 4 Fehler eines Bausteins (solve, eigen; Text in cx->msg); 5 Suche: keine Sharpe Ratio im Raster; 6 Suche: NA im
// goldenen Schnitt (R je "missing value where TRUE/FALSE needed"); 7 m mit NA bei mean_variance/max_sharpe (w: 1 je
// fehlendem Wert; c.m_mu_miss). nwarn 8 (Zahl der Warnungen; die Sprache gibt sie
// in dieser Reihenfolge aus): [4] sqrt(diag S) mit NaN (max_diversification), [1] negative quadratische Form vor dem
// Hinweis, [0] Hinweis c.sharpe_rand (0/1), [2] negative quadratische Form danach; [5] Risikoparitaet sqrt(diag S),
// [6] Risikoparitaet log; [7] HRP cov2cor; [3] Schrittgrenze von min_cvar. *info Bit 0: keine Ueberrendite > 0
// (qp_max_ratio_p Code 3). false bei unpassenden Argumenten (auch lo, hi mit NaN oder lo > hi; min_cvar und min_cdar
// auch bei T = 0). Laengen (geprueft vor jeder Arbeit): n_R = T N, n_S = N N, n_lo = n_hi = N, n_mu und n_budget N
// bzw. 0 bei NULL, cap_nwarn mindestens 8 (falsch: interner Fehler).
static bool opt_weights(int64_t T, int N, int64_t n_R, const double* R, int64_t n_S, const double* S, double ppy,
                        int64_t n_mu, const double* mu, int method, int64_t n_lo, const double* lo, int64_t n_hi,
                        const double* hi, double risk_free, double risk_aversion, int64_t n_budget,
                        const double* budget, double alpha, int coarse, int regel, double* w, int* code,
                        int64_t cap_nwarn, int64_t* nwarn, int* info, sl_ctx* cx) {
  if (N < 1 || T < 0 || method < 1 || method > 10 || regel < 0 || regel > 1) return false;
  if (T < 1 && method >= 9) return false;
  {
    static const char* fn = "opt_weights";
    por_len_(fn, "R", n_R, por_prod_(fn, "R", T, N));
    por_len_(fn, "S", n_S, por_prod_(fn, "S", N, N));
    por_len_(fn, "mu", n_mu, mu ? N : 0);
    por_len_(fn, "lo", n_lo, N);
    por_len_(fn, "hi", n_hi, N);
    por_len_(fn, "budget", n_budget, budget ? N : 0);
    por_cap_(fn, "nwarn", cap_nwarn, 8);
  }
  for (int i = 0; i < N; ++i) if (std::isnan(lo[i]) || std::isnan(hi[i]) || lo[i] > hi[i]) return false;
  *code = 0; *info = 0;
  for (int i = 0; i < 8; ++i) nwarn[i] = 0;
  opt_ctx o{N, S, lo, hi, nwarn, code, cx};
  std::vector<double> m(N), v(N), x;
  if (mu) for (int i = 0; i < N; ++i) m[i] = mu[i] / 100;
  else { slc_r_colsums(T, N, R, 0, 1, m.data()); for (int i = 0; i < N; ++i) m[i] = m[i] * ppy; }
  double rf = risk_free / 100;
  if (method == 4 || method == 5) {                                  // c.m_mu_miss: Merker der fehlenden Werte in w
    bool na = false;
    for (int i = 0; i < N; ++i) { w[i] = std::isnan(m[i]) ? 1 : 0; if (w[i] != 0) na = true; }
    if (na) { *code = 7; return true; }
  }
  switch (method) {
    case 1: for (int i = 0; i < N; ++i) v[i] = 1.0 / N; break;
    case 2:
      if (N == 1) { v[0] = 1.0; break; }
      for (int i = 0; i < N; ++i) v[i] = 1 / std::sqrt(S[(size_t) i * N + i]);
      { const double s = sl_r_sum(N, v.data(), 0); for (int i = 0; i < N; ++i) v[i] = v[i] / s; }
      break;
    case 3: case 4: {
      std::vector<double> c(N, 0.0);
      if (method == 4) for (int i = 0; i < N; ++i) c[i] = -m[i];
      if (!opt_qp(o, method == 4 ? risk_aversion : 1.0, c.data(), nullptr, OPTW_QP_TOL, x)) return true;
      v = x;
      break;
    }
    case 5: case 6: {
      std::vector<double> mm(N);
      if (method == 6) {
        rf = 0;
        for (int i = 0; i < N; ++i) { const double d = S[(size_t) i * N + i]; if (d < 0) nwarn[4] = 1; mm[i] = std::sqrt(d); }
      } else mm = m;
      if (method == 5 && regel == 1) {                               // ohne Ueberrendite > 0: Minimum-Varianz
        std::vector<double> y(N, 0.0);
        const int st = qp_max_ratio_p(N, N, o.S, mm.data(), rf, o.lo, o.hi, y.data());
        if (st == 0) { v = y; break; }                               // wie opt_best_sharpe mit Optimum (ein Aufruf)
        if (st == 3) {
          *info |= 1;
          std::vector<double> c(N, 0.0);
          if (!opt_qp(o, 1.0, c.data(), nullptr, OPTW_QP_TOL, x)) return true;
          v = x;
          break;
        }
      }
      if (!opt_best_sharpe(o, mm.data(), rf, x, info)) return true;
      v = x;
      break;
    }
    case 7: {
      std::vector<double> b(N);
      if (!budget) for (int i = 0; i < N; ++i) b[i] = 1.0 / N;
      else { const double s = sl_r_sum(N, budget, 0); for (int i = 0; i < N; ++i) b[i] = budget[i] / s; }
      if (N == 1) { v[0] = 1.0; break; }
      std::vector<int> pos;
      for (int i = 0; i < N; ++i) if (b[i] > 0) pos.push_back(i);
      const int np = (int) pos.size();
      std::fill(v.begin(), v.end(), 0.0);
      if (np == 1) { v[pos[0]] = 1.0; break; }
      std::vector<double> Sp((size_t) np * np), bp(np), wp(np);
      for (int jj = 0; jj < np; ++jj) for (int ii = 0; ii < np; ++ii) Sp[ii + (size_t) np * jj] = S[pos[ii] + (size_t) N * pos[jj]];
      for (int ii = 0; ii < np; ++ii) bp[ii] = b[pos[ii]];
      if (np < N) { const double s = sl_r_sum(np, bp.data(), 0); for (int ii = 0; ii < np; ++ii) bp[ii] = bp[ii] / s; }
      int rc = 0; int64_t nw2[2] = {0, 0};
      if (sl_pf_risk_parity(cx, np, (int64_t) Sp.size(), Sp.data(), (int64_t) bp.size(), bp.data(), wp.data(), &rc, 2,
                            nw2) != SL_OK)
        return false;
      nwarn[5] = nw2[0]; nwarn[6] = nw2[1];
      if (rc != 0) { *code = rc == 4 ? 4 : rc; return true; }
      for (int ii = 0; ii < np; ++ii) v[pos[ii]] = wp[ii];
      break;
    }
    case 8: {
      if (N == 1) { v[0] = 1.0; break; }
      int nw = 0, rc = 0;
      if (sl_pf_hrp(cx, N, n_S, S, v.data(), &nw, &rc) != SL_OK) return false;
      nwarn[7] = nw;
      if (rc != 0) { *code = 3; return true; }
      break;
    }
    case 9: {
      const int64_t TN = T * (int64_t) N;
      double sc = 0.0;                                               // sd(as.vector(R)) wie R .sl_sd (var mit use "everything")
      { int sd0 = 0; if (sl_r_cov(cx, TN, 1, TN, R, 1, 0, nullptr, 4, 0, 0, 1, &sc, &sd0) != SL_OK) return false; sc = std::sqrt(sc); }
      std::vector<double> e(N, 1.0 / N), w0(N), l((size_t) T), sc2;
      proj_box_simplex_p(e.data(), lo, hi, N, w0.data());
      slc_matmul(T, N, 1, R, w0.data(), l.data());
      for (int64_t s = 0; s < T; ++s) l[s] = -l[s];
      const double p = 1 - alpha;
      double zeta;
      if (sl_r_quantile(T, l.data(), 1, &p, 7, &zeta) != SL_OK) return false;
      if (coarse) { sc2.push_back(sc * 0.05); sc2.push_back(sc * 0.005); } else sc2.push_back(sc * 0.005);
      std::vector<double> xx((size_t) N + 1);
      min_cvar_p(T, N, R, alpha, lo, hi, w0.data(), zeta, (int) sc2.size(), sc2.data(), OPTW_CVAR_IT_MAX, xx.data());
      if (xx[N] != 0) nwarn[3] = 1;
      for (int i = 0; i < N; ++i) v[i] = xx[i];
      break;
    }
    default:
      min_cdar_p(T, N, R, alpha, lo, hi, 3000, v.data());
      break;
  }
  for (int i = 0; i < N; ++i) if (std::fabs(v[i]) < OPTW_NULL_TOL) v[i] = 0;
  const double s = sl_r_sum(N, v.data(), 0);
  for (int i = 0; i < N; ++i) w[i] = v[i] / s;
  return true;
}

// portfolio_frontier ab S (annualisiert, endlich) und R (seit 1.7.0): m = colMeans(R) ppy; n Risikoaversionen
// g = exp(seq(log 1e4, log 0.02, length.out = n)), je Punkt das quadratische Programm min 0.5 w'(g S)w - m'w (Start 1/N,
// tol 1e-12); ret = W m, vol = sqrt(pmax(rowSums((W S) * W), 0)), sharpe = vol > SL_SD_FLACH ? (ret - rf) / vol : NA mit
// rf = risk_free / 100; keep = Punkt nicht doppelt nach round(·, 6) von (ret, vol) (Paare exakt, NA != NaN, -0 = 0, wie R
// duplicated). W n x N spaltenweise; m, avol (sqrt(diag S)) je N; *nneg Zahl negativer Diagonalwerte (R warnt "NaNs
// produced"); *code 4 = Fehler eines Bausteins (Text in cx->msg). false bei unpassenden Argumenten. Laengen (geprueft
// vor jeder Arbeit): n_R = T N, n_S = N N, n_lo = n_hi = N, cap_W mindestens n N (falsch: interner Fehler).
static bool frontier(int64_t T, int N, int64_t n_R, const double* R, int64_t n_S, const double* S, double ppy,
                     int64_t n_lo, const double* lo, int64_t n_hi, const double* hi, int64_t n, double risk_free,
                     int64_t cap_W, double* W, double* ret, double* vol, double* sharpe, unsigned char* keep, double* m,
                     double* avol, int64_t* nneg, int* code, sl_ctx* cx) {
  if (N < 1 || T < 0 || n < 0) return false;
  {
    static const char* fn = "frontier";
    por_len_(fn, "R", n_R, por_prod_(fn, "R", T, N));
    por_len_(fn, "S", n_S, por_prod_(fn, "S", N, N));
    por_len_(fn, "lo", n_lo, N);
    por_len_(fn, "hi", n_hi, N);
    por_cap_(fn, "W", cap_W, por_prod_(fn, "W", n, N));
  }
  *code = 0; *nneg = 0;
  slc_r_colsums(T, N, R, 0, 1, m);
  for (int i = 0; i < N; ++i) m[i] = m[i] * ppy;
  for (int i = 0; i < N; ++i) { const double d = S[(size_t) i * N + i]; if (d < 0) ++*nneg; avol[i] = std::sqrt(d); }
  std::vector<double> g((size_t) n), neg(N), w, Q((size_t) N * N), s0(N, 1.0 / N);
  for (int i = 0; i < N; ++i) neg[i] = -m[i];
  if (n > 0) sl_r_seq_out(sl_log(1e4), sl_log(0.02), n, g.data());
  w.assign(N, 0.0);
  for (int64_t k = 0; k < n; ++k) {
    SIMLEV_CHECK_INTERRUPT();
    const double f = sl_exp(g[k]);
    for (size_t i = 0; i < Q.size(); ++i) Q[i] = f * S[i];
    if (qp_box_simplex_p(N, N, Q.data(), neg.data(), lo, hi, s0.data(), std::numeric_limits<double>::quiet_NaN(), QP_IT_MAX, FRONTIER_QP_TOL, w.data(), cx) != 0) {
      *code = 4; return true;
    }
    for (int i = 0; i < N; ++i) W[k + n * i] = w[i];
  }
  std::vector<double> WS((size_t) n * N), P((size_t) n * N), rs((size_t) n);
  slc_matmul(n, N, 1, W, m, ret);
  slc_matmul(n, N, N, W, S, WS.data());
  for (size_t i = 0; i < P.size(); ++i) P[i] = WS[i] * W[i];
  slc_r_rowsums(n, N, P.data(), 0, 0, rs.data());
  const double rf = risk_free / 100;
  for (int64_t k = 0; k < n; ++k) {
    const double v = rs[k];
    vol[k] = std::sqrt(std::isnan(v) ? v : std::max(v, 0.0));        // pmax(v, 0) mit NA/NaN wie R
    sharpe[k] = vol[k] > SL_SD_FLACH ? (ret[k] - rf) / vol[k] : SIMLEV_NA;
  }
  // doppelte Punkte: Schluessel (Art, Wert) je gerundetem Wert, Art 0 Zahl, 1 fehlend; -0 = 0
  struct key { int a1; double v1; int a2; double v2; };
  auto mk = [](double x, int& a, double& v) {
    const double r = sl_r_fround(x, 6);
    if (std::isnan(r)) { a = 1; v = 0; } else { a = 0; v = r == 0 ? 0.0 : r; }
  };
  std::vector<key> ks((size_t) n);
  for (int64_t k = 0; k < n; ++k) { mk(ret[k], ks[k].a1, ks[k].v1); mk(vol[k], ks[k].a2, ks[k].v2); }
  std::vector<int64_t> ord((size_t) n);
  std::iota(ord.begin(), ord.end(), (int64_t) 0);
  auto less = [&](int64_t x, int64_t y) {
    const key &p = ks[x], &q = ks[y];
    if (p.a1 != q.a1) return p.a1 < q.a1;
    if (p.v1 != q.v1) return p.v1 < q.v1;
    if (p.a2 != q.a2) return p.a2 < q.a2;
    return p.v2 < q.v2;
  };
  std::stable_sort(ord.begin(), ord.end(), less);
  for (int64_t j = 0; j < n; ++j) keep[ord[j]] = (j == 0 || less(ord[j - 1], ord[j])) ? 1 : 0;
  return true;
}

// sum(1 / (1:n)) wie sum() (Kehrwerte in double, Summenregel slc_acc; bis 1.6.6 in long double), ohne den Vektor (
// Faktor des Verfahrens von Benjamini-Hochberg-Yekutieli in sharpe_haircut bis n = 10^8)
static double harmonic_r(double n) {
  slc_acc s;
  slc_acc_init(&s, 0.0);
  const long long m = (long long) n;
  for (long long i = 1; i <= m; ++i) slc_acc_add(&s, 1.0 / (double) i);
  return slc_acc_val(&s);
}
// R's pmin(c, x) bzw. pmax mit einer Konstanten c (NaN von x bleibt)
static inline double rv_pmin(double c, double x) { return x != x ? x : (x < c ? x : c); }

// rho_method = "linear": C = R - colMeans(R), Z = C / sqrt(colSums(C C)), u = rowSums(Z), (sum(u u) - N) / (N (N - 1))
static double rv_rho_linear(int64_t n, int64_t N, const double* R) {
  std::vector<double> cm((size_t) N), C((size_t) (n * N)), W((size_t) (n * N)), cc((size_t) N), u((size_t) n);
  slc_r_colsums(n, N, R, 0, 1, cm.data());
  for (int64_t j = 0; j < N; ++j)
    for (int64_t i = 0; i < n; ++i) {
      const double x = R[i + n * j], y = x - cm[(size_t) j];
      C[(size_t) (i + n * j)] = y; W[(size_t) (i + n * j)] = y * y;
    }
  slc_r_colsums(n, N, W.data(), 0, 0, cc.data());
  for (int64_t j = 0; j < N; ++j) {
    const double q = std::sqrt(cc[(size_t) j]);
    for (int64_t i = 0; i < n; ++i) { const double x = C[(size_t) (i + n * j)]; W[(size_t) (i + n * j)] = x / q; }
  }
  slc_r_rowsums(n, N, W.data(), 0, 0, u.data());
  for (int64_t i = 0; i < n; ++i) u[(size_t) i] = u[(size_t) i] * u[(size_t) i];
  const double s = sl_r_sum(n, u.data(), 0), dN = (double) N;
  return (s - dN) / (dN * (double) (N - 1));
}

// .of_p_adjust / .of_p_adjust_log: method 1 bonferroni, 2 holm, 3 BY; M Zahl der Tests (darf größer als lp sein)
static bool rv_p_adjust(int64_t lp, const double* p, double M, int method, bool lg, double* out) {
  if (M <= 1) { for (int64_t i = 0; i < lp; ++i) out[i] = p[i]; return true; }
  const double cap = lg ? 0.0 : 1.0;
  if (method == 1) {
    const double lM = sl_log(M);
    for (int64_t i = 0; i < lp; ++i) out[i] = rv_pmin(cap, lg ? lM + p[i] : M * p[i]);
    return true;
  }
  std::vector<int64_t> o((size_t) lp); int64_t no = 0;
  const int dec = method == 3 ? 1 : 0;
  if (slc_r_order(lp, 1, p, &dec, 1, o.data(), &no) != 0 || no != lp) return false;
  std::vector<double> v((size_t) lp), c((size_t) lp);
  const double q = method == 3 ? harmonic_r(M) : 0.0;
  for (int64_t k = 0; k < lp; ++k) {
    const double pk = p[o[(size_t) k] - 1];
    if (method == 2) {
      const double f = M - (double) (k + 1) + 1;
      v[(size_t) k] = lg ? sl_r_log1(f) + pk : f * pk;
    } else {
      const double i = (double) (lp - k), f = q * M / i;
      v[(size_t) k] = lg ? sl_r_log1(f) + pk : f * pk;
    }
  }
  if (method == 2) sl_r_cummax(lp, v.data(), c.data()); else sl_r_cummin(lp, v.data(), c.data());
  for (int64_t k = 0; k < lp; ++k) out[o[(size_t) k] - 1] = rv_pmin(cap, c[(size_t) k]);
  return true;
}

// .of_which_max_tol (Index 1-basiert; 0 = NA, -1 = kein Wert) und .of_rank_tol(v, j) (j 1-basiert; NA wie R, auch
// wenn ein Vergleich mit Toleranz NA ist)
static void rv_rank_tol(int64_t n, const double* v, int64_t j, double tol, double* out) {
  int64_t first = -1; double mx = 0.0;
  for (int64_t i = 0; i < n; ++i) if (v[i] == v[i]) { if (first < 0 || v[i] > mx) mx = v[i]; if (first < 0) first = i; }
  double idx = -1.0;
  if (first >= 0) {
    idx = 0.0;
    for (int64_t i = 0; i < n; ++i) if (v[i] == v[i] && sl_near_eq3(v[i], mx, tol) == 1) { idx = (double) (i + 1); break; }
  }
  out[1] = idx;
  out[0] = SIMLEV_NA;
  if (j < 1 || j > n) return;
  const double vj = v[j - 1];
  if (vj != vj) return;
  int64_t lt = 0, eq = 0, m = 0;
  bool na = false;
  for (int64_t i = 0; i < n; ++i) {
    if (v[i] != v[i]) continue;
    ++m;
    const int e = sl_near_eq3(v[i], vj, tol);
    if (e < 0) { na = true; continue; }
    if (e) ++eq; else if (v[i] < vj) ++lt;
  }
  if (na) return;
  out[0] = ((double) lt + ((double) eq + 1) / 2 - 0.5) / (double) m;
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

// Standard-Blocklaenge der Bootstraps von sharpe_test und overfit_reality_check: max(2, round(T^(1/3)))
static inline double boot_block_std(int64_t T) {
  const double b = sl_r_fround(sl_r_pow1((double) T, 1.0 / 3.0), 0.0);
  return BOOT_BLOCK_MIN > b ? BOOT_BLOCK_MIN : b;
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: Portfolio-Kennzahlen der Sprachen (research_vec ops 26–30 und 41; bis 1.6.6 rechnete jede Sprache sie
// selbst: R por_optimize.R .cvar_hist, .cdar_hist, .opt_summary, portfolio_risk_contributions, portfolio_cpcv; Python und
// Julia gleichnamig). Rechenfolge des R-Rumpfs von 1.6.6 mit denselben Bausteinen (sl_matmul, sl_r_sum, sl_r_mean,
// sl_r_colsums, sl_r_quantile, sl_r_median, sl_r_order; CVaR/CDaR aus core/slc_gnu_num.h); Produkte und Differenzen
// zweier Eingaben nach IEEE (ein Zustand fehlend). Datenabhängige Meldungen kommen als Merker zurück.
// ---------------------------------------------------------------------------

// drop(t(w) %m% S %m% w) wie die Sprachen (zwei sl_matmul)
static double pf_quad(int64_t N, const double* w, const double* S, std::vector<double>& a) {
  double q = 0.0;
  a.resize((size_t) N);
  slc_matmul(1, N, N, w, S, a.data());
  slc_matmul(1, N, 1, a.data(), w, &q);
  return q;
}
// w'Sw mit relativer Nullschwelle: 0, wenn |w'Sw| <= PF_RISIKO0_REL sum_ij |w_i| |S_ij| |w_j| (Auslöschung bei
// kollinearen Spalten; die Summenregel lässt dort statt genau 0 einen Rundungsrest ~1e-19)
static double pf_quad0(int64_t N, const double* w, const double* S, std::vector<double>& a) {
  const double q = pf_quad(N, w, S, a);
  slc_sum sc = 0.0;
  for (int64_t j = 0; j < N; ++j) {
    slc_sum t = 0.0;
    for (int64_t i = 0; i < N; ++i) t += std::fabs(w[i]) * std::fabs(S[i + N * j]);
    sc += std::fabs(w[j]) * t;
  }
  return std::fabs(q) <= PF_RISIKO0_REL * sc ? 0.0 : q;
}
// sum(w * sqrt(diag(S))) / d
static double pf_div_ratio(int64_t N, const double* w, const double* S, double d, std::vector<double>& t) {
  t.resize((size_t) N);
  for (int64_t i = 0; i < N; ++i) t[(size_t) i] = w[i] * (std::sqrt(S[i * N + i]));
  return (sl_r_sum(N, t.data(), 0)) / d;
}
// 1 / sum((v / d)^2)
static double pf_eff_n(int64_t N, const double* v, double d, std::vector<double>& t) {
  t.resize((size_t) N);
  for (int64_t i = 0; i < N; ++i) { const double u = v[i] / d; t[(size_t) i] = u * u; }
  return 1 / sl_r_sum(N, t.data(), 0);
}

// .opt_summary: w N, S N x N (annualisiert), R T x N; out 8 + 2 N + 1: expected_return, volatility, sharpe, cvar,
// cdar, diversification_ratio, effective_n, effective_n_risk, rc (N), risk_share (N), Merker (0, 1 = ohne Schwankung
// [volatility <= SL_SD_FLACH; vol 0, Quotienten NA], 2 = Volatilität NaN [R: Fehler aus if]). wo: nur Volatilität und
// Merker (R wird nicht gelesen).
static void rv_pf_summary(int64_t T, int64_t N, const double* w, const double* S, const double* R, double ppy, double rf,
                          double alpha, bool wo, double* out) {
  std::vector<double> a, t((size_t) N), m((size_t) N), rp((size_t) T), ws;
  for (int64_t i = 0; i < 8 + 2 * N + 1; ++i) out[i] = SIMLEV_NA;
  double ret = 0.0;
  if (!wo) {
    slc_r_colsums(T, N, R, 0, 1, m.data());
    for (int64_t j = 0; j < N; ++j) m[(size_t) j] = m[(size_t) j] * ppy;
  }
  const double q = pf_quad0(N, w, S, a);
  double mx = q;
  if (q == q && 0.0 > q) mx = 0.0;                                 // max(q, 0) wie R (NaN bleibt)
  double vol = std::sqrt(mx), vq;
  if (!wo) {
    for (int64_t j = 0; j < N; ++j) t[(size_t) j] = w[j] * m[(size_t) j];
    ret = sl_r_sum(N, t.data(), 0);
    slc_matmul(T, N, 1, R, w, rp.data());
  }
  if (vol != vol) { out[1] = vol; out[8 + 2 * N] = 2; return; }
  if (vol <= SL_SD_FLACH) { vol = 0.0; vq = SIMLEV_NA; out[8 + 2 * N] = 1; } else { vq = vol; out[8 + 2 * N] = 0; }
  out[1] = vol;
  if (wo) return;
  std::vector<double> Sw((size_t) N);
  slc_matmul(N, N, 1, S, w, Sw.data());
  double* rc = out + 8;
  for (int64_t i = 0; i < N; ++i) rc[i] = (w[i] * Sw[(size_t) i]) / vq;
  for (int64_t i = 0; i < N; ++i) out[8 + N + i] = rc[i] / vq;
  out[0] = ret;
  out[2] = (ret - rf / 100) / vq;
  int code = 0;
  ws.resize((size_t) (3 * T + 2));
  out[3] = sl_num_cvar_hist(T, rp.data(), alpha, ws.data(), &code);
  out[4] = sl_num_cdar_hist(T, rp.data(), alpha, ws.data(), &code);
  out[5] = pf_div_ratio(N, w, S, vq, t);
  for (int64_t i = 0; i < N; ++i) t[(size_t) i] = w[i] * w[i];
  out[6] = 1 / sl_r_sum(N, t.data(), 0);
  out[7] = pf_eff_n(N, rc, vq, t);
}

// portfolio_risk_contributions: w N, X = S (N x N, measure 0 = volatility) bzw. R (T x N, measure 1 = cvar); out 3 N + 5:
// rc, share, mc (je N), total, effective_n, diversification_ratio (nur volatility, sonst NA), Code (0, 1 = Gesamtrisiko
// nicht > 0 [e4.risiko0], 3 = Fehler von quantile [NA oder alpha außerhalb]), negativer Radikand (R: „NaNs produced“).
static void rv_risk_contrib(int64_t T, int64_t N, const double* w, const double* X, int measure, double alpha,
                            double* out) {
  double *rc = out, *sh = out + N, *mc = out + 2 * N;
  std::vector<double> a, t;
  double tot;
  out[3 * N + 2] = SIMLEV_NA; out[3 * N + 3] = 0; out[3 * N + 4] = 0;
  if (measure == 0) {
    const double q = pf_quad0(N, w, X, a);
    if (q < 0) out[3 * N + 4] = 1;
    tot = std::sqrt(q);
    std::vector<double> Sw((size_t) N);
    slc_matmul(N, N, 1, X, w, Sw.data());
    for (int64_t i = 0; i < N; ++i) { mc[i] = Sw[(size_t) i] / tot; rc[i] = w[i] * mc[i]; }
  } else {
    std::vector<double> L((size_t) T), ws((size_t) (2 * T));
    slc_matmul(T, N, 1, X, w, L.data());
    for (int64_t i = 0; i < T; ++i) L[(size_t) i] = -L[(size_t) i];
    int code = 0;
    double v = 0.0;
    for (int64_t i = 0; i < T; ++i) if (L[(size_t) i] != L[(size_t) i]) code = 3;
    double p = 1 - alpha;
    const double eps = NUM_QUANTIL_EPS_FAKTOR * 2.220446049250313e-16;
    if (!code && p == p && (p < -eps || p > 1 + eps)) code = 3;
    if (code) {
      for (int64_t i = 0; i < 3 * N + 3; ++i) out[i] = SIMLEV_NA;
      out[3 * N + 3] = code;
      return;
    }
    if (p < 0) p = 0;
    if (p > 1) p = 1;
    if (T > 0) sl_r_quantile(T, L.data(), 1, &p, 7, &v); else v = SIMLEV_NA;
    std::vector<double> sub;
    int64_t m = 0;
    for (int64_t i = 0; i < T; ++i) if (L[(size_t) i] >= v) ++m;
    sub.resize((size_t) (m * N));
    for (int64_t j = 0; j < N; ++j) {
      int64_t k = 0;
      for (int64_t i = 0; i < T; ++i) if (L[(size_t) i] >= v) sub[(size_t) (j * m + k++)] = -X[j * T + i];
    }
    slc_r_colsums(m, N, sub.data(), 0, 1, mc);
    for (int64_t i = 0; i < N; ++i) rc[i] = mc[i] * w[i];
    tot = sl_r_sum(N, rc, 0);
    slc_sum sc = 0.0;                                      // relative Nullschwelle: Auslöschung in sum(rc)
    for (int64_t i = 0; i < N; ++i) sc += std::fabs(rc[i]);
    if (std::fabs(tot) <= PF_RISIKO0_REL * sc) tot = 0.0;
  }
  if (!(std::fabs(tot) > 0)) out[3 * N + 3] = 1;
  for (int64_t i = 0; i < N; ++i) sh[i] = rc[i] / tot;
  out[3 * N] = tot;
  out[3 * N + 1] = pf_eff_n(N, rc, tot, t);
  if (measure == 0) out[3 * N + 2] = pf_div_ratio(N, w, X, tot, t);
}

// portfolio_cpcv, Kennzahlen einer Aufteilung: r n Testrenditen; out 4: mean(r) ppy, sd(r) sqrt(ppy),
// mean(r) / sd(r) sqrt(ppy), CDaR zu 5 %.
static void rv_cpcv_metrics(int64_t n, const double* r, double ppy, double* out) {
  std::vector<double> ws((size_t) (3 * n + 2));
  const double mr = sl_r_mean(n, r), sr = rv_sd(n, r), sp = std::sqrt(ppy);
  int code = 0;
  out[0] = mr * ppy;
  out[1] = sr * sp;
  out[2] = (mr / sr) * sp;
  out[3] = sl_num_cdar_hist(n, r, 0.05, ws.data(), &code);
}

// portfolio_cpcv, Zusammenfassung: je Zeile Verfahren (1..M, Nummer in der Kollationsfolge der Sprache), Aufteilung,
// sharpe, volatility, cdar; out 9 M + 1: je Verfahren mean, sd, q10, q50, q90, volatility, cdar, best_share (8 M, je
// Kennzahl M Werte), Reihenfolge order(-mean) (M, 1-basiert), erstes Verfahren mit NA in sharpe (R: Fehler von
// quantile; 0 = keines).
static bool rv_cpcv_summary(int64_t n, int64_t M, const double* meth, const double* split, const double* sh,
                            const double* vol, const double* cd, double* out) {
  std::vector<double> v, a, b;
  for (int64_t i = 0; i < 9 * M + 1; ++i) out[i] = SIMLEV_NA;
  out[9 * M] = 0;
  const double p10 = 0.1, p90 = 0.9;
  for (int64_t m = 1; m <= M; ++m) {
    v.clear(); a.clear(); b.clear();
    for (int64_t i = 0; i < n; ++i)
      if (meth[i] == (double) m) { v.push_back(sh[i]); a.push_back(vol[i]); b.push_back(cd[i]); }
    const int64_t k = (int64_t) v.size();
    const int64_t j = m - 1;
    out[j] = sl_r_mean(k, v.data());
    out[M + j] = rv_sd(k, v.data());
    bool na = false;
    for (double x : v) if (x != x) na = true;
    if (na) { out[9 * M] = (double) m; return true; }
    if (k > 0) {
      if (sl_r_quantile(k, v.data(), 1, &p10, 7, out + 2 * M + j) != SL_OK) return false;
      if (sl_r_median(k, v.data(), 0, 0, out + 3 * M + j) != SL_OK) return false;
      if (sl_r_quantile(k, v.data(), 1, &p90, 7, out + 4 * M + j) != SL_OK) return false;
    }
    out[5 * M + j] = sl_r_mean(k, a.data());
    out[6 * M + j] = sl_r_mean(k, b.data());
  }
  // best_share: je Aufteilung (aufsteigend) das Verfahren mit der ersten größten Sharpe Ratio (which.max)
  std::vector<double> sp(split, split + n);
  std::sort(sp.begin(), sp.end());
  sp.erase(std::unique(sp.begin(), sp.end()), sp.end());
  std::vector<int64_t> cnt((size_t) M, 0);
  for (double s : sp) {
    int64_t best = -1;
    for (int64_t i = 0; i < n; ++i)
      if (split[i] == s && sh[i] == sh[i] && (best < 0 || sh[i] > sh[best])) best = i;
    if (best >= 0) cnt[(size_t) (meth[best] - 1)]++;
  }
  const int64_t ns = (int64_t) sp.size();
  for (int64_t j = 0; j < M; ++j) out[7 * M + j] = (double) cnt[(size_t) j] / (double) ns;
  std::vector<double> key((size_t) M);
  std::vector<int64_t> o((size_t) M);
  int64_t no = 0;
  const int dec = 0;
  for (int64_t j = 0; j < M; ++j) key[(size_t) j] = -out[j];
  if (slc_r_order(M, 1, key.data(), &dec, 1, o.data(), &no) != SL_OK) return false;
  for (int64_t j = 0; j < M; ++j) out[8 * M + j] = (double) o[(size_t) j];
  return true;
}

// op 61: uebrige Rechnungen von overfitting, param_search und sensitivity, par[0] = Art (Beschreibung bei research_vec).
// Bausteine wie in R: order() und sort() ueber sl_r_order, median() ueber sl_r_median, mean() logischer Werte ueber
// sl_r_mean_int, sum() ueber sl_r_sum, Vergleich mit Toleranz ueber sl_near_eq3 (wie .near_eq), which.max wie op 59
// Art 8 (erster Hoechstwert, NA/NaN uebergangen).
static const double SL_LS_STUECK = 1e-9;          // Stueckzahl der Einmalanlage konstant: |u - u[1]| <= 1e-9 max(1, |u[1]|)
static const double SL_LEV_MIN = 1e-8;            // Hebelreihe: Werte <= 0 als 1e-8 (Kurs muss positiv sein)

// op 65: uebrige Rechnungen von svg (Achsenteilung r_pretty), indicators (Wochenendtage), cov2cor fuer regime_hmm und
// Pruefung der Zahlungsreihen des Dashboards, par[0] = Art (Beschreibung bei research_vec). Achsenteilung wie die
// bisherige Nachbildung von R_pretty in Python und Julia (Rechenfolge der Ausdruecke, log10 und pow aus libm); Status
// fuer die Faelle, in denen eine Sprache bisher abbrach (Python: log10 von 0, Division durch die Einheit 0; Julia:
// Int() einer nicht endlichen Zahl). Ist die Teilung unendlich (Spannweite hi - lo bzw. ihr Teil nicht darstellbar),
// bricht der Kern mit einem Fehler ab, in allen Sprachen mit demselben Text (Schluessel m.r_pretty in
// core/meldungen.tsv, die Tests vergleichen beide).
static void rv_svix_pretty(double lo, double hi, double n, double min_n, int64_t cap, double* out) {
  double* v = out + 3;
  out[0] = 0; out[1] = 0; out[2] = 0;
  if (!(std::isfinite(lo) && std::isfinite(hi))) {                // nicht endlich: eine Marke 0
    out[2] = 1;
    if (cap >= 1) v[0] = 0.0;
    return;
  }
  if (hi < lo) std::swap(lo, hi);
  const double h = 1.5, h5 = 0.5 + 1.5 * h, epsv = 1e-10;
  const double dx = hi - lo;
  double cell;
  bool i_small;
  if (dx == 0 && hi == 0) {
    cell = 1.0; i_small = true;
  } else {
    cell = std::max(std::fabs(lo), std::fabs(hi));
    double u = 1 + (h5 >= SVIX_PRETTY_HOCH * h + SVIX_PRETTY_U5 ? 1 / (1 + h) : SVIX_PRETTY_HOCH / (1 + h5));
    u *= std::max(1.0, n) * std::numeric_limits<double>::epsilon();
    i_small = dx < cell * u * 3;
  }
  if (i_small) {
    if (cell > SVIX_PRETTY_ZELLE_MAX) cell = 9 + cell / SVIX_PRETTY_ZELLE_MAX;
    cell *= 0.75;
    if (min_n > 1) cell /= min_n;
  } else {
    cell = dx;
    if (n > 1) cell /= n;
  }
  if (std::isinf(cell))
    SIMLEV_FAIL("%s: Achsenteilung nicht möglich, die Spannweite der Werte ist nicht darstellbar (Überlauf).",
                "r_pretty");
  int st = cell == 0 ? 1 : 0;
  const double base = sl_pow(10.0, std::floor(sl_log10(cell)));
  double unit = base;
  if (2 * base - cell < h * (cell - unit)) {
    unit = 2 * base;
    if (5 * base - cell < h5 * (cell - unit)) {
      unit = 5 * base;
      if (10 * base - cell < h * (cell - unit)) unit = 10 * base;
    }
  }
  if (st == 0 && unit == 0) st = 3;
  double ns = std::floor(lo / unit + epsv), nu = std::ceil(hi / unit - epsv);
  out[0] = st;
  if (st == 1 || st == 3) {                                       // Einheit 0: ohne Marken (Python und Julia brachen ab)
    out[1] = std::floor(0.5 + nu - ns);
    return;
  }
  while (ns * unit > lo + epsv * unit) ns -= 1;
  while (nu * unit < hi - epsv * unit) nu += 1;
  const double kv = std::floor(0.5 + nu - ns);
  out[1] = kv;
  int64_t k = (int64_t) kv;
  if ((double) k < min_n) {
    k = (int64_t) min_n - k;
    if (ns >= 0) {
      nu += (double) (k / 2); ns -= (double) (k / 2 + k % 2);
    } else {
      ns -= (double) (k / 2); nu += (double) (k / 2 + k % 2);
    }
  }
  const int64_t m = (int64_t) (nu - ns) + 1;
  out[2] = (double) m;
  for (int64_t i = 0; i < m && i < cap; ++i) v[i] = (ns + (double) i) * unit;
}

// research_vec op 12
static inline bool rv_op_12(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_12";
  rv_len_(fn, "par", np, 3);
  const int64_t T = rv_i64_(fn, par, 0, 1, RV_N_MAX), k = rv_i64_(fn, par, 1, 1, INT_MAX);
  rv_len_(fn, "x", nx, rv_n(T) * k); rv_len_(fn, "out", nout, k * k + 1);
  int oob = 0;
  rv_nw_cov(T, k, x, par[2], out, &oob);
  out[k * k] = oob;
  return true;
}

// research_vec op 19
static inline bool rv_op_19(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_19";
  rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, nx);
  rv_par_(fn, par, 1, par[1] == 1 || par[1] == 2 || par[1] == 3, "{1, 2, 3}");
  return rv_p_adjust(nx, x, par[0], (int) par[1], par[2] != 0, out);
}

// research_vec op 20
static inline bool rv_op_20(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_20";
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 2);
  rv_rank_tol(nx, x, rv_i64_(fn, par, 0, -RV_N_MAX, RV_N_MAX), par[1], out);
  return true;
}

// research_vec op 26, 27
static inline bool rv_op_26(int op, int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_26";
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 2);
  std::vector<double> w((size_t) (3 * nx + 2));
  int code = 0;
  out[0] = op == 26 ? sl_num_cvar_hist(nx, x, par[0], w.data(), &code) : sl_num_cdar_hist(nx, x, par[0], w.data(), &code);
  out[1] = code;
  return true;
}

// research_vec op 28
static inline bool rv_op_28(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_28";
  rv_len_(fn, "par", np, 6);
  const int64_t T = rv_i64_(fn, par, 0, 0, RV_N_MAX), N = rv_i64_(fn, par, 1, 1, INT_MAX);
  const bool wo = par[5] != 0;
  rv_len_(fn, "x", nx, N + rv_n(N) * N + (wo ? rv_n(0) : rv_n(T) * N)); rv_len_(fn, "out", nout, 8 + 2 * N + 1);
  rv_pf_summary(T, N, x, x + N, wo ? nullptr : x + N + N * N, par[2], par[3], par[4], wo, out);
  return true;
}

// research_vec op 29
static inline bool rv_op_29(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_29";
  rv_len_(fn, "par", np, 4);
  const int64_t T = rv_i64_(fn, par, 0, 0, RV_N_MAX), N = rv_i64_(fn, par, 1, 1, INT_MAX);
  const int ms = rv_int_(fn, par, 2, 0, 1);
  rv_len_(fn, "out", nout, 3 * N + 5); rv_len_(fn, "x", nx, rv_n(N) + (ms == 0 ? rv_n(N) * N : rv_n(T) * N));
  rv_risk_contrib(T, N, x, x + N, ms, par[3], out);
  return true;
}

// research_vec op 30
static inline bool rv_op_30(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_30";
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 4);
  rv_par_(fn, par, 1, par[1] == 0, "{0}");                         // regel: Stufe 1 nur 0
  rv_cpcv_metrics(nx, x, par[0], out);
  return true;
}

// research_vec op 51: .front_best, .front_flat
static inline bool rv_op_51(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_51";
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 2);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * n);
  const double* sh = x; const double* er = x + n;
  int64_t best = 0, nok = 0; double mx = 0;
  for (int64_t i = 0; i < n; ++i) if (!std::isnan(sh[i])) { if (!nok || sh[i] > mx) mx = sh[i]; ++nok; }
  bool flat = nok > 1;
  if (nok) {
    const double lim = mx - 1e-9 * std::fabs(mx);
    for (int64_t i = 0; i < n; ++i) if (!std::isnan(sh[i])) {
      if (!(sh[i] >= lim)) flat = false;
      else if (!std::isnan(er[i]) && (!best || er[i] > er[best - 1])) best = i + 1;
    }
  }
  out[0] = (double) best; out[1] = flat ? 1 : 0;
  return true;
}

// research_vec op 52: .opt_flat
static inline bool rv_op_52(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_52";
  rv_len_(fn, "par", np, 3);
  const int64_t N = rv_i64_(fn, par, 0, 1, RV_N_MAX);
  const int me = rv_int_(fn, par, 1, 0, 10);
  const int regel = rv_int_(fn, par, 2, 0, 1);
  rv_len_(fn, "x", nx, rv_n(N) * N); rv_len_(fn, "out", nout, N);
  // regel 1 (seit 1.7.0): auch max_sharpe (5) und max_diversification (6) brechen ab
  const bool pruefen = me == 0 || (N > 1 && (me == 2 || me == 7 || me == 8 || (regel == 1 && (me == 5 || me == 6))));
  for (int64_t i = 0; i < N; ++i) {
    const double d = x[i + N * i];
    out[i] = pruefen && std::sqrt(d > 0 ? d : 0.0) <= SL_SD_FLACH ? 1 : 0;
  }
  return true;
}

// research_vec op 53: Standard-block von portfolio_optimize(resample)
static inline bool rv_op_53(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_53";
  rv_len_(fn, "par", np, 1); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
  out[0] = boot_block_std(rv_i64_(fn, par, 0, 0, RV_N_MAX));
  return true;
}

// research_vec op 41
static inline bool rv_op_41(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_41";
  rv_len_(fn, "par", np, 2);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX), M = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  rv_len_(fn, "x", nx, 5 * n); rv_len_(fn, "out", nout, 9 * M + 1);
  for (int64_t i = 0; i < n; ++i) if (!(x[i] >= 1 && x[i] <= (double) M)) return false;
  for (int64_t i = n; i < 2 * n; ++i)                              // Aufteilungsnummern endlich (Sortierung)
    if (!std::isfinite(x[i]))
      SIMLEV_FAIL("interner Fehler: %s: x[%lld] = %.17g außerhalb (-Inf, Inf)", fn, (long long) i, x[i]);
  return rv_cpcv_summary(n, M, x, x + n, x + 2 * n, x + 3 * n, x + 4 * n, out);
}
}  // namespace
// Teile äußerer Bereiche (nach dem Hauptteil)
#include "slk_ent_research.h"
#include "slk_pla_research.h"
#include "slk_sze_research.h"
#include "slk_ueb_research.h"
#include "slk_dsh_research.h"

#endif
