// core/slk_ind_persist.h -- Familien Persistenz, Varianzquotient und Turbulenz der Indikatorbibliothek (seit 1.6.6):
// indicator_persistence (#29: hurst, peng), indicator_variance_ratio (#30: ratio, z, z_homo) und
// indicator_turbulence (#31: kritzman, mehrere Spalten) auf einem lückenlosen Abschnitt (nur endliche Werte, nur
// gemeinsame Handelstage aller Spalten; Treiber in slk_ind_core.h).
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA, eingebunden nur von core/slk_ind_core.h (Kopien wie alle geteilten
// Kerne, core/sync.py). Formeln nach den Quellen bei den
// Kernen unten; Grenzfaelle wie in der Hilfe der Indikatoren.
//
// Eingabe sind Kurse > 0 (pruefen die Huellen); gerechnet wird mit Log-Renditen r_i = log1p((x_i - x_{i-1}) / x_{i-1})
// (= log(x_i / x_{i-1}), genau auch fuer kleine Renditen, wie indicator_volatility). n zaehlt Renditen; der Wert in Zeile
// t nutzt die Kurse bis t (kausal).
//
//   hurst   R/S nach Hurst mit der Korrektur von Anis & Lloyd und dem Faktor von Peters in Werons Rechenform (D8):
//           von den n Renditen des Fensters zaehlen die letzten L*; L* in [min(floor(0.99 n), n - 1), n] mit den
//           meisten Teilern d, scales <= d <= floor(L* / 2) (bei Gleichstand die kleinste Laenge; Weron, pracma
//           hurstexp). Je d: L*/d Bloecke, je Block R/S = (max - min der kumulierten Abweichungen vom Blockmittel) /
//           Stichproben-SD; (R/S)_d = Mittel ueber die Bloecke. E(R/S)_d = ((d - 1/2) / d) Gamma((d - 1)/2) /
//           (sqrt(pi) Gamma(d/2)) sum_{i=1}^{d-1} sqrt((d - i) / i) fuer alle d ueber lgamma (keine Naeherung ab
//           d > 340). H = OLS-Steigung von log10((R/S)_d - E(R/S)_d + sqrt(pi d / 2)) gegen log10 d.
//           Block ohne Schwankung (SD im Rundungsrauschen) oder Argument des Logarithmus <= 0: NA (29.1).
//   peng    DFA nach Pengs Programm dfa.c (D9): Profil y_k = sum_{i<=k} (r_i - mean(r)) ueber die n Renditen des
//           Fensters; Boxen s_1 = scales (Standard 2 order + 2), s_j = floor(s_1 2^((j-1)/8) + 1/2), nur wenn groesser
//           als die vorige, bis floor(n / 4); je s nicht ueberlappende Boxen vom Fensteranfang, Rest am Ende entfaellt;
//           je Box Polynom der Ordnung order nach kleinsten Quadraten (orthonormale Polynome auf den zentrierten
//           Abszissen, modifiziertes Gram-Schmidt: keine Ausloeschung durch rohe Zeitindizes, Review §5);
//           F(s) = sqrt(sum der Restquadrate / (floor(n / s) s)); alpha = OLS-Steigung von log10 F(s) gegen log10 s.
//           F(s) im Rundungsrauschen (auch 0): NA (29.2).
//   variance_ratio  Lo & MacKinlay (D10) auf X = log Kurs, N = n Renditen e_k im Fenster: mu = mean(e),
//           s_a = sum (e - mu)^2 / (N - 1), s_c = sum_{k=q}^{N} (X_k - X_{k-q} - q mu)^2 / m mit
//           m = q (N - q + 1) (1 - q / N) (ueberlappend, bias-korrigiert), ratio = s_c / s_a;
//           z_homo = sqrt(N) (ratio - 1) / sqrt(2 (2q - 1)(q - 1) / (3q)); z = sqrt(N) (ratio - 1) / sqrt(theta) mit
//           theta = sum_{j=1}^{q-1} 4 (1 - j/q)^2 delta(j), delta(j) = N sum_{k>j} d_k d_{k-j} / (sum_k d_k)^2,
//           d_k = (e_k - mu)^2 (CLM 1997 Gl. 2.4.39, 2.4.43 wie arch VarianceRatio). Ohne Schwankung (s_a im
//           Rundungsrauschen): NA (30.1); theta = 0: z NA. X_k - X_{k-q} als Summe der q Log-Renditen.
//   turbulence  Kritzman & Li: d_t = (r_t - mu)' Sigma^-1 (r_t - mu) mit mu, Sigma (Divisor n - 1) aus den
//           n Renditen vor t (ohne den aktuellen Tag), k Spalten auf den gemeinsamen Handelstagen; per_asset = TRUE:
//           d_t / k (Kinlaw & Turkington 2014). Gerechnet auf der Korrelationsskala: C = D^-1 S D^-1, Cholesky
//           C = R'R (sl_chol, slc_linalg), R' z = D^-1 (r_t - mu) (sl_trisolve), d_t = (n - 1) z'z; seit 1.6.6
//           fast kollineare Zeilen (kleinstes Pivot < 1e-6) ueber QR der zentrierten Renditen (ind_turb_qr). Spalte ohne
//           Schwankung oder C numerisch singulaer (kleinstes Pivot r_jj^2 = 1 - R^2 der Spalte gegen die vorigen
//           < (k + 1) 2^-47, d. h. 64-mal die Rundungsschranke der Zerlegung nach Higham 2002, Kap. 10): NA (31.1, 31.3).
//
// "Ohne Schwankung": eine Standardabweichung <= 16 sqrt(c) eps (1 + max|v|) ueber c Werte v (wie indicator_sharpe;
// bei der DFA F(s) <= 16 sqrt(n) eps (1 + s max|r|)), damit Rundungsreste konstanter Renditen
// keine Zahl vortaeuschen. Seit 1.6.6 zaehlt flach diese Zeilen (wie indicator_sharpe; die Huellen
// geben einen Hinweis mit der Zahl, Text je Funktion): hurst ein Block ohne Schwankung (29.1), peng F(s) im
// Rundungsrauschen (29.2), Varianzquotient s_a im Rundungsrauschen (30.1), Turbulenz eine Spalte ohne Schwankung oder C
// nicht positiv definit bzw. numerisch singulaer (31.1, 31.3). Nicht gezaehlt: Argument des Logarithmus <= 0 bei
// hurst und theta = 0 bei z (dort ist Schwankung vorhanden).
//
// Tempo (gemessen): hurst und peng rechnen je Rendite und Skala nur den Block bzw. die
// Box, die dort endet (die Statistik haengt nur von der Lage ab und gilt fuer alle Fenster, die sie enthalten; Ring der
// Laenge n), statt je Fenster alle Bloecke: hurst Bit fuer Bit gleich der direkten Rechnung, peng bis auf Rundung (Profil
// je Box statt je Fenster, 1e-15). Turbulenz mit gleitenden Neumaier-Summen und Ersatzweg (ind_turbulence).
// Ausgabe: NA vorn n (Persistenz, Varianzquotient) bzw. n + 1 (Turbulenz) Zeilen des Abschnitts.
#ifndef SLK_IND_PERSIST_H
#define SLK_IND_PERSIST_H
#include "slk_ind_grund.h"
#include "slc_gla_linalg.h"

#include <cmath>
#include <cstdint>
#include <vector>
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto IND_PERS_EPS_FAKTOR = 16.0;
static constexpr auto IND_TURB_NEUAUFBAU = 4096;
static constexpr auto IND_TURB_PIVOT_MIN = 1e-6;


namespace simlev {
namespace ind {

static const double IND_P_EPS = 2.220446049250313e-16;   // 2^-52
static const double IND_P_PI = 3.141592653589793;

// Log-Renditen eines Abschnitts von len Kursen: r[i - 1] = log1p((x_i - x_{i-1}) / x_{i-1}), i = 1 .. len - 1
static void ind_logrend(const double* x, int64_t len, double* r) {
  ind_ret_(len - 1, x + 1, 1, x, 1, SL_RET_LOG1P, r);   // gemeinsame Renditefunktion (core/slc_gre_ret.cpp)
}

// Mittel und Summe der Abweichungsquadrate von v[0 .. c - 1]: zwei Durchgaenge mit Korrekturterm (wie roll_cov_core)
static inline void ind_mittel_qs(const double* v, int64_t c, double* mu, double* qs) {
  slc_sum s = 0.0;
  for (int64_t i = 0; i < c; ++i) s += v[i];
  const double m = s / (double) c;
  slc_sum k = 0.0, q = 0.0;
  for (int64_t i = 0; i < c; ++i) { const double d = v[i] - m; k += d; q += d * d; }
  *mu = m + k / (double) c;
  *qs = q - k * k / (double) c;
}

// Schwelle "ohne Schwankung" fuer eine Standardabweichung ueber c Werte v
static inline double ind_flach_schwelle(const double* v, int64_t c) {
  double mx = 0.0;
  for (int64_t i = 0; i < c; ++i) { const double a = std::fabs(v[i]); if (a > mx) mx = a; }
  return 16.0 * std::sqrt((double) c) * IND_P_EPS * (1.0 + mx);
}

// OLS-Steigung von y gegen x (zwei Durchgaenge); nan, wenn ein y nicht endlich ist
static double ind_steigung(const std::vector<double>& x, const std::vector<double>& y) {
  const int64_t c = (int64_t) x.size();
  double mx, my, qx;
  ind_mittel_qs(x.data(), c, &mx, &qx);
  slc_sum sy = 0.0;
  for (int64_t i = 0; i < c; ++i) sy += y[(std::size_t) i];
  my = sy / (double) c;
  slc_sum sxy = 0.0, kx = 0.0, ky = 0.0;
  for (int64_t i = 0; i < c; ++i) {
    const double dx = x[(std::size_t) i] - mx, dy = y[(std::size_t) i] - my;
    sxy += dx * dy; kx += dx; ky += dy;
  }
  return (sxy - kx * ky / (double) c) / qx;
}

// ---------------------------------------------------------------------------
// Hurst (R/S, Weron)
// ---------------------------------------------------------------------------

// Zahl der Teiler d von i mit lo <= d <= floor(i / 2)
static int64_t ind_teiler_zahl(int64_t i, int64_t lo) {
  int64_t c = 0;
  const int64_t hi = i / 2;
  if (lo > hi) return 0;
  for (int64_t a = 1; a * a <= i; ++a) {
    if (i % a) continue;
    const int64_t b = i / a;
    if (a >= lo && a <= hi) ++c;
    if (b != a && b >= lo && b <= hi) ++c;
  }
  return c;
}

struct ind_hurst_plan {
  int64_t L = 0;                         // L*: Zahl der genutzten (letzten) Renditen des Fensters
  std::vector<int64_t> d;                // Teillaengen, aufsteigend
  std::vector<double> ers, al, lx;       // E(R/S)_d, sqrt(pi d / 2), log10 d
};

// Plan fuer n Renditen und kleinste Teillaenge dmin; false bei weniger als zwei Teillaengen (Sonderfallliste 29.4)
static bool ind_hurst_plan_bauen(int64_t n, int64_t dmin, ind_hurst_plan& P) {
  int64_t N0 = (int64_t) std::floor(0.99 * (double) n);
  if (n - 1 < N0) N0 = n - 1;
  if (N0 < 1) N0 = 1;
  int64_t best = N0, bz = ind_teiler_zahl(N0, dmin);
  for (int64_t i = N0 + 1; i <= n; ++i) {
    const int64_t z = ind_teiler_zahl(i, dmin);
    if (z > bz) { bz = z; best = i; }
  }
  P.L = best;
  P.d.clear(); P.ers.clear(); P.al.clear(); P.lx.clear();
  for (int64_t d = dmin; d <= best / 2; ++d)
    if (best % d == 0) P.d.push_back(d);
  if (P.d.size() < 2) return false;
  for (int64_t d : P.d) {
    const double dd = (double) d;
    slc_sum s = 0.0;
    for (int64_t i = 1; i < d; ++i) s += std::sqrt((double) (d - i) / (double) i);
    const double ratio = (dd - 0.5) / dd * s;
    const double g = sl_exp(slc_lgamma_pos(0.5 * (dd - 1.0)) - slc_lgamma_pos(0.5 * dd));
    P.ers.push_back(g * ratio / std::sqrt(IND_P_PI));
    P.al.push_back(std::sqrt(0.5 * IND_P_PI * dd));
    P.lx.push_back(sl_log10(dd));
  }
  return true;
}

// R/S eines Blocks v[0 .. d - 1]: Spanne der kumulierten Abweichungen vom Blockmittel / Stichproben-SD; NAN, wenn der
// Block keine Schwankung hat (SD im Rundungsrauschen, 29.1). Haengt nur vom Block ab: ein Block gilt fuer alle Fenster,
// die ihn enthalten (ind_persistence rechnet ihn einmal)
static double ind_hurst_block(const double* v, int64_t d) {
  double mu, qs;
  ind_mittel_qs(v, d, &mu, &qs);
  const double S = std::sqrt((qs > 0 ? qs : 0.0) / (double) (d - 1));
  if (!(S > ind_flach_schwelle(v, d))) return NAN;
  slc_sum y = 0.0;
  double hi = 0.0, lo = 0.0;
  for (int64_t i = 0; i < d; ++i) {
    y += v[i] - mu;
    if (i == 0 || y > hi) hi = y;
    if (i == 0 || y < lo) lo = y;
  }
  return (hi - lo) / S;
}

// ---------------------------------------------------------------------------
// DFA (Peng, dfa.c)
// ---------------------------------------------------------------------------

struct ind_dfa_plan {
  int K = 1;
  std::vector<int64_t> s;                // Boxgroessen, aufsteigend
  std::vector<double> lx;                // log10 s
  std::vector<std::vector<double>> q;    // je s: orthonormale Polynome q_0 .. q_K auf 0 .. s - 1 (s x (K + 1))
};

// orthonormale Polynome bis zum Grad K auf den Abszissen 0 .. s - 1 (zentriert): Stieltjes-Schritt u q_j mit
// vollstaendiger Nachorthogonalisierung (modifiziertes Gram-Schmidt, zweimal) und Normierung
static void ind_dfa_basis(int64_t s, int K, std::vector<double>& Q) {
  Q.assign((std::size_t) (s * (K + 1)), 0.0);
  const double c = 0.5 * (double) (s - 1);
  for (int64_t t = 0; t < s; ++t) Q[(std::size_t) t] = 1.0 / std::sqrt((double) s);
  std::vector<double> v((std::size_t) s);
  for (int j = 1; j <= K; ++j) {
    const double* qp = Q.data() + (std::size_t) ((j - 1) * s);
    for (int64_t t = 0; t < s; ++t) v[(std::size_t) t] = ((double) t - c) * qp[t];
    for (int rep = 0; rep < 2; ++rep)
      for (int i = 0; i < j; ++i) {
        const double* qi = Q.data() + (std::size_t) (i * s);
        slc_sum h = 0.0;
        for (int64_t t = 0; t < s; ++t) h += v[(std::size_t) t] * qi[t];
        for (int64_t t = 0; t < s; ++t) v[(std::size_t) t] -= h * qi[t];
      }
    slc_sum nn = 0.0;
    for (int64_t t = 0; t < s; ++t) nn += v[(std::size_t) t] * v[(std::size_t) t];
    const double nr = std::sqrt(nn);
    double* qj = Q.data() + (std::size_t) (j * s);
    for (int64_t t = 0; t < s; ++t) qj[t] = v[(std::size_t) t] / nr;
  }
}

// Plan fuer n Renditen, kleinste Box smin, Ordnung K; false bei weniger als zwei Boxgroessen (Sonderfallliste 29.4)
static bool ind_dfa_plan_bauen(int64_t n, int64_t smin, int K, ind_dfa_plan& P, bool basis) {
  P.K = K;
  P.s.clear(); P.lx.clear(); P.q.clear();
  const int64_t smax = n / 4;
  if (smin <= smax) {
    P.s.push_back(smin);
    for (int j = 1;; ++j) {
      const double w = std::floor((double) smin * sl_pow(2.0, (double) j / 8.0) + 0.5);
      if (w > (double) smax) break;
      const int64_t v = (int64_t) w;
      if (v > P.s.back()) P.s.push_back(v);
    }
  }
  if (P.s.size() < 2) return false;
  for (int64_t s : P.s) P.lx.push_back(sl_log10((double) s));
  if (basis) {
    P.q.resize(P.s.size());
    for (std::size_t a = 0; a < P.s.size(); ++a) ind_dfa_basis(P.s[a], K, P.q[a]);
  }
  return true;
}

// Restquadratsumme einer Box: Profil der Box z_k = r_0 + ... + r_k (k = 0 .. s - 1) aus den Renditen v[0 .. s - 1]
// nach Abzug des Polynoms der Ordnung K (Projektion auf die orthonormalen Polynome Q, modifiziertes Gram-Schmidt).
// Gleich der Restquadratsumme auf dem Profil des Fensters: beide unterscheiden sich in der Box nur um eine Gerade
// (Anfangswert und Mittelabzug), die die Anpassung mit entfernt (K >= 1). Haengt nur von der Box ab und gilt fuer alle
// Fenster, deren Boxen dort beginnen
static double ind_dfa_box(const double* v, int64_t s, int K, const double* Q, double* w) {
  slc_sum z = 0.0;
  for (int64_t t = 0; t < s; ++t) { z += v[t]; w[t] = z; }
  slc_sum rss = 0.0;
  for (int j = 0; j <= K; ++j) {
    const double* qj = Q + (std::size_t) (j * s);
    slc_sum h = 0.0;
    for (int64_t t = 0; t < s; ++t) h += w[t] * qj[t];
    if (j < K) {
      for (int64_t t = 0; t < s; ++t) w[t] -= h * qj[t];
    } else {
      for (int64_t t = 0; t < s; ++t) { const double e = w[t] - h * qj[t]; rss += e * e; }
    }
  }
  return rss;
}

// gleitendes Maximum von |r| ueber die letzten n Werte (monotone Schlange; Schwelle "ohne Schwankung" der DFA)
struct ind_p_maxabs {
  std::vector<int64_t> q;
  std::size_t kopf = 0;
  void rein(const double* r, int64_t t) {
    const double a = std::fabs(r[t]);
    while (q.size() > kopf && std::fabs(r[q.back()]) <= a) q.pop_back();
    q.push_back(t);
  }
  double max(const double* r, int64_t von) {
    while (q[kopf] < von) ++kopf;
    return std::fabs(r[q[kopf]]);
  }
};

// ---------------------------------------------------------------------------
// Verteilung der Familien
// ---------------------------------------------------------------------------

// kleinste Box bzw. Teillaenge (scales; peng ohne Angabe 2 order + 2, dfa.c)
static inline int64_t ind_persist_smin(const ind_meth* M, const double* p) {
  if (M->method == IND_PERSISTENCE_PENG && std::isnan(p[IND_PERSISTENCE_P_SCALES]))
    return 2 * (int64_t) p[IND_PERSISTENCE_P_ORDER] + 2;
  return (int64_t) p[IND_PERSISTENCE_P_SCALES];
}

// Zahl der Skalen (Teillaengen bzw. Boxgroessen) des Aufrufs; die Huellen pruefen damit Sonderfallliste 29.4
static int64_t ind_persist_skalen(const ind_meth* M, const double* p) {
  const int64_t n = (int64_t) p[IND_PERSISTENCE_P_N];
  if (M->method == IND_PERSISTENCE_HURST) {
    ind_hurst_plan P;
    return ind_hurst_plan_bauen(n, ind_persist_smin(M, p), P) ? (int64_t) P.d.size() : 0;
  }
  ind_dfa_plan P;
  return ind_dfa_plan_bauen(n, ind_persist_smin(M, p), (int) p[IND_PERSISTENCE_P_ORDER], P, false) ?
         (int64_t) P.s.size() : 0;
}

// Anlauf in Handelstagen (Hinweis "nur NA"); 0, wenn indicator_persistence weniger als zwei Skalen hat (die Huellen
// melden das vor dem Aufruf, Meldung i3c.skalen)
static int64_t ind_persist_anlauf(const ind_meth* M, const double* p) {
  switch (M->fam) {
  case IND_FAM_PERSISTENCE: return ind_persist_skalen(M, p) < 2 ? 0 : (int64_t) p[IND_PERSISTENCE_P_N] + 1;
  case IND_FAM_VARIANCE_RATIO: return (int64_t) p[IND_VARIANCE_RATIO_P_N] + 1;
  case IND_FAM_TURBULENCE: return (int64_t) p[IND_TURBULENCE_P_N] + 2;
  default: return 1;
  }
}

// indicator_persistence auf einem Abschnitt. Die Statistik eines Blocks (hurst: R/S) bzw. einer Box (peng:
// Restquadratsumme) haengt nur von ihrer Lage ab; je Rendite t und Skala wird der Block, der in t endet, einmal
// gerechnet und in einem Ring der Laenge n gehalten, das Fenster mittelt bzw. summiert die Werte seiner Bloecke
// (gleiche Reihenfolge wie die direkte Rechnung je Fenster). Je Zeile O(sum der Skalen + sum n / Skala) statt
// O(n * Zahl der Skalen)
static void ind_persistence(const ind_meth* M, const double* p, const double* x, int64_t len, double* out,
                            int64_t* flach) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
  const int64_t n = (int64_t) p[IND_PERSISTENCE_P_N];
  const int64_t smin = ind_persist_smin(M, p);
  const bool hurst = M->method == IND_PERSISTENCE_HURST;
  const int K = hurst ? 0 : (int) p[IND_PERSISTENCE_P_ORDER];
  ind_hurst_plan H;
  ind_dfa_plan D;
  if (!hurst && smin < (int64_t) K + 2)
    SIMLEV_FAIL("interner Fehler: indicator_persistence: scales kleiner als order + 2");
  const bool ok = hurst ? ind_hurst_plan_bauen(n, smin, H) : ind_dfa_plan_bauen(n, smin, K, D, true);
  if (!ok) SIMLEV_FAIL("interner Fehler: indicator_persistence: weniger als zwei Skalen");
  if (n + 1 > len) return;
  const int64_t R = len - 1;
  std::vector<double> r((std::size_t) R);
  ind_logrend(x, len, r.data());
  const std::vector<int64_t>& sk = hurst ? H.d : D.s;
  const std::size_t A = sk.size();
  const int64_t L = hurst ? H.L : n;                 // genutzte Renditen je Fenster (die letzten L)
  std::vector<double> ring((std::size_t) L * A), ly(A), w(hurst ? 0 : (std::size_t) D.s.back());
  ind_p_maxabs mx;
  ind_poll poll;
  for (int64_t t = 0; t < R; ++t) {
    poll(hurst ? L : n * (K + 1));                   // je Zeile Bloecke und Mittel ueber das Fenster
    if (!hurst) mx.rein(r.data(), t);
    for (std::size_t a = 0; a < A; ++a) {
      const int64_t s = sk[a], j = t - s + 1;          // Block r[j .. t]
      if (j < n - L) continue;                         // vor dem ersten genutzten Wert (j < 0 eingeschlossen)
      ring[a * (std::size_t) L + (std::size_t) (j % L)] =
          hurst ? ind_hurst_block(r.data() + j, s) : ind_dfa_box(r.data() + j, s, K, D.q[a].data(), w.data());
    }
    if (t < n - 1) continue;
    const int64_t a0 = t - L + 1;                    // erster genutzter Wert des Fensters
    double v = NAN;
    bool gut = true, ohne = false;                   // ohne: Fenster ohne Schwankung (Hinweis, 231)
    if (hurst) {
      for (std::size_t a = 0; a < A && gut; ++a) {
        const int64_t d = sk[a], nb = L / d;
        slc_sum acc = 0.0;
        for (int64_t b = 0; b < nb; ++b) acc += ring[a * (std::size_t) L + (std::size_t) ((a0 + b * d) % L)];
        const double wv = acc / (double) nb - H.ers[a] + H.al[a];    // NaN aus einem Block ohne Schwankung
        if (!(wv > 0)) { gut = false; ohne = std::isnan(wv); break; }
        ly[a] = sl_log10(wv);
      }
      if (gut) v = ind_steigung(H.lx, ly);
    } else {
      const double m = mx.max(r.data(), a0);
      for (std::size_t a = 0; a < A && gut; ++a) {
        const int64_t s = sk[a], nb = n / s;
        slc_sum rss = 0.0;
        for (int64_t b = 0; b < nb; ++b) rss += ring[a * (std::size_t) L + (std::size_t) ((a0 + b * s) % L)];
        const double F = std::sqrt(rss / (double) (nb * s));
        // F(s) = 0 bzw. im Rundungsrauschen der Boxprofile (Werte bis s max|r|; 29.2)
        if (!(F > IND_PERS_EPS_FAKTOR * std::sqrt((double) n) * IND_P_EPS * (1.0 + (double) s * m))) { gut = false; ohne = true; break; }
        ly[a] = sl_log10(F);
      }
      if (gut) v = ind_steigung(D.lx, ly);
    }
    if (ohne && flach != nullptr) ++*flach;
    out[t + 1] = std::isfinite(v) ? v : SIMLEV_NA;
  }
}

static void ind_variance_ratio(int method, const double* x, int64_t len, int64_t n, int64_t q, double* out,
                               int64_t* flach) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
  if (!(q >= 2 && q < n)) SIMLEV_FAIL("interner Fehler: indicator_variance_ratio: q muss kleiner als n sein");
  if (n + 1 > len) return;
  const int64_t R = len - 1;
  std::vector<double> r((std::size_t) R), Q((std::size_t) R), dd((std::size_t) n);
  ind_logrend(x, len, r.data());
  for (int64_t k = q - 1; k < R; ++k) {               // X_k - X_{k-q} als Summe der q Log-Renditen bis k
    slc_sum s = 0.0;
    for (int64_t j = k - q + 1; j <= k; ++j) s += r[(std::size_t) j];
    Q[(std::size_t) k] = s;
  }
  const double N = (double) n, dq = (double) q;
  const double m = dq * (N - dq + 1.0) * (1.0 - dq / N);
  const double v_homo = (2.0 * (2.0 * dq - 1.0) * (dq - 1.0)) / (3.0 * dq);
  ind_poll poll;
  for (int64_t t = n; t < len; ++t) {
    poll(method == IND_VARIANCE_RATIO_Z ? n * q : n);
    const int64_t a = t - n;                          // Renditen a .. t - 1 (Zeilen t - n + 1 .. t)
    const double* f = r.data() + a;
    double mu, qs;
    ind_mittel_qs(f, n, &mu, &qs);
    if (qs < 0) qs = 0.0;
    const double sa2 = qs / (N - 1.0);
    if (!(std::sqrt(sa2) > ind_flach_schwelle(f, n))) {          // ohne Schwankung (30.1; Hinweis, 231)
      if (flach != nullptr) ++*flach;
      continue;
    }
    slc_sum sc = 0.0;
    for (int64_t k = a + q - 1; k < t; ++k) { const double e = Q[(std::size_t) k] - dq * mu; sc += e * e; }
    const double vr = (sc / m) / sa2;
    if (method == IND_VARIANCE_RATIO_RATIO) { out[t] = vr; continue; }
    if (method == IND_VARIANCE_RATIO_Z_HOMO) { out[t] = std::sqrt(N) * (vr - 1.0) / std::sqrt(v_homo); continue; }
    slc_sum s2 = 0.0;
    for (int64_t k = 0; k < n; ++k) { const double e = f[k] - mu; dd[(std::size_t) k] = e * e; s2 += e * e; }
    const double scale = s2 * s2;
    slc_sum theta = 0.0;
    for (int64_t j = 1; j < q; ++j) {
      slc_sum h = 0.0;
      for (int64_t k = j; k < n; ++k) h += dd[(std::size_t) k] * dd[(std::size_t) (k - j)];
      const double delta = N * h / scale;
      const double g = 1.0 - (double) j / dq;
      theta += 4.0 * (g * g) * delta;
    }
    if (!(theta > 0)) continue;
    out[t] = std::sqrt(N) * (vr - 1.0) / std::sqrt(theta);
  }
}

// Seit 1.6.6: d_t fast kollinearer Zeilen (kleinstes Pivot der Zerlegung unter
// 1e-6, d. h. 1 - R^2 einer Spalte gegen die vorigen < 1e-6) ueber die Householder-QR-Zerlegung der zentrierten
// Renditen E = Q R (Golub & Van Loan 2013, §5.2; E'E = R'R, d_t = (n - 1) |w|^2 mit R' w = r_t - mu): die Cholesky-Zerlegung
// der Korrelationsmatrix verliert dort doppelt so viele Stellen (relativer Fehler bis 1e-2 knapp ueber der Schwelle
// (k + 1) 2^-47, mit QR rund 1e-7). Mittel mu je Spalte mit zwei Durchgaengen (ind_mittel_qs).
// f: Renditen ab der ersten Fensterzeile a (Spalte j bei f + j ld), rt: Rendite der Zeile t je Spalte; E: n x k Puffer
static double ind_turb_qr(const double* f, int64_t ld, int k, int64_t n, const double* rt, std::vector<double>& E,
                          std::vector<double>& w) {
  const std::size_t N = (std::size_t) n;
  E.resize(N * (std::size_t) k);
  w.resize((std::size_t) k);
  for (int j = 0; j < k; ++j) {
    double m, qs;
    ind_mittel_qs(f + (int64_t) j * ld, n, &m, &qs);
    double* e = E.data() + (std::size_t) j * N;
    for (int64_t i = 0; i < n; ++i) e[i] = f[(int64_t) j * ld + i] - m;
    w[(std::size_t) j] = rt[j] - m;
  }
  // Householder: H = I - beta v v', v = x - alpha e_1, alpha = -sign(x_1) |x|, beta = 1 / (|x| (|x| + |x_1|))
  for (int j = 0; j < k; ++j) {
    double* a = E.data() + (std::size_t) j * N;
    slc_sum q = 0.0;
    for (int64_t i = j; i < n; ++i) q += a[i] * a[i];
    const double sigma = std::sqrt(q), x1 = a[j];
    if (!(sigma > 0)) return NAN;
    const double alpha = x1 >= 0 ? -sigma : sigma, beta = 1.0 / (sigma * (sigma + std::fabs(x1)));
    a[j] = x1 - alpha;                                // v (a[j .. n - 1])
    for (int l = j + 1; l < k; ++l) {
      double* c = E.data() + (std::size_t) l * N;
      slc_sum gs = 0.0;
      for (int64_t i = j; i < n; ++i) gs += a[i] * c[i];
      const double g = gs * beta;
      for (int64_t i = j; i < n; ++i) c[i] -= g * a[i];
    }
    a[j] = alpha;                                     // R_jj; R_jl = E[j, l] (l > j)
  }
  // R' w = r_t - mu (vorwaerts), d = (n - 1) w'w
  slc_sum d = 0.0;
  for (int j = 0; j < k; ++j) {
    slc_sum vs = w[(std::size_t) j];
    for (int l = 0; l < j; ++l) vs -= E[(std::size_t) l + (std::size_t) j * N] * w[(std::size_t) l];
    const double v = vs / E[(std::size_t) j + (std::size_t) j * N];
    w[(std::size_t) j] = v;
    d += v * v;
  }
  return ((double) n - 1.0) * d;
}

// indicator_turbulence auf einem Abschnitt; x: len x k Kurse (spaltenweise, ld = len). Mittel und Kovarianz der n
// Renditen vor t aus gleitenden Neumaier-Summen von r_i und r_i r_j (je Schritt eine Rendite hinein, eine hinaus,
// Neuaufbau alle 4096 Schritte wie ind_roll_sum): S_ij = P_ij - s_i s_j / n, je Zeile O(k^2 + k^3) statt O(n k^2).
// Die Differenz verliert Stellen nur, wenn das Mittel gegen die Streuung gross ist; liegt S_jj einer Spalte unter
// 1/100 von P_jj (|mittel| > 9,9 SD, bei Renditen nur fast konstanter Kurse), rechnet die Zeile mit zwei
// Durchgaengen je Fenster (Korrekturterm wie roll_cov_core). Fehlerprobe gegen die direkte Rechnung und 200 Bit.
static void ind_turbulence(const double* x, int64_t len, int k, int64_t n, bool per_asset, double* out,
                           int64_t* flach) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
  if (n <= (int64_t) k) SIMLEV_FAIL("interner Fehler: indicator_turbulence: n muss groesser als die Zahl der Spalten sein");
  if (n + 2 > len) return;
  const int64_t R = len - 1;
  const std::size_t K = (std::size_t) k, NR = (std::size_t) R;
  std::vector<double> r(NR * K);                      // Renditen spaltenweise, ld = R
  for (int j = 0; j < k; ++j) ind_logrend(x + (int64_t) j * len, len, r.data() + (std::size_t) j * NR);
  auto rv = [&](int j, int64_t i) { return r[(std::size_t) j * NR + (std::size_t) i]; };
  std::vector<double> mu(K), D(K), S(K * K), C(K * K), U(K * K), z(K), dv;
  std::vector<double> s1(K), c1(K), P(K * K), cP(K * K);   // gleitende Summen (oberes Dreieck von P)
  std::vector<ind_p_maxabs> mx(K);
  std::vector<double> qE, qw, rt(K);                   // QR-Weg
  const double tau = (double) (k + 1) * std::ldexp(1.0, -47);
  const double dn = (double) n, schwelle = 16.0 * std::sqrt(dn) * IND_P_EPS;
  auto neu_aufbauen = [&](int64_t a) {                // Summen ueber die Renditen a .. a + n - 1
    for (std::size_t i = 0; i < K * K; ++i) { P[i] = 0.0; cP[i] = 0.0; }
    for (int j = 0; j < k; ++j) {
      s1[(std::size_t) j] = 0.0; c1[(std::size_t) j] = 0.0;
      for (int64_t i = a; i < a + n; ++i) ind_neumaier(s1[(std::size_t) j], c1[(std::size_t) j], rv(j, i));
      for (int l = 0; l <= j; ++l) {
        const std::size_t o = (std::size_t) l + K * (std::size_t) j;
        for (int64_t i = a; i < a + n; ++i) ind_neumaier(P[o], cP[o], rv(l, i) * rv(j, i));
      }
    }
  };
  auto schritt = [&](int64_t rein, int64_t raus) {
    for (int j = 0; j < k; ++j) {
      ind_neumaier(s1[(std::size_t) j], c1[(std::size_t) j], rv(j, rein));
      ind_neumaier(s1[(std::size_t) j], c1[(std::size_t) j], -rv(j, raus));
      for (int l = 0; l <= j; ++l) {
        const std::size_t o = (std::size_t) l + K * (std::size_t) j;
        ind_neumaier(P[o], cP[o], rv(l, rein) * rv(j, rein));
        ind_neumaier(P[o], cP[o], -(rv(l, raus) * rv(j, raus)));
      }
    }
  };
  // zwei Durchgaenge je Fenster (Ersatzweg): Mittel und S fuer die Renditen a .. a + n - 1
  auto direkt = [&](int64_t a) {
    dv.resize((std::size_t) n * K);
    for (int j = 0; j < k; ++j) {
      const double* f = r.data() + (std::size_t) j * NR + (std::size_t) a;
      double m, qs;
      ind_mittel_qs(f, n, &m, &qs);
      mu[(std::size_t) j] = m;
      double* e = dv.data() + (std::size_t) j * (std::size_t) n;
      for (int64_t i = 0; i < n; ++i) e[i] = f[i] - m;
    }
    for (int j = 0; j < k; ++j) {
      const double* ej = dv.data() + (std::size_t) j * (std::size_t) n;
      slc_sum cj = 0.0;
      for (int64_t i = 0; i < n; ++i) cj += ej[i];
      for (int l = 0; l <= j; ++l) {
        const double* el = dv.data() + (std::size_t) l * (std::size_t) n;
        slc_sum q = 0.0, cl = 0.0;
        for (int64_t i = 0; i < n; ++i) { q += el[i] * ej[i]; cl += el[i]; }
        S[(std::size_t) l + K * (std::size_t) j] = q - cl * cj / dn;
      }
    }
  };
  for (int64_t i = 0; i < n - 1; ++i)
    for (int j = 0; j < k; ++j) mx[(std::size_t) j].rein(r.data() + (std::size_t) j * NR, i);
  ind_poll poll;
  for (int64_t t = n; t < R; ++t) {                   // Rendite t (Zeile t + 1), Schaetzung aus t - n .. t - 1
    poll((int64_t) k * k * (k + 2));                  // Zerlegung je Zeile (Neuaufbau und Ersatzweg unten zusaetzlich)
    const int64_t a = t - n;
    for (int j = 0; j < k; ++j) mx[(std::size_t) j].rein(r.data() + (std::size_t) j * NR, t - 1);
    if ((t - n) % IND_TURB_NEUAUFBAU == 0) { neu_aufbauen(a); poll(n * k * k); }
    else schritt(t - 1, a - 1);
    bool roll = true;
    for (int j = 0; j < k && roll; ++j) {
      const std::size_t o = (std::size_t) j * (K + 1);
      const double sj = s1[(std::size_t) j] + c1[(std::size_t) j], pj = P[o] + cP[o];
      roll = (pj - (sj * sj) / dn) >= 0.01 * pj && pj > 0;
    }
    if (roll) {
      for (int j = 0; j < k; ++j) {
        const double sj = s1[(std::size_t) j] + c1[(std::size_t) j];
        mu[(std::size_t) j] = sj / dn;
        for (int l = 0; l <= j; ++l) {
          const std::size_t o = (std::size_t) l + K * (std::size_t) j;
          const double sl = s1[(std::size_t) l] + c1[(std::size_t) l];
          S[o] = (P[o] + cP[o]) - (sl * sj) / dn;
        }
      }
    } else {
      direkt(a);
      poll(n * k * k);
    }
    bool ok = true;
    for (int j = 0; j < k && ok; ++j) {
      double q = S[(std::size_t) j * (K + 1)];
      if (q < 0) q = 0.0;
      D[(std::size_t) j] = std::sqrt(q);
      const double m = mx[(std::size_t) j].max(r.data() + (std::size_t) j * NR, a);
      if (!(std::sqrt(q / (dn - 1.0)) > schwelle * (1.0 + m))) ok = false;   // Spalte ohne Schwankung (31.3)
    }
    if (!ok) { if (flach != nullptr) ++*flach; continue; }           // Hinweis
    for (int j = 0; j < k; ++j) {                    // C = D^-1 S D^-1 (oberes Dreieck, sl_chol liest nur dieses)
      C[(std::size_t) j * (K + 1)] = 1.0;
      for (int l = 0; l < j; ++l) {
        const std::size_t o = (std::size_t) l + K * (std::size_t) j;
        C[o] = (S[o] / D[(std::size_t) l]) / D[(std::size_t) j];
        C[(std::size_t) j + K * (std::size_t) l] = C[o];
      }
    }
    sl_ctx cx;
    sl_ctx_init(&cx);
    // nicht positiv definit (31.1; Hinweis, 231)
    if (sl_chol(&cx, k, (int64_t) C.size(), C.data(), (int64_t) U.size(), U.data()) != SL_OK) {
      if (flach != nullptr) ++*flach;
      continue;
    }
    double pmin = 1.0;
    for (int j = 0; j < k; ++j) {
      const double d = U[(std::size_t) j * (K + 1)];
      if (d * d < pmin) pmin = d * d;
    }
    if (!(pmin >= tau)) {                                            // numerisch singulaer (31.1; Hinweis, 231)
      if (flach != nullptr) ++*flach;
      continue;
    }
    double d;
    if (pmin < IND_TURB_PIVOT_MIN) {                                               // fast kollinear: QR (seit 1.6.6)
      for (int j = 0; j < k; ++j) rt[(std::size_t) j] = rv(j, t);
      d = ind_turb_qr(r.data() + (std::size_t) a, R, k, n, rt.data(), qE, qw);
      if (!std::isfinite(d)) continue;
    } else {
      for (int j = 0; j < k; ++j) z[(std::size_t) j] = (rv(j, t) - mu[(std::size_t) j]) / D[(std::size_t) j];
      if (sl_trisolve(&cx, k, 1, (int64_t) U.size(), U.data(), 1, 1, (int64_t) z.size(), z.data()) != SL_OK) continue;
      slc_sum q = 0.0;
      for (int j = 0; j < k; ++j) q += z[(std::size_t) j] * z[(std::size_t) j];
      d = (dn - 1.0) * q;
    }
    if (per_asset) d /= (double) k;
    out[t + 1] = d;
  }
}

// Familienkern auf einem Abschnitt (Verteilstelle in slk_ind_core.h); false: Familie nicht hier. flach zaehlt
// die Zeilen ohne Schwankung (nullptr: nicht zaehlen)
static bool ind_persist_abschnitt(const ind_meth* M, const double* p, const double* x, int64_t len, int k,
                                  double* out, int64_t* flach) {
  switch (M->fam) {
  case IND_FAM_PERSISTENCE: ind_persistence(M, p, x, len, out, flach); return true;
  case IND_FAM_VARIANCE_RATIO:
    ind_variance_ratio(M->method, x, len, (int64_t) p[IND_VARIANCE_RATIO_P_N], (int64_t) p[IND_VARIANCE_RATIO_P_Q], out,
                       flach);
    return true;
  case IND_FAM_TURBULENCE:
    ind_turbulence(x, len, k, (int64_t) p[IND_TURBULENCE_P_N], p[IND_TURBULENCE_P_PER_ASSET] == 1, out, flach);
    return true;
  default: return false;
  }
}

}  // namespace ind
}  // namespace simlev

#endif
