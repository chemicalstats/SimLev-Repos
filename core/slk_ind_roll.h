// core/slk_ind_roll.h -- Familie Fenster der Indikatorbibliothek (seit 1.6.6): gleitende Fenster auf
// einem lückenlosen Abschnitt (nur endliche Werte, nur Handelstage; Treiber in slk_ind_core.h).
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA, eingebunden nur von core/slk_ind_core.h (Kopien wie alle geteilten
// Kerne, core/sync.py). Bestand wird gerufen, nicht verlegt (Prüfplan 13): roll_mean_core (Neumaier-Summe
// mit Neuaufbau alle 4096 Schritte, sl_roll_mean), roll_max_core (monotone Schlange, O(m)) und roll_cov_core (zwei
// Durchgänge je Fenster mit Korrekturterm) aus core/slk_gfe_research.h; deren Bits bleiben unverändert.
//
//   ind_roll_mean   Mittel der letzten n Werte (indicator_rolling stat = "mean", indicator_ma method = "sma"); seit 1.6.6
//                   ind_roll_sum / n (bis 1.6.5 roll_mean_core, gleiche Bits auf endlichen Abschnitten)
//   ind_roll_max    Maximum der letzten n Werte; Gleichstand und -0/+0 wie R max() (roll_max_core zero = 0,
//                   Sonderfallliste A11)
//   ind_roll_var    Varianz der letzten n Werte: Population aus roll_cov_core, Stichprobe = Population * (n / (n - 1));
//                   ein Rundungsrest unter 0 wird 0 (eine Varianz ist nie negativ)
//
// Seit 1.6.6 (#5; Sonderfallliste 3.1, 3.5):
//   ind_roll_sum    Summe der letzten n Werte, Neumaier-Summe mit Neuaufbau alle 4096 Schritte (gleicher Ablauf wie
//                   sl_roll_mean: mean = sum / n Bit für Bit)
//   ind_roll_min    Minimum über roll_max_core(-x) (Gleichstand und -0/+0 wie R min(), erstes Auftreten)
//   ind_roll_range  max - min
//   ind_roll_sd     Wurzel aus ind_roll_var (sd = sqrt(var) Bit für Bit)
//   ind_roll_zscore (x - mean) / sd mit mean aus ind_roll_mean und sd aus ind_roll_sd (also gleich der Rechnung aus den
//                   beiden Statistiken); sd = 0: 0 (Sonderfallliste 1.2)
//   ind_wilder_sum  Wilder: s = Summe der ersten n Werte (wie ind_roll_sum), danach s_t = (s - s / n) + x_t
//                   (Summenform, Sonderfallliste 1.5)
//   ind_cumulative  laufende Summe, Mittel, Minimum, Maximum über alle bisherigen endlichen Werte (cumulative = TRUE,
// P1, Sonderfallliste 1.6): Zustand über nicht endliche Werte hinweg, Zeile dort NA; NA,
//                   solange weniger als n endliche Werte gesehen sind (wie TTR)
//   ind_wma         gewichtetes Mittel sum_{j=1..n} j x_{t-n+j} / (n (n + 1) / 2), direkt je Fenster
//   ind_alma        Arnaud Legoux: m = floor(offset (n - 1)), s = n / sigma, g_j = exp(-(j - m)^2 / (2 s^2)),
//                   sum_j g_j x_{t-n+1+j} / sum_j g_j (Legoux & Kouzis-Loukas 2009; Gewichte im Kern)
//
// Ausgabe: NA in den ersten n - 1 Zeilen des Abschnitts (Anlauf); ist der Abschnitt kürzer als n, nur NA
// (Sonderfallliste A2, A3).
#ifndef SLK_IND_ROLL_H
#define SLK_IND_ROLL_H
#include "slk_ind_grund.h"


/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto IND_ROLL_NEUAUFBAU = 4096;
static constexpr auto IND_ROLL_NEUAUFBAU_REST = 4095;
static constexpr auto IND_SKALA_EXP = 500;   /* Skalierung der Wilder-Mittel: Schwelle 2^-500, Faktor 2^500 */

namespace simlev {
namespace ind {

static inline void ind_fill_na(double* out, int64_t len) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
}

// Maximum über roll_max_core (Bestand; am Anfang verkürzte Fenster werden zu NA)
static void ind_roll_max(const double* x, int64_t len, int64_t n, double* out) {
  if (n > len) { ind_fill_na(out, len); return; }
  if (simlev::roll_max_core(len, x, n, 0, out) != 0) SIMLEV_FAIL("interner Fehler: indicator_rolling: roll_max_core");
  for (int64_t i = 0; i < n - 1; ++i) out[i] = SIMLEV_NA;
}

// Varianz über roll_cov_core(x, x, n) (Bestand, Population); sample: mal n / (n - 1)
static void ind_roll_var(const double* x, int64_t len, int64_t n, bool sample, double* out) {
  if (n > len || n > INT_MAX) { ind_fill_na(out, len); return; }   // Fensterlaenge als int an roll_cov_core
  auto r = simlev::roll_cov_core(SIMLEV_IND_VIEW(x, len), SIMLEV_IND_VIEW(x, len), (int) n);
  const double* p = SIMLEV_IND_PTR(r);
  const double f = (double) n / (double) (n - 1);
  for (int64_t i = 0; i < len; ++i) {
    if (i < n - 1) { out[i] = SIMLEV_NA; continue; }
    const double v = p[i] < 0 ? 0.0 : p[i];   // Rundungsrest unter 0 (fast konstantes Fenster): 0
    out[i] = sample ? v * f : v;
  }
}

// ---------------------------------------------------------------------------
// Seit 1.6.6
// ---------------------------------------------------------------------------

// Neumaier-Schritt der Summenregel (slc_acc_add, core/slk_gnu_la.h) auf getrennter Summe und Korrektur
static inline void ind_neumaier(double& sum, double& comp, double v) {
  slc_acc a{sum, comp};
  slc_acc_add(&a, v);
  sum = a.s; comp = a.c;
}

// Wert der Summe aus Summe und Korrektur nach der Summenregel (slc_acc_val: nicht endlich -> einfache Summe)
static inline double ind_acc_val(double sum, double comp) {
  const slc_acc a{sum, comp};
  return slc_acc_val(&a);
}

// Seit 1.6.6: gemeinsame Skalierung von Wilder-Mitteln bzw. -Summen, deren Quotient
// zählt (RSI wilder, ADX). Ohne Kursänderung schrumpfen alle je Zeile um den Faktor 1 - 1/n und unterliefen bis 1.6.5
// (n = 2 nach rund 1075 Zeilen, n = 14 nach rund 9800): der Quotient sprang (RSI auf 100, dann 50). Fallen alle unter
// 2^-500, werden sie mit 2^500 malgenommen (e zählt die Stufen); Eingaben 0 lassen den Quotienten dann bitgleich, die
// nächste Eingabe ungleich 0 hebt die Skalierung vorher auf. Bis zum Unterlauf bitgleich.
struct ind_skala {
  int e = 0;
  // vor dem Schritt: Eingaben ungleich 0 -> Skalierung aufheben (Werte unter 2^-500 sind gegen die Eingabe ohne Gewicht)
  void vor(bool eingabe, double* y, int k) {
    if (e == 0 || !eingabe) return;
    for (int j = 0; j < k; ++j) y[j] = std::ldexp(y[j], -e);
    e = 0;
  }
  // nach dem Schritt: alle unter 2^-500 (und nicht alle 0) -> mal 2^500
  void nach(double* y, int k) {
    const double klein = std::ldexp(1.0, -IND_SKALA_EXP);
    bool alle = true, null = true;
    for (int j = 0; j < k; ++j) { alle = alle && y[j] < klein; null = null && y[j] == 0; }
    if (!alle || null) return;
    for (int j = 0; j < k; ++j) y[j] = std::ldexp(y[j], IND_SKALA_EXP);
    e += IND_SKALA_EXP;
  }
};

// Summe der letzten n Werte: Ablauf wie sl_roll_mean (Neuaufbau, wenn (i - n) % 4096 == 4095), Ausgabe nach der Summenregel.
// Seit 1.6.6: Fenster ohne Wert ungleich 0 genau 0, Summen dort neu bei 0 (wie der
// Zähler des Cutler-RSI; bis dahin blieb ein Rundungsrest bis 3e-24); nicht endliche Summe (Überlauf nahe 1e308) wird
// aus dem Fenster neu aufgebaut (bis dahin NA bis zum nächsten Neuaufbau, bis zu 4095 Zeilen). Sonst bitgleich.
static void ind_roll_sum(const double* x, int64_t len, int64_t n, double* out) {
  if (n > len) { ind_fill_na(out, len); return; }
  double s = 0.0, c = 0.0;
  int64_t nz = 0;                                  // Werte ungleich 0 im Fenster
  for (int64_t k = 0; k < n; ++k) { ind_neumaier(s, c, x[k]); nz += x[k] != 0; }
  for (int64_t i = 0; i < n - 1; ++i) out[i] = SIMLEV_NA;
  if (nz == 0) { s = 0.0; c = 0.0; }
  out[n - 1] = ind_acc_val(s, c);
  for (int64_t i = n; i < len; ++i) {
    nz += (x[i] != 0) - (x[i - n] != 0);
    if (nz == 0) {
      s = 0.0; c = 0.0;
    } else if ((i - n) % IND_ROLL_NEUAUFBAU == IND_ROLL_NEUAUFBAU_REST || !std::isfinite(s) || !std::isfinite(c)) {
      s = 0.0; c = 0.0;
      for (int64_t k = i - n + 1; k <= i; ++k) ind_neumaier(s, c, x[k]);
    } else {
      ind_neumaier(s, c, x[i]);
      ind_neumaier(s, c, -x[i - n]);
    }
    out[i] = ind_acc_val(s, c);
  }
}

// Mittel der letzten n Werte: Summe wie ind_roll_sum durch n. Bis 1.6.5 über roll_mean_core (sl_roll_mean, gleicher
// Ablauf: auf endlichen Abschnitten dieselben Bits); seit 1.6.6 mit den Berichtigungen von ind_roll_sum
static void ind_roll_mean(const double* x, int64_t len, int64_t n, double* out) {
  if (n > len) { ind_fill_na(out, len); return; }
  ind_roll_sum(x, len, n, out);
  const double dn = (double) n;
  for (int64_t i = n - 1; i < len; ++i) out[i] = out[i] / dn;
}

// Minimum: -max(-x) über roll_max_core (zero = 0: frühester unter gleichen Werten, wie R min mit '<')
static void ind_roll_min(const double* x, int64_t len, int64_t n, double* out) {
  if (n > len) { ind_fill_na(out, len); return; }
  std::vector<double> neg((std::size_t) len);
  for (int64_t i = 0; i < len; ++i) neg[(std::size_t) i] = -x[i];
  if (simlev::roll_max_core(len, neg.data(), n, 0, out) != 0) SIMLEV_FAIL("interner Fehler: indicator_rolling: roll_max_core");
  for (int64_t i = 0; i < len; ++i) out[i] = i < n - 1 ? SIMLEV_NA : -out[i];
}

static void ind_roll_range(const double* x, int64_t len, int64_t n, double* out) {
  if (n > len) { ind_fill_na(out, len); return; }
  std::vector<double> lo((std::size_t) len);
  ind_roll_max(x, len, n, out);
  ind_roll_min(x, len, n, lo.data());
  for (int64_t i = n - 1; i < len; ++i) out[i] = out[i] - lo[(std::size_t) i];
}

static void ind_roll_sd(const double* x, int64_t len, int64_t n, bool sample, double* out) {
  ind_roll_var(x, len, n, sample, out);
  for (int64_t i = 0; i < len; ++i) if (!std::isnan(out[i])) out[i] = std::sqrt(out[i]);
}

static void ind_roll_zscore(const double* x, int64_t len, int64_t n, bool sample, double* out) {
  if (n > len) { ind_fill_na(out, len); return; }
  std::vector<double> mu((std::size_t) len);
  ind_roll_mean(x, len, n, mu.data());
  ind_roll_sd(x, len, n, sample, out);
  for (int64_t i = n - 1; i < len; ++i) {
    const double sd = out[i];
    out[i] = sd == 0 ? 0.0 : (x[i] - mu[(std::size_t) i]) / sd;   // Sonderfallliste 1.2: x liegt auf dem Mittel
  }
}

static void ind_wilder_sum(const double* x, int64_t len, int64_t n, double* out) {
  if (n > len) { ind_fill_na(out, len); return; }
  double s = 0.0, c = 0.0;
  for (int64_t k = 0; k < n; ++k) ind_neumaier(s, c, x[k]);
  for (int64_t i = 0; i < n - 1; ++i) out[i] = SIMLEV_NA;
  double y = ind_acc_val(s, c);
  out[n - 1] = y;
  const double dn = (double) n;
  for (int64_t i = n; i < len; ++i) {
    y = (y - y / dn) + x[i];
    out[i] = y;
  }
}

// cumulative = TRUE über alle T Handelstage (laufende Größe): stat 1 sum, 2 mean, 3 min, 4 max (Kennzahlen von
// indicator_rolling); fin[t] = 0: Zeile NA, Zustand bleibt
static void ind_cumulative(int stat, const double* x, const int32_t* fin, int64_t T, int64_t n, double* out) {
  double s = 0.0, c = 0.0, h = 0.0;
  int64_t z = 0;
  for (int64_t t = 0; t < T; ++t) {
    if (!fin[t]) { out[t] = SIMLEV_NA; continue; }
    const double v = x[t];
    switch (stat) {
    case 1: case 2: ind_neumaier(s, c, v); break;
    case 3: if (z == 0 || v < h) h = v; break;     // frühester unter gleichen Werten (R min)
    default: if (z == 0 || v > h) h = v; break;    // R max
    }
    ++z;
    if (z < n) { out[t] = SIMLEV_NA; continue; }
    out[t] = stat == 1 ? ind_acc_val(s, c) : stat == 2 ? ind_acc_val(s, c) / (double) z : h;
  }
}

static void ind_wma(const double* x, int64_t len, int64_t n, double* out) {
  if (n > len) { ind_fill_na(out, len); return; }
  const double d = (double) (n * (n + 1) / 2);
  for (int64_t i = 0; i < n - 1; ++i) out[i] = SIMLEV_NA;
  ind_poll poll;
  for (int64_t i = n - 1; i < len; ++i) {
    poll(n);
    const double* w = x + (i - n + 1);
    slc_sum s = 0.0;
    for (int64_t j = 0; j < n; ++j) s += (double) (j + 1) * w[j];
    out[i] = s / d;
  }
}

static void ind_alma(const double* x, int64_t len, int64_t n, double offset, double sigma, double* out) {
  if (n > len) { ind_fill_na(out, len); return; }
  const double m = std::floor(offset * (double) (n - 1));
  const double s = (double) n / sigma;
  const double den = 2.0 * s * s;
  std::vector<double> g((std::size_t) n);
  slc_sum sg = 0.0;
  for (int64_t j = 0; j < n; ++j) {
    const double d = (double) j - m;
    g[(std::size_t) j] = sl_exp(-(d * d) / den);
    sg += g[(std::size_t) j];
  }
  for (int64_t i = 0; i < n - 1; ++i) out[i] = SIMLEV_NA;
  ind_poll poll;
  for (int64_t i = n - 1; i < len; ++i) {
    poll(n);
    const double* w = x + (i - n + 1);
    slc_sum a = 0.0;
    for (int64_t j = 0; j < n; ++j) a += g[(std::size_t) j] * w[j];
    out[i] = a / sg;
  }
}

}  // namespace ind
}  // namespace simlev

#endif
