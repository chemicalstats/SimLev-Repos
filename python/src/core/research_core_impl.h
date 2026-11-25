// core/research_core_impl.h
// Rechenkerne fuer Optimierung, Regression, Regime und Zeitreihen-Hilfen, reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/research_core.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_research.cpp).
// Kanonisch in core/; R und Python bauen aus
// Byte-fuer-Byte-Kopien in r/src/ bzw. python/src/core/ (core/sync.py
// --write/--check); Aenderungen nur in core/ vornehmen und danach kopieren.
// Die Python-Huellen (simlev/_optimize_core.py, _dependence_core.py, _signals_core.py)
// rufen nur diese Kerne (reine Python-Kerne als Rueckfall gibt es seit 1.0.0 nicht mehr).
// Julia ruft die Kerne ueber die C-ABI-Huelle core/simlev_cabi.cpp auf (simlev_c_*; ccall aus
// julia/src/optimize_core.jl, dependence_core.jl, signals_core.jl) und baut aus der Byte-fuer-Byte-Kopie
// in julia/deps/core/ (libslc, julia/deps/build.jl); die frueheren Julia-Ports sind entfallen.
//
// Aufbau wie alle C++-Kerne (simlev_core.h): statische Funktionen ueber den Sichten
// simlev_host::NumVec/IntVec/NumMat und den Host-Makros SIMLEV_* (Fehler, NA,
// Anlegen der Ergebnisse), die die einbindende Huelle festlegt (R: simlev_capi.h,
// Python: _ext_common.h, Julia: simlev_cabi.cpp). Die Rechnung ist Zeile fuer Zeile die fruehere aus
// research_core.cpp; fuer R setzen die Makros genau die frueheren Aufrufe ein, der
// Compiler erzeugt daher denselben Maschinencode wie vor der Teilung (geprueft per
// Disassemblierung).
//
//   proj_box_simplex   exakte Projektion auf {w : sum w = 1, lo <= w <= hi}
//                      (Knickpunkt-Verfahren, statt Bisektion)
//   qp_box_simplex     min 0.5 w'Qw + c'w auf dem beschraenkten Simplex
//                      (FISTA mit adaptivem Neustart, O'Donoghue & Candes 2015)
//   qp_max_ratio_p     groesster Quotient (m'w - rf) / sqrt(w'Qw) auf dem beschraenkten Simplex als ein
//                      quadratisches Programm (seit 1.6.6; max_sharpe, max_diversification; seit 1.6.7 nur fuer
//                      opt_weights, auf Zeigern wie qp_box_simplex_p, min_cvar_p und min_cdar_p)
//   min_cvar_core      minimaler CVaR (geglaettete Rockafellar-Uryasev-
//                      Formulierung, FISTA mit Schrittweitensuche)
//   min_cdar_core      minimaler Conditional Drawdown at Risk (projizierter
//                      Subgradient, Chekhlov, Uryasev & Zabarankin 2005)
//   quantile_reg_core  lineare Quantilsregression (MM-Algorithmus,
//                      Hunter & Lange 2000, mit exakter Ecken-Politur bzw.
//                      Austauschschritten bis zum Optimalitaetsnachweis)
//   hmm_fb_raw          skalierter Vorwaerts-Rueckwaerts-Schritt (Baum-Welch; der Einstieg
//                      hmm_forward_backward ohne Aufrufer im Paket entfaellt seit 1.6.4)
//   hmm_em              Baum-Welch-EM aus einem Startwert (seit 1.5.0)
//   goal_dp             Rueckwaertsrekursion von planning_goal() (seit 1.5.0)
//   pbo_cscv            Aufteilungen der CSCV von overfit_pbo() (seit 1.5.0)
//   (garch_filter: bis 1.0.0, ersetzt durch sl_garch11_filter in core/slc_garch.cpp)
//   roll_mean_core     rollierender Mittelwert mit kompensierter Summe
//   roll_max_core      rollierendes Maximum in O(n) (seit 1.6.3; Hoch von signal_drawdown(window))
//   kendall_tau_core   Kendalls Tau-b (ganzzahlig und double-double statt long double)
//   roll_cov_core      rollierende Kovarianz
//   sharpe_delta, sharpe_boot, reality_check, tail_reg_boot  (seit 1.6.7) sharpe_test, overfit_reality_check und der
//                      Bootstrap von tail_regression mit ihren Schleifen ueber die Wiederholungen (Ziehungen aus dem
//                      uebergebenen Strom sl_rng)
//   opt_weights, frontier  (seit 1.6.7) Gewichte eines Optimierungsschritts (.opt_core: alle Verfahren samt der Suche
//                      entlang der Effizienzgrenze) und die Effizienzgrenze von portfolio_frontier
//   wf_windows, wf_series  (seit 1.6.7) Fenster, Reihen und Zusammenfassung von overfit_walk_forward
//   research_vec       Hilfskerne seit 1.6.5 (erwartetes Maximum, harmonische Summe, Risikozustand, Median,
//                      Drawdown-Polster, Log-Ende t/Normal; HAC nach Ledoit & Wolf mit QS-Kern
//                      und Prewhitening, Stichprobe des studentisierten zirkulaeren Block-Bootstraps; seit 1.6.6
//                      Kernvarianz der SPA-Studentisierung; seit 1.6.7 die Statistik-Helfer der Sprachen: Newey-West,
//                      PSR, Mindestlaenge, Kennzahlen je Spalte, p-Anpassung, Rang mit Toleranz, Deflated Sharpe Ratio,
//                      Haircut, die Renditeformeln aus core/slc_num.h und die Skalierung der Quantilsregression; Blocksummen von
//                      overfit_pbo)
//
// Alle Kerne rechnen dieselben Formeln wie die frueheren R-Fassungen. Zufallszahlen ziehen nur sharpe_boot,
// reality_check und tail_reg_boot (seit 1.6.7), aus dem Strom, den die Huelle uebergibt.
#ifndef SIMLEV_RESEARCH_CORE_IMPL_H
#define SIMLEV_RESEARCH_CORE_IMPL_H

// Gleitkomma wie im Pilot (simlev_core.h): Abbruch bei -ffast-math; kein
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

#include "simlev_core.h"
#include "slc.h"
#include "slc_internal.h"
#include "slc_la_internal.h"
#include "slc_rbase.h"
#include "slc_rbase2.h"
#include "slc_linalg.h"
#include "slc_models.h"
#include "slc_num.h"
#include "slc_kal.h"
#include "slc_pf.h"
#if !defined(SIMLEV_NA) || !defined(SIMLEV_FAIL) || !defined(SIMLEV_NUM)
#error "Vor diesem Kern den Host einbinden: R simlev_capi.h, Python _ext_common.h (siehe simlev_core.h)."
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
#include "slc_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
#define QPGI_S_MIN_REL (1e-13)
#define LW_PIVOT_REL (1e-12)     /* Pivot gilt als 0, wenn |Pivot| <= 1e-12 x größter Betrag der Matrix (singulär) */
#define PF_RISIKO0_REL (1e-12)   /* Gesamtrisiko gilt als 0, wenn |Risiko| <= 1e-12 x Summe der Beträge seiner Summanden */
#define QPGI_ZN_MIN_REL (1e-12)
#define QPBS_L_MIN (1e-12)
#define WILSON_P_OBEN (0.975)   /* Wilson-Intervall 95 %: z = qnorm(0,975) */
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
#define GOAL_GLEICH_TOL (1e-9)
#define NEAR_EQ_TOL (1e-12)
#define PBO_BLOCK_N 2000
#define TAIL_INT_SCHRITTE_MAX 200000
#define TAIL_INT_ABBRUCH_LOG (-60)
#define TAIL_INV_IT_MAX 200
#define TAIL_INV_TOL (1e-15)
#define SPA_GEWICHT_MIN (1e-17)
#define PSR_NENNER_MIN (1e-12)
#define HAIRCUT_P_MIN (1e-290)
#define BOOT_BLOCK_MIN 2.0
#define RC_OMEGA_MIN (1e-12)
#define QREG_SD_MIN (1e-12)
#define QREG_FIT_IT_MAX 2000
#define QREG_FIT_TOL (1e-10)
#define PW_N_MIN 20
#define PW_KN_MIN 5.0
#define PW_M_FAKTOR 2.0
#define PW_KERN_FLACH 0.5
#define GOAL_WMIN_MIN (1e-6)
#define GOAL_WMIN_TEILER 1000
#define GOAL_DOPPEL_REL (1e-12)
#define GOAL_R_MIN (1e-300)
#define GOAL_ZEILEN_MIN 100
#define RC_LSFIT_TOL (1e-7)
#define ROLLCOR_P_MIN (1e-300)
#define WF_IS_N_MIN 20
#define DASH_EINHEIT_MIO 1e6
#define DASH_EINHEIT_TSD 1e3
#define DASH_RUND_TOL (1e-8)
#define DASH_TSD_GANZ 1000
#define DASH_TAGE_JAHR 365.25   /* Kalendertage je Jahr: Fenster und Annualisierung der rollierenden Renditen */
#define DASH_MONATE_JAHR 12     /* Titel der rollierenden Renditen: ganze Jahre bzw. Monate */
#define GOAL_PLOT_TEIL 20       /* Ausschnitt der Zielplanung: untere Grenze goal / 20 bzw. start_value / 20 */
#define DEP_S_MIN (1e-12)
#define TSP_FENSTER_FAKTOR 20
#define SVIX_PRETTY_HOCH 1.5
#define SVIX_PRETTY_U5 0.5
#define SVIX_PRETTY_ZELLE_MAX 10


namespace simlev {

// ---------------------------------------------------------------------------
// Hilfen
// ---------------------------------------------------------------------------

// Projektion auf den Simplex mit Grenzen. g(t) = sum_i clip(v_i - t, lo_i, hi_i)
// faellt stueckweise linear in t; gesucht ist g(t) = 1. Die Knickpunkte sind
// v_i - hi_i (Komponente verlaesst die Obergrenze) und v_i - lo_i (erreicht die
// Untergrenze). Ergebnis ist exakt bis auf Rundung.
static void proj_box_simplex(const double* v, const double* lo, const double* hi, int n, double* out) {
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

// Quantil Typ 7 (wie stats::quantile Standard) einer Kopie von x; leer NA. Seit 1.6.3 ueber slc_quantile7
// (slc_internal.h, auch fuer die Bandbreite in slc_kde.cpp).
static double quantile7(std::vector<double> x, double p) {
  if (x.empty()) return SIMLEV_NA;
  return slc_quantile7(x.data(), (int64_t) x.size(), p);
}

// Zeigersicht auf eine spaltenweise nr x nc-Matrix (seit 1.6.7; bis 1.6.6 die Host-Sicht, mit denselben Zugriffen
// X(i, j) = a[i + nr j], nrow(), ncol()) fuer die quadratischen und linearen Programme und die Quantilsregression, damit
// auch Kerne ohne Host-Objekte sie rufen koennen
struct qr_mat {
  const double* a; int nr, nc;
  double operator()(int64_t i, int64_t j) const { return a[i + (int64_t) nr * j]; }
  int nrow() const { return nr; }
  int ncol() const { return nc; }
};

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

// Auf Zeigern (seit 1.6.7): Q nr x n spaltenweise (nr >= n), m, lo, hi je n; Gewichte in w (n). Rueckgabe 0 = Optimum,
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
// Auf Zeigern (seit 1.6.7): Q nr x n spaltenweise (nr >= n), cvec, lo, hi, w0 je n; Ergebnis in w (n). Rueckgabe 0 gut,
// 1 = sl_eigen_sym gescheitert (Text in cx->msg; die Host-Huelle gibt ihn wie bisher als Fehler aus).
static int qp_box_simplex_p(int nr, int n, const double* Qa, const double* cvec, const double* lo, const double* hi,
                            const double* w0, double L, int maxit, double tol, double* wout, sl_ctx* cx) {
  const qr_mat Q = {Qa, nr, n};
  if (!(L > 0.0)) {
    std::vector<double> wg;
    if (qp_gi_box_simplex(Q, cvec, lo, hi, wg) == 0) { for (int i = 0; i < n; ++i) wout[i] = wg[i]; return 0; }
    std::vector<double> A((size_t) n * n), ev(n > 0 ? n : 1);
    for (int j = 0; j < n; ++j) for (int i = 0; i < n; ++i) A[i + (size_t) n * j] = Q(i, j);
    if (n > 0 && sl_eigen_sym(cx, n, A.data(), 0, ev.data(), NULL) != SL_OK) return 1;
    L = n > 0 ? ev[0] : 0.0;
    if (!(L >= QPBS_L_MIN)) L = (L != L) ? L : QPBS_L_MIN;                  // wie max(values, 1e-12) (NaN bleibt)
  }
  std::vector<double> w(n), y(n), wn(n), g(n), tmp(n);
  proj_box_simplex(w0, lo, hi, n, w.data());
  y = w;
  double t = 1.0;
  for (int it = 0; it < maxit; ++it) {
    for (int i = 0; i < n; ++i) {
      double s = cvec[i];
      for (int j = 0; j < n; ++j) s += Q(i, j) * y[j];
      g[i] = s;
      tmp[i] = y[i] - s / L;
    }
    proj_box_simplex(tmp.data(), lo, hi, n, wn.data());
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
static auto qp_box_simplex(simlev_host::NumMat Q, simlev_host::NumVec cvec, simlev_host::NumVec lo, simlev_host::NumVec hi, simlev_host::NumVec w0, double L, int maxit, double tol) {
  const int n = Q.ncol();
  std::vector<double> w(n);
  sl_ctx cx; sl_ctx_init(&cx);
  if (qp_box_simplex_p(Q.nrow(), n, Q.begin(), cvec.begin(), lo.begin(), hi.begin(), w0.begin(), L, maxit, tol, w.data(), &cx) != 0)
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
// reduzierter Preis 1e-12, Pivot 1e-11 relativ zur groessten Aenderung.
struct BkLp {
  int r = 0;
  std::vector<double> b, cost, lb, ub, x, Winv, cS;
  std::vector<std::vector<std::pair<int, double> > > col;
  std::vector<int> stat, head, set_of, key;        // stat: -1 in W, -2 Schluessel, 0 untere, 1 obere Schranke, 2 frei (0)
  std::vector<std::vector<int> > members;
  int add_col(double c, double l, double u, int s) {
    col.emplace_back(); cost.push_back(c); lb.push_back(l); ub.push_back(u); x.push_back(0.0); stat.push_back(0);
    set_of.push_back(s); if (s >= 0) members[s].push_back((int) cost.size() - 1);
    return (int) cost.size() - 1;
  }
  int add_set(double c) { cS.push_back(c); members.emplace_back(); key.push_back(-1); return (int) cS.size() - 1; }
  void set_nonbasic(int j, int s) { stat[j] = s; x[j] = s == 0 ? lb[j] : (s == 1 ? ub[j] : 0.0); }
  void abar(int j, double* out) const {                           // A_j bzw. A_j - A_Schluessel
    std::fill(out, out + r, 0.0);
    for (const auto& e : col[j]) out[e.first] += e.second;
    const int s = set_of[j];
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
    for (int s = 0; s < (int) cS.size(); ++s) for (const auto& e : col[key[s]]) rhs[e.first] -= cS[s] * e.second;
    for (int j = 0; j < (int) cost.size(); ++j) if (stat[j] >= 0 && x[j] != 0.0) { abar(j, a.data()); for (int i = 0; i < r; ++i) rhs[i] -= a[i] * x[j]; }
    for (int k = 0; k < r; ++k) { slc_sum s = 0.0; for (int i = 0; i < r; ++i) s += Winv[(size_t) k * r + i] * rhs[i]; x[head[k]] = s; }
    for (int s = 0; s < (int) cS.size(); ++s) {
      slc_sum v = cS[s]; for (int j : members[s]) if (j != key[s]) v -= x[j];
      x[key[s]] = v;
    }
    return true;
  }
  void duals(std::vector<double>& pi) const {                     // pi' = cbar_W' W^-1
    pi.assign(r, 0.0);
    for (int k = 0; k < r; ++k) {
      const int j = head[k], s = set_of[j];
      const double ck = cost[j] - (s >= 0 ? cost[key[s]] : 0.0);
      if (ck == 0.0) continue;
      for (int i = 0; i < r; ++i) pi[i] += ck * Winv[(size_t) k * r + i];
    }
  }
  double ra(int j, const std::vector<double>& pi) const { slc_sum v = cost[j]; for (const auto& e : col[j]) v -= pi[e.first] * e.second; return v; }
  // 0 = Optimum, 1 = unbeschraenkt, 2 = Schrittgrenze, 3 = Basis singulaer
  int solve(int maxit) {
    const int n = (int) cost.size(), nS = (int) cS.size();
    if (!refactor()) return 3;
    std::vector<double> pi, sig(nS), al(r), rho(nS, 0.0), a(r);
    std::vector<int> touched; std::vector<char> mark(nS, 0);
    int stall = 0;
    for (int it = 0; it < maxit; ++it) {
      if (it > 0 && it % LP_REFAKTOR_TAKT == 0 && !refactor()) return 3;
      duals(pi);
      for (int s = 0; s < nS; ++s) sig[s] = ra(key[s], pi);
      const bool bland = stall > 2 * r + 10;
      int q = -1; double dq = 0.0, best = 0.0;
      for (int j = 0; j < n; ++j) {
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
      const int sq = set_of[q];
      abar(q, a.data());
      double amax = 0.0;
      for (int k = 0; k < r; ++k) { slc_sum s = 0.0; for (int i = 0; i < r; ++i) s += Winv[(size_t) k * r + i] * a[i]; al[k] = s; amax = std::max(amax, std::fabs(s)); }
      // Aenderungen je Schritt: W-Basis -dir al, Schluessel rho (Mengen mit Mitgliedern in W bzw. der Menge von q)
      for (int s : touched) { rho[s] = 0.0; mark[s] = 0; }
      touched.clear();
      for (int k = 0; k < r; ++k) { const int s = set_of[head[k]]; if (s >= 0) { if (!mark[s]) { mark[s] = 1; touched.push_back(s); } rho[s] += dir * al[k]; } }
      if (sq >= 0) { if (!mark[sq]) { mark[sq] = 1; touched.push_back(sq); } rho[sq] -= dir; }
      amax = std::max(amax, 1.0);
      const double ptol = 1e-11 * amax;
      double theta = ub[q] - lb[q]; int leave = -1, lkey = -1, to = 0; double lpiv = 0.0;
      if (!(theta < INFINITY)) theta = INFINITY;
      auto test = [&](int h, double rate, double piv, int pos, int ks) {
        double lim;
        if (rate < -ptol && lb[h] > -INFINITY) lim = std::max(x[h] - lb[h], 0.0) / -rate;
        else if (rate > ptol && ub[h] < INFINITY) lim = std::max(ub[h] - x[h], 0.0) / rate;
        else return;
        const int hold = leave >= 0 ? head[leave] : (lkey >= 0 ? key[lkey] : INT_MAX);
        bool take = lim < theta;
        if (!take && lim == theta && (leave >= 0 || lkey >= 0)) take = bland ? h < hold : std::fabs(piv) > std::fabs(lpiv);
        if (take) { theta = lim; leave = pos; lkey = ks; to = rate < 0.0 ? 0 : 1; lpiv = piv; }
      };
      for (int k = 0; k < r; ++k) test(head[k], -dir * al[k], al[k], k, -1);
      for (int s : touched) if (rho[s] != 0.0) test(key[s], rho[s], rho[s], -1, s);
      if (!(theta < INFINITY)) return 1;
      for (int k = 0; k < r; ++k) x[head[k]] += -dir * al[k] * theta;
      for (int s : touched) x[key[s]] += rho[s] * theta;
      x[q] += dir * theta;
      if (std::fabs(dq) * theta > LP_STALL_TOL) stall = 0; else ++stall;
      if (leave < 0 && lkey < 0) { set_nonbasic(q, stat[q] == 0 ? 1 : 0); continue; }
      if (lkey >= 0) {                                            // Schluessel faellt auf seine Schranke
        const int s = lkey, kold = key[s];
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
        const int jn = head[pj];
        key[s] = jn; stat[jn] = -2; head[pj] = kold; stat[kold] = -1;
        abar(q, a.data());
        for (int k = 0; k < r; ++k) { slc_sum v = 0.0; for (int i = 0; i < r; ++i) v += Winv[(size_t) k * r + i] * a[i]; al[k] = v; }
        leave = pj;
      }
      const int hl = head[leave];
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
  const int T = Rm.nrow(), N = Rm.ncol();
  if (T < 1 || N < 1 || !(alpha > 0.0) || !(alpha <= 1.0)) return false;
  const int nY = cdar ? T + 1 : T;
  std::vector<double> Y((size_t) nY * N, 0.0);
  double sc = 0.0;
  for (int i = 0; i < N; ++i) {
    double mn = 0.0, mx = 0.0;
    slc_sum cu = 0.0;
    for (int s = 0; s < T; ++s) {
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
  proj_box_simplex(eq.data(), lo, hi, N, w0.data());
  std::vector<int> kbest(T, 0); std::vector<double> Dv(T);
  auto drawdowns = [&](const std::vector<double>& v) {           // Hochpunkt je Szenario (letzter bei Gleichstand)
    double pk = -INFINITY; int am = 0;
    for (int k = 0; k <= T; ++k) {
      slc_sum a = 0.0; for (int i = 0; i < N; ++i) a += Y[(size_t) k * N + i] * v[i];
      if (a >= pk) { pk = a; am = k; }
      if (k > 0) { kbest[k - 1] = am; Dv[k - 1] = pk - a; }
    }
  };
  BkLp lp; lp.r = N + 1; lp.b.assign(N + 1, 0.0); lp.b[N] = 1.0;
  std::vector<int> ys(T), first(T);
  std::vector<double> av(N);
  auto add_piece = [&](int s, int k) {                            // CVaR a = Y[s]; CDaR a = Y[k] - Y[s + 1]
    if (!cdar) for (int i = 0; i < N; ++i) av[i] = Y[(size_t) s * N + i];
    else for (int i = 0; i < N; ++i) av[i] = Y[(size_t) k * N + i] - Y[(size_t) (s + 1) * N + i];
    const int j = lp.add_col(0.0, 0.0, INFINITY, s);
    for (int i = 0; i < N; ++i) if (av[i] != 0.0) lp.col[j].push_back(std::make_pair(i, av[i]));
    lp.col[j].push_back(std::make_pair(N, 1.0));
    return j;
  };
  if (cdar) drawdowns(w0);
  std::vector<double> loss(T);
  for (int s = 0; s < T; ++s) {
    lp.add_set(c);
    ys[s] = lp.add_col(0.0, 0.0, INFINITY, s);
    first[s] = add_piece(s, cdar ? kbest[s] : 0);
    if (cdar) loss[s] = Dv[s];
    else { slc_sum a = 0.0; for (int i = 0; i < N; ++i) a += Y[(size_t) s * N + i] * w0[i]; loss[s] = a; }
  }
  const int jl = lp.add_col(-1.0, -INFINITY, INFINITY, -1);      // lambda
  for (int i = 0; i < N; ++i) lp.col[jl].push_back(std::make_pair(i, -1.0));
  std::vector<int> jp(N), jq(N);
  for (int i = 0; i < N; ++i) {
    jp[i] = lp.add_col(-lo[i], 0.0, INFINITY, -1); lp.col[jp[i]].push_back(std::make_pair(i, -1.0));
    jq[i] = lp.add_col(hi[i], 0.0, INFINITY, -1); lp.col[jq[i]].push_back(std::make_pair(i, 1.0));
  }
  // Startbasis
  std::vector<int> ord(T); std::iota(ord.begin(), ord.end(), 0);
  std::stable_sort(ord.begin(), ord.end(), [&](int a2, int b2) { return loss[a2] > loss[b2]; });
  int K = (int) std::floor(alpha * T + 1e-12); if (K > T) K = T;
  double rest = 1.0 - K * c;
  if (rest < 0.0) rest = 0.0;
  int sb;                                                         // Szenario mit dem Rest (in W)
  if (K < T && rest > 0.0) sb = ord[K]; else { sb = ord[K > 0 ? K - 1 : 0]; if (K > 0) { rest = c; --K; } else rest = 1.0; }
  for (int s = 0; s < T; ++s) { lp.key[s] = ys[s]; lp.stat[ys[s]] = -2; }
  std::vector<double> g(N, 0.0);
  for (int t = 0; t < K; ++t) {
    const int s = ord[t], j = first[s];
    lp.key[s] = j; lp.stat[j] = -2; lp.set_nonbasic(ys[s], 0);
    for (const auto& e : lp.col[j]) if (e.first < N) g[e.first] += c * e.second;
  }
  { const int j = first[sb]; lp.x[j] = rest; for (const auto& e : lp.col[j]) if (e.first < N) g[e.first] += rest * e.second; }
  int i0 = 0; for (int i = 1; i < N; ++i) if (g[i] > g[i0]) i0 = i;
  lp.head.assign(N + 1, -1);
  lp.head[N] = first[sb]; lp.stat[first[sb]] = -1;
  lp.head[i0] = jl; lp.stat[jl] = -1;
  for (int i = 0; i < N; ++i) if (i != i0) { lp.head[i] = jq[i]; lp.stat[jq[i]] = -1; }
  std::vector<double> pi;
  const int maxit = 50 * (N + 1) + 20 * T + 1000;
  for (int round = 0; ; ++round) {
    if (round >= CVAR_LP_RUNDEN_MAX || lp.solve(maxit) != 0) return false;
    lp.duals(pi);
    w.assign(pi.begin(), pi.begin() + N);
    if (!cdar) break;
    drawdowns(w);
    int added = 0;
    for (int s = 0; s < T; ++s) {
      double bestv = -INFINITY;
      for (int j : lp.members[s]) if (j != ys[s]) { slc_sum a = 0.0; for (const auto& e : lp.col[j]) if (e.first < N) a += e.second * w[e.first]; bestv = std::max(bestv, (double) a); }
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
    else for (int s = 0; s < T; ++s) { slc_sum a = 0.0; for (int i = 0; i < N; ++i) a += Y[(size_t) s * N + i] * w[i]; Ls[s] = a; }
    std::sort(Ls.begin(), Ls.end(), std::greater<double>());
    const int K1 = std::min((int) std::floor(alpha * T + CVAR_K_RUNDUNG_TOL), T);
    slc_sum f = 0.0;
    for (int t = 0; t < K1; ++t) f += c * Ls[t];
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
// Auf Zeigern (seit 1.6.7): R T x N spaltenweise, lo, hi, w0 je N, scales nsc Glaettungsstufen; Ergebnis x (N + 1).
static void min_cvar_p(int T, int N, const double* Ra, double alpha, const double* lo, const double* hi, const double* w0,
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
    for (int s = 0; s < T; ++s) {                               // Summenregel je Szenario, Indexreihenfolge i
      slc_sum a = 0.0;
      for (int i = 0; i < N; ++i) { const double wi = z[i]; if (wi != 0.0) a -= R(s, i) * wi; }
      loss[s] = a;
    }
  };
  for (int k = 0; k < nsc; ++k) {
    const double sc = scales[k];
    auto f = [&](const std::vector<double>& z) {
      port_loss(z); slc_sum acc = 0.0;
      for (int s = 0; s < T; ++s) acc += softplus((loss[s] - z[N]) / sc);
      return z[N] + sc * acc / aT;
    };
    // Gradient und Wert am selben Punkt (seit 1.6.4; bis 1.6.3 grad und danach f, also port_loss zweimal):
    // je s dieselben Ausdruecke, beide Summen in derselben Folge wie in f bzw. grad
    auto grad_f = [&](const std::vector<double>& z, std::vector<double>& gr) {
      port_loss(z); std::fill(gr.begin(), gr.end(), 0.0); slc_sum sp = 0.0, acc = 0.0;
      for (int s = 0; s < T; ++s) {
        const double u = (loss[s] - z[N]) / sc;
        acc += softplus(u);
        const double p = logistic(u); loss[s] = p; sp += p;
      }
      for (int i = 0; i < N; ++i) { double a = 0.0; for (int s = 0; s < T; ++s) a += R(s, i) * loss[s]; gr[i] = -a / aT; }
      gr[N] = 1.0 - sp / aT;
      return z[N] + sc * acc / aT;
    };
    yv = x; double t = 1.0, L = 1.0 / (alpha * sc);
    limit = 1.0;
    for (int it = 0; it < maxit; ++it) {
      const double fy = grad_f(yv, g); L /= 2.0;
      for (int ls = 0; ls < MINCVAR_LS_MAX; ++ls) {
        for (int i = 0; i <= N; ++i) tmp[i] = yv[i] - g[i] / L;
        proj_box_simplex(tmp.data(), lo, hi, N, xn.data()); xn[N] = tmp[N];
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

static auto min_cvar_core(simlev_host::NumMat R, double alpha, simlev_host::NumVec lo, simlev_host::NumVec hi, simlev_host::NumVec w0, double zeta0, simlev_host::NumVec scales, int maxit) {
  const int N = R.ncol();
  std::vector<double> x((size_t) N + 1);
  min_cvar_p(R.nrow(), N, R.begin(), alpha, lo.begin(), hi.begin(), w0.begin(), zeta0, (int) scales.size(), scales.begin(), maxit,
             x.data());
  return SIMLEV_COPY(x.begin(), x.end());
}

// ---------------------------------------------------------------------------
// Minimaler CDaR
// ---------------------------------------------------------------------------

// CDaR einer Renditereihe: Drawdowns der kumulierten (nicht aufgezinsten) Rendite, Mittel der Drawdowns ab dem
// (1 - alpha)-Quantil; seit 1.6.7 die Formel von .cdar_hist (sl_num_cdar_hist, core/slc_num.h; bis 1.6.6 eigene Summen in
// double und quantile7). D: Arbeitsfeld mit mindestens 3 T + 2 Plaetzen.
static double cdar_of(const std::vector<double>& r, double alpha, std::vector<double>& D) {
  int code = 0;
  return sl_num_cdar_hist((int64_t) r.size(), r.data(), alpha, D.data(), &code);
}

// Seit 1.6.6 zuerst das exakte lineare Programm (cvar_cdar_lp mit
// Spaltenerzeugung); nur wenn es nicht zum Abschluss kommt, der projizierte Subgradient wie bisher.
// Auf Zeigern (seit 1.6.7): R T x N spaltenweise, lo, hi je N; Ergebnis wout (N).
static void min_cdar_p(int T, int N, const double* Ra, double alpha, const double* lo, const double* hi, int iters,
                       double* wout) {
  const qr_mat R = {Ra, T, N};
  {
    std::vector<double> wl;
    if (cvar_cdar_lp(R, alpha, lo, hi, true, wl)) { for (int i = 0; i < N; ++i) wout[i] = wl[i]; return; }
  }
  // kumulierte Renditen je Anlage, Zeile 0 = 0
  std::vector<double> CR((T + 1) * N, 0.0);
  slc_sum sabs = 0.0;
  for (int i = 0; i < N; ++i) { slc_sum c = 0.0; for (int s = 0; s < T; ++s) { c += R(s, i); CR[(s + 1) * N + i] = c; sabs += std::fabs(R(s, i)); } }
  const double sc = sabs / ((double) T * N) * std::sqrt((double) T);
  std::vector<double> w(N), best(N), tmp(N), g(N), r(T), D((size_t) 3 * T + 2), C(T + 1), Dt(T);
  std::vector<int> arg(T + 1);
  std::vector<double> eq(N, 1.0 / N);
  proj_box_simplex(eq.data(), lo, hi, N, w.data());
  auto port = [&](const std::vector<double>& z) {
    for (int s = 0; s < T; ++s) { slc_sum a = 0.0; for (int i = 0; i < N; ++i) a += R(s, i) * z[i]; r[s] = a; }
  };
  port(w); double fbest = cdar_of(r, alpha, D); best = w;
  // seit 1.6.4: lauter Nullrenditen (sc = 0): kein Schritt, Ergebnis der Start (bis dahin Schrittweite Inf,
  // Inf * 0 = NaN und std::sort ueber NaN in proj_box_simplex; Ergebnis zufaellig derselbe Start)
  if (sc == 0.0) { for (int i = 0; i < N; ++i) wout[i] = best[i]; return; }
  const double sqN = std::sqrt((double) N);
  for (int it = 1; it <= iters; ++it) {
    double pk = -INFINITY; int am = 0;
    for (int s = 0; s <= T; ++s) {
      slc_sum a = 0.0; for (int i = 0; i < N; ++i) a += CR[s * N + i] * w[i];
      C[s] = a;
      if (a >= pk) { pk = a; am = s; }
      arg[s] = am;
      if (s > 0) Dt[s - 1] = pk - a;
    }
    const double v = quantile7(Dt, 1.0 - alpha);
    std::fill(g.begin(), g.end(), 0.0); int m = 0;
    for (int s = 0; s < T; ++s) if (Dt[s] >= v) {
      const int ti = s + 1, pi = arg[ti];
      for (int i = 0; i < N; ++i) g[i] += CR[pi * N + i] - CR[ti * N + i];
      ++m;
    }
    double gn = 0.0;
    for (int i = 0; i < N; ++i) { g[i] /= m; gn += g[i] * g[i]; }
    const double step = 0.5 / (sc * std::sqrt((double) it)) / std::max(MINCDAR_GN_MIN, std::sqrt(gn) / sqN);
    for (int i = 0; i < N; ++i) tmp[i] = w[i] - step * g[i] / sqN;
    proj_box_simplex(tmp.data(), lo, hi, N, w.data());
    port(w); const double f = cdar_of(r, alpha, D);
    if (f < fbest) { fbest = f; best = w; }
  }
  for (int i = 0; i < N; ++i) wout[i] = best[i];
}

static auto min_cdar_core(simlev_host::NumMat R, double alpha, simlev_host::NumVec lo, simlev_host::NumVec hi, int iters) {
  const int N = R.ncol();
  std::vector<double> w(N);
  min_cdar_p(R.nrow(), N, R.begin(), alpha, lo.begin(), hi.begin(), iters, w.data());
  return SIMLEV_COPY(w.begin(), w.end());
}

// ---------------------------------------------------------------------------
// Gewichte eines Optimierungsschritts und Effizienzgrenze (seit 1.6.7; bis 1.6.6 .opt_core und portfolio_frontier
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
  sl_matmul(1, N, N, w.data(), o.S, t.data());
  sl_matmul(1, N, 1, t.data(), w.data(), &q);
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

// .opt_core ab fertiger Kovarianz (seit 1.6.7). R T x N (fuer m ohne mu, min_cvar, min_cdar), S N x N annualisiert und
// endlich (die Pruefungen stehen vorher in der Sprache), mu N in Prozent nach Namen (NA erlaubt, wenn die Methode m nicht
// braucht) oder NULL: m = colMeans(R) ppy. method 1 equal, 2 inverse_vol, 3 min_variance, 4 mean_variance, 5 max_sharpe,
// 6 max_diversification, 7 risk_parity, 8 hrp, 9 min_cvar, 10 min_cdar. budget N (geprueft: >= 0, Summe > 0) oder NULL;
// Normierung und Teilmenge der Budgets > 0 hier. risk_free in Prozent. coarse 0/1 (min_cvar). regel: 0 = max_sharpe ohne
// Ueberrendite > 0 sucht wie bis 1.6.6; 1 (seit 1.6.7) = dann das Minimum-Varianz-Portfolio (die maximale Sharpe Ratio
// ist ohne Ueberrendite > 0 nicht sinnvoll definiert; info Bit 0, die Sprache warnt). w N nach
// w[|w| < 1e-12] = 0 und w / sum(w). *code: 0; 1/2 Risikoparitaet: NA in while bzw. if; 3 HRP: Abstand nicht endlich;
// 4 Fehler eines Bausteins (solve, eigen; Text in cx->msg); 5 Suche: keine Sharpe Ratio im Raster; 6 Suche: NA im
// goldenen Schnitt (R je "missing value where TRUE/FALSE needed"); 7 m mit NA bei mean_variance/max_sharpe (w: 1 je
// fehlendem Wert; c.m_mu_miss). nwarn 8 (Zahl der Warnungen; die Sprache gibt sie
// in dieser Reihenfolge aus): [4] sqrt(diag S) mit NaN (max_diversification), [1] negative quadratische Form vor dem
// Hinweis, [0] Hinweis c.sharpe_rand (0/1), [2] negative quadratische Form danach; [5] Risikoparitaet sqrt(diag S),
// [6] Risikoparitaet log; [7] HRP cov2cor; [3] Schrittgrenze von min_cvar. *info Bit 0: keine Ueberrendite > 0
// (qp_max_ratio_p Code 3). false bei unpassenden Argumenten.
static bool opt_weights(int64_t T, int N, const double* R, const double* S, double ppy, const double* mu, int method,
                        const double* lo, const double* hi, double risk_free, double risk_aversion, const double* budget,
                        double alpha, int coarse, int regel, double* w, int* code, int64_t* nwarn, int* info, sl_ctx* cx) {
  if (N < 1 || T < 0 || T > INT_MAX || method < 1 || method > 10 || regel < 0 || regel > 1) return false;
  *code = 0; *info = 0;
  for (int i = 0; i < 8; ++i) nwarn[i] = 0;
  opt_ctx o{N, S, lo, hi, nwarn, code, cx};
  std::vector<double> m(N), v(N), x;
  if (mu) for (int i = 0; i < N; ++i) m[i] = mu[i] / 100;
  else { sl_r_colsums(T, N, R, 0, 1, m.data()); for (int i = 0; i < N; ++i) m[i] = m[i] * ppy; }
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
      if (sl_pf_risk_parity(cx, np, Sp.data(), bp.data(), wp.data(), &rc, nw2) != SL_OK) return false;
      nwarn[5] = nw2[0]; nwarn[6] = nw2[1];
      if (rc != 0) { *code = rc == 4 ? 4 : rc; return true; }
      for (int ii = 0; ii < np; ++ii) v[pos[ii]] = wp[ii];
      break;
    }
    case 8: {
      if (N == 1) { v[0] = 1.0; break; }
      int nw = 0, rc = 0;
      if (sl_pf_hrp(cx, N, S, v.data(), &nw, &rc) != SL_OK) return false;
      nwarn[7] = nw;
      if (rc != 0) { *code = 3; return true; }
      break;
    }
    case 9: {
      const int64_t TN = T * (int64_t) N;
      double sc = 0.0;                                               // sd(as.vector(R)) wie R .sl_sd (var mit use "everything")
      { int sd0 = 0; if (sl_r_cov(cx, TN, 1, R, 1, nullptr, 4, 0, 0, &sc, &sd0) != SL_OK) return false; sc = std::sqrt(sc); }
      std::vector<double> e(N, 1.0 / N), w0(N), l((size_t) T), sc2;
      proj_box_simplex(e.data(), lo, hi, N, w0.data());
      sl_matmul((int) T, N, 1, R, w0.data(), l.data());
      for (int64_t s = 0; s < T; ++s) l[s] = -l[s];
      const double p = 1 - alpha;
      double zeta;
      if (sl_r_quantile(T, l.data(), 1, &p, 7, &zeta) != SL_OK) return false;
      if (coarse) { sc2.push_back(sc * 0.05); sc2.push_back(sc * 0.005); } else sc2.push_back(sc * 0.005);
      std::vector<double> xx((size_t) N + 1);
      min_cvar_p((int) T, N, R, alpha, lo, hi, w0.data(), zeta, (int) sc2.size(), sc2.data(), OPTW_CVAR_IT_MAX, xx.data());
      if (xx[N] != 0) nwarn[3] = 1;
      for (int i = 0; i < N; ++i) v[i] = xx[i];
      break;
    }
    default:
      min_cdar_p((int) T, N, R, alpha, lo, hi, 3000, v.data());
      break;
  }
  for (int i = 0; i < N; ++i) if (std::fabs(v[i]) < OPTW_NULL_TOL) v[i] = 0;
  const double s = sl_r_sum(N, v.data(), 0);
  for (int i = 0; i < N; ++i) w[i] = v[i] / s;
  return true;
}

// portfolio_frontier ab S (annualisiert, endlich) und R (seit 1.6.7): m = colMeans(R) ppy; n Risikoaversionen
// g = exp(seq(log 1e4, log 0.02, length.out = n)), je Punkt das quadratische Programm min 0.5 w'(g S)w - m'w (Start 1/N,
// tol 1e-12); ret = W m, vol = sqrt(pmax(rowSums((W S) * W), 0)), sharpe = vol > SL_SD_FLACH ? (ret - rf) / vol : NA mit
// rf = risk_free / 100; keep = Punkt nicht doppelt nach round(·, 6) von (ret, vol) (Paare exakt, NA != NaN, -0 = 0, wie R
// duplicated). W n x N spaltenweise; m, avol (sqrt(diag S)) je N; *nneg Zahl negativer Diagonalwerte (R warnt "NaNs
// produced"); *code 4 = Fehler eines Bausteins (Text in cx->msg). false bei unpassenden Argumenten.
static bool frontier(int64_t T, int N, const double* R, const double* S, double ppy, const double* lo, const double* hi,
                     int64_t n, double risk_free, double* W, double* ret, double* vol, double* sharpe, unsigned char* keep,
                     double* m, double* avol, int64_t* nneg, int* code, sl_ctx* cx) {
  if (N < 1 || T < 0 || n < 0 || n > INT_MAX) return false;
  *code = 0; *nneg = 0;
  sl_r_colsums(T, N, R, 0, 1, m);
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
  const int ni = (int) n;
  std::vector<double> WS((size_t) n * N), P((size_t) n * N), rs((size_t) n);
  sl_matmul(ni, N, 1, W, m, ret);
  sl_matmul(ni, N, N, W, S, WS.data());
  for (size_t i = 0; i < P.size(); ++i) P[i] = WS[i] * W[i];
  sl_r_rowsums(n, N, P.data(), 0, 0, rs.data());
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
  const int n = X.nrow(), p = X.ncol();
  slc_sum acc = 0.0;
  for (int i = 0; i < n; ++i) { slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * b[j];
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
static std::vector<int> qr_pick(const double* y, const qr_mat& X, const std::vector<double>& beta) {
  const int n = X.nrow(), p = X.ncol();
  std::vector<double> r(n);
  for (int i = 0; i < n; ++i) { slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * beta[j]; r[i] = std::fabs(y[i] - fit); }
  std::vector<int> ord(n); std::iota(ord.begin(), ord.end(), 0);
  std::stable_sort(ord.begin(), ord.end(), [&](int a, int b) { return r[a] < r[b]; });   // Gleichstand: frühere Beobachtung zuerst
  std::vector<int> pick; std::vector<double> Q;
  for (int idx = 0; idx < n && (int) pick.size() < p; ++idx) {
    const int i = ord[idx];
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
static bool qr_subgrad_lp(const qr_mat& X, const std::vector<int>& G, const std::vector<double>& v, double tau) {
  const int p = X.ncol();
  std::vector<int> o(G);
  std::sort(o.begin(), o.end(), [&](int a, int b) { for (int j = 0; j < p; ++j) { if (X(a, j) != X(b, j)) return X(a, j) < X(b, j); } return a < b; });
  std::vector<double> A; std::vector<double> U;                 // A spaltenweise (Spalte q: A[q * p + i])
  for (int t = 0; t < (int) o.size(); ++t) {
    bool same = t > 0; for (int j = 0; j < p && same; ++j) same = X(o[t], j) == X(o[t - 1], j);
    if (same) { U.back() += 1.0; continue; }
    for (int j = 0; j < p; ++j) A.push_back(X(o[t], j));
    U.push_back(1.0);
  }
  const int m = (int) U.size(), nv = m + p;                     // Variablen: m Erzeugende, dann p Hilfsvariablen
  std::vector<double> w(v), sgn(p);
  double S = 0.0;
  for (int i = 0; i < p; ++i) {
    slc_sum si = std::fabs(v[i]);
    slc_sum wi = w[i];
    for (int q = 0; q < m; ++q) { wi -= (tau - 1.0) * U[q] * A[q * p + i]; si += U[q] * std::fabs(A[q * p + i]); }
    w[i] = wi;
    sgn[i] = w[i] >= 0.0 ? 1.0 : -1.0; S = std::max(S, (double) si);
  }
  const double ftol = QRLP_FTOL_REL * std::max(S, QRLP_S_MIN);
  auto col = [&](int k, int i) { return k < m ? A[k * p + i] : (k - m == i ? sgn[i] : 0.0); };
  std::vector<int> basis(p); std::vector<char> upper(nv, 0), inb(nv, 0);
  for (int i = 0; i < p; ++i) { basis[i] = m + i; inb[m + i] = 1; }
  std::vector<double> B(p * p), Bi, rhs(p), xB(p), pi(p), al(p);
  const int maxit = 50 * nv + 1000;
  double obj_old = INFINITY; int stall = 0;
  for (int it = 0; it < maxit; ++it) {
    for (int i = 0; i < p; ++i) for (int r = 0; r < p; ++r) B[i * p + r] = col(basis[r], i);
    if (!invert_small(B, Bi, p)) return false;
    for (int i = 0; i < p; ++i) { slc_sum ri = w[i]; for (int q = 0; q < m; ++q) if (upper[q]) ri -= U[q] * A[q * p + i]; rhs[i] = ri; }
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
    int ent = -1; double dir = 0.0, dbest = 0.0;
    for (int q = 0; q < m; ++q) if (!inb[q]) {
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
      const int k = basis[r]; double lim;
      if (al[r] > ptol) lim = std::max(xB[r], 0.0) / al[r];
      else if (al[r] < -ptol && k < m) lim = std::max(U[k] - xB[r], 0.0) / -al[r];
      else continue;
      if (lim < tmax || (lim == tmax && leave >= 0 && k < basis[leave])) { tmax = lim; leave = r; to_upper = al[r] < 0.0; }
    }
    if (leave < 0) { upper[ent] = !upper[ent]; continue; }        // nur Schranke gewechselt
    const int k = basis[leave];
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
  const int n = X.nrow(), p = X.ncol();
  std::vector<int> pick = qr_pick(y, X, beta);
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
  double yscale = 0.0; for (int i = 0; i < n; ++i) yscale = std::max(yscale, std::fabs(y[i]));
  std::vector<int> Z;
  for (int i = 0; i < n; ++i) if (!inh[i]) {
    slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * b[j];
    const double ri = y[i] - fit;
    if (std::fabs(ri) <= QRPOL_NULLRES_REL * (1.0 + yscale)) { Z.push_back(i); continue; }   // weiteres Nullresiduum
    const double psi = tau - (ri < 0.0 ? 1.0 : 0.0);
    for (int j = 0; j < p; ++j) g[j] += psi * X(i, j);
  }
  if (!Z.empty()) {                                               // entartete Ecke: Nachweis per LP
    std::vector<int> G(pick.begin(), pick.end()); G.insert(G.end(), Z.begin(), Z.end());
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
static int qr_exchange(const double* y, const qr_mat& X, double tau, std::vector<int> h,
                       std::vector<double>& out) {
  const int n = X.nrow(), p = X.ncol();
  if ((int) h.size() != p) return 0;
  double yscale = 0.0; for (int i = 0; i < n; ++i) yscale = std::max(yscale, std::fabs(y[i]));
  std::vector<double> A(p * p), D(p * p), b(p), r(n), g(p), lam(p), c(n), e(p);
  std::vector<char> inh(n);
  double f_old = INFINITY;
  const int maxit = 20 * n + 100;
  for (int it = 0; it < maxit; ++it) {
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
    for (int i = 0; i < n; ++i) { slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * b[j];
      r[i] = y[i] - fit; fscale = std::max(fscale, std::fabs(fit)); f += r[i] * (tau - (r[i] < 0.0 ? 1.0 : 0.0)); }
    if (f > f_old + QREX_FORTSCHRITT_REL * (1.0 + std::fabs(f_old))) return 0;   // kein Fortschritt (Rundung)
    out = b; f_old = f;
    const double ztol = 1e-12 * (1.0 + fscale);
    std::fill(g.begin(), g.end(), 0.0);
    std::vector<int> Z;
    for (int i = 0; i < n; ++i) if (!inh[i]) {
      if (std::fabs(r[i]) <= ztol) { Z.push_back(i); continue; }
      const double psi = tau - (r[i] < 0.0 ? 1.0 : 0.0);
      for (int j = 0; j < p; ++j) g[j] += psi * X(i, j);
    }
    for (int a = 0; a < p; ++a) { slc_sum s = 0.0; for (int j = 0; j < p; ++j) s += D[j * p + a] * g[j]; lam[a] = -s; }
    const int nz = (int) Z.size();
    std::vector<double> K(nz * p);                                // x_j' D fuer Nullresiduen
    for (int z = 0; z < nz; ++z) for (int a = 0; a < p; ++a) {
      slc_sum s = 0.0; for (int j = 0; j < p; ++j) s += X(Z[z], j) * D[j * p + a]; K[z * p + a] = s; }
    double best = -1e-9; int ba = -1, bs = 0;
    for (int a = 0; a < p; ++a) for (int s = 1; s >= -1; s -= 2) {
      slc_sum sl = s > 0 ? (1.0 - tau) + lam[a] : tau - lam[a];
      for (int z = 0; z < nz; ++z) { const double cj = s * K[z * p + a]; sl += cj > 0.0 ? (1.0 - tau) * cj : -tau * cj; }
      if (sl < best) { best = sl; ba = a; bs = s; }
    }
    if (ba < 0) {                                                 // keine Abstiegskante
      if (p == 1 || nz == 0) return 2;
      std::vector<int> G(h.begin(), h.end()); G.insert(G.end(), Z.begin(), Z.end());
      std::vector<double> v(p); for (int j = 0; j < p; ++j) v[j] = -g[j];
      return qr_subgrad_lp(X, G, v, tau) ? 2 : 1;
    }
    // Liniensuche entlang s * D[, a]: Knicke bei t_i = r_i / c_i > 0
    std::vector<std::pair<double, int> > kinks;
    for (int i = 0; i < n; ++i) if (!inh[i]) {
      slc_sum ci = 0.0; for (int j = 0; j < p; ++j) ci += X(i, j) * D[j * p + ba];
      c[i] = bs * ci;
      if (std::fabs(r[i]) <= ztol || c[i] == 0.0) continue;
      const double t = r[i] / c[i];
      if (t > 0.0) kinks.push_back(std::make_pair(t, i));
    }
    std::sort(kinks.begin(), kinks.end());
    slc_sum sl = best; int inew = -1;
    for (int k = 0; k < (int) kinks.size(); ++k) { sl += std::fabs(c[kinks[k].second]); if (sl >= 0.0) { inew = kinks[k].second; break; } }
    if (inew < 0) return 0;
    h[ba] = inew;
  }
  return 0;
}

// Rechnung auf Zeigern (seit 1.6.7; bis 1.6.6 nur ueber die Host-Sichten): y n, X n x p spaltenweise, beta0 p; Ergebnis in
// beta (p), *optimal = Optimalitaet nachgewiesen. Rueckgabe 0 gut, 1 tau ausserhalb [0, 1], 2 singulaeres Gleichungssystem
// (beta dann unbestimmt). p = 0: 0 ohne Rechnung.
static int quantile_reg_p(int n, int p, const double* y, const double* Xa, double tau, const double* beta0, double sc,
                          double tol, int maxit, double* beta_out, bool* optimal) {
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
      for (int i = 1; i < n && cst; ++i) cst = X(i, j) == x0;
      if (cst) jc = j;
    }
    if (jc >= 0 && n > 0) {
      for (int i = 0; i < n; ++i) { slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * bs[j]; r[i] = y[i] - fit; }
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
  for (int j = 0; j < p; ++j) { slc_sum s = 0.0; for (int i = 0; i < n; ++i) s += X(i, j); c1[j] = s * (tau - 0.5); }
  const double epss[4] = {1e-2, 1e-4, 1e-6, 1e-8};
  for (int e = 0; e < 4; ++e) {
    const double eps = sc * epss[e];
    bool early = false;
    for (int it = 0; it < maxit; ++it) {
      for (int i = 0; i < n; ++i) { slc_sum fit = 0.0; for (int j = 0; j < p; ++j) fit += X(i, j) * beta[j];
        r[i] = y[i] - fit; w[i] = 1.0 / (2.0 * (eps + std::fabs(r[i]))); }
      std::fill(A.begin(), A.end(), 0.0);
      for (int j = 0; j < p; ++j) {
        slc_sum s = c1[j];
        for (int i = 0; i < n; ++i) s += X(i, j) * w[i] * y[i];
        nb[j] = s;
        for (int k = 0; k <= j; ++k) { slc_sum a = 0.0; for (int i = 0; i < n; ++i) a += X(i, j) * w[i] * X(i, k); A[j * p + k] = a; A[k * p + j] = a; }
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

static auto quantile_reg_core(simlev_host::NumVec y, simlev_host::NumMat X, double tau, simlev_host::NumVec beta0, double sc, double tol, int maxit) {
  const int n = X.nrow(), p = X.ncol();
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
// Hidden-Markov-Modell: skalierter Vorwaerts-Rueckwaerts-Schritt
// ---------------------------------------------------------------------------

// B: Emissionsdichten (T x K, je Zeile skaliert), A: Uebergangsmatrix (lda Zeilen), p0: Start. Ergebnisse auf
// Zeigern (al, be, ga T x K, xi K x K, cs T); seit 1.5.0 auch vom HMM-EM (hmm_em) genutzt. Seit 1.6.3 rechnet
// sl_hmm_fb (slc_msgarch.cpp, auch fuer den HMM-Start von MS-GARCH; gleiche Rechenfolge).
static void hmm_fb_raw(int T, int K, const double* B, const double* A, int lda, const double* p0, double* al,
                       double* be, double* ga, double* xi, double* cs) {
  std::vector<double> tmp(K);
  sl_hmm_fb(T, K, B, A, lda, p0, al, be, ga, xi, cs, tmp.data());
}

// ---------------------------------------------------------------------------
// Hidden-Markov-Modell: Baum-Welch-EM aus einem Startwert (seit 1.5.0; bis 1.4.3 .hmm_em/_hmm_em in den Sprachen)
// ---------------------------------------------------------------------------
// Gauss'sches HMM mit k Zustaenden auf X (Tn x d). Rechnung Schritt fuer Schritt wie die fruehere Sprachfassung:
//   E-Schritt: lB[, j] = -0.5 rowSums(Z^2) - sum(log(diag(L))) - 0.5 d log(2 pi), L = chol(S_j) (sl_chol),
//     Z = t(backsolve(L, t(X - mu_j), transpose = TRUE)) (sl_trisolve); m = Zeilenmaximum wie pmax (NA/NaN
//     gewinnt), Vorwaerts-Rueckwaerts auf exp(lB - m) (hmm_fb_raw), ll = sum(log(scale)) + sum(m).
//   M-Schritt: p0 = ga[1, ], A = xi / rowSums(xi), je j: w = ga[, j], mu_j = colSums(X w) / sum(w),
//     S_j = crossprod((X - mu_j) sqrt(w)) / sum(w) + ridge (sl_crossprod).
//   Abbruch, wenn |ll - ll_alt| < tol (1 + |ll|); danach ein E-Schritt zu den gelieferten Parametern.
// Summen wie R ueber slc_rbase (Summen- und Mittelregel), log/exp/sqrt wie R's math1 (NaN bleibt).
// Rueckgabe 0 oder 1 = Fehler (R: Fehler in .hmm_em, z. B. Matrix nicht positiv definit, NA im Abbruchtest).
// mu (k x d), S (d x d x k), A (k x k) sind Start- und Ergebniswerte; p0 (k), ll, filt, smooth, lB (Tn x k), iter.
// R's log: sl_r_log1 (slc_rbase.h; seit 1.6.3 statt eigener Kopie hmm_r_log)
static inline double hmm_keepnan(double x, double y) { return std::isnan(x) ? x : y; }

// Seit 1.6.7 *abbruch = 1, wenn die Schleife an der Schranke endete (sonst 0; darf nullptr sein).
static int hmm_em(int Tn, int d, int k, const double* X, double* mu, double* S, double* A, double* p0, int n_iter,
                  double tol, const double* ridge, double* ll_out, double* filt, double* smooth, double* lB, int* iter,
                  int* abbruch = nullptr) {
  const std::size_t T = (std::size_t) Tn, D = (std::size_t) d, K = (std::size_t) k;
  std::vector<double> L(D * D), Bt(D * T), Z2(T * D), rs(T), ld(D), m(T), Be(T * K), be(T * K), xi(K * K), cs(T),
      lcs(T), w(T), xw(T * D), cmu(D), C(D * D), rsx(K);
  sl_ctx cx;
  const double c0 = 0.5 * d * sl_log(2 * M_PI);
  if (abbruch) *abbruch = 0;
  if (n_iter < 0) return 1;   // seit 1.6.4: bis 1.6.3 Erfolg mit iter = -1
  for (int j = 0; j < k; ++j) p0[j] = 1.0 / k;
  double ll = 0.0, ll_old = -std::numeric_limits<double>::infinity();
  auto estep = [&]() -> int {
    for (int j = 0; j < k; ++j) {
      sl_ctx_init(&cx);
      if (sl_chol(&cx, d, S + D * D * j, L.data()) != SL_OK) return 1;
      for (std::size_t t = 0; t < T; ++t)
        for (std::size_t c = 0; c < D; ++c) Bt[c + D * t] = X[t + T * c] - mu[j + K * c];
      if (sl_trisolve(&cx, d, Tn, L.data(), 1, 1, Bt.data()) != SL_OK) return 1;
      for (std::size_t t = 0; t < T; ++t)
        for (std::size_t c = 0; c < D; ++c) { const double z = Bt[c + D * t]; Z2[t + T * c] = z * z; }
      sl_r_rowsums(Tn, d, Z2.data(), 0, 0, rs.data());
      for (std::size_t c = 0; c < D; ++c) ld[c] = sl_r_log1(L[c + D * c]);
      const double sld = sl_r_sum(d, ld.data(), 0);
      for (std::size_t t = 0; t < T; ++t) lB[t + T * j] = -0.5 * rs[t] - sld - c0;
    }
    for (std::size_t t = 0; t < T; ++t) m[t] = lB[t];
    for (int j = 1; j < k; ++j)
      for (std::size_t t = 0; t < T; ++t) {                     // pmax(m, lB[, j])
        const double b = lB[t + T * j];
        if ((!std::isnan(m[t]) && !std::isnan(b) && b > m[t]) || std::isnan(b)) m[t] = b;
      }
    for (std::size_t j = 0; j < K; ++j)
      for (std::size_t t = 0; t < T; ++t) { const double v = lB[t + T * j] - m[t]; Be[t + T * j] = hmm_keepnan(v, sl_exp(v)); }
    std::fill(xi.begin(), xi.end(), 0.0);
    hmm_fb_raw(Tn, k, Be.data(), A, k, p0, filt, be.data(), smooth, xi.data(), cs.data());
    for (std::size_t t = 0; t < T; ++t) lcs[t] = sl_r_log1(cs[t]);
    ll = sl_r_sum(Tn, lcs.data(), 0) + sl_r_sum(Tn, m.data(), 0);
    return 0;
  };
  int it = 0;
  for (it = 1; it <= n_iter; ++it) {
    SIMLEV_CHECK_INTERRUPT();
    if (estep()) return 1;
    for (int j = 0; j < k; ++j) p0[j] = smooth[T * j];
    sl_r_rowsums(k, k, xi.data(), 0, 0, rsx.data());
    for (std::size_t j = 0; j < K; ++j) for (std::size_t i = 0; i < K; ++i) A[i + K * j] = xi[i + K * j] / rsx[i];
    for (std::size_t j = 0; j < K; ++j) {
      const double* wj = smooth + T * j;
      const double sw = sl_r_sum(Tn, wj, 0);
      for (std::size_t c = 0; c < D; ++c) for (std::size_t t = 0; t < T; ++t) xw[t + T * c] = X[t + T * c] * wj[t];
      sl_r_colsums(Tn, d, xw.data(), 0, 0, cmu.data());
      for (std::size_t c = 0; c < D; ++c) mu[j + K * c] = cmu[c] / sw;
      for (std::size_t t = 0; t < T; ++t) w[t] = hmm_keepnan(wj[t], std::sqrt(wj[t]));
      for (std::size_t c = 0; c < D; ++c)
        for (std::size_t t = 0; t < T; ++t) xw[t + T * c] = (X[t + T * c] - mu[j + K * c]) * w[t];
      sl_crossprod(Tn, d, d, xw.data(), xw.data(), C.data());
      for (std::size_t q = 0; q < D * D; ++q) S[D * D * j + q] = C[q] / sw + ridge[q];
    }
    const double lhs = std::fabs(ll - ll_old), rhs = tol * (1 + std::fabs(ll));
    if (std::isnan(lhs) || std::isnan(rhs)) return 1;              // R: if (NA) -> Fehler
    if (lhs < rhs) { if (abbruch) *abbruch = 1; break; }
    ll_old = ll;
  }
  if (it > n_iter) it = n_iter;
  if (estep()) return 1;
  *ll_out = ll;
  *iter = it;
  return 0;
}

// ---------------------------------------------------------------------------
// Zielplanung: Rueckwaertsrekursion von planning_goal() ueber das Vermoegensgitter (seit 1.5.0; bis 1.4.3 in den
// Sprachen)
// ---------------------------------------------------------------------------
// R: S x K Brutto-Renditen, grid (ng, aufsteigend), cf (horizon Zahlungen), goal, wmin, wmax, sv (Startwert),
// tie_score (K: K + 1 - Rang der Streuung). Rechnung wie die fruehere Sprachfassung:
//   term(W) = W >= goal; interp(Vn, W): 1 * (wmax >= goal) fuer W >= wmax, 0 fuer W <= 0, dazwischen unter wmin
//     (goal > 0 ? 0 : Vn[1]), sonst pnorm(approx(log(grid), qnorm(pmin(1 - 1e-12, pmax(1e-12, Vn))), log(W),
//     rule = 2)) (sl_qnorm, sl_pnorm, sl_r_approx; approx wie ifelse() nur, wenn ein W in [wmin, wmax) liegt);
//   expect(Vn, base, k, last) = rowMeans(term bzw. interp von outer(base, R[, k])), 0 wo base <= 0;
//   static[k]: Rekursion mit festem Kandidaten, dann interp(., sv); Politik je Periode: erstes Maximum von
//   (E >= max - 1e-9) * tie_score (max.col, ties "first"), V = E[, pol]; p_dp = interp(V, sv).
// Haben log(grid) gleiche Werte, fasst approx sie wie R mit mean zusammen (je Aufruf eine Warnung
// "collapsing to unique 'x' values"): Rueckgabe = Zahl dieser approx-Aufrufe (sonst 0), -1 bei Fehler der Verteilungen.
// Ausgaben: stat (K), pol (horizon x ng, NA = INT_MIN), Vt (ng x (horizon + 1): Spalte t = Wertfunktion nach
// Periode t - 1, letzte = term(grid)), p_dp.
// Seit 1.6.7 regel_oben 0: Wert ueber dem Raster aus den Zahlungen (goal_spaete_entnahme): folgt einer Einzahlung
// spaeter eine Entnahme, gilt ueber wmax der Wert am oberen Rasterende (approx mit rule = 2, nicht 1; das Raster
// reicht dann bis 20 x max(goal, start, Summe der Entnahmen), goal_grid); sonst 1 * (wmax >= goal) wie bis 1.6.6.
// Andere Werte sind fuer eine spaetere Regel vorgesehen und werden abgelehnt, Rueckgabe -1.
// Plan mit einer Entnahme nach einer Einzahlung (cf[s] < 0 nach cf[t] > 0, t < s): dort reicht ein Vermoegen ueber
// 20 x max(goal, start) nicht sicher bis zum Horizont (bis 1.6.6 galt es als Erfolg)
static bool goal_spaete_entnahme(int64_t h, const double* cf) {
  bool ein = false;
  for (int64_t t = 0; t < h; ++t) {
    if (cf[t] > 0) ein = true;
    else if (cf[t] < 0 && ein) return true;
  }
  return false;
}

static int64_t goal_dp(int S, int K, const double* R, int ng, const double* grid, int horizon, const double* cf,
                       double goal, double wmin, double wmax, double sv, const double* tie_score, double* stat,
                       int* pol, double* Vt, double* p_dp, int regel_oben = 0) {
  const std::size_t NG = (std::size_t) ng, NS = (std::size_t) S;
  sl_ctx cx;
  bool bad = false;
  if (regel_oben != 0) return -1;
  const bool flach = goal_spaete_entnahme(horizon, cf);
  // seit 1.6.4: Renditen und Startvermoegen endlich (bis 1.6.3 still Wahrscheinlichkeiten 1e-12/0/1); Fehler
  // wie bei der Normalverteilung (Rueckgabe -1), die Aufrufer pruefen vorher
  if (!std::isfinite(sv)) return -1;
  for (std::size_t i = 0; i < NS * (std::size_t) K; ++i) if (!std::isfinite(R[i])) return -1;
  // log(grid) und die Bindungen von approx (regularize.values mit ties = mean)
  std::vector<double> lg(NG);
  for (std::size_t i = 0; i < NG; ++i) lg[i] = sl_r_log1(grid[i]);
  std::vector<std::size_t> gs;                         // Anfang jeder Gruppe gleicher Werte
  for (std::size_t i = 0; i < NG; ++i) if (i == 0 || !(lg[i] == lg[i - 1])) gs.push_back(i);
  const bool ties = gs.size() < NG;
  std::vector<double> ux(gs.size()), uy(gs.size());
  for (std::size_t g = 0; g < gs.size(); ++g) ux[g] = lg[gs[g]];
  int64_t ncoll = 0;
  std::vector<double> p(NG), z(NG), lw, yo, X, v(NG);
  auto interp = [&](const double* Vn, std::size_t n, const double* W, double* out) {
    for (std::size_t i = 0; i < NG; ++i) {             // pmin(1 - 1e-12, pmax(1e-12, Vn))
      double a = 1e-12, t = Vn[i];
      if ((!std::isnan(a) && !std::isnan(t) && t > a) || std::isnan(t)) a = t;
      double b = 1 - 1e-12;
      if ((!std::isnan(b) && !std::isnan(a) && a < b) || std::isnan(a)) b = a;
      p[i] = b;
    }
    sl_ctx_init(&cx);
    if (sl_qnorm(&cx, ng, p.data(), 0.0, 1.0, 1, z.data()) != SL_OK) bad = true;
    const double* yy = z.data();
    if (ties) {
      for (std::size_t g = 0; g < gs.size(); ++g) {
        const std::size_t e = g + 1 < gs.size() ? gs[g + 1] : NG;
        uy[g] = sl_r_mean((int64_t) (e - gs[g]), z.data() + gs[g]);
      }
      yy = uy.data();
    }
    lw.clear();
    bool any_hi = false;                               // ifelse(): approx nur, wenn ein W[mid] >= wmin
    for (std::size_t i = 0; i < n; ++i)
      if (W[i] > 0 && (W[i] < wmax || flach)) { lw.push_back(sl_r_log1(W[i])); if (!(W[i] < wmin)) any_hi = true; }
    if (ties && any_hi) ++ncoll;
    yo.assign(lw.size(), 0.0);
    sl_r_approx((int64_t) ux.size(), ux.data(), yy, (int64_t) lw.size(), lw.data(), 1, yy[0], yy[ux.size() - 1], 0.0,
                yo.data());
    sl_ctx_init(&cx);
    if (!yo.empty() && sl_pnorm(&cx, (int64_t) yo.size(), yo.data(), 0.0, 1.0, 1, yo.data()) != SL_OK) bad = true;
    const double alt = goal > 0 ? 0.0 : Vn[0];
    std::size_t q = 0;
    for (std::size_t i = 0; i < n; ++i) {
      double o = 0.0;
      if (W[i] >= wmax && !flach) o = 1 * (double) (wmax >= goal);
      if (W[i] <= 0) o = 0.0;
      if (W[i] > 0 && (W[i] < wmax || flach)) { o = W[i] < wmin ? alt : yo[q]; ++q; }
      out[i] = o;
    }
  };
  auto expect = [&](const double* Vn, const std::vector<double>& base, int k, bool last, double* e) {
    X.resize(NG * NS);
    for (std::size_t s = 0; s < NS; ++s) {
      const double r = R[s + NS * (std::size_t) k];
      for (std::size_t i = 0; i < NG; ++i) X[i + NG * s] = base[i] * r;
    }
    if (last) for (std::size_t q = 0; q < NG * NS; ++q) X[q] = X[q] >= goal ? 1.0 : 0.0;
    else { std::vector<double> o(NG * NS); interp(Vn, NG * NS, X.data(), o.data()); X.swap(o); }
    sl_r_rowsums(ng, S, X.data(), 0, 1, e);
    for (std::size_t i = 0; i < NG; ++i) if (base[i] <= 0) e[i] = 0.0;
  };
  double* V = Vt + NG * (std::size_t) horizon;          // term(grid)
  for (std::size_t i = 0; i < NG; ++i) V[i] = grid[i] >= goal ? 1.0 : 0.0;
  std::vector<double> base(NG), Vs(NG), tmp(NG), one(1);
  for (int k = 0; k < K; ++k) {
    std::copy(V, V + NG, Vs.begin());
    for (int t = horizon; t >= 1; --t) {
      for (std::size_t i = 0; i < NG; ++i) base[i] = grid[i] + cf[t - 1];
      expect(Vs.data(), base, k, t == horizon, tmp.data());
      Vs.swap(tmp);
    }
    interp(Vs.data(), 1, &sv, one.data());
    stat[k] = one[0];
  }
  std::vector<double> E(NG * (std::size_t) K);
  const double* Vn = V;
  for (int t = horizon; t >= 1; --t) {
    SIMLEV_CHECK_INTERRUPT();
    for (std::size_t i = 0; i < NG; ++i) base[i] = grid[i] + cf[t - 1];
    for (int k = 0; k < K; ++k) expect(Vn, base, k, t == horizon, E.data() + NG * (std::size_t) k);
    double* Vo = Vt + NG * (std::size_t) (t - 1);
    for (std::size_t i = 0; i < NG; ++i) {
      double mx = 0.0; bool upd = false, na = false;  // max je Zeile wie R (NaN bleibt)
      for (int k = 0; k < K; ++k) {
        const double x = E[i + NG * k];
        if (std::isnan(x)) { na = true; if (!upd || !std::isnan(mx)) mx = x; upd = true; }
        else if (!upd || (!std::isnan(mx) && x > mx)) { mx = x; upd = true; }
      }
      int best = -1; double bs = 0.0;
      for (int k = 0; k < K && !na; ++k) {             // max.col(ifelse(E >= mx - 1e-9, tie_score, 0), "first")
        const double sc = E[i + NG * k] >= mx - GOAL_GLEICH_TOL ? tie_score[k] : 0.0;
        if (best < 0 || sc > bs) { best = k; bs = sc; }
      }
      if (na || best < 0) { pol[(t - 1) + (std::size_t) horizon * i] = INT_MIN; Vo[i] = SIMLEV_NA; }
      else { pol[(t - 1) + (std::size_t) horizon * i] = best + 1; Vo[i] = E[i + NG * best]; }
    }
    Vn = Vo;
  }
  interp(Vn, 1, &sv, one.data());
  *p_dp = one[0];
  return bad ? -1 : ncoll;
}

// ---------------------------------------------------------------------------
// CSCV von overfit_pbo() (seit 1.5.0; bis 1.4.3 in den Sprachen): je Aufteilung der S Bloecke in Haelften
// ---------------------------------------------------------------------------
// B: fuenf Blocksummen S x N (Reihenfolge B1 = R, B2 = (R - Mittel)^2, Bd = pmin(R, 0)^2, Bl = log1p(R), Bc = R - Mittel),
// T: deren Spaltensummen (5 x N), combos: S/2 x C (1-basiert, utils::combn), half = Beobachtungen je Haelfte,
// metric 0 sharpe, 1 sortino, 2 geometric, 3 mean. Wie die fruehere Sprachfassung in Bloecken zu 2000 Aufteilungen:
//   In-Sample-Summen = Ind %*% B (sl_matmul), Out-of-Sample = T - In-Sample; Kennzahl wie .of_metric
//   (m = s1 / n; sharpe m / sqrt(pmax((s2 - c1^2 / n) / (n - 1), 1e-300)), sortino m / sqrt(pmax(sdn / n, 1e-300)),
//   geometric expm1(sl / n), mean m); best = max.col(IS, "first") (NA bei NaN in der Zeile), ob = OOS[best],
//   Rang = #(OOS < ob) + (#(OOS == ob) + 1) / 2 (seit 1.6.5 mit Toleranz near_eq), w = Rang / (N + 1), lambda = log(w / (1 - w)), Median je Zeile
//   wie median.default (NA bei NA/NaN). NA wie R (NA_real_).
// Ausgaben lam, isb, oosb, oosm (je C).
// Seit 1.6.5: Sharpe bzw. Sortino einer Haelfte ohne Schwankung (Standardabweichung
// bzw. Abwaertsschwankung <= 1e-10 je Periode, seit 1.6.7 SL_SD_FLACH in core/slc_num.h) ist NA statt m / sqrt(1e-300) (bis 1.6.4
// ~1e146, der Punkt wurde in jeder solchen Aufteilung gewaehlt). Bei "geometric" traegt c1 die Zahl der
// Totalverluste (Rendite <= -1; sl dann ohne diese Perioden); eine Haelfte mit Totalverlust hat die Kennzahl -1 (bis
// 1.6.4 -Inf - (-Inf) = NaN in allen Aufteilungen).
// Seit 1.6.7 die eine Kennzahlfunktion auch fuer .of_metric/.of_col_metric (research_vec op 16; "geometric" dort mit
// c1 = 0, also expm1(sl / n)).
static inline double pbo_metric(double n, double s1, double s2, double sdn, double sl, double c1, int metric) {
  const double m = s1 / n, na = SIMLEV_NA;
  switch (metric) {
    case 0: {
      const double v = (s2 - c1 * c1 / n) / (n - 1);
      if (std::isnan(v)) return v;
      const double sd = v > 0 ? std::sqrt(v) : 0.0;
      return sd > SL_SD_FLACH ? m / sd : na;
    }
    case 1: {
      const double v = sdn / n;
      if (std::isnan(v)) return v;
      const double dd = v > 0 ? std::sqrt(v) : 0.0;
      return dd > SL_SD_FLACH ? m / dd : na;
    }
    case 2: {
      if (c1 > 0) return -1.0;
      const double x = sl / n; return std::isnan(x) ? x : sl_expm1(x);
    }
    default: return m;
  }
}

// Vergleich mit Toleranz (seit 1.6.5; seit 1.6.7 die eine Fassung sl_near_eq in core/slc_num.h, wie .near_eq in R):
// |a - b| <= 1e-12 * max(1, |a|, |b|); NaN ergibt false
static inline bool near_eq(double a, double b) { return sl_near_eq(a, b, NEAR_EQ_TOL) != 0; }

static void pbo_cscv(int S, int N, int C, const double* B, const double* T, const int* combos, double half, int metric,
                     double* lam, double* isb, double* oosb, double* oosm) {
  const std::size_t SN = (std::size_t) S * N, H = (std::size_t) (S / 2);
  const double na = SIMLEV_NA;
  std::vector<double> Ind, I(5), IS, OOS, row((std::size_t) N);
  std::vector<slc_sum> acc((std::size_t) N);
  std::vector<std::vector<double>> Im(5);
  // Seit 1.6.4: sind alle Blocksummen endlich, die In-Sample-Summen direkt als Summe der gewaehlten Bloecke in
  // aufsteigender Folge ab 0.0 (B zeilenweise umgelegt); das ist Bit fuer Bit sl_matmul mit der 0/1-Matrix Ind, weil
  // x + 0 b = x fuer endliches b (auch fuer +-0: die Summe ab +0.0 wird nie -0). Mit nicht endlichen Werten (0 Inf =
  // NaN wie R's %*%) oder nicht aufsteigenden Kombinationen wie bisher ueber sl_matmul.
  bool fin = true;
  for (std::size_t i = 0; i < 5 * SN && fin; ++i) fin = std::isfinite(B[i]);
  std::vector<double> Bt;
  if (fin) {
    Bt.resize(5 * SN);
    for (int b = 0; b < 5; ++b)
      for (std::size_t j = 0; j < (std::size_t) N; ++j)
        for (std::size_t l = 0; l < (std::size_t) S; ++l) Bt[SN * b + l * N + j] = B[SN * b + l + (std::size_t) S * j];
  }
  for (int st = 0; st < C; st += 2000) {
    SIMLEV_CHECK_INTERRUPT();
    const int k = std::min(C, st + PBO_BLOCK_N) - st;
    const std::size_t K = (std::size_t) k;
    bool asc = fin;
    for (std::size_t r = 0; r < K && asc; ++r)
      for (std::size_t q = 1; q < H; ++q)
        if (combos[q + H * (st + r)] <= combos[q - 1 + H * (st + r)]) { asc = false; break; }
    if (asc) {
      for (int b = 0; b < 5; ++b) {
        Im[b].resize(K * N);
        const double* Bb = Bt.data() + SN * b;
        for (std::size_t r = 0; r < K; ++r) {
          std::fill(acc.begin(), acc.end(), 0.0);
          for (std::size_t q = 0; q < H; ++q) {
            const double* br = Bb + (std::size_t) (combos[q + H * (st + r)] - 1) * N;
            for (std::size_t j = 0; j < (std::size_t) N; ++j) acc[j] += br[j];
          }
          for (std::size_t j = 0; j < (std::size_t) N; ++j) Im[b][r + K * j] = acc[j];
        }
      }
    } else {
      Ind.assign(K * S, 0.0);
      for (std::size_t r = 0; r < K; ++r)
        for (std::size_t q = 0; q < H; ++q) Ind[r + K * (std::size_t) (combos[q + H * (st + r)] - 1)] = 1.0;
      for (int b = 0; b < 5; ++b) { Im[b].resize(K * N); sl_matmul(k, S, N, Ind.data(), B + SN * b, Im[b].data()); }
    }
    IS.resize(K * N); OOS.resize(K * N);
    for (std::size_t j = 0; j < (std::size_t) N; ++j)
      for (std::size_t r = 0; r < K; ++r) {
        const std::size_t q = r + K * j;
        IS[q] = pbo_metric(half, Im[0][q], Im[1][q], Im[2][q], Im[3][q], Im[4][q], metric);
        OOS[q] = pbo_metric(half, T[j] - Im[0][q], T[N + j] - Im[1][q], T[2 * N + j] - Im[2][q], T[3 * N + j] - Im[3][q],
                            T[4 * N + j] - Im[4][q], metric);
      }
    for (std::size_t r = 0; r < K; ++r) {
      const std::size_t c = st + r;
      bool rna = false;                                  // max.col(IS, ties.method = "first")
      for (int j = 0; j < N; ++j) if (std::isnan(IS[r + K * j])) { rna = true; break; }
      // seit 1.6.5: der erste Punkt, dessen Kennzahl dem Hoechstwert bis auf 1e-12 relativ gleicht
      int best = 0;
      if (!rna) {
        double a = IS[r]; for (int j = 1; j < N; ++j) { const double b = IS[r + K * j]; if (a < b) a = b; }
        for (int j = 0; j < N; ++j) if (near_eq(IS[r + K * j], a)) { best = j; break; }
      }
      const double ob = rna ? na : OOS[r + K * best];
      isb[c] = rna ? na : IS[r + K * best];
      oosb[c] = ob;
      bool ona = false;
      for (int j = 0; j < N; ++j) { row[j] = OOS[r + K * j]; if (std::isnan(row[j])) ona = true; }
      if (rna || ona || std::isnan(ob)) lam[c] = na;
      else {
        double lt = 0.0, eq = 0.0;                     // seit 1.6.5: Gleichstand mit Toleranz (near_eq)
        for (int j = 0; j < N; ++j) { const bool e = near_eq(row[j], ob); lt += (!e && row[j] < ob); eq += e; }
        const double w = (lt + (eq + 1) / 2) / (N + 1);
        lam[c] = sl_r_log1(w / (1 - w));
      }
      if (ona) oosm[c] = na;                             // median.default
      else {
        const std::size_t hh = ((std::size_t) N + 1) / 2;
        std::nth_element(row.begin(), row.begin() + (hh - 1), row.end());
        if (N % 2 == 1) oosm[c] = row[hh - 1];
        else { double two[2] = {row[hh - 1], *std::min_element(row.begin() + hh, row.end())}; oosm[c] = sl_r_mean(2, two); }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Rollierender Mittelwert (Fenster n inklusive aktueller Zeile)
// ---------------------------------------------------------------------------

// Gleitende Summe mit Neumaier-Kompensation; alle 4096 Schritte wird die
// Fenstersumme neu aufgebaut, damit sich keine Rundungsfehler ansammeln.
// NA/NaN im Fenster ergeben NA (wie die kumulierte Summe in R). Seit 1.6.3 ueber sl_roll_mean (slc_msgarch.cpp).
static auto roll_mean_core(simlev_host::NumVec x, int n) {
  const int m = x.size();
  auto out = SIMLEV_NUM(m, SIMLEV_NA);
  if (n < 1 || n > m) return SIMLEV_DONE(out);
  sl_roll_mean(m, &x[0], n, SIMLEV_NA, &out[0]);
  return SIMLEV_DONE(out);
}

// ---------------------------------------------------------------------------
// Rollierendes Maximum (seit 1.6.3; Fenster w inklusive aktueller Zeile, am Anfang verkuerzt)
// ---------------------------------------------------------------------------

// out[i] = max(x[max(0, i - w + 1) .. i]) fuer i = 0 .. m - 1, mit NaN (auch NA) als -Inf: das Hoch von
// signal_drawdown(window = w) (R signals.R, Python signals.py, Julia signals.jl: xp = NaN -> -Inf, je Zeile
// max/np.max/maximum ueber das Fenster, O(m w)) in O(m) ueber eine monotone Schlange der Zeilen (jede Zeile kommt
// einmal hinein und hoechstens einmal heraus). Gleich grosse Werte unterscheiden sich nur bei -0/+0; zero waehlt:
//   0  der frueheste unter den groessten Werten des Fensters (R: max() = rmax mit '>', erstes Auftreten);
//   1  -0 < +0 (Julia: maximum, "maximum([0.0, -0.0]) === 0.0").
// Python (np.max) haengt bei gemischten Nullen von den SIMD-Bahnen von numpy ab und ist dort keiner der Regeln
// gleich; sonst (kein Fenster, dessen Maximum 0 ist und beide Vorzeichen enthaelt) ist jede Regel bitgleich.
// Gelesen wird nur x, geschrieben nur out (m Werte, Speicher des Aufrufers; x und out duerfen nicht ueberlappen).
// Rueckgabe 0 in Ordnung, 1 w < 1 oder zero nicht 0/1 (dann bleibt out unveraendert; die Sprachen behalten fuer
// w < 1 ihren bisherigen Weg). w > m wirkt wie w = m (kumuliertes Maximum). m = 0: nichts zu tun.
static inline int roll_max_core(int64_t m, const double* x, int64_t w, int zero, double* out) {
  if (w < 1 || (zero != 0 && zero != 1)) return 1;
  if (m <= 0) return 0;
  if (w > m) w = m;
  std::vector<int64_t> q((std::size_t) m);   // Zeilennummern, Werte fallend (zero 0: nicht steigend)
  std::vector<double> v((std::size_t) m);    // x mit NaN -> -Inf
  int64_t h = 0, t = 0;                      // Schlange q[h .. t - 1]
  for (int64_t i = 0; i < m; ++i) {
    const double xi = std::isnan(x[i]) ? -INFINITY : x[i];
    v[(std::size_t) i] = xi;
    if (zero == 0) {
      while (t > h && v[(std::size_t) q[(std::size_t) (t - 1)]] < xi) --t;      // gleiche bleiben (frueheste vorn)
    } else {
      while (t > h) {
        const double b = v[(std::size_t) q[(std::size_t) (t - 1)]];
        if (b < xi || (b == xi && std::signbit(b) && !std::signbit(xi))) --t;  // -0 < +0
        else break;
      }
    }
    q[(std::size_t) t++] = i;
    if (q[(std::size_t) h] <= i - w) ++h;     // vorderste Zeile faellt aus dem Fenster
    out[i] = v[(std::size_t) q[(std::size_t) h]];
  }
  return 0;
}

// ---------------------------------------------------------------------------
// Kendalls Tau-b in O(n log n) (Knight 1966)
// ---------------------------------------------------------------------------

// Seit 1.6.6 ueber die eine Fassung des Kerns slc_kendall_tau_b (core/slc_vine.cpp, auch fuer die Vine-Copulas):
// Sortieren nach (x, y), Bindungen in x, in (x, y) und in y ganzzahlig gezaehlt, Vertauschungen beim Sortieren von y
// (Mischen von unten), Zaehler und die Faktoren des Nenners exakt ganzzahlig; Wurzel und Division in doppelter
// double-Genauigkeit (Dekker 1971: Summe und Produkt ohne Rundungsfehler, ein Newton-Schritt fuer die Wurzel, eine
// Korrektur fuer den Quotienten; relativer Fehler vor dem Runden < 1e-30), erst das Ergebnis wird auf double
// gerundet: gleiche Ergebnisse auf allen Plattformen, korrekt gerundet ausser im Abstand < 1e-30 zu einer
// Rundungsgrenze. Bis 1.6.5 eine eigene, gleich rechnende Fassung hier (Sortieren mit std::sort, rekursives
// Mischen); die Bits sind dieselben.
// Seit 1.6.4: NaN/NA ergibt NA wie R .kendall (bis 1.6.3 sortierte std::sort mit NaN ohne strenge Ordnung, ein
// undefiniertes Verhalten, und lieferte still Zahlen); die Aufrufer filtern vorher. NA auch bei n < 2 und ohne
// Streuung.
static double kendall_tau_core(simlev_host::NumVec x, simlev_host::NumVec y) {
  const int n = x.size();
  if (n < 2) return SIMLEV_NA;
  std::vector<int64_t> ib(2 * (size_t) n);
  std::vector<double> db(2 * (size_t) n);
  const double t = slc_kendall_tau_b(n, x.begin(), y.begin(), ib.data(), db.data());
  return t != t ? SIMLEV_NA : t;
}

// ---------------------------------------------------------------------------
// Rollierende Kovarianz (Populationsform, Fenster n inklusive aktueller Zeile)
// ---------------------------------------------------------------------------

// Zwei Durchgaenge je Fenster (erst Mittelwerte, dann zentrierte Produkte):
// vermeidet die Ausloeschung von E[xy] - E[x]E[y]. Aufwand O(n * Fenster).
// Fenster mit nicht endlichen Werten ergeben NA.
// Seit 1.6.7 die Rechnung auf Zeigern (roll_cov_p; auch fuer research_vec op 48), roll_cov_core ist die Huelle des
// Hosts. out m Werte, vorher mit NA belegt; Fenster ausserhalb 1 .. m: alle NA.
static void roll_cov_p(int m, const double* x, const double* y, int n, double* out) {
  for (int i = 0; i < m; ++i) out[i] = SIMLEV_NA;
  if (n < 1 || n > m) return;
  for (int i = n - 1; i < m; ++i) {
    slc_sum sx = 0.0, sy = 0.0; bool ok = true;
    for (int k = i - n + 1; k <= i; ++k) { if (!std::isfinite(x[k]) || !std::isfinite(y[k])) { ok = false; break; } sx += x[k]; sy += y[k]; }
    if (!ok) continue;
    const double mx = sx / n, my = sy / n;
    slc_sum c = 0.0, cx = 0.0, cy = 0.0;
    for (int k = i - n + 1; k <= i; ++k) { const double dx = x[k] - mx, dy = y[k] - my; c += dx * dy; cx += dx; cy += dy; }
    out[i] = (c - cx * cy / n) / n;                 // Korrektur fuer Rundung im Mittelwert
  }
}
static auto roll_cov_core(simlev_host::NumVec x, simlev_host::NumVec y, int n) {
  const int m = x.size();
  auto out = SIMLEV_NUM(m, SIMLEV_NA);
  if (n < 1 || n > m || y.size() != m) return SIMLEV_DONE(out);
  std::vector<double> o((size_t) m);
  roll_cov_p(m, x.begin(), y.begin(), n, o.data());
  for (int i = 0; i < m; ++i) out[i] = o[(size_t) i];
  return SIMLEV_DONE(out);
}

// ---------------------------------------------------------------------------
// Seit 1.6.5: Hilfskerne fuer sharpe_deflated und sharpe_haircut (bis 1.6.6 auch fuer die Volatilitaetssteuerung der
// Taktik); ein gemeinsamer Einstieg research_vec(op, x, par, out) fuer alle drei Sprachen
// ---------------------------------------------------------------------------

// Erwartetes Maximum von N unabhaengigen Standardnormalverteilten fuer reelles N >= 1:
// E = int_0^inf (1 - Phi(z)^N) dz - int_-inf^0 Phi(z)^N dz (= int z dPhi(z)^N); zusammengesetzte Gauss-Legendre-
// Quadratur mit 20 Knoten je Teilstueck der Breite 1/4 auf [-38.5, 40] (Teilstueckgrenze bei 0, wo der Integrand
// springt; ausserhalb Phi^N < 1e-300 bzw. N (1 - Phi) < 1e-300 fuer N bis DBL_MAX). Phi^N = exp(N log Phi), fuer
// z > 0 ueber log1p(-Q) (Q oberes Ende). N = 1 genau 0, Ergebnis >= 0; N < 1 oder NaN: NA, N = Inf: Inf.
static double exp_max_normal(double N) {
  static const double gl[10][2] = {
    {0x1.3973df98b86b0p-4, 0x1.38d6c490a3380p-3}, {0x1.d281636928bc0p-3, 0x1.31819b52c59a4p-3},
    {0x1.7eaccf15652c4p-2, 0x1.230348f34a542p-3}, {0x1.05905c13f7ff7p-1, 0x1.0db2c5db26e08p-3},
    {0x1.45a8d3fa710dbp-1, 0x1.e41ff31573b56p-4}, {0x1.7e1f37346a54ep-1, 0x1.a1817a317a834p-4},
    {0x1.ada0bd5efd6e7p-1, 0x1.5519fe196e247p-4}, {0x1.d31064173fd92p-1, 0x1.00b467df7e461p-4},
    {0x1.ed8dba7bd769fp-1, 0x1.4c9b5ea53b638p-5}, {0x1.fc7b5a0c71ce1p-1, 0x1.209680274e74ep-6}};
  if (!(N >= 1)) return SIMLEV_NA;
  if (N == 1) return 0.0;
  if (std::isinf(N)) return INFINITY;
  const double h = 0.25, a = -38.5;
  const int np = 314;                                   // (40 - (-38.5)) / 0.25
  slc_sum s = 0.0;
  for (int k = 0; k < np; ++k) {
    const double c = a + (k + 0.5) * h, r = 0.5 * h;
    slc_sum sp = 0.0;
    for (int j = 0; j < 10; ++j)
      for (int sg = -1; sg <= 1; sg += 2) {
        const double z = c + sg * r * gl[j][0];
        double f;
        if (z > 0) f = -sl_expm1(N * sl_log1p(-sl_pnorm1(z, 0)));
        else f = -sl_exp(N * sl_log(sl_pnorm1(z, 1)));
        sp += gl[j][1] * f;
      }
    s += r * sp;
  }
  return s > 0 ? (double) s : 0.0;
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

// Risikozustand der Volatilitaetssteuerung, expandierender Median und Drawdown-Polster (bis 1.6.6 hier, research_vec
// op 3 bis 5) seit 1.6.7 in core/slc_tac.cpp (sl_tac_risk_vol, sl_tac_exposure_tv).

// Logarithmus des unteren Endes P(T <= -t) der t-Verteilung (nu Freiheitsgrade; nu > 1e20 oder Inf: Normalverteilung)
// fuer grosse t > 0, wo pt/pnorm unterlaufen: log P = lnc + L0(t) + log I(t) mit der
// Dichte exp(lnc + L0(s)), L0(s) = -(nu + 1) / 2 log1p(s^2 / nu) (normal -s^2 / 2), und
// I(t) = int_0^inf exp(L0(t + u) - L0(t)) du, zusammengesetzte Gauss-Legendre-Quadratur (20 Knoten) mit Teilstuecken der
// Breite 1 / (2 lambda), lambda = -L0'(t), bis L0(t + u) - L0(t) < -60. Gibt log P und I(t) zurueck.
static double tail_L0(double s, double nu, bool normal) {
  return normal ? -0.5 * s * s : -0.5 * (nu + 1) * sl_log1p((s / nu) * s);
}
static double tail_logp(double t, double nu, double* I_out) {
  static const double gl[10][2] = {
    {0x1.3973df98b86b0p-4, 0x1.38d6c490a3380p-3}, {0x1.d281636928bc0p-3, 0x1.31819b52c59a4p-3},
    {0x1.7eaccf15652c4p-2, 0x1.230348f34a542p-3}, {0x1.05905c13f7ff7p-1, 0x1.0db2c5db26e08p-3},
    {0x1.45a8d3fa710dbp-1, 0x1.e41ff31573b56p-4}, {0x1.7e1f37346a54ep-1, 0x1.a1817a317a834p-4},
    {0x1.ada0bd5efd6e7p-1, 0x1.5519fe196e247p-4}, {0x1.d31064173fd92p-1, 0x1.00b467df7e461p-4},
    {0x1.ed8dba7bd769fp-1, 0x1.4c9b5ea53b638p-5}, {0x1.fc7b5a0c71ce1p-1, 0x1.209680274e74ep-6}};
  const bool normal = !(nu <= 1e20);
  const double lnc = normal ? -0.5 * sl_log(2 * M_PI)
                            : slc_lgamma_pos(0.5 * (nu + 1)) - slc_lgamma_pos(0.5 * nu) - 0.5 * sl_log(nu * M_PI);
  const double L0t = tail_L0(t, nu, normal);
  const double lam = normal ? t : (nu + 1) * t / (nu + t * t);
  const double h = 0.5 / lam, r = 0.5 * h;
  slc_sum I = 0.0;
  for (int k = 0; k < TAIL_INT_SCHRITTE_MAX; ++k) {
    const double c = t + (k + 0.5) * h;
    double sp = 0.0;
    for (int j = 0; j < 10; ++j)
      for (int sg = -1; sg <= 1; sg += 2) sp += gl[j][1] * sl_exp(tail_L0(c + sg * r * gl[j][0], nu, normal) - L0t);
    I += r * sp;
    if (tail_L0(t + (k + 1) * h, nu, normal) - L0t < TAIL_INT_ABBRUCH_LOG) break;
  }
  if (I_out) *I_out = I;
  return lnc + L0t + sl_log(I);
}
// Umkehrung: t > 0 mit log P(T <= -t) = g (Newton t <- t + (logP(t) - g) I(t), Einschluss mit Halbierung)
static double tail_logp_inv(double g, double nu) {
  if (std::isnan(g)) return SIMLEV_NA;
  if (g >= sl_log(0.5)) return 0.0;
  double t = std::sqrt(-2 * (g + 0.5 * sl_log(2 * M_PI))), lo = 0.0, hi = INFINITY;
  if (!(t > 1)) t = 1.0;
  for (int it = 0; it < TAIL_INV_IT_MAX; ++it) {
    double I = 0.0;
    const double f = tail_logp(t, nu, &I) - g;           // fallend in t
    if (f > 0) lo = t; else hi = t;
    double tn = t + f * I;
    if (!(tn > lo && tn < hi)) tn = std::isinf(hi) ? 2 * t : 0.5 * (lo + hi);
    if (std::fabs(tn - t) <= TAIL_INV_TOL * t) { t = tn; break; }
    t = tn;
  }
  return t;
}

// ---------------------------------------------------------------------------
// Seit 1.6.5: sharpe_test nach Ledoit & Wolf (2008)
// ---------------------------------------------------------------------------

// Inverse einer kleinen k x k-Matrix (zeilenweise) nach Gauss-Jordan mit Spaltenpivot; false bei Pivot 0 (relativ:
// |Pivot| <= LW_PIVOT_REL x größter Betrag von A; seit 1.6.7, bis 1.6.6 genau 0) bzw. nicht endlichem Ergebnis
static bool lw_inverse(int k, const double* A, double* Ai) {
  std::vector<double> M((size_t) k * 2 * k, 0.0);
  double amax = 0.0;
  for (int i = 0; i < k * k; ++i) if (std::fabs(A[i]) > amax) amax = std::fabs(A[i]);
  for (int i = 0; i < k; ++i) {
    for (int j = 0; j < k; ++j) M[(size_t) i * 2 * k + j] = A[(size_t) i * k + j];
    M[(size_t) i * 2 * k + k + i] = 1.0;
  }
  for (int c = 0; c < k; ++c) {
    int p = c;
    for (int r = c + 1; r < k; ++r)
      if (std::fabs(M[(size_t) r * 2 * k + c]) > std::fabs(M[(size_t) p * 2 * k + c])) p = r;
    const double piv = M[(size_t) p * 2 * k + c];
    if (!(std::fabs(piv) > LW_PIVOT_REL * amax) || !std::isfinite(piv)) return false;
    if (p != c) for (int j = 0; j < 2 * k; ++j) std::swap(M[(size_t) p * 2 * k + j], M[(size_t) c * 2 * k + j]);
    for (int j = 0; j < 2 * k; ++j) M[(size_t) c * 2 * k + j] /= piv;
    for (int r = 0; r < k; ++r) {
      if (r == c) continue;
      const double f = M[(size_t) r * 2 * k + c];
      if (f == 0.0) continue;
      for (int j = 0; j < 2 * k; ++j) M[(size_t) r * 2 * k + j] -= f * M[(size_t) c * 2 * k + j];
    }
  }
  for (int i = 0; i < k; ++i)
    for (int j = 0; j < k; ++j) {
      Ai[(size_t) i * k + j] = M[(size_t) i * 2 * k + k + j];
      if (!std::isfinite(Ai[(size_t) i * k + j])) return false;
    }
  return true;
}

// Quadratic-Spectral-Kern (Andrews 1991, Gl. 2.7): k(x) = 25 / (12 pi^2 x^2) (sin(6 pi x / 5) / (6 pi x / 5) -
// cos(6 pi x / 5)), k(0) = 1
static double lw_qs(double x) {
  if (x == 0.0) return 1.0;
  const double z = 6.0 * M_PI * x / 5.0;
  return 25.0 / (12.0 * M_PI * M_PI * x * x) * (sl_sin(z) / z - sl_cos(z));
}

// Kern-Schaetzer der Langfristkovarianz nach Ledoit & Wolf (2008, Abschnitt 3.1): Psi = T / (T - k) sum_j
// w(j) C(j) mit C(j) = 1/m sum_t v_t v_{t-j}' der zentrierten Spalten von Y (T x k, spaltenweise). kern 1: Bartlett mit
// Lag L = floor(4 (T/100)^(2/9)) (Newey-West wie bisher), w(j) = 1 - j / (L + 1); kern 2: Quadratic Spectral mit
// automatischer Bandbreite S = 1.3221 (alpha(2) m)^(1/5) nach Andrews (1991, Gl. 6.2 und 6.4) aus univariaten
// AR(1)-Naeherungen je Spalte (Gewichte 1): rho = sum v_t v_{t-1} / sum v_{t-1}^2, s2 = sum (v_t - rho v_{t-1})^2 /
// (m - 1), alpha(2) = sum 4 rho^2 s2^2 / (1 - rho)^8 / sum s2^2 / (1 - rho)^4. prew: Prewhitening nach Andrews &
// Monahan (1992): VAR(1) ohne Konstante per KQ, v = Residuen (m = T - 1), Kern-Schaetzer auf v und Rueckfaerbung
// (I - A)^-1 Psi_v (I - A)^-1'. out: k x k (spaltenweise), Status (0 gut, 1 VAR(1) singulaer, 2 Bandbreite nicht
// bestimmbar), Bandbreite bzw. Lag.
static void lw_hac(int64_t T, int k, const double* Y, int kern, bool prew, double* out) {
  const int64_t kk = (int64_t) k * k;
  for (int64_t i = 0; i < kk + 2; ++i) out[i] = SIMLEV_NA;
  std::vector<double> U((size_t) (T * k));                    // zeilenweise T x k, zentriert
  for (int a = 0; a < k; ++a) {
    slc_sum s = 0.0;
    for (int64_t t = 0; t < T; ++t) s += Y[a * T + t];
    const double mu = s / (double) T;
    for (int64_t t = 0; t < T; ++t) U[(size_t) (t * k + a)] = Y[a * T + t] - mu;
  }
  std::vector<double> Bi((size_t) kk, 0.0);                   // (I - A)^-1 bei Prewhitening
  const double* V = U.data(); int64_t m = T;
  std::vector<double> E;
  if (prew) {
    std::vector<double> S10((size_t) kk, 0.0), S00((size_t) kk, 0.0), S00i((size_t) kk), A((size_t) kk, 0.0);
    {
      std::vector<slc_sum> S10s((size_t) kk), S00s((size_t) kk);   // Summenregel je Element
      for (int64_t t = 1; t < T; ++t)
        for (int i = 0; i < k; ++i)
          for (int j = 0; j < k; ++j) {
            S10s[(size_t) (i * k + j)] += U[(size_t) (t * k + i)] * U[(size_t) ((t - 1) * k + j)];
            S00s[(size_t) (i * k + j)] += U[(size_t) ((t - 1) * k + i)] * U[(size_t) ((t - 1) * k + j)];
          }
      for (int64_t i = 0; i < kk; ++i) { S10[(size_t) i] = S10s[(size_t) i]; S00[(size_t) i] = S00s[(size_t) i]; }
    }
    if (!lw_inverse(k, S00.data(), S00i.data())) { out[kk] = 1.0; return; }
    for (int i = 0; i < k; ++i)
      for (int j = 0; j < k; ++j) {
        slc_sum s = 0.0;
        for (int l = 0; l < k; ++l) s += S10[(size_t) (i * k + l)] * S00i[(size_t) (l * k + j)];
        A[(size_t) (i * k + j)] = s;
      }
    std::vector<double> IA((size_t) kk);
    for (int i = 0; i < k; ++i) for (int j = 0; j < k; ++j) IA[(size_t) (i * k + j)] = (i == j ? 1.0 : 0.0) - A[(size_t) (i * k + j)];
    if (!lw_inverse(k, IA.data(), Bi.data())) { out[kk] = 1.0; return; }
    m = T - 1;
    E.assign((size_t) (m * k), 0.0);
    for (int64_t t = 1; t < T; ++t)
      for (int i = 0; i < k; ++i) {
        slc_sum s = U[(size_t) (t * k + i)];
        for (int j = 0; j < k; ++j) s -= A[(size_t) (i * k + j)] * U[(size_t) ((t - 1) * k + j)];
        E[(size_t) ((t - 1) * k + i)] = s;
      }
    V = E.data();
  }
  double bw;
  if (kern == 1) bw = std::floor(4.0 * sl_pow((double) T / 100.0, 2.0 / 9.0));
  else {
    slc_sum num = 0.0, den = 0.0;
    for (int a = 0; a < k; ++a) {
      slc_sum sxy = 0.0, sxx = 0.0;
      for (int64_t t = 1; t < m; ++t) { sxy += V[t * k + a] * V[(t - 1) * k + a]; sxx += V[(t - 1) * k + a] * V[(t - 1) * k + a]; }
      const double rho = sxy / sxx;
      slc_sum se = 0.0;
      for (int64_t t = 1; t < m; ++t) { const double e = V[t * k + a] - rho * V[(t - 1) * k + a]; se += e * e; }
      const double s2 = se / (double) (m - 1), s4 = s2 * s2, om = 1.0 - rho;
      num += 4.0 * rho * rho * s4 / sl_pow(om, 8.0);
      den += s4 / sl_pow(om, 4.0);
    }
    bw = 1.3221 * sl_pow(num / den * (double) m, 0.2);
    if (!std::isfinite(bw) || !(bw >= 0.0)) { out[kk] = 2.0; return; }
  }
  std::vector<slc_sum> Ps((size_t) kk);                       // Summenregel je Element (danach P)
  std::vector<double> P((size_t) kk, 0.0);
  for (int64_t j = 0; j < m; ++j) {
    double w;
    if (kern == 1) { if ((double) j > bw) break; w = 1.0 - (double) j / (bw + 1.0); }
    else w = bw > 0.0 ? lw_qs((double) j / bw) : (j == 0 ? 1.0 : 0.0);
    if (w == 0.0 && j > 0) continue;
    std::vector<slc_sum> C((size_t) kk);
    for (int64_t t = j; t < m; ++t)
      for (int a = 0; a < k; ++a) {
        const double va = V[t * k + a];
        for (int b = 0; b < k; ++b) C[(size_t) (a * k + b)] += va * V[(t - j) * k + b];
      }
    for (int a = 0; a < k; ++a)
      for (int b = 0; b < k; ++b) {
        const double c = C[(size_t) (a * k + b)] / (double) m;
        if (j == 0) Ps[(size_t) (a * k + b)] += c;
        else { Ps[(size_t) (a * k + b)] += w * c; Ps[(size_t) (b * k + a)] += w * c; }
      }
  }
  for (int64_t i = 0; i < kk; ++i) P[(size_t) i] = Ps[(size_t) i];
  if (prew) {                                                  // Rueckfaerbung Bi P Bi'
    std::vector<double> Q((size_t) kk, 0.0), R((size_t) kk, 0.0);
    for (int i = 0; i < k; ++i) for (int j = 0; j < k; ++j) {
      slc_sum s = 0.0; for (int l = 0; l < k; ++l) s += Bi[(size_t) (i * k + l)] * P[(size_t) (l * k + j)]; Q[(size_t) (i * k + j)] = s; }
    for (int i = 0; i < k; ++i) for (int j = 0; j < k; ++j) {
      slc_sum s = 0.0; for (int l = 0; l < k; ++l) s += Q[(size_t) (i * k + l)] * Bi[(size_t) (j * k + l)]; R[(size_t) (i * k + j)] = s; }
    P.swap(R);
  }
  const double f = (double) T / (double) (T - k);              // Ledoit & Wolf (2008, Abschnitt 3.1): T / (T - 4)
  for (int a = 0; a < k; ++a) for (int b = 0; b < k; ++b) out[b * k + a] = f * P[(size_t) (a * k + b)];
  out[kk] = 0.0; out[kk + 1] = bw;
}

// Eine Stichprobe des studentisierten zirkulaeren Block-Bootstraps (Ledoit & Wolf 2008, Abschnitt 3.2.2): x = (r_a,
// r_b) der Laenge 2 T, Blocklaenge b. Delta = mu_a / sd_a - mu_b / sd_b (sd mit Teiler T - 1 wie sharpe_test),
// Gradient der Delta-Methode (Gl. 4, Schwankung ueber die Abweichungen vom Mittel),
// y_t = (r_a - mu_a, r_b - mu_b, r_a^2 - g_a, r_b^2 - g_b), Psi* = 1/l sum_j zeta_j zeta_j' mit zeta_j = b^(-1/2)
// sum_{t=1..b} y_{(j-1)b+t} und l = floor(T / b) (nur die ersten l b Beobachtungen), s = sqrt(grad' Psi* grad / T)
// (Gl. 8). out = (Delta, s); NA, wenn eine Reihe ohne Schwankung ist.
static void lw_boot_stat(int64_t T, const double* x, int64_t b, double* out) {
  const double* r[2] = {x, x + T};
  double mu[2], g[2], v[2], sd[2];
  for (int i = 0; i < 2; ++i) {
    slc_sum q = 0.0;
    slc_sum s = 0.0;
    for (int64_t t = 0; t < T; ++t) { s += r[i][t]; q += r[i][t] * r[i][t]; }
    mu[i] = s / (double) T; g[i] = q / (double) T;
    slc_sum d2 = 0.0;
    for (int64_t t = 0; t < T; ++t) { const double e = r[i][t] - mu[i]; d2 += e * e; }
    v[i] = d2 / (double) T; sd[i] = std::sqrt(d2 / (double) (T - 1));
  }
  out[0] = out[1] = SIMLEV_NA;
  if (!(sd[0] > 0.0) || !(sd[1] > 0.0)) return;
  const double v0 = sl_pow(v[0], 1.5), v1 = sl_pow(v[1], 1.5);
  const double grad[4] = {g[0] / v0, -g[1] / v1, -0.5 * mu[0] / v0, 0.5 * mu[1] / v1};
  const int64_t l = T / b;
  const double sb = std::sqrt((double) b);
  slc_sum P[16];
  for (int64_t j = 0; j < l; ++j) {
    slc_sum z[4];
    for (int64_t t = j * b; t < (j + 1) * b; ++t) {
      z[0] += r[0][t] - mu[0]; z[1] += r[1][t] - mu[1];
      z[2] += r[0][t] * r[0][t] - g[0]; z[3] += r[1][t] * r[1][t] - g[1];
    }
    for (int a = 0; a < 4; ++a) z[a] = z[a] / sb;
    for (int a = 0; a < 4; ++a) for (int c = 0; c < 4; ++c) P[a * 4 + c] += z[a] * z[c];
  }
  slc_sum q = 0.0;
  for (int a = 0; a < 4; ++a) for (int c = 0; c < 4; ++c) q += grad[a] * (P[a * 4 + c] / (double) l) * grad[c];
  out[0] = mu[0] / sd[0] - mu[1] / sd[1];
  out[1] = std::sqrt(q / (double) T);
}

// Langfristige Varianz des Mittelwerts je Spalte mit dem Kern, der zum stationaeren Bootstrap passt (seit 1.6.6;
// SPA-Studentisierung in overfit_reality_check wie Python arch, Hansen 2005):
// v_k = sum_{i=0}^{T-1} w_i R_k(i) mit den zirkulaeren Autokovarianzen R_k(i) = (1/T) sum_t x_t x_{(t+i) mod T} der
// um ihr Mittel verminderten Spalte und den Gewichten w_i = (1 - i/T) rho^i + (i/T) rho^(T-i), rho = 1 - 1/block
// (exakte Bootstrap-Varianz des Mittels, Politis & Romano 1994). Wegen w_i = w_{T-i} und R(i) = R(T-i) laeuft die
// Summe ueber i <= T/2 mit w_i + w_{T-i}; Lags mit Gewicht < 1e-17 entfallen (Beitrag unter der Rundung). v_k ist die
// Varianz von sqrt(T) mal Mittelwert. x spaltenweise T x K.
static void spa_kernel_var(int64_t T, int64_t K, const double* x, double block, double* out) {
  const double rho = 1.0 - 1.0 / block;
  std::vector<double> xc((size_t) T), wl((size_t) (T / 2 + 1), 0.0);
  for (int64_t i = 0; i <= T / 2; ++i) {
    const double di = (double) i, dT = (double) T;
    slc_sum w = (1.0 - di / dT) * sl_pow(rho, di) + (di / dT) * sl_pow(rho, dT - di);
    if (i > 0 && 2 * i != T) {
      const double dj = dT - di;
      w += (1.0 - dj / dT) * sl_pow(rho, dj) + (dj / dT) * sl_pow(rho, dT - dj);
    }
    wl[(size_t) i] = w;
  }
  for (int64_t k = 0; k < K; ++k) {
    const double* c = x + (size_t) k * T;
    slc_sum m = 0.0;
    for (int64_t t = 0; t < T; ++t) m += c[t];
    m = m / (double) T;
    for (int64_t t = 0; t < T; ++t) xc[(size_t) t] = c[t] - m;
    slc_sum v = 0.0;
    for (int64_t i = 0; i <= T / 2; ++i) {
      if (!(wl[(size_t) i] >= SPA_GEWICHT_MIN)) continue;
      slc_sum r = 0.0;
      for (int64_t t = 0; t < T; ++t) { int64_t u = t + i; if (u >= T) u -= T; r += xc[(size_t) t] * xc[(size_t) u]; }
      v += wl[(size_t) i] * (r / (double) T);
    }
    out[k] = (v > 0.0 || v != v) ? (double) v : 0.0;                    // NaN bleibt (wie sd ueber NaN)
  }
}

// ---------------------------------------------------------------------------
// Seit 1.6.7: Statistik-Helfer der Sprachen (research_vec ops 11, 12, 14–22 und 39; bis 1.6.6 rechnete jede Sprache
// sie selbst: R analysis_tests.R, overfitting.R, utils.R, sensitivity.R; Python und Julia gleichnamig). Die Rechenfolge
// ist die des R-Rumpfs von 1.6.6 mit denselben Bausteinen (sl_r_sum, sl_r_mean, sl_r_var, sl_r_colsums, sl_r_pow,
// sl_crossprod, sl_r_order, sl_r_cummax/-min, sl_r_cov, sl_pnorm, sl_qnorm, sl_pt, sl_qt); fehlende Werte nach
// IEEE (ein Zustand). Warnungen der Verteilungsbausteine kommen je Aufrufstelle aus einem eigenen
// Kontext (wie bis 1.6.6 je Aufruf der Sprache) und werden ohne Zusammenfassen an den Kontext des Aufrufs gegeben.
// ---------------------------------------------------------------------------

static void rv_warn_take(sl_ctx* cx, const sl_ctx& t) {
  if (!cx) return;
  for (int i = 0; i < t.n_warn && cx->n_warn < SL_WARN_MAX; ++i) {
    std::memcpy(cx->warn[cx->n_warn], t.warn[i], SL_WARN_LEN);
    cx->n_warn++;
  }
}
// Standardverteilung an einer Aufrufstelle: kind 0 pnorm, 1 qnorm; lower wie R's lower.tail
static void rv_norm(int kind, int64_t n, const double* x, int lower, double* out, sl_ctx* cx) {
  sl_ctx t; sl_ctx_init(&t);
  if (kind == 0) sl_pnorm(&t, n, x, 0.0, 1.0, lower, out); else sl_qnorm(&t, n, x, 0.0, 1.0, lower, out);
  rv_warn_take(cx, t);
}
static void rv_t(int kind, int64_t n, const double* x, double df, int lower, double* out, sl_ctx* cx) {
  sl_ctx t; sl_ctx_init(&t);
  if (kind == 0) sl_pt(&t, n, x, df, lower, out); else sl_qt(&t, n, x, df, lower, out);
  rv_warn_take(cx, t);
}
// var(x) bzw. sd(x) wie .sl_var/.sl_sd (use = "everything"): NA bei NA/NaN, sonst sl_r_var
static double rv_var(int64_t n, const double* x) {
  for (int64_t i = 0; i < n; ++i) if (x[i] != x[i]) return SIMLEV_NA;
  return sl_r_var(n, x);
}
static double rv_sd(int64_t n, const double* x) { const double v = rv_var(n, x); return v != v ? v : std::sqrt(v); }
// R's sign()
static inline double rv_sign(double x) { return x != x ? x : (x > 0 ? 1.0 : (x == 0 ? 0.0 : -1.0)); }
// R's pmin(c, x) bzw. pmax mit einer Konstanten c (NaN von x bleibt)
static inline double rv_pmin(double c, double x) { return x != x ? x : (x < c ? x : c); }

// Momente der Sharpe Ratio (.of_psr, sharpe_min_track_record): r endlich; mu = mean(r), s = sd(r), sr = mu / s,
// z = (r - mu) / s, g3 = mean(z^3), g4 = mean(z^4), den = 1 - g3 sr + (g4 - 1) / 4 sr^2 (sr^2 als sr * sr)
struct rv_mom { double mu, s, sr, g3, g4, den; };
static void rv_moments(int64_t n, const double* r, std::vector<double>& z, std::vector<double>& w, rv_mom& m) {
  z.resize((size_t) n); w.resize((size_t) n);
  m.mu = sl_r_mean(n, r); m.s = rv_sd(n, r); m.sr = m.mu / m.s;
  for (int64_t i = 0; i < n; ++i) z[(size_t) i] = (r[i] - m.mu) / m.s;
  sl_r_pow(n, z.data(), 3.0, w.data()); m.g3 = sl_r_mean(n, w.data());
  sl_r_pow(n, z.data(), 4.0, w.data()); m.g4 = sl_r_mean(n, w.data());
  const double gs = m.g3 * m.sr, a = 1 - gs, c = (m.g4 - 1) / 4, s2 = m.sr * m.sr,
               b = c * s2;
  m.den = a + b;
}
// .of_psr(r, benchmark, ppy) für endliche r: pnorm((sr - sr0) sqrt(n - 1) / sqrt(max(den, 1e-12))), sr0 = benchmark /
// sqrt(ppy); max mit NaN wie R (NaN bleibt)
static double rv_psr(int64_t n, const double* r, double bench, double ppy, sl_ctx* cx) {
  std::vector<double> z, w; rv_mom m; rv_moments(n, r, z, w, m);
  const double sr0 = bench / std::sqrt(ppy);
  double den = m.den;
  if (den == den && !(den >= PSR_NENNER_MIN)) den = PSR_NENNER_MIN;
  const double d = m.sr - sr0, q = d * std::sqrt((double) (n - 1)) / std::sqrt(den);
  double out = 0.0; rv_norm(0, 1, &q, 1, &out, cx);
  return out;
}
static void rv_finite(int64_t n, const double* x, std::vector<double>& y) {
  y.clear(); y.reserve((size_t) n);
  for (int64_t i = 0; i < n; ++i) if (std::isfinite(x[i])) y.push_back(x[i]);
}

// Kennzahl je Spalte (.of_col_metric): R n x N, metric 0 sharpe, 1 sortino, 2 geometric, 3 mean über pbo_metric
// (geometric mit c1 = 0, also expm1(sl / n) wie .of_metric); Summen nur für die gewählte Kennzahl (wie die verzögerte
// Auswertung in R). out N; *nlt = Zahl der Werte, für die log1p NaN ergibt (Warnung "NaNs produced"; nur geometric);
// *nna = Zahl der Spalten, deren Varianzterm NA (nicht NaN) ist (sharpe, sortino: dort gibt R's ifelse logisches NA,
// wenn es alle Spalten sind).
static void rv_col_metric(int64_t n, int64_t N, const double* R, int metric, double* out, int64_t* nlt, int64_t* nna) {
  std::vector<double> s1((size_t) N), a((size_t) N), b((size_t) N), W((size_t) (n * N)), cm((size_t) N);
  sl_r_colsums(n, N, R, 0, 0, s1.data());
  *nlt = 0; *nna = 0;
  const double dn = (double) n;
  switch (metric) {
    case 0: {
      sl_r_colsums(n, N, R, 0, 1, cm.data());
      std::vector<double> C((size_t) (n * N));
      for (int64_t j = 0; j < N; ++j)
        for (int64_t i = 0; i < n; ++i) {
          const double x = R[i + n * j], y = x - cm[(size_t) j];
          C[(size_t) (i + n * j)] = y; W[(size_t) (i + n * j)] = y * y;
        }
      sl_r_colsums(n, N, W.data(), 0, 0, a.data());
      sl_r_colsums(n, N, C.data(), 0, 0, b.data());
      for (int64_t j = 0; j < N; ++j) {
        out[j] = pbo_metric(dn, s1[(size_t) j], a[(size_t) j], 0.0, 0.0, b[(size_t) j], 0);
        if (std::isnan((a[(size_t) j] - b[(size_t) j] * b[(size_t) j] / dn) / (dn - 1))) (*nna)++;
      }
      break;
    }
    case 1:
      for (int64_t k = 0; k < n * N; ++k) { const double y = rv_pmin(0.0, R[k]); W[(size_t) k] = y * y; }
      sl_r_colsums(n, N, W.data(), 0, 0, a.data());
      for (int64_t j = 0; j < N; ++j) {
        out[j] = pbo_metric(dn, s1[(size_t) j], 0.0, a[(size_t) j], 0.0, 0.0, 1);
        if (std::isnan(a[(size_t) j] / dn)) (*nna)++;
      }
      break;
    case 2:
      sl_r_math1(SL_R_LOG1P, n * N, R, W.data());
      for (int64_t k = 0; k < n * N; ++k) if (W[(size_t) k] != W[(size_t) k] && R[k] == R[k]) (*nlt)++;
      sl_r_colsums(n, N, W.data(), 0, 0, a.data());
      for (int64_t j = 0; j < N; ++j) out[j] = pbo_metric(dn, s1[(size_t) j], 0.0, 0.0, a[(size_t) j], 0.0, 2);
      break;
    default:
      for (int64_t j = 0; j < N; ++j) out[j] = pbo_metric(dn, s1[(size_t) j], 0.0, 0.0, 0.0, 0.0, 3);
  }
}

// .of_rho_linear: C = R - colMeans(R), Z = C / sqrt(colSums(C C)), u = rowSums(Z), (sum(u u) - N) / (N (N - 1))
static double rv_rho_linear(int64_t n, int64_t N, const double* R) {
  std::vector<double> cm((size_t) N), C((size_t) (n * N)), W((size_t) (n * N)), cc((size_t) N), u((size_t) n);
  sl_r_colsums(n, N, R, 0, 1, cm.data());
  for (int64_t j = 0; j < N; ++j)
    for (int64_t i = 0; i < n; ++i) {
      const double x = R[i + n * j], y = x - cm[(size_t) j];
      C[(size_t) (i + n * j)] = y; W[(size_t) (i + n * j)] = y * y;
    }
  sl_r_colsums(n, N, W.data(), 0, 0, cc.data());
  for (int64_t j = 0; j < N; ++j) {
    const double q = std::sqrt(cc[(size_t) j]);
    for (int64_t i = 0; i < n; ++i) { const double x = C[(size_t) (i + n * j)]; W[(size_t) (i + n * j)] = x / q; }
  }
  sl_r_rowsums(n, N, W.data(), 0, 0, u.data());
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
  if (sl_r_order(lp, 1, p, &dec, 1, o.data(), &no) != 0 || no != lp) return false;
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

// Rechenteil von sharpe_deflated. R n x N (nach .of_drop_flat), jid 1-basiert oder 0 (which.max), ntr NaN = ohne
// n_trials, eff 0/1, rho_lin 0/1 (linear nur bei endlichem R), bailey 0/1. vsr (seit 1.6.7): Varianz der Sharpe Ratios
// der Versuche p. a. (NaN = aus den Spalten); ersatz 1 (seit 1.6.7): bei einer Spalte und mehr als einem Versuch ohne
// vsr die Ersatzvarianz 1 / (T - 1) je Periode (T = endliche Renditen der Spalte; Varianz der geschaetzten Sharpe Ratio
// ohne Koennen), sonst 0 wie bis 1.6.6. out 11: j, sharpe, sr0, psr, dsr, n_trials, n_eff, rho, var_sr, Merker sd0 (cor:
// Standardabweichung null), "eine Spalte, aber mehrere Versuche": T (sonst 0; die Sprache warnt ohne vsr).
static void rv_dsr(int64_t n, int64_t N, const double* R, int64_t jid, double ntr, bool eff, bool rho_lin, bool bailey,
                   double ppy, double vsr, int ersatz, double* out, sl_ctx* cx) {
  std::vector<double> sr((size_t) N); int64_t nlt = 0, nna = 0;
  rv_col_metric(n, N, R, 0, sr.data(), &nlt, &nna);
  int64_t j = jid;
  if (j < 1) {
    j = 0; double mx = 0.0;
    for (int64_t k = 0; k < N; ++k) if (sr[(size_t) k] == sr[(size_t) k] && (j == 0 || sr[(size_t) k] > mx)) { mx = sr[(size_t) k]; j = k + 1; }
  }
  double rho = 1.0, sd0 = 0.0;
  if (N > 1) {
    bool fin = true;
    for (int64_t k = 0; k < n * N && fin; ++k) fin = std::isfinite(R[k]);
    if (rho_lin && fin) rho = rv_rho_linear(n, N, R);
    else {
      std::vector<double> Cm((size_t) (N * N)), up; int z = 0;
      sl_ctx t; sl_ctx_init(&t);
      if (sl_r_cov(&t, n, N, R, N, nullptr, 4, 0, 1, Cm.data(), &z) != SL_OK) { for (int k = 0; k < 11; ++k) out[k] = SIMLEV_NA; return; }
      sd0 = z ? 1.0 : 0.0;
      for (int64_t c = 1; c < N; ++c) for (int64_t r = 0; r < c; ++r) { const double x = Cm[(size_t) (r + N * c)]; if (x == x) up.push_back(x); }
      rho = sl_r_mean((int64_t) up.size(), up.data());
    }
  }
  const double dN = (double) N, mr = rho != rho ? rho : (rho > 0 ? rho : 0.0);
  const double a = 1 - mr, b = a * dN, c = rho + b;
  double neff = c != c ? c : (c > 1 ? c : 1.0);
  if (rho < 0) neff = dN;
  const double Nt = ntr == ntr ? ntr : (eff ? neff : dN);
  std::vector<double> rf;
  if (j >= 1) rv_finite(n, R + n * (j - 1), rf);
  double v = N > 1 ? rv_var(N, sr.data()) : 0.0;
  if (vsr == vsr) v = vsr / ppy;
  else if (ersatz && N <= 1 && Nt > 1 && rf.size() > 1) v = 1 / ((double) rf.size() - 1);
  double sr0 = 0.0;
  if (Nt > 1 && v > 0) {
    double e;
    if (!bailey) e = exp_max_normal(Nt);
    else {
      const double g = 0.5772156649, p1 = 1 - 1 / Nt, p2 = 1 - 1 / (Nt * sl_exp(1.0));
      double q1 = 0.0, q2 = 0.0;
      rv_norm(1, 1, &p1, 1, &q1, cx); rv_norm(1, 1, &p2, 1, &q2, cx);
      e = (1 - g) * q1 + g * q2;
    }
    sr0 = std::sqrt(v) * e;
  }
  const double sq = std::sqrt(ppy);
  out[0] = (double) j;
  out[1] = j >= 1 ? sr[(size_t) (j - 1)] * sq : SIMLEV_NA;
  out[2] = sr0 * sq;
  if (j >= 1) {
    out[3] = rv_psr((int64_t) rf.size(), rf.data(), 0.0, ppy, cx);
    out[4] = rv_psr((int64_t) rf.size(), rf.data(), sr0 * sq, ppy, cx);
  } else out[3] = out[4] = SIMLEV_NA;
  out[5] = Nt; out[6] = neff; out[7] = rho; out[8] = vsr == vsr ? vsr : v * ppy; out[9] = sd0;
  out[10] = (N <= 1 && Nt > 1) ? (double) rf.size() : 0.0;
}

// Rechenteil von sharpe_haircut: sr k Sharpe Ratios je Periode, Tn Beobachtungen, M Tests, normal 0/1. out k x 13
// spaltenweise: sharpe, t, p, je Verfahren (bonferroni, holm, BY) p, sharpe, haircut; Spalte 13 die Zeilenfolge
// order(-sharpe) (1-basiert). Unter p < 1e-290 im Log-Maßstab (tail_logp, tail_logp_inv) wie bis 1.6.6.
static bool rv_haircut(int64_t k, const double* sr, double Tn, double ppy, double M, bool normal, double* out, sl_ctx* cx) {
  const double nu = normal ? INFINITY : Tn - 1, sT = std::sqrt(Tn), sp = std::sqrt(ppy), l2 = sl_log(2.0);
  double* sh = out; double* tt = out + k; double* pp = out + 2 * k;
  std::vector<double> a((size_t) k), lp((size_t) k), pa((size_t) k), q((size_t) k), lpa((size_t) k);
  for (int64_t i = 0; i < k; ++i) { tt[i] = sr[i] * sT; a[(size_t) i] = -std::fabs(tt[i]); }
  if (normal) rv_norm(0, k, a.data(), 1, pp, cx); else rv_t(0, k, a.data(), nu, 1, pp, cx);
  bool low = false;
  for (int64_t i = 0; i < k; ++i) {
    pp[i] = 2 * pp[i];
    sh[i] = sr[i] * sp;
    lp[(size_t) i] = sl_r_log1(pp[i]);
    if (pp[i] < HAIRCUT_P_MIN) { low = true; lp[(size_t) i] = l2 + (std::fabs(tt[i]) > 0 ? tail_logp(std::fabs(tt[i]), nu, nullptr) : SIMLEV_NA); }
  }
  for (int m = 1; m <= 3; ++m) {
    double* po = out + (3 * m) * k; double* so = po + k; double* ho = so + k;
    if (!rv_p_adjust(k, pp, M, m, false, pa.data())) return false;
    for (int64_t i = 0; i < k; ++i) q[(size_t) i] = rv_pmin(1.0, pa[(size_t) i]) / 2;
    if (normal) rv_norm(1, k, q.data(), 0, so, cx); else rv_t(1, k, q.data(), nu, 0, so, cx);
    for (int64_t i = 0; i < k; ++i) so[i] = rv_sign(sr[i]) * so[i] / sT * sp;
    if (low) {
      if (!rv_p_adjust(k, lp.data(), M, m, true, lpa.data())) return false;
      for (int64_t i = 0; i < k; ++i)
        if (pp[i] < HAIRCUT_P_MIN) so[i] = rv_sign(sr[i]) * tail_logp_inv(lpa[(size_t) i] - l2, nu) / sT * sp;
    }
    for (int64_t i = 0; i < k; ++i) {
      po[i] = pa[(size_t) i];
      ho[i] = sh[i] != sh[i] ? SIMLEV_NA : (sh[i] != 0 ? 1 - so[i] / sh[i] : SIMLEV_NA);
    }
  }
  for (int64_t i = 0; i < k; ++i) a[(size_t) i] = -sh[i];
  std::vector<int64_t> o((size_t) k); int64_t no = 0; const int dec = 0;
  if (sl_r_order(k, 1, a.data(), &dec, 1, o.data(), &no) != 0 || no != k) return false;
  for (int64_t i = 0; i < k; ++i) out[12 * k + i] = (double) o[(size_t) i];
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
  sl_r_colsums(T, k, Y, 0, 1, cm.data());
  for (int64_t j = 0; j < k; ++j)
    for (int64_t i = 0; i < T; ++i) { const double x = Y[i + T * j]; Yc[(size_t) (i + T * j)] = x - cm[(size_t) j]; }
  sl_crossprod((int) T, (int) k, (int) k, Yc.data(), Yc.data(), out);
  const double dT = (double) T;
  for (int64_t i = 0; i < k * k; ++i) out[i] = out[i] / dT;
  for (int64_t l = 1; l <= nl; ++l) {
    const int64_t m = T - l;
    A.assign((size_t) (m * k), 0.0); B.assign((size_t) (m * k), 0.0);
    for (int64_t j = 0; j < k; ++j)
      for (int64_t i = 0; i < m; ++i) { A[(size_t) (i + m * j)] = Yc[(size_t) (l + i + T * j)]; B[(size_t) (i + m * j)] = Yc[(size_t) (i + T * j)]; }
    sl_crossprod((int) m, (int) k, (int) k, A.data(), B.data(), G.data());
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
// Seit 1.6.7: Skalierung der Quantilsregression (.qr_scale, .qr_unscale) und die Bootstrap-Schleifen von sharpe_test,
// overfit_reality_check und tail_regression (bis 1.6.6 rechnete jede Sprache sie selbst, mit einem Kernaufruf je
// Wiederholung). Rechenfolge und Bausteine wie die R-Ruempfe von 1.6.6 (sl_r_mean, sl_r_sum, rv_sd = .sl_sd,
// sl_r_quantile Typ 7, sl_matmul, R's round ueber sl_r_fround); fehlende Werte nach IEEE
// (ein Zustand). Gezogen wird nur aus dem uebergebenen Strom, je Wiederholung genau eine Ziehung (auch wenn die Stichprobe
// entartet ist); die Huellen rechnen auf einer Kopie des Zustands und schreiben ihn nur bei Erfolg zurueck.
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
// mean(<logisch>) mit cnt wahren von n Werten (ganzzahlige Summe genau, / n in double; wie sl_r_mean_int)
static inline double rv_mean_cnt(int64_t cnt, int64_t n) { return (double) cnt / (double) n; }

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

// Standard-Blocklaenge der Bootstraps von sharpe_test und overfit_reality_check: max(2, round(T^(1/3)))
static inline double boot_block_std(int64_t T) {
  const double b = sl_r_fround(sl_r_pow1((double) T, 1.0 / 3.0), 0.0);
  return BOOT_BLOCK_MIN > b ? BOOT_BLOCK_MIN : b;
}
// Reihe ohne Schwankung: regel 0 sd == 0 (bis zur Korrekturstufe), 1 sd <= SL_SD_FLACH
static inline bool st_flach(double sd, int regel) { return regel == 0 ? sd == 0 : sd <= SL_SD_FLACH; }

// Proportionale Reihen (seit 1.6.7): rb = c ra mit c = sd(rb) / sd(ra) > 0 bis auf die Rundung, d. h. an jeder Stelle
// |rb - c ra| <= SHARPE_PROP_REL max(|rb|, |c ra|) (rein relativ: Nullen nur gegen Nullen). Die Sharpe Ratios sind dann
// gleich; der Test ist entartet (Standardfehler 0 bis auf die Rundung).
static constexpr auto SHARPE_PROP_REL = 1e-12;
static inline bool sharpe_prop(int64_t T, const double* ra, const double* rb, double c) {
  if (!(c > 0) || !std::isfinite(c)) return false;
  for (int64_t i = 0; i < T; ++i) {
    const double a = c * ra[i];
    if (!(std::fabs(rb[i] - a) <= SHARPE_PROP_REL * std::fmax(std::fabs(rb[i]), std::fabs(a)))) return false;
  }
  return true;
}

// sharpe_test bis vor die Ziehungen. ra, rb T endliche Renditen (T >= 10 prueft die Sprache). ppy NaN: aus den nd
// gemeinsamen Perioden-Enddaten day (aufsteigend) ueber sl_kal_ppy, Regel 0 (Zahl - 1) / Spanne in Jahren. method 0 hac,
// 1 bootstrap; stud 0/1 (studentisiert, nur bootstrap); kern 1 bartlett, 2 qs; prew 0/1; block NaN = Standard (nur
// bootstrap). regel: Reihe ohne Schwankung (st_flach); ident 0: identische Reihen = elementweise gleich; ident 1 (seit
// 1.6.7): dazu proportionale Reihen rb = c ra mit c > 0 (sharpe_prop) wie identische (p = 1, Differenz 0). out 9:
// sharpe_x, sharpe_y, difference, se, z, p_value, ci_low, ci_high, n (vollstaendig, wenn *fertig: HAC, identische oder
// proportionale Reihen); aux 4: d0, se, z, ppy fuer sharpe_boot; *block_out.
// *code: erster Abbruch in der Reihenfolge von 1.6.6 (0 keiner, 1 Varianz 0 in x, 2 in y, 3 Prewhitening, 4 Bandbreite,
// 5 block > T, 6 weniger als vier Bloecke); *flags Bit 0 identische Reihen, Bit 1 negativer Radikand im Standardfehler
// (R warnt dort "NaNs produced"), Bit 2 proportionale, nicht identische Reihen (die Sprache gibt einen Hinweis). false bei
// ungueltigen Argumenten.
static bool sharpe_delta(int64_t T, const double* ra, const double* rb, int64_t nd, const double* day, double ppy,
                         int method, int stud, int kern, int prew, double block, int regel, int ident, double* out,
                         double* aux, double* block_out, int* fertig, int* code, int* flags, sl_ctx* cx) {
  if (T < 2 || nd < 0 || method < 0 || method > 1 || (kern != 1 && kern != 2) || regel < 0 || regel > 1 || ident < 0 ||
      ident > 1)
    return false;
  for (int i = 0; i < 9; ++i) out[i] = SIMLEV_NA;
  for (int i = 0; i < 4; ++i) aux[i] = SIMLEV_NA;
  *fertig = 0; *code = 0; *flags = 0; *block_out = block;
  if (ppy != ppy) {
    sl_ctx t; sl_ctx_init(&t);
    if (sl_kal_ppy(&t, nd, day, nullptr, 0, &ppy) != SL_OK) return false;
  }
  const double sda = rv_sd(T, ra);
  if (st_flach(sda, regel)) { *code = 1; return true; }
  const double sdb = rv_sd(T, rb);
  if (st_flach(sdb, regel)) { *code = 2; return true; }
  const double mua = sl_r_mean(T, ra), mub = sl_r_mean(T, rb), sra = mua / sda, srb = mub / sdb, d0 = sra - srb;
  const double k = std::sqrt(ppy);
  bool same = true;
  for (int64_t i = 0; i < T && same; ++i) same = ra[i] == rb[i];
  const bool prop = !same && ident == 1 && sharpe_prop(T, ra, rb, sdb / sda);
  if (same || prop) {                                          // identische (proportionale) Reihen: kein Unterschied
    const double o[9] = {sra * k, srb * k, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, (double) T};
    std::copy(o, o + 9, out);
    *flags |= same ? 1 : 4; *fertig = 1;
    return true;
  }
  double se = SIMLEV_NA, z = SIMLEV_NA, p = SIMLEV_NA, lo = SIMLEV_NA, hi = SIMLEV_NA;
  if (method == 0 || stud) {
    std::vector<double> w((size_t) T), Y((size_t) (4 * T));
    for (int64_t i = 0; i < T; ++i) w[(size_t) i] = ra[i] * ra[i];
    const double ga = sl_r_mean(T, w.data());
    for (int64_t i = 0; i < T; ++i) w[(size_t) i] = rb[i] * rb[i];
    const double gb = sl_r_mean(T, w.data());
    for (int64_t i = 0; i < T; ++i) { const double d = ra[i] - mua; w[(size_t) i] = d * d; }
    const double va = sl_r_mean(T, w.data());
    for (int64_t i = 0; i < T; ++i) { const double d = rb[i] - mub; w[(size_t) i] = d * d; }
    const double vb = sl_r_mean(T, w.data());
    const double pa = sl_r_pow1(va, 1.5), pb = sl_r_pow1(vb, 1.5);
    const double grad[4] = {ga / pa, -gb / pb, -0.5 * mua / pa, 0.5 * mub / pb};
    for (int64_t i = 0; i < T; ++i) {
      Y[(size_t) i] = ra[i]; Y[(size_t) (T + i)] = rb[i]; Y[(size_t) (2 * T + i)] = ra[i] * ra[i];
      Y[(size_t) (3 * T + i)] = rb[i] * rb[i];
    }
    double Psi[18];
    if (kern == 1 && !prew) { int oob = 0; rv_nw_cov(T, 4, Y.data(), std::numeric_limits<double>::quiet_NaN(), Psi, &oob); }
    else {
      lw_hac(T, 4, Y.data(), kern, prew != 0, Psi);
      if (Psi[16] == 1) { *code = 3; return true; }
      if (Psi[16] == 2) { *code = 4; return true; }
    }
    double t1[4], q = 0.0;
    sl_matmul(1, 4, 4, grad, Psi, t1);
    sl_matmul(1, 4, 1, t1, grad, &q);
    const double qt = q / (double) T;
    if (qt < 0) *flags |= 2;
    se = std::sqrt(qt);
    z = d0 / se;
    double az = -std::fabs(z), pz = 0.0, qq = 0.0;
    const double c975 = 0.975;
    rv_norm(0, 1, &az, 1, &pz, cx);
    p = 2 * pz;
    rv_norm(1, 1, &c975, 1, &qq, cx);
    const double e1 = (-1 * qq) * se, e2 = (1 * qq) * se;
    lo = d0 + e1; hi = d0 + e2;
    if (method == 0) {
      const double o[9] = {sra * k, srb * k, d0 * k, se * k, z, p, lo * k, hi * k, (double) T};
      std::copy(o, o + 9, out);
      *fertig = 1;
      return true;
    }
  }
  if (block != block) block = boot_block_std(T);
  *block_out = block;
  if (block > (double) T) { *code = 5; return true; }
  if (stud && 4 * block > (double) T) { *code = 6; return true; }
  aux[0] = d0; aux[1] = se; aux[2] = z; aux[3] = ppy;
  return true;
}

// sharpe_test: die B Wiederholungen nach sharpe_delta (aux = d0, se, z, ppy von dort). stud: zirkulaerer
// Block-Bootstrap sl_boot_idx_block(T, T, block, 1) mit der Statistik lw_boot_stat (Ledoit & Wolf 2008, Gl. 7-9);
// sonst stationaerer Bootstrap sl_boot_idx_stationary(T, T, block) mit der Differenz der Sharpe Ratios. Stichproben
// ohne Schwankung zaehlen in *n_bad (dann out nicht gesetzt; die Sprache meldet b2.st_var0). out 9 wie sharpe_delta.
static bool sharpe_boot(int64_t T, const double* ra, const double* rb, int stud, double block, int64_t B,
                        const double* aux, int regel, sl_rng* rs, double* out, int64_t* n_bad, sl_ctx* cx) {
  if (T < 2 || B < 0 || !(block >= 1) || T > INT_MAX || regel < 0 || regel > 1) return false;
  for (int i = 0; i < 9; ++i) out[i] = SIMLEV_NA;
  const double d0 = aux[0], se_h = aux[1], z_h = aux[2], ppy = aux[3], k = std::sqrt(ppy);
  std::vector<double> st((size_t) B), x((size_t) (2 * T));
  std::vector<int32_t> idx((size_t) T);
  int64_t nbad = 0;
  double se, z, p, lo, hi;
  if (stud) {
    const int64_t b = (int64_t) block;
    double o[2];
    std::copy(ra, ra + T, x.begin()); std::copy(rb, rb + T, x.begin() + T);
    lw_boot_stat(T, x.data(), b, o);
    const double dk = o[0];
    for (int64_t i = 0; i < B; ++i) {
      SIMLEV_CHECK_INTERRUPT();
      if (sl_boot_idx_block(cx, rs, (int) T, (int) T, (int) block, 1, idx.data()) != SL_OK) return false;
      for (int64_t j = 0; j < T; ++j) { x[(size_t) j] = ra[idx[(size_t) j] - 1]; x[(size_t) (T + j)] = rb[idx[(size_t) j] - 1]; }
      lw_boot_stat(T, x.data(), b, o);
      bool bad = o[0] != o[0] || !(o[1] > 0);
      if (!bad && regel == 1) bad = st_flach(rv_sd(T, x.data()), 1) || st_flach(rv_sd(T, x.data() + T), 1);
      if (bad) { st[(size_t) i] = SIMLEV_NA; ++nbad; } else st[(size_t) i] = std::fabs(o[0] - dk) / o[1];
    }
    *n_bad = nbad;
    if (nbad) return true;
    const double thr = std::fabs(dk) / se_h;
    int64_t cnt = 0;
    for (int64_t i = 0; i < B; ++i) cnt += st[(size_t) i] >= thr;
    p = thr != thr ? SIMLEV_NA : (double) (cnt + 1) / (double) (B + 1);
    double q95 = SIMLEV_NA;
    const double pr = 0.95;
    if (B > 0 && sl_r_quantile(B, st.data(), 1, &pr, 7, &q95) != SL_OK) return false;
    const double e1 = (-1 * q95) * se_h, e2 = (1 * q95) * se_h;
    se = se_h; z = z_h;
    lo = d0 + e1; hi = d0 + e2;
  } else {
    double* a = x.data(); double* c = x.data() + T;
    for (int64_t i = 0; i < B; ++i) {
      SIMLEV_CHECK_INTERRUPT();
      if (sl_boot_idx_stationary(cx, rs, (int) T, (int) T, block, idx.data()) != SL_OK) return false;
      for (int64_t j = 0; j < T; ++j) { a[j] = ra[idx[(size_t) j] - 1]; c[j] = rb[idx[(size_t) j] - 1]; }
      const double sa = rv_sd(T, a), sc = rv_sd(T, c);
      if (st_flach(sa, regel) || st_flach(sc, regel)) { st[(size_t) i] = SIMLEV_NA; ++nbad; }
      else st[(size_t) i] = sl_r_mean(T, a) / sa - sl_r_mean(T, c) / sc;
    }
    *n_bad = nbad;
    if (nbad) return true;
    se = rv_sd(B, st.data());
    z = d0 / se;
    int64_t cnt = 0;
    for (int64_t i = 0; i < B; ++i) cnt += std::fabs(st[(size_t) i] - d0) >= std::fabs(d0);
    p = rv_mean_cnt(cnt, B);
    double ci[2] = {SIMLEV_NA, SIMLEV_NA};
    const double pr[2] = {0.025, 0.975};
    if (B > 0 && sl_r_quantile(B, st.data(), 2, pr, 7, ci) != SL_OK) return false;
    lo = ci[0]; hi = ci[1];
  }
  const double sra = sl_r_mean(T, ra) / rv_sd(T, ra), srb = sl_r_mean(T, rb) / rv_sd(T, rb);
  const double o[9] = {sra * k, srb * k, d0 * k, se * k, z, p, lo * k, hi * k, (double) T};
  std::copy(o, o + 9, out);
  return true;
}

// overfit_reality_check: R T x K Renditen der Kandidaten (K >= 1), b T Vergleichsreihe (D = R - b spaltenweise; beide
// von der Sprache geprueft), block NaN = Standard. Je Wiederholung eine Ziehung sl_boot_idx_stationary(T, T, block) und
// colMeans der gezogenen Zeilen (sl_r_colsums_idx); die Statistiken je Wiederholung sofort (keine B x K-Matrix).
// fbar K (colMeans(D)); out 4: p_rc, p_spa, p_spa_lower, p_spa_upper; *best erstes Maximum von fbar (1..K, 0 = keins).
static bool reality_check(int64_t T, int64_t K, const double* R, const double* b, double block, int64_t B, sl_rng* rs,
                          double* fbar, double* out, int32_t* best, double* block_out, sl_ctx* cx) {
  if (T < 1 || K < 1 || B < 0 || T > INT_MAX) return false;
  if (block != block) block = boot_block_std(T);
  if (!(block >= 1) || !std::isfinite(block)) return false;
  *block_out = block;
  std::vector<double> D((size_t) (T * K)), kv((size_t) K), om((size_t) K), a((size_t) K), thr((size_t) K),
      g1((size_t) K), g2((size_t) K), F((size_t) K), row((size_t) (K + 1));
  for (int64_t j = 0; j < K; ++j)
    for (int64_t i = 0; i < T; ++i) { const double x = R[i + T * j]; D[(size_t) (i + T * j)] = x - b[i]; }
  sl_r_colsums(T, K, D.data(), 0, 1, fbar);
  spa_kernel_var(T, K, D.data(), block, kv.data());
  const double dT = (double) T, sT = std::sqrt(dT), L2 = sl_log(sl_log(dT));
  for (int64_t j = 0; j < K; ++j) {
    const double v = std::sqrt(kv[(size_t) j] / dT);
    om[(size_t) j] = (v != v ? v : (RC_OMEGA_MIN > v ? RC_OMEGA_MIN : v)) * sT;
  }
  for (int64_t j = 0; j < K; ++j) a[(size_t) j] = sT * fbar[j];
  const double V = rv_rmax(K, a.data());
  for (int64_t j = 0; j < K; ++j) a[(size_t) j] = (sT * fbar[j]) / om[(size_t) j];
  double Tspa = rv_rmax(K, a.data());
  if (Tspa == Tspa && 0.0 > Tspa) Tspa = 0.0;
  for (int64_t j = 0; j < K; ++j) {
    const double o = om[(size_t) j], f = fbar[j];
    thr[(size_t) j] = -std::sqrt(o * o / dT * 2 * L2);
    if (f != f || thr[(size_t) j] != thr[(size_t) j]) g1[(size_t) j] = f * SIMLEV_NA;
    else g1[(size_t) j] = f * (f >= thr[(size_t) j] ? 1.0 : 0.0);
    g2[(size_t) j] = f != f ? f : (0.0 > f ? 0.0 : f);
  }
  const double* gs[3] = {g1.data(), g2.data(), fbar};
  int64_t cnt[4] = {0, 0, 0, 0};
  bool na[4] = {false, false, false, false};
  std::vector<int32_t> idx((size_t) T);
  std::vector<int64_t> id64((size_t) T);
  for (int64_t r = 0; r < B; ++r) {
    SIMLEV_CHECK_INTERRUPT();
    if (sl_boot_idx_stationary(cx, rs, (int) T, (int) T, block, idx.data()) != SL_OK) return false;
    for (int64_t i = 0; i < T; ++i) id64[(size_t) i] = idx[(size_t) i];
    if (sl_r_colsums_idx(T, K, D.data(), 1, T, T, id64.data(), 1, 0, 1, F.data()) != SL_OK) return false;
    for (int64_t j = 0; j < K; ++j) {
      const double f = F[(size_t) j], d = f - fbar[j];
      row[(size_t) j] = sT * d;
    }
    const double vb = rv_rmax(K, row.data());
    if (vb != vb || V != V) na[0] = true; else cnt[0] += vb >= V;
    for (int s = 0; s < 3; ++s) {
      for (int64_t j = 0; j < K; ++j) {
        const double f = F[(size_t) j], g = gs[s][j], zz = f - g, y = sT * zz, o = om[(size_t) j];
        row[(size_t) j] = y / o;
      }
      row[(size_t) K] = 0.0;
      const double ts = rv_rmax(K + 1, row.data());
      if (ts != ts || Tspa != Tspa) na[s + 1] = true; else cnt[s + 1] += ts >= Tspa;
    }
  }
  for (int s = 0; s < 4; ++s) out[s] = na[s] ? SIMLEV_NA : rv_mean_cnt(cnt[s], B);
  int32_t bi = 0; double bv = 0.0;
  for (int64_t j = 0; j < K; ++j) if (fbar[j] == fbar[j] && (bi == 0 || fbar[j] > bv)) { bi = (int32_t) (j + 1); bv = fbar[j]; }
  *best = bi;
  return true;
}

// tail_regression, Bootstrap der Koeffizienten: y n, X1 n x p (erste Spalte die Konstante), tau nq, est p x nq
// (Punktschaetzung in Originalskala). Skalierung wie .qr_scale(X1, TRUE), Startwerte g0 = est in der Skala von Z1. Je
// Wiederholung eine Ziehung sl_boot_idx_stationary(n, n, block), je Quantil quantile_reg_p(yb, Z1[idx, ], tau, g0,
// max(sd(yb), 1e-12), 1e-10, 2000) und Rueckrechnung (.qr_unscale); scheitert ein Quantil, ist die ganze Wiederholung NA.
// *n_failed: Wiederholungen mit NA/NaN. se, lo, hi p x nq: sd, Quantil 0.05 und 0.95 je Zelle ohne NA/NaN (wie
// na.rm = TRUE). Allgemein gehalten (auch fuer weitere Quantilsregressionen mit Bootstrap).
static bool tail_reg_boot(int64_t n, int64_t p, const double* y, const double* X1, int64_t nq, const double* tau,
                          const double* est, double block, int64_t B, sl_rng* rs, double* se, double* lo, double* hi,
                          int64_t* n_failed, sl_ctx* cx) {
  if (n < 1 || p < 1 || nq < 1 || B < 0 || !(block > 0) || n > INT_MAX || p > INT_MAX) return false;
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
    if (sl_boot_idx_stationary(cx, rs, (int) n, (int) n, block, idx.data()) != SL_OK) return false;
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
      if (quantile_reg_p((int) n, (int) p, yb.data(), Xb.data(), tau[k], g0.data() + p * k, sc, QREG_FIT_TOL, QREG_FIT_IT_MAX, beta.data(),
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

// ---------------------------------------------------------------------------
// Seit 1.6.7: Portfolio-Kennzahlen der Sprachen (research_vec ops 26–30 und 41; bis 1.6.6 rechnete jede Sprache sie
// selbst: R optimize.R .cvar_hist, .cdar_hist, .opt_summary, portfolio_risk_contributions, portfolio_cpcv; Python und
// Julia gleichnamig). Rechenfolge des R-Rumpfs von 1.6.6 mit denselben Bausteinen (sl_matmul, sl_r_sum, sl_r_mean,
// sl_r_colsums, sl_r_quantile, sl_r_median, sl_r_order; CVaR/CDaR aus core/slc_num.h); Produkte und Differenzen
// zweier Eingaben nach IEEE (ein Zustand fehlend). Datenabhängige Meldungen kommen als Merker zurück.
// ---------------------------------------------------------------------------

// drop(t(w) %m% S %m% w) wie die Sprachen (zwei sl_matmul)
static double pf_quad(int64_t N, const double* w, const double* S, std::vector<double>& a) {
  double q = 0.0;
  a.resize((size_t) N);
  sl_matmul(1, (int) N, (int) N, w, S, a.data());
  sl_matmul(1, (int) N, 1, a.data(), w, &q);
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
    sl_r_colsums(T, N, R, 0, 1, m.data());
    for (int64_t j = 0; j < N; ++j) m[(size_t) j] = m[(size_t) j] * ppy;
  }
  const double q = pf_quad0(N, w, S, a);
  double mx = q;
  if (q == q && 0.0 > q) mx = 0.0;                                 // max(q, 0) wie R (NaN bleibt)
  double vol = std::sqrt(mx), vq;
  if (!wo) {
    for (int64_t j = 0; j < N; ++j) t[(size_t) j] = w[j] * m[(size_t) j];
    ret = sl_r_sum(N, t.data(), 0);
    sl_matmul((int) T, (int) N, 1, R, w, rp.data());
  }
  if (vol != vol) { out[1] = vol; out[8 + 2 * N] = 2; return; }
  if (vol <= SL_SD_FLACH) { vol = 0.0; vq = SIMLEV_NA; out[8 + 2 * N] = 1; } else { vq = vol; out[8 + 2 * N] = 0; }
  out[1] = vol;
  if (wo) return;
  std::vector<double> Sw((size_t) N);
  sl_matmul((int) N, (int) N, 1, S, w, Sw.data());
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
    sl_matmul((int) N, (int) N, 1, X, w, Sw.data());
    for (int64_t i = 0; i < N; ++i) { mc[i] = Sw[(size_t) i] / tot; rc[i] = w[i] * mc[i]; }
  } else {
    std::vector<double> L((size_t) T), ws((size_t) (2 * T));
    sl_matmul((int) T, (int) N, 1, X, w, L.data());
    for (int64_t i = 0; i < T; ++i) L[(size_t) i] = -L[(size_t) i];
    int code = 0;
    double v = 0.0;
    for (int64_t i = 0; i < T; ++i) if (L[(size_t) i] != L[(size_t) i]) code = 3;
    double p = 1 - alpha;
    const double eps = 100 * 2.220446049250313e-16;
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
    sl_r_colsums(m, N, sub.data(), 0, 1, mc);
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
  if (sl_r_order(M, 1, key.data(), &dec, 1, o.data(), &no) != SL_OK) return false;
  for (int64_t j = 0; j < M; ++j) out[8 * M + j] = (double) o[(size_t) j];
  return true;
}

// ---------------------------------------------------------------------------
// Seit 1.6.7: Hilfsrechnungen des Bootstraps (research_vec ops 31–34, 42; bis 1.6.6 rechnete jede Sprache sie selbst:
// R bootstrap.R, Python und Julia gleichnamig). Rechenfolge des R-Rumpfs von 1.6.6 mit denselben Bausteinen (sl_r_mean,
// sl_r_sum, sl_r_cumsum, sl_r_order, sl_r_quantile, sl_r_pow1); fehlende Werte nach IEEE (ein
// Zustand); Index- und Recycling-Regeln von R bei Eingaben verschiedener Länge.
// ---------------------------------------------------------------------------

// max(a, b) / min(a, b) für Doubles wie R (fehlend, sobald ein Operand fehlt)
static inline double bst_max2(double a, double b) { return simlev_max2(a, b); }
static inline double bst_min2(double a, double b) { return simlev_min2(a, b); }
// pmax(x, c) / pmin(x, c) mit fester Zahl c: NaN bleibt
static inline double bst_pmax(double x, double c) { return x != x ? x : (x > c ? x : c); }
static inline double bst_pmin(double x, double c) { return x != x ? x : (x < c ? x : c); }
// gleiche Werte im Sinn von unique() (fehlende Werte untereinander gleich, 0 == -0)
static inline bool bst_same(double a, double b) {
  if (a == a || b == b) return a == b;
  return true;
}

// .pw_block (Politis, White 2004; Fenster nach Patton, Politis, White 2009): out 2 (stationär, zirkulär)
static void rv_pw_block(int64_t n, const double* x, double* out) {
  out[0] = out[1] = 1.0;
  if (n < PW_N_MIN) return;
  const double dn = (double) n, l10 = sl_log10(dn);
  const double KN = std::max(PW_KN_MIN, std::sqrt(l10));
  const double mmax = std::ceil(std::sqrt(dn)) + KN;
  const double bmax = std::ceil(std::min(3 * std::sqrt(dn), dn / 3));
  const double crit = 2 * std::sqrt(l10 / dn);
  const double m = sl_r_mean(n, x);
  std::vector<double> xc((size_t) n), pr((size_t) n);
  for (int64_t i = 0; i < n; ++i) xc[(size_t) i] = x[i] - m;
  auto acov = [&](int64_t k) {
    for (int64_t i = 0; i < n - k; ++i)
      pr[(size_t) i] = xc[(size_t) i] * xc[(size_t) (i + k)];
    return sl_r_sum(n - k, pr.data(), 0) / dn;
  };
  const double r0 = acov(0);
  if (!std::isfinite(r0) || r0 <= 0) return;
  const int64_t L = (int64_t) std::floor(mmax);
  std::vector<double> A((size_t) L);
  std::vector<char> insig((size_t) L);
  for (int64_t k = 1; k <= L; ++k) {
    A[(size_t) (k - 1)] = acov(k);
    insig[(size_t) (k - 1)] = std::fabs(A[(size_t) (k - 1)] / r0) < crit;
  }
  const int64_t KNi = (int64_t) std::ceil(KN);
  int64_t mhat = 0;
  for (int64_t k = 1; k <= std::max<int64_t>(0, L - KNi + 1) && !mhat; ++k) {
    bool all = true;
    for (int64_t j = k; j < k + KNi; ++j) if (!insig[(size_t) (j - 1)]) { all = false; break; }
    if (all) mhat = k;
  }
  if (!mhat) {
    for (int64_t k = L; k >= 1; --k) if (!insig[(size_t) (k - 1)]) { mhat = k; break; }
    if (!mhat) mhat = 1;
  }
  const double M = std::min(PW_M_FAKTOR * (double) mhat, std::floor(mmax));
  const int64_t Mi = (int64_t) M;
  std::vector<double> t1((size_t) Mi), t2((size_t) Mi);
  for (int64_t k = 1; k <= Mi; ++k) {
    const double t = std::fabs((double) k / M);
    const double lam = t <= PW_KERN_FLACH ? 1.0 : (t <= 1 ? 2 * (1 - t) : 0.0);
    t1[(size_t) (k - 1)] = lam * (double) k * A[(size_t) (k - 1)];
    t2[(size_t) (k - 1)] = lam * A[(size_t) (k - 1)];
  }
  const double G = 2 * sl_r_sum(Mi, t1.data(), 0);
  const double g0 = r0 + 2 * sl_r_sum(Mi, t2.data(), 0);
  if (g0 <= 0) return;
  const double n13 = sl_r_pow1(dn, 1.0 / 3);
  const double b_sb = sl_r_pow1(2 * (G * G) / (2 * (g0 * g0)), 1.0 / 3) * n13;
  const double b_cb = sl_r_pow1(2 * (G * G) / ((4.0 / 3) * (g0 * g0)), 1.0 / 3) * n13;
  out[0] = bst_min2(bst_max2(1.0, b_sb), bmax);
  out[1] = bst_min2(bst_max2(1.0, b_cb), bmax);
}

// bootstrap_block_length: X T x k; je Spalte (endlich = 1: nur endliche Werte) Umformung 0 keine, 1 |v - mean(v)|,
// 2 (v - mean(v))^2, dann .pw_block; out 2 k (je Spalte stationär, zirkulär)
static void rv_block_length(int64_t T, int64_t k, const double* X, int tr, bool endlich, double* out) {
  std::vector<double> v((size_t) T);
  for (int64_t j = 0; j < k; ++j) {
    int64_t m = 0;
    for (int64_t i = 0; i < T; ++i) {
      const double a = X[i + T * j];
      if (!endlich || std::isfinite(a)) v[(size_t) m++] = a;
    }
    if (tr != 0) {
      const double mu = sl_r_mean(m, v.data());
      for (int64_t i = 0; i < m; ++i) {
        const double d = v[(size_t) i] - mu;
        v[(size_t) i] = tr == 1 ? std::fabs(d) : d * d;
      }
    }
    rv_pw_block(m, v.data(), out + 2 * j);
  }
}

// .wquantile(x, w, probs) mit R's Regeln: ok = is.finite(x) & is.finite(w) (Recycling), x[ok], w[ok]; gleiche Gewichte
// -> quantile Typ 7; sonst gewichteter Typ 7 (Akinshin 2023) mit Kish-Stichprobengröße. *code: 0, 1 = Fehler von
// if (!(sw > 0)) (NA), 2 = Fehler von quantile (NA in x); *lw = 1: Warnung der Länge aus is.finite(x) & is.finite(w).
static bool rv_wquantile(int64_t nx, const double* x, int64_t nw, const double* w, int64_t np, const double* p,
                         double* out, int* code, int* lw) {
  *code = 0; *lw = 0;
  for (int64_t i = 0; i < np; ++i) out[i] = SIMLEV_NA;
  if (nx == 0 || nw == 0) return true;
  const int64_t L = std::max(nx, nw);
  if (L % std::min(nx, nw) != 0) *lw = 1;
  std::vector<double> xo, wo;
  for (int64_t i = 0; i < L; ++i) {
    if (!(std::isfinite(x[i % nx]) && std::isfinite(w[i % nw]))) continue;
    xo.push_back(i < nx ? x[i] : SIMLEV_NA);
    wo.push_back(i < nw ? w[i] : SIMLEV_NA);
  }
  const int64_t m = (int64_t) xo.size();
  if (m == 0) return true;
  bool eq = true;
  for (int64_t i = 1; i < m && eq; ++i) eq = bst_same(wo[(size_t) i], wo[0]);
  if (eq) {
    for (int64_t i = 0; i < m; ++i) if (xo[(size_t) i] != xo[(size_t) i]) { *code = 2; return true; }
    return sl_r_quantile(m, xo.data(), np, p, 7, out) == SL_OK;
  }
  const double sw = sl_r_sum(m, wo.data(), 0);
  if (sw != sw) { *code = 1; return true; }
  if (!(sw > 0)) return true;
  std::vector<int64_t> o((size_t) m);
  int64_t no = 0; const int dec = 0;
  if (sl_r_order(m, 1, xo.data(), &dec, 1, o.data(), &no) != 0 || no != m) return false;
  std::vector<double> xs((size_t) m), ws((size_t) m), r((size_t) m), l((size_t) m), sq((size_t) m), t((size_t) m);
  for (int64_t i = 0; i < m; ++i) {
    xs[(size_t) i] = xo[(size_t) (o[(size_t) i] - 1)];
    const double a = wo[(size_t) (o[(size_t) i] - 1)];
    ws[(size_t) i] = a / sw;
    sq[(size_t) i] = ws[(size_t) i] * ws[(size_t) i];
  }
  sl_r_cumsum(m, ws.data(), r.data());
  r[(size_t) (m - 1)] = 1;
  l[0] = 0;
  for (int64_t i = 1; i < m; ++i) l[(size_t) i] = r[(size_t) (i - 1)];
  const double ne = 1 / sl_r_sum(m, sq.data(), 0);
  for (int64_t k = 0; k < np; ++k) {
    const double a = (ne - 1) * p[k] / ne;
    for (int64_t i = 0; i < m; ++i) {
      const double fr = bst_pmin(bst_pmax((r[(size_t) i] - a) * ne, 0), 1);
      const double fl = bst_pmin(bst_pmax((l[(size_t) i] - a) * ne, 0), 1);
      const double d = fr - fl;
      t[(size_t) i] = d * xs[(size_t) i];
    }
    out[k] = sl_r_sum(m, t.data(), 0);
  }
  return true;
}

// gewichteter Anteil, effektive Zahl und Standardfehler aus Gewichten wo und Treffern vo (R: w[ok] * v[ok] mit
// Recycling); out 6: p, neff, se, Zahl ok, 1 = sqrt eines negativen Werts (R: „NaNs produced“), 1 = Warnung der Länge
static void rv_wprob_core(const std::vector<double>& wo, const std::vector<double>& vo, int64_t nok, double* out) {
  const int64_t a = (int64_t) wo.size(), b = (int64_t) vo.size();
  const int64_t L = (a == 0 || b == 0) ? 0 : std::max(a, b);
  std::vector<double> pr((size_t) (L > 0 ? L : 1)), sq((size_t) (a > 0 ? a : 1));
  for (int64_t i = 0; i < L; ++i) {
    const double u = wo[(size_t) (i % a)], v = vo[(size_t) (i % b)];
    pr[(size_t) i] = u * v;
  }
  for (int64_t i = 0; i < a; ++i) sq[(size_t) i] = wo[(size_t) i] * wo[(size_t) i];
  const double num = sl_r_sum(L, pr.data(), 0), den = sl_r_sum(a, wo.data(), 0), s2 = sl_r_sum(a, sq.data(), 0);
  const double p = num / den;
  const double neff = den * den / s2;
  const double q1 = 1 - p, pq = p * q1, q = pq / neff;
  out[0] = p; out[1] = neff;
  out[2] = std::sqrt(q);
  out[3] = (double) nok;
  out[4] = q < 0 ? 1.0 : 0.0;
  out[5] = (L > 0 && L % std::min(a, b) != 0) ? 1.0 : 0.0;
}

// bootstrap_probability: v nv (1, 0, NA), w nw; R: ok = !is.na(v), w[ok] (logischer Index mit Recycling bzw. NA über
// das Ende), v[ok]
static void rv_wprob_v(int64_t nv, const double* v, int64_t nw, const double* w, double* out) {
  std::vector<double> wo, vo;
  int64_t nok = 0;
  for (int64_t i = 0; i < nv; ++i) if (!(v[i] != v[i])) { vo.push_back(v[i]); ++nok; }
  if (nv > 0) {
    const int64_t L = std::max(nv, nw);
    for (int64_t i = 0; i < L; ++i) {
      const double vi = v[i % nv];
      if (vi != vi) continue;
      if (nv >= nw) wo.push_back(i < nw ? w[i] : SIMLEV_NA); else wo.push_back(w[i]);
    }
  }
  rv_wprob_core(wo, vo, nok, out);
}

// Wilson-Intervall (Wilson 1927) zum Anteil p mit der effektiven Zahl n (Kish), Niveau 95 % (z = qnorm(0,975)):
// (p + z^2/(2n) -+ z sqrt(p (1 - p)/n + z^2/(4 n^2))) / (1 + z^2/n); out 2: untere, obere Grenze (n nicht > 0: NA)
static void rv_wilson(double p, double n, double* out) {
  if (!(n > 0) || p != p) { out[0] = out[1] = SIMLEV_NA; return; }
  const double z = sl_qnorm1(WILSON_P_OBEN, 1), z2 = z * z;
  const double den = 1 + z2 / n, mid = p + z2 / (2 * n);
  const double q = p * (1 - p) / n + z2 / (4 * n * n);
  const double h = z * std::sqrt(q > 0 ? q : 0.0);
  const double lo = (mid - h) / den, hi = (mid + h) / den;
  out[0] = lo < 0 ? 0.0 : lo; out[1] = hi > 1 ? 1.0 : hi;
}

// gepaarter Vergleich in summary(): dif = a - b, besser nach richtung (0 dif > 0, 1 dif < 0, 2 neutral: dif > 0), ok = is.finite(dif);
// out 6 wie rv_wprob_core, dahinter .wquantile(dif, w, c(0.05, 0.5, 0.95)) und dessen Code
static bool rv_wprob_paired(int64_t n, const double* a, const double* b, const double* w, int richtung, double* out) {
  std::vector<double> dif((size_t) n), wo, bo;
  int64_t nok = 0;
  for (int64_t i = 0; i < n; ++i) {
    dif[(size_t) i] = a[i] - b[i];
    if (!std::isfinite(dif[(size_t) i])) continue;
    wo.push_back(w[i]);
    bo.push_back(richtung == 1 ? (dif[(size_t) i] < 0 ? 1.0 : 0.0) : (dif[(size_t) i] > 0 ? 1.0 : 0.0));
    ++nok;
  }
  rv_wprob_core(wo, bo, nok, out);
  static const double pr[3] = {0.05, 0.5, 0.95};
  int code = 0, lw = 0;
  if (!rv_wquantile(n, dif.data(), n, w, 3, pr, out + 6, &code, &lw)) return false;
  out[9] = code;
  return true;
}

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

// .calculate_ess: Verfahren 1 raw, 2 wild, 3 reset, 4 garch, 5 gjr_garch, 6 stationary, 7 block, 8 circular, 9 regime,
// 10 evt, 11 tails, 12 ms_garch, 13 ms_ar_garch_m, 14 tvtp_ms_garch, 0 sonst; q np Werte des Parameters (Standard
// der Sprache eingesetzt), d nd Diagonale der Übergangsmatrix (nur regime, mit_trans = 1); max(1, ess) wie R
static double rv_ess(int method, double n, int64_t np, const double* q, int64_t nd, const double* d, bool mit_trans) {
  double r = 1.0;
  switch (method) {
    case 6: case 7: case 8:
      for (int64_t i = 0; i < np; ++i) r = bst_max2(r, n / q[i]);
      return r;
    case 9: {
      double ms = 1;
      if (mit_trans) {
        std::vector<double> v((size_t) (nd > 0 ? nd : 1));
        for (int64_t i = 0; i < nd; ++i) v[(size_t) i] = 1 / bst_pmax(1 - d[i], 1e-6);
        ms = sl_r_mean(nd, v.data());
      }
      for (int64_t i = 0; i < np; ++i) {
        const double km = q[i] * ms;
        r = bst_max2(r, n / km);
      }
      return r;
    }
    case 10: case 11:
      for (int64_t i = 0; i < np; ++i) r = bst_max2(r, n * (1 - 2 * q[i]));
      return r;
    case 12: case 13: case 14:
      for (int64_t i = 0; i < np; ++i) r = bst_max2(r, n / (q[i] * 2));
      return r;
    default:
      return bst_max2(r, n);
  }
}

// ---------------------------------------------------------------------------
// Seit 1.6.7: Rechnungen von Entnahme und Steuer der Sprachen (research_vec ops 36, 37, 40; bis 1.6.6 rechnete jede
// Sprache sie selbst: .tax_rates, result_index und .dashboard_returns ohne twr_index der Engine, .ls_summary)
// ---------------------------------------------------------------------------

// .tax_rates: Satz der Abgeltungsteuer mit Kirchensteuer (100 * 0.25 / (1 + 0.25 k) * (1 + 0.055 + k), von links),
// Prozent -> Anteil, effektiver Satz der Guenstigerpruefung (persoenlicher Satz marginal * ((1 + soli oder 1) + k) gegen
// den Abgeltungsteuersatz; nicht im Tarifweg). church_tax bzw. marginal NaN = nicht angegeben. out 8: tax_rate,
// marginal (NA = nicht angegeben), soli_rate, effective, church_k, soli_factor, personal (NA = nicht gerechnet), Fall
// (0 keine Pruefung, 1 ohne Grenzsteuersatz (Warnung der Sprache), 2 persoenlicher Satz guenstiger, 3 Abgeltungsteuer
// bleibt).
static void rv_tax_rates(double rate, double church_tax, bool gp, double marginal, bool include_soli, double soli_rate,
                         bool tariff_on, double* out) {
  double tax_rate = rate;
  const bool ct = !std::isnan(church_tax) && church_tax > 0;
  if (ct) {
    const double k = church_tax / 100;
    tax_rate = 100 * 0.25 / (1 + 0.25 * k) * (1 + 0.055 + k);
  }
  const double church_k = ct ? church_tax / 100 : 0;
  tax_rate = tax_rate / 100;
  const bool hat_m = !std::isnan(marginal);
  const double m = hat_m ? marginal / 100 : SIMLEV_NA;
  const double so = soli_rate / 100;
  double eff = tax_rate, personal = SIMLEV_NA, fall = 0;
  if (gp && !tariff_on) {
    if (!hat_m) fall = 1;
    else {
      personal = m * ((include_soli ? (1 + so) : 1.0) + church_k);
      if (personal < tax_rate) { eff = personal; fall = 2; } else fall = 3;
    }
  }
  out[0] = tax_rate; out[1] = m; out[2] = so; out[3] = eff; out[4] = church_k; out[5] = include_soli ? (1 + so) : 1.0;
  out[6] = personal; out[7] = fall;
}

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
    if (a > 0) sl_r_rowsums(n, a, F, 0, 0, fl); else for (int64_t i = 0; i < n; ++i) fl[i] = 0.0;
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

// ---------------------------------------------------------------------------
// Seit 1.6.7: Zielplanung und Regimemodell der Sprachen (research_vec ops 43 bis 47 und goal_forward; bis 1.6.6
// rechnete jede Sprache Raster, Vorwaertssimulation, Startwerte, Ordnung der Zustaende und regime_states selbst)
// ---------------------------------------------------------------------------

// planning_goal, Raster und Rangfolge (op 46). regel_oben 0: wmax = 20 max(goal, start), seit 1.6.7 mit den Zahlungen cf
// (h > 0) bei einer Entnahme nach einer Einzahlung (goal_spaete_entnahme) 20 max(goal, start, Summe der Entnahmen)
// (andere Werte vorgesehen, abgelehnt); wmin = max(1e-6, min(positive von goal, start) / 1000); g0 = exp(seq(log wmin, log wmax, length.out =
// n_grid)) ohne Punkte relativ <= 1e-12 neben Ziel (> 0) oder Start, dazu diese, sortiert, eindeutig; risk_rank =
// rank(sd der Spalten von log(pmax(R, 1e-300)), ties "first"). out: wmin, wmax, ng, grid (Platz n_grid + 2), risk_rank (K),
// mit cf (h > 0) dazu 1 = weniger als GOAL_ZEILEN_MIN Szenariozeilen (Hinweis der Huelle).
static bool goal_grid(int64_t S, int64_t K, const double* R, double start, double goal, int64_t n_grid, int regel_oben,
                      double* out, int64_t h = 0, const double* cf = nullptr) {
  if (regel_oben != 0 || n_grid < 2 || S < 1 || K < 1) return false;
  double top = start > goal ? start : goal;
  if (h > 0 && goal_spaete_entnahme(h, cf)) {
    slc_sum d = 0.0;
    for (int64_t t = 0; t < h; ++t) if (cf[t] < 0) d += -cf[t];
    if ((double) d > top) top = (double) d;
  }
  const double wmax = top * 20;
  const double mpos = goal > 0 ? (goal < start ? goal : start) : start;
  const double wmin = mpos / GOAL_WMIN_TEILER > GOAL_WMIN_MIN ? mpos / GOAL_WMIN_TEILER : GOAL_WMIN_MIN;
  std::vector<double> g((std::size_t) n_grid), ex;
  if (goal > 0) ex.push_back(goal);
  ex.push_back(start);
  sl_r_seq_out(sl_log(wmin), sl_log(wmax), n_grid, g.data());
  std::vector<double> pts;
  for (int64_t i = 0; i < n_grid; ++i) {
    const double v = sl_exp(g[(std::size_t) i]);
    bool weg = false;
    for (double e : ex) if (v != e && std::fabs(v - e) <= GOAL_DOPPEL_REL * e) weg = true;
    if (!weg) pts.push_back(v);
  }
  for (double e : ex) pts.push_back(e);
  std::sort(pts.begin(), pts.end());
  pts.erase(std::unique(pts.begin(), pts.end(), [](double a, double b) { return a == b; }), pts.end());
  out[0] = wmin; out[1] = wmax; out[2] = (double) pts.size();
  double* grid = out + 3;
  for (std::size_t i = 0; i < (std::size_t) n_grid + 2; ++i) grid[i] = i < pts.size() ? pts[i] : SIMLEV_NA;
  std::vector<double> lr((std::size_t) S), sd((std::size_t) K);
  for (int64_t j = 0; j < K; ++j) {
    for (int64_t i = 0; i < S; ++i) { const double r = R[i + S * j]; lr[(std::size_t) i] = sl_log(r > GOAL_R_MIN ? r : GOAL_R_MIN); }
    sd[(std::size_t) j] = rv_sd(S, lr.data());
  }
  if (h > 0) out[3 + n_grid + 2 + K] = S < GOAL_ZEILEN_MIN ? 1.0 : 0.0;
  return sl_r_rank(K, sd.data(), 1, out + 3 + n_grid + 2) == 0;
}

// planning_goal, Vorwaertssimulation. Je Periode t: base = W + cf[t], alive = base > 0 und nicht ruiniert, Politik
// policy[t, g] mit g = findInterval(log(max(W, wmin)), log(grid)) auf [1, ng] begrenzt, genau eine Ziehung
// sl_sample(S, n_sim, mit Zuruecklegen), W = alive ? base * R[Ziehung, k] : 0. success = nicht ruiniert und W >= goal.
// kz 3: p_sim (Anteil wie mean einer logischen Folge), se = sqrt(p (1 - p) / n_sim), Toleranz
// 4 sqrt(max(p (1 - p), 1 / n_sim) / n_sim) + 0.01; *warn = |p_dp - p_sim| > Toleranz. policy horizon x ng (NA =
// INT_MIN), choice horizon x n_sim (NA = INT_MIN), success n_sim (0/1, NA = INT_MIN).
static bool goal_forward(int64_t S, int64_t K, const double* R, int64_t ng, const double* grid, int64_t horizon,
                         const double* cf, const int* policy, double start, double goal, double wmin, int64_t n_sim,
                         double p_dp, sl_rng* rs, double* terminal, int* choice, int* success, double* kz, int* warn,
                         sl_ctx* cx) {
  if (S < 1 || K < 1 || ng < 1 || horizon < 0 || n_sim < 1) return false;
  std::vector<double> lg((std::size_t) ng), lx((std::size_t) n_sim), gi((std::size_t) n_sim), base((std::size_t) n_sim);
  std::vector<unsigned char> alive((std::size_t) n_sim), ruined((std::size_t) n_sim, 0);
  std::vector<int32_t> draw((std::size_t) n_sim);
  for (int64_t i = 0; i < ng; ++i) lg[(std::size_t) i] = sl_r_log1(grid[i]);
  double* W = terminal;
  for (int64_t i = 0; i < n_sim; ++i) W[i] = start;
  for (int64_t t = 0; t < horizon; ++t) {
    SIMLEV_CHECK_INTERRUPT();
    for (int64_t i = 0; i < n_sim; ++i) {
      const double b = W[i] + cf[t];
      base[(std::size_t) i] = b;
      const bool a = b > 0 && !ruined[(std::size_t) i];
      alive[(std::size_t) i] = a;
      if (!a) ruined[(std::size_t) i] = 1;
      const double w = (std::isnan(W[i]) || W[i] >= wmin) ? W[i] : wmin;         // pmax(W, wmin)
      lx[(std::size_t) i] = sl_r_log1(w);
    }
    sl_r_findinterval(ng, lg.data(), n_sim, lx.data(), 0, 0, 0, gi.data());
    for (int64_t i = 0; i < n_sim; ++i) {
      const double g = gi[(std::size_t) i];
      int k = INT_MIN;
      if (!std::isnan(g)) {
        int64_t gg = (int64_t) g;
        if (gg > ng) gg = ng;
        if (gg < 1) gg = 1;
        k = policy[t + horizon * (gg - 1)];
      }
      choice[t + horizon * i] = k;
    }
    if (sl_sample(cx, rs, S, n_sim, 1, nullptr, draw.data()) != SL_OK) return false;
    for (int64_t i = 0; i < n_sim; ++i) {
      const int k = choice[t + horizon * i];
      if (!alive[(std::size_t) i]) { W[i] = 0.0; continue; }
      W[i] = k == INT_MIN ? SIMLEV_NA : base[(std::size_t) i] * R[(draw[(std::size_t) i] - 1) + S * (k - 1)];
    }
  }
  int64_t cnt = 0;
  bool na = false;
  for (int64_t i = 0; i < n_sim; ++i) {
    int v;
    if (ruined[(std::size_t) i]) v = 0;
    else if (std::isnan(W[i])) v = INT_MIN;
    else v = W[i] >= goal;
    success[i] = v;
    if (v == INT_MIN) na = true; else cnt += v;
  }
  const double p = na ? SIMLEV_NA : rv_mean_cnt(cnt, n_sim);
  const double nn = (double) n_sim;
  const double q = p * (1 - p);
  kz[0] = p;
  kz[1] = std::sqrt(q / nn);
  const double m = (q > 1 / nn || std::isnan(q)) ? q : 1 / nn;                  // max(p (1 - p), 1 / n_sim)
  kz[2] = 4 * std::sqrt(m / nn) + 0.01;
  *warn = std::fabs(p_dp - p) > kz[2];
  return true;
}

// .hmm_init_cl (art 0: Klassen cl 1..k) bzw. .hmm_init_rank (art 1: Klassen cut(rank(vol), k), vol = sqrt(gleitender
// Mittelwert von rowSums(X^2) ueber win Perioden), fehlende Anfangswerte = Median der uebrigen) (op 47). Je Klasse j
// mu[j, ] = colMeans (Mittelregel; leere Klasse NaN) und S_j = cov (sl_r_cov wie .sl_cov; unter zwei Zeilen NA)
// + ridge; A = 0.1 / max(1, k - 1) ausserhalb, off + (0.9 - off) auf der Diagonale. out: mu (k x d), S (d x d x k),
// A (k x k), Code (1 = keine endliche Schwankung: cut scheitert in der Sprache wie bis 1.6.6).
static bool hmm_init(int64_t T, int64_t d, int64_t k, const double* X, const double* cl_in, int64_t win,
                     const double* ridge, double* out) {
  if (T < 0 || d < 1 || k < 1) return false;
  double* mu = out;
  double* S = out + k * d;
  double* A = S + d * d * k;
  double* code = A + k * k;
  *code = 0;
  std::vector<double> cl((std::size_t) T);
  if (cl_in) {
    for (int64_t i = 0; i < T; ++i) cl[(std::size_t) i] = cl_in[i];
  } else {
    std::vector<double> x2((std::size_t) T), sq((std::size_t) (T * d)), vol((std::size_t) T);
    for (int64_t q = 0; q < T * d; ++q) sq[(std::size_t) q] = X[q] * X[q];
    if (T > 0) sl_r_rowsums(T, d, sq.data(), 0, 0, x2.data());
    for (int64_t i = 0; i < T; ++i) vol[(std::size_t) i] = SIMLEV_NA;
    if (win >= 1 && win <= T) sl_roll_mean((int) T, x2.data(), (int) win, SIMLEV_NA, vol.data());
    bool any = false;
    for (int64_t i = 0; i < T; ++i) { vol[(std::size_t) i] = std::sqrt(vol[(std::size_t) i]); if (!std::isnan(vol[(std::size_t) i])) any = true; }
    if (!any || k < 2) { *code = 1; return true; }
    double med = SIMLEV_NA;
    if (sl_r_median(T, vol.data(), 1, 0, &med) != 0) return false;
    for (int64_t i = 0; i < T; ++i) if (std::isnan(vol[(std::size_t) i])) vol[(std::size_t) i] = med;
    std::vector<double> rk((std::size_t) T), br((std::size_t) (k + 1));
    if (sl_r_rank(T, vol.data(), 0, rk.data()) != 0) return false;
    int leer = 0;
    if (sl_r_cut_n(T, rk.data(), k + 1, 1, 0, br.data(), cl.data(), &leer) != SL_CUT_OK || leer) { *code = 1; return true; }
  }
  std::vector<double> sub, cm((std::size_t) d), cv((std::size_t) (d * d));
  for (int64_t j = 0; j < k; ++j) {
    sub.clear();
    std::vector<int64_t> rows;
    for (int64_t i = 0; i < T; ++i) if (cl[(std::size_t) i] == (double) (j + 1)) rows.push_back(i);
    const int64_t nj = (int64_t) rows.size();
    sub.resize((std::size_t) (nj * d));
    for (int64_t c = 0; c < d; ++c) for (int64_t r = 0; r < nj; ++r) sub[(std::size_t) (r + nj * c)] = X[rows[(std::size_t) r] + T * c];
    sl_r_colsums(nj, d, sub.data(), 0, 1, cm.data());
    for (int64_t c = 0; c < d; ++c) mu[j + k * c] = cm[(std::size_t) c];
    sl_ctx cx;
    sl_ctx_init(&cx);
    int sd0 = 0;
    if (nj < 2 || sl_r_cov(&cx, nj, d, sub.data(), d, nullptr, 4, 0, 0, cv.data(), &sd0) != SL_OK)
      for (auto& v : cv) v = SIMLEV_NA;
    for (int64_t q = 0; q < d * d; ++q) S[j * d * d + q] = cv[(std::size_t) q] + ridge[q];
  }
  const double off = 0.1 / (k - 1 > 1 ? (double) (k - 1) : 1.0);
  for (int64_t i = 0; i < k; ++i) for (int64_t j = 0; j < k; ++j) A[i + k * j] = off + (i == j ? 0.9 - off : 0.0);
  return true;
}

// Mindestzahl der Perioden von regime_hmm (seit 1.6.7): k * max(HMM_PERIODEN_JE_ZUSTAND, HMM_PERIODEN_JE_SPALTE * d);
// Warnung, wenn weniger als HMM_DATEN_JE_PARAMETER Datenwerte (Perioden x Spalten) auf einen Parameter kommen
static constexpr auto HMM_PERIODEN_JE_ZUSTAND = 50;
static constexpr auto HMM_PERIODEN_JE_SPALTE = 5;
static constexpr auto HMM_DATEN_JE_PARAMETER = 10;

// Zahl der Parameter des Gauss'schen HMM mit k Zustaenden auf d Spalten (wie im BIC von hmm_order):
// k - 1 + k (k - 1) + k d + k d (d + 1) / 2
static double hmm_nparam(int64_t k, int64_t d) {
  return (double) (k - 1 + k * (k - 1) + k * d) + (double) (k * d * (d + 1)) / 2;
}

// regime_hmm vor der Rechnung (op 44, art 1; seit 1.6.7): Mindestzahl der Perioden k max(50, 5 d), Zahl der
// Parameter und Merker 1, wenn T d < 10 Parameter (zu viele Parameter fuer die Daten).
static void hmm_mindest(int64_t T, int64_t d, int64_t k, double* out) {
  const int64_t je = HMM_PERIODEN_JE_SPALTE * d > HMM_PERIODEN_JE_ZUSTAND ? HMM_PERIODEN_JE_SPALTE * d
                                                                         : HMM_PERIODEN_JE_ZUSTAND;
  const double np = hmm_nparam(k, d);
  out[0] = (double) (k * je);
  out[1] = np;
  out[2] = (double) T * (double) d < HMM_DATEN_JE_PARAMETER * np ? 1.0 : 0.0;
}

// Modell mit einem Zustand (seit 1.6.7, Vergleich ohne Regime): mu = colMeans(X), S = crossprod(X - mu) / T + ridge
// (der M-Schritt von hmm_em mit Gewicht 1), ll = Summe der Log-Dichten wie im E-Schritt von hmm_em, bic = -2 ll +
// (d + d (d + 1) / 2) log(T). NA, wenn S nicht positiv definit ist.
static void hmm_eins(int64_t T, int64_t d, const double* X, const double* ridge, double* ll, double* bic) {
  const std::size_t TT = (std::size_t) T, D = (std::size_t) d;
  std::vector<double> mu(D), Xc(TT * D), C(D * D), L(D * D), Bt(D * TT), Z2(TT * D), rs(TT), ld(D);
  sl_ctx cx;
  sl_ctx_init(&cx);
  *ll = SIMLEV_NA; *bic = SIMLEV_NA;
  sl_r_colsums(T, d, X, 0, 1, mu.data());
  for (std::size_t c = 0; c < D; ++c) for (std::size_t t = 0; t < TT; ++t) Xc[t + TT * c] = X[t + TT * c] - mu[c];
  sl_crossprod((int) T, (int) d, (int) d, Xc.data(), Xc.data(), C.data());
  for (std::size_t q = 0; q < D * D; ++q) C[q] = C[q] / (double) T + ridge[q];
  if (sl_chol(&cx, (int) d, C.data(), L.data()) != SL_OK) return;
  for (std::size_t t = 0; t < TT; ++t) for (std::size_t c = 0; c < D; ++c) Bt[c + D * t] = Xc[t + TT * c];
  if (sl_trisolve(&cx, (int) d, (int) T, L.data(), 1, 1, Bt.data()) != SL_OK) return;
  for (std::size_t t = 0; t < TT; ++t)
    for (std::size_t c = 0; c < D; ++c) { const double z = Bt[c + D * t]; Z2[t + TT * c] = z * z; }
  sl_r_rowsums(T, d, Z2.data(), 0, 0, rs.data());
  for (std::size_t c = 0; c < D; ++c) ld[c] = sl_r_log1(L[c + D * c]);
  const double sld = sl_r_sum(d, ld.data(), 0), c0 = 0.5 * (double) d * sl_log(2 * M_PI);
  for (std::size_t t = 0; t < TT; ++t) rs[t] = -0.5 * rs[t] - sld - c0;
  *ll = sl_r_sum(T, rs.data(), 0);
  *bic = -2 * *ll + ((double) d + (double) (d * (d + 1)) / 2) * sl_log((double) T);
}

// regime_hmm vor den Starts (op 44): ridge d x d = diag(1e-10 + 1e-6 mean(Spaltenvarianzen)), Fenster
// max(4, round(ppy / 12)); seit 1.6.7 mit eins (out d d + 3) dazu loglik und BIC des Modells mit einem Zustand
// (hmm_eins).
static void hmm_prep(int64_t T, int64_t d, const double* X, double ppy, double* out, bool eins = false) {
  std::vector<double> v((std::size_t) d);
  for (int64_t c = 0; c < d; ++c) v[(std::size_t) c] = rv_var(T, X + T * c);
  const double r = 1e-10 + 1e-6 * sl_r_mean(d, v.data());
  for (int64_t q = 0; q < d * d; ++q) out[q] = 0.0;
  for (int64_t c = 0; c < d; ++c) out[c + d * c] = r;
  const double w = sl_r_fround(ppy / 12, 0.0);
  out[d * d] = (std::isnan(w) || w > 4) ? w : 4.0;
  if (eins) hmm_eins(T, d, X, out, out + d * d + 1, out + d * d + 2);
}

// regime_hmm nach dem besten Start (op 45): Ordnung o nach sqrt(mean(diag S_j)) (stabil), A[o, o], means = mu[o, ]
// ppy 100, volatility = sqrt(diag(S_o) ppy) 100, duration = 1 / (1 - diag(A[o, o])), initial = p0[o],
// bic = -2 ll + np log(T) mit np = k - 1 + k (k - 1) + k d + k d (d + 1) / 2, share = colMeans(smoothed[, o]).
// out: o (1-basiert, k), A (k x k), means (k x d), volatility (k x d), duration (k), initial (k), bic, share (k).
static bool hmm_order(int64_t T, int64_t d, int64_t k, const double* mu, const double* S, const double* A,
                      const double* p0, const double* sm, double ppy, double ll, double* out) {
  std::vector<double> vol((std::size_t) k), dg((std::size_t) d);
  for (int64_t j = 0; j < k; ++j) {
    for (int64_t c = 0; c < d; ++c) dg[(std::size_t) c] = S[j * d * d + c + d * c];
    vol[(std::size_t) j] = std::sqrt(sl_r_mean(d, dg.data()));
  }
  std::vector<int64_t> o((std::size_t) k);
  int64_t no = 0;
  const int dec = 0;
  if (sl_r_order(k, 1, vol.data(), &dec, 1, o.data(), &no) != 0 || no != k) return false;
  double* po = out;
  double* As = po + k;
  double* mm = As + k * k;
  double* vv = mm + k * d;
  double* du = vv + k * d;
  double* in = du + k;
  double* bic = in + k;
  double* sh = bic + 1;
  for (int64_t a = 0; a < k; ++a) po[a] = (double) o[(std::size_t) a];
  for (int64_t a = 0; a < k; ++a)
    for (int64_t b = 0; b < k; ++b) As[a + k * b] = A[(o[(std::size_t) a] - 1) + k * (o[(std::size_t) b] - 1)];
  for (int64_t a = 0; a < k; ++a) {
    const int64_t j = o[(std::size_t) a] - 1;
    for (int64_t c = 0; c < d; ++c) {
      mm[a + k * c] = mu[j + k * c] * ppy * 100;
      vv[a + k * c] = std::sqrt(S[j * d * d + c + d * c] * ppy) * 100;
    }
    du[a] = 1 / (1 - As[a + k * a]);
    in[a] = p0[j];
  }
  const double np = hmm_nparam(k, d);
  *bic = -2 * ll + np * sl_log((double) T);
  for (int64_t a = 0; a < k; ++a) sl_r_colsums(T, 1, sm + T * (o[(std::size_t) a] - 1), 0, 1, sh + a);   // colMeans
  return true;
}

// regime_states (op 43): pos = Zahl der ref + lag <= day (findInterval, sl_kal_asof); art 0: M[pos, spalte], art 1:
// erstes Maximum der Zeile pos von M (max.col, ties "first"; NA bei NaN in der Zeile); NA vor dem ersten Periodenende
// und bei fehlendem Tag. out nd + 1 (letztes: 1, wenn ein pos > 0 vorkam; sonst ist das Ergebnis in R logisch NA).
static bool regime_pick(int64_t T, int64_t m, int64_t nd, const double* M, const double* ref, const double* day, int art,
                        int64_t spalte, double lag, double* out) {
  if (T < 0 || m < 1 || nd < 0 || (art == 0 && (spalte < 1 || spalte > m)) || art < 0 || art > 1) return false;
  std::vector<double> t((std::size_t) T);
  std::vector<int64_t> pos((std::size_t) (nd > 0 ? nd : 1));
  for (int64_t i = 0; i < T; ++i) t[(std::size_t) i] = ref[i] + lag;
  sl_ctx cx;
  sl_ctx_init(&cx);
  if (sl_kal_asof(&cx, T, t.data(), nd, day, 0, pos.data()) != SL_OK) return false;
  bool hit = false;
  for (int64_t i = 0; i < nd; ++i) {
    const int64_t p = pos[(std::size_t) i];
    if (p <= 0) { out[i] = SIMLEV_NA; continue; }
    hit = true;
    const int64_t r = p - 1;
    if (art == 0) { out[i] = M[r + T * (spalte - 1)]; continue; }
    double best = 0; int64_t bi = -1; bool nan = false;
    for (int64_t c = 0; c < m; ++c) {
      const double v = M[r + T * c];
      if (std::isnan(v)) { nan = true; break; }
      if (bi < 0 || v > best) { best = v; bi = c; }
    }
    out[i] = nan ? SIMLEV_NA : (double) (bi + 1);
  }
  out[nd] = hit ? 1 : 0;
  return true;
}

// ---------------------------------------------------------------------------
// Seit 1.6.7: Kennzahlen von Szenarien und Abhaengigkeit der Sprachen (research_vec ops 25, 48, 49; bis 1.6.6 rechnete
// jede Sprache sie selbst: R scenarios.R scenario_risk, dependence.R dependence_analysis). Rechenfolge des R-Rumpfs
// von 1.6.6 mit denselben Bausteinen (sl_r_order, sl_r_cumsum, sl_r_sum, sl_r_var, sl_r_scale, roll_cov_p,
// rv_pw_block); Produkte und Differenzen zweier Eingaben nach IEEE (ein Zustand fehlend).
// ---------------------------------------------------------------------------

// scenario_risk: r Portfoliorendite je Szenario, q Wahrscheinlichkeit; out 8: mean, volatility, var, cvar, q05, q50,
// q95, prob_loss (R: sum(q[r < 0]); eine NA/NaN-Rendite ergibt NA)
static bool rv_scen_risk(int64_t n, const double* r, const double* q, double alpha, double* out) {
  std::vector<int64_t> o((size_t) (n > 0 ? n : 1));
  std::vector<double> qo((size_t) (n + 1)), ro((size_t) (n + 1)), cw((size_t) (n + 1)), t((size_t) (n + 1)),
      pr((size_t) (n + 1));
  int64_t no = 0;
  const int dec = 0;
  if (n > 0 && (sl_r_order(n, 1, r, &dec, 1, o.data(), &no) != 0 || no != n)) return false;
  for (int64_t i = 0; i < n; ++i) { qo[(size_t) i] = q[o[(size_t) i] - 1]; ro[(size_t) i] = r[o[(size_t) i] - 1]; }
  sl_r_cumsum(n, qo.data(), cw.data());
  auto qf = [&](double a) {
    const double g = a - 4 * std::numeric_limits<double>::epsilon() * a;
    for (int64_t i = 0; i < n; ++i) if (cw[(size_t) i] >= g) return ro[(size_t) i];
    return (double) SIMLEV_NA;
  };
  const double va = qf(alpha);
  for (int64_t i = 0; i < n; ++i) {
    const double prev = i == 0 ? 0.0 : cw[(size_t) (i - 1)];
    const double a = alpha - prev;
    const double b = a != a ? a : (a > 0 ? a : 0.0);                      // pmax(0, .)
    const double c = qo[(size_t) i];
    t[(size_t) i] = c != c ? c : (b != b ? b : (b < c ? b : c));           // pmin(q[o], .)
    pr[(size_t) i] = t[(size_t) i] * ro[(size_t) i];
  }
  const double num = -sl_r_sum(n, pr.data(), 0), den = sl_r_sum(n, t.data(), 0);
  for (int64_t i = 0; i < n; ++i) pr[(size_t) i] = q[i] * r[i];
  const double m = sl_r_sum(n, pr.data(), 0);
  for (int64_t i = 0; i < n; ++i) {
    const double d = r[i] - m;
    pr[(size_t) i] = q[i] * (d * d);
  }
  const double v = sl_r_sum(n, pr.data(), 0);
  int64_t k = 0;
  for (int64_t i = 0; i < n; ++i) {
    if (r[i] != r[i]) pr[(size_t) k++] = SIMLEV_NA;
    else if (r[i] < 0) pr[(size_t) k++] = q[i];
  }
  out[0] = m;
  out[1] = std::sqrt(v);
  out[2] = -va;
  out[3] = num / den;
  out[4] = qf(0.05);
  out[5] = qf(0.5);
  out[6] = qf(0.95);
  out[7] = sl_r_sum(k, pr.data(), 0);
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
  if (m < p || m > INT_MAX || p > INT_MAX) return 2;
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
  if (sl_lsfit(&t, (int) m, (int) p, Xf.data(), Y.data(), nullptr, RC_LSFIT_TOL, 1, c0.data(), nullptr, &rank, perm.data()) != SL_OK ||
      rank < p)
    return 2;
  qr_scale_p(m, p, Xf.data(), true, Z.data(), mu.data(), sd.data());
  sl_ctx_init(&t);
  if (sl_lsfit(&t, (int) m, (int) p, Z.data(), Y.data(), nullptr, RC_LSFIT_TOL, 1, c0.data(), nullptr, &rank, perm.data()) != SL_OK)
    return 2;
  const double sy = rv_sd(m, Y.data()), sc = sy != sy ? sy : (sy > QREG_SD_MIN ? sy : QREG_SD_MIN);
  bool opt = false;
  if (quantile_reg_p((int) m, (int) p, Y.data(), Z.data(), tau, c0.data(), sc, QREG_FIT_TOL, QREG_FIT_IT_MAX, g.data(), &opt) != 0) return 2;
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
    sl_matmul((int) n, (int) (m + 1), 1, Mi.data(), bq.data(), vq);
    sl_matmul((int) n, (int) (m + 1), 1, Mi.data(), bm.data(), vm.data());
    if (m > 0) sl_matmul((int) n, (int) m, 1, M, bs.data() + 2, mm.data());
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

// tail_covar, Bootstrap der Unsicherheit (seit 1.6.7): je Wiederholung eine Ziehung sl_boot_idx_stationary(n, n, block)
// der Zeilen (System, Anlagen und Zustaende gemeinsam) und rv_tail_covar auf der Stichprobe. Bricht eine der drei
// Regressionen einer Anlage ab, fehlt die Wiederholung fuer diese Anlage (Warnungen zaehlen nicht). out je Anlage 7:
// sd, Quantil 0.05 und 0.95 von beta, dieselben von delta_covar (ohne fehlende Wiederholungen; keine: NA) und die Zahl
// der fehlenden Wiederholungen.
static bool covar_boot(int64_t n, int64_t na, int64_t m, const double* ys, const double* Xa, const double* M, double q,
                       double block, int64_t B, sl_rng* rs, double* out, sl_ctx* cx) {
  if (n < 1 || na < 1 || m < 0 || B < 1 || !(block > 0) || n > INT_MAX) return false;
  const int64_t L = 8 + 3 * n;
  std::vector<double> yb((size_t) n), Xb((size_t) (n * na)), Mb((size_t) (n * m + 1)), ob((size_t) (na * L)),
      bt((size_t) (na * B)), dc((size_t) (na * B)), v((size_t) B);
  std::vector<int32_t> idx((size_t) n);
  for (int64_t r = 0; r < B; ++r) {
    SIMLEV_CHECK_INTERRUPT();
    if (sl_boot_idx_stationary(cx, rs, (int) n, (int) n, block, idx.data()) != SL_OK) return false;
    for (int64_t i = 0; i < n; ++i) {
      const int64_t s = idx[(size_t) i] - 1;
      yb[(size_t) i] = ys[s];
      for (int64_t a = 0; a < na; ++a) Xb[(size_t) (i + n * a)] = Xa[s + n * a];
      for (int64_t j = 0; j < m; ++j) Mb[(size_t) (i + n * j)] = M[s + n * j];
    }
    if (!rv_tail_covar(n, na, m, yb.data(), Xb.data(), Mb.data(), q, 0, ob.data())) return false;
    for (int64_t a = 0; a < na; ++a) {
      const double* o = ob.data() + a * L;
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
  if (n > INT_MAX || w > INT_MAX) return false;
  std::vector<double> cv((size_t) (n + 1)), vx((size_t) (n + 1)), vy((size_t) (n + 1));
  int64_t p = 0, nflach = 0;
  for (int64_t i = 0; i < d - 1; ++i)
    for (int64_t j = i + 1; j < d; ++j, ++p) {
      const double *x = X + n * i, *y = X + n * j;
      roll_cov_p((int) n, x, y, (int) w, cv.data());
      roll_cov_p((int) n, x, x, (int) w, vx.data());
      roll_cov_p((int) n, y, y, (int) w, vy.data());
      double* o = out + n * p;
      for (int64_t t = 0; t < n; ++t) {
        const double a = vx[(size_t) t], b = vy[(size_t) t], pv = a * b;
        if (regel == 1) {
          // seit 1.6.7: Fenster ohne Schwankung (eine der Reihen mit Standardabweichung <= SL_SD_FLACH) -> NA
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
      if (sl_r_scale(n, 1, a.data(), 1, &ca, 1, &sa) != 0 || sl_r_scale(n, 1, b.data(), 1, &cb, 1, &sb) != 0) return false;
      for (int64_t t = 0; t < n; ++t) z[(size_t) t] = a[(size_t) t] * b[(size_t) t];
      rv_pw_block(n, z.data(), o2);
      if (erst || o2[0] > mb) mb = o2[0];
      erst = false;
    }
  const double m2 = mb > 2 ? mb : 2.0, n10 = (double) n / 10;
  out[d] = n10 < m2 ? n10 : m2;
  return true;
}

// Werte der Nachbarn v[idx[a .. b - 1] - 1] ohne NA/NaN nach w (Indizes 1-basiert, 1..n; sonst false); gemeinsam fuer
// param_plateau (op 35) und den Walk-Forward (wf_windows)
template <class I>
static bool rv_nb_werte(int64_t n, const double* v, int64_t a, int64_t b, const I* idx, std::vector<double>& w) {
  w.clear();
  for (int64_t t = a; t < b; ++t) {
    const int64_t j = (int64_t) idx[t];
    if (j < 1 || j > n) return false;
    const double x = v[j - 1];
    if (x == x) w.push_back(x);
  }
  return true;
}

// param_plateau (seit 1.6.7): je Punkt i das Mittel (mean mit na.rm; isint: Mittel wie R's mean fuer integer und
// logical) und der unguenstigste Wert (max bei lower_better, sonst min, ohne NA; bei Gleichstand der erste Wert wie
// R's max/min, leer -Inf bzw. Inf) der Nachbarwerte v[idx[ptr[i] .. ptr[i + 1] - 1] - 1]; beide NA, wenn v[i] NA oder
// NaN ist; valid = Zahl der Nachbarn mit Wert. ord: order(plateau, decreasing = !lower_better, na.last = TRUE)
// (1-basiert), nok = Zahl der Plateaus mit Wert. art 0 = Mittel, regel 0 = Reihenfolge nach dem Plateau allein.
// Seit 1.6.7 regel 1: bei gleichem Plateau entscheidet der eigene Wert (order(plateau, v, decreasing = !lower_better),
// auch mit unendlichen Werten; sonst die kleinere Zeile); art 1 (gewichtetes Plateau): plateau = vq + sqrt(valid /
// M) (Mittel - vq) mit vq = Mittel aller Werte und M = groesste Zahl gueltiger Nachbarn unter den Punkten mit Wert
// (Punkte mit weniger Nachbarn, z. B. am Rand, werden zum Gesamtmittel gezogen, so dass das Plateau unter reinem
// Rauschen fuer alle Punkte dieselbe Streuung hat); ist vq nicht endlich, das ungewichtete Mittel.
static bool rv_ps_plateau(int64_t n, const double* v, const double* ptr, const double* idx, int64_t m,
                          bool lower_better, bool isint, double* out, int art = 0, int regel = 0) {
  double* pm = out; double* pw = out + n; double* pv = out + 2 * n; double* po = out + 3 * n;
  std::vector<double> w; std::vector<int64_t> wi;
  for (int64_t i = 0; i < n; ++i) {
    const int64_t a = (int64_t) ptr[i], b = (int64_t) ptr[i + 1];
    if (a < 0 || b < a || b > m) return false;
    if (!rv_nb_werte(n, v, a, b, idx, w)) return false;
    pv[i] = (double) w.size();
    if (v[i] != v[i]) { pm[i] = SIMLEV_NA; pw[i] = SIMLEV_NA; continue; }
    if (isint) {
      wi.assign(w.size(), 0);
      for (size_t t = 0; t < w.size(); ++t) wi[t] = (int64_t) w[t];
      pm[i] = sl_r_mean_int((int64_t) wi.size(), wi.data());
    } else {
      pm[i] = sl_r_mean((int64_t) w.size(), w.data());
    }
    double s = lower_better ? -std::numeric_limits<double>::infinity() : std::numeric_limits<double>::infinity();
    bool upd = false;
    for (size_t t = 0; t < w.size(); ++t)
      if (!upd || (lower_better ? w[t] > s : w[t] < s)) { s = w[t]; upd = true; }
    pw[i] = s;
  }
  if (art == 1 && n > 0) {
    std::vector<double> alle;
    double M = 0.0;
    for (int64_t i = 0; i < n; ++i) {
      if (v[i] == v[i]) { alle.push_back(v[i]); if (pv[i] > M) M = pv[i]; }
    }
    const double vq = sl_r_mean((int64_t) alle.size(), alle.data());
    if (std::isfinite(vq) && M > 0)
      for (int64_t i = 0; i < n; ++i)
        if (pm[i] == pm[i]) pm[i] = vq + std::sqrt(pv[i] / M) * (pm[i] - vq);
  }
  std::vector<int64_t> o((size_t) (n > 0 ? n : 1));
  int64_t no = 0;
  const int dec = lower_better ? 0 : 1;
  if (regel == 1) {                                    // order(plateau, v, decreasing = !lower_better)
    const int dec2[2] = {dec, dec};
    std::vector<double> keys((size_t) (2 * (n > 0 ? n : 1)));
    for (int64_t i = 0; i < n; ++i) { keys[(size_t) i] = pm[i]; keys[(size_t) (n + i)] = v[i]; }
    if (n > 0 && sl_r_order(n, 2, keys.data(), dec2, 1, o.data(), &no) != 0) return false;
  } else if (n > 0 && sl_r_order(n, 1, pm, &dec, 1, o.data(), &no) != 0) {
    return false;
  }
  int64_t nok = 0;
  for (int64_t i = 0; i < n; ++i) { po[i] = (double) o[(size_t) i]; if (pm[i] == pm[i]) ++nok; }
  out[4 * n] = (double) nok;
  return true;
}

// ---------------------------------------------------------------------------
// overfit_walk_forward (seit 1.6.7; bis 1.6.6 rechnete jede Sprache die Fenster und Reihen selbst: R overfitting.R,
// Python und Julia gleichnamig). Rechenfolge des R-Rumpfs von 1.6.6 mit denselben Bausteinen: Kennzahl je Spalte
// (rv_col_metric, op 16), Auswahl und Rang mit Toleranz (rv_rank_tol, op 20), Plateau-Mittel (rv_nb_werte, sl_r_mean),
// Renditeformeln aus core/slc_num.h, sl_r_cor, sl_r_prod, sl_r_cumprod, sl_r_rowsums, sl_r_sum, sl_r_median.
// ---------------------------------------------------------------------------

// Grenze t0 + round(m) Monate (.add_months: auf das Monatsende begrenzt)
static bool wf_monate(double t0, double m, double* out) {
  sl_ctx t; sl_ctx_init(&t);
  const double k = sl_r_fround(m, 0.0);
  if (sl_kal_add_months(&t, 1, &t0, 1, &k, 1, out) != SL_OK) return false;
  return *out == *out;
}
// Walk-Forward-Korrelation der Paare ohne NA/NaN (Tinsley 2026, Gl. 5): NA bei weniger als drei Paaren oder ohne Streuung
// (unique < 2, -0 = 0); sonst cor(a, b, method) wie .sl_cor (corr 0 pearson, 1 kendall, 2 spearman)
static double wf_cor(int64_t N, const double* a0, const double* b0, int corr, std::vector<double>& a, std::vector<double>& b,
                     sl_ctx* cx) {
  a.clear(); b.clear();
  for (int64_t c = 0; c < N; ++c) if (a0[c] == a0[c] && b0[c] == b0[c]) { a.push_back(a0[c]); b.push_back(b0[c]); }
  const int64_t k = (int64_t) a.size();
  if (k < 3) return SIMLEV_NA;
  bool va = false, vb = false;
  for (int64_t i = 1; i < k; ++i) { va = va || a[(size_t) i] != a[0]; vb = vb || b[(size_t) i] != b[0]; }
  if (!va || !vb) return SIMLEV_NA;
  double r = SIMLEV_NA; int sd0 = 0;
  sl_ctx t; sl_ctx_init(&t);
  if (sl_r_cor(&t, k, 1, a.data(), 0, 1, b.data(), 0, 4, corr, 1, &r, &sd0) != SL_OK) return SIMLEV_NA;
  rv_warn_take(cx, t);
  return r;
}

// Fenster: R n x N Tagesrenditen nach .of_returns (endlich), day n (aufsteigend), train/test/step in Jahren (geprueft),
// anchored 0/1, metric 0 sharpe, 1 sortino, 2 geometric, 3 mean, corr 0 pearson, 1 kendall, 2 spearman; nres Zeilen von
// x$results, cols N (Zeile je Spalte, 1-basiert), nb_ptr (nres + 1, 0-basiert) und nb_idx (1-basiert) = Nachbarn als CSR
// oder NULL (select = "best"); tol Toleranz der Auswahl und des Rangs (1e-12); regel 0 = erster Punkt am Hoechstwert mit
// Toleranz, seit 1.6.7 regel 1 = bei "plateau" unter den Punkten am Hoechstwert (mit Toleranz) der mit dem besten
// eigenen Wert im Trainingsfenster; art 0 = Mittel der Nachbarn (andere Werte nicht zugelassen).
// rows == NULL: nur *nw zaehlen (nur die Datumsregeln). Sonst *nw = Platz (aus dem Zaehlen), danach Zahl der Fenster;
// rows nw x 3 (erste Trainingszeile, erste und letzte Testzeile, 1-basiert), sel nw (Spalte 1..N), val nw x 8 (is_metric,
// oos_metric, oos_rank, oos_return, oos_average, wfc, oos_positive, is_pos_oos_neg), *n_flat / *n_val (sharpe, sortino:
// Kennzahlen ohne Schwankung / alle), tl N (1 = Wert unter -1 bei geometric). *code 1: kein Punkt mit Kennzahl im
// Trainingsfenster (auch ohne eindeutigen Hoechstwert, etwa lauter +Inf), *wo = dessen erste Zeile (1-basiert).
static bool wf_windows(int64_t n, int64_t N, const double* R, const double* day, double train, double test, double step,
                       int anchored, int metric, int corr, int64_t nres, const int32_t* cols, const int64_t* nb_ptr,
                       const int32_t* nb_idx, double tol, int regel, int art, int64_t* nw, int32_t* rows, int32_t* sel,
                       double* val, int64_t* n_flat, int64_t* n_val, unsigned char* tl, int* code, int64_t* wo, sl_ctx* cx) {
  if (n < 1 || N < 1 || metric < 0 || metric > 3 || corr < 0 || corr > 2 || regel < 0 || regel > 1 || art != 0)
    return false;
  if (nb_ptr) {
    if (nres < 1 || !nb_idx) return false;
    for (int64_t c = 0; c < N; ++c) if (cols[c] < 1 || cols[c] > nres) return false;
    for (int64_t i = 0; i < nres; ++i) if (nb_ptr[i] < 0 || nb_ptr[i + 1] < nb_ptr[i]) return false;
  }
  const bool zaehlen = rows == nullptr;
  const int64_t cap = zaehlen ? 0 : *nw;
  *code = 0; *wo = 0;
  if (!zaehlen) { *n_flat = 0; *n_val = 0; for (int64_t c = 0; c < N; ++c) tl[c] = 0; }
  const double t0 = day[0], last = day[n - 1];
  std::vector<int64_t> is, oos;
  std::vector<double> W, mis((size_t) N), moos((size_t) N), score((size_t) N), full, w, a, b, g((size_t) N), wk;
  int64_t k = 0;
  for (;; ++k) {
    SIMLEV_CHECK_INTERRUPT();
    const double kd = (double) k;
    double ts, tr, te;
    if (!wf_monate(t0, 12.0 * (train + kd * step), &ts)) return false;
    if (ts >= last) break;
    if (anchored) tr = t0; else if (!wf_monate(t0, 12.0 * kd * step, &tr)) return false;
    if (!wf_monate(t0, 12.0 * (train + kd * step + test), &te)) return false;
    is.clear(); oos.clear();
    for (int64_t i = 0; i < n; ++i) {
      if (day[i] >= tr && day[i] < ts) is.push_back(i);
      if (day[i] >= ts && day[i] < te) oos.push_back(i);
    }
    if ((int64_t) is.size() < WF_IS_N_MIN || (int64_t) oos.size() < 5) break;
    if (zaehlen) continue;
    if (k >= cap) return false;
    // Kennzahl je Spalte im Trainings- und im Testfenster (cm in R)
    auto cm = [&](const std::vector<int64_t>& rr, std::vector<double>& m) {
      const int64_t nr = (int64_t) rr.size();
      W.resize((size_t) (nr * N));
      for (int64_t c = 0; c < N; ++c)
        for (int64_t i = 0; i < nr; ++i) {
          const double x = R[rr[(size_t) i] + n * c];
          W[(size_t) (i + nr * c)] = x;
          if (metric == 2 && x < -1) tl[c] = 1;
        }
      int64_t nlt = 0, nna = 0;
      rv_col_metric(nr, N, W.data(), metric, m.data(), &nlt, &nna);
    };
    cm(is, mis);
    const double* sc = mis.data();
    if (nb_ptr) {                                     // Plateau: Mittel der Kennzahl ueber die Nachbarn (na.rm)
      full.assign((size_t) nres, SIMLEV_NA);
      for (int64_t c = 0; c < N; ++c) full[(size_t) (cols[c] - 1)] = mis[(size_t) c];
      for (int64_t c = 0; c < N; ++c) {
        const int64_t r = cols[c] - 1;
        if (!rv_nb_werte(nres, full.data(), nb_ptr[r], nb_ptr[r + 1], nb_idx, w)) return false;
        score[(size_t) c] = sl_r_mean((int64_t) w.size(), w.data());
      }
      sc = score.data();
    }
    double o2[2];
    rv_rank_tol(N, sc, 0, tol, o2);
    if (!(o2[1] >= 1)) { *code = 1; *wo = is[0] + 1; *nw = k; return true; }
    int64_t j = (int64_t) o2[1];
    if (nb_ptr && regel == 1) {
      // seit 1.6.7: unter den Punkten mit dem hoechsten Plateau (mit Toleranz) der mit dem besten eigenen Wert
      // (erster mit Toleranz; ohne eigenen Wert zaehlt der Punkt nicht)
      double mx = sc[j - 1];
      for (int64_t c = 0; c < N; ++c) if (sc[c] == sc[c] && sc[c] > mx) mx = sc[c];
      int64_t bj = 0; double bv = 0.0;
      for (int64_t c = 0; c < N; ++c) {
        const double x = mis[(size_t) c];
        if (sc[c] == sc[c] && sl_near_eq3(sc[c], mx, tol) == 1 && x == x && (bj == 0 || x > bv)) { bv = x; bj = c + 1; }
      }
      if (bj > 0)
        for (int64_t c = 0; c < N; ++c) {
          const double x = mis[(size_t) c];
          if (sc[c] == sc[c] && sl_near_eq3(sc[c], mx, tol) == 1 && x == x && sl_near_eq3(x, bv, tol) == 1) {
            j = c + 1;
            break;
          }
        }
    }
    cm(oos, moos);
    if (metric <= 1) {
      for (int64_t c = 0; c < N; ++c) *n_flat += (mis[(size_t) c] != mis[(size_t) c]) + (moos[(size_t) c] != moos[(size_t) c]);
      *n_val += 2 * N;
    }
    const int64_t no = (int64_t) oos.size();
    rows[k] = (int32_t) (is[0] + 1); rows[cap + k] = (int32_t) (oos[0] + 1); rows[2 * cap + k] = (int32_t) (oos[(size_t) (no - 1)] + 1);
    sel[k] = (int32_t) j;
    double* v = val + k;
    v[0] = mis[(size_t) (j - 1)];
    v[cap] = moos[(size_t) (j - 1)];
    rv_rank_tol(N, moos.data(), j, tol, o2);
    v[2 * cap] = o2[0];
    wk.resize((size_t) no);
    for (int64_t c = 0; c < N; ++c) g[(size_t) c] = sl_geo_ret(no, W.data() + no * c, wk.data());   // W = Testfenster
    v[3 * cap] = g[(size_t) (j - 1)];
    v[4 * cap] = sl_r_mean(N, g.data());
    v[5 * cap] = wf_cor(N, mis.data(), moos.data(), corr, a, b, cx);
    int64_t np = 0, nv = 0, pn = 0, nb = 0;
    for (int64_t c = 0; c < N; ++c) {
      const double x = mis[(size_t) c], y = moos[(size_t) c];
      if (y == y) { ++nv; np += y > 0; }
      if (x == x && y == y) { ++nb; pn += x > 0 && y < 0; }
    }
    v[6 * cap] = rv_mean_cnt(np, nv);
    v[7 * cap] = rv_mean_cnt(pn, nb);
  }
  *nw = k;
  return true;
}

// Reihen und Zusammenfassung aus nw Fenstern (rows, sel, val wie wf_windows, Platz nw): Testzeilen ohne Ueberlappung
// (jeder Tag gehoert zum juengsten Fenster, dessen Test begonnen hat) trow (*m <= n, 1-basiert), series m x 3
// (walk_forward, hindsight, average: cumprod(1 + Rendite)), *hind (Spalte mit dem hoechsten Endwert, 1-basiert), cagr 3,
// *yrs (Summe der Tagesabstaende zum Vortag ohne den ersten Testtag / 365.25), smry 5 (mean_oos_rank, efficiency,
// switches, mean_wfc, median_wfc; NA-Regeln wie bis 1.6.6).
static bool wf_series(int64_t n, int64_t N, const double* R, const double* day, int64_t nw, const int32_t* rows,
                      const int32_t* sel, const double* val, int64_t* m, int32_t* trow, double* series, int32_t* hind,
                      double* cagr, double* yrs, double* smry, sl_ctx* cx) {
  (void) cx;
  if (n < 1 || N < 1 || nw < 1) return false;
  std::vector<int64_t> tr; std::vector<int32_t> ch;
  for (int64_t i = 0; i < nw; ++i) {
    if (sel[i] < 1 || sel[i] > N || rows[nw + i] < 1 || rows[nw + i] > n || rows[2 * nw + i] < 1 || rows[2 * nw + i] > n)
      return false;
    const double a = day[rows[nw + i] - 1], b = day[rows[2 * nw + i] - 1];
    const double nx = i < nw - 1 ? day[rows[nw + i + 1] - 1] : 0.0;
    for (int64_t r = 0; r < n; ++r)
      if (day[r] >= a && day[r] <= b && (i == nw - 1 || day[r] < nx)) { tr.push_back(r); ch.push_back(sel[i]); }
  }
  const int64_t mm = (int64_t) tr.size();
  if (mm < 1 || mm > n) return false;
  *m = mm;
  std::vector<double> wf((size_t) mm), span((size_t) (mm * N)), u((size_t) mm), avg((size_t) mm), wk((size_t) mm);
  for (int64_t t = 0; t < mm; ++t) {
    trow[t] = (int32_t) (tr[(size_t) t] + 1);
    wf[(size_t) t] = R[tr[(size_t) t] + n * (ch[(size_t) t] - 1)];
    for (int64_t c = 0; c < N; ++c) span[(size_t) (t + mm * c)] = R[tr[(size_t) t] + n * c];
  }
  // which.max(apply(1 + span, 2, prod)): erstes Maximum ohne NaN
  int64_t h = 0; double best = 0.0;
  for (int64_t c = 0; c < N; ++c) {
    for (int64_t t = 0; t < mm; ++t) u[(size_t) t] = 1 + span[(size_t) (t + mm * c)];
    const double p = sl_r_prod(mm, u.data(), 0);
    if (p == p && (h == 0 || p > best)) { best = p; h = c + 1; }
  }
  if (h == 0) return false;
  *hind = (int32_t) h;
  std::vector<double> gaps((size_t) (mm > 1 ? mm - 1 : 1));
  for (int64_t t = 1; t < mm; ++t) gaps[(size_t) (t - 1)] = day[tr[(size_t) t]] - day[tr[(size_t) t] - 1];
  const double y = sl_r_sum(mm - 1, gaps.data(), 0) / 365.25;
  *yrs = y;
  if (sl_r_rowsums(mm, N, span.data(), 0, 1, avg.data()) != 0) return false;
  const double* hs = span.data() + mm * (h - 1);
  const double* src[3] = {wf.data(), hs, avg.data()};
  for (int s = 0; s < 3; ++s) {
    for (int64_t t = 0; t < mm; ++t) u[(size_t) t] = 1 + src[s][t];
    sl_r_cumprod(mm, u.data(), series + mm * s);
    cagr[s] = sl_geo_ann(mm, src[s], y, wk.data());
  }
  // mean(v, na.rm = TRUE) der Fensterwerte
  std::vector<double> z;
  auto mna = [&](const double* v) {
    z.clear();
    for (int64_t i = 0; i < nw; ++i) if (v[i] == v[i]) z.push_back(v[i]);
    return sl_r_mean((int64_t) z.size(), z.data());
  };
  smry[0] = mna(val + 2 * nw);
  const double mo = mna(val + nw), mi = mna(val);
  smry[1] = mo / mi;
  int64_t sw = 0;
  for (int64_t i = 1; i < nw; ++i) sw += sel[i] != sel[i - 1];
  smry[2] = (double) sw;
  const double mw = mna(val + 5 * nw);
  smry[3] = z.empty() || mw != mw ? SIMLEV_NA : mw;
  double md = SIMLEV_NA;
  if (!z.empty() && sl_r_median((int64_t) z.size(), z.data(), 1, 0, &md) == SL_ENOMEM) return false;
  smry[4] = z.empty() ? SIMLEV_NA : md;
  return true;
}

// Blocksummen von overfit_pbo (research_vec op 54): R T x N (auf bl S Zeilen gekuerzt, endlich), S Bloecke zu bl = T / S
// Zeilen; Rc = R - colMeans(R), tl = R <= -1, Lg = log1p(R) mit 0 bei tl; B = rowsum je Block (double in Zeilenfolge
// ab 0.0 wie base::rowsum) von R, Rc^2, pmin(R, 0)^2, Lg und tl (geometric) bzw. Rc; T = colSums(B) (sl_r_colsums).
// out 5 S N (B1, B2, Bd, Bl, Bc je S x N) + 5 N (T1 .. Tc).
static bool pbo_blocks(int64_t T, int64_t N, int64_t S, int metric, const double* R, double* out) {
  if (T < 1 || N < 1 || S < 1 || T % S || metric < 0 || metric > 3) return false;
  const int64_t bl = T / S, SN = S * N;
  std::vector<double> cm((size_t) N), lg((size_t) (T * N));
  sl_r_colsums(T, N, R, 0, 1, cm.data());
  sl_r_math1(SL_R_LOG1P, T * N, R, lg.data());
  std::vector<slc_sum> so((size_t) (5 * SN));                   // Summen je Block nach der Summenregel
  for (int64_t j = 0; j < N; ++j)
    for (int64_t i = 0; i < T; ++i) {
      const int64_t q = i + T * j, o = i / bl + S * j;
      const double x = R[q], rc = x - cm[(size_t) j], pm = rv_pmin(0.0, x);
      const bool t = x <= -1;
      so[(size_t) o] += x;
      so[(size_t) (SN + o)] += rc * rc;
      so[(size_t) (2 * SN + o)] += pm * pm;
      so[(size_t) (3 * SN + o)] += t ? 0.0 : lg[(size_t) q];
      so[(size_t) (4 * SN + o)] += metric == 2 ? (t ? 1.0 : 0.0) : rc;
    }
  for (int64_t i = 0; i < 5 * SN; ++i) out[i] = so[(size_t) i];
  for (int b = 0; b < 5; ++b) sl_r_colsums(S, N, out + SN * b, 0, 0, out + 5 * SN + N * b);
  return true;
}

// ── Dashboard (plot.SimLevResult, plot_dashboard; seit 1.6.7) ───────────────────────────────────────────────────────
// R's max(x) bzw. min(x) ohne na.rm (summary.c rmax/rmin): erstes NaN, ein NA geht jedem NaN vor; leer: -Inf bzw. Inf
// und *leer = 1 (R warnt dann).
static double rv_dash_ext(int64_t n, const double* x, bool mx, int* leer) {
  double s = 0.0;
  bool upd = false;
  for (int64_t i = 0; i < n; ++i) {
    if (std::isnan(x[i])) { s = x[i]; upd = true; break; }
    else if ((mx ? x[i] > s : x[i] < s) || !upd) { s = x[i]; upd = true; }
  }
  if (leer) *leer = upd ? 0 : 1;
  return upd ? s : (mx ? -INFINITY : INFINITY);
}

// R's max(a, b) zweier Zahlen (NaN bzw. NA bleibt)
static inline double rv_dash_max2(double a, double b) { return simlev_max2(a, b); }

// sprintf("%.*f", d, v) als Zahl (as.numeric des Textes; "Inf", "NaN" wie R)
static double rv_dash_fmtnum(int d, double v) {
  char buf[512];
  SlcCNum cnum_;   // Text und Lesen mit Dezimalpunkt (seit 1.6.7)
  std::snprintf(buf, sizeof buf, "%.*f", d, v);
  return std::strtod(buf, nullptr);
}

// Wahl von Einheit und Nachkommastellen eines Betrags (format_amount): v = z / u, d Stellen, Einheit 0 (1), 1 (Tsd.),
// 2 (Mio.); Achsenwerte (s3 = 0) mit so vielen Stellen (0 bis 3), dass sie bis 1e-8 relativ exakt sind, Endwert
// (s3 = 1) mit 3 gültigen Stellen; erreicht der gerundete Betrag 1000, die nächste Einheit. Vergleiche mit NaN sind
// falsch; Zustand 1 = z fehlt, 2 = z unendlich. Seit 1.6.7 zeichnen die Sprachen beide Fälle statt abzubrechen:
// fehlend v = NaN, 0 Stellen, ohne Einheit (Text „NA“); unendlich v = z, 0 Stellen, Mio. („Inf Mio.“, „-Inf Mio.“).
static void rv_dash_betrag(double z, bool s3, double* o) {
  if (std::isnan(z)) { o[0] = z; o[1] = 0; o[2] = 0; o[3] = 1; return; }
  if (std::isinf(z)) { o[0] = z; o[1] = 0; o[2] = 2; o[3] = 2; return; }
  double u = std::fabs(z) >= DASH_EINHEIT_MIO ? DASH_EINHEIT_MIO : (std::fabs(z) >= DASH_EINHEIT_TSD ? DASH_EINHEIT_TSD : 1.0);
  double v = 0.0, d = 0.0;
  auto pick = [&](double uu) {
    u = uu;
    v = z / uu;
    if (s3) {
      const double lg = std::floor(sl_log10(rv_dash_max2(std::fabs(v), 1.0)));
      d = rv_dash_max2(0.0, 2 - lg);
    } else {
      d = 3;
      for (int k = 0; k <= 2; ++k)
        if (std::fabs(v - sl_r_fround(v, k)) < DASH_RUND_TOL * rv_dash_max2(1.0, std::fabs(v))) { d = k; break; }
    }
  };
  pick(u);
  const bool dok = d >= 0 && d <= 3;
  if (dok && u < DASH_EINHEIT_MIO && std::fabs(rv_dash_fmtnum((int) d, v)) >= DASH_TSD_GANZ) pick(u * DASH_TSD_GANZ);
  if (s3 && d > 0 && d <= 3 && std::fabs(rv_dash_fmtnum((int) d, v)) >= sl_r_pow1(10.0, 3 - d)) d -= 1;
  o[0] = v; o[1] = d; o[2] = u == DASH_EINHEIT_MIO ? 2 : (u == DASH_EINHEIT_TSD ? 1 : 0); o[3] = 0;
}

// op 55: Rechnungen des Dashboards, par[0] = Art (Beschreibung bei research_vec).
static bool rv_dash(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  if (np < 1) return false;
  const int art = (int) par[0];
  if ((double) art != par[0]) return false;
  switch (art) {
    case 0: {                                                     // Zahlungen je Tag: Summe über die Anlagen
      if (np < 3) return false;
      const int64_t n = (int64_t) par[1], a = (int64_t) par[2];
      if (n < 0 || a < 0 || np != 3 + a || nout != n + 2) return false;
      int64_t tot = 0;
      for (int64_t j = 0; j < a; ++j) { if (!(par[3 + j] >= 0)) return false; tot += (int64_t) par[3 + j]; }
      if (nx != tot) return false;
      std::vector<double> acc, nw;
      int64_t La = 0, nwarn = 0;
      const double* f = x;
      for (int64_t j = 0; j < a; ++j) {
        const int64_t Lb = (int64_t) par[3 + j];
        if (j == 0) acc.assign(f, f + Lb), La = Lb;
        else if (La == 0 || Lb == 0) acc.clear(), La = 0;
        else {                                                    // R: Wiederverwendung der kürzeren Länge
          const int64_t L = std::max(La, Lb);
          if (L % std::min(La, Lb) != 0) ++nwarn;
          nw.assign((size_t) L, 0.0);
          for (int64_t i = 0; i < L; ++i) {
            const double p = acc[(size_t) (i % La)], q = f[i % Lb];
            nw[(size_t) i] = p + q;
          }
          acc.swap(nw); La = L;
        }
        f += Lb;
      }
      const bool ok = a > 0 && La == n;
      bool ext = false;
      for (int64_t i = 0; i < n; ++i) {
        out[i] = ok ? acc[(size_t) i] : 0.0;
        if (i > 0 && !std::isnan(out[i]) && out[i] != 0) ext = true;
      }
      out[n] = ext ? 1 : 0; out[n + 1] = (double) nwarn;
      return true;
    }
    case 1:                                                       // Gesamtrendite: Index bzw. Endwert / Startwert
      if (np != 5 || nx != 0 || nout != 1) return false;
      if (par[1] != 0) out[0] = par[2] - 1;
      else { const double q = par[4] / par[3]; out[0] = q - 1; }
      return true;
    case 2: {                                                     // Volatilität p. a.: sd * sqrt(ppy)
      if (np != 3 || nx != 0 || nout != 1) return false;
      const double r = std::sqrt(par[2]);
      out[0] = par[1] * r;
      return true;
    }
    case 3: {                                                     // max(x) wie R
      if (np != 1 || nout != 2) return false;
      int leer = 0;
      out[0] = rv_dash_ext(nx, x, true, &leer); out[1] = leer;
      return true;
    }
    case 4: {                                                     // Startkapital: invested[1] - sum(Zahlungen am Starttag)
      if (np != 2 || nout != 1) return false;
      const double s = sl_r_sum(nx, x, 0);
      out[0] = par[1] - s;
      return true;
    }
    case 5: {                                                     // rollierende Renditen, kalendergenau annualisiert
      // seit 1.6.7: Fenster in Jahren (par[2] > 0), D = max(1, round(365.25 Jahre)) Kalendertage; je Endzeile i
      // beginnt das Fenster bei der letzten Zeile j mit day[j] <= day[i] - D (bis 1.6.6 fest min(30, n / 10) Zeilen)
      // Titel: ganze Jahre (Einheit 2), sonst ganze Monate (1), sonst Kalendertage (0)
      if (np != 3) return false;
      const int64_t n = (int64_t) par[1], nr = n > 1 ? n - 1 : 0;
      if (n < 0 || nx != nr + n || nout != n + 5 || !(par[2] > 0) || !std::isfinite(par[2])) return false;
      const double D = std::max(1.0, sl_r_fround(DASH_TAGE_JAHR * par[2], 0));
      const double* day = x + nr;
      for (int64_t i = 0; i < n + 5; ++i) out[i] = SIMLEV_NA;
      out[0] = D; out[1] = 0; out[2] = 0;
      {
        const double m = DASH_MONATE_JAHR * par[2];
        if (m == std::floor(m) && std::fmod(m, (double) DASH_MONATE_JAHR) == 0) {
          out[3] = m / DASH_MONATE_JAHR; out[4] = 2;
        }
        else if (m == std::floor(m)) { out[3] = m; out[4] = 1; }
        else { out[3] = D; out[4] = 0; }
      }
      std::vector<double> g((size_t) n), G((size_t) n);
      if (n > 0) {
        g[0] = 1 + 0.0;
        for (int64_t i = 1; i < n; ++i) g[(size_t) i] = 1 + x[i - 1];
        sl_r_cumprod(n, g.data(), G.data());
      }
      int64_t j = -1, cnt = 0;
      for (int64_t i = 0; i < n; ++i) {
        while (j + 1 < i && day[j + 1] <= day[i] - D) ++j;
        if (j < 0 || !(day[j] <= day[i] - D)) continue;
        if (cnt == 0) out[1] = (double) (i + 1);
        const double a = G[(size_t) i], b = G[(size_t) j], q = a / b;
        const double dd = day[i] - day[j];
        const double e = DASH_TAGE_JAHR / dd, pw = sl_r_pow1(q, e), m1 = pw - 1;
        out[5 + cnt] = m1 * 100;
        ++cnt;
      }
      out[2] = (double) cnt;
      return true;
    }
    case 6: {                                                     // Monatsrenditen (Jahre x 12, zeilenweise)
      if (np != 3) return false;
      const int64_t n = (int64_t) par[1], ny = (int64_t) par[2];
      if (n < 0 || ny < 0 || nx != 3 * n || nout != ny + 12 * ny) return false;
      const double* r = x; const double* yr = x + n; const double* mo = x + 2 * n;
      std::vector<int64_t> key((size_t) n), idx((size_t) n);
      for (int64_t i = 0; i < n; ++i) {
        if (!(mo[i] >= 1 && mo[i] <= 12) || yr[i] != std::floor(yr[i]) || mo[i] != std::floor(mo[i])) return false;
        key[(size_t) i] = (int64_t) yr[i] * 12 + (int64_t) mo[i] - 1;
        idx[(size_t) i] = i;
      }
      std::stable_sort(idx.begin(), idx.end(), [&](int64_t p, int64_t q) { return key[(size_t) p] < key[(size_t) q]; });
      std::vector<double> yrs;
      for (int64_t i = 0; i < n; ++i) {
        const double y = yr[idx[(size_t) i]];
        if (yrs.empty() || yrs.back() != y) yrs.push_back(y);
      }
      if ((int64_t) yrs.size() != ny) return false;
      for (int64_t i = 0; i < ny; ++i) out[i] = yrs[(size_t) i];
      for (int64_t i = 0; i < 12 * ny; ++i) out[ny + i] = SIMLEV_NA;
      std::vector<double> v;
      int64_t row = -1;
      double cury = 0.0;
      for (int64_t i = 0; i < n;) {
        const int64_t k = key[(size_t) idx[(size_t) i]];
        v.clear();
        int64_t e = i;
        for (; e < n && key[(size_t) idx[(size_t) e]] == k; ++e) {
          const double q = r[idx[(size_t) e]];
          v.push_back(1 + q);
        }
        const double y = yr[idx[(size_t) i]];
        if (row < 0 || y != cury) { ++row; cury = y; }
        const double p = sl_r_prod((int64_t) v.size(), v.data(), 0), m1 = p - 1;
        out[ny + 12 * row + (k % 12)] = m1 * 100;
        i = e;
      }
      return true;
    }
    case 7: {                                                     // rollierende Korrelation zweier Renditereihen
      if (np != 2) return false;
      const int64_t m = (int64_t) par[1];
      if (m < 0 || nx != 2 * m || nout != m + 3) return false;
      const int64_t k = std::min<int64_t>(252, m / 4);
      const bool ok = m >= 40 && k >= 10;
      out[0] = (double) k; out[1] = ok ? 1 : 0;
      for (int64_t i = 2; i < m + 3; ++i) out[i] = SIMLEV_NA;
      if (!ok) return true;
      const double* rx = x; const double* ry = x + m;
      std::vector<double> t((size_t) m), c((size_t) m + 1);
      std::vector<double> sx((size_t) (m - k + 1)), sy(sx.size()), sxx(sx.size()), syy(sx.size()), sxy(sx.size());
      auto win = [&](std::vector<double>& o) {
        c[0] = 0;
        sl_r_cumsum(m, t.data(), c.data() + 1);
        for (int64_t j = 0; j <= m - k; ++j) o[(size_t) j] = c[(size_t) (j + k)] - c[(size_t) j];
      };
      for (int64_t i = 0; i < m; ++i) t[(size_t) i] = rx[i];
      win(sx);
      for (int64_t i = 0; i < m; ++i) t[(size_t) i] = ry[i];
      win(sy);
      for (int64_t i = 0; i < m; ++i) t[(size_t) i] = rx[i] * rx[i];
      win(sxx);
      for (int64_t i = 0; i < m; ++i) t[(size_t) i] = ry[i] * ry[i];
      win(syy);
      for (int64_t i = 0; i < m; ++i) t[(size_t) i] = rx[i] * ry[i];
      win(sxy);
      const double kd = (double) k;
      for (int64_t j = 0; j <= m - k; ++j) {
        const double a1 = kd * sxx[(size_t) j], a2 = sx[(size_t) j] * sx[(size_t) j];
        const double b1 = kd * syy[(size_t) j], b2 = sy[(size_t) j] * sy[(size_t) j];
        const double vx = a1 - a2, vy = b1 - b2;
        double rho = SIMLEV_NA;
        if (vx > 0 && vy > 0) {
          const double c1 = kd * sxy[(size_t) j], c2 = sx[(size_t) j] * sy[(size_t) j];
          const double z = c1 - c2, nn = std::sqrt(vx * vy);
          rho = z / nn;
          if (!std::isnan(rho)) rho = rho < -1 ? -1.0 : (rho > 1 ? 1.0 : rho);
        }
        out[3 + j] = rho;
      }
      double ra = SIMLEV_NA;
      if (std::sqrt(sl_r_var(m, rx)) > 0 && std::sqrt(sl_r_var(m, ry)) > 0) {
        sl_ctx cx; sl_ctx_init(&cx);
        int sd0 = 0;
        if (sl_r_cov(&cx, m, 1, rx, 1, ry, 4, 0, 1, &ra, &sd0) != SL_OK) return false;
      }
      out[2] = ra;
      return true;
    }
    case 8: {                                                     // Tagesrenditen in Prozent, kleinste und größte
      if (np != 2) return false;
      const int64_t n = (int64_t) par[1];
      if (n < 0 || nx != n || nout != n + 2) return false;
      for (int64_t i = 0; i < n; ++i) out[i] = x[i] * 100;
      out[n] = rv_dash_ext(n, out, false, nullptr); out[n + 1] = rv_dash_ext(n, out, true, nullptr);
      return true;
    }
    case 9: {                                                     // Verteilung: Klassen wie hist(), Normaldichte
      if (np != 3) return false;
      const int64_t n = (int64_t) par[1], nb = (int64_t) par[2], nbe = nb < 2 ? 2 : nb;
      if (n < 1 || nb < 0 || nx != n + nb || nout != 4 + 2 * nbe - 1 + 200) return false;
      const double* rt = x;
      const double lo = rv_dash_ext(n, rt, false, nullptr), hi = rv_dash_ext(n, rt, true, nullptr);
      double* br = out + 4;
      double* cnt = br + nbe;
      double* xs = cnt + (nbe - 1);
      double* yn = xs + 100;
      if (nb >= 2) for (int64_t i = 0; i < nb; ++i) br[i] = x[n + i];
      else { br[0] = lo; br[1] = hi == lo ? lo + 1 : hi; }
      // Toleranz wie hist.default: fuzz * median(diff) bei mehr als 5 Grenzen, diff(range(x)) bei höchstens 3,
      // sonst kleinste positive Klassenbreite
      std::vector<double> h((size_t) (nbe - 1)), fb((size_t) nbe);
      for (int64_t i = 0; i + 1 < nbe; ++i) h[(size_t) i] = br[i + 1] - br[i];
      double dd;
      if (nbe > 5) { if (sl_r_median(nbe - 1, h.data(), 0, 0, &dd) != SL_OK) return false; }
      else if (nbe <= 3) dd = hi - lo;
      else {
        std::vector<double> hp;
        for (double q : h) if (q > 0) hp.push_back(q);
        dd = rv_dash_ext((int64_t) hp.size(), hp.data(), false, nullptr);
      }
      const double did = 1e-7 * dd;
      fb[0] = br[0] + (-did);
      for (int64_t i = 1; i < nbe; ++i) fb[(size_t) i] = br[i] + did;
      for (int64_t i = 0; i + 1 < nbe; ++i) cnt[i] = 0;
      for (int64_t i = 0; i < n; ++i) {                          // .Call(C_BinCount, x, fuzzybreaks, right = TRUE, TRUE)
        const double v = rt[i];
        if (!std::isfinite(v)) continue;
        int64_t a = 0, b = nbe - 1;
        if (fb[(size_t) a] <= v && (v < fb[(size_t) b] || v == fb[(size_t) b])) {
          while (b - a >= 2) { const int64_t c = (a + b) / 2; if (v > fb[(size_t) c]) a = c; else b = c; }
          cnt[a] += 1;
        }
      }
      const double mu = sl_r_mean(n, rt), va = sl_r_var(n, rt), sd = va != va ? va : (va >= 0 ? std::sqrt(va) : NAN);
      out[0] = mu; out[1] = sd; out[2] = sd > 0 ? 1 : 0; out[3] = br[1] - br[0];
      // seq(lo, hi, length.out = 100) wie seq.default
      if (lo == hi) for (int i = 0; i < 100; ++i) xs[i] = lo;
      else {
        const double del = hi - lo;
        if (std::isfinite(del)) {
          const double by = del / 99;
          xs[0] = lo; xs[99] = hi;
          for (int i = 1; i < 99; ++i) xs[i] = lo + (double) i * by;
        } else {
          const double f4 = lo / 4, t4 = hi / 4, by = (t4 - f4) / 99;
          xs[0] = f4 * 4; xs[99] = t4 * 4;
          for (int i = 1; i < 99; ++i) xs[i] = (f4 + (double) i * by) * 4;
        }
      }
      sl_ctx cx; sl_ctx_init(&cx);
      if (sl_dnorm(&cx, 100, xs, mu, sd, 0, yn) != SL_OK) return false;
      const double nd = (double) n, bw = out[3];
      for (int i = 0; i < 100; ++i) { const double t1 = yn[i] * nd; yn[i] = t1 * bw; }
      return true;
    }
    case 10: {                                                    // Beträge: Einheit und Stellen (format_amount)
      if (np != 2 || nout != 4 * nx) return false;
      const bool s3 = par[1] != 0;
      for (int64_t i = 0; i < nx; ++i) {
        double o[4];
        rv_dash_betrag(x[i], s3, o);
        out[i] = o[0]; out[nx + i] = o[1]; out[2 * nx + i] = o[2]; out[3 * nx + i] = o[3];
      }
      return true;
    }
    case 11: {                                                    // Strategievergleich: Werte, Differenz, Wertung
      if (np != 1 || nx != 8 || nout != 16) return false;
      static const bool lower_better[4] = {false, true, true, false};
      for (int s = 0; s < 2; ++s)
        for (int i = 0; i < 4; ++i) {
          const double v = x[4 * s + i];
          out[4 * s + i] = i < 3 ? (v * 100) : v;
        }
      for (int i = 0; i < 4; ++i) {
        const double a = out[i], b = out[4 + i], d = a - b;
        const bool better = lower_better[i] ? d < 0 : d > 0;
        out[8 + i] = d;
        out[12 + i] = (!std::isfinite(d) || sl_r_fround(d, 2) == 0) ? 0 : (better ? 1 : 2);
      }
      return true;
    }
    case 12: {                                                    // Linien je Vorzeichen mit Übergang an der Nulllinie
      // seit 1.6.7: zwischen zwei endlichen Werten verschiedener Klasse (>= 0 bzw. < 0) ein Punkt auf der Nulllinie,
      // linear in x: t = x_i + (x_{i+1} - x_i) v_i / (v_i - v_{i+1}); beide Linien enthalten ihn. Werte der anderen
      // Klasse und fehlende Werte als NaN (Linie unterbrochen).
      if (np != 2) return false;
      const int64_t m = (int64_t) par[1], cap = m > 0 ? 2 * m - 1 : 0;
      if (m < 0 || nx != 2 * m || nout != 1 + 3 * cap) return false;
      const double* xs = x; const double* v = x + m;
      double* X = out + 1; double* P = X + cap; double* N = P + cap;
      int64_t k = 0;
      for (int64_t i = 0; i < m; ++i) {
        const double vi = v[i];
        X[k] = xs[i];
        P[k] = vi >= 0 ? vi : NAN;
        N[k] = vi < 0 ? vi : NAN;
        ++k;
        if (i + 1 < m && std::isfinite(vi) && std::isfinite(v[i + 1]) && ((vi >= 0) != (v[i + 1] >= 0))) {
          const double t = xs[i] + (xs[i + 1] - xs[i]) * (vi / (vi - v[i + 1]));
          X[k] = t; P[k] = 0.0; N[k] = 0.0;
          ++k;
        }
      }
      for (int64_t i = k; i < cap; ++i) { X[i] = NAN; P[i] = NAN; N[i] = NAN; }
      out[0] = (double) k;
      return true;
    }
    case 13: {                                                    // Ausschnitt der Zielplanung (plot von planning_goal)
      // seit 1.6.7: Gitterwerte von min(goal / 20, sv / 2) bis max(3 goal, 2 sv), bei goal <= 0 von sv / 20 bis 3 sv;
      // nur Werte > 0 (log10); liegt keiner im Ausschnitt, alle Werte > 0. out n: 1 gezeichnet, 0 nicht
      if (np != 4) return false;
      const int64_t n = (int64_t) par[1];
      if (n < 0 || nx != n || nout != n) return false;
      const double goal = par[2], sv = par[3];
      const double lo = goal > 0 ? std::min(goal / GOAL_PLOT_TEIL, sv / 2) : sv / GOAL_PLOT_TEIL;
      const double hi = goal > 0 ? std::max(3 * goal, 2 * sv) : 3 * sv;
      int64_t nk = 0;
      for (int64_t i = 0; i < n; ++i) { const bool k = x[i] >= lo && x[i] <= hi && x[i] > 0; out[i] = k ? 1 : 0; nk += k; }
      if (nk == 0) for (int64_t i = 0; i < n; ++i) out[i] = x[i] > 0 ? 1 : 0;
      return true;
    }
    case 14: {                                                    // Zeile der Linie beim besten Wert (Hebeltabelle)
      // seit 1.6.7: par = (14, n, Richtung 0 größer besser / 1 kleiner besser / 2 ohne); out 1: erste Zeile mit dem
      // größten bzw. kleinsten Wert (1-basiert; NaN zählt nicht), 0 ohne Richtung oder ohne Wert
      if (np != 3) return false;
      const int64_t n = (int64_t) par[1];
      const int r = (int) par[2];
      if (n < 0 || nx != n || nout != 1 || r < 0 || r > 2) return false;
      int64_t best = -1;
      if (r != 2)
        for (int64_t i = 0; i < n; ++i) {
          if (std::isnan(x[i])) continue;
          if (best < 0 || (r == 0 ? x[i] > x[best] : x[i] < x[best])) best = i;
        }
      out[0] = (double) (best + 1);
      return true;
    }
    default:
      return false;
  }
}

// op 56: uebrige Rechnungen des Bootstraps (bootstrap, bootstrap_validate, bootstrap_study, bootstrap_study_metrics,
// .resolve_auto), par[0] = Art (Beschreibung bei research_vec). Rechenfolge wie der R-Rumpf mit denselben Bausteinen:
// sum() und cumprod() ueber sl_r_sum / sl_r_cumprod, ^ ueber sl_r_pow1, quantile() ueber sl_r_quantile (Typ 7),
// round() ueber sl_r_fround, max() wie R (bst_max2), log() ueber sl_r_log1, Blocklaenge ueber rv_block_length (op 31).
static bool rv_boot(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  if (np < 1) return false;
  const int art = (int) par[0];
  if ((double) art != par[0]) return false;
  switch (art) {
    case 0: {                                                     // Gewichte: w / sum(w) * length(w)
      if (np != 1 || nout != nx) return false;
      const double s = sl_r_sum(nx, x, 0), n = (double) nx;
      for (int64_t i = 0; i < nx; ++i) out[i] = x[i] / s * n;
      return true;
    }
    case 1: {                                                     // Versuche, Erfolge, ungueltige, Anteil, Prozent
      if (np != 2) return false;
      const int64_t n = (int64_t) par[1];
      if (n < 0 || nx != 2 * n || nout != 5) return false;
      const double st = sl_r_sum(n, x, 0);
      int64_t nok = 0;
      for (int64_t i = 0; i < n; ++i) if (x[n + i] != 0) ++nok;
      const double ok = (double) nok, null = st - ok, ko = null / st;
      out[0] = st; out[1] = ok; out[2] = null; out[3] = ko; out[4] = 100 * ko;
      return true;
    }
    case 2: {                                                     // haeufigste Laenge, bei Gleichstand die kleinste
      if (np != 1 || nx < 1 || nout != 1) return false;
      std::vector<double> v(x, x + nx);
      std::sort(v.begin(), v.end());
      double best = v[0];
      int64_t nbest = 0;
      for (int64_t i = 0; i < nx;) {
        int64_t j = i;
        while (j < nx && v[(size_t) j] == v[(size_t) i]) ++j;
        if (j - i > nbest) nbest = j - i, best = v[(size_t) i];
        i = j;
      }
      out[0] = best;
      return true;
    }
    case 3: {                                                     // Kennzahlen: Drawdown-Quantile 0,5/0,9, Handel
      if (np != 4 || nout != 4) return false;
      const int64_t nd = (int64_t) par[1], nb = (int64_t) par[2], ns = (int64_t) par[3];
      if (nd < 0 || nb < 0 || ns < 0 || nx != nd + nb + ns) return false;
      bool na = false;
      for (int64_t i = 0; i < nd; ++i) if (x[i] != x[i]) { na = true; break; }
      out[0] = out[1] = SIMLEV_NA; out[3] = na ? 1 : 0;
      if (!na && nd > 0) {
        const double p[2] = {0.5, 0.9};
        if (sl_r_quantile(nd, x, 2, p, 7, out) != SL_OK) return false;
      }
      out[2] = sl_r_sum(nb, x + nd, 0) + sl_r_sum(ns, x + nd + nb, 0);
      return true;
    }
    case 4: {                                                     // Niveau einer Rate in Prozent p. a. ueber Kalendertage
      if (np != 2) return false;
      const int64_t m = (int64_t) par[1];
      if (m < 0 || nx != 2 * m + 1 || nout != m + 1) return false;
      const double* t = x + m;
      std::vector<double> f((size_t) m + 1);
      f[0] = 1;
      for (int64_t i = 0; i < m; ++i) f[(size_t) i + 1] = sl_r_pow1(1 + x[i] / 100, (t[i + 1] - t[i]) / 365.25);
      sl_r_cumprod(m + 1, f.data(), out);
      return true;
    }
    case 5: {                                                     // automatische Blocklaenge (.resolve_auto)
      if (np != 4 || nout != 1) return false;
      const int64_t T = (int64_t) par[1], k = (int64_t) par[2];
      const int spalte = (int) par[3];
      if (T < 0 || k < 1 || nx != T * k || (spalte != 0 && spalte != 1)) return false;
      std::vector<double> l((size_t) nx), b((size_t) (2 * k));
      for (int64_t i = 0; i < nx; ++i) l[(size_t) i] = sl_r_log1(x[i]);
      double mx = 0;
      for (int tr = 0; tr < 2; ++tr) {
        rv_block_length(T, k, l.data(), tr, true, b.data());
        for (int64_t j = 0; j < k; ++j) {
          const double v = b[(size_t) (2 * j + spalte)];
          mx = (tr == 0 && j == 0) ? v : bst_max2(mx, v);
        }
      }
      out[0] = bst_max2(1.0, sl_r_fround(mx, 0));
      return true;
    }
    case 6: {                                                     // Stichprobenmittel (Mittelregel), Drift garch
      if (np != 1 || nout != 1 || nx < 1) return false;
      out[0] = slc_mean_ix(nx, x, NULL);
      return true;
    }
    case 7: {                                                     // Prüfung des Verfahrens reset (sl_boot_reset_check)
      if (np != 3 || nout != 3) return false;
      const int64_t n = (int64_t) par[1], k = (int64_t) par[2];
      if (n < 0 || k < 0 || n > INT32_MAX || k > INT32_MAX || nx != n * k) return false;
      int code = 0, row = 0, col = 0;
      if (sl_boot_reset_check(nullptr, (int) n, (int) k, x, nullptr, &code, &row, &col) != SL_OK) return false;
      out[0] = code; out[1] = row; out[2] = col;
      return true;
    }
    default:
      return false;
  }
}

// op 57: uebrige Rechnungen der Entnahme (withdrawal_rule, withdrawal_simulation, withdrawal_max_rate, .annual_real,
// summary(), print() eines Horizonts, .wd_tariff_par), par[0] = Art (Beschreibung bei research_vec). Rechenfolge wie
// der R-Rumpf mit denselben Bausteinen: sum() ueber sl_r_sum, prod() ueber sl_r_prod, ^ ueber sl_r_pow1, mean() ganzer
// Zahlen ueber sl_r_mean_int, median() ueber sl_r_median, quantile() ueber sl_r_quantile (Typ 7), max() wie R
// (bst_max2), pmax() mit fester Zahl (bst_pmax), min(na.rm = TRUE) wie R (erster kleinster Wert).
static bool rv_wd(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  if (np < 1) return false;
  const int art = (int) par[0];
  if ((double) art != par[0]) return false;
  switch (art) {
    case 0: {                                                     // exp_return-Standard aus stock_share
      if (np != 2 || nx != 0 || nout != 1) return false;
      const double s = par[1];
      out[0] = 5.0 * s / 100 + 1.9 * (1 - s / 100);
      return true;
    }
    case 1: {                                                     // Anschaffungskosten der offenen Lots
      if (np < 3) return false;
      const int64_t na = (int64_t) par[1];
      if (na < 0 || np != 3 + na || nout != 2) return false;
      int64_t nl = 0;
      for (int64_t a = 0; a < na; ++a) {
        const double v = par[3 + a];
        if (!(v >= 0) || v != std::floor(v)) return false;
        nl += (int64_t) v;
      }
      if (nx != 3 * nl + na) return false;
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
    case 2: {                                                     // Anschaffungskosten aus Einzahlungen
      if (np != 3 || nout != 2) return false;
      std::vector<double> f((size_t) nx);
      for (int64_t i = 0; i < nx; ++i) f[(size_t) i] = bst_pmax(x[i], 0);
      const double inv = par[1] + sl_r_sum(nx, f.data(), 0);
      out[0] = inv; out[1] = 100 * inv / par[2];
      return true;
    }
    case 3: {                                                     // alle gleich mit Toleranz (wie all(), NA moeglich)
      if (np != 2 || nx < 1 || nout != 2) return false;
      bool falsch = false, na = false;
      for (int64_t i = 0; i < nx; ++i) {
        const double d = std::fabs(x[i] - x[0]);
        if (d != d) na = true; else if (!(d < par[1])) falsch = true;
      }
      out[0] = falsch ? 0 : (na ? SIMLEV_NA : 1);
      out[1] = x[0] / 2;
      return true;
    }
    case 4: {                                                     // Rest des Sparer-Pauschbetrags im ersten Planjahr
      if (np != 3 || nx != 0 || nout != 2) return false;
      const bool used = par[2] > 0;
      out[0] = used ? bst_max2(0, par[1] - par[2]) : -1;
      out[1] = used ? 1 : 0;
      return true;
    }
    case 5: {                                                     // Inflation p. a. als Faktor je Periode
      if (np != 3 || nx != 0 || nout != 1) return false;
      out[0] = sl_r_pow1(1 + par[1] / 100, 1 / par[2]);
      return true;
    }
    case 6: {                                                     // Einkommen je Planjahr
      if (np != 3 || nout < 0) return false;
      const int64_t n = (int64_t) par[2];
      if (n < 0 || nx != 3 * n || par[1] != (double) nout) return false;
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
    case 7: {                                                     // Erschoepfungsjahr, Erfolg bis zum Horizont
      if (np != 4) return false;
      const double ppy = par[1];
      const int64_t m = (int64_t) par[2];
      const bool mit_h = par[3] != 0;
      if (m < 0 || nx != (mit_h ? 2 * m : m) || nout != (mit_h ? 4 * m : m)) return false;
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
    case 8: {                                                     // Schritt der Bisektion
      if (np != 2 || nx != 2 || nout != 2) return false;
      out[0] = (x[1] - x[0] > par[1]) ? 1 : 0;
      out[1] = (x[0] + x[1]) / 2;
      return true;
    }
    case 9: {                                                     // Pfade, deren Horizont das Jahr y enthaelt
      if (np != 2 || nout != nx) return false;
      for (int64_t i = 0; i < nx; ++i) out[i] = x[i] >= par[1] ? 1 : 0;
      return true;
    }
    case 10: {                                                    // min(x, na.rm = TRUE)
      if (np != 1 || nout != 2) return false;
      double s = INFINITY;
      bool upd = false;
      for (int64_t i = 0; i < nx; ++i) {
        if (x[i] != x[i]) continue;
        if (!upd || x[i] < s) { s = x[i]; upd = true; }
      }
      out[0] = s; out[1] = upd ? 0 : 1;
      return true;
    }
    case 11: {                                                    // Kennzahlen gezogener Laufzeiten
      if (np != 1 || nx < 1 || nout != 5) return false;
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
    case 12: {                                                    // Kirchensteuer als Anteil (NaN = keine Angabe)
      if (np != 2 || nx != 0 || nout != 1) return false;
      const double ct = par[1];
      out[0] = (ct == ct && ct > 0) ? ct / 100 : 0;
      return true;
    }
    case 13: {                                                    // Satz der Abgeltungsteuer mit Kirchensteuer
      if (np != 2 || nx != 0 || nout != 1) return false;
      out[0] = 0.25 / (1 + 0.25 * par[1]);
      return true;
    }
    case 14: {                                                    // reale Renditen bzw. Jahresprodukte
      if (np != 4) return false;
      const int64_t nr = (int64_t) par[1], nc = (int64_t) par[2], ppy = (int64_t) par[3];
      if (nr < 0 || nc < 0 || ppy < 1 || nx != 2 * nr * nc) return false;
      const int64_t ny = ppy == 1 ? nr : nr / ppy;
      if (nout != ny * nc) return false;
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
    case 15: {                                                    // Konsumzeilen der Zusammenfassung (seit 1.6.7)
      if (np != 2 || nx != 0) return false;
      const int64_t last = (int64_t) par[1];
      if ((double) last != par[1] || last < 1) return false;
      int64_t m = 0;
      std::vector<double> y{1.0};
      for (int64_t j = 10; j < last; j += 10) y.push_back((double) j);
      if (last > 1) y.push_back((double) last);
      m = (int64_t) y.size();
      if (nout < m + 1) return false;
      out[0] = (double) m;
      for (int64_t i = 0; i < nout - 1; ++i) out[i + 1] = i < m ? y[(size_t) i] : 0.0;
      return true;
    }
    default:
      return false;
  }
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

static bool rv_dep(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  if (np < 1) return false;
  const int art = (int) par[0];
  if ((double) art != par[0]) return false;
  switch (art) {
    case 0: {                                                     // .pobs: rank(x, "average") / (n + 1)
      if (np != 1 || nout != nx) return false;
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
    case 1: {                                                     // Vergleich mit einer Schwelle: 0 x >= s, 1 x < s
      if (np != 3 || nout != nx || !(par[2] == 0 || par[2] == 1)) return false;
      for (int64_t i = 0; i < nx; ++i)
        out[i] = x[i] != x[i] ? SIMLEV_NA : ((par[2] == 0 ? x[i] >= par[1] : x[i] < par[1]) ? 1.0 : 0.0);
      return true;
    }
    case 2: {                                                     // cut(x, breaks) als Code (0 = NA)
      if (np != 5) return false;
      const int64_t n = (int64_t) par[1], nb = (int64_t) par[2];
      if (n < 0 || nb < 0 || nx != n + nb || nout != n) return false;
      std::vector<double> b(x + n, x + n + nb);
      std::sort(b.begin(), b.end());
      sl_r_bincode(n, x, nb, b.data(), par[3] != 0, par[4] != 0, out);
      for (int64_t i = 0; i < n; ++i) if (out[i] != out[i]) out[i] = 0;
      return true;
    }
    case 3: {                                                     // Zeilen je Klasse 1..nl (Code 0 = NA zaehlt nicht)
      if (np != 2) return false;
      const int64_t nl = (int64_t) par[1];
      if (nl < 0 || nout != nl) return false;
      for (int64_t j = 0; j < nl; ++j) out[j] = 0;
      for (int64_t i = 0; i < nx; ++i) {
        const double c = x[i];
        if (c >= 1 && c <= (double) nl && c == std::floor(c)) out[(int64_t) c - 1] += 1;
      }
      return true;
    }
    case 4: {                                                     // max(sd(y), 1e-12) wie R
      if (np != 1 || nout != 1) return false;
      const double s = rv_sd(nx, x);
      out[0] = s != s ? s : (s >= DEP_S_MIN ? s : DEP_S_MIN);
      return true;
    }
    case 5: {                                                     // min(max(2, Blocklaenge von |y - mean(y)|), n / 10)
      if (np != 1 || nout != 1) return false;
      double pw[2];
      rv_block_length(nx, 1, x, 1, false, pw);
      double b = pw[0];
      if (b == b) b = b > 2 ? b : 2.0;
      const double h = (double) nx / 10;
      out[0] = b != b ? b : (h < b ? h : b);
      return true;
    }
    case 6: {                                                     // log(M) bzw. diff(log(M)) je Spalte
      if (np != 4) return false;
      const int64_t nr = (int64_t) par[1], nc = (int64_t) par[2];
      const bool dif = par[3] != 0;
      if (nr < 0 || nc < 0 || nx != nr * nc || nout != (dif ? (nr > 0 ? nr - 1 : 0) * nc : nr * nc)) return false;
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
    case 7: {                                                     // Laeufe von TRUE mit Laenge >= min_run (rle)
      if (np != 2 || nout != 1 + 3 * nx) return false;
      const double mr = par[1];
      int64_t m = 0, i = 0;
      double* st = out + 1; double* en = out + 1 + nx; double* ln = out + 1 + 2 * nx;
      for (int64_t q = 1; q < nout; ++q) out[q] = 0;
      while (i < nx) {
        int64_t j = i;
        while (j + 1 < nx && (x[j + 1] != 0) == (x[i] != 0)) ++j;
        const double len = (double) (j - i + 1);
        if (x[i] != 0 && len >= mr) { st[m] = (double) (i + 1); en[m] = (double) (j + 1); ln[m] = len; ++m; }
        i = j + 1;
      }
      out[0] = (double) m;
      return true;
    }
    case 8: {                                                     // Vine: loglik, Parameter, AIC, BIC
      if (np != 3 || nout != 4) return false;
      const int64_t ne = (int64_t) par[1];
      if (ne < 0 || nx != 2 * ne) return false;
      const double ll = sl_r_sum(ne, x, 0);
      slc_sum k = 0;
      for (int64_t i = 0; i < ne; ++i) k += x[ne + i];
      out[0] = ll; out[1] = k;
      out[2] = 2 * k - 2 * ll;
      out[3] = sl_r_log1(par[2]) * k - 2 * ll;
      return true;
    }
    case 9: {                                                     // Viterbi-Pfad aus lB, log(A), log(p0)
      if (np != 3) return false;
      const int64_t T = (int64_t) par[1], k = (int64_t) par[2];
      if (T < 1 || k < 1 || T > INT_MAX || k > INT_MAX || nx != T * k + k * k + k || nout != T + 1) return false;
      std::vector<double> lA((std::size_t) (k * k)), lp((std::size_t) k);
      for (int64_t q = 0; q < k * k; ++q) lA[(std::size_t) q] = sl_r_log1(x[T * k + q]);
      for (int64_t q = 0; q < k; ++q) lp[(std::size_t) q] = sl_r_log1(x[T * k + k * k + q]);
      bool nan = false;
      for (int64_t q = 0; q < T * k && !nan; ++q) nan = x[q] != x[q];
      for (double v : lA) nan = nan || v != v;
      for (double v : lp) nan = nan || v != v;
      for (int64_t t = 0; t < T; ++t) out[t] = 0;
      out[T] = nan ? 1.0 : 0.0;
      if (nan) return true;
      std::vector<int32_t> path((std::size_t) T);
      sl_ctx cx; sl_ctx_init(&cx);
      if (sl_hmm_viterbi(&cx, (int) T, (int) k, x, lA.data(), lp.data(), path.data()) != SL_OK) return false;
      for (int64_t t = 0; t < T; ++t) out[t] = path[(std::size_t) t];
      return true;
    }
    case 10: {                                                    // which.max (1-basiert, 0 = kein Wert)
      if (np != 1 || nout != 1) return false;
      int64_t w = -1;
      for (int64_t i = 0; i < nx; ++i) if (x[i] == x[i] && (w < 0 || x[i] > x[w])) w = i;
      out[0] = (double) (w + 1);
      return true;
    }
    case 11: {                                                    // cut(seq_len(T), k): Klassen, Code 1 = cut scheitert
      if (np != 3) return false;
      const int64_t T = (int64_t) par[1];
      const double k = par[2];
      if (T < 0 || nx != 0 || nout != T + 1) return false;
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
    case 12: {                                                    // order(x) (stabil, fehlende zuletzt)
      if (np != 1 || nout != nx) return false;
      std::vector<int64_t> o((std::size_t) nx);
      int64_t no = 0;
      const int dec = 0;
      if (nx > 0 && (sl_r_order(nx, 1, x, &dec, 1, o.data(), &no) != SL_OK || no != nx)) return false;
      for (int64_t i = 0; i < nx; ++i) out[i] = (double) o[(std::size_t) i];
      return true;
    }
    case 13: {                                                    // min() bzw. max() wie R
      if (np != 2 || nout != 1 || !(par[1] == 0 || par[1] == 1)) return false;
      out[0] = rv_dep_rminmax(nx, x, par[1] != 0);
      return true;
    }
    default:
      return false;
  }
}

// op 59: uebrige Rechnungen von deep_analysis, data_prep und den gemeinsamen Hilfen, par[0] = Art (Beschreibung bei
// research_vec). Bausteine wie in R: x ^ y ueber sl_r_pow1, .cagr_q ueber sl_cagr_q, sum() ueber sl_r_sum, colMeans()
// ueber sl_r_colsums, cummax() ueber sl_r_cummax, min()/max() wie R ueber rv_dep_rminmax; Bedingungen mit && wie R
// (FALSE vor NA).
static bool rv_da(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  if (np < 1) return false;
  const int art = (int) par[0];
  if ((double) art != par[0]) return false;
  switch (art) {
    case 0: {                                                     // .da_deflate: Faktor und reale Reihen
      if (np != 6) return false;
      const int64_t n = (int64_t) par[1], nc = (int64_t) par[2], nw = (int64_t) par[3], nf = (int64_t) par[4];
      if (n < 1 || !(nc == 0 || nc == n) || !(nw == 0 || nw == n) || !(nf == 0 || nf == n) ||
          nx != 2 * n + nc + nw + nf || nout != 2 + 2 * n + nw + nf) return false;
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
    case 1: {                                                     // .da_mwrr: CAGR oder Eingaben von .xirr_rate
      if (np != 4) return false;
      const int64_t n = (int64_t) par[1], nf = (int64_t) par[2];
      if (n < 0 || nf < 0 || nx != 2 * n + nf || nout != 5 + 2 * n) return false;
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
    case 2: {                                                     // sum(buys) + sum(sells)
      if (np != 2 || nout != 1) return false;
      const int64_t nb = (int64_t) par[1];
      if (nb < 0 || nb > nx) return false;
      out[0] = sl_r_sum(nb, x, 0) + sl_r_sum(nx - nb, x + nb, 0);
      return true;
    }
    case 3: {                                                     // colMeans(M[, 1:12], na.rm = TRUE)
      if (np != 2) return false;
      const int64_t nr = (int64_t) par[1];
      if (nr < 0 || nout != 12 || nx != 12 * nr) return false;
      sl_r_colsums(nr, 12, x, 1, 1, out);
      return true;
    }
    case 4: {                                                     // v / cummax(v) - 1
      if (np != 1 || nout != nx) return false;
      sl_r_cummax(nx, x, out);
      for (int64_t i = 0; i < nx; ++i) out[i] = x[i] / out[i] - 1;
      return true;
    }
    case 5: {                                                     // Zeitraum von series_align
      if (np != 7 || nout != 2) return false;
      const int64_t k = (int64_t) par[1], ns = (int64_t) par[2], ne = (int64_t) par[3];
      if (k < 1 || ns < 0 || ne < 0 || nx != 2 * k + ns + ne) return false;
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
    case 6: {                                                     // Bezugszeile von series_deflate
      if (np != 3 || nout != 2) return false;
      const int64_t n = (int64_t) par[1], nb = (int64_t) par[2];
      if (n < 0 || !(nb == 0 || nb == 1) || nx != 2 * n + nb) return false;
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
    case 7: {                                                     // Preisindex vor seinem ersten Datum NA
      if (np != 3) return false;
      const int64_t n = (int64_t) par[1], m = (int64_t) par[2];
      if (n < 0 || m < 0 || nx != 2 * n + m || nout != n + 2) return false;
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
    case 8: {                                                     // which.min bzw. which.max (1-basiert, 0 = keiner)
      if (np != 2 || nout != 1 || !(par[1] == 0 || par[1] == 1)) return false;
      const bool mx = par[1] != 0;
      int64_t w = -1;
      for (int64_t i = 0; i < nx; ++i)
        if (x[i] == x[i] && (w < 0 || (mx ? x[i] > x[w] : x[i] < x[w]))) w = i;
      out[0] = (double) (w + 1);
      return true;
    }
    case 9: {                                                     // v[-1] / v[-n] - 1
      if (np != 1 || nout != (nx > 0 ? nx - 1 : 0)) return false;
      for (int64_t i = 0; i + 1 < nx; ++i) out[i] = x[i + 1] / x[i] - 1;
      return true;
    }
    case 10: {                                                    // length(b) > 0 && mean(b) >= Schwelle
      if (np != 2 || nout != 1) return false;
      int64_t s = 0;
      for (int64_t i = 0; i < nx; ++i) s += x[i] != 0 ? 1 : 0;
      out[0] = nx > 0 && rv_mean_cnt(s, nx) >= par[1] ? 1.0 : 0.0;
      return true;
    }
    default:
      return false;
  }
}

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

// Kalenderjahr, Monat und Tag eines Datums (Tage seit 1970-01-01; Bruchteile wie format() abgerundet)
static void rv_oa_ymd(double day, int64_t* y, int* m, int* d) {
  sl_r_civil_from_days((int64_t) std::floor(day), y, m, d);
}

static bool rv_optat(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  if (np < 1) return false;
  const int art = (int) par[0];
  if ((double) art != par[0]) return false;
  switch (art) {
    case 0: {                                                     // Verweis auf op 59 Art 9 (v[-1] / v[-n] - 1)
      if (np != 1) return false;
      const double p9[1] = {9.0};
      return rv_da(nx, x, 1, p9, nout, out);
    }
    case 1: {                                                     // Bereiche wie cutb() von signal_analysis
      if (np != 4) return false;
      const int64_t n = (int64_t) par[1], nb = (int64_t) par[3];
      const double k = par[2];
      if (n < 1 || nb < 0 || nx != n + nb || nout != 3 + 2 * n + nb || !(nb > 0 || k >= 1)) return false;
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
          sl_r_seq_out(0.0, 1.0, np1, p.data());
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
    case 2: {                                                     // ppy aus den Daten: (nr - 1) / Spanne in Jahren
      if (np != 2 || nout != 1) return false;
      const double lo = rv_dep_rminmax(nx, x, false), hi = rv_dep_rminmax(nx, x, true);
      out[0] = (par[1] - 1) / ((hi - lo) / 365.25);
      return true;
    }
    case 3: {                                                     // result_heatmap: Jahresenden
      if (np != 3) return false;
      const int64_t m = (int64_t) par[1];
      if (m < 1 || nx != 3 * m || nout != 2 * m + 6) return false;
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
    case 4: {                                                     // result_heatmap: Matrix und Zusammenfassung
      if (np != 4) return false;
      const int64_t k = (int64_t) par[1], ny = (int64_t) par[2], H = (int64_t) par[3];
      if (k < 1 || ny < 1 || H < 1 || H > ny || nx != 2 * k || nout != ny * H + 5 * H + ny + 1) return false;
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
    case 5: {                                                     // Resampling: colMeans(wb), w / sum(w)
      if (np != 3) return false;
      const int64_t B = (int64_t) par[1], N = (int64_t) par[2];
      if (B < 1 || N < 1 || nx != B * N || nout != N) return false;
      sl_r_colsums(B, N, x, 0, 1, out);
      const double sm = sl_r_sum(N, out, 0);
      for (int64_t j = 0; j < N; ++j) out[j] = out[j] / sm;
      return true;
    }
    case 6: {                                                     // portfolio_rolling: Termine und Fensteranfang
      if (np != 4) return false;
      const int64_t n = (int64_t) par[1], m = (int64_t) par[2];
      if (n < 1 || m < 0 || nx != n + m || nout != 1 + 2 * m) return false;
      const double* d = x; const double* rows = x + n;
      for (int64_t q = 0; q < nout; ++q) out[q] = 0;
      const double wd = sl_r_fround(par[3] * 365.25, 0);
      const double first_ok = d[0] + wd;
      std::vector<double> xs;
      double* kept = out + 1; double* lo = out + 1 + m;
      int64_t kk = 0;
      for (int64_t i = 0; i < m; ++i) {
        const int64_t r = (int64_t) rows[i];
        if (r < 1 || r > n) return false;
        if (d[r - 1] >= first_ok) { kept[kk++] = (double) r; xs.push_back(d[r - 1] - wd); }
      }
      if (kk > 0) sl_r_findinterval(n, d, kk, xs.data(), 0, 0, 0, lo);
      for (int64_t i = 0; i < kk; ++i) lo[i] = lo[i] + 1;
      out[0] = (double) kk;
      return true;
    }
    case 7: {                                                     // portfolio_rolling: Gewichte je Termin, Umschlag
      if (np != 3) return false;
      const int64_t m = (int64_t) par[1], N = (int64_t) par[2];
      if (m < 1 || N < 1 || nx != m * N || nout != 1 + m * N + m) return false;
      const double eq = 1.0 / (double) N;
      out[0] = eq;
      double* M = out + 1;
      for (int64_t i = 0; i < m; ++i) {
        bool na = false;
        for (int64_t j = 0; j < N; ++j) if (x[i + m * j] != x[i + m * j]) na = true;
        for (int64_t j = 0; j < N; ++j) M[i + m * j] = na ? eq : x[i + m * j];
      }
      std::vector<double> A((size_t) (m * N));
      for (int64_t i = 0; i < m; ++i)
        for (int64_t j = 0; j < N; ++j) A[(size_t) (i + m * j)] = std::fabs(M[i + m * j] - (i == 0 ? eq : M[i - 1 + m * j]));
      if (sl_r_rowsums(m, N, A.data(), 0, 0, out + 1 + m * N) != 0) return false;
      return true;
    }
    default:
      return false;
  }
}

// op 61: uebrige Rechnungen von overfitting, param_search und sensitivity, par[0] = Art (Beschreibung bei research_vec).
// Bausteine wie in R: order() und sort() ueber sl_r_order, median() ueber sl_r_median, mean() logischer Werte ueber
// sl_r_mean_int, sum() ueber sl_r_sum, Vergleich mit Toleranz ueber sl_near_eq3 (wie .near_eq), which.max wie op 59
// Art 8 (erster Hoechstwert, NA/NaN uebergangen).
static const double SL_LS_STUECK = 1e-9;          // Stueckzahl der Einmalanlage konstant: |u - u[1]| <= 1e-9 max(1, |u[1]|)
static const double SL_LEV_MIN = 1e-8;            // Hebelreihe: Werte <= 0 als 1e-8 (Kurs muss positiv sein)

// mean() eines logischen Vektors (Werte 0/1): ganzzahlige Summe / n, leer NaN
static double rv_ofps_mean_lgl(const std::vector<int64_t>& b) {
  return sl_r_mean_int((int64_t) b.size(), b.empty() ? nullptr : b.data());
}

static bool rv_ofps(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  if (np < 1) return false;
  const int art = (int) par[0];
  if ((double) art != par[0]) return false;
  switch (art) {
    case 0: {                                                     // Spalten mit mindestens einem endlichen Wert
      if (np != 3) return false;
      const int64_t n = (int64_t) par[1], N = (int64_t) par[2];
      if (n < 0 || N < 0 || nx != n * N || nout != N + 1) return false;
      int64_t m = 0;
      for (int64_t q = 0; q < nout; ++q) out[q] = 0;
      for (int64_t j = 0; j < N; ++j) {
        bool fin = false;
        for (int64_t i = 0; i < n && !fin; ++i) fin = std::isfinite(x[i + n * j]);
        if (fin) out[1 + m++] = (double) (j + 1);
      }
      out[0] = (double) m;
      return true;
    }
    case 1: {                                                     // R - risk_free / 100 / ppy
      if (np != 3 || nout != nx) return false;
      const double rf = par[1] / 100 / par[2];
      for (int64_t i = 0; i < nx; ++i) out[i] = x[i] - rf;
      return true;
    }
    case 2: {                                                     // overfit_pbo: Regression ja/nein, NA, pbo, prob_loss
      if (np != 2 || nout != 4) return false;
      const int64_t C = (int64_t) par[1];
      if (C < 0 || nx != 3 * C) return false;
      const double* lam = x; const double* isb = x + C; const double* oosb = x + 2 * C;
      int64_t nok = 0, nbad = 0;
      std::vector<int64_t> le, lo;
      for (int64_t c = 0; c < C; ++c) {
        if (isb[c] == isb[c] && oosb[c] == oosb[c]) ++nok;
        if (lam[c] != lam[c]) { ++nbad; continue; }
        le.push_back(lam[c] <= 0 ? 1 : 0);
        if (oosb[c] == oosb[c]) lo.push_back(oosb[c] < 0 ? 1 : 0);
      }
      out[0] = nok >= 2 ? 1.0 : 0.0;
      out[1] = (double) nbad;
      out[2] = le.empty() ? SIMLEV_NA : rv_ofps_mean_lgl(le);
      out[3] = lo.empty() ? SIMLEV_NA : rv_ofps_mean_lgl(lo);
      return true;
    }
    case 3: {                                                     // Druck von overfit_pbo
      if (np != 5 || nout != 3) return false;
      const int64_t nl = (int64_t) par[1], nb = (int64_t) par[2];
      if (nl < 0 || nb < 0 || nx != nl + 2 * nb) return false;
      const double pb = par[3];
      out[0] = std::sqrt(pb * (1 - pb) / par[4]);
      if (sl_r_median(nl, x, 1, 0, out + 1) == SL_ENOMEM) return false;
      const double* ob = x + nl; const double* om = ob + nb;
      std::vector<int64_t> b;
      for (int64_t i = 0; i < nb; ++i)
        if (ob[i] == ob[i] && om[i] == om[i]) b.push_back(ob[i] > om[i] ? 1 : 0);
      out[2] = rv_ofps_mean_lgl(b);
      return true;
    }
    case 4: {                                                     // Histogramm der Logits (Grafik)
      if (np != 2) return false;
      const int64_t nb = (int64_t) par[1];
      if (nb < 1 || nout != 4 + nb) return false;
      double lo = -1.0, hi = 1.0;
      if (nx > 0) {
        lo = hi = x[0];
        for (int64_t i = 1; i < nx; ++i) { if (x[i] < lo) lo = x[i]; if (x[i] > hi) hi = x[i]; }
      }
      if (lo == hi) { lo -= 0.5; hi += 0.5; }
      const double bw = (hi - lo) / (double) nb;
      double* cnt = out + 4;
      for (int64_t k = 0; k < nb; ++k) cnt[k] = 0;
      for (int64_t i = 0; i < nx; ++i) {
        double f = std::floor((x[i] - lo) / bw);
        int64_t k = f < 0 ? 0 : f > (double) (nb - 1) ? nb - 1 : (int64_t) f;
        cnt[k] += 1;
      }
      double mx = 0;
      for (int64_t k = 0; k < nb; ++k) if (cnt[k] > mx) mx = cnt[k];
      out[0] = lo; out[1] = hi; out[2] = bw; out[3] = mx > 1 ? mx : 1.0;
      return true;
    }
    case 5: case 6: {                                             // sort() bzw. order(v, decreasing, na.last)
      const bool srt = art == 5;
      if (np != (srt ? 1 : 3) || nout != (srt ? nx : nx + 2)) return false;
      const int dec = srt ? 0 : (par[1] != 0 ? 1 : 0);
      const int nal = srt ? -1 : (int) par[2];
      if (!(nal == 1 || nal == 0 || nal == -1)) return false;
      std::vector<int64_t> o((size_t) (nx > 0 ? nx : 1));
      int64_t m = 0;
      if (nx > 0 && sl_r_order(nx, 1, x, &dec, nal, o.data(), &m) != 0) return false;
      if (srt) {
        if (m != nx) return false;                                // sort(): nur ohne NA
        for (int64_t i = 0; i < nx; ++i) out[i] = x[o[i] - 1];
        return true;
      }
      int64_t k = 0;
      for (int64_t i = 0; i < nx; ++i) if (x[i] == x[i]) ++k;
      for (int64_t q = 0; q < nout; ++q) out[q] = 0;
      out[0] = (double) m; out[1] = (double) k;
      for (int64_t i = 0; i < m; ++i) out[2 + i] = (double) o[i];
      return true;
    }
    case 7: {                                                     // bester Hebel: which.max und Gleichstand
      if (np != 2 || nout != 2) return false;
      int64_t w = -1;
      for (int64_t i = 0; i < nx; ++i)
        if (x[i] == x[i] && (w < 0 || x[i] > x[w])) w = i;
      out[0] = (double) (w + 1); out[1] = 0;
      if (w < 0) return true;
      int64_t k = 0;
      for (int64_t i = 0; i < nx; ++i) if (sl_near_eq3(x[i], x[w], par[1]) == 1) ++k;
      out[1] = k > 1 ? 1.0 : 0.0;
      return true;
    }
    case 8: {                                                     // Hebelreihe: Werte <= 0 als SL_LEV_MIN
      if (np != 1 || (nout != nx + 1 && nout != nx + 2)) return false;
      bool le = false, na = false;
      for (int64_t i = 0; i < nx; ++i) {
        if (x[i] != x[i]) na = true;
        else if (x[i] <= 0) le = true;
        out[i] = x[i] <= 0 ? SL_LEV_MIN : x[i];
      }
      out[nx] = !le && na ? 1.0 : 0.0;
      if (nout == nx + 2) out[nx + 1] = le ? 1.0 : 0.0;          // seit 1.6.7: Knock-out (ein Wert <= 0)
      return true;
    }
    case 9: {                                                     // planning_lumpsum_vs_dca: Stueckzahl konstant, DCA-Ende
      if ((np != 3 && np != 4) || nout != 2) return false;
      const int64_t A = (int64_t) par[1], m = (int64_t) par[2];
      if (A < 0 || m < 1 || nx != 2 * A * m + 4 * A + 3) return false;
      // seit 1.6.7 par[3] = 1: Naeherung erzwingen (Liquidation mit Kosten am Horizont, die die Stueckzahlen der
      // Einmalanlage nicht zeigen)
      bool cst = !(np == 4 && par[3] == 1);
      std::vector<double> u((size_t) m);
      for (int64_t a = 0; a < A; ++a) {
        const double* w = x + 2 * m * a; const double* p = w + m;
        bool ok = true;
        for (int64_t i = 0; i < m; ++i) { u[i] = w[i] / p[i]; if (!std::isfinite(u[i])) ok = false; }
        if (ok) {
          const double t = SL_LS_STUECK * (std::fabs(u[0]) > 1 ? std::fabs(u[0]) : 1.0);
          for (int64_t i = 0; i < m && ok; ++i) ok = std::fabs(u[i] - u[0]) <= t;
        }
        if (!ok) cst = false;
      }
      const double* s = x + 2 * m * A; const double* e = s + 4 * A;
      out[0] = cst ? 1.0 : 0.0;
      if (cst) {
        std::vector<double> v((size_t) (A > 0 ? A : 1));
        for (int64_t a = 0; a < A; ++a) v[a] = s[4 * a] / s[4 * a + 1] * s[4 * a + 2] + s[4 * a + 3];
        out[1] = sl_r_sum(A, v.data(), 0);
      } else {
        out[1] = e[0] * e[1] / e[2];
      }
      return true;
    }
    case 10: {                                                    // a / b bzw. a / b - 1
      if (np != 2 || nx % 2 != 0 || nout != nx / 2) return false;
      const int64_t n = nx / 2;
      for (int64_t i = 0; i < n; ++i) out[i] = par[1] != 0 ? x[i] / x[n + i] - 1 : x[i] / x[n + i];
      return true;
    }
    case 13: {                                                    // planning_lumpsum_vs_dca: Starttermine
      // seit 1.6.7: jeder Monatserste des Kalenders ab dem ersten Datentag bis last_ok ist ein Start, wenn im selben
      // Monat ab dem Ersten eine Zeile mit mindestens einem Kurs (nicht NA/NaN) liegt; out: Zahl m, m Monatserste,
      // m erste Handelstage (Tageszahlen)
      if (np != 4 || nout < 1) return false;
      const int64_t n = (int64_t) par[1], A = (int64_t) par[2];
      if (n < 1 || A < 0 || nx != n * (1 + A) || nout != 1 + 2 * n) return false;
      const double last_ok = par[3];
      const double* dy = x;
      std::vector<double> th;
      for (int64_t i = 0; i < n; ++i) {
        bool h = A == 0;
        for (int64_t a = 0; a < A && !h; ++a) { const double v = x[n + a * n + i]; h = v == v; }
        if (h) th.push_back(dy[i]);
      }
      int64_t y; int mo, dd;
      sl_r_civil_from_days((int64_t) std::floor(dy[0]), &y, &mo, &dd);
      int64_t f = sl_r_days_from_civil(y, mo, 1);
      if ((double) f < dy[0]) { if (++mo > 12) { mo = 1; ++y; } f = sl_r_days_from_civil(y, mo, 1); }
      int64_t m = 0;
      std::size_t j = 0;
      while ((double) f <= last_ok && (double) f <= dy[n - 1] && m < n) {
        int64_t y2 = y; int mo2 = mo + 1;
        if (mo2 > 12) { mo2 = 1; ++y2; }
        const int64_t nf = sl_r_days_from_civil(y2, mo2, 1);
        while (j < th.size() && th[j] < (double) f) ++j;
        if (j < th.size() && th[j] < (double) nf) {
          out[1 + m] = (double) f;
          out[1 + n + m] = th[j];
          ++m;
        }
        y = y2; mo = mo2; f = nf;
      }
      out[0] = (double) m;
      for (int64_t i = m; i < n; ++i) { out[1 + i] = 0.0; out[1 + n + i] = 0.0; }
      return true;
    }
    case 12: {                                                    // planning_lumpsum_vs_dca: Zinsen der offenen Raten
      // seit 1.6.7: der noch nicht gezahlte Betrag (amount - gezahlte Raten) liegt mit dem Zins cash_rate als Geld und
      // waechst je Kalendertag mit (1 + cash_rate / 100)^(1 / 365,25) wie das Geld in simulation(); Raten an den Tagen,
      // an denen invested steigt (und am ersten Tag); Rest nach der letzten Rate = Zinsen (mit der letzten Rate angelegt)
      if (np != 4 || nout != 1) return false;
      const int64_t n = (int64_t) par[1];
      if (n < 1 || nx != 2 + 2 * n) return false;
      const double amount = x[0], rate = x[1], cr = par[2] != par[2] ? 0.0 : par[2];
      const double* inv = x + 2; const double* dy = inv + n;
      double g = 1.0;
      if (cr != 0) { const double b = 1 + cr / 100; sl_r_pow(1, &b, 1 / 365.25, &g); }
      double bal = amount - rate, last = dy[0];
      int64_t paid = 1;
      for (int64_t i = 1; i < n && paid < (int64_t) par[3]; ++i) {
        if (!(inv[i] > inv[i - 1])) continue;
        for (int64_t d = (int64_t) last; d < (int64_t) dy[i]; ++d) bal = bal * g;
        last = dy[i];
        bal = bal - rate;
        ++paid;
      }
      out[0] = bal;
      return true;
    }
    case 11: {                                                    // sharpe_deflated: rho fehlt bzw. rho < 0
      if (np != 2 || nx != 0 || nout != 2) return false;
      const double rho = par[1];
      out[0] = rho != rho ? 1.0 : 0.0;
      out[1] = rho < 0 ? 1.0 : 0.0;
      return true;
    }
    default:
      return false;
  }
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

static bool rv_tsp(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  if (np < 1) return false;
  const int art = (int) par[0];
  if ((double) art != par[0]) return false;
  switch (art) {
    case 0: {                                                     // EMA der Signale (.sig_ema bzw. .ema)
      if (np != 3 || nout != nx) return false;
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
    case 1: {                                                     // Hinweise der Handelstage
      if (np != 5 || nout != 3) return false;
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
    case 2: {                                                     // Fortschreiben auf alle Zeilen
      if (np != 1 || nout != nx + 1) return false;
      int64_t c = 0;
      for (int64_t i = 0; i < nx; ++i) {
        if (x[i] != 0.0) ++c;
        out[i + 1] = c == 0 ? SIMLEV_NA : (double) c;
      }
      out[0] = (double) c;
      return true;
    }
    case 3: {                                                     // gleiche Anteile 1 / n
      if (np != 2 || nout != (int64_t) par[1] || nout < 1) return false;
      const double q = 1.0 / (double) nout;
      for (int64_t i = 0; i < nout; ++i) out[i] = q;
      return true;
    }
    case 4: {                                                     // bootstrap_pooled: L, Pfadlaenge, Laendergewichte
      if (np != 6) return false;
      const int64_t nc = (int64_t) par[1];
      if (nc < 1 || (double) nc != par[1] || (nx != 0 && nx != nc) || nout != nc + 2) return false;
      out[0] = std::isnan(par[5]) ? 10 * par[3] : par[5];
      out[1] = std::trunc(std::isnan(par[4]) ? par[2] * par[3] : par[4]);
      std::vector<double> cw((size_t) nc);
      for (int64_t i = 0; i < nc; ++i) cw[(size_t) i] = nx ? x[i] : 1.0 / (double) nc;
      const double s = sl_r_sum(nc, cw.data(), 0);
      for (int64_t i = 0; i < nc; ++i) out[2 + i] = cw[(size_t) i] / s;
      return true;
    }
    case 5: {                                                     // Differenz b - a
      if (np != 2) return false;
      const int64_t n = (int64_t) par[1];
      if (n < 0 || nx != 2 * n || nout != n) return false;
      for (int64_t i = 0; i < n; ++i) out[i] = x[n + i] - x[i];
      return true;
    }
    default:
      return false;
  }
}

// op 63: uebrige Rechnungen von backcast und scenarios und der Bindungshuellen (Statistik-Hilfen, kleinste Quadrate,
// Kerndichte), par[0] = Art (Beschreibung bei research_vec). Rechenfolge wie die Ausdruecke der Sprachen: x ^ 2 als
// x * x (wie R's Operator ^ mit Exponent 2), expm1 ueber sl_r_math1 (NaN bleibt x), sin wie R's math1 (NaN bleibt x),
// rank() ueber sl_r_rank (Mittel bei Gleichstand), min()/max() wie R (erster kleinster bzw. groesster Wert).
static bool rv_bcsc(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  if (np < 1) return false;
  const int art = (int) par[0];
  if ((double) art != par[0]) return false;
  switch (art) {
    case 0: {                                                     // a * b (b der Laenge n oder 1)
      if (np != 2) return false;
      const int64_t n = (int64_t) par[1];
      if (n < 0 || nout != n || (nx != 2 * n && !(n > 0 && nx == n + 1))) return false;
      const bool eins = nx != 2 * n;
      for (int64_t i = 0; i < n; ++i) out[i] = x[i] * x[n + (eins ? 0 : i)];
      return true;
    }
    case 1: {                                                     // Werte <= 0 als NA (NA/NaN bleiben)
      if (np != 1 || nout != nx) return false;
      for (int64_t i = 0; i < nx; ++i) out[i] = (x[i] == x[i] && x[i] <= 0) ? SIMLEV_NA : x[i];
      return true;
    }
    case 2: {                                                     // r_squared: c * c bei m - 1 > 2, sonst NA
      if (np != 2 || nx != 1 || nout != 1) return false;
      out[0] = par[1] - 1 > 2 ? x[0] * x[0] : SIMLEV_NA;
      return true;
    }
    case 3: {                                                     // drag_per_day: drag / 100 / 365 * 100
      if (np != 1 || nx != 1 || nout != 1) return false;
      out[0] = x[0] / 100 / 365 * 100;
      return true;
    }
    case 4: {                                                     // erste Stelle mit Wert (1-basiert, 0 = keine)
      if (np != 1 || nout != 1) return false;
      out[0] = 0;
      for (int64_t i = 0; i < nx; ++i) if (x[i] == x[i]) { out[0] = (double) (i + 1); break; }
      return true;
    }
    case 5: {                                                     // 100 * expm1(x)
      if (np != 1 || nout != nx) return false;
      if (nx > 0) sl_r_math1(SL_R_EXPM1, nx, x, out);
      for (int64_t i = 0; i < nx; ++i) out[i] = 100 * out[i];
      return true;
    }
    case 6: {                                                     // (x - mu) ^ 2
      if (np != 2 || nout != nx) return false;
      const double mu = par[1];
      for (int64_t i = 0; i < nx; ++i) { const double d = x[i] - mu; out[i] = d * d; }
      return true;
    }
    case 7: {                                                     // 1 / n
      if (np != 2 || nx != 0 || nout != 1) return false;
      out[0] = 1 / par[1];
      return true;
    }
    case 8: {                                                     // sin(pi * x / 2) (Kendalls tau -> Korrelation)
      if (np != 1 || nout != nx) return false;
      for (int64_t i = 0; i < nx; ++i) out[i] = std::isnan(x[i]) ? x[i] : sl_sin(M_PI * x[i] / 2);
      return true;
    }
    case 9: {                                                     // rank(v, na.last = "keep") je Spalte
      if (np != 3) return false;
      const int64_t n = (int64_t) par[1], m = (int64_t) par[2];
      if (n < 0 || m < 0 || nx != n * m || nout != nx) return false;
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
    case 10: {                                                    // r + t(r) - diag(diag(r)) (r unten gefuellt)
      if (np != 2) return false;
      const int64_t k = (int64_t) par[1];
      if (k < 1 || nx != k * k || nout != k * k + 1) return false;
      for (int64_t j = 0; j < k; ++j)
        for (int64_t i = 0; i < k; ++i)
          out[1 + i + k * j] = (x[i + k * j] + x[j + k * i]) - (i == j ? x[i + k * i] : 0.0);
      // k = 1: diag(v) ist in R die Einheitsmatrix der Groesse as.integer(v); nur 1 <= v < 2 passt (sonst Fehler)
      out[0] = (k == 1 && !(x[0] >= 1 && x[0] < 2)) ? 1.0 : 0.0;
      return true;
    }
    case 11: {                                                    // sqrt(x) (NaN bleibt x)
      if (np != 1 || nout != nx) return false;
      for (int64_t i = 0; i < nx; ++i) out[i] = std::isnan(x[i]) ? x[i] : std::sqrt(x[i]);
      return true;
    }
    case 12: {                                                    // a - b
      if (np != 1 || nx % 2 != 0 || nout != nx / 2) return false;
      const int64_t n = nx / 2;
      for (int64_t i = 0; i < n; ++i) out[i] = x[i] - x[n + i];
      return true;
    }
    case 13: {                                                    // Bereich der Kerndichte: min - cut bw, max + cut bw
      if (np != 3 || nout != 2) return false;
      bool ok = nx > 0;
      for (int64_t i = 0; i < nx && ok; ++i) ok = std::isfinite(x[i]);
      if (!ok) { out[0] = 0; out[1] = 1; return true; }
      double lo = x[0], hi = x[0];
      for (int64_t i = 1; i < nx; ++i) { if (x[i] < lo) lo = x[i]; if (x[i] > hi) hi = x[i]; }
      const double cb = par[1] * par[2];
      out[0] = lo - cb;
      out[1] = hi + cb;
      return true;
    }
    default:
      return false;
  }
}

// op 64: uebrige Rechnungen der Engine-Schicht (simulation, summary.SimLevResult, Steuerbericht, offene Lots), par[0] =
// Art (Beschreibung bei research_vec). Bausteine wie in R: sum(na.rm = TRUE) ueber sl_r_sum, round() ueber
// sl_r_fround, max(a, b) wie R ueber bst_max2; fehlende Werte nach IEEE (ein Zustand).
static bool rv_eng(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  if (np < 2) return false;
  const int art = (int) par[0];
  if ((double) art != par[0]) return false;
  const int64_t n = (int64_t) par[1];
  if ((double) n != par[1] || n < 0) return false;
  switch (art) {
    case 0: {                                                     // Steuerbericht von simulation()
      if (np != 2 || nx != n + 6 || nout != n + 3) return false;
      for (int64_t i = 0; i < n; ++i) out[i] = 100.0 * x[i];
      const double* t = x + n;                                    // used_total, rate, annual, remaining, gains, losses
      out[n] = t[0] * t[1];
      out[n + 1] = bst_max2(0.0, t[2] - t[3]);
      out[n + 2] = t[4] - t[5];
      return true;
    }
    case 1: {                                                     // summary.SimLevResult
      if (np != 5 || nx != n + 5 || nout != 4) return false;
      const double* v = x + n;                                    // worth[1], worth[N], twr[N], invested[1], invested[N]
      const bool ext = par[3] != 0, inv = par[4] != 0;
      out[0] = sl_r_fround(par[2] / 365.25, 2.0);
      if (inv) {
        const double s = sl_r_sum(n, x, 1);
        out[1] = v[3] - s;
      } else {
        out[1] = SIMLEV_NA;
      }
      if (ext) {
        out[2] = v[2] - 1.0;
      } else {
        const double den = inv ? v[3] : v[0], q = v[1] / den;
        out[2] = q - 1.0;
      }
      const double iv = inv ? v[4] : v[0], d = v[1] - iv;
      out[3] = d / iv;
      return true;
    }
    case 2: {                                                     // offene Lots wie Engine::open_lots_out
      if (np != 3) return false;
      const bool hv = par[2] != 0;
      if (nx != (hv ? 5 : 4) * n || nout != 1 + 4 * n) return false;
      const double *date = x, *rem = x + n, *price = x + 2 * n, *vp = x + 3 * n, *has = x + 4 * n;
      for (int64_t i = 0; i < nout; ++i) out[i] = 0.0;
      int64_t k = 0;
      for (int64_t i = 0; i < n; ++i) if (rem[i] > 0) ++k;
      out[0] = (double) k;
      int64_t j = 0;
      for (int64_t i = 0; i < n; ++i) {
        if (!(rem[i] > 0)) continue;
        out[1 + j] = date[i]; out[1 + k + j] = rem[i]; out[1 + 2 * k + j] = price[i];
        out[1 + 3 * k + j] = (!hv || has[i] != 0) ? vp[i] : 0.0;
        ++j;
      }
      return true;
    }
    default:
      return false;
  }
}

// op 65: uebrige Rechnungen von svg (Achsenteilung r_pretty), indicators (Wochenendtage), cov2cor fuer regime_hmm und
// Pruefung der Zahlungsreihen des Dashboards, par[0] = Art (Beschreibung bei research_vec). Achsenteilung wie die
// bisherige Nachbildung von R_pretty in Python und Julia (Rechenfolge der Ausdruecke, log10 und pow aus libm); Status
// fuer die Faelle, in denen eine Sprache bisher abbrach (Python: log10 von 0, floor von Unendlich, Division durch die
// Einheit 0; Julia: Int() einer nicht endlichen Zahl).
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
  int st = cell == 0 ? 1 : (std::isinf(cell) ? 2 : 0);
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

static bool rv_svix(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  if (np < 1) return false;
  const int art = (int) par[0];
  if ((double) art != par[0]) return false;
  switch (art) {
    case 0:                                                       // Achsenteilung r_pretty
      if (np != 5 || nx != 0 || nout < 3) return false;
      rv_svix_pretty(par[1], par[2], par[3], par[4], nout - 3, out);
      return true;
    case 1: {                                                     // Wochenendtage (Sa, So), nur mit einem Sonntag
      if (np != 1 || nout != nx) return false;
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
    case 2: {                                                     // cov2cor (sl_r_cov2cor) mit Merker der Warnung
      if (np != 2) return false;
      const int64_t p = (int64_t) par[1];
      if (p < 0 || (double) p != par[1] || nx != p * p || nout != p * p + 1) return false;
      int warn = 0;
      sl_r_cov2cor(p, x, out, &warn);
      out[p * p] = warn ? 1.0 : 0.0;
      return true;
    }
    case 3: {                                                     // Laengen der Zahlungsreihen zusammenfassbar
      if (nx != 0 || nout != 1) return false;
      double s = np > 1 ? par[1] : 0;                             // wie Broadcasting: gleich oder 1
      bool ok = true;
      for (int64_t j = 2; j < np && ok; ++j) {
        const double k = par[j];
        if (s != k && s != 1 && k != 1) ok = false;
        else if (s == 1) s = k;
      }
      out[0] = ok ? 1.0 : 0.0;
      return true;
    }
    default:
      return false;
  }
}

// Gemeinsamer Einstieg (seit 1.6.5) fuer R (.research_vec), Python (_ext.research_vec) und Julia
// (simlev_c_research_vec): op 1 exp_max_normal je x[i]; op 2 harmonic_r je x[i]; ops 3 bis 5 (Risikozustand,
// expandierender Median, Polster) seit 1.6.7 in core/slc_tac.cpp; op 6 tail_logp je x[i] mit par = (nu); op 7 tail_logp_inv je x[i] mit
// par = (nu); op 8 lw_hac mit x = Y (T x k spaltenweise), par = (T, k, kern, prew), out k*k + 2; op 9 lw_boot_stat mit
// x = (r_a, r_b), par = (T, b), out 2; seit 1.6.6 op 10 spa_kernel_var mit x = D (T x K spaltenweise), par = (T, K,
// block), out K. Seit 1.6.7 (Statistik-Helfer der Sprachen; Matrizen spaltenweise, Indizes 1-basiert):
//   op 11 .sa_lrv: x = (a, b), par = (n, L), out 1 (sl_num_lrv, core/slc_num.h);
//   op 12 .hac_cov: x = Y (T x k), par = (T, k, lag; NaN = Standard), out k*k + 1 (letztes: 1 = trunc(lag) >= T);
//   op 14 .of_psr / sharpe_probabilistic: x = r (alle Werte), par = (benchmark, ppy, regel), out 2: psr, 1 = weniger als
//         zwei endliche Werte oder sd nicht > Schwelle (regel 0: 0, 1: SL_SD_FLACH);
//   op 15 sharpe_min_track_record: x = r (endlich), par = (target, prob, ppy, regel), out 7: Merker wie op 14, sharpe,
//         periods, needed_periods, needed_years, available_years, sufficient;
//   op 16 .of_col_metric: par = (0, n, N, metric), x = R (n x N), out N + 2 (Zahl der log1p-NaN bei geometric, Zahl
//         der NA-Varianzterme); .of_metric: par = (1, n, m1, m2, m3, metric), x = (s1, v, c1) mit v = s2, sdn bzw. sl,
//         out L + 1 (letztes: Zahl der NA-Varianzterme); metric 0 sharpe, 1 sortino, 2 geometric, 3 mean (pbo_metric);
//   op 17 Standardabweichung je Spalte: x = R, par = (n, N), out 2 N: sd, Merker ohne Schwankung (SL_SD_FLACH);
//   op 18 .of_rho_linear: x = R, par = (n, N), out 1;
//   op 19 .of_p_adjust(_log): x = p bzw. log p, par = (M, Verfahren 1 bonferroni, 2 holm, 3 BY, log 0/1), out wie x;
//   op 20 .of_rank_tol / .of_which_max_tol: x = v, par = (j, tol), out 2: Rang, Index (0 = NA, -1 = kein Wert);
//   op 21 sharpe_deflated: x = R, par = (n, N, id, n_trials, effective, linear, bailey, ppy, var_sr, ersatz), out 11
//         (rv_dsr; var_sr p. a. oder NaN, ersatz 0/1 seit 1.6.7);
//   op 22 sharpe_haircut: x = Sharpe Ratios, par = (T, ppy, M, normal, jaehrlich 0/1: x / sqrt(ppy) je Periode), out
//         13 k (rv_haircut);
//   op 23 .qr_scale: x = X (n x p), par = (n, p, intercept 0/1), out n p + 2 p: Z, m, s (qr_scale_p);
//   op 24 .qr_unscale: x = (g, m, s) je p, par = (p, intercept 0/1), out p (qr_unscale_p);
//   op 26 .cvar_hist, op 27 .cdar_hist: x = r, par = (alpha), out 2: Wert, Merker (1 NA/NaN, 2 alpha außerhalb: R-Fehler
//         von quantile; core/slc_num.h);
//   op 28 .opt_summary: x = (w, S, R), par = (T, N, ppy, risk_free, alpha, nur_gewichte 0/1), out 8 + 2 N + 1
//         (rv_pf_summary);
//   op 29 portfolio_risk_contributions: x = (w, S) bzw. (w, R), par = (T, N, measure 0 volatility / 1 cvar, alpha), out
//         3 N + 5 (rv_risk_contrib);
//   op 30 portfolio_cpcv, Kennzahlen einer Aufteilung: x = r, par = (ppy, regel), out 4 (rv_cpcv_metrics; regel 0 = ohne
//         Prüfung auf Schwankung, wie bis 1.6.6; andere Werte bis zur Korrekturstufe nicht zugelassen);
//   op 41 portfolio_cpcv, Zusammenfassung: x = (Verfahren, Aufteilung, sharpe, volatility, cdar) je n, par = (n, M), out
//         9 M + 1 (rv_cpcv_summary);
//   op 31 .pw_block / bootstrap_block_length: x = X (T x k), par = (T, k, Umformung 0 keine / 1 Betrag / 2 Quadrat der
//         Abweichung vom Mittel, endlich 0/1: nur endliche Werte je Spalte), out 2 k (rv_block_length);
//   op 32 .wquantile: x = (x, w, probs), par = (nx, nw, np), out np + 2: Werte, Code (1 Fehler von if, 2 Fehler von
//         quantile), Warnung der Länge (rv_wquantile);
//   op 33 Wahrscheinlichkeit mit Gewichten: par = (art, n1, n2, richtung, intervall); art 0 bootstrap_probability:
//         x = (v, w) mit v 1/0/NA, n1 = Länge v, n2 = Länge w, out 6 (rv_wprob_v); art 1 gepaarter Vergleich in
//         summary(): x = (a, b, w) je n1 = n2, richtung 0 größer / 1 kleiner ist besser / 2 neutral (Anteil größer),
//         out 10 (rv_wprob_paired); intervall 1 (seit 1.6.7): dahinter 2 Werte Wilson-Intervall 95 % mit der
//         effektiven Pfadzahl (out 8 bzw. 12), intervall 0 wie bis 1.6.6;
//   op 34 weighted.mean: x = (x, w), par = (n, na_rm 0/1), out 1 (rv_wmean);
//   op 42 .calculate_ess: x = (q, d), par = (Verfahren, n, Länge q, Länge d, mit Übergangsmatrix 0/1), out 1 (rv_ess);
//   op 35 param_plateau: x = (v (n), ptr (n + 1, 0-basierte Anfaenge), idx (m, 1-basiert)), par = (n, m, lower_better
//         0/1, isint 0/1, art, regel), out 4 n + 1: Mittel, unguenstigster Wert, valid, ord, nok (rv_ps_plateau; art 0
//         Mittel, seit 1.6.7 art 1 gewichtetes Plateau; regel 0 Reihenfolge nach dem Plateau, seit 1.6.7 regel 1 bei
//         Gleichstand nach dem eigenen Wert);
//   op 36 .tax_rates: par = (rate, church_tax (NaN = keine Angabe), Guenstigerpruefung 0/1, marginal (NaN = keine
//         Angabe), include_soli 0/1, soli_rate, tariff_on 0/1), x leer, out 8 (rv_tax_rates);
//   op 37 result_index / .dashboard_returns: x = (w, F (n x a), t), par = (n, a, nt (0 oder n), art 0/1, base), out 2 n
//         bzw. (n - 1) + 2 n (rv_twr);
//   op 40 .ls_summary: x = adv, par = (n, tol), out 6 (rv_ls_summary);
//   op 43 regime_states: x = (M (T x m), ref (T), day (nd)), par = (T, m, nd, art 0 Spalte / 1 max.col, spalte, lag), out
//         nd + 1 (regime_pick);
//   op 44 regime_hmm vor den Starts: x = X (T x d), par = (T, d, ppy), out d d + 1: ridge, Fenster (hmm_prep), seit
//         1.6.7 out d d + 3: dazu loglik und BIC mit einem Zustand (hmm_eins); art 1: x leer, par = (1, T, d, k), out 3:
//         Mindestzahl der Perioden, Zahl der Parameter, Merker zu viele Parameter (hmm_mindest);
//   op 45 regime_hmm nach dem besten Start: x = (mu (k x d), S (d x d x k), A (k x k), p0 (k), smoothed (T x k)),
//         par = (T, d, k, ppy, ll), out k + k k + 2 k d + 3 k + 1 (hmm_order);
//   op 46 planning_goal, Raster: x = R (S x K), par = (S, K, start, goal, n_grid, regel_oben 0), out 3 + n_grid + 2 + K
//         (goal_grid); seit 1.6.7 mit den Zahlungen: x = (R, cf (h)), par = (..., h), out 3 + n_grid + 2 + K + 1;
//   op 47 Startwert des HMM: x = (X (T x d), cl (T oder leer), ridge (d x d)), par = (T, d, k, win, art 0 Klassen /
//         1 Rang), out k d + d d k + k k + 1 (hmm_init);
//   op 38 calculate_skewness / calculate_kurtosis: x = v, par = (na_rm 0/1, excess 0/1, regel 0 Streuung exakt 0 / 1
//         Rauschschwelle sl_num_sd_eff wie simulation()), out 4: Schiefe, Kurtosis, je 1 = logisches NA (zu wenige Werte,
//         Streuung 0 oder nicht endlich, NA ohne na_rm; sl_num_moments, core/slc_num.h);
//   op 39 Formeln: par = (welche, na, nb, extra), x = (a, b); 1 .pow1m(a, b), 2 .cagr_q(a, b) (Länge 1: genaue Fassung
//         wie R, sonst R's ^ mit Recycling), 3 .log1mr2(a) (out na + 1, letztes: Zahl der NaN von log), 4 .geo_ret(a),
//         5 .geo_ann(a, extra), 6 .near_eq(a, b, tol = extra) (1, 0, NA);
//   op 25 scenario_risk: x = (r, q) je n, par = (n, alpha), out 8 (rv_scen_risk);
//   op 48 dependence_analysis, rollierende Korrelation: x = X (n x d), par = (n, d, w, regel), out n d (d - 1) / 2 + 1
//         (rv_dep_rollcor; regel 0 = wie bis 1.6.6; regel 1 seit 1.6.7: Fenster, in denen eine der Reihen ohne
//         Schwankung ist (Standardabweichung <= SL_SD_FLACH), NA; letzter Wert: Zahl dieser Fenster);
//   op 49 dependence_analysis, Pruefung auf Schwankung und Blocklaenge: x = X (n x d), par = (n, d, regel), out d + 1
//         (rv_dep_block; regel 0 = Standardabweichung > 0 wie bis 1.6.6; andere Werte nicht zugelassen);
//   op 50 tail_covar: x = (ys (n), Xa (n x na), M (n x m)), par = (n, na, m, q, B), out na (8 + 3 n) (rv_tail_covar; B 0,
//         andere Werte bis zur Korrekturstufe nicht zugelassen);
//   op 51 .front_best / .front_flat: x = (sharpe, expected_return) je n, par = (n), out 2: Punkt "Max. Sharpe" (1-basiert,
//         0 = keiner), 1 = Sharpe Ratio auf der ganzen Grenze gleich;
//   op 52 .opt_flat: x = S (N x N), par = (N, Verfahren 0 alle / 1..10 wie opt_weights, regel), out N: 1 = ohne Schwankung
//         (sqrt(max(diag, 0)) <= SL_SD_FLACH), regel 0 = nur inverse_vol, risk_parity, hrp bei N > 1 (wie bis 1.6.6),
//         regel 1 (seit 1.6.7) dazu max_sharpe und max_diversification;
//   op 53 Standard-block von portfolio_optimize(resample): x leer, par = (T), out 1 (boot_block_std).
//   op 54 Blocksummen von overfit_pbo: x = R (T x N), par = (T, N, S, metric), out 5 S N + 5 N (pbo_blocks);
//   op 55 Dashboard (rv_dash), par[0] = Art: 0 Zahlungen je Tag als Summe über die Anlagen: x = Zahlungen der a Anlagen
//         hintereinander, par = (0, n, a, Längen), Summe der Reihe nach mit Wiederverwendung der kürzeren Länge wie R
//         (andere Gesamtlänge als n: Nullen), out n + 2: Zahlungen, Sparplan (Zahlung ungleich 0 ab Tag 2), Zahl der
//         Längenwarnungen; 1 Gesamtrendite: par = (1, Sparplan 0/1, letzter Indexwert, erster und letzter Depotwert),
//         out 1; 2 Volatilität p. a.: par = (2, sd, ppy), out 1; 3 max(x) wie R: out 2 (Wert, 1 = leer); 4
//         Startkapital: x = Zahlungen am Starttag, par = (4, invested[1]), out 1; 5 rollierende Renditen: x = (Renditen
//         (n - 1), Tageszahlen (n)), par = (5, n, Fenster in Jahren), out n + 5: Fenster in Kalendertagen, erste Zeile
//         mit Wert (1-basiert, 0 ohne), Zahl der Werte, Zahl und Einheit des Titels (0 Tage, 1 Monate, 2 Jahre), Werte
//         (seit 1.6.7; bis 1.6.6 feste Zeilenzahl); 6
//         Monatsrenditen: x = (c(0, Renditen), Jahr, Monat) je n, par = (6, n, Zahl der Jahre ny), out ny + 12 ny:
//         Jahre, Matrix zeilenweise (NA ohne Wert); 7 rollierende Korrelation: x = (rx, ry) je m, par = (7, m), out
//         m + 3: Fenster, zeichenbar 0/1, Gesamtkorrelation, Werte; 8 Tagesrenditen in Prozent: par = (8, n), out
//         n + 2 (dazu kleinste, größte); 9 Verteilung: x = (Renditen in Prozent (n), Klassengrenzen (nb)), par = (9, n,
//         nb), out 4 + 2 nbe - 1 + 200 mit nbe = max(nb, 2): Mittel, sd, sd > 0, Klassenbreite, Grenzen, Anzahlen wie
//         hist(), 100 Stützstellen wie seq(), skalierte Normaldichte; 10 Beträge: x = Beträge, par = (10, signif3),
//         out 4 n: v, Stellen, Einheit 0/1/2, Zustand (1 fehlt: NaN, 0, 0; 2 unendlich: ±Inf, 0, Mio.); 11
//         Strategievergleich: x = (CAGR, max.
//         Drawdown, Volatilität p. a., Sharpe) je Ergebnis, par = (11), out 16: Werte (in Prozent außer Sharpe),
//         Differenz, Wertung 0 neutral, 1 besser, 2 schlechter; seit 1.6.7 12 Linien je Vorzeichen: x = (Tage, Werte)
//         je m, par = (12, m), out 1 + 3 (2 m - 1): Zahl der Punkte k, x, Werte >= 0, Werte < 0 (Übergang an der
//         Nulllinie in beiden, sonst NaN; nach k NaN); 13 Ausschnitt der Zielplanung: x = Gitter (n), par = (13, n, goal,
//         start_value), out n: 1 gezeichnet; 14 Zeile der Linie beim besten Wert: x = Werte (n), par = (14, n, Richtung
//         0/1/2), out 1 (1-basiert, 0 ohne).
//   op 56 Bootstrap (rv_boot), par[0] = Art: 0 Gewichte w / sum(w) * length(w): x = w, par = (0), out wie x; 1 Versuche:
//         x = (tries, ok 0/1) je n, par = (1, n), out 5: Versuche, Erfolge, ungültige, Anteil ungültiger, in Prozent; 2
//         häufigste Länge (bei Gleichstand die kleinste): x = Längen (mindestens eine), par = (2), out 1; 3 Kennzahlen
//         der Studie: x = (drawdowns (nd), buys (nb), sells (ns)), par = (3, nd, nb, ns), out 4: quantile(drawdowns,
//         c(0.5, 0.9)) (NA ohne Werte), sum(buys) + sum(sells), 1 = NA/NaN in drawdowns (Quantile dann NA); 4 Niveau
//         einer Rate: x = (Rate in Prozent p. a. (m), Tage (m + 1)), par = (4, m), out m + 1: cumprod(c(1, (1 + r /
//         100)^(diff(Tage) / 365.25))); 5 automatische Blocklänge: x = Bruttorenditen R (T x k), par = (5, T, k, Spalte
//         0 stationary / 1 circular), out 1: max(1, round(max)) über op 31 von log(R) ohne Umformung und mit Betrag;
//         seit 1.6.7: 6 Stichprobenmittel (Mittelregel slc_mean_ix, Drift "sample" von garch/gjr_garch): x (mindestens
//         ein Wert), par = (6), out 1; 7 Prüfung von reset (sl_boot_reset_check): x = Bruttorenditen (n x k), par =
//         (7, n, k), out 3: Code (0 in Ordnung, 1 Wert >= 2, 2 Spiegelbild 2 mu - v <= 0), Zeile, Spalte (1-basiert).
//   op 57 Entnahme (rv_wd), par[0] = Art: 0 exp_return-Standard: par = (0, stock_share), out 1: 5 s / 100 + 1.9 (1 -
//         s / 100); 1 Anschaffungskosten der offenen Lots: x = (units, price, vp aller Lots, cash je Anlage), par = (1,
//         Zahl der Anlagen na, Endwert sv, Lots je Anlage), out 2: Summe je Anlage sum(units price) + sum(vp) + cash,
//         deren Summe, 100 Basis / sv; 2 Anschaffungskosten aus Einzahlungen: x = Zahlungen ab Tag 2, par = (2,
//         Startbetrag, sv), out 2: Startbetrag + sum(pmax(x, 0)), 100 Betrag / sv; 3 alle gleich: x = v, par = (3, tol),
//         out 2: all(abs(v - v[1]) < tol) (1, 0, NA wie all()), v[1] / 2; 4 Sparer-Pauschbetrag: par = (4, Betrag,
//         schon genutzt), out 2: max(0, Betrag - genutzt) bzw. -1 ohne Nutzung, 1 = genutzt > 0; 5 Inflation je
//         Periode: par = (5, Prozent p. a., ppy), out 1: (1 + i / 100)^(1 / ppy); 6 Einkommen je Planjahr: x = (start,
//         end, amount) je n Eintraege (end auch Inf), par = (6, ny, n), out ny: Summe der Betraege von max(1,
//         ceiling(start)) bis min(ny, floor(end)); 7 Erschoepfungsjahr: x = (Periode der Erschoepfung (m), Horizont (m,
//         nur mit Horizont)), par = (7, ppy, m, mit Horizont 0/1), out m bzw. 4 m: ceiling(Periode / ppy), Erfolg bis
//         zum Horizont (NA oder Jahr > H), 1 = Jahr <= H, Jahr bzw. NA; 8 Bisektion: x = (lower, upper), par = (8,
//         tol), out 2: 1 = upper - lower > tol, (lower + upper) / 2; 9 Horizont ab Jahr y: x = H, par = (9, y), out
//         wie x: H >= y (1/0); 10 min(x, na.rm = TRUE): par = (10), out 2: Wert (Inf ohne Werte), 1 = ohne Werte; 11
//         gezogene Laufzeiten: x = ganze Zahlen (mindestens eine), par = (11), out 5: Mittel, Median, 0,9-Quantil,
//         kleinste, groesste; 12 Kirchensteuer als Anteil: par = (12, Satz in Prozent, NaN = keine Angabe), out 1;
//         13 Abgeltungsteuersatz mit Kirchensteuer: par = (13, k), out 1: 0.25 / (1 + 0.25 k); 14 reale Renditen:
//         x = (Renditen, Inflation) je nr x nc, par = (14, nr, nc, ppy), out nr nc (ppy 1: Quotienten) bzw. (nr %/%
//         ppy) nc: Produkt der Quotienten je Jahr (wie wd_annual_prod); 15 Konsumzeilen der Zusammenfassung (seit
//         1.6.7): x leer, par = (15, letztes Jahr L >= 1), out mindestens m + 1: m, Jahre 1, 10, 20, ... unter L und L.
//   op 58 dependence, regimes, vine (rv_dep), par[0] = Art: 0 .pobs: x = v, par = (0), out wie x: rank(v, "average") /
//         (n + 1) (NA zuletzt wie rank); 1 Vergleich mit einer Schwelle: x = v, par = (1, s, 0 v >= s / 1 v < s), out wie
//         x: 1, 0, NA; 2 cut(x, breaks) als Code: x = (x (n), breaks (nb)), par = (2, n, nb, right, include_lowest), out n:
//         Intervall der sortierten Grenzen (0 = NA); 3 Zeilen je Klasse: x = Codes, par = (3, nl), out nl; 4 Skala der
//         Quantilsregression: x = y, par = (4), out 1: max(sd(y), 1e-12); 5 Blocklaenge der Tail-Regression: x = y,
//         par = (5), out 1: min(max(2, Blocklaenge "stationary" von |y - mean(y)| wie op 31), n / 10); 6 Logarithmus:
//         x = M (nr x nc), par = (6, nr, nc, diff 0/1), out nr nc: log(M) bzw. (nr - 1) nc: diff(log(M)) je Spalte; 7
//         Laeufe: x = Bedingung 0/1 (n), par = (7, min_run), out 1 + 3 n: Zahl m der Laeufe von TRUE mit Laenge >=
//         min_run, je n Plaetze Anfang, Ende, Laenge (1-basiert); 8 Vine: x = (loglik, Parameterzahl) je ne Paare, par =
//         (8, ne, n), out 4: sum(loglik), Parameter, 2 np - 2 ll, log(n) np - 2 ll; 9 Viterbi: x = (lB (T x k), A
//         (k x k), p0 (k)), par = (9, T, k), out T + 1: Pfad aus lB, log(A), log(p0) (sl_hmm_viterbi), 1 = NA/NaN in lB,
//         log(A) oder log(p0) (Pfad dann 0); 10 which.max: x = v, par = (10), out 1 (1-basiert, 0 = kein Wert); 11
//         cut(seq_len(T), k): par = (11, T, k), out T + 1: Klassen, 1 = cut scheitert (k < 2, T < 1); 12 order(v)
//         (stabil, fehlende zuletzt): par = (12), out wie x (1-basiert); 13 min() bzw. max() wie R (fehlend vor Zahl, leer
//         Inf bzw. -Inf ohne Warnung): par = (13, 0 min / 1 max), out 1.
//   op 59 deep_analysis, data_prep, Hilfen (rv_da), par[0] = Art: 0 .da_deflate: x = (Tage (n), Preisindex (nc = 0
//         oder n), value (n), worth (nw = 0 oder n), flows (nf = 0 oder n)), par = (0, n, nc, nw, nf, inflation), out 2 +
//         2 n + nw + nf: 1 = NA im Preisindex, erste Zeile mit Preisindex (1-basiert, 0 = keine), Faktor f (ohne
//         Preisindex (1 + inflation / 100)^(Tage seit Beginn / 365.25)) / f[1], value / f, worth / f, flows / f; 1
//         .da_mwrr: x = (Tage (n), worth (n), flows (nf; nf != n wie lauter 0)), par = (1, n, nf, start), out 5 + 2 n:
//         Code (0 NA, 1 Wert, 2 .xirr_rate mit m Zahlungen, 3 Bedingung NA), Wert (.cagr_q(end / start, horizon)
//         ohne Zahlungen nach dem Start), horizon, end, m, Zeitpunkte (0 und Jahre der Zahlungen) und Betraege (start
//         und Zahlungen); 2 sum(buys) + sum(sells): x = (buys (nb), sells), par = (2, nb), out 1; 3 colMeans(M,
//         na.rm = TRUE): x = M (nr x 12), par = (3, nr), out 12; 4 v / cummax(v) - 1: par = (4), out wie x; 5 Zeitraum
//         von series_align: x = (Anfaenge (k), Enden (k), start (ns), end (ne)), par = (5, k, ns, ne, common 0/1, mit
//         start 0/1, mit end 0/1), out 2 (max()/min() wie R); 6 Bezugszeile von series_deflate: x = (Preisindex (n),
//         Tage (n), Bezugstag (nb 0/1)), par = (6, n, nb), out 2: erste Zeile mit Preisindex, Bezugszeile (which.min
//         des Abstands; 1-basiert, 0 = keine); 7 Preisindex vor seinem ersten Datum NA: x = (v (n), Tage (n), Tage des
//         Preisindex (m)), par = (7, n, m), out n + 2: v, min, max der Tage ohne NA (leer Inf bzw. -Inf); 8 which.min
//         bzw. which.max: par = (8, 0 min / 1 max), out 1 (1-basiert, 0 = kein Wert); 9 v[-1] / v[-n] - 1: par = (9),
//         out n - 1; 10 Anteil: x = 0/1 (n), par = (10, s), out 1: 1 = n > 0 und mean(x) >= s (wie mean() logischer
//         Werte).
//   op 60 optimize, analysis_tests (rv_optat), par[0] = Art: 0 Verweis auf op 59 Art 9 (gleiche Rechnung v[-1] /
//         v[-n] - 1, x = v, par = (0), out max(n - 1, 0); die Sprachen rufen op 59 Art 9); 1 Bereiche von
//         signal_analysis wie cutb(): x = (v (n, ohne NA), breaks (nb, 0 = aus k)),
//         par = (1, n, k, nb), out 3 + 2 n + nb: Code (0 gut, 1 Grenzen doppelt: Fehler von cut), Zahl m der Grenzen,
//         n + 1 + nb Plaetze fuer die Grenzen (sortiert ohne NA/NaN; bei Code 1 die Grenzen vor sort()), Bereich je Wert
//         (1-basiert, 0 = NA); Grenzen aus k: sort(unique(v)) mit hoechstens k Werten c(-Inf, u[-1], Inf), sonst
//         unique(quantile(v, seq(0, 1, length.out = k + 1))), erste -Inf, letzte Inf, Bereiche wie cut(include.lowest =
//         TRUE, right = FALSE); 2 ppy aus Daten: x = Tage, par = (2, Zahl nr der Renditen), out 1: (nr - 1) / ((max -
//         min) / 365.25); 3 result_heatmap, Jahresenden: x = (Tage, aufgefuellt 0/1, Werte) je m, par = (3, m,
//         max_years), out 2 m + 6: 1 = keine Luecken (R warnt bei max()), ny, H = min(max_years, ny) (0 bei ny < 1),
//         Zahl k der Jahresenden, Jahre (m + 1 Plaetze), Werte (m + 1 Plaetze); 4 result_heatmap, Matrix: x = (Jahre,
//         Werte) je k, par = (4, k, ny, H), out ny H + 5 H + ny + 1: M (ny x H, .cagr_q), je Haltedauer min, median, max
//         (ohne NA; leer Inf, NA, -Inf), Anteil negativ (leer NaN), Zahl, Startjahre + 1 (ny), Zahl leerer Spalten; 5
//         Resampling: x = wb (B x N), par = (5, B, N), out N: colMeans(wb) / sum(colMeans(wb)); 6 portfolio_rolling mit
//         window: x = (Tage (n), Termine (m, 1-basiert)), par = (6, n, m, window), out 1 + 2 m: Zahl der Termine ab Tag 1 +
//         round(window 365.25), diese Termine, je Termin die erste Zeile mit Tag > Tag des Termins - Fenster
//         (findInterval + 1); 7 portfolio_rolling, Gewichte: x = M (m x N, Zeile mit NA/NaN = gescheitert), par = (7, m,
//         N), out 1 + m N + m: 1 / N, M mit 1 / N in gescheiterten Zeilen, Umschlag rowSums(abs(M - Vorzeile)) (vor der
//         ersten Zeile 1 / N).
//   op 61 overfitting, param_search, sensitivity (rv_ofps), par[0] = Art: 0 Spalten mit endlichem Wert: x = R (n x N),
//         par = (0, n, N), out N + 1: Zahl m, Spalten (1-basiert, Rest 0); 1 Ueberrenditen: x = R, par = (1, risk_free,
//         ppy), out wie x: R - risk_free / 100 / ppy; 2 overfit_pbo: x = (lambda, is_best, oos_best) je C, par = (2, C),
//         out 4: 1 = mindestens zwei Paare is_best/oos_best ohne NA, Zahl NA in lambda, pbo (Anteil lambda <= 0),
//         prob_loss (Anteil oos_best < 0 bei lambda ohne NA; NA ohne Wert, mean() logischer Werte); 3 Druck von
//         overfit_pbo: x = (lambda (nl), oos_best, oos_median (je nb)), par = (3, nl, nb, pbo, n_combos), out 3:
//         sqrt(pbo (1 - pbo) / n_combos), median(lambda, na.rm = TRUE), Anteil oos_best > oos_median ohne NA (leer
//         NaN); 4 Histogramm der Logits: x = endliche Werte, par = (4, nb), out 4 + nb: lo, hi (min/max, leer -1/1,
//         gleich +-0.5), Breite (hi - lo) / nb, max(1, groesste Anzahl), Anzahlen (Klasse floor((v - lo) / Breite),
//         begrenzt auf 0..nb-1); 5 sort(x) ohne NA: par = (5), out wie x; 6 order(v, decreasing, na.last): par = (6,
//         decreasing 0/1, na.last 1 hinten / 0 vorne / -1 entfernen), out n + 2: Zahl m, Zahl der Werte ohne NA,
//         Positionen (1-basiert, Rest 0); 7 bester Hebel: x = v, par = (7, tol), out 2: which.max (1-basiert, 0 =
//         kein Wert), 1 = mehr als ein Wert gleichauf mit dem besten (wie .near_eq); 8 Hebelreihe: par = (8), out n + 1:
//         Werte <= 0 als 1e-8, 1 = kein Wert <= 0, aber NA (R: Fehler von if), mit out n + 2 dazu 1 = Knock-out; 9 planning_lumpsum_vs_dca je Start: x =
//         (je Anlage worth der Einmalanlage und Kurs ab Zeile k (je m)), (je Anlage worth und Kurs am Ende des
//         Sparplans, Kurs am letzten Tag, money), (letzter DCA-Depotwert, letzter und k-ter Indexwert)), par = (9, A,
//         m), out 2: 1 = Stueckzahlen konstant (|u - u[1]| <= 1e-9 max(1, |u[1]|), u = worth / Kurs endlich), DCA-Ende
//         (Summe ueber die Anlagen worth / Kurs * Kurs am letzten Tag + money bzw. letzter Wert * Index am Ende /
//         Index in Zeile k), mit par = (9, A, m, 1) stets die Naeherung (seit 1.6.7); 10 Quotient: x = (a, b) je n, par = (10, minus_1 0/1), out n: a / b bzw. a / b - 1;
//         11 sharpe_deflated: x leer, par = (11, rho), out 2: 1 = rho NA/NaN, 1 = rho < 0; 12 Zinsen der offenen
//         Raten (seit 1.6.7): x = (amount, Rate, invested (n), Tageszahlen (n)), par = (12, n, cash_rate, Zahl der
//         Raten M), out 1: Rest des Geldes nach der M-ten Rate (Zins je Kalendertag (1 + cash_rate / 100)^(1 / 365,25);
//         Raten am ersten Tag und an Tagen mit steigendem invested); 13 Starttermine (seit 1.6.7): x = (Tageszahlen
//         der Zeilen (n, aufsteigend), Kurse je Anlage (A x n)), par = (13, n, A, letzter erlaubter Start), out 1 + 2 n:
//         Zahl m, m Monatserste des Kalenders mit Handelstag im selben Monat ab dem Ersten, m erste Handelstage (Zeile
//         mit mindestens einem Kurs; Rest 0).
//   op 62 signals, tactical, planning, tax_tariff (rv_tsp), par[0] = Art: 0 EMA der Signale: x = v, par = (0, n, 0
//         .sig_ema / 1 .ema), out wie x: Start mit dem Mittel der ersten n Werte, dann filter(a v, 1 - a, "recursive"),
//         a = 2 / (n + 1), sonst NA; .ema ab dem ersten vorhandenen Wert bis zum Ende, .sig_ema bis vor den naechsten
//         fehlenden Wert (mit unendlichen Werten wie .ema); 1 Hinweise der Handelstage: par = (1, 0 Tabelle / 1 Vektor,
//         k, c4, w), Tabelle: x = Tage, out 3: 1 = k > 0 und 20 k > Zahl der Werktage, Zahl der Werktage, NA; Vektor:
//         x leer, out 3: 1 = Wochenendmuster (w >= 4 und 5 c4 >= 4 w), w, Muster ab 4 Wochen (1/0, sonst NA); 2
//         Fortschreiben auf alle Zeilen: x = K (0/1), par = (2), out 1 + n: sum(K), cumsum(K) (0 als NA); 3 gleiche
//         Anteile: par = (3, n), out n: 1 / n; 4 bootstrap_pooled: x = Laendergewichte (0 oder nc Werte), par = (4,
//         nc, years, ppy, periods, L; NaN = nicht gesetzt), out nc + 2: L (Standard 10 ppy), Pfadlaenge (trunc(years
//         ppy) bzw. periods), Gewichte (Standard 1 / nc) / sum(); 5 Differenz: x = (a, b) je n, par = (5, n), out n:
//         b - a.
//   op 63 backcast, scenarios, Bindungshuellen (rv_bcsc), par[0] = Art: 0 Produkt: x = (a (n), b (n oder 1)), par =
//         (0, n), out n: a * b (Index mal Wechselkurs, Quadrat eines Werts); 1 Werte <= 0 als NA: par = (1), out wie
//         x (NA/NaN bleiben); 2 r_squared: x = (Korrelation), par = (2, m), out 1: c * c bei m - 1 > 2, sonst NA;
//         3 drag_per_day: x = (drag), par = (3), out 1: drag / 100 / 365 * 100; 4 erste Stelle mit Wert: par = (4),
//         out 1 (1-basiert, 0 = keine); 5 Renditen in Prozent: par = (5), out wie x: 100 * expm1(x); 6 Abweichung im
//         Quadrat: par = (6, mu), out wie x: (x - mu) ^ 2; 7 x leer, par = (7, n), out 1: 1 / n; 8 Korrelation aus
//         Kendalls tau: par = (8), out wie x: sin(pi * x / 2); 9 Raenge je Spalte: x = U (n x m), par = (9, n, m), out
//         wie x: rank(Spalte, na.last = "keep") (Mittel bei Gleichstand, NA/NaN als NA); 10 Symmetrisierung: x = r
//         (k x k, unten gefuellt, oben 0), par = (10, k), out k * k + 1: 1 = k = 1 und der Wert nicht in [1, 2)
//         (R: Fehler von diag), danach r + t(r) - diag(diag(r)); 11 Wurzel: par = (11), out wie x: sqrt(x) (NaN bleibt x);
//         12 Differenz: x = (a, b) je n, par = (12), out n: a - b; 13 Bereich der Kerndichte: x = v, par = (13,
//         cut, bw), out 2: min(v) - cut bw, max(v) + cut bw, ohne Werte oder mit nicht endlichem Wert 0 und 1.
//   op 64 Engine-Schicht (rv_eng), par[0] = Art, par[1] = n: 0 Steuerbericht von simulation(): x = (bonus je Anlage
//         (n), sparer_pauschbetrag_used_total, effective_tax_rate, sparer_pauschbetrag_annual, _remaining,
//         private_sale_gains_ytd, _losses_ytd), par = (0, n), out n + 3: 100 bonus (partial_exemption), used_total
//         rate (tax_saved), max(0, annual - remaining) (next_year, mit Pauschbetrag), gains - losses (private_sale_net); 1 summary.SimLevResult: x = (Zahlungen des ersten Tags je Anlage (n), worth[1],
//         worth[N], twr_index[N], invested[1], invested[N]), par = (1, n, Zahl der Tage, external_flows 0/1, mit
//         invested 0/1), out 4: n_years round(Tage / 365.25, 2), start_capital invested[1] - sum(Zahlungen, na.rm =
//         TRUE) (NA ohne invested), total_return_twr (twr_index[N] - 1 bzw. worth[N] / invested[1] - 1, ohne invested
//         / worth[1]), return_on_invested (worth[N] - I) / I mit I = invested[N] bzw. worth[1]; 2 offene Lots wie
//         Engine::open_lots_out: x = (date, remaining, price, vp, has_vp (nur mit Merker)) je n Lots, par = (2, n,
//         mit has_vp 0/1), out 1 + 4 n: Zahl k der Lots mit remaining > 0 (NaN zaehlt nicht), dann date, units,
//         price, vp je k Werte (vp 0 bei has_vp = 0), Rest 0.
//   op 65 svg, indicators, regime_hmm, dashboard (rv_svix), par[0] = Art: 0 Achsenteilung r_pretty: x leer, par =
//         (0, lo, hi, n, min_n), out 3 + Platz: Status (0 gut, 1 Teilung 0, 2 Teilung unendlich, 3 Einheit 0; bei 1
//         und 3 keine Marken), floor(0.5 + nu - ns), Zahl m der Marken, die ersten Marken (ns + i) * unit (lo oder hi
//         nicht endlich: eine Marke 0); 1 Wochenendtage: x = Tage, par = (1), out wie x: 1 = Samstag oder Sonntag
//         ((floor(Tag) + 4) %% 7 in 6, 0), wenn ein Sonntag vorkommt, sonst 0 (NA/NaN 0); 2 cov2cor: x = V (p x p),
//         par = (2, p), out p * p + 1: cov2cor(V) wie stats (sl_r_cov2cor), 1 = Warnung von cov2cor; 3 Zahlungsreihen
//         des Dashboards: x leer, par = (3, Laengen je Anlage), out 1: 1 = zusammenfassbar (der Reihe nach gleich lang
//         oder Laenge 1, wie Broadcasting), 0 = Meldung c.dash_flows.
//   op 66 Spalten ohne Schwankung (seit 1.6.7, eine Pruefung fuer alle Funktionen, sl_num_flach in core/slc_num.h):
//         x = X (n x d), par = (n, d, art 0 Werte (Renditen) / 1 Kurse (einfache Renditen aufeinanderfolgender
//         endlicher Werte)), out d: 1 = ohne Schwankung (Standardabweichung der endlichen Werte <= SL_SD_FLACH,
//         mindestens zwei Werte), sonst 0.
// cx (seit 1.6.7, darf NULL sein): Warnungen der Verteilungsbausteine je Aufrufstelle in Reihenfolge, gleiche Texte
// mehrfach. Gibt false zurueck, wenn die Abmessungen nicht passen.
static bool research_vec(int op, int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out,
                         sl_ctx* cx = nullptr) {
  switch (op) {
    case 1: case 2:
      if (nout != nx) return false;
      for (int64_t i = 0; i < nx; ++i) out[i] = op == 1 ? exp_max_normal(x[i]) : harmonic_r(x[i]);
      return true;
    case 6: case 7:
      if (np != 1 || nout != nx || !(par[0] > 0)) return false;
      for (int64_t i = 0; i < nx; ++i)
        out[i] = op == 6 ? (x[i] > 0 ? tail_logp(x[i], par[0], nullptr) : SIMLEV_NA) : tail_logp_inv(x[i], par[0]);
      return true;
    case 8: {
      if (np != 4) return false;
      const int64_t T = (int64_t) par[0], k = (int64_t) par[1];
      if (T < 3 || k < 1 || k > 16 || T <= k || nx != T * k || nout != k * k + 2 || !(par[2] == 1 || par[2] == 2)) return false;
      lw_hac(T, (int) k, x, (int) par[2], par[3] != 0.0, out);
      return true;
    }
    case 9: {
      if (np != 2) return false;
      const int64_t T = (int64_t) par[0], b = (int64_t) par[1];
      if (T < 2 || b < 1 || b > T || nx != 2 * T || nout != 2) return false;
      lw_boot_stat(T, x, b, out);
      return true;
    }
    case 10: {
      if (np != 3) return false;
      const int64_t T = (int64_t) par[0], K = (int64_t) par[1];
      if (T < 1 || K < 0 || nx != T * K || nout != K || !(par[2] >= 1.0) || !std::isfinite(par[2])) return false;
      spa_kernel_var(T, K, x, par[2], out);
      return true;
    }
    case 11: {
      if (np != 2) return false;
      const int64_t n = (int64_t) par[0];
      if (n < 0 || nx != 2 * n || nout != 1) return false;
      std::vector<double> w((size_t) n);
      out[0] = sl_num_lrv(n, x, x + n, par[1], w.data());
      return true;
    }
    case 12: {
      if (np != 3) return false;
      const int64_t T = (int64_t) par[0], k = (int64_t) par[1];
      if (T < 1 || k < 1 || nx != T * k || nout != k * k + 1 || T > INT_MAX || k > INT_MAX) return false;
      int oob = 0;
      rv_nw_cov(T, k, x, par[2], out, &oob);
      out[k * k] = oob;
      return true;
    }
    case 14: {
      if (np != 3 || nout != 2) return false;
      std::vector<double> rf; rv_finite(nx, x, rf);
      const int64_t n = (int64_t) rf.size();
      const double sd = rv_sd(n, rf.data()), thr = par[2] != 0 ? SL_SD_FLACH : 0.0;
      out[1] = (n < 2 || !(sd > thr)) ? 1.0 : 0.0;
      out[0] = rv_psr(n, rf.data(), par[0], par[1], cx);
      return true;
    }
    case 15: {
      if (np != 4 || nout != 7) return false;
      const double target = par[0], prob = par[1], ppy = par[2], thr = par[3] != 0 ? SL_SD_FLACH : 0.0;
      std::vector<double> z, w; rv_mom m;
      rv_moments(nx, x, z, w, m);
      out[0] = (nx < 2 || !(m.s > thr)) ? 1.0 : 0.0;
      const double sr0 = target / std::sqrt(ppy);
      double need = INFINITY;
      if (!(m.sr <= sr0)) {
        double q = 0.0; rv_norm(1, 1, &prob, 1, &q, cx);
        const double t = q / (m.sr - sr0), t2 = t * t;
        need = 1 + (m.den * t2);
      }
      const double dn = (double) nx;
      out[1] = m.sr * std::sqrt(ppy); out[2] = dn; out[3] = need; out[4] = need / ppy; out[5] = dn / ppy;
      out[6] = dn >= need ? 1.0 : 0.0;
      return true;
    }
    case 16: {
      if (np < 1) return false;
      if (par[0] == 0) {
        if (np != 4) return false;
        const int64_t n = (int64_t) par[1], N = (int64_t) par[2]; const int metric = (int) par[3];
        if (n < 0 || N < 0 || nx != n * N || nout != N + 2 || metric < 0 || metric > 3) return false;
        int64_t nlt = 0, nna = 0;
        rv_col_metric(n, N, x, metric, out, &nlt, &nna);
        out[N] = (double) nlt; out[N + 1] = (double) nna;
        return true;
      }
      if (np != 6) return false;
      const double n = par[1]; const int64_t m1 = (int64_t) par[2], m2 = (int64_t) par[3], m3 = (int64_t) par[4];
      const int metric = (int) par[5];
      if (m1 < 0 || m2 < 0 || m3 < 0 || nx != m1 + m2 + m3 || metric < 0 || metric > 3) return false;
      const int64_t L = metric == 0 ? ((m2 > 0 && m3 > 0) ? std::max(m2, m3) : 0) : (metric == 3 ? m1 : m2);
      if (nout != L + 1 || (L > 0 && m1 == 0 && metric != 2)) return false;
      const double* s1 = x; const double* v = x + m1; const double* c1 = v + m2;
      int64_t nna = 0;
      for (int64_t i = 0; i < L; ++i) {
        const double a = m1 > 0 ? s1[i % m1] : 0.0;
        switch (metric) {
          case 0: {
            const double c = c1[i % m3];
            out[i] = pbo_metric(n, a, v[i % m2], 0.0, 0.0, c, 0);
            if (std::isnan((v[i % m2] - c * c / n) / (n - 1))) ++nna;
            break;
          }
          case 1: out[i] = pbo_metric(n, a, 0.0, v[i % m2], 0.0, 0.0, 1); if (std::isnan(v[i % m2] / n)) ++nna; break;
          case 2: out[i] = pbo_metric(n, a, 0.0, 0.0, v[i % m2], 0.0, 2); break;
          default: out[i] = pbo_metric(n, a, 0.0, 0.0, 0.0, 0.0, 3);
        }
      }
      out[L] = (double) nna;
      return true;
    }
    case 17: {
      if (np != 2) return false;
      const int64_t n = (int64_t) par[0], N = (int64_t) par[1];
      if (n < 0 || N < 0 || nx != n * N || nout != 2 * N) return false;
      for (int64_t j = 0; j < N; ++j) {
        const double sd = rv_sd(n, x + n * j);
        out[j] = sd; out[N + j] = (sd == sd && !(sd > SL_SD_FLACH)) ? 1.0 : 0.0;
      }
      return true;
    }
    case 18: {
      if (np != 2) return false;
      const int64_t n = (int64_t) par[0], N = (int64_t) par[1];
      if (n < 0 || N < 2 || nx != n * N || nout != 1) return false;
      out[0] = rv_rho_linear(n, N, x);
      return true;
    }
    case 19:
      if (np != 3 || nout != nx || !(par[1] == 1 || par[1] == 2 || par[1] == 3)) return false;
      return rv_p_adjust(nx, x, par[0], (int) par[1], par[2] != 0, out);
    case 20:
      if (np != 2 || nout != 2) return false;
      rv_rank_tol(nx, x, (int64_t) par[0], par[1], out);
      return true;
    case 21: {
      if (np != 10 || nout != 11) return false;
      const int64_t n = (int64_t) par[0], N = (int64_t) par[1];
      if (n < 1 || N < 1 || nx != n * N || !(par[7] > 0)) return false;
      if ((par[8] == par[8] && !(par[8] >= 0 && std::isfinite(par[8]))) || (par[9] != 0 && par[9] != 1)) return false;
      rv_dsr(n, N, x, (int64_t) par[2], par[3], par[4] != 0, par[5] != 0, par[6] != 0, par[7], par[8], (int) par[9], out,
             cx);
      return true;
    }
    case 22: {
      if (np != 5 || nout != 13 * nx || !(par[0] >= 1) || !(par[1] > 0)) return false;
      if (par[4] == 0) return rv_haircut(nx, x, par[0], par[1], par[2], par[3] != 0, out, cx);
      std::vector<double> sr((size_t) nx); const double sp = std::sqrt(par[1]);
      for (int64_t i = 0; i < nx; ++i) sr[(size_t) i] = x[i] / sp;            // Sharpe Ratios p. a. -> je Periode
      return rv_haircut(nx, sr.data(), par[0], par[1], par[2], par[3] != 0, out, cx);
    }
    case 23: {
      if (np != 3) return false;
      const int64_t n = (int64_t) par[0], p = (int64_t) par[1];
      if (n < 0 || p < 0 || nx != n * p || nout != n * p + 2 * p) return false;
      qr_scale_p(n, p, x, par[2] != 0, out, out + n * p, out + n * p + p);
      return true;
    }
    case 24: {
      if (np != 2) return false;
      const int64_t p = (int64_t) par[0];
      if (p < 0 || nx != 3 * p || nout != p) return false;
      qr_unscale_p(p, x, x + p, x + 2 * p, par[1] != 0, out);
      return true;
    }
    case 26: case 27: {
      if (np != 1 || nout != 2) return false;
      std::vector<double> w((size_t) (3 * nx + 2));
      int code = 0;
      out[0] = op == 26 ? sl_num_cvar_hist(nx, x, par[0], w.data(), &code) : sl_num_cdar_hist(nx, x, par[0], w.data(), &code);
      out[1] = code;
      return true;
    }
    case 28: {
      if (np != 6) return false;
      const int64_t T = (int64_t) par[0], N = (int64_t) par[1];
      const bool wo = par[5] != 0;
      if (T < 0 || N < 1 || N > INT_MAX || T > INT_MAX || nx != N + N * N + (wo ? 0 : T * N) || nout != 8 + 2 * N + 1)
        return false;
      rv_pf_summary(T, N, x, x + N, wo ? nullptr : x + N + N * N, par[2], par[3], par[4], wo, out);
      return true;
    }
    case 29: {
      if (np != 4) return false;
      const int64_t T = (int64_t) par[0], N = (int64_t) par[1];
      const int ms = (int) par[2];
      if (T < 0 || N < 1 || N > INT_MAX || T > INT_MAX || !(ms == 0 || ms == 1) || nout != 3 * N + 5 ||
          nx != N + (ms == 0 ? N * N : T * N)) return false;
      rv_risk_contrib(T, N, x, x + N, ms, par[3], out);
      return true;
    }
    case 30:
      if (np != 2 || nout != 4 || par[1] != 0) return false;            // regel: Stufe 1 nur 0
      rv_cpcv_metrics(nx, x, par[0], out);
      return true;
    case 51: {                                                      // .front_best, .front_flat
      if (np != 1 || nout != 2) return false;
      const int64_t n = (int64_t) par[0];
      if (n < 0 || nx != 2 * n) return false;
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
    case 52: {                                                      // .opt_flat
      if (np != 3) return false;
      const int64_t N = (int64_t) par[0];
      const int me = (int) par[1];
      const int regel = (int) par[2];
      if (N < 1 || nx != N * N || nout != N || (regel != 0 && regel != 1) || me < 0 || me > 10) return false;
      // regel 1 (seit 1.6.7): auch max_sharpe (5) und max_diversification (6) brechen ab
      const bool pruefen = me == 0 || (N > 1 && (me == 2 || me == 7 || me == 8 || (regel == 1 && (me == 5 || me == 6))));
      for (int64_t i = 0; i < N; ++i) {
        const double d = x[i + N * i];
        out[i] = pruefen && std::sqrt(d > 0 ? d : 0.0) <= SL_SD_FLACH ? 1 : 0;
      }
      return true;
    }
    case 53:                                                        // Standard-block von portfolio_optimize(resample)
      if (np != 1 || nx != 0 || nout != 1 || !(par[0] >= 0)) return false;
      out[0] = boot_block_std((int64_t) par[0]);
      return true;
    case 54: {                                                      // Blocksummen von overfit_pbo
      if (np != 4) return false;
      const int64_t T = (int64_t) par[0], N = (int64_t) par[1], S = (int64_t) par[2];
      if (T < 1 || N < 1 || S < 1 || nx != T * N || nout != 5 * S * N + 5 * N) return false;
      return pbo_blocks(T, N, S, (int) par[3], x, out);
    }
    case 55:                                                        // Dashboard (rv_dash)
      return rv_dash(nx, x, np, par, nout, out);
    case 56:                                                        // Bootstrap (rv_boot)
      return rv_boot(nx, x, np, par, nout, out);
    case 57:                                                        // Entnahme (rv_wd)
      return rv_wd(nx, x, np, par, nout, out);
    case 58:                                                        // dependence, regimes, vine (rv_dep)
      return rv_dep(nx, x, np, par, nout, out);
    case 59:                                                        // deep_analysis, data_prep, Hilfen (rv_da)
      return rv_da(nx, x, np, par, nout, out);
    case 60:                                                        // optimize, analysis_tests (rv_optat)
      return rv_optat(nx, x, np, par, nout, out);
    case 61:                                                        // overfitting, param_search, sensitivity (rv_ofps)
      return rv_ofps(nx, x, np, par, nout, out);
    case 62:                                                        // signals, tactical, planning, tax_tariff (rv_tsp)
      return rv_tsp(nx, x, np, par, nout, out);
    case 63:                                                        // backcast, scenarios, Bindungshuellen (rv_bcsc)
      return rv_bcsc(nx, x, np, par, nout, out);
    case 64:                                                        // Engine-Schicht (rv_eng)
      return rv_eng(nx, x, np, par, nout, out);
    case 65:                                                        // svg, indicators, regime_hmm, dashboard (rv_svix)
      return rv_svix(nx, x, np, par, nout, out);
    case 66: {                                                      // Spalten ohne Schwankung (sl_num_flach)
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
    case 41: {
      if (np != 2) return false;
      const int64_t n = (int64_t) par[0], M = (int64_t) par[1];
      if (n < 0 || M < 1 || nx != 5 * n || nout != 9 * M + 1) return false;
      for (int64_t i = 0; i < n; ++i) if (!(x[i] >= 1 && x[i] <= (double) M)) return false;
      return rv_cpcv_summary(n, M, x, x + n, x + 2 * n, x + 3 * n, x + 4 * n, out);
    }
    case 31: {
      if (np != 4) return false;
      const int64_t T = (int64_t) par[0], k = (int64_t) par[1];
      const int tr = (int) par[2];
      if (T < 0 || k < 0 || nx != T * k || nout != 2 * k || tr < 0 || tr > 2) return false;
      rv_block_length(T, k, x, tr, par[3] != 0, out);
      return true;
    }
    case 32: {
      if (np != 3) return false;
      const int64_t n1 = (int64_t) par[0], n2 = (int64_t) par[1], n3 = (int64_t) par[2];
      if (n1 < 0 || n2 < 0 || n3 < 0 || nx != n1 + n2 + n3 || nout != n3 + 2) return false;
      int code = 0, lw = 0;
      if (!rv_wquantile(n1, x, n2, x + n1, n3, x + n1 + n2, out, &code, &lw)) return false;
      out[n3] = code; out[n3 + 1] = lw;
      return true;
    }
    case 33: {
      if (np != 5 || !(par[4] == 0 || par[4] == 1)) return false;    // intervall 1 (seit 1.6.7): Wilson dahinter
      const int art = (int) par[0], ri = (int) par[3];
      const bool iv = par[4] == 1;
      const int64_t n1 = (int64_t) par[1], n2 = (int64_t) par[2];
      if (n1 < 0 || n2 < 0) return false;
      if (art == 0) {
        if (nx != n1 + n2 || nout != (iv ? 8 : 6)) return false;
        rv_wprob_v(n1, x, n2, x + n1, out);
        if (iv) rv_wilson(out[0], out[1], out + 6);
        return true;
      }
      if (art != 1 || n1 != n2 || nx != 3 * n1 || nout != (iv ? 12 : 10) || !(ri == 0 || ri == 1 || ri == 2)) return false;
      if (!rv_wprob_paired(n1, x, x + n1, x + 2 * n1, ri, out)) return false;
      if (iv) rv_wilson(out[0], out[1], out + 10);
      return true;
    }
    case 34:
      if (np != 2 || nout != 1) return false;
      if ((int64_t) par[0] < 0 || nx != 2 * (int64_t) par[0]) return false;
      out[0] = rv_wmean((int64_t) par[0], x, x + (int64_t) par[0], par[1] != 0);
      return true;
    case 35: {
      if (np != 6) return false;
      const int64_t n = (int64_t) par[0], m = (int64_t) par[1];
      if (n < 0 || m < 0 || nx != n + (n + 1) + m || nout != 4 * n + 1) return false;
      if ((par[4] != 0 && par[4] != 1) || (par[5] != 0 && par[5] != 1)) return false;
      return rv_ps_plateau(n, x, x + n, x + 2 * n + 1, m, par[2] != 0, par[3] != 0, out, (int) par[4], (int) par[5]);
    }
    case 36:
      if (np != 7 || nx != 0 || nout != 8) return false;
      rv_tax_rates(par[0], par[1], par[2] != 0, par[3], par[4] != 0, par[5], par[6] != 0, out);
      return true;
    case 37: {
      if (np != 5) return false;
      const int64_t n = (int64_t) par[0], a = (int64_t) par[1], nt = (int64_t) par[2];
      const int art = (int) par[3];
      if (n < 0 || a < 0 || !(nt == 0 || nt == n) || nx != n + n * a + nt) return false;
      if (nout != (art == 0 ? 2 * n : (n > 1 ? n - 1 : 0) + 2 * n)) return false;
      return rv_twr(n, a, nt, x, x + n, x + n + n * a, par[4], art, out);
    }
    case 43: {
      if (np != 6) return false;
      const int64_t T = (int64_t) par[0], m = (int64_t) par[1], nd = (int64_t) par[2];
      if (T < 0 || m < 1 || nd < 0 || nx != T * m + T + nd || nout != nd + 1) return false;
      return regime_pick(T, m, nd, x, x + T * m, x + T * m + T, (int) par[3], (int64_t) par[4], par[5], out);
    }
    case 44: {
      if (np == 4) {                                                // art 1: Mindestzahl (seit 1.6.7)
        const int64_t T = (int64_t) par[1], d = (int64_t) par[2], k = (int64_t) par[3];
        if (par[0] != 1 || T < 0 || d < 1 || k < 1 || nx != 0 || nout != 3) return false;
        hmm_mindest(T, d, k, out);
        return true;
      }
      if (np != 3) return false;
      const int64_t T = (int64_t) par[0], d = (int64_t) par[1];
      if (T < 0 || d < 1 || nx != T * d || (nout != d * d + 1 && (nout != d * d + 3 || T < 1))) return false;
      hmm_prep(T, d, x, par[2], out, nout == d * d + 3);
      return true;
    }
    case 45: {
      if (np != 5) return false;
      const int64_t T = (int64_t) par[0], d = (int64_t) par[1], k = (int64_t) par[2];
      if (T < 1 || d < 1 || k < 1 || nx != k * d + d * d * k + k * k + k + T * k || nout != k + k * k + 2 * k * d + 3 * k + 1)
        return false;
      return hmm_order(T, d, k, x, x + k * d, x + k * d + d * d * k, x + k * d + d * d * k + k * k,
                       x + k * d + d * d * k + k * k + k, par[3], par[4], out);
    }
    case 46: {
      if (np != 6 && np != 7) return false;
      const int64_t S = (int64_t) par[0], K = (int64_t) par[1], ng = (int64_t) par[4];
      const int64_t h = np == 7 ? (int64_t) par[6] : 0;
      if (S < 1 || K < 1 || ng < 2 || h < 0 || nx != S * K + h || nout != 3 + ng + 2 + K + (np == 7 ? 1 : 0)) return false;
      return goal_grid(S, K, x, par[2], par[3], ng, (int) par[5], out, h, x + S * K);
    }
    case 47: {
      if (np != 5) return false;
      const int64_t T = (int64_t) par[0], d = (int64_t) par[1], k = (int64_t) par[2];
      const int art = (int) par[4];
      if (T < 0 || d < 1 || k < 1 || !(art == 0 || art == 1) || nx != T * d + (art == 0 ? T : 0) + d * d ||
          nout != k * d + d * d * k + k * k + 1)
        return false;
      return hmm_init(T, d, k, x, art == 0 ? x + T * d : nullptr, (int64_t) par[3], x + T * d + (art == 0 ? T : 0), out);
    }
    case 40:
      if (np != 2 || nout != 6 || (int64_t) par[0] != nx || nx < 0) return false;
      rv_ls_summary(nx, x, par[1], out);
      return true;
    case 42: {
      if (np != 5 || nout != 1) return false;
      const int64_t nq = (int64_t) par[2], nd = (int64_t) par[3];
      if (nq < 0 || nd < 0 || nx != nq + nd) return false;
      out[0] = rv_ess((int) par[0], par[1], nq, x, nd, x + nq, par[4] != 0);
      return true;
    }
    case 25: {
      if (np != 2 || (int64_t) par[0] < 0 || nx != 2 * (int64_t) par[0] || nout != 8) return false;
      const int64_t n = (int64_t) par[0];
      return rv_scen_risk(n, x, x + n, par[1], out);
    }
    case 48: {
      if (np != 4) return false;
      const int64_t n = (int64_t) par[0], d = (int64_t) par[1], w = (int64_t) par[2];
      if (n < 0 || d < 2 || nx != n * d || nout != n * (d * (d - 1) / 2) + 1 || (par[3] != 0 && par[3] != 1)) return false;
      return rv_dep_rollcor(n, d, x, w, (int) par[3], out);
    }
    case 49: {
      if (np != 3) return false;
      const int64_t n = (int64_t) par[0], d = (int64_t) par[1];
      if (n < 0 || d < 2 || nx != n * d || nout != d + 1 || par[2] != 0) return false;
      return rv_dep_block(n, d, x, out);
    }
    case 50: {
      if (np != 5) return false;
      const int64_t n = (int64_t) par[0], na = (int64_t) par[1], m = (int64_t) par[2];
      if (n < 0 || na < 1 || m < 0 || nx != n * (1 + na + m) || nout != na * (8 + 3 * n)) return false;
      return rv_tail_covar(n, na, m, x, x + n, x + n + n * na, par[3], (int64_t) par[4], out);
    }
    case 38: {
      if (np != 3 || nout != 4 || nx < 0 || !(par[2] == 0 || par[2] == 1)) return false;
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
    case 39: {
      if (np != 4) return false;
      const int w = (int) par[0]; const int64_t na = (int64_t) par[1], nb = (int64_t) par[2];
      if (na < 0 || nb < 0 || nx != na + nb) return false;
      const double* a = x; const double* b = x + na;
      const int64_t L = (na > 0 && nb > 0) ? std::max(na, nb) : 0;
      switch (w) {
        case 1: case 2:
          if (nout != L) return false;
          if (na == 1 && nb == 1) out[0] = w == 1 ? sl_pow1m(a[0], b[0]) : sl_cagr_q(a[0], b[0]);
          else for (int64_t i = 0; i < L; ++i)
            out[i] = w == 1 ? sl_r_pow1(1 + a[i % na], b[i % nb]) - 1 : sl_r_pow1(a[i % na], 1 / b[i % nb]) - 1;
          return true;
        case 3: {
          if (nb != 0 || nout != na + 1) return false;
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
          if (nb != 0 || nout != 1) return false;
          std::vector<double> wk((size_t) na);
          out[0] = w == 4 ? sl_geo_ret(na, a, wk.data()) : sl_geo_ann(na, a, par[3], wk.data());
          return true;
        }
        case 6:
          if (nout != L) return false;
          for (int64_t i = 0; i < L; ++i) {
            const int e = sl_near_eq3(a[i % na], b[i % nb], par[3]);
            out[i] = e < 0 ? SIMLEV_NA : (double) e;
          }
          return true;
        default:
          return false;
      }
    }
    default:
      return false;
  }
}

}  // namespace simlev

#endif
