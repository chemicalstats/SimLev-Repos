// core/slk_pla_research.h
// Rechenkerne der Zielplanung: goal_dp, goal_forward, reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_pla.cpp und r/src/b_pla_research.cpp auf (sie wandeln nur die
// R-Objekte um), Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_pla.cpp und python/src/_ext_pla_research.cpp).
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
//   goal_dp             Rueckwaertsrekursion von planning_goal() (seit 1.5.0)
//
// Inhalt:     rv_op_46; Rechenarten rv_dash_13, rv_ofps_9, rv_ofps_10, rv_ofps_12,
//             rv_ofps_13 mit SL_LS_STUECK und GOAL_PLOT_TEIL.
#ifndef SLK_PLA_RESEARCH_H
#define SLK_PLA_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (hier eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gsp_special.h"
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
#include "slk_kon_research.h"

#define GOAL_GLEICH_TOL (1e-9)
#define GOAL_WMIN_MIN (1e-6)
#define GOAL_WMIN_TEILER 1000
#define GOAL_DOPPEL_REL (1e-12)
#define GOAL_R_MIN (1e-300)
#define GOAL_ZEILEN_MIN 100
#define GOAL_PLOT_TEIL 20       /* Ausschnitt der Zielplanung: untere Grenze goal / 20 bzw. start_value / 20 */
namespace simlev {

// Laengen und Bereiche der Kerne dieser Datei (Meldungen wie die Pruefhilfen, slc_gkx_internal.h): ist == soll
// bzw. ist >= soll; pla_prod_ bildet a b ohne Ueberlauf (negativer Faktor oder Ueberlauf: Fehler); pla_bereich_ meldet
// einen Wert ausserhalb seines Bereichs (Text der Grenzen in bereich)
static inline void pla_len_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist != soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt %lld Werte", fn, feld, (long long) ist, (long long) soll);
}
static inline void pla_cap_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist < soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt mindestens %lld Werte", fn, feld, (long long) ist,
                (long long) soll);
}
static inline int64_t pla_prod_(const char* fn, const char* feld, int64_t a, int64_t b) {
  int64_t p = 0;
  if (a < 0 || b < 0 || __builtin_mul_overflow(a, b, &p))
    SIMLEV_FAIL("interner Fehler: %s: Laenge von %s nicht darstellbar (%lld x %lld)", fn, feld, (long long) a,
                (long long) b);
  return p;
}
static inline void pla_bereich_(const char* fn, const char* arg, double wert, bool innen, const char* bereich) {
  if (!innen) SIMLEV_FAIL("interner Fehler: %s: %s = %.17g außerhalb %s", fn, arg, wert, bereich);
}

// ---------------------------------------------------------------------------
// Zielplanung: Rueckwaertsrekursion von planning_goal() ueber das Vermoegensgitter (seit 1.5.0; bis 1.4.3 in den
// Sprachen)
// ---------------------------------------------------------------------------
// R: S x K Brutto-Renditen, grid (ng, aufsteigend), cf (horizon Zahlungen), goal, wmin, wmax, sv (Startwert),
// tie_score (K: K + 1 - Rang der Streuung); S (Zahl der Szenarien) als int64_t, K, ng und horizon (Strukturgroessen)
// als int. Rechnung wie die fruehere Sprachfassung:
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
// Seit 1.7.0 regel_oben 0: Wert ueber dem Raster aus den Zahlungen (goal_spaete_entnahme): folgt einer Einzahlung
// spaeter eine Entnahme, gilt ueber wmax der Wert am oberen Rasterende (approx mit rule = 2, nicht 1; das Raster
// reicht dann bis 20 x max(goal, start, Summe der Entnahmen), goal_grid); sonst 1 * (wmax >= goal) wie bis 1.6.6.
// Andere Werte sind fuer eine spaetere Regel vorgesehen und werden abgelehnt, Rueckgabe -1.
// Am Anfang (vor jeder Arbeit; falsch: interner Fehler): S >= 1, K >= 1, ng >= 2, horizon >= 1; Laengen n_R = S K,
// n_tie_score = K, cap_pol >= horizon ng, cap_Vt >= ng (horizon + 1); grid ng, cf horizon, stat K.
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

static int64_t goal_dp(int64_t S, int K, int64_t n_R, const double* R, int ng, const double* grid, int horizon,
                       const double* cf, double goal, double wmin, double wmax, double sv, int64_t n_tie_score,
                       const double* tie_score, double* stat, int64_t cap_pol, int* pol, int64_t cap_Vt, double* Vt,
                       double* p_dp, int regel_oben = 0) {
  static const char* fn = "goal_dp";
  pla_bereich_(fn, "S", (double) S, S >= 1, "[1, Inf)");
  pla_bereich_(fn, "K", K, K >= 1, "[1, Inf)");
  pla_bereich_(fn, "ng", ng, ng >= 2, "[2, Inf)");
  pla_bereich_(fn, "horizon", horizon, horizon >= 1, "[1, Inf)");
  pla_len_(fn, "R", n_R, pla_prod_(fn, "R", S, K));
  pla_len_(fn, "tie_score", n_tie_score, K);
  pla_cap_(fn, "pol", cap_pol, pla_prod_(fn, "pol", horizon, ng));
  pla_cap_(fn, "Vt", cap_Vt, pla_prod_(fn, "Vt", ng, (int64_t) horizon + 1));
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
    slc_r_approx((int64_t) ux.size(), ux.data(), yy, (int64_t) lw.size(), lw.data(), 1, yy[0], yy[ux.size() - 1], 0.0,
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
    slc_r_rowsums(ng, S, X.data(), 0, 1, e);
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
// Seit 1.7.0: Zielplanung und Regimemodell der Sprachen (reg_regime_pick, reg_hmm_prep, reg_hmm_mindest, reg_hmm_order, pla_goal_grid, reg_hmm_init und goal_forward; bis 1.6.6
// rechnete jede Sprache Raster, Vorwaertssimulation, Startwerte, Ordnung der Zustaende und regime_states selbst)
// ---------------------------------------------------------------------------

// planning_goal, Raster und Rangfolge (op 46). regel_oben 0: wmax = 20 max(goal, start), seit 1.7.0 mit den Zahlungen cf
// (h > 0) bei einer Entnahme nach einer Einzahlung (goal_spaete_entnahme) 20 max(goal, start, Summe der Entnahmen)
// (andere Werte vorgesehen, abgelehnt); wmin = max(1e-6, min(positive von goal, start) / 1000); g0 = exp(seq(log wmin, log wmax, length.out =
// n_grid)) ohne Punkte relativ <= 1e-12 neben Ziel (> 0) oder Start, dazu diese, sortiert, eindeutig; risk_rank =
// rank(sd der Spalten von log(pmax(R, 1e-300)), ties "first"). out: wmin, wmax, ng, grid (Platz n_grid + 2), risk_rank (K),
// mit cf (h > 0) dazu 1 = weniger als GOAL_ZEILEN_MIN Szenariozeilen (Hinweis der Huelle).
// Bereiche (falsch: interner Fehler): start endlich > 0, goal endlich >= 0.
static bool goal_grid(int64_t S, int64_t K, const double* R, double start, double goal, int64_t n_grid, int regel_oben,
                      double* out, int64_t h = 0, const double* cf = nullptr) {
  if (regel_oben != 0 || n_grid < 2 || S < 1 || K < 1) return false;
  pla_bereich_("goal_grid", "start", start, std::isfinite(start) && start > 0, "(0, Inf)");
  pla_bereich_("goal_grid", "goal", goal, std::isfinite(goal) && goal >= 0, "[0, Inf)");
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
// Am Anfang (vor der ersten Ziehung; falsch: interner Fehler): Laengen n_R = S K, n_policy = horizon ng, cap_choice >=
// horizon n_sim, cap_kz >= 3 (grid ng, cf horizon, terminal und success n_sim); Werte von policy in 1..K oder INT_MIN.
static bool goal_forward(int64_t S, int64_t K, int64_t n_R, const double* R, int64_t ng, const double* grid,
                         int64_t horizon, const double* cf, int64_t n_policy, const int* policy, double start,
                         double goal, double wmin, int64_t n_sim, double p_dp, sl_rng* rs, double* terminal,
                         int64_t cap_choice, int* choice, int* success, int64_t cap_kz, double* kz, int* warn,
                         sl_ctx* cx) {
  if (S < 1 || K < 1 || ng < 1 || horizon < 0 || n_sim < 1) return false;
  {
    static const char* fn = "goal_forward";
    pla_len_(fn, "R", n_R, pla_prod_(fn, "R", S, K));
    const int64_t np = pla_prod_(fn, "policy", horizon, ng);
    pla_len_(fn, "policy", n_policy, np);
    pla_cap_(fn, "choice", cap_choice, pla_prod_(fn, "choice", horizon, n_sim));
    pla_cap_(fn, "kz", cap_kz, 3);
    for (int64_t i = 0; i < np; ++i)
      if (policy[i] != INT_MIN && (policy[i] < 1 || policy[i] > K)) {
        char nm[48];
        std::snprintf(nm, sizeof nm, "policy[%lld]", (long long) i);
        pla_bereich_(fn, nm, policy[i], false, "[1, K] oder NA");
      }
  }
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
    if (sl_sample(cx, rs, S, n_sim, 1, 0, nullptr, draw.data()) != SL_OK) return false;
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

// op 46 (pla_goal_grid; Belegung in core/README.md)
static inline bool rv_op_46(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_46";
  if (np != 7) rv_len_(fn, "par", np, 6);
  const int64_t S = rv_i64_(fn, par, 0, 1, RV_N_MAX), K = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  const int64_t ng = rv_i64_(fn, par, 4, 2, RV_N_MAX);
  const int regel = rv_int_(fn, par, 5, 0, 0);
  const int64_t h = np == 7 ? rv_i64_(fn, par, 6, 0, RV_N_MAX) : 0;
  rv_len_(fn, "x", nx, rv_n(S) * K + h); rv_len_(fn, "out", nout, 3 + ng + 2 + K + (np == 7 ? 1 : 0));
  return goal_grid(S, K, x, par[2], par[3], ng, regel, out, h, x + S * K);
}

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

static const double SL_LS_STUECK = 1e-9;          // Stueckzahl der Einmalanlage konstant: |u - u[1]| <= 1e-9 max(1, |u[1]|)

// op 55 Art 13 (rv_dash; pla_goal_keep): Ausschnitt der Zielplanung (plot von planning_goal)
static inline bool rv_dash_13(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  // seit 1.7.0: Gitterwerte von min(goal / 20, sv / 2) bis max(3 goal, 2 sv), bei goal <= 0 von sv / 20 bis 3 sv;
  // nur Werte > 0 (log10); liegt keiner im Ausschnitt, alle Werte > 0. out n: 1 gezeichnet, 0 nicht
  rv_len_(fn, "par", np, 4);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, n); rv_len_(fn, "out", nout, n);
  const double goal = par[2], sv = par[3];
  const double lo = goal > 0 ? std::min(goal / GOAL_PLOT_TEIL, sv / 2) : sv / GOAL_PLOT_TEIL;
  const double hi = goal > 0 ? std::max(3 * goal, 2 * sv) : 3 * sv;
  int64_t nk = 0;
  for (int64_t i = 0; i < n; ++i) { const bool k = x[i] >= lo && x[i] <= hi && x[i] > 0; out[i] = k ? 1 : 0; nk += k; }
  if (nk == 0) for (int64_t i = 0; i < n; ++i) out[i] = x[i] > 0 ? 1 : 0;
  return true;
}

// op 61 Art 9 (rv_ofps; pla_ls_dca_end): planning_lumpsum_vs_dca: Stueckzahl konstant, DCA-Ende
static inline bool rv_ofps_9(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  if (np != 4) rv_len_(fn, "par", np, 3);
  rv_len_(fn, "out", nout, 2);
  const int64_t A = rv_i64_(fn, par, 1, 0, RV_N_MAX), m = rv_i64_(fn, par, 2, 1, RV_N_MAX);
  rv_len_(fn, "x", nx, rv_n(2) * A * m + 4 * A + 3);
  // seit 1.7.0 par[3] = 1: Naeherung erzwingen (Liquidation mit Kosten am Horizont, die die Stueckzahlen der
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

// op 61 Art 10 (rv_ofps; pla_ratio): a / b bzw. a / b - 1
static inline bool rv_ofps_10(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, nx / 2 * 2); rv_len_(fn, "out", nout, nx / 2);
  const int64_t n = nx / 2;
  for (int64_t i = 0; i < n; ++i) out[i] = par[1] != 0 ? x[i] / x[n + i] - 1 : x[i] / x[n + i];
  return true;
}

// op 61 Art 13 (rv_ofps; pla_ls_start_dates): planning_lumpsum_vs_dca: Starttermine
static inline bool rv_ofps_13(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  // seit 1.7.0: jeder Monatserste des Kalenders ab dem ersten Datentag bis last_ok ist ein Start, wenn im selben
  // Monat ab dem Ersten eine Zeile mit mindestens einem Kurs (nicht NA/NaN) liegt; out: Zahl m, m Monatserste,
  // m erste Handelstage (Tageszahlen)
  rv_len_(fn, "par", np, 4);
  const int64_t n = rv_i64_(fn, par, 1, 1, RV_N_MAX), A = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, rv_n(n) * (1 + A)); rv_len_(fn, "out", nout, 1 + 2 * n);
  const double last_ok = par[3];
  const double* dy = x;
  std::vector<double> th;
  for (int64_t i = 0; i < n; ++i) {
    bool h = A == 0;
    for (int64_t a = 0; a < A && !h; ++a) { const double v = x[n + a * n + i]; h = v == v; }
    if (h) th.push_back(dy[i]);
  }
  if (!(std::fabs(dy[0]) <= 1e15) || !(std::fabs(dy[n - 1]) <= 1e15))   // sonst Ueberlauf der Tagesnummer
    SIMLEV_FAIL("interner Fehler: %s: Tag nicht endlich", fn);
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

// op 61 Art 12 (rv_ofps; pla_ls_open_interest): planning_lumpsum_vs_dca: Zinsen der offenen Raten
static inline bool rv_ofps_12(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  // seit 1.7.0: der noch nicht gezahlte Betrag (amount - gezahlte Raten) liegt mit dem Zins cash_rate als Geld und
  // waechst je Kalendertag mit (1 + cash_rate / 100)^(1 / 365,25) wie das Geld in simulation(); Raten an den Tagen,
  // an denen invested steigt (und am ersten Tag); Rest nach der letzten Rate = Zinsen (mit der letzten Rate angelegt)
  rv_len_(fn, "par", np, 4); rv_len_(fn, "out", nout, 1);
  const int64_t n = rv_i64_(fn, par, 1, 1, RV_N_MAX), M = rv_i64_(fn, par, 3, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 + 2 * n);
  const double amount = x[0], rate = x[1], cr = par[2] != par[2] ? 0.0 : par[2];
  const double* inv = x + 2; const double* dy = inv + n;
  double g = 1.0;
  if (cr != 0) { const double b = 1 + cr / 100; sl_r_pow(1, &b, 1 / 365.25, &g); }
  double bal = amount - rate, last = dy[0];
  int64_t paid = 1;
  for (int64_t i = 1; i < n && paid < M; ++i) {
    if (!(inv[i] > inv[i - 1])) continue;
    for (int64_t d = (int64_t) last; d < (int64_t) dy[i]; ++d) bal = bal * g;
    last = dy[i];
    bal = bal - rate;
    ++paid;
  }
  out[0] = bal;
  return true;
}
}  // namespace

#endif
