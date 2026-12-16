// core/slk_ind_vol.h -- Familie Volatilität der Indikatorbibliothek (seit 1.6.6): Volatilität, ATR, Bänder,
// Stopps auf einem lückenlosen Abschnitt (nur endliche Werte, nur Handelstage; Treiber in slk_ind_core.h).
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA, eingebunden nur von core/slk_ind_core.h (nach slk_ind_mom.h,
// dessen Bausteine ind_ma_seg, ind_wilder_n, ind_ema_n hier genutzt werden).
//
//   volatility close: r = log1p((x_t - x_{t-1}) / x_{t-1}) (= log(x_t / x_{t-1}), genau auch für kleine Renditen), sqrt(ppy) * SD(r) über n Renditen (Stichprobe, zwei Durchgänge wie
//             indicator_rolling "sd"); ewma: v_1 = r_1^2, v_t = (1 - lambda) r_t^2 + lambda v_{t-1} (RiskMetrics 1996
//             Tab. 5.3 und Gl. 5.3, Mittel 0; Rechnung wie indicator_ma "ema" mit lambda und start = "first"),
//             sqrt(ppy) * sqrt(v); chaikin (eigene Abwandlung auf Schlusskursen): E = EMA_n(|dx|) mit
//             Start über die ersten n Änderungen, (E_t - E_{t-roc_n}) / E_{t-roc_n} (E_{t-roc_n} = 0: NA, Sonderfallliste 20.7).
//             output = "percentile": Perzentilrang (ties half, current include, 0 ... 100) der Volatilität über
//             regime_n Handelstage bzw. ohne regime_n über alle bisherigen Werte des Abschnitts (expandierend)
//   atr       tr: |dx| (True Range auf Schlusskursen, R1); atr: Wilder-Glättung von |dx| (wie
//             indicator_ma "wilder", Start Mittel der ersten n), natr: atr / x (Anteil)
//   bands     bollinger: Mitte MA_n, Band +- k SD_n (Population, Bollinger 2001); keltner: Mitte MA_n, Band +- k ATR
//             (atr_n, NULL = n); donchian: max_n, min_n, Mitte (oben + unten) / 2; envelope: Mitte MA_n, Band
//             Mitte (1 +- k). lag: Band aus den Zeilen bis t - lag (Handelstage); pctb = (x - unten) / (oben - unten)
//             (Breite 0: 0.5, Sonderfallliste 22.1); width = (oben - unten) / Mitte (Mitte <= 0: NA, 22.3);
//             seit 1.7.1 keltner im flachen Lauf (x_t = x_{t-1}): pctb = 0.5 + (x_t - Mitte) / (2 k ATR) mit
//             x_t - Mitte = -MA_n(x - x_t) (mathematisch gleich, ohne Rundungsrauschen bei abklingender ATR)
//   stop      chandelier: max_n x - k ATR_n (lange Seite, LeBeau); supertrend (Seban, Formelblatt
//             §1.11): BU = x + k ATR, BL = x - k ATR; U = BU, wenn BU < U_{t-1} oder x_{t-1} > U_{t-1}, sonst U_{t-1};
//             L = BL, wenn BL > L_{t-1} oder x_{t-1} < L_{t-1}, sonst L_{t-1}; aufwärts Stopp L, Umkehr bei x <= L;
//             abwärts Stopp U, Umkehr bei x >= U (Umkehr bei Gleichheit nur mit ATR_t > 0:
//             konstante Abschnitte behalten die Richtung); Start im ersten
//             Wert mit ungeklemmten Bändern, Richtung aus der ersten Änderung ungleich 0 bis dahin (ohne
//             Änderung aufwärts)
//
// Quellen: J.P. Morgan/Reuters (1996), RiskMetrics – Technical Document, 4. Aufl.; Wilder, J. W. (1978), New Concepts
// in Technical Trading Systems; Bollinger, J. (2001), Bollinger on Bollinger Bands; Keltner, C. W. (1960), How to Make
// Money in Commodities (moderne Form nach TTR/TA-Lib); Donchian; LeBeau, C. (Chandelier Exit, nach
// Elder 2002, sekundär); Seban, O. (Supertrend, sekundär über ta-lib.org).
// Eigene Umsetzung.
#ifndef SIMLEV_INDICATOR_VOL_H
#define SIMLEV_INDICATOR_VOL_H
#include "slk_ind_grund.h"

namespace simlev {
namespace ind {

// Perzentilrang über alle bisherigen Werte v[s0 .. t] (ties half, include; 0 ... 100)
static void ind_rang_expand(const double* v, int64_t s0, int64_t len, double* out) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
  const int64_t L = len - s0;
  if (L <= 0) return;
  ind_ordnung o;
  o.init(v + s0, L);
  for (int64_t i = 0; i < L; ++i) {
    const int64_t r = o.rk[(std::size_t) i];
    o.add(r, 1);
    const int64_t kl = o.prefix(r - 1), gl = o.prefix(r) - kl;
    out[s0 + i] = (100.0 * ((double) kl + 0.5 * (double) gl)) / (double) (i + 1);
  }
}

// ATR auf Schlusskursen (Wilder-Glättung von |dx|, Start Mittel der ersten n Änderungen) je Zeile von x; Rückgabe erster
// gültiger Index
static int64_t ind_atr_c(const double* x, int64_t len, int64_t n, double* out) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
  if (len < 2) return len;
  std::vector<double> ad((std::size_t) len);
  ad[0] = SIMLEV_NA;
  for (int64_t t = 1; t < len; ++t) ad[(std::size_t) t] = std::fabs(x[t] - x[t - 1]);
  return ind_wilder_n(ad.data(), 1, len, n, out);
}

static void ind_volatility(int method, const double* x, int64_t len, int64_t n, double lambda, int64_t roc_n,
                           bool pct, double regime_n, double ppy, double* out) {
  ind_fill_na(out, len);
  if (len < 2) return;
  std::vector<double> v((std::size_t) len, SIMLEV_NA);
  int64_t s0 = len;
  const int64_t L = len - 1;
  if (method == IND_VOLATILITY_CHAIKIN) {
    std::vector<double> ad((std::size_t) L), e((std::size_t) L);
    for (int64_t i = 0; i < L; ++i) ad[(std::size_t) i] = std::fabs(x[i + 1] - x[i]);
    const int64_t s = ind_ema_n(ad.data(), 0, L, n, e.data());
    for (int64_t i = s + roc_n; i < L; ++i) {
      const double b = e[(std::size_t) (i - roc_n)];
      if (b == 0) continue;                            // Sonderfallliste 20.7
      v[(std::size_t) (i + 1)] = (e[(std::size_t) i] - b) / b;
    }
    s0 = s + roc_n + 1;
  } else {
    std::vector<double> r((std::size_t) L), w((std::size_t) L);
    ind_ret_(L, x + 1, 1, x, 1, SL_RET_LOG1P, r.data());   // log1p((x[i + 1] - x[i]) / x[i]), genau nahe 0
    const double sp = std::sqrt(ppy);
    if (method == IND_VOLATILITY_CLOSE) {
      if (L < n) return;
      ind_roll_sd(r.data(), L, n, true, w.data());
      for (int64_t i = n - 1; i < L; ++i) v[(std::size_t) (i + 1)] = sp * w[(std::size_t) i];
      s0 = n;
    } else {
      std::vector<double> r2((std::size_t) L);
      for (int64_t i = 0; i < L; ++i) r2[(std::size_t) i] = r[(std::size_t) i] * r[(std::size_t) i];
      ind_ema_pass(r2.data(), L, 1.0 - lambda, lambda, false, 1, w.data());
      for (int64_t i = 0; i < L; ++i) v[(std::size_t) (i + 1)] = sp * std::sqrt(w[(std::size_t) i]);
      s0 = 1;
    }
  }
  if (s0 >= len) return;
  if (!pct) {
    for (int64_t t = s0; t < len; ++t) out[t] = v[(std::size_t) t];
    return;
  }
  // Perzentilrang: chaikin kann NA im Lauf haben (Nenner 0). Seit 1.6.6 je Lauf
  // endlicher Werte: eine Lücke beendet den Lauf, danach läuft der Rang neu an (wie Fenster nach NA im Paket); bis 1.6.5
  // zählte der Rang nur bis zur ersten Lücke, und war schon der erste Wert NA (flacher Anfang), blieb alles NA
  for (int64_t a = s0; a < len;) {
    if (std::isnan(v[(std::size_t) a])) { ++a; continue; }
    int64_t e = a;
    while (e < len && !std::isnan(v[(std::size_t) e])) ++e;
    if (std::isnan(regime_n)) ind_rang_expand(v.data() + a, 0, e - a, out + a);
    else {
      std::vector<double> pr((std::size_t) (e - a));
      ind_ordnung_fenster(4, v.data() + a, e - a, (int64_t) regime_n, NAN, NAN, true, true, pr.data());
      for (int64_t t = a; t < e; ++t) out[t] = pr[(std::size_t) (t - a)];
    }
    a = e;
  }
}

static void ind_atr(int method, const double* x, int64_t len, int64_t n, double* out) {
  ind_fill_na(out, len);
  if (method == IND_ATR_TR) {
    for (int64_t t = 1; t < len; ++t) out[t] = std::fabs(x[t] - x[t - 1]);
    return;
  }
  const int64_t s = ind_atr_c(x, len, n, out);
  if (method == IND_ATR_NATR)
    for (int64_t t = s; t < len; ++t) out[t] = out[t] / x[t];
}

// out: lower, middle, upper, pctb, width
static void ind_bands(int method, const double* x, int64_t len, int64_t n, double k, double atr_n, int ma, int64_t lag,
                      double* out) {
  ind_fill_na(out, 5 * len);
  if (len <= 0) return;
  std::vector<double> lo((std::size_t) len, SIMLEV_NA), mi((std::size_t) len, SIMLEV_NA),
      up((std::size_t) len, SIMLEV_NA), h((std::size_t) len);
  int64_t s = len, sm = len;                          // sm: erster Index mit Mitte
  if (method == IND_BANDS_DONCHIAN) {
    if (n <= len) {
      ind_roll_max(x, len, n, up.data());
      ind_roll_min(x, len, n, lo.data());
      for (int64_t t = n - 1; t < len; ++t) mi[(std::size_t) t] = (up[(std::size_t) t] + lo[(std::size_t) t]) / 2.0;
      s = n - 1;
    }
  } else {
    s = ind_ma_seg(ma, x, 0, len, n, NAN, mi.data());
    sm = s;
    if (method == IND_BANDS_BOLLINGER) {
      if (n <= len) ind_roll_sd(x, len, n, false, h.data());
      if (n - 1 > s) s = n - 1;
    } else if (method == IND_BANDS_KELTNER) {
      const int64_t sa = ind_atr_c(x, len, std::isnan(atr_n) ? n : (int64_t) atr_n, h.data());
      if (sa > s) s = sa;
    }
    for (int64_t t = s; t < len; ++t) {
      const double m = mi[(std::size_t) t];
      if (method == IND_BANDS_ENVELOPE) {
        up[(std::size_t) t] = m * (1.0 + k);
        lo[(std::size_t) t] = m * (1.0 - k);
      } else {
        const double w = k * h[(std::size_t) t];
        up[(std::size_t) t] = m + w;
        lo[(std::size_t) t] = m - w;
      }
    }
  }
  // seit 1.7.1 Keltner: im flachen Lauf (x_t = x_{t-1} = c) klingt die ATR geometrisch ab, x - Mitte ebenso (EMA) oder
  // ist 0 (Fenster ganz im Lauf); unten = Mitte - k ATR rundet aber auf die Stelle des Kurses, (x - unten) / Breite
  // wird Rauschen. Dort Abstand Kurs - Mitte direkt: bei ema und wilder (ein Glied, b = 1 - a) gilt im Lauf
  // c - m_q = b (c - m_{q-1}) ab dem ersten Index des Laufs mit Mitte; sonst -MA(x - c) (jedes Mittel ist
  // verschiebungstreu: MA(x - c) = MA(x) - c), gerechnet auf der verschobenen Reihe bis zum Ende des Laufs
  std::vector<double> ab;
  if (method == IND_BANDS_KELTNER && s + lag < len) {
    ab.assign((std::size_t) len, NAN);
    std::vector<double> y, my;
    const bool rek = ma == IND_MA_EMA || ma == IND_MA_WILDER;
    const double b = ma == IND_MA_EMA ? 1.0 - 2.0 / ((double) n + 1.0) : 1.0 - 1.0 / (double) n;
    for (int64_t t = 1; t < len;) {
      if (x[t] != x[t - 1]) { ++t; continue; }
      const int64_t a0 = t - 1;
      int64_t e = t;
      while (e + 1 < len && x[e + 1] == x[a0]) ++e;
      if (rek) {
        const int64_t q0 = a0 > sm ? a0 : sm;
        double d = 0.0;
        int64_t qd = -1;
        for (int64_t u = t; u <= e; ++u) {
          const int64_t q = u - lag;
          if (q < q0 || q < s) continue;
          if (qd < 0) { d = x[a0] - mi[(std::size_t) q0]; qd = q0; }
          while (qd < q) { d = b * d; ++qd; }
          ab[(std::size_t) u] = d;
        }
      } else if (e - lag >= s) {
        const int64_t m1 = e - lag + 1;
        y.resize((std::size_t) m1); my.resize((std::size_t) m1);
        for (int64_t i = 0; i < m1; ++i) y[(std::size_t) i] = x[i] - x[a0];
        (void) ind_ma_seg(ma, y.data(), 0, m1, n, NAN, my.data());
        for (int64_t u = t; u <= e; ++u)
          if (u - lag >= s) ab[(std::size_t) u] = -my[(std::size_t) (u - lag)];
      }
      t = e + 1;
    }
  }
  double* oL = out; double* oM = out + len; double* oU = out + 2 * len; double* oP = out + 3 * len;
  double* oW = out + 4 * len;
  for (int64_t t = s + lag; t < len; ++t) {
    const int64_t q = t - lag;
    const double l = lo[(std::size_t) q], m = mi[(std::size_t) q], u = up[(std::size_t) q];
    oL[t] = l; oM[t] = m; oU[t] = u;
    const double w = u - l;
    if (!ab.empty() && !std::isnan(ab[(std::size_t) t])) {
      const double w2 = 2.0 * (k * h[(std::size_t) q]);
      oP[t] = w2 == 0 ? 0.5 : 0.5 + ab[(std::size_t) t] / w2;   // 22.1
    } else {
      oP[t] = w == 0 ? 0.5 : (x[t] - l) / w;         // Sonderfallliste 22.1
    }
    if (m > 0) oW[t] = w / m;                         // 22.3
  }
}

// out: stop (chandelier) bzw. stop, direction (supertrend)
static void ind_stop(int method, const double* x, int64_t len, int64_t n, double k, double* out) {
  const int no = method == IND_STOP_SUPERTREND ? 2 : 1;
  ind_fill_na(out, no * len);
  if (len < 2) return;
  std::vector<double> a((std::size_t) len);
  const int64_t s = ind_atr_c(x, len, n, a.data());
  if (s >= len) return;
  if (method == IND_STOP_CHANDELIER) {
    std::vector<double> hi((std::size_t) len);
    ind_roll_max(x, len, n, hi.data());
    for (int64_t t = s; t < len; ++t) out[t] = hi[(std::size_t) t] - k * a[(std::size_t) t];
    return;
  }
  double* oD = out + len;
  int dir = 1;                                         // ohne Änderung bis zum Start: aufwärts
  for (int64_t t = 1; t <= s; ++t)
    if (x[t] != x[t - 1]) { dir = x[t] > x[t - 1] ? 1 : -1; break; }
  double U = 0, L = 0;
  for (int64_t t = s; t < len; ++t) {
    const double w = k * a[(std::size_t) t];
    const double bu = x[t] + w, bl = x[t] - w;
    if (t == s) { U = bu; L = bl; }
    else {
      const double xp = x[t - 1];
      U = (bu < U || xp > U) ? bu : U;
      L = (bl > L || xp < L) ? bl : L;
      // Umkehr bei Gleichheit nur mit ATR > 0 (konstante Abschnitte behalten die Richtung)
      const bool atr_pos = a[(std::size_t) t] > 0;
      if (dir == 1 && (x[t] < L || (x[t] == L && atr_pos))) dir = -1;
      else if (dir == -1 && (x[t] > U || (x[t] == U && atr_pos))) dir = 1;
    }
    out[t] = dir == 1 ? L : U;
    oD[t] = (double) dir;
  }
}

// ---------------------------------------------------------------------------
// Verteilstelle und Anlauf der Familien #20 - #23
// ---------------------------------------------------------------------------

static int ind_ma_art(double code) {   // Auswahl ma (1-basiert in der Reihenfolge sma ... median) = Kennzahl der Familie MA
  return (int) code;
}

static bool ind_vol_abschnitt(const ind_meth* M, const double* p, const double* x, int64_t len, double* out) {
  switch (M->fam) {
  case IND_FAM_VOLATILITY:
    ind_volatility(M->method, x, len, std::isnan(p[IND_VOLATILITY_P_N]) ? 0 : (int64_t) p[IND_VOLATILITY_P_N],
                   p[IND_VOLATILITY_P_LAMBDA], std::isnan(p[IND_VOLATILITY_P_ROC_N]) ? 0 : (int64_t) p[IND_VOLATILITY_P_ROC_N],
                   p[IND_VOLATILITY_P_OUTPUT] == 2, p[IND_VOLATILITY_P_REGIME_N], p[IND_VOLATILITY_P_PPY], out);
    return true;
  case IND_FAM_ATR:
    ind_atr(M->method, x, len, std::isnan(p[IND_ATR_P_N]) ? 1 : (int64_t) p[IND_ATR_P_N], out);
    return true;
  case IND_FAM_BANDS:
    ind_bands(M->method, x, len, (int64_t) p[IND_BANDS_P_N], p[IND_BANDS_P_K], p[IND_BANDS_P_ATR_N],
              std::isnan(p[IND_BANDS_P_MA]) ? IND_MA_SMA : ind_ma_art(p[IND_BANDS_P_MA]), (int64_t) p[IND_BANDS_P_LAG],
              out);
    return true;
  case IND_FAM_STOP: ind_stop(M->method, x, len, (int64_t) p[IND_STOP_P_N], p[IND_STOP_P_K], out); return true;
  default: return false;
  }
}

static int64_t ind_vol_anlauf(const ind_meth* M, const double* p) {
  switch (M->fam) {
  case IND_FAM_VOLATILITY: {
    int64_t a;
    if (M->method == IND_VOLATILITY_CLOSE) a = (int64_t) p[IND_VOLATILITY_P_N] + 1;
    else if (M->method == IND_VOLATILITY_EWMA) a = 2;
    else a = (int64_t) p[IND_VOLATILITY_P_N] + (int64_t) p[IND_VOLATILITY_P_ROC_N] + 1;
    if (p[IND_VOLATILITY_P_OUTPUT] == 2 && !std::isnan(p[IND_VOLATILITY_P_REGIME_N]))
      a += (int64_t) p[IND_VOLATILITY_P_REGIME_N] - 1;
    return a;
  }
  case IND_FAM_ATR: return M->method == IND_ATR_TR ? 2 : (int64_t) p[IND_ATR_P_N] + 1;
  case IND_FAM_BANDS: {
    const int64_t n = (int64_t) p[IND_BANDS_P_N];
    int64_t a = n;
    if (M->method != IND_BANDS_DONCHIAN) {
      a = ind_ma_anlauf(std::isnan(p[IND_BANDS_P_MA]) ? IND_MA_SMA : ind_ma_art(p[IND_BANDS_P_MA]), n, NAN);
      if (M->method == IND_BANDS_BOLLINGER) a = ind_max64(a, n);
      if (M->method == IND_BANDS_KELTNER)
        a = ind_max64(a, (std::isnan(p[IND_BANDS_P_ATR_N]) ? n : (int64_t) p[IND_BANDS_P_ATR_N]) + 1);
    }
    return a + (int64_t) p[IND_BANDS_P_LAG];
  }
  case IND_FAM_STOP: return (int64_t) p[IND_STOP_P_N] + 1;
  default: return -1;
  }
}

}  // namespace ind
}  // namespace simlev

#endif
