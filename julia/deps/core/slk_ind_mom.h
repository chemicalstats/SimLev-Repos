// core/slk_ind_mom.h -- Familie Momentum der Indikatorbibliothek (seit 1.6.6): Abstand zum Mittel, MACD,
// TRIX, Änderungsrate, RSI, Stochastik, ConnorsRSI, TSI, CCI, Schaff Trend Cycle auf einem lückenlosen Abschnitt (nur
// endliche Werte, nur Handelstage; Treiber in slk_ind_core.h). Die Änderungsrate in Kalendermonaten rechnet
// über alle Handelstage mit Tagesnummern (ind_roc_kalender, eigener Weg des Treibers).
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA, eingebunden nur von core/slk_ind_core.h.
//
// Bausteine: gleitende Mittel über den Kernweg von indicator_ma (ind_ma_seg ruft parameter, regeln, abschnitt der
// Familie MA, also Bit für Bit indicator_ma), EMA-Stufen aus slk_ind_rec.h, Fenstersummen, Maximum und Minimum aus
// slk_ind_roll.h, Perzentilrang aus slk_ind_stat.h.
//
//   distance  return: (x - MA) / MA; ratio: x / MA (MA <= 0: NA, Sonderfallliste 10.2); vol: (x - MA) / sigma mit
//             sigma = EMA_{vol_n}(|dx|) (a = 2 / (vol_n + 1), Start Mittel der ersten vol_n Änderungen; Lempérière u. a.
//             2014; sigma = 0: 0, 10.3); vol_n = NULL: n
//   macd      price: M = MA_fast - MA_slow; percent: M = 100 (MA_fast - MA_slow) / MA_slow (PPO); Signal = MA_signal(M) (gleiche
//             Art ma, Start über die ersten gültigen M); hist = M - Signal (Appel 1979)
//   trix      E3 = EMA(EMA(EMA(x))) mit Start über die ersten n Werte je Stufe; TRIX = (E3_t - E3_{t-1}) / E3_{t-1} (Anteil);
//             Signal = EMA_signal(TRIX) (Hutson 1983)
//   roc       Zeilen (Handelstage): a = x_{t-skip}, b = x_{t-n}; return (a - b) / b, log log1p((a - b) / b), diff a - b,
//             sign Vorzeichen von a - b (0 bei 0, Moskowitz, Ooi, Pedersen 2012); unit = "days" zählt ebenfalls
//             Handelstage (gleiche Rechnung wie "rows"); Kalendermonate: b (und a bei skip > 0) =
//             Kurs des letzten Handelstags mit Datum am oder vor dem Ziel (wie momentum_score: gleicher Tag, auf das
//             Monatsende begrenzt)
//             seit 1.7.1 (experimentell) mit accel = k die Beschleunigung A(t) = M(t) - M(t - k) (Zeilen: M der Zeile
//             t - k; Monate: Kurse am oder vor dem Tag skip + k bzw. n + k Monate vor t), mit smooth = s danach ein
//             Mittel (sma, ema, wilder) über s Handelstage je Lauf endlicher Werte (Ardila-Alvarez, Forró, Sornette 2015)
//   rsi       wilder: U = max(dx, 0), D = max(-dx, 0), Wilder-Glättung (b = 1 - 1/n wie indicator_ma "wilder") mit Start
//             Mittel der ersten n Änderungen, RSI = 100 U / (U + D); cutler: Summen über n Änderungen; chande (CMO):
//             100 (SU - SD) / (SU + SD); ehlers: Laguerre-RSI (Ehlers 2004), Stufen im
//             Gleichgewicht gestartet, CU + CD = 0: Vorwert, ohne Vorwert NA (Zeilen ab der zweiten gezählt: Hinweis).
//             U + D = 0: 50, CMO 0 (Sonderfallliste 14.1, 14.3); seit 1.7.0 wilder ohne Kursänderung (u = d = 0):
//             Vortageswert (damit Spanne 0 der Stochastik auf dem RSI, K = 50); ehlers: Stufenabstand relativ
//             höchstens IND_RSI_RAUSCH_REL als 0; seit 1.7.1 Stufenabstände direkt fortgeschrieben (ohne Auslöschung)
//   stochastic K = 100 ((s - min_n s) / (max_n s - min_n s)), Spanne 0: 50 (15.1); percent: k = SMA_{smooth_k}(K),
//             d = SMA_{smooth_d}(k); williams: K - 100 (Definition, F2); s = x oder RSI_wilder(x, rsi_n)
//   connors   (RSI(x, n_rsi) + RSI(Serie, n_streak) + Perzentilrang(Rendite, n_rank)) / 3 (Connors Research 2012):
//             Serie +1, +2, ... bzw. -1, -2, ..., unverändert 0, Start 0; Rang über die n_rank vorherigen Renditen,
//             echt kleiner (ties "below", current "exclude")
//   tsi       100 EMA_short(EMA_long(dx)) / EMA_short(EMA_long(|dx|)), Nenner 0: 0 (17.1); Signal = EMA_signal(TSI)
//   cci       (x - SMA_n) / (c MD), MD = mittlere absolute Abweichung vom SMA im Fenster, beide zentriert um x_t
//             gerechnet (keine Ausloeschung auf hohem Kursniveau); Fenster konstant: 0 (18.1)
//   schaff    MACD = EMA_fast - EMA_slow (Start über die ersten Werte, wie alle EMAs der Bibliothek); zwei Stochastik-
//             Stufen über cycle mit Glättung PF = PF + factor (Frac - PF), Start PF = erster Frac; Spanne 0: Vorwert,
//             ohne Vorwert 0 (Schaff 2008, Sonderfallliste 19.1)
//
// Quellen: Appel, G. (1979), The Moving Average Convergence-Divergence Trading Method; Hutson, J. (1983), Good TRIX,
// TASC 1(5); Wilder, J. W. (1978), New Concepts in Technical Trading Systems; Chande, T. S. & Kroll, S. (1994), The New
// Technical Trader; Ehlers, J. F. (2004), Time Warp – Without Space Travel; Lane, G. C. (Stochastik, sekundär);
// Connors Research (2012), An Introduction to ConnorsRSI; Blau, W. (1991), True Strength Index, TASC; Lambert, D. R.
// (1980), Commodity Channel Index, Commodities; Schaff, D. (2008), Releasing the Code to the Schaff Trend Cycle;
// Lempérière, Y. u. a. (2014), Two Centuries of Trend Following, J. Investment Strategies 3(3); Moskowitz, T. J., Ooi,
// Y. H. & Pedersen, L. H. (2012), Time Series Momentum, JFE 104(2); Ardila-Alvarez, D., Forró, Z. & Sornette, D.
// (2015), The Acceleration Effect and Gamma Factor in Asset Pricing, SFI Research Paper 15-30. Eigene
// Umsetzung.
#ifndef SIMLEV_INDICATOR_MOM_H
#define SIMLEV_INDICATOR_MOM_H
#include "slk_ind_grund.h"


/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto IND_RSI_RAUSCH_REL = 1e-13;   // Laguerre-RSI: Stufenabstand relativ zur Stufe bis hier gilt als 0

namespace simlev {
namespace ind {

// Treiber (slk_ind_core.h): Kernweg der Familie MA für die Bausteine
static const ind_meth* finde(int fam, int method);
static void parameter(const ind_meth* M, const double* par, double* p);
static void regeln(const ind_meth* M, const double* roh, double* p);
static int64_t anlauf(const ind_meth* M, const double* p);
static void abschnitt(const ind_meth* M, const double* p, const double* x, int64_t len, int k, double* out,
                      int64_t* flach);

// Gleitendes Mittel der Art ma (Kennzahl der Familie MA) mit Fenster n auf x[s0 .. len - 1] (davor NA), v nur für
// tillson_gd/tillson; übrige Argumente mit ihren Standards (wie indicator_ma ohne weitere Angaben). Rückgabe: erster
// gültiger Index (len, wenn keiner)
static int64_t ind_ma_seg(int ma, const double* x, int64_t s0, int64_t len, int64_t n, double v, double* out) {
  for (int64_t i = 0; i < s0 && i < len; ++i) out[i] = SIMLEV_NA;
  if (s0 >= len) return len;
  const ind_meth* M = finde(IND_FAM_MA, ma);
  if (M == nullptr) SIMLEV_FAIL("interner Fehler: indicator: Mittel %d unbekannt", ma);
  double roh[IND_MA_NPAR], p[IND_MA_NPAR];
  for (int i = 0; i < IND_MA_NPAR; ++i) roh[i] = NAN;
  roh[IND_MA_P_N] = (double) n;
  if ((ma == IND_MA_TILLSON_GD || ma == IND_MA_TILLSON) && !std::isnan(v)) roh[IND_MA_P_V] = v;
  parameter(M, roh, p);
  regeln(M, roh, p);
  abschnitt(M, p, x + s0, len - s0, 1, out + s0, nullptr);   // Familie MA: ohne Zaehler (seit 1.6.6)
  const int64_t s = s0 + anlauf(M, p) - 1;
  return s < len ? s : len;
}

// EMA mit a = 2 / (n + 1) über x[s0 ..], Start Mittel der ersten n Werte; Rückgabe erster gültiger Index
static int64_t ind_ema_n(const double* x, int64_t s0, int64_t len, int64_t n, double* out) {
  const double a = 2.0 / ((double) n + 1.0), b = 1.0 - a;
  return ind_ema_stufe(x, s0, len, a, b, true, n, out);
}

// Wilder-Glättung (b = 1 - 1/n, a = 1 - b, wie indicator_ma "wilder") über x[s0 ..], Start Mittel der ersten n Werte
static int64_t ind_wilder_n(const double* x, int64_t s0, int64_t len, int64_t n, double* out) {
  const double b = 1.0 - 1.0 / (double) n, a = 1.0 - b;
  return ind_ema_stufe(x, s0, len, a, b, true, n, out);
}

// ---------------------------------------------------------------------------
// Abstand, MACD, TRIX
// ---------------------------------------------------------------------------

static void ind_distance(int method, const double* x, int64_t len, int64_t n, int ma, double vol_n, double v,
                         double* out) {
  ind_fill_na(out, len);
  if (len <= 0) return;
  std::vector<double> m((std::size_t) len);
  const int64_t s = ind_ma_seg(ma, x, 0, len, n, v, m.data());
  if (method != IND_DISTANCE_VOL) {
    for (int64_t t = s; t < len; ++t) {
      const double mt = m[(std::size_t) t];
      if (!(mt > 0)) continue;                          // Sonderfallliste 10.2
      out[t] = method == IND_DISTANCE_RATIO ? x[t] / mt : (x[t] - mt) / mt;   // (x - MA) / MA: genauer nahe 0
    }
    return;
  }
  const int64_t vn = std::isnan(vol_n) ? n : (int64_t) vol_n;
  if (len < 2) return;
  std::vector<double> ad((std::size_t) len), sg((std::size_t) len);
  ad[0] = SIMLEV_NA;
  for (int64_t t = 1; t < len; ++t) ad[(std::size_t) t] = std::fabs(x[t] - x[t - 1]);
  const int64_t sv = ind_ema_n(ad.data(), 1, len, vn, sg.data());
  const int64_t s0 = s > sv ? s : sv;
  for (int64_t t = s0; t < len; ++t) {
    const double sd = sg[(std::size_t) t];
    out[t] = sd == 0 ? 0.0 : (x[t] - m[(std::size_t) t]) / sd;   // Sonderfallliste 10.3
  }
}

// out: macd, signal, hist (je len)
static void ind_macd(int method, const double* x, int64_t len, int64_t fast, int64_t slow, int64_t sig, int ma,
                     double* out) {
  double* o1 = out; double* o2 = out + len; double* o3 = out + 2 * len;
  ind_fill_na(out, 3 * len);
  if (len <= 0) return;
  std::vector<double> f((std::size_t) len), s((std::size_t) len), g((std::size_t) len);
  const int64_t sf = ind_ma_seg(ma, x, 0, len, fast, NAN, f.data());
  const int64_t ss = ind_ma_seg(ma, x, 0, len, slow, NAN, s.data());
  const int64_t s0 = sf > ss ? sf : ss;
  if (s0 >= len) return;
  std::vector<double> M((std::size_t) len, SIMLEV_NA);
  for (int64_t t = s0; t < len; ++t) {
    const double ft = f[(std::size_t) t], st = s[(std::size_t) t];
    M[(std::size_t) t] = method == IND_MACD_PERCENT ? 100.0 * ((ft - st) / st) : ft - st;
    o1[t] = M[(std::size_t) t];
  }
  const int64_t s1 = ind_ma_seg(ma, M.data(), s0, len, sig, NAN, g.data());
  for (int64_t t = s1; t < len; ++t) {
    o2[t] = g[(std::size_t) t];
    o3[t] = M[(std::size_t) t] - g[(std::size_t) t];
  }
}

// out: trix, signal
static void ind_trix(const double* x, int64_t len, int64_t n, int64_t sig, double* out) {
  double* o1 = out; double* o2 = out + len;
  ind_fill_na(out, 2 * len);
  if (len <= 0) return;
  std::vector<double> E;
  const int64_t s = ind_ema_kette(x, len, n, true, 3, E);
  const double* e3 = E.data() + 2 * len;
  if (s + 1 >= len) return;
  std::vector<double> tr((std::size_t) len, SIMLEV_NA), g((std::size_t) len);
  for (int64_t t = s + 1; t < len; ++t) {
    tr[(std::size_t) t] = (e3[t] - e3[t - 1]) / e3[t - 1];
    o1[t] = tr[(std::size_t) t];
  }
  const int64_t s1 = ind_ema_n(tr.data(), s + 1, len, sig, g.data());
  for (int64_t t = s1; t < len; ++t) o2[t] = g[(std::size_t) t];
}

// ---------------------------------------------------------------------------
// Änderungsrate
// ---------------------------------------------------------------------------

// Rendite als (a - b) / b und Log-Rendite als log1p((a - b) / b): genauer als a / b - 1 bzw. log(a / b), wenn a und b
// nahe beieinander liegen (a - b ist dann exakt); Vorzeichen von a - b (b > 0)
// (beide über die gemeinsame Renditefunktion, core/slc_gre_ret.cpp)
static inline double ind_roc_wert(int method, double a, double b) {
  switch (method) {
  case IND_ROC_LOG: return ind_ret1_(SL_RET_LOG1P, a, b);
  case IND_ROC_DIFF: return a - b;
  case IND_ROC_SIGN: return (double) ((a > b) - (a < b));
  default: return ind_ret1_(SL_RET_DIFF, a, b);
  }
}

// Zeilen (Handelstage): n, skip
static void ind_roc(int method, const double* x, int64_t len, int64_t n, int64_t skip, double* out) {
  ind_fill_na(out, len);
  if (len <= n) return;
  if (method == IND_ROC_LOG || (method != IND_ROC_DIFF && method != IND_ROC_SIGN))   // Renditen als Vektor
    ind_ret_(len - n, x + n - skip, 1, x, 1, method == IND_ROC_LOG ? SL_RET_LOG1P : SL_RET_DIFF, out + n);
  else
    for (int64_t t = n; t < len; ++t) out[t] = ind_roc_wert(method, x[t - skip], x[t - n]);
}

// Seit 1.7.1 (experimentell): Mittel der Art ma (Auswahl von indicator_roc: 1 sma, 2 ema, 3 wilder) mit Fenster s über
// jeden Lauf endlicher Werte von a (je Lauf neuer Anlauf über ind_ma_seg wie die Signallinie von indicator_macd); out
// len Werte, sonst NA
static int ind_roc_ma(double code) { return code == 2 ? IND_MA_EMA : code == 3 ? IND_MA_WILDER : IND_MA_SMA; }

static void ind_roc_glatt(int ma, const double* a, int64_t len, int64_t s, double* out) {
  ind_fill_na(out, len);
  std::vector<double> g((std::size_t) (len > 0 ? len : 1));
  for (int64_t b = 0; b < len;) {
    if (!std::isfinite(a[b])) { ++b; continue; }
    int64_t e = b;
    while (e < len && std::isfinite(a[e])) ++e;
    const int64_t s1 = ind_ma_seg(ma, a, b, e, s, NAN, g.data());
    for (int64_t t = s1; t < e; ++t) out[t] = g[(std::size_t) t];
    b = e;
  }
}

// Beschleunigung in Zeilen (Handelstagen), seit 1.7.1: A(t) = M(t) - M(t - k) mit M wie ind_roc (erster Wert in Zeile
// n + k + 1); s > 0: Mittel über s Handelstage (ma wie ind_roc_glatt), sonst ungeglättet
static void ind_roc_accel(int method, const double* x, int64_t len, int64_t n, int64_t skip, int64_t k, int64_t s,
                          int ma, double* out) {
  ind_fill_na(out, len);
  if (len <= n + k) return;
  std::vector<double> m((std::size_t) len), a;
  ind_roc(method, x, len, n, skip, m.data());
  double* A = out;
  if (s > 0) { a.assign((std::size_t) len, SIMLEV_NA); A = a.data(); }
  for (int64_t t = n + k; t < len; ++t) A[t] = m[(std::size_t) t] - m[(std::size_t) (t - k)];
  if (s > 0) ind_roc_glatt(ma, a.data(), len, s, out);
}

// Zahl der Handelstage j (j < T) mit day[j] <= Ziel (day aufsteigend); Ziel aus day[i]: k Monate zuvor (gleicher Tag,
// auf das Monatsende begrenzt, wie sl_mom_back). unit = "days" zählt Handelstage und geht
// den Weg der Zeilen (ind_roc), nicht diesen.
static double ind_kal_ziel(double d, int64_t k) {
  int64_t y; int mon, mday;
  sl_r_civil_from_days((int64_t) std::floor(d), &y, &mon, &mday);
  const int64_t mo = (int64_t) (mon - 1) - k;
  const int64_t y2 = y + sl_r_fdiv(mo, 12);
  const int mo2 = (int) (mo - 12 * sl_r_fdiv(mo, 12));
  const int64_t first = sl_r_days_from_civil(y2, mo2 + 1, 1);
  const int64_t nxt = sl_r_days_from_civil(y2 + (mo2 + 1) / 12, (mo2 + 1) % 12 + 1, 1);
  const int64_t lenm = nxt - first;
  return (double) (first + (mday < lenm ? mday : lenm) - 1);
}

// Kalendermonate über alle T Handelstage (Treiber: eigener Weg statt Abschnitte): x und day je Handelstag, fin = alle
// Werte endlich. Rückblick auf den letzten Handelstag mit Datum <= Ziel; liegt dieser vor dem Beginn des Abschnitts
// (Lücke aus nicht endlichen Werten) oder vor dem ersten Handelstag: NA (Sonderfallliste 13.5)
static void ind_roc_kalender(int method, const double* x, const double* day, const int32_t* fin, int64_t T, int64_t n,
                             int64_t skip, double* out, int64_t* laengster) {
  for (int64_t t = 0; t < T; ++t) out[t] = SIMLEV_NA;
  int64_t beg = -1;
  *laengster = 0;
  for (int64_t t = 0; t < T; ++t) {
    if (!fin[t]) { beg = -1; continue; }
    if (beg < 0) beg = t;
    if (t - beg + 1 > *laengster) *laengster = t - beg + 1;
    const double zb = ind_kal_ziel(day[t], n);
    int64_t lo = 0, hi = t + 1;                        // Zahl der day[j] <= zb (j <= t)
    while (lo < hi) { const int64_t mid = lo + (hi - lo) / 2; if (day[mid] <= zb) lo = mid + 1; else hi = mid; }
    const int64_t jb = lo - 1;
    if (jb < beg) continue;
    int64_t ja = t;
    if (skip > 0) {
      const double za = ind_kal_ziel(day[t], skip);
      lo = 0; hi = t + 1;
      while (lo < hi) { const int64_t mid = lo + (hi - lo) / 2; if (day[mid] <= za) lo = mid + 1; else hi = mid; }
      ja = lo - 1;
      if (ja < beg) continue;
    }
    const double v = ind_roc_wert(method, x[ja], x[jb]);
    out[t] = std::isfinite(v) ? v : SIMLEV_NA;
  }
}

// Beschleunigung in Kalendermonaten (seit 1.7.1): A(t) = M(t) - M'(t), M' mit den Kursen am oder vor dem Tag skip + k
// bzw. n + k Monate vor t (direkt von t aus, nicht M der Zeile k Monate zuvor); NA, sobald einer der vier Kurse vor dem
// Beginn des Abschnitts oder der Daten liegt. s > 0: danach Mittel über s Handelstage (ind_roc_glatt)
static int64_t ind_kal_index(const double* day, int64_t t, double ziel) {
  int64_t lo = 0, hi = t + 1;                          // Zahl der day[j] <= ziel (j <= t), minus 1
  while (lo < hi) { const int64_t mid = lo + (hi - lo) / 2; if (day[mid] <= ziel) lo = mid + 1; else hi = mid; }
  return lo - 1;
}

static void ind_roc_kalender_accel(int method, const double* x, const double* day, const int32_t* fin, int64_t T,
                                   int64_t n, int64_t skip, int64_t k, int64_t s, int ma, double* out,
                                   int64_t* laengster) {
  std::vector<double> a((std::size_t) (T > 0 ? T : 1), SIMLEV_NA);
  int64_t beg = -1;
  *laengster = 0;
  for (int64_t t = 0; t < T; ++t) {
    if (!fin[t]) { beg = -1; continue; }
    if (beg < 0) beg = t;
    if (t - beg + 1 > *laengster) *laengster = t - beg + 1;
    const int64_t jb2 = ind_kal_index(day, t, ind_kal_ziel(day[t], n + k));
    if (jb2 < beg) continue;
    const int64_t jb = ind_kal_index(day, t, ind_kal_ziel(day[t], n));
    const int64_t ja = skip > 0 ? ind_kal_index(day, t, ind_kal_ziel(day[t], skip)) : t;
    const int64_t ja2 = ind_kal_index(day, t, ind_kal_ziel(day[t], skip + k));
    const double v = ind_roc_wert(method, x[ja], x[jb]) - ind_roc_wert(method, x[ja2], x[jb2]);
    a[(std::size_t) t] = std::isfinite(v) ? v : SIMLEV_NA;
  }
  if (s > 0) ind_roc_glatt(ma, a.data(), T, s, out);
  else for (int64_t t = 0; t < T; ++t) out[t] = a[(std::size_t) t];
}

// ---------------------------------------------------------------------------
// RSI
// ---------------------------------------------------------------------------

// Wilder-Mittel zweier Reihen u, d (je >= 0) wie ind_wilder_n(u, 0, L, n, U) und ind_wilder_n(d, 0, L, n, D), mit
// gemeinsamer Skalierung (ind_skala); U, D je L Werte (NA vorn n - 1)
static void ind_wilder_paar(const double* u, const double* d, int64_t L, int64_t n, double* U, double* D) {
  const double b = 1.0 - 1.0 / (double) n, a = 1.0 - b;
  for (int64_t i = 0; i < n - 1 && i < L; ++i) { U[i] = SIMLEV_NA; D[i] = SIMLEV_NA; }
  if (n > L) return;
  double y[2] = {sl_r_mean(n, u), sl_r_mean(n, d)};
  U[n - 1] = y[0]; D[n - 1] = y[1];
  ind_skala sk;
  for (int64_t t = n; t < L; ++t) {
    sk.vor(u[t] != 0 || d[t] != 0, y, 2);
    const double au = a * u[t], bu = b * y[0];
    const double ad = a * d[t], bd = b * y[1];
    y[0] = au + bu; y[1] = ad + bd;
    sk.nach(y, 2);
    U[t] = y[0]; D[t] = y[1];
  }
}

// RSI (method wilder, cutler, chande) auf x[s0 .. len - 1], davor NA; Rückgabe erster gültiger Index
static int64_t ind_rsi_seg(int method, const double* x, int64_t s0, int64_t len, int64_t n, double* out) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
  const int64_t L = len - s0 - 1;                       // Zahl der Änderungen
  if (L < n) return len;
  std::vector<double> u((std::size_t) L), d((std::size_t) L);
  for (int64_t i = 0; i < L; ++i) {
    const double dx = x[s0 + i + 1] - x[s0 + i];
    u[(std::size_t) i] = dx > 0 ? dx : 0.0;
    d[(std::size_t) i] = dx < 0 ? -dx : 0.0;
  }
  std::vector<double> U((std::size_t) L), D((std::size_t) L);
  if (method == IND_RSI_WILDER) {
    ind_wilder_paar(u.data(), d.data(), L, n, U.data(), D.data());
  } else {
    ind_roll_sum(u.data(), L, n, U.data());
    ind_roll_sum(d.data(), L, n, D.data());
    // Fenster ohne Anstieg bzw. Rückgang: Summe genau 0 (kein Rundungsrest der gleitenden Summe)
    int64_t cu = 0, cd = 0;
    for (int64_t i = 0; i < L; ++i) {
      cu += u[(std::size_t) i] != 0; cd += d[(std::size_t) i] != 0;
      if (i >= n) { cu -= u[(std::size_t) (i - n)] != 0; cd -= d[(std::size_t) (i - n)] != 0; }
      if (i < n - 1) continue;
      if (cu == 0 || U[(std::size_t) i] < 0) U[(std::size_t) i] = 0.0;
      if (cd == 0 || D[(std::size_t) i] < 0) D[(std::size_t) i] = 0.0;
    }
  }
  for (int64_t i = n - 1; i < L; ++i) {
    // seit 1.7.0: Wilder ohne Kursänderung (u = d = 0) übernimmt den Vortageswert; die
    // Glättung skaliert U und D nur gemeinsam, der Quotient bliebe mathematisch gleich (sonst Rundungsrauschen)
    if (method == IND_RSI_WILDER && i > n - 1 && u[(std::size_t) i] == 0 && d[(std::size_t) i] == 0) {
      out[s0 + i + 1] = out[s0 + i];
      continue;
    }
    const double a = U[(std::size_t) i], b = D[(std::size_t) i], s = a + b;
    double r;
    // Quotient zuerst: Ergebnis sicher in [0, 100] bzw. [-100, 100] (a <= s)
    if (method == IND_RSI_CHANDE) r = s == 0 ? 0.0 : 100.0 * ((a - b) / s);    // Sonderfallliste 14.3
    else r = s == 0 ? 50.0 : 100.0 * (a / s);                                  // 14.1
    out[s0 + i + 1] = r;
  }
  return s0 + n;
}

// Laguerre-RSI (Ehlers 2004), Stufen im Gleichgewicht gestartet (L0 = L1 = L2 = L3 = x_0); seit 1.7.0 zählt ein
// Abstand zweier Stufen, der relativ höchstens IND_RSI_RAUSCH_REL beträgt, als 0 (im flachen Abschnitt laufen die
// Stufen auf den Kurs zu; ohne Abstand gilt der Vorwert, statt dass winzige Reste den RSI zwischen 0 und 100 springen
// lassen). Seit 1.7.1 werden die Abstände D_k = L_{k-1} - L_k nicht als Differenz der Stufen gebildet (Auslöschung,
// wenn CU oder CD klein ist), sondern direkt fortgeschrieben (mathematisch gleich): mit e_t = x_t - L0_{t-1}
// (e_t = Δx_t + γ e_{t-1}, e_0 = 0) und den Schritten ΔL0 = (1 - γ) e_t, ΔL_k = -γ ΔL_{k-1} + (1 - γ) D_k(t-1) gilt
// D_k(t) = γ D_k(t-1) + (1 + γ) ΔL_{k-1}. flach (oder nullptr): Zahl der Zeilen ab der zweiten ohne Wert (Kurs seit
// Beginn des Abschnitts ohne Bewegung; Hinweis der Hüllen)
static void ind_rsi_laguerre(const double* x, int64_t len, double g, double* out, int64_t* flach) {
  ind_fill_na(out, len);
  if (len <= 0) return;
  double l0 = x[0], l1 = x[0], l2 = x[0], l3 = x[0];
  double e = 0.0, d1 = 0.0, d2 = 0.0, d3 = 0.0;      // e_t und die Stufenabstände D1 .. D3
  double vor = SIMLEV_NA;
  const double a = 1.0 - g, h = 1.0 + g;
  for (int64_t t = 0; t < len; ++t) {
    if (t > 0) {
      e = (x[t] - x[t - 1]) + g * e;
      const double q0 = a * e;
      const double q1 = -g * q0 + a * d1;
      const double q2 = -g * q1 + a * d2;
      d1 = g * d1 + h * q0;
      d2 = g * d2 + h * q1;
      d3 = g * d3 + h * q2;
      // Stufen (Rekursion wie bis 1.7.0) nur als Maßstab der Schwelle
      const double p0 = l0, p1 = l1, p2 = l2;
      l0 = a * x[t] + g * p0;
      l1 = (-g * l0 + p0) + g * l1;
      l2 = (-g * l1 + p1) + g * l2;
      l3 = (-g * l2 + p2) + g * l3;
    }
    slc_sum cu = 0.0, cd = 0.0;
    double c1 = d1, c2 = d2, c3 = d3;
    if (std::fabs(c1) <= IND_RSI_RAUSCH_REL * std::fmax(std::fabs(l0), std::fabs(l1))) c1 = 0.0;
    if (std::fabs(c2) <= IND_RSI_RAUSCH_REL * std::fmax(std::fabs(l1), std::fabs(l2))) c2 = 0.0;
    if (std::fabs(c3) <= IND_RSI_RAUSCH_REL * std::fmax(std::fabs(l2), std::fabs(l3))) c3 = 0.0;
    if (c1 >= 0) cu += c1; else cd -= c1;
    if (c2 >= 0) cu += c2; else cd -= c2;
    if (c3 >= 0) cu += c3; else cd -= c3;
    const double s = cu + cd;
    if (s != 0) vor = 100.0 * (cu / s);               // sonst Vorwert (ohne Vorwert NA)
    out[t] = vor;
    if (t > 0 && vor != vor && flach != nullptr) ++*flach;
  }
}

// ---------------------------------------------------------------------------
// Stochastik
// ---------------------------------------------------------------------------

// K = 100 (s - min) / (max - min) über n Werte von s[s0 ..]; Spanne 0: 50. Rückgabe erster gültiger Index
static int64_t ind_stoch_k(const double* s, int64_t s0, int64_t len, int64_t n, double* K) {
  for (int64_t i = 0; i < len; ++i) K[i] = SIMLEV_NA;
  const int64_t L = len - s0;
  if (L < n) return len;
  std::vector<double> hi((std::size_t) L), lo((std::size_t) L);
  ind_roll_max(s + s0, L, n, hi.data());
  ind_roll_min(s + s0, L, n, lo.data());
  for (int64_t i = n - 1; i < L; ++i) {
    const double h = hi[(std::size_t) i], l = lo[(std::size_t) i];
    K[s0 + i] = h == l ? 50.0 : 100.0 * ((s[s0 + i] - l) / (h - l));      // Sonderfallliste 15.1
  }
  return s0 + n - 1;
}

// SMA über x[s0 ..] (Fenster n), davor NA; Rückgabe erster gültiger Index
static int64_t ind_sma_seg(const double* x, int64_t s0, int64_t len, int64_t n, double* out) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
  if (s0 >= len || len - s0 < n) return len;
  ind_roll_mean(x + s0, len - s0, n, out + s0);
  return s0 + n - 1;
}

// out: k, d (percent) bzw. %R (williams); rsi_n > 0: Quelle RSI_wilder(x, rsi_n)
static void ind_stochastic(int method, const double* x, int64_t len, int64_t n, int64_t sk, int64_t sd, int64_t rsi_n,
                           double* out) {
  const int no = method == IND_STOCHASTIC_WILLIAMS ? 1 : 2;
  ind_fill_na(out, no * len);
  if (len <= 0) return;
  std::vector<double> r, K((std::size_t) len);
  const double* s = x;
  int64_t s0 = 0;
  if (rsi_n > 0) {
    r.resize((std::size_t) len);
    s0 = ind_rsi_seg(IND_RSI_WILDER, x, 0, len, rsi_n, r.data());
    s = r.data();
  }
  const int64_t s1 = ind_stoch_k(s, s0, len, n, K.data());
  if (method == IND_STOCHASTIC_WILLIAMS) {
    for (int64_t t = s1; t < len; ++t) out[t] = K[(std::size_t) t] - 100.0;
    return;
  }
  std::vector<double> k((std::size_t) len), d((std::size_t) len);
  const int64_t s2 = ind_sma_seg(K.data(), s1, len, sk, k.data());
  const int64_t s3 = ind_sma_seg(k.data(), s2, len, sd, d.data());
  for (int64_t t = s2; t < len; ++t) out[t] = k[(std::size_t) t];
  for (int64_t t = s3; t < len; ++t) out[len + t] = d[(std::size_t) t];
}

// ---------------------------------------------------------------------------
// ConnorsRSI, TSI, CCI, Schaff
// ---------------------------------------------------------------------------

static void ind_connors(const double* x, int64_t len, int64_t n_rsi, int64_t n_streak, int64_t n_rank, double* out) {
  ind_fill_na(out, len);
  if (len < 2) return;
  std::vector<double> a((std::size_t) len), b((std::size_t) len), st((std::size_t) len), ret((std::size_t) (len - 1)),
      pr((std::size_t) (len - 1));
  const int64_t sa = ind_rsi_seg(IND_RSI_WILDER, x, 0, len, n_rsi, a.data());
  st[0] = 0.0;                                         // Serie startet bei 0 (Sonderfallliste 16.6)
  for (int64_t t = 1; t < len; ++t) {
    const double dx = x[t] - x[t - 1], p = st[(std::size_t) (t - 1)];
    st[(std::size_t) t] = dx > 0 ? (p > 0 ? p + 1.0 : 1.0) : dx < 0 ? (p < 0 ? p - 1.0 : -1.0) : 0.0;   // 16.1
  }
  ind_ret_(len - 1, x + 1, 1, x, 1, SL_RET_DIFF, ret.data());   // (x[t] - x[t - 1]) / x[t - 1]
  const int64_t sb = ind_rsi_seg(IND_RSI_WILDER, st.data(), 0, len, n_streak, b.data());
  ind_ordnung_fenster(4, ret.data(), len - 1, n_rank, NAN, NAN, false, false, pr.data());   // 16.2
  int64_t s0 = sa > sb ? sa : sb;
  if (n_rank + 1 > s0) s0 = n_rank + 1;
  for (int64_t t = s0; t < len; ++t)
    out[t] = ((a[(std::size_t) t] + b[(std::size_t) t]) + pr[(std::size_t) (t - 1)]) / 3.0;
}

// out: tsi, signal
static void ind_tsi(const double* x, int64_t len, int64_t lg, int64_t sh, int64_t sig, double* out) {
  double* o1 = out; double* o2 = out + len;
  ind_fill_na(out, 2 * len);
  if (len < 2) return;
  const int64_t L = len - 1;
  std::vector<double> d((std::size_t) L), ad((std::size_t) L), e1((std::size_t) L), e2((std::size_t) L),
      f1((std::size_t) L), f2((std::size_t) L);
  for (int64_t i = 0; i < L; ++i) { d[(std::size_t) i] = x[i + 1] - x[i]; ad[(std::size_t) i] = std::fabs(d[(std::size_t) i]); }
  int64_t s = ind_ema_n(d.data(), 0, L, lg, e1.data());
  s = ind_ema_n(e1.data(), s, L, sh, e2.data());
  const int64_t sa = ind_ema_n(ad.data(), 0, L, lg, f1.data());
  ind_ema_n(f1.data(), sa, L, sh, f2.data());
  if (s >= L) return;
  std::vector<double> ts((std::size_t) L, SIMLEV_NA), g((std::size_t) L);
  for (int64_t i = s; i < L; ++i) {
    const double den = f2[(std::size_t) i];
    ts[(std::size_t) i] = den == 0 ? 0.0 : (100.0 * e2[(std::size_t) i]) / den;   // Sonderfallliste 17.1
    o1[i + 1] = ts[(std::size_t) i];
  }
  const int64_t s1 = ind_ema_n(ts.data(), s, L, sig, g.data());
  for (int64_t i = s1; i < L; ++i) o2[i + 1] = g[(std::size_t) i];
}

static void ind_cci(const double* x, int64_t len, int64_t n, double c, double* out) {
  ind_fill_na(out, len);
  if (n > len) return;
  std::vector<double> m((std::size_t) len), hi((std::size_t) len), lo((std::size_t) len);
  ind_roll_mean(x, len, n, m.data());
  ind_roll_max(x, len, n, hi.data());
  ind_roll_min(x, len, n, lo.data());
  const double dn = (double) n;
  for (int64_t t = n - 1; t < len; ++t) {
    if (hi[(std::size_t) t] == lo[(std::size_t) t]) { out[t] = 0.0; continue; }   // Sonderfallliste 18.1
    // zentriert um x_t (d_j = x_j - x_t, ohne Ausloeschung auf hohem Kursniveau): x_t - SMA = -mean(d),
    // MD = mean |d_j - mean(d)|
    double sd = 0.0, cd = 0.0;
    for (int64_t j = t - n + 1; j <= t; ++j) ind_neumaier(sd, cd, x[j] - x[t]);
    const double md0 = (sd + cd) / dn;
    slc_sum s = 0.0;
    for (int64_t j = t - n + 1; j <= t; ++j) s += std::fabs((x[j] - x[t]) - md0);
    const double md = s / dn;
    out[t] = -md0 / (c * md);
  }
}

// Stochastik-Stufe des Schaff Trend Cycle über v[s0 ..] mit Fenster n, Glättung f; Spanne 0: Vorwert (Start 0);
// out[t] = geglätteter Wert, Start = erster Frac. Rückgabe erster gültiger Index
static int64_t ind_schaff_stufe(const double* v, int64_t s0, int64_t len, int64_t n, double f, double* out) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
  const int64_t L = len - s0;
  if (L < n) return len;
  std::vector<double> hi((std::size_t) L), lo((std::size_t) L);
  ind_roll_max(v + s0, L, n, hi.data());
  ind_roll_min(v + s0, L, n, lo.data());
  double frac = 0.0, pf = 0.0;
  for (int64_t i = n - 1; i < L; ++i) {
    const double l = lo[(std::size_t) i], w = hi[(std::size_t) i] - l;
    if (w > 0) frac = 100.0 * ((v[s0 + i] - l) / w);  // Schaff: IFF(Value2 > 0, ..., Frac[1])
    pf = i == n - 1 ? frac : pf + f * (frac - pf);
    out[s0 + i] = pf;
  }
  return s0 + n - 1;
}

static void ind_schaff(const double* x, int64_t len, int64_t fast, int64_t slow, int64_t cycle, double f,
                       double* out) {
  ind_fill_na(out, len);
  if (len <= 0) return;
  std::vector<double> ef((std::size_t) len), es((std::size_t) len), m((std::size_t) len, SIMLEV_NA),
      p1((std::size_t) len), p2((std::size_t) len);
  const int64_t sf = ind_ema_n(x, 0, len, fast, ef.data());
  const int64_t ss = ind_ema_n(x, 0, len, slow, es.data());
  const int64_t s0 = sf > ss ? sf : ss;
  for (int64_t t = s0; t < len; ++t) m[(std::size_t) t] = ef[(std::size_t) t] - es[(std::size_t) t];
  const int64_t s1 = ind_schaff_stufe(m.data(), s0, len, cycle, f, p1.data());
  const int64_t s2 = ind_schaff_stufe(p1.data(), s1, len, cycle, f, p2.data());
  for (int64_t t = s2; t < len; ++t) out[t] = p2[(std::size_t) t];
}

// ---------------------------------------------------------------------------
// Verteilstelle und Anlauf der Familien #10 - #19
// ---------------------------------------------------------------------------

static bool ind_mom_abschnitt(const ind_meth* M, const double* p, const double* x, int64_t len, double* out,
                              int64_t* flach) {
  switch (M->fam) {
  case IND_FAM_DISTANCE:
    ind_distance(M->method, x, len, (int64_t) p[IND_DISTANCE_P_N], (int) p[IND_DISTANCE_P_MA], p[IND_DISTANCE_P_VOL_N],
                 p[IND_DISTANCE_P_V], out);
    return true;
  case IND_FAM_MACD:
    ind_macd(M->method, x, len, (int64_t) p[IND_MACD_P_FAST], (int64_t) p[IND_MACD_P_SLOW],
             (int64_t) p[IND_MACD_P_SIGNAL], p[IND_MACD_P_MA] == 1 ? IND_MA_EMA : p[IND_MACD_P_MA] == 2 ? IND_MA_SMA
                                                                                                     : IND_MA_WILDER,
             out);
    return true;
  case IND_FAM_TRIX: ind_trix(x, len, (int64_t) p[IND_TRIX_P_N], (int64_t) p[IND_TRIX_P_SIGNAL], out); return true;
  case IND_FAM_ROC:
    if (std::isnan(p[IND_ROC_P_ACCEL]))
      ind_roc(M->method, x, len, (int64_t) p[IND_ROC_P_N], std::isnan(p[IND_ROC_P_SKIP]) ? 0 : (int64_t) p[IND_ROC_P_SKIP],
              out);
    else                                               // seit 1.7.1: Beschleunigung (experimentell)
      ind_roc_accel(M->method, x, len, (int64_t) p[IND_ROC_P_N],
                    std::isnan(p[IND_ROC_P_SKIP]) ? 0 : (int64_t) p[IND_ROC_P_SKIP], (int64_t) p[IND_ROC_P_ACCEL],
                    std::isnan(p[IND_ROC_P_SMOOTH]) ? 0 : (int64_t) p[IND_ROC_P_SMOOTH], ind_roc_ma(p[IND_ROC_P_MA]),
                    out);
    return true;
  case IND_FAM_RSI:
    if (M->method == IND_RSI_EHLERS) ind_rsi_laguerre(x, len, p[IND_RSI_P_GAMMA], out, flach);
    else ind_rsi_seg(M->method, x, 0, len, (int64_t) p[IND_RSI_P_N], out);
    return true;
  case IND_FAM_STOCHASTIC: {
    const int64_t n = (int64_t) p[IND_STOCHASTIC_P_N];
    const int64_t rn = p[IND_STOCHASTIC_P_SOURCE] == 2 ? (std::isnan(p[IND_STOCHASTIC_P_RSI_N]) ? n
                                                          : (int64_t) p[IND_STOCHASTIC_P_RSI_N]) : 0;
    ind_stochastic(M->method, x, len, n, (int64_t) p[IND_STOCHASTIC_P_SMOOTH_K],
                   M->method == IND_STOCHASTIC_WILLIAMS ? 1 : (int64_t) p[IND_STOCHASTIC_P_SMOOTH_D], rn, out);
    return true;
  }
  case IND_FAM_CONNORS_RSI:
    ind_connors(x, len, (int64_t) p[IND_CONNORS_RSI_P_N_RSI], (int64_t) p[IND_CONNORS_RSI_P_N_STREAK],
                (int64_t) p[IND_CONNORS_RSI_P_N_RANK], out);
    return true;
  case IND_FAM_TSI:
    ind_tsi(x, len, (int64_t) p[IND_TSI_P_LONG], (int64_t) p[IND_TSI_P_SHORT], (int64_t) p[IND_TSI_P_SIGNAL], out);
    return true;
  case IND_FAM_CCI: ind_cci(x, len, (int64_t) p[IND_CCI_P_N], p[IND_CCI_P_C], out); return true;
  case IND_FAM_SCHAFF:
    ind_schaff(x, len, (int64_t) p[IND_SCHAFF_P_FAST], (int64_t) p[IND_SCHAFF_P_SLOW], (int64_t) p[IND_SCHAFF_P_CYCLE],
               p[IND_SCHAFF_P_FACTOR], out);
    return true;
  default: return false;
  }
}

// Anlauf eines gleitenden Mittels der Familie MA mit Fenster n (Standards wie ind_ma_seg)
static int64_t ind_ma_anlauf(int ma, int64_t n, double v) {
  const ind_meth* M = finde(IND_FAM_MA, ma);
  double roh[IND_MA_NPAR], p[IND_MA_NPAR];
  for (int i = 0; i < IND_MA_NPAR; ++i) roh[i] = NAN;
  roh[IND_MA_P_N] = (double) n;
  if ((ma == IND_MA_TILLSON_GD || ma == IND_MA_TILLSON) && !std::isnan(v)) roh[IND_MA_P_V] = v;
  parameter(M, roh, p);
  regeln(M, roh, p);
  return anlauf(M, p);
}

static inline int64_t ind_max64(int64_t a, int64_t b) { return a > b ? a : b; }

// Anlauf in Handelstagen (Zeilen bis zum ersten Wert der ersten Ausgabe); -1: keine Familie dieses Kopfteils
static int64_t ind_mom_anlauf(const ind_meth* M, const double* p) {
  switch (M->fam) {
  case IND_FAM_DISTANCE: {
    const int64_t n = (int64_t) p[IND_DISTANCE_P_N];
    const int64_t a = ind_ma_anlauf((int) p[IND_DISTANCE_P_MA], n, p[IND_DISTANCE_P_V]);
    if (M->method != IND_DISTANCE_VOL) return a;
    const int64_t vn = std::isnan(p[IND_DISTANCE_P_VOL_N]) ? n : (int64_t) p[IND_DISTANCE_P_VOL_N];
    return ind_max64(a, vn + 1);
  }
  case IND_FAM_MACD: {
    const int ma = p[IND_MACD_P_MA] == 1 ? IND_MA_EMA : p[IND_MACD_P_MA] == 2 ? IND_MA_SMA : IND_MA_WILDER;
    return ind_ma_anlauf(ma, (int64_t) p[IND_MACD_P_SLOW], NAN);
  }
  case IND_FAM_TRIX: return 3 * ((int64_t) p[IND_TRIX_P_N] - 1) + 2;
  case IND_FAM_ROC: {
    if (std::isnan(p[IND_ROC_P_ACCEL])) return p[IND_ROC_P_UNIT] != 3 ? (int64_t) p[IND_ROC_P_N] + 1 : 1;   // rows, days
    // seit 1.7.1: Beschleunigung ab Zeile n + k + 1, geglättet s - 1 Zeilen später (sma, ema und wilder starten mit
    // dem Mittel der ersten s Werte)
    const int64_t g = std::isnan(p[IND_ROC_P_SMOOTH]) ? 1 : ind_ma_anlauf(ind_roc_ma(p[IND_ROC_P_MA]),
                                                                          (int64_t) p[IND_ROC_P_SMOOTH], NAN);
    return p[IND_ROC_P_UNIT] != 3 ? (int64_t) p[IND_ROC_P_N] + (int64_t) p[IND_ROC_P_ACCEL] + g : g;
  }
  case IND_FAM_RSI: return M->method == IND_RSI_EHLERS ? 2 : (int64_t) p[IND_RSI_P_N] + 1;
  case IND_FAM_STOCHASTIC: {
    const int64_t n = (int64_t) p[IND_STOCHASTIC_P_N];
    int64_t a = n;
    if (p[IND_STOCHASTIC_P_SOURCE] == 2)
      a += std::isnan(p[IND_STOCHASTIC_P_RSI_N]) ? n : (int64_t) p[IND_STOCHASTIC_P_RSI_N];
    if (M->method == IND_STOCHASTIC_PERCENT) a += (int64_t) p[IND_STOCHASTIC_P_SMOOTH_K] - 1;
    return a;
  }
  case IND_FAM_CONNORS_RSI:
    return ind_max64(ind_max64((int64_t) p[IND_CONNORS_RSI_P_N_RSI], (int64_t) p[IND_CONNORS_RSI_P_N_STREAK]),
                     (int64_t) p[IND_CONNORS_RSI_P_N_RANK] + 1) + 1;
  case IND_FAM_TSI: return (int64_t) p[IND_TSI_P_LONG] + (int64_t) p[IND_TSI_P_SHORT];
  case IND_FAM_CCI: return (int64_t) p[IND_CCI_P_N];
  case IND_FAM_SCHAFF:
    return ind_max64((int64_t) p[IND_SCHAFF_P_FAST], (int64_t) p[IND_SCHAFF_P_SLOW]) +
           2 * ((int64_t) p[IND_SCHAFF_P_CYCLE] - 1);
  default: return -1;
  }
}

}  // namespace ind
}  // namespace simlev

#endif
