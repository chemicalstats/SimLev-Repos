// core/indicator_rec.h -- Familie Rekursion der Indikatorbibliothek (seit 1.6.6): exponentielle Glättung auf
// einem lückenlosen Abschnitt (nur endliche Werte, nur Handelstage; Treiber in indicator_core_impl.h).
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA, eingebunden nur von core/indicator_core_impl.h.
//
//   ind_ema_pass   y_t = (a * x_t) + (b * y_{t-1}); Start "sma": y_{n-1} = Mittel der ersten n Werte (sl_r_mean, wie R
//                  mean, long double mit Korrektur), NA davor; Start "first": y_0 = x_0. Rechenfolge wie signal_ema
//                  (stats::filter rekursiv auf a * x mit Koeffizient b = 1 - a; Katalog §5.A).
//
// Gewichte (a, b) je Methode, im Kern gerechnet (Skizze §2.8):
//   ema mit n        a = 2 / (n + 1), b = 1 - a                       (wie signal_ema)
//   ema mit lambda   b = lambda, a = 1 - lambda                       (RiskMetrics 1996, λ als Gewicht des Vorwerts)
//   wilder           b = 1 - 1 / n, a = 1 - b                          (Wilder 1978: a = 1/n; über λ = 1 - 1/n gerechnet,
//                                                                     damit ma(wilder, n) = ma(ema, lambda = 1 - 1/n)
//                                                                     Bit für Bit gilt, Skizze §1.2; a weicht von 1/n
//                                                                     höchstens um die Rundung von 1 - 1/n ab)
//
// Seit 1.6.6 (Skizze §1 #5; Katalog §5.A; Formelblatt §1.25, §1.26; Sonderfallliste 3.5):
//   ind_ema_kette  k verkettete EMAs mit a = 2 / (n + 1); jede Stufe startet über die ersten n gültigen Werte ihrer
//                  Eingabe (start "sma", NA vorn k (n - 1)) bzw. mit ihrem ersten gültigen Wert (start "first")
//   dema           2 E1 - E2 (Mulloy 1994), gerechnet als tillson_gd mit v = 1: (1 + 1) E1 - 1 E2 (Bit für Bit gleich)
//   tema           (3 E1 - 3 E2) + E3 (Mulloy 1994)
//   tillson_gd     (1 + v) E1 - v E2 (Tillson 1998)
//   tillson        Koeffizientenform mit sechs EMAs (Tillson 1998, Anhang I; Formelblatt §1.25): v2 = v v, v3 = v2 v,
//                  c1 = -v3, c2 = 3 v2 + 3 v3, c3 = -6 v2 - 3 v - 3 v3, c4 = 1 + 3 v + v3 + 3 v2,
//                  T3 = ((c1 e6 + c2 e5) + c3 e4) + c4 e3
//                  n = 1: tillson_gd und tillson liefern x unverändert (Sonderfallliste 5.6; wie TA-Lib T3)
//   hma            WMA(2 WMA(x, floor(n / 2)) - WMA(x, n), floor(sqrt(n))) (Hull 2005; Abschneiden wie Hull)
//   zlema          integer_lag (Standard): L = floor((n - 1) / 2), d_t = 2 x_t - x_{t-L}, EMA_n(d) mit Start über d
//                  (Formelblatt §1.26 Form a); fractional_lag: Verzögerung l = (n + 1) / 2 (genau), x_{t-l} linear
//                  zwischen den Nachbarzeilen (w1 x[loc] + wt x[loc + 1], loc = floor(t - l), wt = l mod 1,
//                  w1 = 1 - wt), Start y_{n-1} = Mittel der ersten n Kurse, danach EMA wie oben (Form b, TTR ZLEMA;
//                  TTR rechnet l = 1 / ratio in Gleitkomma)
//
// Quellen: Wilder, J. W. (1978), New Concepts in Technical Trading Systems; J.P. Morgan/Reuters (1996), RiskMetrics –
// Technical Document, 4. Aufl., Tab. 5.1 und Gl. 5.3; Mulloy, P. G. (1994), Smoothing Data with Faster Moving
// Averages, TASC 12(1); Tillson, T. (1998), Better Moving Averages (Smoothing Techniques for More Accurate Signals, TASC
// 16(1)); Hull, A. (2005), Hull Moving Average; Katalog p165 IND §5.A; Formelblatt p166/I0 §1.25, §1.26. Eigene
// Umsetzung.
#ifndef SIMLEV_INDICATOR_REC_H
#define SIMLEV_INDICATOR_REC_H

namespace simlev {
namespace ind {

// start_sma: true = Mittel der ersten n Werte (NA vorn n - 1), false = erster Wert (n ohne Bedeutung)
static void ind_ema_pass(const double* x, int64_t len, double a, double b, bool start_sma, int64_t n, double* out) {
  if (len <= 0) return;
  int64_t s;
  if (start_sma) {
    if (n > len) { for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA; return; }
    for (int64_t i = 0; i < n - 1; ++i) out[i] = SIMLEV_NA;
    out[n - 1] = sl_r_mean(n, x);
    s = n;
  } else {
    out[0] = x[0];
    s = 1;
  }
  double y = out[s - 1];
  for (int64_t t = s; t < len; ++t) {
    const double ax = a * x[t], by = b * y;
    y = ax + by;
    out[t] = y;
  }
}

// ---------------------------------------------------------------------------
// Seit 1.6.6
// ---------------------------------------------------------------------------

// Eine Stufe der Kette: Eingabe x (len Werte, gültig ab s0), Ausgabe e (len Werte, davor NA); Rückgabe erster gültiger
// Index von e (len, wenn keiner)
static int64_t ind_ema_stufe(const double* x, int64_t s0, int64_t len, double a, double b, bool sma, int64_t n,
                             double* e) {
  for (int64_t i = 0; i < s0 && i < len; ++i) e[i] = SIMLEV_NA;
  if (s0 >= len) return len;
  ind_ema_pass(x + s0, len - s0, a, b, sma, sma ? n : 1, e + s0);
  const int64_t s1 = s0 + (sma ? n - 1 : 0);
  return s1 < len ? s1 : len;
}

// Kette aus k EMAs (n, Start); E[(j - 1) len ...] = Stufe j; Rückgabe erster gültiger Index der letzten Stufe
static int64_t ind_ema_kette(const double* x, int64_t len, int64_t n, bool sma, int k, std::vector<double>& E) {
  const double a = 2.0 / ((double) n + 1.0), b = 1.0 - a;
  E.assign((std::size_t) (len * k), SIMLEV_NA);
  int64_t s = 0;
  const double* in = x;
  for (int j = 0; j < k; ++j) {
    double* e = E.data() + (int64_t) j * len;
    s = ind_ema_stufe(in, s, len, a, b, sma, n, e);
    in = e;
  }
  return s;
}

// method: IND_MA_DEMA, IND_MA_TEMA, IND_MA_TILLSON_GD, IND_MA_TILLSON (v nur für die beiden letzten)
static void ind_ma_kette(int method, const double* x, int64_t len, int64_t n, bool sma, double v, double* out) {
  ind_fill_na(out, len);
  if (len <= 0) return;
  if (n == 1 && (method == IND_MA_TILLSON_GD || method == IND_MA_TILLSON)) {   // Sonderfallliste 5.6
    for (int64_t i = 0; i < len; ++i) out[i] = x[i];
    return;
  }
  if (method == IND_MA_DEMA) { method = IND_MA_TILLSON_GD; v = 1.0; }
  const int k = method == IND_MA_TILLSON_GD ? 2 : method == IND_MA_TEMA ? 3 : 6;
  std::vector<double> E;
  const int64_t s = ind_ema_kette(x, len, n, sma, k, E);
  const double* e1 = E.data();
  const double* e2 = E.data() + len;
  const double* e3 = k >= 3 ? E.data() + 2 * len : nullptr;
  if (method == IND_MA_TILLSON_GD) {
    const double v1 = 1.0 + v;
    for (int64_t i = s; i < len; ++i) out[i] = v1 * e1[i] - v * e2[i];
  } else if (method == IND_MA_TEMA) {
    for (int64_t i = s; i < len; ++i) out[i] = (3.0 * e1[i] - 3.0 * e2[i]) + e3[i];
  } else {
    const double v2 = v * v, v3 = v2 * v;
    const double c1 = -v3, c2 = 3.0 * v2 + 3.0 * v3, c3 = -6.0 * v2 - 3.0 * v - 3.0 * v3,
                 c4 = 1.0 + 3.0 * v + v3 + 3.0 * v2;
    const double* e4 = E.data() + 3 * len;
    const double* e5 = E.data() + 4 * len;
    const double* e6 = E.data() + 5 * len;
    for (int64_t i = s; i < len; ++i) out[i] = ((c1 * e6[i] + c2 * e5[i]) + c3 * e4[i]) + c4 * e3[i];
  }
}

// Hull: WMA(2 WMA(x, floor(n / 2)) - WMA(x, n), floor(sqrt(n))), n >= 2
static void ind_hma(const double* x, int64_t len, int64_t n, double* out) {
  const int64_t h = n / 2;
  const int64_t q = (int64_t) std::floor(std::sqrt((double) n));
  ind_fill_na(out, len);
  if (n - 1 + q - 1 >= len) return;
  std::vector<double> w1((std::size_t) len), w2((std::size_t) len);
  ind_wma(x, len, h, w1.data());
  ind_wma(x, len, n, w2.data());
  const int64_t s = n - 1, l2 = len - s;
  std::vector<double> d((std::size_t) l2);
  for (int64_t i = 0; i < l2; ++i) d[(std::size_t) i] = 2.0 * w1[(std::size_t) (s + i)] - w2[(std::size_t) (s + i)];
  ind_wma(d.data(), l2, q, out + s);
}

// ZLEMA (frac = false: integer_lag, true: fractional_lag; sma: Start über die ersten n Werte)
static void ind_zlema(const double* x, int64_t len, int64_t n, bool sma, bool frac, double* out) {
  ind_fill_na(out, len);
  const double a = 2.0 / ((double) n + 1.0), b = 1.0 - a;
  if (!frac) {
    const int64_t L = (n - 1) / 2;
    if (L >= len) return;
    std::vector<double> d((std::size_t) (len - L));
    for (int64_t t = L; t < len; ++t) d[(std::size_t) (t - L)] = 2.0 * x[t] - x[t - L];
    ind_ema_stufe(d.data(), 0, len - L, a, b, sma, n, out + L);
    return;
  }
  if (n > len) return;
  const double lag = ((double) n + 1.0) / 2.0;
  const double wt = std::fmod(lag, 1.0), w1 = 1.0 - wt;
  double y = sl_r_mean(n, x);
  out[n - 1] = y;
  for (int64_t t = n; t < len; ++t) {
    const int64_t loc = (int64_t) std::floor((double) t - lag);
    const double value = 2.0 * x[t] - (w1 * x[loc] + wt * x[loc + 1]);
    const double ax = a * value, by = b * y;
    y = ax + by;
    out[t] = y;
  }
}

}  // namespace ind
}  // namespace simlev

#endif
