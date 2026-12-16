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
#ifndef SLK_IND_VOL_H
#define SLK_IND_VOL_H
#include "slk_ind_grund.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto IND_DW_TEILUNG_MAX = 0x1p995;   /* fehlerfreies Produkt nur für |Faktor| < 2^995 (Veltkamp) */
static constexpr auto IND_DW_MITTEL_EXP = 900;        /* Startmittel: Beträge ab 2^900 vorher verkleinert */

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

// Abstand Kurs - Mitte im flachen Lauf (Keltner, Mittel außer ema und wilder), in linearer Zeit. Läufe [a0, e] mit
// x_{a0} = ... = x_e = c; gebraucht wird ab[u] = -MA(x - c)_q für u = a0 + 1 ... e und q = u - lag >= s (s: erste
// Mitte). Die Zeilen q aller Läufe sind getrennt und steigen mit dem Lauf.

// Mittel mit endlichem Fenster: sma, wma, alma, hma, median sowie tillson_gd und tillson mit n = 1 (Kurs unverändert)
static bool ind_kc_mit_fenster(int ma, int64_t n) {
  return ma == IND_MA_SMA || ma == IND_MA_WMA || ma == IND_MA_ALMA || ma == IND_MA_HMA || ma == IND_MA_MEDIAN ||
         (n == 1 && (ma == IND_MA_TILLSON_GD || ma == IND_MA_TILLSON));
}

// Endliches Fenster: die Mitte in q hängt nur von x[q - W + 1 .. q] ab (W = n, hma n + floor(sqrt(n)) - 1). Liegt das
// Fenster ganz im Lauf (q >= a0 + W - 1), ist MA(x - c) = +0 wie in der Rechnung auf x - c (Summen ohne Wert ungleich
// 0 genau 0); sonst -MA(x - c) auf dem Ausschnitt ab q - W + 1 (Anlauf W - 1 Zeilen, Bausteine von indicator_ma).
// Je Lauf höchstens W - 1 gerechnete Zeilen und W - 1 Zeilen Vorlauf
static void ind_kc_fenster(int ma, const double* x, int64_t len, int64_t n, int64_t s, int64_t lag, double* ab) {
  const int64_t W = ma == IND_MA_HMA ? n + (int64_t) std::floor(std::sqrt((double) n)) - 1 : n;
  std::vector<double> y, my;
  for (int64_t t = 1; t < len;) {
    if (x[t] != x[t - 1]) { ++t; continue; }
    const int64_t a0 = t - 1;
    int64_t e = t;
    while (e + 1 < len && x[e + 1] == x[a0]) ++e;
    const int64_t qa = t - lag > s ? t - lag : s, qb = e - lag;
    const int64_t qz = qb < a0 + W - 2 ? qb : a0 + W - 2;    // letzte Zeile mit Fenster über den Laufbeginn hinaus
    if (qa <= qz) {
      const int64_t b0 = qa - W + 1 > 0 ? qa - W + 1 : 0, m1 = qz - b0 + 1;
      y.resize((std::size_t) m1); my.resize((std::size_t) m1);
      for (int64_t i = 0; i < m1; ++i) y[(std::size_t) i] = x[b0 + i] - x[a0];
      (void) ind_ma_seg(ma, y.data(), 0, m1, n, NAN, my.data());
      for (int64_t q = qa; q <= qz; ++q) ab[(std::size_t) (q + lag)] = -my[(std::size_t) (q - b0)];
    }
    for (int64_t q = qa > qz + 1 ? qa : qz + 1; q <= qb; ++q) ab[(std::size_t) (q + lag)] = -0.0;
    t = e + 1;
  }
}

// Doppelwort h + l (h = fl(h + l)) für ind_kc_kette: fehlerfreie Summe und fehlerfreies Produkt (ind_two_sum,
// ind_two_prod); Produkte mit |h| ab 2^995 ohne Teilung (Überlauf der Veltkamp-Konstante), dort ohne Restglied
struct ind_dw {
  double h, l;
};
static inline ind_dw ind_dw_norm(double s, double e) {
  ind_dw r;
  ind_two_sum(s, e, r.h, r.l);
  return r;
}
static inline ind_dw ind_dw_diff(double a, double b, int sk) {   // (a - b) 2^sk genau (ohne Unterlauf)
  ind_dw r;
  ind_two_sum(a, -b, r.h, r.l);
  return {std::ldexp(r.h, sk), std::ldexp(r.l, sk)};
}
static inline void ind_dw_prod(double a, double b, double& p, double& e) {
  if (std::fabs(a) < IND_DW_TEILUNG_MAX && std::fabs(b) < IND_DW_TEILUNG_MAX) ind_two_prod(a, b, p, e);
  else { p = a * b; e = 0.0; }
}
static inline ind_dw ind_dw_plus(ind_dw a, ind_dw b) {
  double s, e;
  ind_two_sum(a.h, b.h, s, e);
  return ind_dw_norm(s, e + (a.l + b.l));
}
static inline ind_dw ind_dw_mal(ind_dw a, double b) {
  double p, e;
  ind_dw_prod(a.h, b, p, e);
  return ind_dw_norm(p, e + a.l * b);
}
static inline ind_dw ind_dw_mal2(ind_dw a, ind_dw b) {
  double p, e;
  ind_dw_prod(a.h, b.h, p, e);
  return ind_dw_norm(p, e + (a.h * b.l + a.l * b.h));
}
static inline ind_dw ind_dw_durch(ind_dw a, double d) {
  const double q1 = a.h / d;
  double p, e, r, f;
  ind_dw_prod(q1, d, p, e);
  ind_two_sum(a.h, -p, r, f);
  return ind_dw_norm(q1, ((r + (f - e)) + a.l) / d);
}

// Mittel der Doppelwörter v nach der Summenregel (Summe und Korrektur über h und l); Beträge ab 2^900 vorher mit einer
// Zweierpotenz verkleinert (die Summe von n Werten bleibt endlich, wie das Mittel in long double)
static ind_dw ind_dw_mittel(const std::vector<ind_dw>& v) {
  double mx = 0.0;
  for (const ind_dw& w : v) mx = std::fmax(mx, std::fabs(w.h));
  int ex = 0;
  (void) std::frexp(mx, &ex);
  const int sk = ex > IND_DW_MITTEL_EXP ? IND_DW_MITTEL_EXP - ex - 32 : 0;
  double s = 0.0, c = 0.0;
  for (const ind_dw& w : v) {
    ind_neumaier(s, c, std::ldexp(w.h, sk));
    ind_neumaier(s, c, std::ldexp(w.l, sk));
  }
  const ind_dw m = ind_dw_durch(ind_dw_norm(s, c), (double) v.size());
  return {std::ldexp(m.h, -sk), std::ldexp(m.l, -sk)};
}

// Rekursive Mittel (dema, tema, tillson_gd, tillson, zlema) in einem Durchgang mit Doppelwort-Zuständen: Stufen der
// EMA-Kette bzw. der ZLEMA auf x - B_q, an gebrauchten Zeilen B_q = c (die Rechnung auf x - c), sonst B_q = x_q (bis
// zur ersten Mitte s fest B_s). Jede Stufe S ist linear in ihrer Eingabe: S(x - B') = S(x - B) - (B' - B) S(1); die
// Antwort auf die Eins läuft als zweiter Kanal mit (Gewichte a + b und Mittel der Rundung wegen nicht genau 1). Start
// wie ind_ema_stufe bzw. ind_zlema (Mittel der ersten n Eingaben nach der Summenregel, start = "first" erster Wert).
// Kanal 0 rechnet mit 2^sk (Zweierpotenz, genau), damit die Restglieder weder überlaufen noch subnormal werden.
// Gegenüber der Rechnung auf x - c in double: Abstand bis auf die Rundung des Ergebnisses, lineare Laufzeit
static void ind_kc_kette(int ma, const double* x, int64_t len, int64_t n, int64_t s, int64_t lag, double* ab) {
  std::vector<double> bz(x, x + len);
  std::vector<char> bed((std::size_t) len, 0);
  int64_t qmax = -1;
  for (int64_t t = 1; t < len;) {
    if (x[t] != x[t - 1]) { ++t; continue; }
    const int64_t a0 = t - 1;
    int64_t e = t;
    while (e + 1 < len && x[e + 1] == x[a0]) ++e;
    for (int64_t q = t - lag > s ? t - lag : s; q <= e - lag; ++q) {
      bz[(std::size_t) q] = x[a0];
      bed[(std::size_t) q] = 1;
      qmax = q;
    }
    t = e + 1;
  }
  if (qmax < 0) return;
  const ind_meth* M = finde(IND_FAM_MA, ma);
  double roh[IND_MA_NPAR], p[IND_MA_NPAR];
  for (int i = 0; i < IND_MA_NPAR; ++i) roh[i] = NAN;
  roh[IND_MA_P_N] = (double) n;
  parameter(M, roh, p);
  regeln(M, roh, p);
  const bool zl = ma == IND_MA_ZLEMA, frac = zl && p[IND_MA_P_ZLEMA_FORM] == 2;
  const int64_t ns = frac || p[IND_MA_P_START] == 1 ? n : 1;   // Werte für den Start einer Stufe
  int art = ma;
  double v = p[IND_MA_P_V];
  if (art == IND_MA_DEMA) { art = IND_MA_TILLSON_GD; v = 1.0; }
  const int k = zl ? 1 : art == IND_MA_TILLSON_GD ? 2 : art == IND_MA_TEMA ? 3 : 6;
  const double a = 2.0 / ((double) n + 1.0), b = 1.0 - a;
  const double v1 = 1.0 + v, v2 = v * v, v3 = v2 * v;
  const double c1 = -v3, c2 = 3.0 * v2 + 3.0 * v3, c3 = -6.0 * v2 - 3.0 * v - 3.0 * v3,
               c4 = 1.0 + 3.0 * v + v3 + 3.0 * v2;
  const int64_t L = (n - 1) / 2;
  const double zlag = ((double) n + 1.0) / 2.0;
  const double wt = std::fmod(zlag, 1.0), w1 = 1.0 - wt;
  const ind_dw eins = {1.0, 0.0};
  double mx = 0.0;                                   // Kanal 0 mit 2^sk: größter Kurs bis qmax in [1/2, 1)
  for (int64_t t = 0; t <= qmax; ++t) mx = std::fmax(mx, std::fabs(x[t]));
  int sk = 0;
  (void) std::frexp(mx, &sk);
  sk = -sk;
  ind_dw st[2][6];                                   // Kanal 0: Stufen auf x - B, Kanal 1: Antwort auf die Eins
  std::vector<ind_dw> puf[2][6];                     // Eingaben bis zum Start einer Stufe
  int64_t cnt[6] = {0, 0, 0, 0, 0, 0};
  bool lauf[6] = {false, false, false, false, false, false};
  for (int64_t t = 0; t <= qmax; ++t) {
    const double B = t <= s ? bz[(std::size_t) s] : bz[(std::size_t) t];
    if (t > s && B != bz[(std::size_t) (t - 1)]) {
      const ind_dw d = ind_dw_diff(B, bz[(std::size_t) (t - 1)], sk);
      for (int j = 0; j < k; ++j) {
        const ind_dw w = ind_dw_mal2(d, st[1][j]);
        st[0][j] = ind_dw_plus(st[0][j], {-w.h, -w.l});
      }
    }
    ind_dw in[2] = {ind_dw_diff(x[t], B, sk), eins};
    if (zl && !frac) {
      if (t < L) continue;
      in[0] = ind_dw_plus(ind_dw_mal(in[0], 2.0), ind_dw_diff(B, x[t - L], sk));   // 2 (x_t - B) - (x_{t-L} - B)
    } else if (frac && t >= n) {
      const int64_t loc = (int64_t) std::floor((double) t - zlag);
      const ind_dw z = ind_dw_plus(ind_dw_mal(ind_dw_diff(x[loc], B, sk), w1),
                                   ind_dw_mal(ind_dw_diff(x[loc + 1], B, sk), wt));
      in[0] = ind_dw_plus(ind_dw_mal(in[0], 2.0), {-z.h, -z.l});
    }
    bool gilt = true;
    for (int j = 0; j < k && gilt; ++j) {
      for (int c = 0; c < 2; ++c) {
        if (lauf[j]) {
          st[c][j] = ind_dw_plus(ind_dw_mal(in[c], a), ind_dw_mal(st[c][j], b));
        } else {
          puf[c][j].push_back(in[c]);
        }
      }
      if (!lauf[j]) {
        if (++cnt[j] < ns) { gilt = false; break; }
        for (int c = 0; c < 2; ++c) {
          st[c][j] = ind_dw_mittel(puf[c][j]);
          std::vector<ind_dw>().swap(puf[c][j]);
        }
        lauf[j] = true;
      }
      in[0] = st[0][j]; in[1] = st[1][j];
    }
    if (!gilt || t < s || !bed[(std::size_t) t]) continue;
    const ind_dw* e = st[0];
    ind_dw m;
    if (zl) m = e[0];
    else if (art == IND_MA_TILLSON_GD) m = ind_dw_plus(ind_dw_mal(e[0], v1), ind_dw_mal(e[1], -v));
    else if (art == IND_MA_TEMA) m = ind_dw_plus(ind_dw_plus(ind_dw_mal(e[0], 3.0), ind_dw_mal(e[1], -3.0)), e[2]);
    else
      m = ind_dw_plus(ind_dw_plus(ind_dw_plus(ind_dw_mal(e[5], c1), ind_dw_mal(e[4], c2)), ind_dw_mal(e[3], c3)),
                      ind_dw_mal(e[2], c4));
    ab[(std::size_t) (t + lag)] = -std::ldexp(m.h, -sk);
  }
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
  // verschiebungstreu: MA(x - c) = MA(x) - c); Mittel mit Fenster in ind_kc_fenster, die übrigen in ind_kc_kette
  std::vector<double> ab;
  if (method == IND_BANDS_KELTNER && s + lag < len) {
    ab.assign((std::size_t) len, NAN);
    if (ma == IND_MA_EMA || ma == IND_MA_WILDER) {
      const double b = ma == IND_MA_EMA ? 1.0 - 2.0 / ((double) n + 1.0) : 1.0 - 1.0 / (double) n;
      for (int64_t t = 1; t < len;) {
        if (x[t] != x[t - 1]) { ++t; continue; }
        const int64_t a0 = t - 1;
        int64_t e = t;
        while (e + 1 < len && x[e + 1] == x[a0]) ++e;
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
        t = e + 1;
      }
    } else if (ind_kc_mit_fenster(ma, n)) {
      ind_kc_fenster(ma, x, len, n, s, lag, ab.data());
    } else {
      ind_kc_kette(ma, x, len, n, s, lag, ab.data());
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
