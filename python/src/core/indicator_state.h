// core/indicator_state.h -- Familien Zustand und Drawdown der Indikatorbibliothek (seit 1.6.6): Parabolic SAR
// und Drawdown-Kennzahlen auf Schlusskursen (Treiber in indicator_core_impl.h).
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA, eingebunden nur von core/indicator_core_impl.h (Kopien wie alle geteilten
// Kerne, core/sync.py).
//
//   ind_sar          Parabolic SAR (Wilder 1978; Formelblatt §1.10, Start nach D7 wie TA-Lib/MetaStock) mit H = L = C
//                    auf einem lückenlosen Abschnitt: Richtung aus C_1 - C_0 (Rückgang: kurz, sonst lang), SAR_1 = C_0,
//                    EP = C_1, erste Ausgabe in Zeile 1. Je Zeile t: Umkehr, wenn der Kurs den SAR erreicht (lang:
//                    C_t <= SAR, kurz: C_t >= SAR; Gleichheit kehrt um); dann SAR = EP des alten
//                    Handels, begrenzt auf die Kurse von t - 1 und t, EP = C_t, AF = af_start. Ohne Umkehr: neues
//                    Extrem -> EP = C_t und eine Stufe mehr. Danach SAR_{t+1} = SAR + AF (EP - SAR), lang höchstens
//                    min(C_{t-1}, C_t), kurz mindestens max(C_{t-1}, C_t) (in der ersten Zeile gilt C_1 für beide, wie
//                    TA-Lib). AF = min(af_start + k af_step, af_max) mit k Stufen, korrekt gerundet (fehlerfreies
//                    Produkt und Summe; Formelblatt §1.10 Numerik: 0,02 + 9 · 0,02 ergibt genau 0,2, aufsummiert
//                    0,19999999999999998). Ausgabe sar (der in Zeile t geprüfte bzw. nach Umkehr neue SAR) und
//                    direction (1 lang, -1 kurz nach Zeile t). Ohne fma (Gleitkomma-Schalter); TA-Lib rechnet mit fma.
//   Drawdown (indicator_drawdown #32; Katalog §5.F, Formelblatt §1.23, Sonderfallliste 3.32).
//   Hoch M = laufendes Hoch (window = NULL) bzw. Hoch der letzten w Zeilen je Punkt (window = w):
//     depth          C / M - 1 (negativ als Anteil, am Hoch 0; Form wie signal_drawdown mit Vorzeichenwechsel)
//     duration       Handelstage seit dem letzten Hoch (C >= M zählt als neues Hoch; beim Fenster die jüngste Zeile
//                    des Höchstwerts, Sonderfallliste A10); NA-Handelstage zählen mit (32.2)
//     vix_fix        100 (1 - C / M) mit w = 22 (Williams; positiv in Prozent; = 0 - 100 depth Bit für
//                    Bit, am Hoch +0)
//     max            größter Drawdown der letzten n Zeilen, negativ: ohne window das Hoch nur aus dem
//                    Kennzahlfenster, MDD_t = min_j (C_j / max(C_{t-n+1} … C_j) - 1) (Formelblatt §1.23); mit window
//                    min der n letzten depth (Hoch je Punkt aus w Zeilen)
//     ulcer          sqrt(mean(R_j^2)) über die n letzten Zeilen (Martin & McCann 1989; Anteil wie result_analysis):
//                    ohne window R_j = C_j / M_j - 1 mit dem Hoch ab Fensterbeginn (Martin), mit window R_j = depth
//                    mit Hoch aus w Zeilen je Punkt (StockCharts bei w = n); Mittel wie R mean (sl_r_mean)
//                    Hoch 0 (nur Kurse 0 bisher): NA; Kurse < 0 prüfen die Hüllen.
//     Laufende Größen (Skizze §2.4 Ausnahme): depth und duration ohne window laufen über nicht endliche
//     Werte weiter, nur die Zeile ist NA (ind_dd_laufend). Ein NA beendet sonst den Abschnitt (Fenster laufen neu an).
//     max und ulcer ohne window: Hoch aus dem Kennzahlfenster (Formelblatt §1.23);
//     der Schalter DD_HOCH_LAUFEND und die Zweige des laufenden Hochs für max/ulcer sind seit 1.6.6
//     entfernt.
//
// Quellen: Wilder, J. W. (1978), New Concepts in Technical Trading Systems; TA-Lib ta_SAR.c (Startregel, gelesen in
// I0b); Martin, P., McCann, B. (1989), The Investor's Guide to Fidelity Funds; Williams, L. (2007), The VIX Fix, Active
// Trader; Katalog p165 IND §5.F; Formelblatt p166/I0 §1.10, §1.23. Eigene Umsetzung.
#ifndef SIMLEV_INDICATOR_STATE_H
#define SIMLEV_INDICATOR_STATE_H

namespace simlev {
namespace ind {

// ---------------------------------------------------------------------------
// Parabolic SAR
// ---------------------------------------------------------------------------

// fehlerfreies Produkt a * b = p + e (Dekker 1971, Teilung nach Veltkamp; ohne fma)
static inline void ind_two_prod(double a, double b, double& p, double& e) {
  p = a * b;
  const double c = 134217729.0;                    // 2^27 + 1
  const double ac = c * a, bc = c * b;
  const double ah = ac - (ac - a), al = a - ah;
  const double bh = bc - (bc - b), bl = b - bh;
  e = ((ah * bh - p) + ah * bl + al * bh) + al * bl;
}

// fehlerfreie Summe a + b = s + e (Knuth)
static inline void ind_two_sum(double a, double b, double& s, double& e) {
  s = a + b;
  const double z = s - a;
  e = (a - (s - z)) + (b - z);
}

// Beschleunigung nach k Stufen: start + k step korrekt gerundet (bis auf Doppelrundung in seltenen Fällen), höchstens mx
static inline double ind_sar_af(double start, double step, int64_t k, double mx) {
  if (k == 0) return start < mx ? start : mx;
  double p, ep, s, es;
  ind_two_prod((double) k, step, p, ep);
  ind_two_sum(start, p, s, es);
  const double af = s + (es + ep);
  return af < mx ? af : mx;
}

// out len x 2 (sar, direction)
static void ind_sar(const double* x, int64_t len, double af_start, double af_step, double af_max, double* out) {
  double* so = out;
  double* dir = out + len;
  ind_fill_na(out, 2 * len);
  if (len < 2) return;
  bool lang = !(x[0] - x[1] > 0);                 // -DM = C_0 - C_1 > 0: kurz; Gleichstand: lang (TA-Lib)
  double sar = x[0], ep = x[1];
  int64_t k = 0;
  double af = ind_sar_af(af_start, af_step, k, af_max);
  for (int64_t t = 1; t < len; ++t) {
    const double vor = t == 1 ? x[1] : x[t - 1];   // erste Zeile: Kurs der Zeile selbst (TA-Lib)
    const double c = x[t];
    if (lang) {
      if (c <= sar) {                              // Umkehr nach kurz (Gleichheit eingeschlossen)
        lang = false;
        sar = ep;
        if (sar < vor) sar = vor;
        if (sar < c) sar = c;
        so[t] = sar;
        dir[t] = -1.0;
        k = 0;
        af = ind_sar_af(af_start, af_step, k, af_max);
        ep = c;
        sar = sar + af * (ep - sar);
        if (sar < vor) sar = vor;
        if (sar < c) sar = c;
      } else {
        so[t] = sar;
        dir[t] = 1.0;
        if (c > ep) {
          ep = c;
          ++k;
          af = ind_sar_af(af_start, af_step, k, af_max);
        }
        sar = sar + af * (ep - sar);
        if (sar > vor) sar = vor;
        if (sar > c) sar = c;
      }
    } else {
      if (c >= sar) {                              // Umkehr nach lang
        lang = true;
        sar = ep;
        if (sar > vor) sar = vor;
        if (sar > c) sar = c;
        so[t] = sar;
        dir[t] = 1.0;
        k = 0;
        af = ind_sar_af(af_start, af_step, k, af_max);
        ep = c;
        sar = sar + af * (ep - sar);
        if (sar > vor) sar = vor;
        if (sar > c) sar = c;
      } else {
        so[t] = sar;
        dir[t] = -1.0;
        if (c < ep) {
          ep = c;
          ++k;
          af = ind_sar_af(af_start, af_step, k, af_max);
        }
        sar = sar + af * (ep - sar);
        if (sar < vor) sar = vor;
        if (sar < c) sar = c;
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Drawdown
// ---------------------------------------------------------------------------

static inline double ind_dd_tiefe(double c, double m) { return m > 0 ? c / m - 1.0 : SIMLEV_NA; }

// Hoch je Punkt aus den letzten w Zeilen mit Lage (jüngste Zeile bei Gleichstand): hoch[i], lage[i] ab i = w - 1
static void ind_dd_hoch_fenster(const double* x, int64_t len, int64_t w, double* hoch, int64_t* lage) {
  std::vector<int64_t> q((std::size_t) len);
  int64_t h = 0, e = 0;
  for (int64_t i = 0; i < len; ++i) {
    while (e > h && x[q[(std::size_t) (e - 1)]] <= x[i]) --e;
    q[(std::size_t) e++] = i;
    while (q[(std::size_t) h] < i - w + 1) ++h;
    if (i >= w - 1) {
      hoch[i] = x[q[(std::size_t) h]];
      lage[i] = q[(std::size_t) h];
    }
  }
}

// Kennzahl max bzw. ulcer über die n letzten Werte von d (NA davor oder bei NA im Fenster); d gültig ab s0
static void ind_dd_kennzahl(bool ulcer, const double* d, int64_t s0, int64_t len, int64_t n, double* out) {
  std::vector<double> q((std::size_t) n);
  for (int64_t t = s0 + n - 1; t < len; ++t) {
    bool ok = true;
    double mn = 0.0;
    for (int64_t j = 0; j < n && ok; ++j) {
      const double v = d[t - n + 1 + j];
      ok = !std::isnan(v);
      if (j == 0 || v < mn) mn = v;
      q[(std::size_t) j] = v * v;
    }
    if (!ok) continue;
    out[t] = ulcer ? std::sqrt(sl_r_mean(n, q.data())) : mn;
  }
}

// method 1 depth, 2 duration, 3 max, 4 ulcer, 5 vix_fix (Kennzahlen von indicator_drawdown) auf einem Abschnitt;
// w = Fenster des Hochs (0: ohne, nur max und ulcer mit Hoch aus dem Kennzahlfenster), n = Kennzahlfenster
static void ind_drawdown(int method, const double* x, int64_t len, int64_t w, int64_t n, double* out) {
  ind_fill_na(out, len);
  if (w > 0) {
    if (w > len) return;
    std::vector<double> hoch((std::size_t) len, SIMLEV_NA);
    std::vector<int64_t> lage((std::size_t) len, 0);
    ind_dd_hoch_fenster(x, len, w, hoch.data(), lage.data());
    if (method == 2) {
      for (int64_t i = w - 1; i < len; ++i)
        if (hoch[(std::size_t) i] > 0) out[i] = (double) (i - lage[(std::size_t) i]);
      return;
    }
    std::vector<double> d((std::size_t) len, SIMLEV_NA);
    for (int64_t i = w - 1; i < len; ++i) d[(std::size_t) i] = ind_dd_tiefe(x[i], hoch[(std::size_t) i]);
    if (method == 1) { for (int64_t i = 0; i < len; ++i) out[i] = d[(std::size_t) i]; return; }
    if (method == 5) {
      for (int64_t i = w - 1; i < len; ++i)
        if (hoch[(std::size_t) i] > 0) out[i] = 100.0 * (1.0 - x[i] / hoch[(std::size_t) i]);
      return;
    }
    ind_dd_kennzahl(method == 4, d.data(), w - 1, len, n, out);
    return;
  }
  // ohne window: max und ulcer mit dem Hoch ab Fensterbeginn (Formelblatt §1.23, Martin)
  if (method != 3 && method != 4) SIMLEV_FAIL("interner Fehler: indicator_drawdown: Methode %d ohne Fenster", method);
  if (n > len) return;
  std::vector<double> q((std::size_t) n);
  for (int64_t t = n - 1; t < len; ++t) {
    const int64_t s = t - n + 1;
    double m = x[s], mn = 0.0;
    bool ok = true;
    for (int64_t j = s; j <= t && ok; ++j) {
      if (x[j] > m) m = x[j];
      const double v = ind_dd_tiefe(x[j], m);
      ok = !std::isnan(v);
      if (j == s || v < mn) mn = v;
      q[(std::size_t) (j - s)] = v * v;
    }
    if (!ok) continue;
    out[t] = method == 4 ? std::sqrt(sl_r_mean(n, q.data())) : mn;
  }
}

// Laufende Größen über alle T Handelstage (fin[t] = 0: Zeile NA, Zustand bleibt; Skizze §2.4 Ausnahme): depth (1),
// duration (2)
static void ind_dd_laufend(int method, const double* x, const int32_t* fin, int64_t T, double* out) {
  bool hat = false;
  double m = 0.0;
  int64_t z = 0;
  for (int64_t t = 0; t < T; ++t) {
    if (!fin[t]) {
      if (hat) ++z;                                 // die Zeit vergeht auch ohne Kurs (32.2)
      out[t] = SIMLEV_NA;
      continue;
    }
    const double c = x[t];
    if (!hat || c >= m) { m = (!hat || c > m) ? c : m; z = 0; hat = true; } else ++z;
    out[t] = method == 2 ? (m > 0 ? (double) z : SIMLEV_NA) : ind_dd_tiefe(c, m);
  }
}

}  // namespace ind
}  // namespace simlev

#endif
