// core/slk_ueb_research.h
// Rechenkerne der Ueberanpassungstests: PBO, Sharpe-Test, Reality Check, Walk-Forward, reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_ueb.cpp und r/src/b_ueb_research.cpp auf (sie wandeln nur die
// R-Objekte um), Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_ueb.cpp und python/src/_ext_ueb_research.cpp).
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
//   pbo_cscv            Aufteilungen der CSCV von overfit_pbo() (seit 1.5.0)
//   sharpe_delta, sharpe_boot, reality_check  (seit 1.7.0) sharpe_test und overfit_reality_check mit ihren
//                      Schleifen ueber die Wiederholungen (Ziehungen aus dem
//                      uebergebenen Strom sl_rng)
//   wf_windows, wf_series  (seit 1.7.0) Fenster, Reihen und Zusammenfassung von overfit_walk_forward
//
// Inhalt:     near_eq, rv_ofps_mean_lgl, rv_op_14, rv_op_15, rv_op_16, rv_op_17, rv_op_21, rv_op_22, rv_op_54,
//             rv_op_35; Rechenarten rv_dash_14, rv_da_9, rv_optat_2, rv_ofps_0 bis
//             rv_ofps_4, rv_ofps_5_6 (Art 5 und 6), rv_ofps_11.
#ifndef SLK_UEB_RESEARCH_H
#define SLK_UEB_RESEARCH_H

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
#include "slk_por_research.h"

#define LW_PIVOT_REL (1e-12)     /* Pivot gilt als 0, wenn |Pivot| <= 1e-12 x größter Betrag der Matrix (singulär) */
#define NEAR_EQ_TOL (1e-12)
#define PBO_BLOCK_N 2000
#define TAIL_INT_SCHRITTE_MAX 200000
#define TAIL_INT_ABBRUCH_LOG (-60)
#define TAIL_INV_IT_MAX 200
#define TAIL_INV_TOL (1e-15)
#define SPA_GEWICHT_MIN (1e-17)
#define PSR_NENNER_MIN (1e-12)
#define HAIRCUT_P_MIN (1e-290)
#define RC_OMEGA_MIN (1e-12)
#define WF_IS_N_MIN 20
namespace simlev {

// Laengen und Bereiche der Kerne dieser Datei (Meldungen wie die Pruefhilfen, slc_gkx_internal.h): ist == soll
// bzw. ist >= soll; ueb_prod_ bildet a b ohne Ueberlauf (negativer Faktor oder Ueberlauf: Fehler); ueb_bereich_ meldet
// einen Wert ausserhalb seines Bereichs (Text der Grenzen in bereich); ueb_par_i64_ wandelt einen ganzzahligen Wert aus
// par[] erst nach der Pruefung (endlich, ganzzahlig, in [lo, hi]) um (ganzzahlige Steuerwerte: por_par_int_)
static inline void ueb_len_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist != soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt %lld Werte", fn, feld, (long long) ist, (long long) soll);
}
static inline void ueb_cap_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist < soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt mindestens %lld Werte", fn, feld, (long long) ist,
                (long long) soll);
}
static inline int64_t ueb_prod_(const char* fn, const char* feld, int64_t a, int64_t b) {
  int64_t p = 0;
  if (a < 0 || b < 0 || __builtin_mul_overflow(a, b, &p))
    SIMLEV_FAIL("interner Fehler: %s: Laenge von %s nicht darstellbar (%lld x %lld)", fn, feld, (long long) a,
                (long long) b);
  return p;
}
static inline void ueb_bereich_(const char* fn, const char* arg, double wert, bool innen, const char* bereich) {
  if (!innen) SIMLEV_FAIL("interner Fehler: %s: %s = %.17g außerhalb %s", fn, arg, wert, bereich);
}
static inline int64_t ueb_par_i64_(const char* fn, const char* arg, double x, double lo, double hi) {
  if (!(x >= lo && x <= hi && x == std::floor(x)))
    SIMLEV_FAIL("interner Fehler: %s: %s = %.17g außerhalb [%.17g, %.17g]", fn, arg, x, lo, hi);
  return (int64_t) x;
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
// Ausgaben lam, isb, oosb, oosm (je C). S (Bloecke) und N (Strategien) int, C (Aufteilungen) int64_t. Am Anfang
// (falsch: interner Fehler): S gerade >= 2, N >= 1, C >= 0, metric
// 0..3, Laengen n_B = 5 S N, n_T = 5 N, n_combos = (S / 2) C, Werte von combos in 1..S.
// Seit 1.6.5: Sharpe bzw. Sortino einer Haelfte ohne Schwankung (Standardabweichung
// bzw. Abwaertsschwankung <= 1e-10 je Periode, seit 1.7.0 SL_SD_FLACH in core/slc_gnu_num.h) ist NA statt m / sqrt(1e-300) (bis 1.6.4
// ~1e146, der Punkt wurde in jeder solchen Aufteilung gewaehlt). Bei "geometric" traegt c1 die Zahl der
// Totalverluste (Rendite <= -1; sl dann ohne diese Perioden); eine Haelfte mit Totalverlust hat die Kennzahl -1 (bis
// 1.6.4 -Inf - (-Inf) = NaN in allen Aufteilungen).
// Seit 1.7.0 die eine Kennzahlfunktion auch fuer .of_metric/.of_col_metric (ueb_col_metric, ueb_of_metric; "geometric" dort mit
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

// Vergleich mit Toleranz (seit 1.6.5; seit 1.7.0 die eine Fassung sl_near_eq in core/slc_gnu_num.h, wie .near_eq in R):
// |a - b| <= 1e-12 * max(1, |a|, |b|); NaN ergibt false
static inline bool near_eq(double a, double b) { return sl_near_eq(a, b, NEAR_EQ_TOL) != 0; }

static void pbo_cscv(int S, int N, int64_t C, int64_t n_B, const double* B, int64_t n_T, const double* T,
                     int64_t n_combos, const int* combos, double half, int metric, double* lam, double* isb,
                     double* oosb, double* oosm) {
  {
    static const char* fn = "pbo_cscv";
    ueb_bereich_(fn, "S", S, S >= 2 && S % 2 == 0, "{2, 4, 6, ...}");
    ueb_bereich_(fn, "N", N, N >= 1, "[1, Inf)");
    ueb_bereich_(fn, "C", (double) C, C >= 0, "[0, Inf)");
    ueb_bereich_(fn, "metric", metric, metric >= 0 && metric <= 3, "[0, 3]");
    ueb_len_(fn, "B", n_B, ueb_prod_(fn, "B", 5, ueb_prod_(fn, "B", S, N)));
    ueb_len_(fn, "T", n_T, ueb_prod_(fn, "T", 5, N));
    const int64_t nc = ueb_prod_(fn, "combos", S / 2, C);
    ueb_len_(fn, "combos", n_combos, nc);
    for (int64_t i = 0; i < nc; ++i)
      if (combos[i] < 1 || combos[i] > S) {
        char nm[48];
        std::snprintf(nm, sizeof nm, "combos[%lld]", (long long) i);
        ueb_bereich_(fn, nm, combos[i], false, "[1, S]");
      }
  }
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
  for (int64_t st = 0; st < C; st += 2000) {
    SIMLEV_CHECK_INTERRUPT();
    const int64_t k = std::min<int64_t>(C, st + PBO_BLOCK_N) - st;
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
      for (int b = 0; b < 5; ++b) { Im[b].resize(K * N); slc_matmul(k, S, N, Ind.data(), B + SN * b, Im[b].data()); }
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
// Seit 1.6.5: Hilfskerne fuer sharpe_deflated und sharpe_haircut (bis 1.6.6 auch fuer die Volatilitaetssteuerung der
// Taktik); je Rechenart eine Bindung in allen drei Sprachen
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

// Risikozustand der Volatilitaetssteuerung, expandierender Median und Drawdown-Polster (bis 1.6.6 hier, op 3 bis 5) seit 1.7.0 in core/slc_tak_tac.cpp (sl_tac_risk_vol, sl_tac_exposure_tv).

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
// |Pivot| <= LW_PIVOT_REL x größter Betrag von A; seit 1.7.0, bis 1.6.6 genau 0) bzw. nicht endlichem Ergebnis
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
// AR(1)-Naeherungen je Spalte, rho = sum v_t v_{t-1} / sum v_{t-1}^2. Seit 1.7.1 einheitenfrei: Gewicht je Spalte
// 1 / s2^2 (s2 Innovationsvarianz der AR(1)-Naeherung), also alpha(2) = sum 4 rho^2 / (1 - rho)^8 / sum 1 / (1 - rho)^4;
// bis 1.7.0 Gewichte 1 (alpha(2) = sum 4 rho^2 s2^2 / (1 - rho)^8 / sum s2^2 / (1 - rho)^4 wie PeerPerformance), dort
// hing die Bandbreite von der Masseinheit der Spalten ab. prew: Prewhitening nach Andrews & Monahan (1992): VAR(1) ohne
// Konstante per KQ, v = Residuen (m = T - 1), Kern-Schaetzer auf v und Rueckfaerbung (I - A)^-1 Psi_v (I - A)^-1'. Seit
// 1.7.1 rechnet die KQ-Schaetzung auf je Spalte normierten Momenten (D = diag(1 / s_i), s_i = Wurzel des Diagonalelements
// i von S00 = sum u_{t-1} u_{t-1}'): R = D S00 D, A~ = (D S10 D) R^-1 = D A D^-1, (I - A)^-1 = D^-1 (I - A~)^-1 D; die
// relative Pivotpruefung von lw_inverse sieht so nicht die Masseinheit (bis 1.7.0 auf S00 und I - A direkt, dort
// singulaer schon bei Streuungen je Periode um 1e-6). out: k x k (spaltenweise), Status (0 gut, 1 VAR(1) singulaer, 2
// Bandbreite nicht bestimmbar), Bandbreite bzw. Lag.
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
    std::vector<double> sc((size_t) k);                       // seit 1.7.1: Normierung je Spalte (Kopfkommentar)
    for (int i = 0; i < k; ++i) {
      sc[(size_t) i] = std::sqrt(S00[(size_t) (i * k + i)]);
      if (!(sc[(size_t) i] > 0.0) || !std::isfinite(sc[(size_t) i])) { out[kk] = 1.0; return; }
    }
    for (int i = 0; i < k; ++i)
      for (int j = 0; j < k; ++j) {
        S00[(size_t) (i * k + j)] = S00[(size_t) (i * k + j)] / sc[(size_t) i] / sc[(size_t) j];
        S10[(size_t) (i * k + j)] = S10[(size_t) (i * k + j)] / sc[(size_t) i] / sc[(size_t) j];
      }
    if (!lw_inverse(k, S00.data(), S00i.data())) { out[kk] = 1.0; return; }
    for (int i = 0; i < k; ++i)                                // A~ = (D S10 D) (D S00 D)^-1
      for (int j = 0; j < k; ++j) {
        slc_sum s = 0.0;
        for (int l = 0; l < k; ++l) s += S10[(size_t) (i * k + l)] * S00i[(size_t) (l * k + j)];
        A[(size_t) (i * k + j)] = s;
      }
    std::vector<double> IA((size_t) kk);
    for (int i = 0; i < k; ++i) for (int j = 0; j < k; ++j) IA[(size_t) (i * k + j)] = (i == j ? 1.0 : 0.0) - A[(size_t) (i * k + j)];
    if (!lw_inverse(k, IA.data(), Bi.data())) { out[kk] = 1.0; return; }
    for (int i = 0; i < k; ++i)                                // zurueck: A = D^-1 A~ D, (I - A)^-1 = D^-1 (I - A~)^-1 D
      for (int j = 0; j < k; ++j) {
        A[(size_t) (i * k + j)] = A[(size_t) (i * k + j)] * sc[(size_t) i] / sc[(size_t) j];
        Bi[(size_t) (i * k + j)] = Bi[(size_t) (i * k + j)] * sc[(size_t) i] / sc[(size_t) j];
      }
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
      const double rho = sxy / sxx, om = 1.0 - rho;          // seit 1.7.1 Gewicht 1 / s2^2 (Kopfkommentar)
      num += 4.0 * rho * rho / sl_pow(om, 8.0);
      den += 1.0 / sl_pow(om, 4.0);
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
// SPA-Studentisierung in overfit_reality_check, Hansen 2005):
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

// Dieselbe Kernvarianz fuer eine Spalte in O(T) (seit 1.7.1; Studentisierung je Wiederholung in reality_check):
// Wegen w_i = a_i + a_{T-i} mit a_j = (1 - j/T) rho^j und R(i) = R(T-i) ist T v = sum_t x_t (x_t + 2 u_t) mit
// u_t = sum_{j=1}^{T-1} a_j x_{(t+j) mod T}; mit P_t = sum_{j=1}^{T-1} rho^j x_{(t+j) mod T} gilt rueckwaerts
// u_{t-1} = rho ((1 - 1/T) x_t + u_t - P_t / T) und P_{t-1} = rho (x_t + P_t) - rho^T x_{t-1}; Start u_{T-1}, P_{T-1}
// direkt. Gleich spa_kernel_var bis auf die Rundung (ohne Weglassen der Lags mit Gewicht < SPA_GEWICHT_MIN).
// xc: um ihr Mittel verminderte Spalte; pw[j] = rho^j, aw[j] = (1 - j/T) rho^j (j = 0 .. T-1), rho = 1 - 1/block, rT = rho^T.
static double spa_kernel_var_lin(int64_t T, const double* xc, const double* pw, const double* aw, double rho, double rT) {
  slc_sum p0 = 0.0, u0 = 0.0;
  for (int64_t j = 1; j < T; ++j) { p0 += pw[(size_t) j] * xc[(size_t) (j - 1)]; u0 += aw[(size_t) j] * xc[(size_t) (j - 1)]; }
  const double dT = (double) T, q = 1.0 - 1.0 / dT;
  double P = p0, u = u0;
  slc_sum v = 0.0;
  for (int64_t t = T - 1; t >= 0; --t) {
    const double x = xc[(size_t) t];
    v += x * (x + 2.0 * u);
    if (t == 0) break;
    const double un = rho * ((q * x + u) - P / dT), Pn = rho * (x + P) - rT * xc[(size_t) (t - 1)];
    u = un; P = Pn;
  }
  const double r = (double) v / dT;
  return (r > 0.0 || r != r) ? r : 0.0;
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: Statistik-Helfer der Sprachen (ind_sa_lrv, ind_hac_cov, ueb_sharpe_psr, ueb_sharpe_min_track, ueb_col_metric, ueb_of_metric, ueb_col_sd, por_p_adjust, por_rank_tol, ueb_sharpe_deflated, ueb_sharpe_haircut, gnu_pow1m, gnu_cagr_q, gnu_log1mr2, gnu_geo_ret, gnu_geo_ann, gnu_near_eq; bis 1.6.6 rechnete jede Sprache
// sie selbst: R ind_analysis_tests.R, ueb_overfitting.R, sim_utils.R, stu_sensitivity.R; Python und Julia gleichnamig). Die Rechenfolge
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
// R's sign()
static inline double rv_sign(double x) { return x != x ? x : (x > 0 ? 1.0 : (x == 0 ? 0.0 : -1.0)); }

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
  slc_r_colsums(n, N, R, 0, 0, s1.data());
  *nlt = 0; *nna = 0;
  const double dn = (double) n;
  switch (metric) {
    case 0: {
      slc_r_colsums(n, N, R, 0, 1, cm.data());
      std::vector<double> C((size_t) (n * N));
      for (int64_t j = 0; j < N; ++j)
        for (int64_t i = 0; i < n; ++i) {
          const double x = R[i + n * j], y = x - cm[(size_t) j];
          C[(size_t) (i + n * j)] = y; W[(size_t) (i + n * j)] = y * y;
        }
      slc_r_colsums(n, N, W.data(), 0, 0, a.data());
      slc_r_colsums(n, N, C.data(), 0, 0, b.data());
      for (int64_t j = 0; j < N; ++j) {
        out[j] = pbo_metric(dn, s1[(size_t) j], a[(size_t) j], 0.0, 0.0, b[(size_t) j], 0);
        if (std::isnan((a[(size_t) j] - b[(size_t) j] * b[(size_t) j] / dn) / (dn - 1))) (*nna)++;
      }
      break;
    }
    case 1:
      for (int64_t k = 0; k < n * N; ++k) { const double y = rv_pmin(0.0, R[k]); W[(size_t) k] = y * y; }
      slc_r_colsums(n, N, W.data(), 0, 0, a.data());
      for (int64_t j = 0; j < N; ++j) {
        out[j] = pbo_metric(dn, s1[(size_t) j], 0.0, a[(size_t) j], 0.0, 0.0, 1);
        if (std::isnan(a[(size_t) j] / dn)) (*nna)++;
      }
      break;
    case 2:
      sl_r_math1(SL_R_LOG1P, n * N, R, W.data());
      for (int64_t k = 0; k < n * N; ++k) if (W[(size_t) k] != W[(size_t) k] && R[k] == R[k]) (*nlt)++;
      slc_r_colsums(n, N, W.data(), 0, 0, a.data());
      for (int64_t j = 0; j < N; ++j) out[j] = pbo_metric(dn, s1[(size_t) j], 0.0, 0.0, a[(size_t) j], 0.0, 2);
      break;
    default:
      for (int64_t j = 0; j < N; ++j) out[j] = pbo_metric(dn, s1[(size_t) j], 0.0, 0.0, 0.0, 0.0, 3);
  }
}

// Rechenteil von sharpe_deflated. R n x N (nach .of_drop_flat), jid 1-basiert oder 0 (which.max), ntr NaN = ohne
// n_trials, eff 0/1, rho_lin 0/1 (linear nur bei endlichem R), bailey 0/1. vsr (seit 1.7.0): Varianz der Sharpe Ratios
// der Versuche p. a. (NaN = aus den Spalten); ersatz 1 (seit 1.7.0): bei einer Spalte und mehr als einem Versuch ohne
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
      if (sl_r_cov(&t, n, N, n * N, R, N, 0, nullptr, 4, 0, 1, (int64_t) Cm.size(), Cm.data(), &z) != SL_OK) { for (int k = 0; k < 11; ++k) out[k] = SIMLEV_NA; return; }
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
  if (slc_r_order(k, 1, a.data(), &dec, 1, o.data(), &no) != 0 || no != k) return false;
  for (int64_t i = 0; i < k; ++i) out[12 * k + i] = (double) o[(size_t) i];
  return true;
}
// Reihe ohne Schwankung: regel 0 sd == 0 (bis zur Korrekturstufe), 1 sd <= SL_SD_FLACH
static inline bool st_flach(double sd, int regel) { return regel == 0 ? sd == 0 : sd <= SL_SD_FLACH; }

// Proportionale Reihen (seit 1.7.0): rb = c ra mit c = sd(rb) / sd(ra) > 0 bis auf die Rundung, d. h. an jeder Stelle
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
// 1.7.0): dazu proportionale Reihen rb = c ra mit c > 0 (sharpe_prop) wie identische (p = 1, Differenz 0). out 9:
// sharpe_x, sharpe_y, difference, se, z, p_value, ci_low, ci_high, n (vollstaendig, wenn *fertig: HAC, identische oder
// proportionale Reihen); aux 4: d0, se, z, ppy fuer sharpe_boot; *block_out.
// *code: erster Abbruch in der Reihenfolge von 1.6.6 (0 keiner, 1 Varianz 0 in x, 2 in y, 3 Prewhitening, 4 Bandbreite,
// 5 block > T, 6 weniger als vier Bloecke); *flags Bit 0 identische Reihen, Bit 1 negativer Radikand im Standardfehler
// (R warnt dort "NaNs produced"), Bit 2 proportionale, nicht identische Reihen (die Sprache gibt einen Hinweis). false bei
// ungueltigen Argumenten. Laengen (falsch: interner Fehler): n_rb = T, cap_out >= 9, cap_aux >= 4; ra T, day nd.
static bool sharpe_delta(int64_t T, const double* ra, int64_t n_rb, const double* rb, int64_t nd, const double* day,
                         double ppy, int method, int stud, int kern, int prew, double block, int regel, int ident,
                         int64_t cap_out, double* out, int64_t cap_aux, double* aux, double* block_out, int* fertig,
                         int* code, int* flags, sl_ctx* cx) {
  if (T < 2 || nd < 0 || method < 0 || method > 1 || (kern != 1 && kern != 2) || regel < 0 || regel > 1 || ident < 0 ||
      ident > 1)
    return false;
  ueb_len_("sharpe_delta", "rb", n_rb, T);
  ueb_cap_("sharpe_delta", "out", cap_out, 9);
  ueb_cap_("sharpe_delta", "aux", cap_aux, 4);
  for (int i = 0; i < 9; ++i) out[i] = SIMLEV_NA;
  for (int i = 0; i < 4; ++i) aux[i] = SIMLEV_NA;
  *fertig = 0; *code = 0; *flags = 0; *block_out = block;
  if (ppy != ppy) {
    sl_ctx t; sl_ctx_init(&t);
    if (sl_kal_ppy(&t, nd, day, 0, nullptr, 0, &ppy) != SL_OK) return false;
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
    slc_matmul(1, 4, 4, grad, Psi, t1);
    slc_matmul(1, 4, 1, t1, grad, &q);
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
// Am Anfang, vor der ersten Ziehung (falsch: interner Fehler): n_rb = T, n_aux = 4, cap_out >= 9; block <= 2^31 - 1
// (ganzzahliger Teil fuer den Block-Bootstrap); T <= 2^31 - 1 (Ziehungen als 32-Bit-Zeilennummern); ra T.
static bool sharpe_boot(int64_t T, const double* ra, int64_t n_rb, const double* rb, int stud, double block, int64_t B,
                        int64_t n_aux, const double* aux, int regel, sl_rng* rs, int64_t cap_out, double* out,
                        int64_t* n_bad, sl_ctx* cx) {
  if (T < 2 || B < 0 || !(block >= 1) || regel < 0 || regel > 1) return false;
  ueb_bereich_("sharpe_boot", "T", (double) T, T <= INT_MAX, "[2, 2147483647]");   // Ziehungen als int32 (idx)
  ueb_len_("sharpe_boot", "rb", n_rb, T);
  ueb_len_("sharpe_boot", "aux", n_aux, 4);
  ueb_cap_("sharpe_boot", "out", cap_out, 9);
  ueb_bereich_("sharpe_boot", "block", block, block <= INT_MAX, "[1, 2147483647]");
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
      if (sl_boot_idx_block(cx, rs, T, T, (int) block, 1, idx.data()) != SL_OK) return false;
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
      if (sl_boot_idx_stationary(cx, rs, T, T, block, idx.data()) != SL_OK) return false;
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
// SPA: Statistik der Daten mit omega_k aus spa_kernel_var; seit 1.7.1 jede Wiederholung mit eigenem o*_k (dieselbe
// Kernformel auf der gezogenen Reihe, spa_kernel_var_lin), der Reality Check ohne Studentisierung unveraendert.
// fbar K (colMeans(D)); out 4: p_rc, p_spa, p_spa_lower, p_spa_upper; *best erstes Maximum von fbar (1..K, 0 = keins).
// Laengen am Anfang, vor der ersten Ziehung (falsch: interner Fehler): n_R = T K, n_b = T, T <= 2^31 - 1 (Ziehungen als
// 32-Bit-Zeilennummern); fbar K, out 4.
static bool reality_check(int64_t T, int64_t K, int64_t n_R, const double* R, int64_t n_b, const double* b,
                          double block, int64_t B, sl_rng* rs, double* fbar, double* out, int32_t* best,
                          double* block_out, sl_ctx* cx) {
  if (T < 1 || K < 1 || B < 0) return false;
  ueb_bereich_("reality_check", "T", (double) T, T <= INT_MAX, "[1, 2147483647]");   // Ziehungen als int32 (idx)
  ueb_len_("reality_check", "R", n_R, ueb_prod_("reality_check", "R", T, K));
  ueb_len_("reality_check", "b", n_b, T);
  if (block != block) block = boot_block_std(T);
  if (!(block >= 1) || !std::isfinite(block)) return false;
  *block_out = block;
  std::vector<double> D((size_t) (T * K)), kv((size_t) K), om((size_t) K), a((size_t) K), thr((size_t) K),
      g1((size_t) K), g2((size_t) K), F((size_t) K), row((size_t) (K + 1));
  for (int64_t j = 0; j < K; ++j)
    for (int64_t i = 0; i < T; ++i) { const double x = R[i + T * j]; D[(size_t) (i + T * j)] = x - b[i]; }
  slc_r_colsums(T, K, D.data(), 0, 1, fbar);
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
  // seit 1.7.1: Streuung je Wiederholung und Kandidat aus der gezogenen Reihe (Kernformel wie oben, spa_kernel_var_lin)
  const double rho = 1.0 - 1.0 / block, rT = sl_pow(rho, dT);
  std::vector<double> pw((size_t) T), aw((size_t) T), xs((size_t) T), os((size_t) K);
  for (int64_t i = 0; i < T; ++i) {
    const double di = (double) i;
    pw[(size_t) i] = sl_pow(rho, di); aw[(size_t) i] = (1.0 - di / dT) * pw[(size_t) i];
  }
  for (int64_t r = 0; r < B; ++r) {
    SIMLEV_CHECK_INTERRUPT();
    if (sl_boot_idx_stationary(cx, rs, T, T, block, idx.data()) != SL_OK) return false;
    for (int64_t i = 0; i < T; ++i) id64[(size_t) i] = idx[(size_t) i];
    if (slc_r_colsums_idx(T, K, D.data(), 1, T, T, id64.data(), 1, 0, 1, F.data()) != SL_OK) return false;
    for (int64_t j = 0; j < K; ++j) {
      const double f = F[(size_t) j], d = f - fbar[j];
      row[(size_t) j] = sT * d;
    }
    const double vb = rv_rmax(K, row.data());
    if (vb != vb || V != V) na[0] = true; else cnt[0] += vb >= V;
    // SPA je Wiederholung studentisiert (seit 1.7.1, bewusst abweichend von Hansen 2005, der omega_k der Daten fuer alle
    // Wiederholungen nimmt): o*_k = sqrt(T) sqrt(v*_k / T); ein Kandidat ohne Schwankung in der gezogenen Reihe
    // (sqrt(v*_k / T) < RC_OMEGA_MIN) zaehlt in dieser Wiederholung nicht (Beitrag 0 wie der Rand max(0, .))
    for (int64_t j = 0; j < K; ++j) {
      const double* c = D.data() + (size_t) (T * j);
      const double m = F[(size_t) j];
      for (int64_t i = 0; i < T; ++i) xs[(size_t) i] = c[id64[(size_t) i] - 1] - m;
      const double sv = std::sqrt(spa_kernel_var_lin(T, xs.data(), pw.data(), aw.data(), rho, rT) / dT);
      os[(size_t) j] = sv != sv ? sv : (RC_OMEGA_MIN > sv ? 0.0 : sv * sT);
    }
    for (int s = 0; s < 3; ++s) {
      for (int64_t j = 0; j < K; ++j) {
        const double f = F[(size_t) j], g = gs[s][j], zz = f - g, y = sT * zz, o = os[(size_t) j];
        row[(size_t) j] = o == 0.0 ? 0.0 : y / o;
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

// param_plateau (seit 1.7.0): je Punkt i das Mittel (mean mit na.rm; isint: Mittel wie R's mean fuer integer und
// logical) und der unguenstigste Wert (max bei lower_better, sonst min, ohne NA; bei Gleichstand der erste Wert wie
// R's max/min, leer -Inf bzw. Inf) der Nachbarwerte v[idx[ptr[i] .. ptr[i + 1] - 1] - 1]; beide NA, wenn v[i] NA oder
// NaN ist; valid = Zahl der Nachbarn mit Wert. ord: order(plateau, decreasing = !lower_better, na.last = TRUE)
// (1-basiert), nok = Zahl der Plateaus mit Wert. art 0 = Mittel, regel 0 = Reihenfolge nach dem Plateau allein.
// Seit 1.7.0 regel 1: bei gleichem Plateau entscheidet der eigene Wert (order(plateau, v, decreasing = !lower_better),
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
    if (n > 0 && slc_r_order(n, 2, keys.data(), dec2, 1, o.data(), &no) != 0) return false;
  } else if (n > 0 && slc_r_order(n, 1, pm, &dec, 1, o.data(), &no) != 0) {
    return false;
  }
  int64_t nok = 0;
  for (int64_t i = 0; i < n; ++i) { po[i] = (double) o[(size_t) i]; if (pm[i] == pm[i]) ++nok; }
  out[4 * n] = (double) nok;
  return true;
}

// ---------------------------------------------------------------------------
// overfit_walk_forward (seit 1.7.0; bis 1.6.6 rechnete jede Sprache die Fenster und Reihen selbst: R overfitting.R (damalige Datei),
// Python und Julia gleichnamig). Rechenfolge des R-Rumpfs von 1.6.6 mit denselben Bausteinen: Kennzahl je Spalte
// (rv_col_metric, op 16), Auswahl und Rang mit Toleranz (rv_rank_tol, op 20), Plateau-Mittel (rv_nb_werte, sl_r_mean),
// Renditeformeln aus core/slc_gnu_num.h, sl_r_cor, sl_r_prod, sl_r_cumprod, sl_r_rowsums, sl_r_sum, sl_r_median.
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
  if (sl_r_cor(&t, k, 1, (int64_t) a.size(), a.data(), 0, 1, (int64_t) b.size(), b.data(), 0, 4, corr, 1, 1, &r,
               &sd0) != SL_OK) return SIMLEV_NA;
  rv_warn_take(cx, t);
  return r;
}

// Fenster: R n x N Tagesrenditen nach .of_returns (endlich), day n (aufsteigend), train/test/step in Jahren (geprueft),
// anchored 0/1, metric 0 sharpe, 1 sortino, 2 geometric, 3 mean, corr 0 pearson, 1 kendall, 2 spearman; nres Zeilen von
// x$results, cols N (Zeile je Spalte, 1-basiert), nb_ptr (nres + 1, 0-basiert) und nb_idx (1-basiert) = Nachbarn als CSR
// oder NULL (select = "best"); tol Toleranz der Auswahl und des Rangs (1e-12); regel 0 = erster Punkt am Hoechstwert mit
// Toleranz, seit 1.7.0 regel 1 = bei "plateau" unter den Punkten am Hoechstwert (mit Toleranz) der mit dem besten
// eigenen Wert im Trainingsfenster; art 0 = Mittel der Nachbarn (andere Werte nicht zugelassen).
// rows == NULL: nur *nw zaehlen (nur die Datumsregeln). Sonst *nw = Platz (aus dem Zaehlen), danach Zahl der Fenster;
// rows nw x 3 (erste Trainingszeile, erste und letzte Testzeile, 1-basiert), sel nw (Spalte 1..N), val nw x 8 (is_metric,
// oos_metric, oos_rank, oos_return, oos_average, wfc, oos_positive, is_pos_oos_neg), *n_flat / *n_val (sharpe, sortino:
// Kennzahlen ohne Schwankung / alle), tl N (1 = Wert unter -1 bei geometric). *code 1: kein Punkt mit Kennzahl im
// Trainingsfenster (auch ohne eindeutigen Hoechstwert, etwa lauter +Inf), *wo = dessen erste Zeile (1-basiert).
// Am Anfang (falsch: interner Fehler): n, N <= 2^31 - 1 (rows, sel 32 Bit), train, test endlich > 0, step endlich mit
// round(12 step) >= 1 (sonst rueckt das Fenster nicht vor); Laengen n_R = n N, n_day = n, n_cols = N, mit Nachbarn
// (nb_ptr oder nb_idx nicht NULL) nres >= 1, n_nb_ptr = nres + 1 und n_nb_idx = nb_ptr[nres] (sonst beide 0); beim
// Fuellen cap_rows >= 3 nw, cap_sel >= nw, cap_val >= 8 nw (nw = Platz), sonst 0; tl N.
static bool wf_windows(int64_t n, int64_t N, int64_t n_R, const double* R, int64_t n_day, const double* day,
                       double train, double test, double step, int anchored, int metric, int corr, int64_t nres,
                       int64_t n_cols, const int32_t* cols, int64_t n_nb_ptr, const int64_t* nb_ptr, int64_t n_nb_idx,
                       const int32_t* nb_idx, double tol, int regel, int art, int64_t* nw, int64_t cap_rows,
                       int32_t* rows, int64_t cap_sel, int32_t* sel, int64_t cap_val, double* val, int64_t* n_flat,
                       int64_t* n_val, unsigned char* tl, int* code, int64_t* wo, sl_ctx* cx) {
  if (n < 1 || N < 1 || metric < 0 || metric > 3 || corr < 0 || corr > 2 || regel < 0 || regel > 1 || art != 0)
    return false;
  {
    static const char* fn = "wf_windows";
    // Zeilen (rows) und Spalten (sel) als 32-Bit-Nummern
    ueb_bereich_(fn, "n", (double) n, n <= INT_MAX, "[1, 2147483647]");
    ueb_bereich_(fn, "N", (double) N, N <= INT_MAX, "[1, 2147483647]");
    ueb_bereich_(fn, "train", train, std::isfinite(train) && train > 0, "(0, Inf)");
    ueb_bereich_(fn, "test", test, std::isfinite(test) && test > 0, "(0, Inf)");
    ueb_bereich_(fn, "step", step, std::isfinite(step) && sl_r_fround(12.0 * step, 0.0) >= 1,
                 "round(12 step) >= 1 (step > 1/24)");
    ueb_len_(fn, "R", n_R, ueb_prod_(fn, "R", n, N));
    ueb_len_(fn, "day", n_day, n);
    ueb_len_(fn, "cols", n_cols, N);
    if (nb_ptr || nb_idx) {
      ueb_bereich_(fn, "nres", (double) nres, nres >= 1 && nres < INT64_MAX, "[1, Inf)");
      ueb_len_(fn, "nb_ptr", nb_ptr ? n_nb_ptr : 0, nres + 1);
    } else {
      ueb_len_(fn, "nb_ptr", n_nb_ptr, 0);
      ueb_len_(fn, "nb_idx", n_nb_idx, 0);
    }
    const int64_t pl = rows ? *nw : 0;
    ueb_cap_(fn, "rows", cap_rows, ueb_prod_(fn, "rows", 3, pl));
    ueb_cap_(fn, "sel", cap_sel, pl);
    ueb_cap_(fn, "val", cap_val, ueb_prod_(fn, "val", 8, pl));
  }
  if (nb_ptr) {
    if (nres < 1 || !nb_idx) return false;
    for (int64_t c = 0; c < N; ++c) if (cols[c] < 1 || cols[c] > nres) return false;
    for (int64_t i = 0; i < nres; ++i) if (nb_ptr[i] < 0 || nb_ptr[i + 1] < nb_ptr[i]) return false;
    ueb_len_("wf_windows", "nb_idx", n_nb_idx, nb_ptr[nres]);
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
      // seit 1.7.0: unter den Punkten mit dem hoechsten Plateau (mit Toleranz) der mit dem besten eigenen Wert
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
// Am Anfang (falsch: interner Fehler): n, N <= 2^31 - 1 (trow, hind 32 Bit); Laengen n_R = n N, n_day = n, n_rows =
// 3 nw, n_sel = nw, n_val = 8 nw, cap_series >= 3 n, cap_cagr >= 3, cap_smry >= 5 (trow n); Tage und erste
// Testzeilen der Fenster aufsteigend (nicht fallend; sonst kann Zeile 1 hinter einer spaeteren Testzeile stehen und der
// Tagesabstand liest day[-1]).
static bool wf_series(int64_t n, int64_t N, int64_t n_R, const double* R, int64_t n_day, const double* day, int64_t nw,
                      int64_t n_rows, const int32_t* rows, int64_t n_sel, const int32_t* sel, int64_t n_val,
                      const double* val, int64_t* m, int32_t* trow, int64_t cap_series, double* series, int32_t* hind,
                      int64_t cap_cagr, double* cagr, double* yrs, int64_t cap_smry, double* smry, sl_ctx* cx) {
  (void) cx;
  if (n < 1 || N < 1 || nw < 1) return false;
  {
    static const char* fn = "wf_series";
    // Zeilen (trow) und Spalte (hind) als 32-Bit-Nummern
    ueb_bereich_(fn, "n", (double) n, n <= INT_MAX, "[1, 2147483647]");
    ueb_bereich_(fn, "N", (double) N, N <= INT_MAX, "[1, 2147483647]");
    ueb_len_(fn, "R", n_R, ueb_prod_(fn, "R", n, N));
    ueb_len_(fn, "day", n_day, n);
    ueb_len_(fn, "rows", n_rows, ueb_prod_(fn, "rows", 3, nw));
    ueb_len_(fn, "sel", n_sel, nw);
    ueb_len_(fn, "val", n_val, ueb_prod_(fn, "val", 8, nw));
    ueb_cap_(fn, "series", cap_series, ueb_prod_(fn, "series", 3, n));
    ueb_cap_(fn, "cagr", cap_cagr, 3);
    ueb_cap_(fn, "smry", cap_smry, 5);
    for (int64_t r = 1; r < n; ++r)
      if (!(day[r] >= day[r - 1])) {
        char nm[48];
        std::snprintf(nm, sizeof nm, "day[%lld]", (long long) r);
        ueb_bereich_(fn, nm, day[r], false, "[day[r - 1], Inf) (aufsteigend)");
      }
    for (int64_t i = 1; i < nw; ++i)
      if (rows[nw + i] < rows[nw + i - 1]) {
        char nm[48];
        std::snprintf(nm, sizeof nm, "rows[%lld, 2]", (long long) (i + 1));
        ueb_bereich_(fn, nm, rows[nw + i], false, "[rows[i - 1, 2], Inf) (aufsteigend)");
      }
  }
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
  if (slc_r_rowsums(mm, N, span.data(), 0, 1, avg.data()) != 0) return false;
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

// Blocksummen von overfit_pbo (ueb_pbo_blocks): R T x N (auf bl S Zeilen gekuerzt, endlich), S Bloecke zu bl = T / S
// Zeilen; Rc = R - colMeans(R), tl = R <= -1, Lg = log1p(R) mit 0 bei tl; B = rowsum je Block (double in Zeilenfolge
// ab 0.0 wie base::rowsum) von R, Rc^2, pmin(R, 0)^2, Lg und tl (geometric) bzw. Rc; T = colSums(B) (sl_r_colsums).
// out 5 S N (B1, B2, Bd, Bl, Bc je S x N) + 5 N (T1 .. Tc).
static bool pbo_blocks(int64_t T, int64_t N, int64_t S, int metric, const double* R, double* out) {
  if (T < 1 || N < 1 || S < 1 || T % S || metric < 0 || metric > 3) return false;
  const int64_t bl = T / S, SN = S * N;
  std::vector<double> cm((size_t) N), lg((size_t) (T * N));
  slc_r_colsums(T, N, R, 0, 1, cm.data());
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
  for (int b = 0; b < 5; ++b) slc_r_colsums(S, N, out + SN * b, 0, 0, out + 5 * SN + N * b);
  return true;
}

// mean() eines logischen Vektors (Werte 0/1): ganzzahlige Summe / n, leer NaN
static double rv_ofps_mean_lgl(const std::vector<int64_t>& b) {
  return sl_r_mean_int((int64_t) b.size(), b.empty() ? nullptr : b.data());
}

// Rechenarten des Bereichs (je op eine Funktion rv_op_<n>, Name nach der ersten Operationsnummer; mit mehreren
// Nummern erhaelt sie op): Belegung von x, par und out in core/README.md; false, wenn die Rechnung scheitert.

// op 14 (ueb_sharpe_psr; Belegung in core/README.md)
static inline bool rv_op_14(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_14";
  rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 2);
  std::vector<double> rf; rv_finite(nx, x, rf);
  const int64_t n = (int64_t) rf.size();
  const double sd = rv_sd(n, rf.data()), thr = par[2] != 0 ? SL_SD_FLACH : 0.0;
  out[1] = (n < 2 || !(sd > thr)) ? 1.0 : 0.0;
  out[0] = rv_psr(n, rf.data(), par[0], par[1], cx);
  return true;
}

// op 15 (ueb_sharpe_min_track; Belegung in core/README.md)
static inline bool rv_op_15(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_15";
  rv_len_(fn, "par", np, 4); rv_len_(fn, "out", nout, 7);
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

// op 16 (ueb_col_metric, ueb_of_metric; Belegung in core/README.md)
static inline bool rv_op_16(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_16";
  rv_lmin_(fn, "par", np, 1);
  if (par[0] == 0) {
    rv_len_(fn, "par", np, 4);
    const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), N = rv_i64_(fn, par, 2, 0, RV_N_MAX);
    const int metric = rv_int_(fn, par, 3, 0, 3);
    rv_len_(fn, "x", nx, rv_n(n) * N); rv_len_(fn, "out", nout, N + 2);
    int64_t nlt = 0, nna = 0;
    rv_col_metric(n, N, x, metric, out, &nlt, &nna);
    out[N] = (double) nlt; out[N + 1] = (double) nna;
    return true;
  }
  rv_len_(fn, "par", np, 6);
  const double n = par[1];
  const int64_t m1 = rv_i64_(fn, par, 2, 0, RV_N_MAX), m2 = rv_i64_(fn, par, 3, 0, RV_N_MAX);
  const int64_t m3 = rv_i64_(fn, par, 4, 0, RV_N_MAX);
  const int metric = rv_int_(fn, par, 5, 0, 3);
  rv_len_(fn, "x", nx, m1 + m2 + m3);
  const int64_t L = metric == 0 ? ((m2 > 0 && m3 > 0) ? std::max(m2, m3) : 0) : (metric == 3 ? m1 : m2);
  rv_len_(fn, "out", nout, L + 1);
  if (L > 0 && metric != 2) rv_par_(fn, par, 2, m1 > 0, "[1, Inf)");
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

// op 17 (ueb_col_sd; Belegung in core/README.md)
static inline bool rv_op_17(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_17";
  rv_len_(fn, "par", np, 2);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX), N = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, rv_n(n) * N); rv_len_(fn, "out", nout, 2 * N);
  for (int64_t j = 0; j < N; ++j) {
    const double sd = rv_sd(n, x + n * j);
    out[j] = sd; out[N + j] = (sd == sd && !(sd > SL_SD_FLACH)) ? 1.0 : 0.0;
  }
  return true;
}

// op 21 (ueb_sharpe_deflated; Belegung in core/README.md)
static inline bool rv_op_21(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_21";
  rv_len_(fn, "par", np, 10); rv_len_(fn, "out", nout, 11);
  const int64_t n = rv_i64_(fn, par, 0, 1, RV_N_MAX), N = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  const int64_t jid = rv_i64_(fn, par, 2, 0, (double) N);
  rv_len_(fn, "x", nx, rv_n(n) * N);
  rv_par_(fn, par, 7, par[7] > 0, "(0, Inf)");
  rv_par_(fn, par, 8, par[8] != par[8] || (par[8] >= 0 && std::isfinite(par[8])), "[0, Inf) oder NaN");
  const int ersatz = rv_int_(fn, par, 9, 0, 1);
  rv_dsr(n, N, x, jid, par[3], par[4] != 0, par[5] != 0, par[6] != 0, par[7], par[8], ersatz, out, cx);
  return true;
}

// op 22 (ueb_sharpe_haircut; Belegung in core/README.md)
static inline bool rv_op_22(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_22";
  rv_len_(fn, "par", np, 5); rv_len_(fn, "out", nout, rv_n(13) * nx);
  rv_par_(fn, par, 0, par[0] >= 1 && par[0] <= RV_N_MAX, "[1, 2^53]"); rv_par_(fn, par, 1, par[1] > 0, "(0, Inf)");
  rv_par_(fn, par, 2, par[2] <= RV_TESTS_MAX, "(-Inf, 1e8]");             // Zahl der Tests: Laufzeit der harmonischen Summe
  if (par[4] == 0) return rv_haircut(nx, x, par[0], par[1], par[2], par[3] != 0, out, cx);
  std::vector<double> sr((size_t) nx); const double sp = std::sqrt(par[1]);
  for (int64_t i = 0; i < nx; ++i) sr[(size_t) i] = x[i] / sp;            // Sharpe Ratios p. a. -> je Periode
  return rv_haircut(nx, sr.data(), par[0], par[1], par[2], par[3] != 0, out, cx);
}

// op 54 (ueb_pbo_blocks; Belegung in core/README.md): Blocksummen von overfit_pbo
static inline bool rv_op_54(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_54";
  rv_len_(fn, "par", np, 4);
  const int64_t T = rv_i64_(fn, par, 0, 1, RV_N_MAX), N = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  const int64_t S = rv_i64_(fn, par, 2, 1, (double) T);
  rv_par_(fn, par, 2, T % S == 0, "{Teiler von par[0]}");
  const int metric = rv_int_(fn, par, 3, 0, 3);
  rv_len_(fn, "x", nx, rv_n(T) * N); rv_len_(fn, "out", nout, rv_n(5) * S * N + 5 * N);
  return pbo_blocks(T, N, S, metric, x, out);
}

// op 35 (ueb_param_plateau; Belegung in core/README.md)
static inline bool rv_op_35(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_35";
  rv_len_(fn, "par", np, 6);
  const int64_t n = rv_i64_(fn, par, 0, 0, RV_N_MAX), m = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, n + (n + 1) + m); rv_len_(fn, "out", nout, 4 * n + 1);
  rv_par_(fn, par, 4, par[4] == 0 || par[4] == 1, "{0, 1}"); rv_par_(fn, par, 5, par[5] == 0 || par[5] == 1, "{0, 1}");
  return rv_ps_plateau(n, x, x + n, x + 2 * n + 1, m, par[2] != 0, par[3] != 0, out, (int) par[4], (int) par[5]);
}

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

// op 55 Art 14 (rv_dash; ueb_best_line): Zeile der Linie beim besten Wert (Hebeltabelle)
static inline bool rv_dash_14(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  // seit 1.7.0: par = (14, n, Richtung 0 größer besser / 1 kleiner besser / 2 ohne); out 1: erste Zeile mit dem
  // größten bzw. kleinsten Wert (1-basiert; NaN zählt nicht), 0 ohne Richtung oder ohne Wert
  rv_len_(fn, "par", np, 3);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  const int r = rv_int_(fn, par, 2, 0, 2);
  rv_len_(fn, "x", nx, n); rv_len_(fn, "out", nout, 1);
  int64_t best = -1;
  if (r != 2)
    for (int64_t i = 0; i < n; ++i) {
      if (std::isnan(x[i])) continue;
      if (best < 0 || (r == 0 ? x[i] > x[best] : x[i] < x[best])) best = i;
    }
  out[0] = (double) (best + 1);
  return true;
}

// op 59 Art 9 (rv_da; ueb_ratio_m1): v[-1] / v[-n] - 1
static inline bool rv_da_9(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_da";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 10);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx > 0 ? nx - 1 : 0);
  for (int64_t i = 0; i + 1 < nx; ++i) out[i] = x[i + 1] / x[i] - 1;
  return true;
}

// op 60 Art 2 (rv_optat; ueb_ppy_dates): ppy aus den Daten: (nr - 1) / Spanne in Jahren
static inline bool rv_optat_2(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_optat";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
  const double lo = rv_dep_rminmax(nx, x, false), hi = rv_dep_rminmax(nx, x, true);
  out[0] = (par[1] - 1) / ((hi - lo) / 365.25);
  return true;
}

// op 61 Art 0 (rv_ofps; ueb_finite_cols): Spalten mit mindestens einem endlichen Wert
static inline bool rv_ofps_0(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 3);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), N = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, rv_n(n) * N); rv_len_(fn, "out", nout, N + 1);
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

// op 61 Art 1 (rv_ofps; ueb_excess): R - risk_free / 100 / ppy
static inline bool rv_ofps_1(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, nx);
  const double rf = par[1] / 100 / par[2];
  for (int64_t i = 0; i < nx; ++i) out[i] = x[i] - rf;
  return true;
}

// op 61 Art 2 (rv_ofps; ueb_pbo_stats): overfit_pbo: Regression ja/nein, NA, pbo, prob_loss
static inline bool rv_ofps_2(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 4);
  const int64_t C = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 3 * C);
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

// op 61 Art 3 (rv_ofps; ueb_pbo_print): Druck von overfit_pbo
static inline bool rv_ofps_3(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 5); rv_len_(fn, "out", nout, 3);
  const int64_t nl = rv_i64_(fn, par, 1, 0, RV_N_MAX), nb = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, nl + 2 * nb);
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

// op 61 Art 4 (rv_ofps; ueb_logit_hist): Histogramm der Logits (Grafik)
static inline bool rv_ofps_4(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 2);
  const int64_t nb = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  rv_len_(fn, "out", nout, 4 + nb);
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

// op 61 Art 5, 6 (rv_ofps; ueb_sort, ueb_order): sort() bzw. order(v, decreasing, na.last)
static inline bool rv_ofps_5_6(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  const int art = rv_int_(fn, par, 0, 0, 13);
  const bool srt = art == 5;
  rv_len_(fn, "par", np, srt ? 1 : 3); rv_len_(fn, "out", nout, srt ? nx : nx + 2);
  const int dec = srt ? 0 : (par[1] != 0 ? 1 : 0);
  const int nal = srt ? -1 : rv_int_(fn, par, 2, -1, 1);
  std::vector<int64_t> o((size_t) (nx > 0 ? nx : 1));
  int64_t m = 0;
  if (nx > 0 && slc_r_order(nx, 1, x, &dec, nal, o.data(), &m) != 0) return false;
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

// op 61 Art 11 (rv_ofps; ueb_dsr_rho): sharpe_deflated: rho fehlt bzw. rho < 0
static inline bool rv_ofps_11(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 13);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 2);
  const double rho = par[1];
  out[0] = rho != rho ? 1.0 : 0.0;
  out[1] = rho < 0 ? 1.0 : 0.0;
  return true;
}
}  // namespace

#endif
