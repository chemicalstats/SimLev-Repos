// core/indicator_trend.h -- Familien Trend und Regime der Indikatorbibliothek (seit 1.6.6): Ichimoku, Aroon,
// ADX, Effizienzmaße und rollierende Sharpe/Sortino-Quote auf einem lückenlosen Abschnitt (nur endliche Werte, nur
// Handelstage; Treiber in indicator_core_impl.h). Alles auf Schlusskursen (Katalog §3.2: H = L = C).
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA, eingebunden nur von core/indicator_core_impl.h (Kopien wie alle geteilten
// Kerne, core/sync.py).
//
//   ind_ichimoku    (Hosoda; Formelblatt §1.12) Mittelpunkt MID_k = (max_k C + min_k C) / 2 über k Zeilen einschließlich
//                   t: tenkan = MID_tenkan, kijun = MID_kijun, senkou_a = (tenkan + kijun) / 2, senkou_b = MID_senkou;
//                   kausal ohne Vorverschiebung und ohne Chikou (Skizze #25); NA vorn k - 1 je Linie, senkou_a ab der
//                   späteren der beiden Linien. Läuft die Summe über (nur bei Beträgen nahe DBL_MAX), max/2 + min/2.
//   ind_aroon       (Chande 1995; Katalog §5.B) Fenster der letzten n + 1 Zeilen; up = 100 (n - d_hoch) / n, down =
//                   100 (n - d_tief) / n mit d = Zeilen seit dem Hoch bzw. Tief, Gleichstand: jüngste Zeile
//                   (Sonderfallliste A10, 26.1; monotone Schlange, O(m)); oscillator = up - down; NA vorn n.
//   ind_adx         (Wilder 1978; Katalog §5.B, §3.3 Nr. 4) mit H = L = C: Delta = C_t - C_{t-1}, +DM = max(Delta, 0),
//                   -DM = max(-Delta, 0), TR = |Delta|; Wilder-Summen (erster Wert = Summe der ersten n Werte, danach
//                   (s - s / n) + x, ind_wilder_sum); +DI = 100 W(+DM) / W(TR), -DI = 100 W(-DM) / W(TR),
//                   DX = 100 |W(+DM) - W(-DM)| / (W(+DM) + W(-DM)) (= 100 |+DI - -DI| / (+DI + -DI), ohne die
//                   Rundung der DI); ADX: erster Wert = Mittel der ersten n DX (sl_r_mean), danach
//                   (ADX (n - 1) + DX) / n. Ohne Bewegung (W(TR) = 0): +DI = -DI = 50, DX = 0 (Sonderfallliste 27.1).
//                   NA vorn n (DI, DX) bzw. 2 n - 1 (ADX). Auf Schlusskursen ist +DI = RSI nach Wilder.
//   ind_efficiency  über n + 1 Kurse C_{t-n} … C_t: S = Summe der n Beträge |Delta| (Neumaier-Summe,
//                   ind_roll_sum), R = max - min der n + 1 Kurse, D = |C_t - C_{t-n}|.
//                     kaufman (Efficiency Ratio, Kaufman 1995) ER = D / S
//                     white   (Vertical Horizontal Filter, White 1991) VHF = R / S
//                     dreiss  (Choppiness Index, Dreiss) CHOP = 100 log10(S / R) / log10(n)
//                   Flaches Fenster (R = 0): NA. Die Ungleichungen ER <= VHF <= 1 und
//                   0 <= CHOP <= 100 gelten mathematisch (Katalog §3.3 Nr. 2, 3); gegen Rundungsreste der Summe S
//                   werden ER und VHF auf höchstens 1 und S / R auf [1, n] begrenzt. NA vorn n.
//   ind_sharpe      (Sharpe 1966; Sortino & Price 1994; Katalog §5.F, Formeln wie result_analysis) über die n
//                   letzten Renditen r = C_t / C_{t-1} - 1 (n + 1 Kurse), Überschuss e = r - rf_p mit
//                   rf_p = expm1(log1p(rf) / ppy) (rf p. a. als Anteil, geometrisch); sharpe = (mean(e) ppy) /
//                   (sd(e) sqrt(ppy)) mit sd als Stichprobe (sl_r_var); eine Streuung im Rundungsrauschen
//                   (sd <= 16 sqrt(n) eps (1 + max|e|), wie evaluate_core_impl.h) gilt als 0
//                   und ergibt NA; sortino = (mean(e) ppy) / (sqrt(mean(min(e, 0)^2)) sqrt(ppy)), ohne negatives e NA
//                   (Sonderfallliste 33.1, 33.2). NA vorn n. Die Zahl der Zeilen ohne Schwankung geht an den Treiber
//                   (Hinweis der Hüllen).
//
// Quellen (Belege nach papers/indikatoren_quellen.md, meist sekundär): Hosoda, G. (1969), Ichimoku Kinko Hyo; Chande,
// T. S. (1995), Aroon (Jahr nach TTR, Zeitschrift nicht belegt); Wilder, J. W. (1978), New Concepts in Technical Trading
// Systems; Kaufman, P. J. (1995), Smarter Trading; White, A. (1991), Vertical Horizontal Filter, Futures, August 1991;
// Dreiss, E. W., Choppiness Index, in Burke, G. (1993), Futures, Oktober 1993; Sharpe, W. F. (1966), The Journal of
// Business 39(S1); Sortino, F. A., Price, L. N. (1994), The Journal of Investing 3(3) (Formeln wie result_analysis);
// Katalog p165 IND §3.2, §3.3, §5.B, §5.E, §5.F; Formelblatt p166/I0 §1.12; Sonderfallliste p166/I0 §3.25–§3.28,
// §3.33. Eigene Umsetzung.
#ifndef SIMLEV_INDICATOR_TREND_H
#define SIMLEV_INDICATOR_TREND_H

namespace simlev {
namespace ind {

// Mittelpunkt zweier Werte: (a + b) / 2; bei Überlauf der Summe a / 2 + b / 2 (gleiche Bits ohne Über- oder
// Unterlauf, Formelblatt §1.12 Numerik)
static inline double ind_mitte(double a, double b) {
  const double s = a + b;
  return std::isfinite(s) ? s / 2.0 : a / 2.0 + b / 2.0;
}

// Mittelpunkt der letzten k Werte (NA vorn k - 1)
static void ind_mid_fenster(const double* x, int64_t len, int64_t k, double* out) {
  if (k > len) { ind_fill_na(out, len); return; }
  std::vector<double> lo((std::size_t) len);
  ind_roll_max(x, len, k, out);
  ind_roll_min(x, len, k, lo.data());
  for (int64_t i = k - 1; i < len; ++i) out[i] = ind_mitte(out[i], lo[(std::size_t) i]);
}

// out: len x 4 (tenkan, kijun, senkou_a, senkou_b)
static void ind_ichimoku(const double* x, int64_t len, int64_t tenkan, int64_t kijun, int64_t senkou, double* out) {
  double* t = out;
  double* k = out + len;
  double* a = out + 2 * len;
  double* b = out + 3 * len;
  ind_mid_fenster(x, len, tenkan, t);
  ind_mid_fenster(x, len, kijun, k);
  ind_mid_fenster(x, len, senkou, b);
  const int64_t s = (tenkan > kijun ? tenkan : kijun) - 1;
  for (int64_t i = 0; i < len; ++i) a[i] = i < s ? SIMLEV_NA : ind_mitte(t[i], k[i]);
}

// Aroon: out len x 3 (up, down, oscillator); Fenster n + 1 Zeilen, jüngste Zeile bei Gleichstand
static void ind_aroon(const double* x, int64_t len, int64_t n, double* out) {
  double* up = out;
  double* dn = out + len;
  double* osc = out + 2 * len;
  ind_fill_na(out, 3 * len);
  if (n + 1 > len) return;
  std::vector<int64_t> qh((std::size_t) len), ql((std::size_t) len);   // Schlangen als Ringpuffer ohne Umlauf
  int64_t hh = 0, ht = 0, lh = 0, lt = 0;                              // Kopf, Ende (exklusiv)
  const double dn_ = (double) n;
  for (int64_t i = 0; i < len; ++i) {
    while (ht > hh && x[qh[(std::size_t) (ht - 1)]] <= x[i]) --ht;     // gleich: die jüngere Zeile bleibt
    qh[(std::size_t) ht++] = i;
    while (lt > lh && x[ql[(std::size_t) (lt - 1)]] >= x[i]) --lt;
    ql[(std::size_t) lt++] = i;
    while (qh[(std::size_t) hh] < i - n) ++hh;
    while (ql[(std::size_t) lh] < i - n) ++lh;
    if (i < n) continue;
    const double a = 100.0 * (double) (n - (i - qh[(std::size_t) hh])) / dn_;
    const double b = 100.0 * (double) (n - (i - ql[(std::size_t) lh])) / dn_;
    up[i] = a;
    dn[i] = b;
    osc[i] = a - b;
  }
}

// ADX: out len x 4 (plus_di, minus_di, dx, adx)
static void ind_adx(const double* x, int64_t len, int64_t n, double* out) {
  double* pdi = out;
  double* mdi = out + len;
  double* dx = out + 2 * len;
  double* adx = out + 3 * len;
  ind_fill_na(out, 4 * len);
  if (n + 1 > len) return;
  const int64_t L = len - 1;                       // Änderungen: Index i gehört zur Zeile i + 1
  std::vector<double> P((std::size_t) L), M((std::size_t) L), T((std::size_t) L);
  for (int64_t i = 0; i < L; ++i) {
    const double d = x[i + 1] - x[i];
    P[(std::size_t) i] = d > 0 ? d : 0.0;
    M[(std::size_t) i] = d < 0 ? -d : 0.0;
    T[(std::size_t) i] = std::fabs(d);
  }
  std::vector<double> WP((std::size_t) L), WM((std::size_t) L), WT((std::size_t) L);
  {
    // Wilder-Summen wie ind_wilder_sum je Reihe, seit 1.6.6 gemeinsam skaliert (ind_skala): nach langer
    // Zeit ohne Kursänderung unterliefen sie bis 1.6.5, +DI, -DI und DX sprangen
    double y[3] = {0.0, 0.0, 0.0}, c[3] = {0.0, 0.0, 0.0};
    const double* src[3] = {P.data(), M.data(), T.data()};
    double* dst[3] = {WP.data(), WM.data(), WT.data()};
    for (int j = 0; j < 3; ++j) {
      for (int64_t k = 0; k < n; ++k) ind_neumaier(y[j], c[j], src[j][k]);
      for (int64_t i = 0; i < n - 1; ++i) dst[j][i] = SIMLEV_NA;
      y[j] = y[j] + c[j];
      dst[j][n - 1] = y[j];
    }
    const double dn = (double) n;
    ind_skala sk;
    for (int64_t i = n; i < L; ++i) {
      sk.vor(T[(std::size_t) i] != 0, y, 3);
      for (int j = 0; j < 3; ++j) y[j] = (y[j] - y[j] / dn) + src[j][i];
      sk.nach(y, 3);
      for (int j = 0; j < 3; ++j) dst[j][i] = y[j];
    }
  }
  for (int64_t i = n - 1; i < L; ++i) {
    const double wp = WP[(std::size_t) i], wm = WM[(std::size_t) i], wt = WT[(std::size_t) i];
    const int64_t r = i + 1;
    if (wt > 0) {
      pdi[r] = 100.0 * wp / wt;
      mdi[r] = 100.0 * wm / wt;
      const double s = wp + wm;
      dx[r] = s > 0 ? 100.0 * std::fabs(wp - wm) / s : 0.0;
    } else {                                        // keine Bewegung (Sonderfallliste 27.1)
      pdi[r] = 50.0;
      mdi[r] = 50.0;
      dx[r] = 0.0;
    }
  }
  // ADX ab Zeile 2 n - 1: Mittel der ersten n DX (Zeilen n … 2 n - 1), danach (ADX (n - 1) + DX) / n
  const int64_t a0 = 2 * n - 1;
  if (a0 >= len) return;
  double a = sl_r_mean(n, dx + n);
  adx[a0] = a;
  const double dn_ = (double) n, dn1 = (double) (n - 1);
  for (int64_t r = a0 + 1; r < len; ++r) {
    a = (a * dn1 + dx[r]) / dn_;
    adx[r] = a;
  }
}

// Effizienzmaße: method 1 dreiss, 2 kaufman, 3 white (Kennzahlen von indicator_efficiency)
static void ind_efficiency(int method, const double* x, int64_t len, int64_t n, double* out) {
  ind_fill_na(out, len);
  if (n + 1 > len) return;
  const int64_t L = len - 1;
  std::vector<double> a((std::size_t) L), S((std::size_t) L), hi((std::size_t) len), lo((std::size_t) len);
  for (int64_t i = 0; i < L; ++i) a[(std::size_t) i] = std::fabs(x[i + 1] - x[i]);
  ind_roll_sum(a.data(), L, n, S.data());        // S[i]: Änderungen bis Zeile i + 1
  ind_roll_max(x, len, n + 1, hi.data());
  ind_roll_min(x, len, n + 1, lo.data());
  const double ln = std::log10((double) n);
  const double dn_ = (double) n;
  for (int64_t t = n; t < len; ++t) {
    const double R = hi[(std::size_t) t] - lo[(std::size_t) t];
    const double s = S[(std::size_t) (t - 1)];
    if (!(R > 0) || !(s > 0)) continue;           // flaches Fenster: NA
    double v;
    if (method == 1) {
      double q = s / R;
      if (q < 1.0) q = 1.0;
      if (q > dn_) q = dn_;
      v = 100.0 * std::log10(q) / ln;
    } else if (method == 2) {
      v = std::fabs(x[t] - x[t - n]) / s;
      if (v > 1.0) v = 1.0;
    } else {
      v = R / s;
      if (v > 1.0) v = 1.0;
    }
    out[t] = v;
  }
}

// Sharpe (method 1) bzw. Sortino (2) über n Renditen; flach: Zahl der Zeilen ohne Schwankung (bzw. ohne negative
// Überschussrendite), Zeile NA
static void ind_sharpe(int method, const double* x, int64_t len, int64_t n, double rf, double ppy, double* out,
                       int64_t* flach) {
  ind_fill_na(out, len);
  if (n + 1 > len) return;
  const double rfp = std::expm1(std::log1p(rf) / ppy);
  const double sp = std::sqrt(ppy);
  std::vector<double> e((std::size_t) (len - 1)), w((std::size_t) n);
  for (int64_t i = 1; i < len; ++i) e[(std::size_t) (i - 1)] = (x[i] / x[i - 1] - 1.0) - rfp;
  const double schwelle = 16.0 * std::sqrt((double) n) * 2.220446049250313e-16;
  for (int64_t t = n; t < len; ++t) {
    const double* f = e.data() + (t - n);         // Renditen der Zeilen t - n + 1 … t
    bool ok = true;
    for (int64_t j = 0; j < n && ok; ++j) ok = std::isfinite(f[j]);
    if (!ok) continue;                             // nur bei Überlauf (Kurse > 0 prüfen die Hüllen)
    const double mu = sl_r_mean(n, f);
    if (method == 1) {
      double sd = std::sqrt(sl_r_var(n, f));
      double mx = 0.0;
      for (int64_t j = 0; j < n; ++j) { const double v = std::fabs(f[j]); if (v > mx) mx = v; }
      if (!(sd > schwelle * (1.0 + mx))) { ++*flach; continue; }
      out[t] = (mu * ppy) / (sd * sp);
    } else {
      int64_t neg = 0;
      for (int64_t j = 0; j < n; ++j) {
        const double v = f[j] < 0 ? f[j] : 0.0;
        neg += f[j] < 0;
        w[(std::size_t) j] = v * v;
      }
      if (neg == 0) { ++*flach; continue; }
      const double down = std::sqrt(sl_r_mean(n, w.data()));
      if (!(down > 0)) { ++*flach; continue; }
      out[t] = (mu * ppy) / (down * sp);
    }
  }
}

}  // namespace ind
}  // namespace simlev

#endif
