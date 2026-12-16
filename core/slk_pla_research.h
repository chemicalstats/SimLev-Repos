// core/slk_pla_research.h
// Rechenkerne der Zielplanung: goal_dp, goal_forward, reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_iba.cpp und r/src/b_pla.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_iba.cpp und python/src/_ext_pla.cpp).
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
// Inhalt:     rv_op_46.
#ifndef SLK_PLA_RESEARCH_H
#define SLK_PLA_RESEARCH_H

// Gleitkomma wie im Pilot (slk_iho_core.h): Abbruch bei -ffast-math; kein
// Zusammenziehen von a * b + c zu fma. Das Pragma steht nur dort, wo der Compiler
// fma ueberhaupt erzeugen kann (__FP_FAST_FMA, etwa aarch64 oder -mfma): auf
// x86-64 ohne FMA ist -ffp-contract=off wirkungslos, das GCC-Pragma optimize
// veraendert dort aber die Codeerzeugung der ganzen Datei (geprueft), und R soll
// denselben Maschinencode wie vor der Teilung ausfuehren. Python baut immer mit
// -ffp-contract=off (setup.py) und setzt SIMLEV_FP_CONTRACT_BY_FLAG; Julia ebenso
// (julia/deps/build.jl, C-ABI-Huelle in libslc).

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

#define GOAL_GLEICH_TOL (1e-9)
#define GOAL_WMIN_MIN (1e-6)
#define GOAL_WMIN_TEILER 1000
#define GOAL_DOPPEL_REL (1e-12)
#define GOAL_R_MIN (1e-300)
#define GOAL_ZEILEN_MIN 100
namespace simlev {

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
// Seit 1.7.0 regel_oben 0: Wert ueber dem Raster aus den Zahlungen (goal_spaete_entnahme): folgt einer Einzahlung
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
// Seit 1.7.0: Zielplanung und Regimemodell der Sprachen (research_vec ops 43 bis 47 und goal_forward; bis 1.6.6
// rechnete jede Sprache Raster, Vorwaertssimulation, Startwerte, Ordnung der Zustaende und regime_states selbst)
// ---------------------------------------------------------------------------

// planning_goal, Raster und Rangfolge (op 46). regel_oben 0: wmax = 20 max(goal, start), seit 1.7.0 mit den Zahlungen cf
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

// research_vec op 46
static inline bool rv_op_46(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  if (np != 6 && np != 7) return false;
  const int64_t S = (int64_t) par[0], K = (int64_t) par[1], ng = (int64_t) par[4];
  const int64_t h = np == 7 ? (int64_t) par[6] : 0;
  if (S < 1 || K < 1 || ng < 2 || h < 0 || nx != S * K + h || nout != 3 + ng + 2 + K + (np == 7 ? 1 : 0)) return false;
  return goal_grid(S, K, x, par[2], par[3], ng, (int) par[5], out, h, x + S * K);
}
}  // namespace

#endif
