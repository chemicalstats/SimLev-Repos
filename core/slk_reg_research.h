// core/slk_reg_research.h
// Rechenkerne der Regime: Baum-Welch-EM, reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_reg.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_reg.cpp).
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
//   hmm_fb_raw          skalierter Vorwaerts-Rueckwaerts-Schritt (Baum-Welch; der Einstieg
//                      hmm_forward_backward ohne Aufrufer im Paket entfaellt seit 1.6.4)
//   hmm_em              Baum-Welch-EM aus einem Startwert (seit 1.5.0)
//
// Inhalt:     rv_op_43, rv_op_44, rv_op_45, rv_op_47, rv_dep_7, rv_dep_9, rv_dep_10, rv_svix_2.
#ifndef SLK_REG_RESEARCH_H
#define SLK_REG_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (ueber slk_gnu_research.h eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gla_linalg.h"
#include "slc_models.h"
#include "slc_gka_kal.h"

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

#define HMM_GEWICHT_ZUSATZ 1   /* Mindestgewicht je Zustand im M-Schritt von hmm_em: d + 1 Perioden */
#define HMM_VARIANZ_MIN_REL (1e-3)   /* Varianz je Spalte und Zustand in hmm_em mindestens 1e-3 x Datenvarianz */
namespace simlev {

// Laengen der Felder der Kerne dieser Datei (Meldungen wie die Pruefhilfen des Kerns, slc_gkx_internal.h): ist == soll
// bzw. ist >= soll; reg_prod_ bildet a b ohne Ueberlauf (negativer Faktor oder Ueberlauf: Fehler)
static inline void reg_len_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist != soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt %lld Werte", fn, feld, (long long) ist, (long long) soll);
}
static inline void reg_cap_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist < soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt mindestens %lld Werte", fn, feld, (long long) ist,
                (long long) soll);
}
static inline int64_t reg_prod_(const char* fn, const char* feld, int64_t a, int64_t b) {
  int64_t p = 0;
  if (a < 0 || b < 0 || __builtin_mul_overflow(a, b, &p))
    SIMLEV_FAIL("interner Fehler: %s: Laenge von %s nicht darstellbar (%lld x %lld)", fn, feld, (long long) a,
                (long long) b);
  return p;
}

// ---------------------------------------------------------------------------
// Hidden-Markov-Modell: skalierter Vorwaerts-Rueckwaerts-Schritt
// ---------------------------------------------------------------------------

// B: Emissionsdichten (T x K, je Zeile skaliert), A: Uebergangsmatrix (lda Zeilen), p0: Start. Ergebnisse auf
// Zeigern (al, be, ga T x K, xi K x K, cs T); seit 1.5.0 auch vom HMM-EM (hmm_em) genutzt. Seit 1.6.3 rechnet
// slc_hmm_fb (slc_gmo_msgarch.cpp, auch fuer den HMM-Start von MS-GARCH; gleiche Rechenfolge).
static void hmm_fb_raw(int64_t T, int K, const double* B, const double* A, int64_t lda, const double* p0, double* al,
                       double* be, double* ga, double* xi, double* cs) {
  std::vector<double> tmp(K);
  slc_hmm_fb(T, K, B, A, lda, p0, al, be, ga, xi, cs, tmp.data());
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
//   Seit 1.7.1 Mindestgewicht je Zustand: ist sum(w) < d + 1 (so viele Perioden braucht eine Kovarianzmatrix mit
//     Mittelwert mindestens), bleiben mu_j und S_j in diesem Schritt wie vorher (verallgemeinerter EM-Schritt;
//     bis 1.7.0 fiel ein Zustand dann auf eine Periode zusammen, Varianz = ridge). Eine
//     Zeile von A ohne Gewicht (rowSums(xi) = 0, Zustand nur in der letzten Periode) bleibt ebenso wie vorher (bis
//     1.7.0 0/0, Fehler). Jede neu geschaetzte Varianz S_j[c, c] (vor ridge) ist mindestens 1e-3 V[c, c], V =
//     crossprod(X - colMeans(X)) / T wie beim Modell mit einem Zustand (Volatilitaet mindestens rund 3 % der Daten;
//     bis 1.7.0 konnte ein Zustand auf wenige fast gleiche Renditen zusammenfallen). Bei Gewicht >= d + 1, Zeilen
//     mit Gewicht und Varianzen ueber der Grenze unveraendert.
// Summen wie R ueber slc_rbase (Summen- und Mittelregel), log/exp/sqrt wie R's math1 (NaN bleibt).
// Rueckgabe 0 oder 1 = Fehler (R: Fehler in .hmm_em, z. B. Matrix nicht positiv definit, NA im Abbruchtest).
// mu (k x d), S (d x d x k), A (k x k) sind Start- und Ergebniswerte; p0 (k), ll, filt, smooth, lB (Tn x k), iter.
// R's log: sl_r_log1 (slc_gel_rbase.h; seit 1.6.3 statt eigener Kopie hmm_r_log)
static inline double hmm_keepnan(double x, double y) { return std::isnan(x) ? x : y; }

// Seit 1.7.0 *abbruch = 1, wenn die Schleife an der Schranke endete (sonst 0; darf nullptr sein).
// Laengen (geprueft vor jeder Arbeit): n_X = Tn d, n_mu = k d, n_S = d d k, n_A = k k, n_p0 = k, n_ridge = d d,
// cap_filt, cap_smooth, cap_lB mindestens Tn k (falsch: interner Fehler).
static int hmm_em(int64_t Tn, int d, int k, int64_t n_X, const double* X, int64_t n_mu, double* mu, int64_t n_S,
                  double* S, int64_t n_A, double* A, int64_t n_p0, double* p0, int n_iter, double tol, int64_t n_ridge,
                  const double* ridge, double* ll_out, int64_t cap_filt, double* filt, int64_t cap_smooth,
                  double* smooth, int64_t cap_lB, double* lB, int* iter, int* abbruch = nullptr) {
  {
    static const char* fn = "hmm_em";
    reg_len_(fn, "X", n_X, reg_prod_(fn, "X", Tn, d));
    reg_len_(fn, "mu", n_mu, reg_prod_(fn, "mu", k, d));
    reg_len_(fn, "S", n_S, reg_prod_(fn, "S", reg_prod_(fn, "S", d, d), k));
    reg_len_(fn, "A", n_A, reg_prod_(fn, "A", k, k));
    reg_len_(fn, "p0", n_p0, k);
    reg_len_(fn, "ridge", n_ridge, reg_prod_(fn, "ridge", d, d));
    const int64_t tk = reg_prod_(fn, "filt", Tn, k);
    reg_cap_(fn, "filt", cap_filt, tk);
    reg_cap_(fn, "smooth", cap_smooth, tk);
    reg_cap_(fn, "lB", cap_lB, tk);
  }
  const std::size_t T = (std::size_t) Tn, D = (std::size_t) d, K = (std::size_t) k;
  std::vector<double> L(D * D), Bt(D * T), Z2(T * D), rs(T), ld(D), m(T), Be(T * K), be(T * K), xi(K * K), cs(T),
      lcs(T), w(T), xw(T * D), cmu(D), C(D * D), rsx(K), mbar(D), V(D * D);
  sl_ctx cx;
  const double c0 = 0.5 * d * sl_log(2 * M_PI);
  const double wmin = (double) d + HMM_GEWICHT_ZUSATZ;
  if (abbruch) *abbruch = 0;
  if (n_iter < 0) return 1;   // seit 1.6.4: bis 1.6.3 Erfolg mit iter = -1
  // Kovarianz der Daten fuer die Varianzuntergrenze (wie hmm_eins ohne ridge)
  slc_r_colsums(Tn, d, X, 0, 1, mbar.data());
  for (std::size_t c = 0; c < D; ++c) for (std::size_t t = 0; t < T; ++t) xw[t + T * c] = X[t + T * c] - mbar[c];
  slc_crossprod(Tn, d, d, xw.data(), xw.data(), V.data());
  for (std::size_t q = 0; q < D * D; ++q) V[q] = V[q] / (double) T;
  for (int j = 0; j < k; ++j) p0[j] = 1.0 / k;
  double ll = 0.0, ll_old = -std::numeric_limits<double>::infinity();
  auto estep = [&]() -> int {
    for (int j = 0; j < k; ++j) {
      sl_ctx_init(&cx);
      if (sl_chol(&cx, d, (int64_t) (D * D), S + D * D * j, (int64_t) L.size(), L.data()) != SL_OK) return 1;
      for (std::size_t t = 0; t < T; ++t)
        for (std::size_t c = 0; c < D; ++c) Bt[c + D * t] = X[t + T * c] - mu[j + K * c];
      if (sl_trisolve(&cx, d, Tn, (int64_t) L.size(), L.data(), 1, 1, (int64_t) Bt.size(), Bt.data()) != SL_OK)
        return 1;
      for (std::size_t t = 0; t < T; ++t)
        for (std::size_t c = 0; c < D; ++c) { const double z = Bt[c + D * t]; Z2[t + T * c] = z * z; }
      slc_r_rowsums(Tn, d, Z2.data(), 0, 0, rs.data());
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
    slc_r_rowsums(k, k, xi.data(), 0, 0, rsx.data());
    for (std::size_t j = 0; j < K; ++j)
      for (std::size_t i = 0; i < K; ++i) if (!(rsx[i] == 0)) A[i + K * j] = xi[i + K * j] / rsx[i];   // Zeile ohne Gewicht: wie vorher
    for (std::size_t j = 0; j < K; ++j) {
      const double* wj = smooth + T * j;
      const double sw = sl_r_sum(Tn, wj, 0);
      if (sw < wmin) continue;                                       // Mindestgewicht: Zustand bleibt wie vorher
      for (std::size_t c = 0; c < D; ++c) for (std::size_t t = 0; t < T; ++t) xw[t + T * c] = X[t + T * c] * wj[t];
      slc_r_colsums(Tn, d, xw.data(), 0, 0, cmu.data());
      for (std::size_t c = 0; c < D; ++c) mu[j + K * c] = cmu[c] / sw;
      for (std::size_t t = 0; t < T; ++t) w[t] = hmm_keepnan(wj[t], std::sqrt(wj[t]));
      for (std::size_t c = 0; c < D; ++c)
        for (std::size_t t = 0; t < T; ++t) xw[t + T * c] = (X[t + T * c] - mu[j + K * c]) * w[t];
      slc_crossprod(Tn, d, d, xw.data(), xw.data(), C.data());
      for (std::size_t q2 = 0; q2 < D * D; ++q2) S[D * D * j + q2] = C[q2] / sw;
      for (std::size_t c = 0; c < D; ++c) {                          // Varianzuntergrenze relativ zu den Daten
        const double vmin = HMM_VARIANZ_MIN_REL * V[c + D * c];
        if (S[D * D * j + c + D * c] < vmin) S[D * D * j + c + D * c] = vmin;
      }
      for (std::size_t q2 = 0; q2 < D * D; ++q2) S[D * D * j + q2] += ridge[q2];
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
    if (T > 0) slc_r_rowsums(T, d, sq.data(), 0, 0, x2.data());
    for (int64_t i = 0; i < T; ++i) vol[(std::size_t) i] = SIMLEV_NA;
    if (win >= 1 && win <= T) sl_roll_mean(T, x2.data(), (int) win, SIMLEV_NA, vol.data());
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
    slc_r_colsums(nj, d, sub.data(), 0, 1, cm.data());
    for (int64_t c = 0; c < d; ++c) mu[j + k * c] = cm[(std::size_t) c];
    sl_ctx cx;
    sl_ctx_init(&cx);
    int sd0 = 0;
    if (nj < 2 || sl_r_cov(&cx, nj, d, (int64_t) sub.size(), sub.data(), d, 0, nullptr, 4, 0, 0, (int64_t) cv.size(),
                           cv.data(), &sd0) != SL_OK)
      for (auto& v : cv) v = SIMLEV_NA;
    for (int64_t q = 0; q < d * d; ++q) S[j * d * d + q] = cv[(std::size_t) q] + ridge[q];
  }
  const double off = 0.1 / (k - 1 > 1 ? (double) (k - 1) : 1.0);
  for (int64_t i = 0; i < k; ++i) for (int64_t j = 0; j < k; ++j) A[i + k * j] = off + (i == j ? 0.9 - off : 0.0);
  return true;
}

// Mindestzahl der Perioden von regime_hmm (seit 1.7.0): k * max(HMM_PERIODEN_JE_ZUSTAND, HMM_PERIODEN_JE_SPALTE * d);
// Warnung, wenn weniger als HMM_DATEN_JE_PARAMETER Datenwerte (Perioden x Spalten) auf einen Parameter kommen
static constexpr auto HMM_PERIODEN_JE_ZUSTAND = 50;
static constexpr auto HMM_PERIODEN_JE_SPALTE = 5;
static constexpr auto HMM_DATEN_JE_PARAMETER = 10;

// Zahl der Parameter des Gauss'schen HMM mit k Zustaenden auf d Spalten (wie im BIC von hmm_order):
// k - 1 + k (k - 1) + k d + k d (d + 1) / 2
static double hmm_nparam(int64_t k, int64_t d) {
  return (double) (k - 1 + k * (k - 1) + k * d) + (double) (k * d * (d + 1)) / 2;
}

// regime_hmm vor der Rechnung (op 44, art 1; seit 1.7.0): Mindestzahl der Perioden k max(50, 5 d), Zahl der
// Parameter und Merker 1, wenn T d < 10 Parameter (zu viele Parameter fuer die Daten).
static void hmm_mindest(int64_t T, int64_t d, int64_t k, double* out) {
  const int64_t je = HMM_PERIODEN_JE_SPALTE * d > HMM_PERIODEN_JE_ZUSTAND ? HMM_PERIODEN_JE_SPALTE * d
                                                                         : HMM_PERIODEN_JE_ZUSTAND;
  const double np = hmm_nparam(k, d);
  out[0] = (double) (k * je);
  out[1] = np;
  out[2] = (double) T * (double) d < HMM_DATEN_JE_PARAMETER * np ? 1.0 : 0.0;
}

// Modell mit einem Zustand (seit 1.7.0, Vergleich ohne Regime): mu = colMeans(X), S = crossprod(X - mu) / T + ridge
// (der M-Schritt von hmm_em mit Gewicht 1), ll = Summe der Log-Dichten wie im E-Schritt von hmm_em, bic = -2 ll +
// (d + d (d + 1) / 2) log(T). NA, wenn S nicht positiv definit ist.
static void hmm_eins(int64_t T, int64_t d, const double* X, const double* ridge, double* ll, double* bic) {
  const std::size_t TT = (std::size_t) T, D = (std::size_t) d;
  std::vector<double> mu(D), Xc(TT * D), C(D * D), L(D * D), Bt(D * TT), Z2(TT * D), rs(TT), ld(D);
  sl_ctx cx;
  sl_ctx_init(&cx);
  *ll = SIMLEV_NA; *bic = SIMLEV_NA;
  slc_r_colsums(T, d, X, 0, 1, mu.data());
  for (std::size_t c = 0; c < D; ++c) for (std::size_t t = 0; t < TT; ++t) Xc[t + TT * c] = X[t + TT * c] - mu[c];
  slc_crossprod(T, d, d, Xc.data(), Xc.data(), C.data());
  for (std::size_t q = 0; q < D * D; ++q) C[q] = C[q] / (double) T + ridge[q];
  if (sl_chol(&cx, d, (int64_t) C.size(), C.data(), (int64_t) L.size(), L.data()) != SL_OK) return;
  for (std::size_t t = 0; t < TT; ++t) for (std::size_t c = 0; c < D; ++c) Bt[c + D * t] = Xc[t + TT * c];
  if (sl_trisolve(&cx, d, T, (int64_t) L.size(), L.data(), 1, 1, (int64_t) Bt.size(), Bt.data()) != SL_OK)
    return;
  for (std::size_t t = 0; t < TT; ++t)
    for (std::size_t c = 0; c < D; ++c) { const double z = Bt[c + D * t]; Z2[t + TT * c] = z * z; }
  slc_r_rowsums(T, d, Z2.data(), 0, 0, rs.data());
  for (std::size_t c = 0; c < D; ++c) ld[c] = sl_r_log1(L[c + D * c]);
  const double sld = sl_r_sum(d, ld.data(), 0), c0 = 0.5 * (double) d * sl_log(2 * M_PI);
  for (std::size_t t = 0; t < TT; ++t) rs[t] = -0.5 * rs[t] - sld - c0;
  *ll = sl_r_sum(T, rs.data(), 0);
  *bic = -2 * *ll + ((double) d + (double) (d * (d + 1)) / 2) * sl_log((double) T);
}

// regime_hmm vor den Starts (op 44): ridge d x d = diag(1e-10 + 1e-6 mean(Spaltenvarianzen)), Fenster
// max(4, round(ppy / 12)); seit 1.7.0 mit eins (out d d + 3) dazu loglik und BIC des Modells mit einem Zustand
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
  if (slc_r_order(k, 1, vol.data(), &dec, 1, o.data(), &no) != 0 || no != k) return false;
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
  for (int64_t a = 0; a < k; ++a) slc_r_colsums(T, 1, sm + T * (o[(std::size_t) a] - 1), 0, 1, sh + a);   // colMeans
  return true;
}

// regime_states (op 43): pos = Zahl der ref + lag <= day (findInterval, sl_kal_asof); art 0: M[pos, spalte], art 1:
// erstes Maximum der Zeile pos von M (max.col, ties "first"; NA bei NaN in der Zeile); NA vor dem ersten Periodenende
// und bei fehlendem Tag. out nd + 1 (letztes: 1, wenn ein pos > 0 vorkam; sonst ist das Ergebnis in R logisch NA).
static bool regime_pick(int64_t T, int64_t m, int64_t nd, const double* M, const double* ref, const double* day,
                        int art, int64_t spalte, double lag, double* out) {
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

// op 43 (reg_regime_pick; Belegung in core/README.md)
static inline bool rv_op_43(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_43";
  rv_len_(fn, "par", np, 6);
  const int64_t T = rv_i64_(fn, par, 0, 0, RV_N_MAX), m = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  const int64_t nd = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  const int art = rv_int_(fn, par, 3, 0, 1);
  const int64_t spalte = rv_i64_(fn, par, 4, 1, (double) m);
  rv_len_(fn, "x", nx, rv_n(T) * m + T + nd); rv_len_(fn, "out", nout, nd + 1);
  return regime_pick(T, m, nd, x, x + T * m, x + T * m + T, art, spalte, par[5], out);
}

// op 44 (reg_hmm_prep, reg_hmm_mindest; Belegung in core/README.md)
static inline bool rv_op_44(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_44";
  if (np == 4) {                                                // art 1: Mindestzahl (seit 1.7.0)
    rv_par_(fn, par, 0, par[0] == 1, "{1}");
    const int64_t T = rv_i64_(fn, par, 1, 0, RV_N_MAX), d = rv_i64_(fn, par, 2, 1, RV_N_MAX);
    const int64_t k = rv_i64_(fn, par, 3, 1, RV_N_MAX);
    rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 3);
    hmm_mindest(T, d, k, out);
    return true;
  }
  rv_len_(fn, "par", np, 3);
  const int64_t T = rv_i64_(fn, par, 0, 0, RV_N_MAX), d = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  rv_len_(fn, "x", nx, rv_n(T) * d);
  const rv_l dd = rv_n(d) * d;
  if (dd.ueber || nout != dd.v + 1) rv_len_(fn, "out", nout, T < 1 ? dd + 1 : dd + 3);
  hmm_prep(T, d, x, par[2], out, nout == d * d + 3);
  return true;
}

// op 45 (reg_hmm_order; Belegung in core/README.md)
static inline bool rv_op_45(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_45";
  rv_len_(fn, "par", np, 5);
  const int64_t T = rv_i64_(fn, par, 0, 1, RV_N_MAX), d = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  const int64_t k = rv_i64_(fn, par, 2, 1, RV_N_MAX);
  rv_len_(fn, "x", nx, rv_n(k) * d + rv_n(d) * d * k + rv_n(k) * k + k + rv_n(T) * k);
  rv_len_(fn, "out", nout, k + k * k + 2 * k * d + 3 * k + 1);
  return hmm_order(T, d, k, x, x + k * d, x + k * d + d * d * k, x + k * d + d * d * k + k * k,
                   x + k * d + d * d * k + k * k + k, par[3], par[4], out);
}

// op 47 (reg_hmm_init; Belegung in core/README.md)
static inline bool rv_op_47(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  const char* fn = "rv_op_47";
  rv_len_(fn, "par", np, 5);
  const int64_t T = rv_i64_(fn, par, 0, 0, RV_N_MAX), d = rv_i64_(fn, par, 1, 1, RV_N_MAX);
  // win geht als int an sl_roll_mean (Fensterlaenge): obere Grenze 2^31 - 1
  const int64_t k = rv_i64_(fn, par, 2, 1, RV_N_MAX), win = rv_i64_(fn, par, 3, -RV_N_MAX, INT_MAX);
  const int art = rv_int_(fn, par, 4, 0, 1);
  rv_len_(fn, "x", nx, rv_n(T) * d + (art == 0 ? T : 0) + rv_n(d) * d);
  rv_len_(fn, "out", nout, rv_n(k) * d + rv_n(d) * d * k + rv_n(k) * k + 1);
  return hmm_init(T, d, k, x, art == 0 ? x + T * d : nullptr, win, x + T * d + (art == 0 ? T : 0), out);
}

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

// op 58 Art 7 (rv_dep; reg_runs): Laeufe von TRUE mit Laenge >= min_run (rle)
static inline bool rv_dep_7(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1 + rv_n(3) * nx);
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

// op 58 Art 9 (rv_dep; reg_viterbi): Viterbi-Pfad aus lB, log(A), log(p0)
static inline bool rv_dep_9(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 3);
  const int64_t T = rv_i64_(fn, par, 1, 1, RV_N_MAX), k = rv_i64_(fn, par, 2, 1, INT_MAX);
  rv_len_(fn, "x", nx, rv_n(T) * k + rv_n(k) * k + k); rv_len_(fn, "out", nout, T + 1);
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
  if (sl_hmm_viterbi(&cx, T, (int) k, T * k, x, (int64_t) lA.size(), lA.data(), lp.data(), path.data()) !=
      SL_OK)
    return false;
  for (int64_t t = 0; t < T; ++t) out[t] = path[(std::size_t) t];
  return true;
}

// op 58 Art 10 (rv_dep; reg_which_max): which.max (1-basiert, 0 = kein Wert)
static inline bool rv_dep_10(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 1);
  int64_t w = -1;
  for (int64_t i = 0; i < nx; ++i) if (x[i] == x[i] && (w < 0 || x[i] > x[w])) w = i;
  out[0] = (double) (w + 1);
  return true;
}

// op 65 Art 2 (rv_svix; reg_cov2cor): cov2cor (sl_r_cov2cor) mit Merker der Warnung
static inline bool rv_svix_2(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_svix";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 3);
  rv_len_(fn, "par", np, 2);
  const int64_t p = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, rv_n(p) * p); rv_len_(fn, "out", nout, p * p + 1);
  int warn = 0;
  slc_r_cov2cor(p, x, out, &warn);
  out[p * p] = warn ? 1.0 : 0.0;
  return true;
}
}  // namespace

#endif
