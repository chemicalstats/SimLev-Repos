// core/indicator_ehlers.h -- Familien Adaptive Mittel, Ehlers-Filter, Trendmodus und Center of Gravity der
// Indikatorbibliothek (seit 1.6.6; Skizze p166/vor/ind/skizze.md §1 #6-#9, Formelblatt p166/I0 §1.1-§1.9,
// §1.13, §1.16, D1-D6; Sonderfallliste §3.6-§3.9) auf einem lückenlosen Abschnitt (nur endliche Werte, nur
// Handelstage; Treiber in indicator_core_impl.h).
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA, eingebunden nur von core/indicator_core_impl.h.
//
// indicator_adaptive_ma (#6)
//   kama     Kaufman (1995; TASC Traders' Tips 03/1998): ER = |C_t - C_{t-n}| / S mit S = Summe der n Beträge |dC|
//            (Neumaier-Summe ind_roll_sum, wie indicator_efficiency "kaufman", auf 1 begrenzt); flaches Fenster
//            (S = 0) ER = 1; SC = (ER (2 / (fast + 1) - 2 / (slow + 1)) + 2 / (slow + 1))^2;
//            KAMA_t = KAMA_{t-1} + SC (C_t - KAMA_{t-1}); Start KAMA = Kurs der Zeile n (212, Sonderfallliste 6.1),
//            erste Ausgabe Zeile n + 1
//   frama    Ehlers (2005): N = n gerade, T = N / 2; N1 = Spanne der letzten T Kurse / T, N2 = Spanne
//            der T Kurse davor / T, N3 = Spanne der letzten N Kurse / N (Schlusskurse statt Hoch und Tief); wenn alle
//            > 0: D = log((N1 + N2) / N3) / log 2 (eine Rundung weniger als die Differenz der Logarithmen), sonst
//            Vorwert (Start 0); alpha = exp(-4.6 (D - 1)) auf [0.01, 1]; FRAMA = alpha C + (1 - alpha) FRAMA_{t-1};
//            Start FRAMA = Kurs der Zeile N (Code: "CurrentBar < N + 1 ⇒ Filt = Price"), erste Ausgabe Zeile N + 1
//            (wie kama)
//   mama     Ehlers (2001, MESA-Papier "MAMA") über den Hilbert-Kern ind_hilbert (unten):
//            Phase = atan°(Q1 / I1) (I1 = 0: Vorwert), dPhase = Phase_{t-1} - Phase, mindestens 1; alpha =
//            fast_limit / dPhase, mindestens slow_limit; MAMA = alpha C + (1 - alpha) MAMA_{t-1}, FAMA = 0.5 alpha MAMA
//            + (1 - 0.5 alpha) FAMA_{t-1} (beide in Differenzform MAMA_{t-1} + alpha (C - MAMA_{t-1}) wie kama; ein
//            konstanter Kurs bleibt Bit für Bit konstant); MAMA und FAMA starten mit dem Kurs der Zeile 5 (eigene
//            Festlegung; Ehlers startet mit 0)
//   ehlers   Instantaneous Trendline (Ehlers 2001, Fassung nach D3): DCPeriod = floor(SmoothPeriod +
//            0.5), IT = Mittel der Rohkurse über die letzten DCPeriod Zeilen (DCPeriod = 0: IT = 0 wie Ehlers),
//            Trendline = (4 IT + 3 IT_{t-1} + 2 IT_{t-2} + IT_{t-3}) / 10; beide als Wert plus Mittel der Abstände
//            gerechnet (dieselbe Zahl, ein konstanter Kurs bleibt Bit für Bit konstant)
// indicator_trend_mode (#8, Einzelheiten nach TA-Lib ta_HT_TRENDMODE.c): Phase der Dominanten
//            Schwingung aus der Fourier-Summe über DCPeriod Werte von Smooth (Re = Σ sin(2 pi i / D) Smooth_{t-i}, Im =
//            Σ cos(...)): DCPhase = atan°(Re / Im) bei Im != 0, sonst Vorwert ± 90° nach dem Vorzeichen von Re; + 90°,
//            + 360° / SmoothPeriod, + 180° bei Im < 0, - 360° über 315°; Sine = sin(DCPhase), LeadSine = sin(DCPhase +
//            45°). Trend = 1; Kreuzen von Sine und LeadSine: Trend = 0 und Tageszähler 0; Zähler + 1; Zähler < 0.5
//            SmoothPeriod: 0; 0.67 · 360 / SP < dDCPhase < 1.5 · 360 / SP: 0; |(Smooth - Trendline) / Trendline| >=
//            0.015 (Trendline != 0): 1
// Hilbert-Kern (Ehlers 2001; Code "MAMA"): gerechnet ab der sechsten Zeile eines Abschnitts
//            ("CurrentBar > 5"), alle Größen davor 0; Smooth = (4 C + 3 C_1 + 2 C_2 + C_3) / 10; HT(v) = (0.0962 v +
//            0.5769 v_2 - 0.5769 v_4 - 0.0962 v_6) (0.075 Period_{t-1} + 0.54); Detrender = HT(Smooth), Q1 =
//            HT(Detrender), I1 = Detrender_3, jI = HT(I1), jQ = HT(Q1); I2 = I1 - jQ, Q2 = Q1 + jI, je 0.2 neu + 0.8 alt;
//            Re = I2 I2_1 + Q2 Q2_1, Im = I2 Q2_1 - Q2 I2_1, je 0.2 neu + 0.8 alt; Period = 360 / atan°(Im / Re) (Im, Re
//            != 0, sonst Vorwert), begrenzt auf [0.67, 1.5] · Period_{t-1}, dann auf [6, 50], dann 0.2 neu + 0.8 alt;
//            SmoothPeriod = 0.33 Period + 0.67 SmoothPeriod_{t-1}. Winkel im Kern im Bogenmaß mit exaktem pi (D6).
//            Erste Ausgabe: mama, fama nach 32 Zeilen, ehlers und indicator_trend_mode nach 63 Zeilen
//            (Rückblick von TA-Lib: ohne Erfinderwert TTR, sonst TA-Lib); davor NA.
// indicator_filter (#7,-§1.9): Koeffizienten im Kern in numerisch stabiler Form (
//            Numerik, §3 Nr. 3): 1 - cos(w) = 2 sin²(w / 2), 1 - exp(-u) = -expm1(-u); Tiefpässe in Differenzform
//            y_t = y_{t-1} + c1 (u_t - y_{t-1}) + Σ_{k>=2} a_k (y_{t-k} - y_{t-1}) (dieselbe Rekursion; konstante
//            Eingabe bleibt Bit für Bit konstant). Konstanten 1.414 und 3.14159 wie im Code des Erfinders, Kosinus in
//            Grad im Bogenmaß mit exaktem pi (D6); gauss und butterworth mit 3 Polen als Kette von Stufen mit
//            Gleichanteil 1 (gleiche Übertragungsfunktion). Start: Zeilen t < 3 eines Abschnitts (Ehlers
//            2024: "CurrentBar < 4") Tiefpass (und jede Stufe) = Eingabe, Hoch- und Bandpass = 0.
//   supersmoother  Ehlers (2013/2014): a1 = exp(-1.414 · 3.14159 / P), b1 = 2 a1 cos(1.414 pi / P), c2 = b1, c3 = -a1²,
//                  c1 = 1 - c2 - c3; SS = c1 (x + x_1) / 2 + c2 SS_1 + c3 SS_2
//   butterworth    Ehlers ("Poles, Zeros, and Higher Order Filters", D4): 2 Pole a = exp(-1.414 · 3.14159 / P),
//                  b = 2 a cos(1.414 pi / P): f = b f_1 - a² f_2 + (1 - b + a²) (x + 2 x_1 + x_2) / 4; 3 Pole
//                  a = exp(-3.14159 / P), b = 2 a cos(1.738 pi / P), c = a²: f = (b + c) f_1 - (c + b c) f_2 + c² f_3 +
//                  (1 - b + c)(1 - c) (x + 3 x_1 + 3 x_2 + x_3) / 8
//   gauss          Ehlers ("Gaussian and Other Low Lag Filters"): w = 2 pi / P, beta = (1 - cos w) / (2^(1/N) - 1),
//                  alpha = -beta + sqrt(beta² + 2 beta) (stabil: 2 beta / (beta + sqrt(beta² + 2 beta)));
//                  f = alpha^N x + Σ_k (-1)^(k+1) C(N, k) (1 - alpha)^k f_k
//   highpass       Ehlers 2024 (Listing 3, D5): c1 = (1 + c2 - c3) / 4; HP = c1 (x - 2 x_1 + x_2) + c2 HP_1 + c3 HP_2
//   ultimate       Ehlers 2024: US = x - HP (gleich der Formel mit (1 - c1) x + (2 c1 - c2) x_1 - (c1 + c3) x_2 +
//                  c2 US_1 + c3 US_2; Fehler bleiben relativ zu |x| klein)
//   bandpass       Ehlers (Swiss Army Knife 2006): beta = cos(2 pi / P), phi = 4 pi delta / P, alpha = (1 - sin phi) /
//                  cos phi (= gamma - sqrt(gamma² - 1) mit gamma = 1 / cos phi); BP = (1 - alpha) / 2 (x - x_2) +
//                  beta (1 + alpha) BP_1 - alpha BP_2; delta < P / 8 (sonst cos phi <= 0, instabil)
//   laguerre       Ehlers 2004 (D1): L0 = (1 - g) x + g L0_1, L_k = -g L_{k-1} + L_{k-1,1} + g L_{k,1} (k = 1..3),
//                  Filt = (L0 + 2 L1 + 2 L2 + L3) / 6; Start im Gleichgewicht (alle Stufen = erster Kurs)
//   roofing        Ehlers 2014: Hochpass mit alpha1 = (cos t + sin t - 1) / cos t (stabil (sin t - 2 sin²(t / 2)) /
//                  cos t), t = 0.707 · 2 pi / P: HP = (1 - alpha1 / 2)² (x - 2 x_1 + x_2) + 2 (1 - alpha1) HP_1 -
//                  (1 - alpha1)² HP_2; Roofing = Super Smoother(period2) von (HP + HP_1) / 2
//   decycler       Ehlers 2015: x - HP (Hochpass wie roofing mit period)
//   kalman         lokales Niveau (Kalman 1960), nur q = sigma²_eta / sigma²_eps: diffuser Start
//                  a_{1|1} = x_1, p_2 = 1 + q; k = p / (p + 1), a_{t|t} = a + k (x - a), p_{t+1} = k + q (= p (1 - k) + q)
// indicator_cog (#9, Ehlers 2002 "The CG Oscillator", D2): CG = -Σ_{i<n} (i + 1) C_{t-i} / Σ_{i<n} C_{t-i}; Nenner 0:
//            Vorwert, ohne Vorwert NA (Sonderfallliste 9.1); NA vorn n - 1
//
// Quellen: Kaufman, P. J. (1995), Smarter Trading; TASC Traders' Tips März 1998; Ehlers, J. F.: MAMA – The Mother of
// Adaptive Moving Averages (nach Rocket Science for Traders, Wiley 2001); FRAMA (TASC 23(10), 2005); Predictive
// Indicators for Effective Trading Strategies (TASC 32(1), 2014); Poles, Zeros, and Higher Order Filters; Gaussian
// and Other Low Lag Filters; Swiss Army Knife Indicator (TASC 24(1), 2006); Time Warp – Without Space Travel (2004);
// Decyclers (TASC 09/2015); The Ultimate Smoother (TASC 42(4), 2024); The CG Oscillator (TASC 05/2002); Kalman, R. E.
// (1960), J. Basic Engineering 82(1); TA-Lib ta_MAMA.c, ta_HT_TRENDLINE.c, ta_HT_TRENDMODE.c (BSD, nur gelesen).
// Eigene Umsetzung.
#ifndef SIMLEV_INDICATOR_EHLERS_H
#define SIMLEV_INDICATOR_EHLERS_H


/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto FRAMA_ALPHA_MIN = 0.01;
static constexpr auto EHL_PERIODE_ANSTIEG_MAX = 1.5;
static constexpr auto EHL_PERIODE_ABFALL_MIN = 0.67;
static constexpr auto EHL_PERIODE_MIN = 6.0;
static constexpr auto EHL_PERIODE_MAX = 50.0;
static constexpr auto EHL_DCP_MAX = 50;
static constexpr auto EHL_PHASE_WRAP = 315.0;
static constexpr auto EHL_TREND_TAGE_ANTEIL = 0.5;
static constexpr auto EHL_TREND_PHASE_OBEN = 1.5;
static constexpr auto EHL_TREND_PHASE_UNTEN = 0.67;
static constexpr auto EHL_TREND_ABSTAND = 0.015;
static constexpr auto EHL_BANDBREITE_FAKTOR = 8.0;

namespace simlev {
namespace ind {

// (eigene Festlegung): Zeilen eines Abschnitts vor der ersten Ausgabe (Rückblick von TA-Lib MAMA bzw. HT_*)
static const int64_t IND_EHL_MAMA_NA = 32;
static const int64_t IND_EHL_HT_NA = 63;
// Zeilen eines Abschnitts mit dem Startwert der Filter (Ehlers 2024 "CurrentBar < 4"; für alle Filter)
static const int64_t IND_EHL_START = 3;

static const double IND_EHL_PI = 3.14159265358979323846;
static const double IND_EHL_R2D = 180.0 / 3.14159265358979323846;   // Grad je Bogenmaß
static const double IND_EHL_D2R = 3.14159265358979323846 / 180.0;   // Bogenmaß je Grad

// ---------------------------------------------------------------------------
// Adaptive Mittel: kama, frama
// ---------------------------------------------------------------------------

static void ind_kama(const double* x, int64_t len, int64_t n, double fast, double slow, double* out) {
  ind_fill_na(out, len);
  if (n + 1 > len) return;
  const int64_t L = len - 1;
  std::vector<double> a((std::size_t) L), S((std::size_t) L);
  for (int64_t i = 0; i < L; ++i) a[(std::size_t) i] = std::fabs(x[i + 1] - x[i]);
  ind_roll_sum(a.data(), L, n, S.data());          // S[i]: n Änderungen bis Zeile i + 1 (wie ind_efficiency)
  const double fc = 2.0 / (fast + 1.0), sc = 2.0 / (slow + 1.0), d = fc - sc;
  double k = x[n - 1];                              // Start: Kurs der Zeile n (212, 6.1)
  for (int64_t t = n; t < len; ++t) {
    const double s = S[(std::size_t) (t - 1)];
    double er = 1.0;                                // flaches Fenster: ER = 1
    if (s > 0) {
      er = std::fabs(x[t] - x[t - n]) / s;
      if (er > 1.0) er = 1.0;
    }
    double c = er * d + sc;
    c = c * c;
    k = k + c * (x[t] - k);
    out[t] = k;
  }
}

static void ind_frama(const double* x, int64_t len, int64_t N, double* out) {
  ind_fill_na(out, len);
  if (N + 1 > len) return;
  const int64_t T = N / 2;
  std::vector<double> hT((std::size_t) len), lT((std::size_t) len), hN((std::size_t) len), lN((std::size_t) len);
  ind_roll_max(x, len, T, hT.data());
  ind_roll_min(x, len, T, lT.data());
  ind_roll_max(x, len, N, hN.data());
  ind_roll_min(x, len, N, lN.data());
  const double dT = (double) T, dN = (double) N, ln2 = sl_log(2.0);
  double f = x[N - 1], D = 0.0;                     // Start: Kurs der Zeile N; Dimension 0 (Code)
  for (int64_t t = N; t < len; ++t) {
    const double n1 = (hT[(std::size_t) t] - lT[(std::size_t) t]) / dT;
    const double n2 = (hT[(std::size_t) (t - T)] - lT[(std::size_t) (t - T)]) / dT;
    const double n3 = (hN[(std::size_t) t] - lN[(std::size_t) t]) / dN;
    if (n1 > 0 && n2 > 0 && n3 > 0) D = sl_log((n1 + n2) / n3) / ln2;   // sonst Vorwert (Sonderfallliste 6.5)
    double a = sl_exp(-4.6 * (D - 1.0));
    if (a < FRAMA_ALPHA_MIN) a = FRAMA_ALPHA_MIN;
    if (a > 1.0) a = 1.0;
    const double ax = a * x[t], bf = (1.0 - a) * f;
    f = ax + bf;
    out[t] = f;
  }
}

// ---------------------------------------------------------------------------
// Hilbert-Kern (mama, ehlers, indicator_trend_mode)
// ---------------------------------------------------------------------------

// HT(v)_t ohne Faktor (0.075 Period_{t-1} + 0.54)
static inline double ind_ht(const double* v, int64_t t) {
  return ((0.0962 * v[t] + 0.5769 * v[t - 2]) - 0.5769 * v[t - 4]) - 0.0962 * v[t - 6];
}

struct ind_hilbert {
  static const int64_t PAD = 64;                    // Werte vor dem Abschnitt: 0 (Ehlers: Variablen starten mit 0)
  std::vector<double> sm_, det_, q1_;
  double *sm, *det, *q1;
  double i1 = 0, q1t = 0, i2 = 0, q2 = 0, re = 0, im = 0, per = 0, sp = 0;
  explicit ind_hilbert(int64_t len)
      : sm_((std::size_t) (len + PAD), 0.0), det_((std::size_t) (len + PAD), 0.0), q1_((std::size_t) (len + PAD), 0.0) {
    sm = sm_.data() + PAD; det = det_.data() + PAD; q1 = q1_.data() + PAD;
  }
  // Zeile t >= 5 eines Abschnitts (x: Kurse ab Zeile 0)
  void schritt(const double* x, int64_t t) {
    sm[t] = (((4.0 * x[t] + 3.0 * x[t - 1]) + 2.0 * x[t - 2]) + x[t - 3]) / 10.0;
    const double adj = 0.075 * per + 0.54;
    det[t] = ind_ht(sm, t) * adj;
    q1[t] = ind_ht(det, t) * adj;
    q1t = q1[t];
    i1 = det[t - 3];
    const double ji = ind_ht(det, t - 3) * adj;     // HT(I1) mit I1_t = Detrender_{t-3}
    const double jq = ind_ht(q1, t) * adj;
    double ni2 = i1 - jq, nq2 = q1t + ji;
    ni2 = 0.2 * ni2 + 0.8 * i2;
    nq2 = 0.2 * nq2 + 0.8 * q2;
    double nre = ni2 * i2 + nq2 * q2, nim = ni2 * q2 - nq2 * i2;
    i2 = ni2; q2 = nq2;
    re = 0.2 * nre + 0.8 * re;
    im = 0.2 * nim + 0.8 * im;
    const double alt = per;
    double p = alt;
    if (im != 0 && re != 0) p = 360.0 / (sl_atan(im / re) * IND_EHL_R2D);
    if (p > EHL_PERIODE_ANSTIEG_MAX * alt) p = EHL_PERIODE_ANSTIEG_MAX * alt;
    if (p < EHL_PERIODE_ABFALL_MIN * alt) p = EHL_PERIODE_ABFALL_MIN * alt;
    if (p < EHL_PERIODE_MIN) p = EHL_PERIODE_MIN;
    if (p > EHL_PERIODE_MAX) p = EHL_PERIODE_MAX;
    per = 0.2 * p + 0.8 * alt;
    sp = 0.33 * per + 0.67 * sp;
  }
  // DCPeriod = floor(SmoothPeriod + 0.5) (SmoothPeriod > 0 ab der ersten Zeile)
  int64_t dc_period() const { return (int64_t) std::floor(sp + 0.5); }
};

// Instantaneous Trendline: IT der Zeile t = Mittel der letzten DCPeriod Rohkurse (vor dem Abschnitt liegende Zeilen
// zählen nicht), gerechnet als x_t + Mittel der Abstände zu x_t (dieselbe Zahl; ein konstanter Kurs bleibt Bit für Bit)
static double ind_itrend(const double* x, int64_t t, int64_t dcp) {
  if (dcp <= 0) return 0.0;
  const int64_t k = dcp < t + 1 ? dcp : t + 1;
  slc_sum s = 0.0;
  for (int64_t c = 1; c < k; ++c) s += x[t - c] - x[t];
  return x[t] + s / (double) k;
}

// was: 1 mama (out len x 2: mama, fama), 2 ehlers (Trendline), 3 Trendmodus
static void ind_hilbert_familie(int was, const double* x, int64_t len, double fast_limit, double slow_limit,
                                double* out) {
  const int nout = was == 1 ? 2 : 1;
  ind_fill_na(out, len * nout);
  if (len < 6) return;
  const int64_t na = was == 1 ? IND_EHL_MAMA_NA : IND_EHL_HT_NA;
  ind_hilbert H(len);
  double phase = 0, mama = x[4], fama = x[4];       // MAMA, FAMA: Start mit dem Kurs der Zeile 5
  double it1 = 0, it2 = 0, it3 = 0;                 // IT der Vorzeilen
  double dcphase = 0, sine = 0, lead = 0;
  int64_t days = 0;
  // Trendmodus: sin und cos von 2 pi i / D für D = 1 ... 50 (DCPeriod <= floor(50 + 0.5)) einmal je Aufruf; dieselben
  // Werte wie je Zeile gerechnet, nur ohne Wiederholung
  std::vector<double> ts, tc;
  if (was == 3) {
    ts.assign(51 * 51, 0.0); tc.assign(51 * 51, 0.0);
    for (int64_t D = 1; D <= EHL_DCP_MAX; ++D)
      for (int64_t i = 0; i < D; ++i) {
        const double w = ((double) i * (2.0 * IND_EHL_PI)) / (double) D;
        ts[(std::size_t) (D * 51 + i)] = sl_sin(w);
        tc[(std::size_t) (D * 51 + i)] = sl_cos(w);
      }
  }
  for (int64_t t = 5; t < len; ++t) {
    H.schritt(x, t);
    if (was == 1) {
      const double alt = phase;
      if (H.i1 != 0) phase = sl_atan(H.q1t / H.i1) * IND_EHL_R2D;   // sonst Vorwert (Sonderfallliste 6.7)
      double dp = alt - phase;
      if (dp < 1.0) dp = 1.0;
      double a = fast_limit / dp;
      if (a < slow_limit) a = slow_limit;
      mama = mama + a * (x[t] - mama);              // = a C + (1 - a) MAMA_{t-1} (Differenzform wie kama)
      fama = fama + (0.5 * a) * (mama - fama);      // = 0.5 a MAMA + (1 - 0.5 a) FAMA_{t-1}
      if (t >= na) { out[t] = mama; out[t + len] = fama; }
      continue;
    }
    const int64_t dcp = H.dc_period();
    const double it = ind_itrend(x, t, dcp);
    // Trendline = (4 IT + 3 IT_1 + 2 IT_2 + IT_3) / 10, als IT + gewichtete Abstände (konstanter Kurs Bit für Bit)
    const double tl = it + ((3.0 * (it1 - it) + 2.0 * (it2 - it)) + (it3 - it)) / 10.0;
    it3 = it2; it2 = it1; it1 = it;
    if (was == 2) {
      if (t >= na) out[t] = tl;
      continue;
    }
    // Trendmodus: Phase der Dominanten Schwingung (Smooth vor der sechsten Zeile 0)
    const double alt = dcphase;
    slc_sum rp = 0.0, ip = 0.0;
    if (dcp > EHL_DCP_MAX) SIMLEV_FAIL("interner Fehler: indicator_trend_mode: DCPeriod %d", (int) dcp);
    const double* sd = ts.data() + dcp * 51;
    const double* cd = tc.data() + dcp * 51;
    for (int64_t i = 0; i < dcp; ++i) {
      rp += sd[i] * H.sm[t - i];
      ip += cd[i] * H.sm[t - i];
    }
    if (std::fabs(ip) > 0) dcphase = sl_atan(rp / ip) * IND_EHL_R2D;
    else if (rp < 0) dcphase -= 90.0;
    else if (rp > 0) dcphase += 90.0;
    dcphase += 90.0;
    dcphase += 360.0 / H.sp;                          // Ausgleich der Verzögerung des gewichteten Mittels
    if (ip < 0) dcphase += 180.0;
    if (dcphase > EHL_PHASE_WRAP) dcphase -= 360.0;
    const double sine_a = sine, lead_a = lead;
    sine = sl_sin(dcphase * IND_EHL_D2R);
    lead = sl_sin((dcphase + 45.0) * IND_EHL_D2R);
    double trend = 1.0;
    if ((sine > lead && sine_a <= lead_a) || (sine < lead && sine_a >= lead_a)) { days = 0; trend = 0.0; }
    days += 1;
    if ((double) days < EHL_TREND_TAGE_ANTEIL * H.sp) trend = 0.0;
    const double dd = dcphase - alt;
    if (dd > EHL_TREND_PHASE_UNTEN * 360.0 / H.sp && dd < EHL_TREND_PHASE_OBEN * 360.0 / H.sp) trend = 0.0;
    if (tl != 0 && std::fabs((H.sm[t] - tl) / tl) >= EHL_TREND_ABSTAND) trend = 1.0;
    if (t >= na) out[t] = trend;
  }
}

// ---------------------------------------------------------------------------
// Ehlers-Filter
// ---------------------------------------------------------------------------

// Koeffizienten des Zweipols a = exp(-u), b = 2 a cos(th): c1 = 1 - b + a² stabil als (1 - a)² + 4 a sin²(th / 2)
struct ind_zweipol { double a, b, aa, c1; };
static ind_zweipol ind_zweipol_mk(double u, double th) {
  ind_zweipol z;
  z.a = sl_exp(-u);
  z.b = 2.0 * z.a * sl_cos(th);
  z.aa = z.a * z.a;
  const double e = -sl_expm1(-u), s = sl_sin(th / 2.0);
  z.c1 = e * e + 4.0 * z.a * (s * s);
  return z;
}
// Super Smoother bzw. Hochpass 2024: u = 1.414 · 3.14159 / P, th = 1.414 pi / P (D6)
static ind_zweipol ind_ss_koef(double P) { return ind_zweipol_mk(1.414 * 3.14159 / P, 1.414 * IND_EHL_PI / P); }

// Super Smoother von v (Eingabe u_t = (v_t + v_{t-1}) / 2) in Differenzform; Start: SS = v für t < 3 (Ehlers 2024)
static void ind_supersmoother(const double* v, int64_t len, double P, double* out) {
  const ind_zweipol z = ind_ss_koef(P);
  for (int64_t t = 0; t < len; ++t) {
    if (t < IND_EHL_START) { out[t] = v[t]; continue; }
    const double u = (v[t] + v[t - 1]) / 2.0;
    const double y1 = out[t - 1], y2 = out[t - 2];
    out[t] = y1 + (z.c1 * (u - y1) - z.aa * (y2 - y1));
  }
}

// Hochpass 2024 (Listing 3): c1 = (1 + c2 - c3) / 4 mit c2 = b, c3 = -a²; Start HP = 0 für t < 3
static void ind_highpass(const double* x, int64_t len, double P, double* out) {
  const ind_zweipol z = ind_ss_koef(P);
  const double c2 = z.b, c3 = -z.aa, c1 = ((1.0 + c2) - c3) / 4.0;
  for (int64_t t = 0; t < len; ++t) {
    if (t < IND_EHL_START) { out[t] = 0.0; continue; }
    const double d2 = (x[t] - x[t - 1]) - (x[t - 1] - x[t - 2]);
    out[t] = (c1 * d2 + c2 * out[t - 1]) + c3 * out[t - 2];
  }
}

// Hochpass mit alpha1 (Roofing 2014, Decycler 2015): t = 0.707 · 2 pi / P, alpha1 = (sin t - 2 sin²(t / 2)) / cos t
static void ind_hp_alpha1(const double* x, int64_t len, double P, double* out) {
  const double th = 0.707 * (2.0 * IND_EHL_PI) / P, s = sl_sin(th / 2.0);
  const double a1 = (sl_sin(th) - 2.0 * (s * s)) / sl_cos(th);
  const double h = 1.0 - a1 / 2.0, k0 = h * h, g = 1.0 - a1, k1 = 2.0 * g, k2 = g * g;
  for (int64_t t = 0; t < len; ++t) {
    if (t < IND_EHL_START) { out[t] = 0.0; continue; }
    const double d2 = (x[t] - x[t - 1]) - (x[t - 1] - x[t - 2]);
    out[t] = (k0 * d2 + k1 * out[t - 1]) - k2 * out[t - 2];
  }
}

// Butterworth: 2 Pole als Zweipol in Differenzform; 3 Pole als Kette aus einem Einpol (Pol c = a², Zähler (1 + z) / 2,
// Verstärkung 1 - c) und einem Zweipol (Zähler (1 + z)² / 4, Verstärkung 1 - b + c): gleiche Übertragungsfunktion
// wie die Rekursion dritter Ordnung, aber jede Stufe mit Gleichanteil 1 und ohne die Auslöschung der Koeffizienten
// dritter Ordnung (bei P = 250 relativ 3e-12 statt 2e-15). Start: Stufen = Kurs für t < 3
static void ind_butterworth(const double* x, int64_t len, double P, int poles, double* out) {
  if (poles == 2) {
    const ind_zweipol z = ind_ss_koef(P);
    for (int64_t t = 0; t < len; ++t) {
      if (t < IND_EHL_START) { out[t] = x[t]; continue; }
      const double u = x[t - 1] + ((x[t] - x[t - 1]) + (x[t - 2] - x[t - 1])) / 4.0;
      const double y1 = out[t - 1], y2 = out[t - 2];
      out[t] = y1 + (z.c1 * (u - y1) - z.aa * (y2 - y1));
    }
    return;
  }
  // a = exp(-3.14159 / P), b = 2 a cos(1.738 pi / P), c = a²
  const double u0 = 3.14159 / P;
  const ind_zweipol z = ind_zweipol_mk(u0, 1.738 * IND_EHL_PI / P);
  const double c = z.aa, g1 = -sl_expm1(-2.0 * u0);    // 1 - c
  std::vector<double> v((std::size_t) (len > 0 ? len : 1));
  for (int64_t t = 0; t < len; ++t) {
    if (t < IND_EHL_START) { v[(std::size_t) t] = x[t]; out[t] = x[t]; continue; }
    const double v1 = v[(std::size_t) (t - 1)], v2 = v[(std::size_t) (t - 2)];
    const double vt = v1 + g1 * ((x[t - 1] + (x[t] - x[t - 1]) / 2.0) - v1);
    v[(std::size_t) t] = vt;
    const double u = v1 + ((vt - v1) + (v2 - v1)) / 4.0;
    const double y1 = out[t - 1], y2 = out[t - 2];
    out[t] = y1 + (z.c1 * (u - y1) - c * (y2 - y1));
  }
}

// Gauß mit N Polen als Kette von N gleichen Einpolen y = y_1 + alpha (u - y_1) (gleiche Übertragungsfunktion
// alpha^N / (1 - (1 - alpha) z)^N wie Ehlers' Rekursion; die Rekursion N-ter Ordnung verliert bei großen P durch die
// Rundung ihrer Koeffizienten bis 1e-9 relativ, die Kette nicht). Start: alle Stufen = Kurs für t < 3
static void ind_gauss(const double* x, int64_t len, double P, int N, double* out) {
  const double w = 2.0 * IND_EHL_PI / P, s = sl_sin(w / 2.0);
  const double beta = (2.0 * (s * s)) / sl_expm1(sl_log(2.0) / (double) N);
  const double alpha = (2.0 * beta) / (beta + std::sqrt(beta * beta + 2.0 * beta));
  double st[4] = {0, 0, 0, 0};
  for (int64_t t = 0; t < len; ++t) {
    if (t < IND_EHL_START) {
      for (int k = 0; k < N; ++k) st[k] = x[t];
      out[t] = x[t];
      continue;
    }
    double u = x[t];
    for (int k = 0; k < N; ++k) {
      st[k] = st[k] + alpha * (u - st[k]);
      u = st[k];
    }
    out[t] = u;
  }
}

static void ind_bandpass(const double* x, int64_t len, double P, double delta, double* out) {
  const double beta = sl_cos(2.0 * IND_EHL_PI / P), phi = 4.0 * IND_EHL_PI * delta / P;
  const double cp = sl_cos(phi), sh = sl_sin(phi / 2.0);
  const double alpha = (1.0 - sl_sin(phi)) / cp;
  const double k0 = ((sl_sin(phi) - 2.0 * (sh * sh)) / cp) / 2.0;   // (1 - alpha) / 2 stabil
  const double k1 = beta * (1.0 + alpha);
  for (int64_t t = 0; t < len; ++t) {
    if (t < IND_EHL_START) { out[t] = 0.0; continue; }
    out[t] = (k0 * (x[t] - x[t - 2]) + k1 * out[t - 1]) - alpha * out[t - 2];
  }
}

static void ind_laguerre(const double* x, int64_t len, double g, double* out) {
  if (len <= 0) return;
  double l0 = x[0], l1 = x[0], l2 = x[0], l3 = x[0];   // Gleichgewicht
  const double a = 1.0 - g;
  out[0] = x[0];
  for (int64_t t = 1; t < len; ++t) {
    const double p0 = l0, p1 = l1, p2 = l2;
    l0 = p0 + a * (x[t] - p0);
    l1 = p0 + g * (l1 - l0);
    l2 = p1 + g * (l2 - l1);
    l3 = p2 + g * (l3 - l2);
    out[t] = l0 + ((2.0 * (l1 - l0) + 2.0 * (l2 - l0)) + (l3 - l0)) / 6.0;
  }
}

static void ind_kalman(const double* x, int64_t len, double q, double* out) {
  if (len <= 0) return;
  double a = x[0], p = 1.0 + q;                     // diffuser Start: a_{1|1} = x_1, p_2 = 1 + q
  out[0] = a;
  for (int64_t t = 1; t < len; ++t) {
    const double k = p / (p + 1.0);
    a = a + k * (x[t] - a);
    out[t] = a;
    p = k + q;
  }
}

// ---------------------------------------------------------------------------
// Center of Gravity
// ---------------------------------------------------------------------------

static void ind_cog(const double* x, int64_t len, int64_t n, double* out) {
  ind_fill_na(out, len);
  double vor = SIMLEV_NA;
  for (int64_t t = n - 1; t < len; ++t) {
    slc_sum num = 0.0, den = 0.0;
    for (int64_t i = 0; i < n; ++i) {
      num += (double) (i + 1) * x[t - i];
      den += x[t - i];
    }
    if (den != 0) vor = -num / den;                 // sonst Vorwert (Ehlers 2002; Sonderfallliste 9.1)
    out[t] = vor;
  }
}

// ---------------------------------------------------------------------------
// Verteilstelle, Regeln und Anlauf der Familien #6 - #9
// ---------------------------------------------------------------------------

static bool ind_ehl_abschnitt(const ind_meth* M, const double* p, const double* x, int64_t len, double* out) {
  switch (M->fam) {
  case IND_FAM_ADAPTIVE_MA:
    switch (M->method) {
    case IND_ADAPTIVE_MA_KAMA:
      ind_kama(x, len, (int64_t) p[IND_ADAPTIVE_MA_P_N], p[IND_ADAPTIVE_MA_P_FAST], p[IND_ADAPTIVE_MA_P_SLOW], out);
      return true;
    case IND_ADAPTIVE_MA_FRAMA: ind_frama(x, len, (int64_t) p[IND_ADAPTIVE_MA_P_N], out); return true;
    case IND_ADAPTIVE_MA_MAMA:
      ind_hilbert_familie(1, x, len, p[IND_ADAPTIVE_MA_P_FAST_LIMIT], p[IND_ADAPTIVE_MA_P_SLOW_LIMIT], out);
      return true;
    case IND_ADAPTIVE_MA_EHLERS: ind_hilbert_familie(2, x, len, NAN, NAN, out); return true;
    default: return false;
    }
  case IND_FAM_TREND_MODE: ind_hilbert_familie(3, x, len, NAN, NAN, out); return true;
  case IND_FAM_COG: ind_cog(x, len, (int64_t) p[IND_COG_P_N], out); return true;
  case IND_FAM_FILTER: {
    const double P = p[IND_FILTER_P_PERIOD];
    switch (M->method) {
    case IND_FILTER_SUPERSMOOTHER: ind_supersmoother(x, len, P, out); return true;
    case IND_FILTER_BUTTERWORTH: ind_butterworth(x, len, P, (int) p[IND_FILTER_P_POLES], out); return true;
    case IND_FILTER_GAUSS: ind_gauss(x, len, P, (int) p[IND_FILTER_P_POLES], out); return true;
    case IND_FILTER_HIGHPASS: ind_highpass(x, len, P, out); return true;
    case IND_FILTER_ULTIMATE:
      ind_highpass(x, len, P, out);
      for (int64_t t = 0; t < len; ++t) out[t] = x[t] - out[t];
      return true;
    case IND_FILTER_BANDPASS: ind_bandpass(x, len, P, p[IND_FILTER_P_BANDWIDTH], out); return true;
    case IND_FILTER_LAGUERRE: ind_laguerre(x, len, p[IND_FILTER_P_GAMMA], out); return true;
    case IND_FILTER_ROOFING: {
      std::vector<double> hp((std::size_t) len);
      ind_hp_alpha1(x, len, P, hp.data());
      ind_supersmoother(hp.data(), len, p[IND_FILTER_P_PERIOD2], out);
      return true;
    }
    case IND_FILTER_DECYCLER:
      ind_hp_alpha1(x, len, P, out);
      for (int64_t t = 0; t < len; ++t) out[t] = x[t] - out[t];
      return true;
    case IND_FILTER_KALMAN: ind_kalman(x, len, p[IND_FILTER_P_Q], out); return true;
    default: return false;
    }
  }
  default: return false;
  }
}

// Regeln zwischen Argumenten (wie die Hüllen mit den Meldungen i3b.*)
static void ind_ehl_regeln(const ind_meth* M, const double* p) {
  if (M->fam == IND_FAM_ADAPTIVE_MA) {
    if (M->method == IND_ADAPTIVE_MA_KAMA && p[IND_ADAPTIVE_MA_P_FAST] > p[IND_ADAPTIVE_MA_P_SLOW])
      SIMLEV_FAIL("interner Fehler: indicator_adaptive_ma: fast groesser als slow");
    if (M->method == IND_ADAPTIVE_MA_FRAMA && std::fmod(p[IND_ADAPTIVE_MA_P_N], 2.0) != 0)
      SIMLEV_FAIL("interner Fehler: indicator_adaptive_ma: n ungerade (frama)");
    if (M->method == IND_ADAPTIVE_MA_MAMA && p[IND_ADAPTIVE_MA_P_SLOW_LIMIT] > p[IND_ADAPTIVE_MA_P_FAST_LIMIT])
      SIMLEV_FAIL("interner Fehler: indicator_adaptive_ma: slow_limit groesser als fast_limit");
  }
  if (M->fam == IND_FAM_FILTER && M->method == IND_FILTER_BANDPASS &&
      !(EHL_BANDBREITE_FAKTOR * p[IND_FILTER_P_BANDWIDTH] < p[IND_FILTER_P_PERIOD]))
    SIMLEV_FAIL("interner Fehler: indicator_filter: bandwidth nicht kleiner als period / 8");
}

// Anlauf in Handelstagen (Zeilen bis zur ersten Ausgabe); -1: keine Familie dieses Kopfteils
static int64_t ind_ehl_anlauf(const ind_meth* M, const double* p) {
  switch (M->fam) {
  case IND_FAM_ADAPTIVE_MA:
    if (M->method == IND_ADAPTIVE_MA_MAMA) return IND_EHL_MAMA_NA + 1;
    if (M->method == IND_ADAPTIVE_MA_EHLERS) return IND_EHL_HT_NA + 1;
    return (int64_t) p[IND_ADAPTIVE_MA_P_N] + 1;
  case IND_FAM_TREND_MODE: return IND_EHL_HT_NA + 1;
  case IND_FAM_COG: return (int64_t) p[IND_COG_P_N];
  case IND_FAM_FILTER: return 1;
  default: return -1;
  }
}

}  // namespace ind
}  // namespace simlev

#endif
