// core/slk_ind_core.h
// Indikatorbibliothek (seit 1.6.6): Treiber, Abschnitte, Verteilung und Pruefung des Aufrufs,
// reine Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: eingebunden von r/src/b_gka.cpp und r/src/b_ind.cpp, von
// python/src/_ext_gka.cpp und python/src/_ext_ind.cpp (Modul simlev._ext) und von der C-ABI-Huelle core/cabi_gka.cpp
// und core/cabi_ind.cpp (Julia). Kanonisch in core/, Kopien ueber core/sync.py. Die Familien stehen in eigenen
// Kopfteilen: slk_ind_roll.h (Fenster), slk_ind_rec.h (Rekursion), seit 1.6.6 slk_ind_stat.h
// (Ordnungsstatistiken, Korrelation, Regression), seit 1.6.6 slk_ind_mom.h (Momentum, #10-#19) und slk_ind_vol.h
// (Volatilität, ATR, Bänder, Stopps, #20-#23), seit 1.6.6 slk_ind_trend.h (Ichimoku, Aroon, ADX, Effizienz,
// Sharpe) und slk_ind_state.h (SAR, Drawdown), seit 1.6.6 slk_ind_ehlers.h (#6-#9), seit 1.6.6
// slk_ind_persist.h (Hurst, DFA, Varianzquotient, Turbulenz), am Ende slk_ind_signal.h (seit 1.7.0: sig_volatility,
// rot_vol); Kennzahlen, Parameterplaetze, Standards und Bereiche erzeugt core/gen_indikatoren.py aus
// core/indikatoren.tsv in indicator_ids.h. Handelstage (trading_mask) stehen in slk_gka_handel.h.
//
// Einstieg:
//   run            Aufruf einer Methode: Pruefung von fam/method/n_par/n_out/k gegen indicator_ids.h, Standards fuer
//                  nicht gesetzte Plaetze (NaN), Bereiche; Handelstage als Schnitt der k Masken; Abschnitte aus endlichen
//                  Werten aller k Spalten (nicht endliche Werte beenden einen Abschnitt, Ausgabe dort NA, danach neu
//                  anlaufen); laufende Groessen (Methoden mit "laufend") ueber alle Handelstage mit Zustand ueber die
//                  Luecken; Nicht-Handelstage mit dem Vorwert (LOCF, vor dem ersten Handelstag NA)
//   Hilfen der Familien: finde, parameter, regeln, anlauf, abschnitt, laufend.
//
// Regeln: alle Rechnungen im Kern, auch abgeleitete Groessen (Gewichte der Rekursion, ppy); "nicht gesetzt"
// im Parameterfeld = jedes NaN; Ausgaben endlich oder NA (ein Bitmuster, simlev_na_real); Fehler sind interne Fehler
// (die Huellen pruefen vorher mit den Meldungen aus core/meldungen.tsv, Schluessel i1a.*).
#ifndef SLK_IND_CORE_H
#define SLK_IND_CORE_H

#include "slk_ind_grund.h"   /* Gleitkomma-Regeln, Einbindungen, Renditehilfen, Wirtsmakros */
#include "slk_ind_roll.h"
#include "slk_ind_rec.h"
#include "slk_ind_stat.h"
#include "slk_ind_trend.h"
#include "slk_ind_state.h"
#include "slk_ind_mom.h"
#include "slk_ind_vol.h"
#include "slk_ind_ehlers.h"
#include "slk_ind_persist.h"   // seit 1.6.6: Persistenz, Varianzquotient, Turbulenz
namespace simlev {
namespace ind {

// ---------------------------------------------------------------------------
// Aufruf einer Methode
// ---------------------------------------------------------------------------

// Laengen der Felder (geprueft in run vor jeder Arbeit): n_X = m k, n_trading = m k, n_day = m (je nullptr: 0),
// cap_out >= m n_out, cap_info >= 4 (info nullptr: 0); n_par ist die Laenge von par (geprueft gegen die Methode)
struct Call {
  int fam, method;
  int64_t n_X = 0;
  const double* X; int64_t m; int k;        // m x k Eingabespalten, spaltenweise (A5)
  int64_t n_trading = 0;
  const int32_t* trading;                   // m x k Masken 0/1 (je Spalte) oder nullptr (alle Zeilen)
  int64_t n_day = 0;
  const double* day;                        // m Tagesnummern oder nullptr (fuer ppy)
  const double* par; int n_par;             // Parameterfeld, NaN = nicht gesetzt
  int64_t cap_out = 0;
  double* out; int n_out;                   // m x n_out, spaltenweise
  int64_t cap_info = 0;
  double* info;                             // 4 Werte: Anlauf (Handelstage), laengster Abschnitt, ppy (NaN: ohne),
                                            // seit 1.6.6 Zeilen ohne Schwankung (indicator_sharpe; sonst 0)
};

// Seit 1.6.6 ohne die Probe Familie 0 (laufendes Maximum, von keinem Test genutzt)
static const ind_meth* finde(int fam, int method) {
  for (int i = 0; i < IND_N_METHODS; ++i)
    if (ind_methods[i].fam == fam && ind_methods[i].method == method) return &ind_methods[i];
  return nullptr;
}

// Parameter pruefen und Standards einsetzen ( Schritt 1); p hat n_par Plaetze
static void parameter(const ind_meth* M, const double* par, double* p) {
  for (int i = 0; i < M->n_par; ++i) {
    const ind_arg& a = M->args[i];
    double v = par[i];
    if (!a.gilt) {
      if (!std::isnan(v)) SIMLEV_FAIL("interner Fehler: %s: Platz %d gilt nicht fuer %s", M->funktion, i + 1, M->name);
      p[i] = NAN;
      continue;
    }
    if (std::isnan(v)) v = a.std;
    p[i] = v;
    if (std::isnan(v)) continue;   // Pflicht: Pruefung je Methode (regeln)
    bool ok = true;
    switch (a.typ) {
    case IND_T_GANZ:
    case IND_T_ZAHL:
      ok = (a.lo_offen ? v > a.lo : v >= a.lo) && (a.hi_offen ? v < a.hi : v <= a.hi) &&
           (a.typ != IND_T_GANZ || (v == std::floor(v) && std::fabs(v) <= 2147483647.0));   // seit 1.6.6: int
      break;
    case IND_T_WAHR: ok = (v == 0 || v == 1); break;
    case IND_T_AUSWAHL: ok = (v == std::floor(v) && v >= 1 && v <= a.n_werte); break;
    case IND_T_REIHE: ok = (v == 1); break;     // gesetzt: die Reihe ist die naechste Spalte von X (seit 1.6.6)
    default: ok = false;
    }
    if (!ok) SIMLEV_FAIL("interner Fehler: %s: Platz %d ausserhalb des Bereichs (%s)", M->funktion, i + 1, M->name);
  }
}

// Regeln zwischen Argumenten und Pflicht je Methode (wie die Huellen, dort mit Meldungen). roh = Plaetze vor den
// Standards: ema mit lambda und start = "first" verbietet ein gesetztes n; der Standard von n gilt
// dort nicht (Gewicht aus lambda, Start mit dem ersten Wert)
static void regeln(const ind_meth* M, const double* roh, double* p) {
  if (M->fam == IND_FAM_MA && M->method == IND_MA_EMA && !std::isnan(p[IND_MA_P_LAMBDA]) &&
      p[IND_MA_P_START] != 1) {
    if (!std::isnan(roh[IND_MA_P_N]))
      SIMLEV_FAIL("interner Fehler: indicator_ma: n passt nicht zu lambda mit start = first");
    p[IND_MA_P_N] = NAN;
  }
  // seit 1.6.6: zlema mit fractional_lag startet nur mit dem Mittel der ersten n Kurse (TTR; Meldung i1b.zlema_first)
  if (M->fam == IND_FAM_MA && M->method == IND_MA_ZLEMA && p[IND_MA_P_ZLEMA_FORM] == 2 && p[IND_MA_P_START] != 1)
    SIMLEV_FAIL("interner Fehler: indicator_ma: start = first passt nicht zu zlema_form = fractional_lag");
  // seit 1.6.6: indicator_sar mit af_start <= af_max (Sonderfallliste 24.4; Meldung i3a.af_max)
  if (M->fam == IND_FAM_SAR && p[IND_SAR_P_AF_START] > p[IND_SAR_P_AF_MAX])
    SIMLEV_FAIL("interner Fehler: indicator_sar: af_start groesser als af_max");
  // seit 1.6.6 (Meldungen i2.* der Huellen): schnell < langsam, skip < n, williams ungeglaettet
  if ((M->fam == IND_FAM_MACD && !(p[IND_MACD_P_FAST] < p[IND_MACD_P_SLOW])) ||
      (M->fam == IND_FAM_SCHAFF && !(p[IND_SCHAFF_P_FAST] < p[IND_SCHAFF_P_SLOW])))
    SIMLEV_FAIL("interner Fehler: %s: fast muss kleiner als slow sein", M->funktion);
  if (M->fam == IND_FAM_ROC && !std::isnan(p[IND_ROC_P_SKIP]) && !(p[IND_ROC_P_SKIP] < p[IND_ROC_P_N]))
    SIMLEV_FAIL("interner Fehler: indicator_roc: skip muss kleiner als n sein");
  // seit 1.7.1: Glättung nur mit accel, ma nur mit smooth (Meldungen i2.roc_smooth, i2.roc_ma der Hüllen)
  if (M->fam == IND_FAM_ROC && std::isnan(p[IND_ROC_P_ACCEL]) && !std::isnan(p[IND_ROC_P_SMOOTH]))
    SIMLEV_FAIL("interner Fehler: indicator_roc: smooth nur mit accel");
  if (M->fam == IND_FAM_ROC && std::isnan(p[IND_ROC_P_SMOOTH]) && !std::isnan(roh[IND_ROC_P_MA]))
    SIMLEV_FAIL("interner Fehler: indicator_roc: ma nur mit smooth");
  if (M->fam == IND_FAM_STOCHASTIC && M->method == IND_STOCHASTIC_WILLIAMS && p[IND_STOCHASTIC_P_SMOOTH_K] != 1)
    SIMLEV_FAIL("interner Fehler: indicator_stochastic: williams nur mit smooth_k = 1");
  ind_ehl_regeln(M, p);   // seit 1.6.6 (Meldungen i3b.* der Huellen)
  for (int i = 0; i < M->n_par; ++i)
    if (M->args[i].pflicht && std::isnan(p[i]))
      SIMLEV_FAIL("interner Fehler: %s: Platz %d (Pflicht) fehlt (%s)", M->funktion, i + 1, M->name);
}

// Anlauf der Methode in Handelstagen (fuer den Hinweis "nur NA" der Huellen)
static int64_t anlauf(const ind_meth* M, const double* p) {
  switch (M->fam) {
  case IND_FAM_ROLLING: return (int64_t) p[IND_ROLLING_P_N];
  case IND_FAM_QUANTILE:
    return (int64_t) p[IND_QUANTILE_P_N] + (M->method == IND_QUANTILE_PERCENT_RANK && p[IND_QUANTILE_P_CURRENT] == 2);
  case IND_FAM_CORRELATION: return (int64_t) p[IND_CORRELATION_P_N];
  case IND_FAM_REGRESSION: return (int64_t) p[IND_REGRESSION_P_N];
  case IND_FAM_MA: {
    const int64_t n = std::isnan(p[IND_MA_P_N]) ? 1 : (int64_t) p[IND_MA_P_N];
    const bool sma = p[IND_MA_P_START] == 1;
    switch (M->method) {
    case IND_MA_EMA: case IND_MA_WILDER: return sma ? n : 1;
    case IND_MA_DEMA: case IND_MA_TILLSON_GD: return n == 1 ? 1 : sma ? 2 * n - 1 : 1;
    case IND_MA_TEMA: return sma ? 3 * n - 2 : 1;
    case IND_MA_TILLSON: return n == 1 ? 1 : sma ? 6 * n - 5 : 1;
    case IND_MA_HMA: return n + (int64_t) std::floor(std::sqrt((double) n)) - 1;
    case IND_MA_ZLEMA:
      if (p[IND_MA_P_ZLEMA_FORM] == 2) return n;
      return (n - 1) / 2 + (sma ? n : 1);
    default: return n;                         // sma, wma, alma, median
    }
  }
  // seit 1.6.6
  case IND_FAM_SAR: return 2;
  case IND_FAM_ICHIMOKU: {
    double a = p[IND_ICHIMOKU_P_TENKAN];
    if (p[IND_ICHIMOKU_P_KIJUN] < a) a = p[IND_ICHIMOKU_P_KIJUN];
    if (p[IND_ICHIMOKU_P_SENKOU] < a) a = p[IND_ICHIMOKU_P_SENKOU];
    return (int64_t) a;
  }
  case IND_FAM_AROON: return (int64_t) p[IND_AROON_P_N] + 1;
  case IND_FAM_ADX: return (int64_t) p[IND_ADX_P_N] + 1;
  case IND_FAM_EFFICIENCY: return (int64_t) p[IND_EFFICIENCY_P_N] + 1;
  case IND_FAM_SHARPE: return (int64_t) p[IND_SHARPE_P_N] + 1;
  case IND_FAM_DRAWDOWN: {
    const double w = p[IND_DRAWDOWN_P_WINDOW];
    if (M->method == IND_DRAWDOWN_MAX || M->method == IND_DRAWDOWN_ULCER) {
      const int64_t n = (int64_t) p[IND_DRAWDOWN_P_N];
      return std::isnan(w) ? n : (int64_t) w + n - 1;
    }
    return std::isnan(w) ? 1 : (int64_t) w;
  }
  // seit 1.6.6 (slk_ind_mom.h, slk_ind_vol.h)
  case IND_FAM_DISTANCE: case IND_FAM_MACD: case IND_FAM_TRIX: case IND_FAM_ROC: case IND_FAM_RSI:
  case IND_FAM_STOCHASTIC: case IND_FAM_CONNORS_RSI: case IND_FAM_TSI: case IND_FAM_CCI: case IND_FAM_SCHAFF:
    return ind_mom_anlauf(M, p);
  case IND_FAM_VOLATILITY: case IND_FAM_ATR: case IND_FAM_BANDS: case IND_FAM_STOP: return ind_vol_anlauf(M, p);
  case IND_FAM_ADAPTIVE_MA: case IND_FAM_FILTER: case IND_FAM_TREND_MODE: case IND_FAM_COG: return ind_ehl_anlauf(M, p);
  case IND_FAM_PERSISTENCE: case IND_FAM_VARIANCE_RATIO: case IND_FAM_TURBULENCE: return ind_persist_anlauf(M, p);
  default: return 1;
  }
}

// laufende Groesse ( Ausnahme): Merkmal der Methode oder cumulative = TRUE (seit 1.6.6)
static bool ist_laufend(const ind_meth* M, const double* p) {
  // seit 1.6.6: indicator_drawdown nur ohne window (laufendes Hoch; max und ulcer nie laufend,
  // seit 1.6.6 ohne den Schalter DD_HOCH_LAUFEND)
  if (M->fam == IND_FAM_DRAWDOWN) return std::isnan(p[IND_DRAWDOWN_P_WINDOW]) && M->laufend;
  if (M->laufend) return true;
  return M->fam == IND_FAM_ROLLING && p[IND_ROLLING_P_CUMULATIVE] == 1;
}

// log = TRUE bzw. clenow (seit 1.6.6): Logarithmus der k Spalten eines Abschnitts (Kurse > 0 pruefen die Huellen; sonst
// NaN/-Inf, die als NA ausgehen)
static bool mit_log(const ind_meth* M, const double* p) {
  return M->fam == IND_FAM_REGRESSION && (M->method == IND_REGRESSION_CLENOW || p[IND_REGRESSION_P_LOG] == 1);
}

// Familienkern auf einem Abschnitt: x len x k (spaltenweise, ld = len), out len x n_out; flach zaehlt Zeilen ohne
// Schwankung (seit 1.6.6, indicator_sharpe; auch Persistenz, Varianzquotient, Turbulenz)
static void abschnitt(const ind_meth* M, const double* p, const double* x, int64_t len, int k, double* out,
                      int64_t* flach) {
  switch (M->fam) {
  case IND_FAM_ROLLING: {
    const int64_t n = (int64_t) p[IND_ROLLING_P_N];
    const bool sample = p[IND_ROLLING_P_SAMPLE] == 1;
    switch (M->method) {
    case IND_ROLLING_SUM: ind_roll_sum(x, len, n, out); return;
    case IND_ROLLING_MEAN: ind_roll_mean(x, len, n, out); return;
    case IND_ROLLING_MIN: ind_roll_min(x, len, n, out); return;
    case IND_ROLLING_MAX: ind_roll_max(x, len, n, out); return;
    case IND_ROLLING_RANGE: ind_roll_range(x, len, n, out); return;
    case IND_ROLLING_VAR: ind_roll_var(x, len, n, sample, out); return;
    case IND_ROLLING_SD: ind_roll_sd(x, len, n, sample, out); return;
    case IND_ROLLING_ZSCORE: ind_roll_zscore(x, len, n, sample, out); return;
    case IND_ROLLING_WILDER_SUM: ind_wilder_sum(x, len, n, out); return;
    default: break;
    }
    break;
  }
  case IND_FAM_QUANTILE:
    ind_ordnung_fenster(M->method, x, len, (int64_t) p[IND_QUANTILE_P_N], p[IND_QUANTILE_P_PROB],
                        p[IND_QUANTILE_P_CONSTANT], p[IND_QUANTILE_P_TIES] == 1, p[IND_QUANTILE_P_CURRENT] == 1, out);
    return;
  case IND_FAM_CORRELATION:
    ind_correlation(x, x + len, len, (int64_t) p[IND_CORRELATION_P_N], M->method == IND_CORRELATION_COV, out);
    return;
  case IND_FAM_REGRESSION: {
    const int64_t n = (int64_t) p[IND_REGRESSION_P_N];
    if (mit_log(M, p)) {
      std::vector<double> lx((std::size_t) (len * k));
      for (int64_t i = 0; i < len * k; ++i) lx[(std::size_t) i] = sl_log(x[i]);
      ind_regression(M->method, lx.data(), k > 1 ? lx.data() + len : nullptr, len, n, p[IND_REGRESSION_P_PPY], out);
    } else {
      ind_regression(M->method, x, k > 1 ? x + len : nullptr, len, n, p[IND_REGRESSION_P_PPY], out);
    }
    return;
  }
  case IND_FAM_MA: {
    const int64_t n = std::isnan(p[IND_MA_P_N]) ? 1 : (int64_t) p[IND_MA_P_N];
    switch (M->method) {
    case IND_MA_SMA: ind_roll_mean(x, len, n, out); return;
    case IND_MA_WMA: ind_wma(x, len, n, out); return;
    case IND_MA_ALMA: ind_alma(x, len, n, p[IND_MA_P_OFFSET], p[IND_MA_P_SIGMA], out); return;
    case IND_MA_DEMA: case IND_MA_TEMA: case IND_MA_TILLSON_GD: case IND_MA_TILLSON:
      ind_ma_kette(M->method, x, len, n, p[IND_MA_P_START] == 1, p[IND_MA_P_V], out);
      return;
    case IND_MA_HMA: ind_hma(x, len, n, out); return;
    case IND_MA_ZLEMA: ind_zlema(x, len, n, p[IND_MA_P_START] == 1, p[IND_MA_P_ZLEMA_FORM] == 2, out); return;
    case IND_MA_MEDIAN: ind_ordnung_fenster(1, x, len, n, NAN, NAN, false, true, out); return;
    case IND_MA_EMA:
    case IND_MA_WILDER: {
      const bool sma = p[IND_MA_P_START] == 1;
      const double n = p[IND_MA_P_N];
      double a, b;
      if (M->method == IND_MA_WILDER) { b = 1.0 - 1.0 / n; a = 1.0 - b; }
      else if (!std::isnan(p[IND_MA_P_LAMBDA])) { b = p[IND_MA_P_LAMBDA]; a = 1.0 - b; }
      else { a = 2.0 / (n + 1.0); b = 1.0 - a; }
      ind_ema_pass(x, len, a, b, sma, sma ? (int64_t) n : 1, out);
      return;
    }
    default: break;
    }
    break;
  }
  // seit 1.6.6 (slk_ind_trend.h, slk_ind_state.h)
  case IND_FAM_SAR:
    ind_sar(x, len, p[IND_SAR_P_AF_START], p[IND_SAR_P_AF_STEP], p[IND_SAR_P_AF_MAX], out);
    return;
  case IND_FAM_ICHIMOKU:
    ind_ichimoku(x, len, (int64_t) p[IND_ICHIMOKU_P_TENKAN], (int64_t) p[IND_ICHIMOKU_P_KIJUN],
                 (int64_t) p[IND_ICHIMOKU_P_SENKOU], out);
    return;
  case IND_FAM_AROON: ind_aroon(x, len, (int64_t) p[IND_AROON_P_N], out); return;
  case IND_FAM_ADX: ind_adx(x, len, (int64_t) p[IND_ADX_P_N], out); return;
  case IND_FAM_EFFICIENCY: ind_efficiency(M->method, x, len, (int64_t) p[IND_EFFICIENCY_P_N], out); return;
  case IND_FAM_SHARPE:
    ind_sharpe(M->method, x, len, (int64_t) p[IND_SHARPE_P_N], p[IND_SHARPE_P_RF], p[IND_SHARPE_P_PPY], out, flach);
    return;
  case IND_FAM_DRAWDOWN: {
    const double w = p[IND_DRAWDOWN_P_WINDOW];
    const double n = p[IND_DRAWDOWN_P_N];
    ind_drawdown(M->method, x, len, std::isnan(w) ? 0 : (int64_t) w, std::isnan(n) ? 0 : (int64_t) n, out);
    return;
  }
  // seit 1.6.6: Momentum (slk_ind_mom.h), Volatilitaet, Baender, Stopps (slk_ind_vol.h)
  case IND_FAM_DISTANCE: case IND_FAM_MACD: case IND_FAM_TRIX: case IND_FAM_ROC: case IND_FAM_RSI:
  case IND_FAM_STOCHASTIC: case IND_FAM_CONNORS_RSI: case IND_FAM_TSI: case IND_FAM_CCI: case IND_FAM_SCHAFF:
    if (ind_mom_abschnitt(M, p, x, len, out, flach)) return;
    break;
  case IND_FAM_VOLATILITY: case IND_FAM_ATR: case IND_FAM_BANDS: case IND_FAM_STOP:
    if (ind_vol_abschnitt(M, p, x, len, out)) return;
    break;
  case IND_FAM_ADAPTIVE_MA: case IND_FAM_FILTER: case IND_FAM_TREND_MODE: case IND_FAM_COG:   // seit 1.6.6
    if (ind_ehl_abschnitt(M, p, x, len, out)) return;
    break;
  case IND_FAM_PERSISTENCE: case IND_FAM_VARIANCE_RATIO: case IND_FAM_TURBULENCE:   // seit 1.6.6 (slk_ind_persist.h)
    if (ind_persist_abschnitt(M, p, x, len, k, out, flach)) return;
    break;
  default: break;
  }
  SIMLEV_FAIL("interner Fehler: %s: Methode %s noch nicht umgesetzt", M->funktion, M->name);
}

// Laufende Groesse ueber alle T Handelstage: fin[t] = 1, wenn alle k Werte endlich sind; Zeilen ohne endliche Werte NA,
// der Zustand laeuft weiter ( Ausnahme)
static void laufend(const ind_meth* M, const double* p, const double* x, const int32_t* fin, int64_t T, double* out) {
  if (M->fam == IND_FAM_ROLLING) {             // cumulative = TRUE (sum, mean, min, max; seit 1.6.6)
    const int st = M->method == IND_ROLLING_SUM ? 1 : M->method == IND_ROLLING_MEAN ? 2 :
                   M->method == IND_ROLLING_MIN ? 3 : 4;
    ind_cumulative(st, x, fin, T, (int64_t) p[IND_ROLLING_P_N], out);
    return;
  }
  if (M->fam == IND_FAM_DRAWDOWN) {            // seit 1.6.6: laufendes Hoch (depth, duration)
    ind_dd_laufend(M->method, x, fin, T, out);
    return;
  }
  SIMLEV_FAIL("interner Fehler: %s: Methode %s noch nicht umgesetzt", M->funktion, M->name);
}

// Ausgaben endlich oder NA (Sonderfallliste A9): jedes nicht endliche Ergebnis wird NA (ein Bitmuster)
static void endlich_oder_na(double* y, int64_t len) {
  for (int64_t i = 0; i < len; ++i) if (!std::isfinite(y[i])) y[i] = SIMLEV_NA;
}

static void run(const Call& c) {
  const ind_meth* M = finde(c.fam, c.method);
  if (M == nullptr) SIMLEV_FAIL("interner Fehler: indicator: Kennzahl %d/%d unbekannt", c.fam, c.method);
  if (c.n_par != M->n_par || c.n_out != M->n_out || c.k < 1 || c.m < 0)
    SIMLEV_FAIL("interner Fehler: %s: Abmessungen passen nicht (%s: n_par %d, n_out %d, k %d)", M->funktion, M->name,
                c.n_par, c.n_out, c.k);
  if (!M->umgesetzt) SIMLEV_FAIL("interner Fehler: %s: Methode %s noch nicht umgesetzt", M->funktion, M->name);
  {
    const int64_t mk = handel_prod_("ind::run", "X", c.m, c.k), mo = handel_prod_("ind::run", "out", c.m, c.n_out);
    handel_len_("ind::run", "X", c.n_X, mk);
    handel_len_("ind::run", "trading", c.n_trading, c.trading != nullptr ? mk : 0);
    handel_len_("ind::run", "day", c.n_day, c.day != nullptr ? c.m : 0);
    handel_cap_("ind::run", "out", c.cap_out, mo);
    if (c.info == nullptr) handel_len_("ind::run", "info", c.cap_info, 0);
    else handel_cap_("ind::run", "info", c.cap_info, 4);
  }
  std::vector<double> p((std::size_t) (M->n_par > 0 ? M->n_par : 1));
  parameter(M, c.par, p.data());
  regeln(M, c.par, p.data());
  // Spalten: x und je gesetztem Argument vom Typ Reihe (y) eine weitere (seit 1.6.6; M->k = 0: beliebig viele)
  if (M->k > 0) {
    int kerw = 1;
    for (int i = 0; i < M->n_par; ++i) kerw += M->args[i].typ == IND_T_REIHE && p[i] == 1;
    if (c.k != kerw)
      SIMLEV_FAIL("interner Fehler: %s: Abmessungen passen nicht (%s: k %d statt %d)", M->funktion, M->name, c.k, kerw);
  }
  const int64_t m = c.m;
  const int k = c.k, no = c.n_out;
  tage_pruefen(c.day, m);
  // Handelstage: Schnitt der k Masken (A4). Ohne Maske sind alle Zeilen Handelstage: dann rechnet der Kern ohne Kopie
  // auf X und schreibt direkt nach out (gleiche Bits, nur weniger Speicherwege)
  const bool alle = c.trading == nullptr;
  std::vector<int64_t> rows;
  if (!alle) {
    rows.reserve((std::size_t) m);
    for (int64_t r = 0; r < m; ++r) {
      bool ok = true;
      for (int j = 0; j < k && ok; ++j) ok = c.trading[r + (int64_t) j * m] != 0;
      if (ok) rows.push_back(r);
    }
  }
  const int64_t T = alle ? m : (int64_t) rows.size();
  std::vector<double> xbuf, ybuf;
  if (!alle) {
    xbuf.resize((std::size_t) (T * k));
    for (int j = 0; j < k; ++j)
      for (int64_t t = 0; t < T; ++t) xbuf[(std::size_t) (t + j * T)] = c.X[rows[(std::size_t) t] + (int64_t) j * m];
    ybuf.assign((std::size_t) (T * no), SIMLEV_NA);
  } else {
    for (int64_t i = 0; i < m * no; ++i) c.out[i] = SIMLEV_NA;
  }
  const double* xt = alle ? c.X : xbuf.data();     // T x k
  double* yt = alle ? c.out : ybuf.data();          // T x n_out
  std::vector<int32_t> fin((std::size_t) T);
  for (int64_t t = 0; t < T; ++t) {
    bool f = true;
    for (int j = 0; j < k && f; ++j) f = std::isfinite(xt[t + (int64_t) j * T]);
    fin[(std::size_t) t] = f;
  }
  // ppy: nur fuer Methoden mit Argument ppy, wenn nicht gesetzt
  double ppy = NAN;
  if (M->ppy_platz >= 0) {
    ppy = p[(std::size_t) M->ppy_platz];
    if (std::isnan(ppy)) {
      if (c.day == nullptr) SIMLEV_FAIL("interner Fehler: %s: ppy ohne Tagesnummern", M->funktion);
      std::vector<double> dt((std::size_t) T);
      for (int64_t t = 0; t < T; ++t) dt[(std::size_t) t] = c.day[alle ? t : rows[(std::size_t) t]];
      ppy = ppy_aus_tagen(dt.data(), fin.data(), T);
      if (std::isnan(ppy)) SIMLEV_FAIL("interner Fehler: %s: ppy nicht bestimmbar", M->funktion);
      p[(std::size_t) M->ppy_platz] = ppy;
    }
  }
  // Abschnitte bzw. laufende Groesse
  int64_t laengster = 0, flach = 0;
  if (M->fam == IND_FAM_ROC && p[IND_ROC_P_UNIT] == 3) {
    // seit 1.6.6: Aenderungsrate in Kalendermonaten ueber die Tagesnummern aller Handelstage (unit = "days" zaehlt
    // Handelstage und geht den Weg der Abschnitte wie "rows")
    if (c.day == nullptr) SIMLEV_FAIL("interner Fehler: indicator_roc: Kalendereinheit ohne Tagesnummern");
    std::vector<double> dt((std::size_t) T);
    for (int64_t t = 0; t < T; ++t) dt[(std::size_t) t] = c.day[alle ? t : rows[(std::size_t) t]];
    if (std::isnan(p[IND_ROC_P_ACCEL]))
      ind_roc_kalender(M->method, xt, dt.data(), fin.data(), T, (int64_t) p[IND_ROC_P_N],
                       std::isnan(p[IND_ROC_P_SKIP]) ? 0 : (int64_t) p[IND_ROC_P_SKIP], yt, &laengster);
    else                                               // seit 1.7.1: Beschleunigung (experimentell)
      ind_roc_kalender_accel(M->method, xt, dt.data(), fin.data(), T, (int64_t) p[IND_ROC_P_N],
                             std::isnan(p[IND_ROC_P_SKIP]) ? 0 : (int64_t) p[IND_ROC_P_SKIP],
                             (int64_t) p[IND_ROC_P_ACCEL],
                             std::isnan(p[IND_ROC_P_SMOOTH]) ? 0 : (int64_t) p[IND_ROC_P_SMOOTH],
                             ind_roc_ma(p[IND_ROC_P_MA]), yt, &laengster);
    endlich_oder_na(yt, T * no);
  } else if (ist_laufend(M, p.data())) {
    for (int64_t s = 0; s < T;) {
      if (!fin[(std::size_t) s]) { ++s; continue; }
      int64_t e = s;
      while (e < T && fin[(std::size_t) e]) ++e;
      if (e - s > laengster) laengster = e - s;
      s = e;
    }
    laufend(M, p.data(), xt, fin.data(), T, yt);
    endlich_oder_na(yt, T * no);   // seit 1.6.6: auch hier A9 (cumulative bei Ueberlauf NA statt NaN)
  } else {
    // je Abschnitt: k = 1 ohne Kopie der Eingabe, n_out = 1 ohne Kopie der Ausgabe
    std::vector<double> xs, ys;
    for (int64_t s = 0; s < T;) {
      if (!fin[(std::size_t) s]) { ++s; continue; }
      int64_t e = s;
      while (e < T && fin[(std::size_t) e]) ++e;
      const int64_t len = e - s;
      if (len > laengster) laengster = len;
      const double* xa = xt + s;
      if (k > 1) {
        xs.assign((std::size_t) (len * k), 0.0);
        for (int j = 0; j < k; ++j)
          for (int64_t t = 0; t < len; ++t) xs[(std::size_t) (t + j * len)] = xt[s + t + (int64_t) j * T];
        xa = xs.data();
      }
      double* ya = yt + s;
      if (no > 1) {
        ys.assign((std::size_t) (len * no), SIMLEV_NA);
        ya = ys.data();
      }
      abschnitt(M, p.data(), xa, len, k, ya, &flach);
      for (int j = 0; j < no; ++j)
        for (int64_t t = 0; t < len; ++t) {
          double v = ya[t + (int64_t) j * len];
          if (!std::isfinite(v)) v = SIMLEV_NA;   // Ausgaben endlich oder NA (Sonderfallliste A9)
          yt[s + t + (int64_t) j * T] = v;
        }
      s = e;
    }
  }
  // seit 1.7.1: Beschleunigung einer Reihe ohne Schwankung (die eine Prüfung sl_num_flach_kurse auf den Kursen der
  // Handelstage, core/slc_gnu_num.h) ist bei return, log und sign mathematisch 0 (feste Wachstumsrate: M konstant); die
  // Rechnung gäbe dort Rundungsrauschen mit zufälligem Vorzeichen, daher genau 0 an allen Zeilen mit Wert und flach = 1
  // (Hinweis k.flach_hinweis der Hüllen). diff (Kurseinheiten) ist bei fester Wachstumsrate nicht 0 und bleibt
  if (M->fam == IND_FAM_ROC && !std::isnan(p[IND_ROC_P_ACCEL]) && M->method != IND_ROC_DIFF && T > 0) {
    std::vector<double> w((std::size_t) T);
    if (sl_num_flach_kurse(T, xt, w.data())) {
      for (int64_t t = 0; t < T; ++t) if (!std::isnan(yt[t])) yt[t] = 0.0;
      flach = 1;
    }
  }
  // Verteilen: Handelstage aus yt, Nicht-Handelstage mit dem Vorwert (LOCF), vor dem ersten Handelstag NA
  if (!alle)
    for (int j = 0; j < no; ++j) {
      double* o = c.out + (int64_t) j * m;
      int64_t t = 0;
      double vor = SIMLEV_NA;
      for (int64_t r = 0; r < m; ++r) {
        if (t < T && rows[(std::size_t) t] == r) { vor = yt[t + (int64_t) j * T]; ++t; }
        o[r] = vor;
      }
    }
  if (c.info != nullptr) {
    c.info[0] = (double) anlauf(M, p.data());
    c.info[1] = (double) laengster;
    c.info[2] = ppy;
    c.info[3] = (double) flach;
  }
}
}  // namespace
}  // namespace
#include "slk_ind_signal.h"
#endif


// seit 1.7.0: Volatilitaet von signal_volatility und der Rotation (nutzt run und roll_cov_core)
