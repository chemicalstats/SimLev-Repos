// core/indicator_core_impl.h
// Indikatorbibliothek (seit 1.6.6): Treiber, Handelstage, Abschnitte, Verteilung und Prüfung des Aufrufs,
// reine Rechnung ohne R, Python und Julia (Skizze p166/vor/ind/skizze.md Fassung 2, §2 und §3; Muster
// research_core_impl.h).
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft den Kern ueber die .Call-Huellen in r/src/indicator_core.cpp,
// Python ueber python/src/_ext_indicator.cpp (Modul simlev._ext), Julia ueber die C-ABI-Huelle core/simlev_cabi.cpp
// (simlev_c_indicator, simlev_c_ind_mask). Kanonisch in core/, Kopien ueber core/sync.py. Die Familien stehen in eigenen
// Kopfteilen: indicator_roll.h (Fenster), indicator_rec.h (Rekursion), seit 1.6.6 indicator_stat.h
// (Ordnungsstatistiken, Korrelation, Regression), seit 1.6.6 indicator_mom.h (Momentum, #10-#19) und indicator_vol.h
// (Volatilität, ATR, Bänder, Stopps, #20-#23), seit 1.6.6 indicator_trend.h (Ichimoku, Aroon, ADX, Effizienz,
// Sharpe) und indicator_state.h (SAR, Drawdown), seit 1.6.6 indicator_ehlers.h (#6-#9), seit 1.6.6
// indicator_persist.h (Hurst, DFA, Varianzquotient, Turbulenz); Kennzahlen,
// Parameterplaetze, Standards und Bereiche erzeugt core/gen_indikatoren.py aus core/indikatoren.tsv in indicator_ids.h.
//
// Host: wie research_core_impl.h (simlev_core.h), dazu zwei Namen, mit denen die Familien den Bestand rufen
// (roll_mean_core, roll_cov_core erwarten Sichten des Hosts und liefern Ergebnisse des Hosts):
//   SIMLEV_IND_VIEW(p, n)   Sicht simlev_host::NumVec auf n Werte ab p (nur gelesen)
//   SIMLEV_IND_PTR(r)       Zeiger auf die Werte eines Ergebnisses SIMLEV_DONE(...) eines Kerns
//
// Einstiege:
//   trading_mask   Handelstage einer Spalte (Stufen mit Zaehlern fuer die Hinweise der Huellen) und ppy aus
//                  den Tagesnummern (§2.3); seit 1.6.7 mit Zusatzregel (Handelstag nur mit Wert bzw. positivem Wert).
//                  Einzige Stelle fuer "was ist ein Handelstag": kein anderer Kern und keine Sprache leitet Handelstage
//                  selbst aus NA, Kurs oder filled ab, sie bekommen die Maske als Argument
//   trading_mask_gemeinsam  (seit 1.6.7) gemeinsame Handelstage von k Spalten (Mehrspaltenmaske)
//   sig_volatility, rot_vol  (seit 1.6.7, indicator_signal.h, am Ende eingebunden) Volatilitaet von signal_volatility und
//                  der Rotation auf Handelstagen
//   run            Aufruf einer Methode: Pruefung von fam/method/n_par/n_out/k gegen indicator_ids.h, Standards fuer
//                  nicht gesetzte Plaetze (NaN), Bereiche; Handelstage als Schnitt der k Masken; Abschnitte aus endlichen
//                  Werten aller k Spalten (nicht endliche Werte beenden einen Abschnitt, Ausgabe dort NA, danach neu
//                  anlaufen); laufende Groessen (Methoden mit "laufend") ueber alle Handelstage mit Zustand ueber die
//                  Luecken; Nicht-Handelstage mit dem Vorwert (LOCF, vor dem ersten Handelstag NA)
//
// Regeln: alle Rechnungen im Kern, auch abgeleitete Groessen (Gewichte der Rekursion, ppy); "nicht gesetzt"
// im Parameterfeld = jedes NaN; Ausgaben endlich oder NA (ein Bitmuster, simlev_na_real); Fehler sind interne Fehler
// (die Huellen pruefen vorher mit den Meldungen aus core/meldungen.tsv, Schluessel i1a.*).
#ifndef SIMLEV_INDICATOR_CORE_IMPL_H
#define SIMLEV_INDICATOR_CORE_IMPL_H

#if defined(__FAST_MATH__)
#error "Gemeinsame Kerne duerfen nicht mit -ffast-math uebersetzt werden (Bitgleichheit)."
#endif
#if defined(__clang__)
#pragma STDC FP_CONTRACT OFF
#elif defined(_MSC_VER)
#pragma fp_contract (off)
#elif defined(__GNUC__) && (defined(__FP_FAST_FMA) || defined(__FP_FAST_FMAF)) && !defined(SIMLEV_FP_CONTRACT_BY_FLAG)
#pragma GCC optimize ("fp-contract=off")
#endif

#include "research_core_impl.h"
#include "indicator_ids.h"
#include "slc_kal.h"   // seit 1.6.7: ppy ueber sl_kal_ppy
#include "slc_ret.h"   // seit 1.6.7: Renditen aus Kursen ueber sl_ret_quot
#include <climits>
#include <cmath>
#include <cstdint>
#include <vector>
#include "slc_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto IND_TAG_MAX = 1e8;


namespace simlev {
namespace ind {
// Renditen aus Kursen nur ueber die gemeinsame Renditefunktion (core/slc_ret.cpp): out[k] = Rendite(b[k sb], a[k sa])
// der Art art (SL_RET_*), k < m; ind_ret1_ fuer ein Paar
static inline void ind_ret_(int64_t m, const double* b, int64_t sb, const double* a, int64_t sa, int art, double* out) {
  if (m > 0 && sl_ret_quot(nullptr, m, b, sb, a, sa, art, nullptr, 0, out, nullptr) != SL_OK)
    SIMLEV_FAIL("interner Fehler: ret_quot");
}
static inline double ind_ret1_(int art, double b, double a) {
  double r = SIMLEV_NA;
  ind_ret_(1, &b, 0, &a, 0, art, &r);
  return r;
}
}  // namespace ind
}  // namespace simlev

#if !defined(SIMLEV_IND_VIEW) || !defined(SIMLEV_IND_PTR)
#error "Vor indicator_core_impl.h SIMLEV_IND_VIEW und SIMLEV_IND_PTR des Hosts festlegen (siehe Kopf)."
#endif

#include "indicator_roll.h"
#include "indicator_rec.h"
#include "indicator_stat.h"
#include "indicator_trend.h"
#include "indicator_state.h"
#include "indicator_mom.h"
#include "indicator_vol.h"
#include "indicator_ehlers.h"
#include "indicator_persist.h"   // seit 1.6.6: Persistenz, Varianzquotient, Turbulenz

namespace simlev {
namespace ind {

// Modi von trading_mask
enum { MASK_VEKTOR = 0, MASK_AUTO = 1, MASK_FILLED = 2, MASK_ALL = 3 };
// Zaehler von trading_mask: aufgefuellt (Attribut filled), Wochenende mit unveraendertem Kurs, Werktag mit unveraendertem
// Kurs (Stufe 3), Wochen mit Wochenendmuster und Zahl der Wochen (nur Vektor), seit 1.6.7 Zeilen ohne Wert (NA/NaN)
// nach dem ersten Wert, die nach den Stufen Handelstage waeren und die Regel HANDEL_WERT ausnimmt (Luecken und Ende)
enum { Z_FILLED = 0, Z_WOCHENENDE = 1, Z_WIEDERHOLT = 2, Z_MUSTER = 3, Z_WOCHEN = 4, Z_OHNE_WERT = 5, Z_N = 6 };
// Zusatzregeln von trading_mask (seit 1.6.7, Bits): HANDEL_WERT Handelstag nur mit Wert (x nicht NA/NaN), HANDEL_POSITIV
// nur mit endlichem positivem Wert (endlicher Log-Kurs). Sie wirken nach den Stufen und aendern deren Zaehler nicht;
// HANDEL_WERT zaehlt die ausgenommenen Zeilen nach dem ersten Wert in Z_OHNE_WERT.
enum { HANDEL_WERT = 1, HANDEL_POSITIV = 2 };

// Seit 1.6.6: Tagesnummern endlich und betragsmaessig unter 1e8 (rund 270000 Jahre;
// die Huellen pruefen die Datumsangaben vorher), sonst interner Fehler statt undefinierter Wandlung nach int64_t
static void tage_pruefen(const double* day, int64_t m) {
  if (day == nullptr) return;
  for (int64_t i = 0; i < m; ++i)
    if (!(std::fabs(day[i]) < IND_TAG_MAX)) SIMLEV_FAIL("interner Fehler: indicator: Tagesnummer ausserhalb des Bereichs");
}

// Wochentag einer Tagesnummer (Tage seit 1970-01-01): 0 Sonntag … 6 Samstag
static inline int wochentag(double day) {
  const int64_t d = (int64_t) std::floor(day);
  int64_t w = (d + 4) % 7;
  if (w < 0) w += 7;
  return (int) w;
}

// ppy aus den Tagesnummern der Zeilen mit ok[i] != 0 (Sonderfallliste 4.7): (N - 1) / (Spanne in Jahren,
// 365.25 Tage); NaN bei weniger als zwei Zeilen oder Spanne 0. Seit 1.6.7 rechnet die Division die eine ppy-Funktion
// sl_kal_ppy (core/slc_kal.cpp, Regel 0) auf den Zeilen von der ersten bis zur letzten gezaehlten (dieselben Bits)
static double ppy_aus_tagen(const double* day, const int32_t* ok, int64_t m) {
  int64_t N = 0, f = 0, l = 0;
  for (int64_t i = 0; i < m; ++i) {
    if (!ok[i]) continue;
    if (N == 0) f = i;
    l = i;
    ++N;
  }
  if (N < 2 || !(day[l] > day[f])) return NAN;
  sl_ctx cx;
  sl_ctx_init(&cx);
  double ppy = NAN;
  if (sl_kal_ppy(&cx, l - f + 1, day + f, ok + f, 0, &ppy) != SL_OK) SIMLEV_FAIL("%s", cx.msg);
  return ppy;
}

// Handelstage einer Spalte x (m Zeilen). filled: Attribut filled der Spalte (0/1) oder nullptr; day: Tagesnummern oder
// nullptr. mode:
//   MASK_VEKTOR  alle Zeilen; Z_MUSTER/Z_WOCHEN zaehlen das Wochenendmuster (in einer festen Phase je Woche zwei
//                aufeinanderfolgende Zeilen mit unveraendertem Wert); Hinweis der Huellen, wenn Z_MUSTER >= 0,8 Z_WOCHEN,
//                Z_WOCHEN >= 4 und hoechstens die Haelfte aller Zeilen den Vorwert wiederholt
//   MASK_AUTO    Stufe 1: filled vorhanden -> Handelstag = nicht aufgefuellt (Z_FILLED); sonst Stufe 2/3 nur bei
//                Kalendertagsdaten (eine Zeile auf einem Sonntag): eine Zeile, deren endlicher Wert
//                den endlichen Wert der Vorzeile wiederholt, ist kein Handelstag, am Wochenende (Samstag, Sonntag;
//                Z_WOCHENENDE) wie an Werktagen (Z_WIEDERHOLT); Daten ohne Sonntagszeilen (Handelstagskalender, auch
//                mit Samstagshandel): alle Zeilen
//   MASK_FILLED  nur Stufe 1 (filled muss vorliegen)
//   MASK_ALL     alle Zeilen
// regel: 0 oder Bits HANDEL_* (seit 1.6.7; danach ist eine Zeile ohne Wert bzw. ohne positiven Wert kein Handelstag).
// mask: m Werte 0/1 (bei MASK_VEKTOR ohne regel auch nullptr: dann nur die Zaehler, die Maske waere 1 in allen Zeilen);
// counts: Z_N Zaehler; ppy: aus den Tagesnummern der Handelstage mit endlichem x (NaN ohne day).
static void trading_mask(const double* x, int64_t m, const int32_t* filled, const double* day, int mode, int regel,
                         int32_t* mask, int64_t* counts, double* ppy) {
  for (int k = 0; k < Z_N; ++k) counts[k] = 0;
  if (mode < MASK_VEKTOR || mode > MASK_ALL) SIMLEV_FAIL("interner Fehler: indicator: Modus der Handelstage %d", mode);
  if (regel < 0 || regel > (HANDEL_WERT | HANDEL_POSITIV))
    SIMLEV_FAIL("interner Fehler: indicator: Regel der Handelstage %d", regel);
  // m = 0: ein leerer Puffer darf nullptr sein (std::vector::data())
  if (mask == nullptr && (mode != MASK_VEKTOR || regel != 0) && m > 0) SIMLEV_FAIL("interner Fehler: indicator: Maske fehlt");
  if (mask != nullptr)
    for (int64_t i = 0; i < m; ++i) mask[i] = 1;
  if (mode == MASK_FILLED && filled == nullptr) SIMLEV_FAIL("interner Fehler: indicator: filled fehlt");
  tage_pruefen(day, m);
  if ((mode == MASK_AUTO || mode == MASK_FILLED) && filled != nullptr) {
    for (int64_t i = 0; i < m; ++i)
      if (filled[i]) { mask[i] = 0; ++counts[Z_FILLED]; }
  } else if (mode == MASK_AUTO && day != nullptr) {
    bool kalender = false;
    for (int64_t i = 0; i < m && !kalender; ++i) kalender = wochentag(day[i]) == 0;   // Sonntag
    if (kalender)
      for (int64_t i = 1; i < m; ++i) {
        if (!(std::isfinite(x[i]) && std::isfinite(x[i - 1]) && x[i] == x[i - 1])) continue;
        mask[i] = 0;
        const int w = wochentag(day[i]);
        ++counts[(w == 0 || w == 6) ? Z_WOCHENENDE : Z_WIEDERHOLT];
      }
  } else if (mode == MASK_VEKTOR && m >= 3) {
    // r_i = 1, wenn x_i endlich ist und den endlichen Vorwert wiederholt; je Phase p der Woche zaehlen die Wochen w mit
    // r_i = r_{i+1} = 1 fuer i = 7 w + p (ein Durchgang ueber die Zeilen)
    const int64_t W = m / 7;
    int64_t rep = 0, h[7] = {0, 0, 0, 0, 0, 0, 0};
    bool vor = false;                                  // r_{i-1}
    for (int64_t i = 1; i < m; ++i) {
      const bool r = x[i] == x[i - 1] && std::isfinite(x[i]);
      rep += r;
      if (r && vor) {                                  // r_{i-1} = r_i = 1: Paar bei i - 1
        const int64_t a = i - 1;
        if (a / 7 < W && a + 1 < m) ++h[a % 7];
      }
      vor = r;
    }
    int64_t best = 0;
    for (int p = 0; p < 7; ++p) if (h[p] > best) best = h[p];
    if (2 * rep <= m) { counts[Z_MUSTER] = best; counts[Z_WOCHEN] = W; }
  }
  if (regel != 0) {
    bool wert = false;                                 // eine Zeile davor hat einen Wert
    for (int64_t i = 0; i < m; ++i) {
      if ((regel & HANDEL_WERT) && std::isnan(x[i])) {
        if (wert && mask[i]) ++counts[Z_OHNE_WERT];
        mask[i] = 0;
      }
      if (!std::isnan(x[i])) wert = true;
      if ((regel & HANDEL_POSITIV) && !(std::isfinite(x[i]) && x[i] > 0)) mask[i] = 0;
    }
  }
  if (ppy != nullptr) {
    *ppy = NAN;
    if (day != nullptr) {
      std::vector<int32_t> ok((std::size_t) m);
      for (int64_t i = 0; i < m; ++i) ok[(std::size_t) i] = (mask == nullptr || mask[i]) && std::isfinite(x[i]);
      *ppy = ppy_aus_tagen(day, ok.data(), m);
    }
  }
}

// Gemeinsame Handelstage von k Spalten (seit 1.6.7): eine Zeile zaehlt, wenn sie fuer jede Spalte ein Handelstag nach
// trading_mask(mode, regel) ist; ohne Spalte (k = 0) alle Zeilen. X: m x k Werte spaltenweise (nullptr nur bei
// MASK_FILLED/MASK_ALL ohne regel); filled: m x k (0/1) spaltenweise, Spalte j nur gelesen, wenn hat[j] != 0 (hat
// nullptr: keine Spalte hat filled); day: m Tagesnummern oder nullptr. MASK_FILLED: eine Spalte ohne filled zaehlt in
// allen Zeilen (Modus "nur filled"); MASK_VEKTOR ist nicht erlaubt. mask: m Werte 0/1.
static void trading_mask_gemeinsam(const double* X, int64_t m, int64_t k, const int32_t* filled, const int32_t* hat,
                                   const double* day, int mode, int regel, int32_t* mask) {
  if (mode <= MASK_VEKTOR || mode > MASK_ALL) SIMLEV_FAIL("interner Fehler: indicator: Modus der Handelstage %d", mode);
  if (m < 0 || k < 0 || (mask == nullptr && m > 0)) SIMLEV_FAIL("interner Fehler: indicator: Mehrspaltenmaske");
  if (X == nullptr && m > 0 && k > 0 && (regel != 0 || (mode != MASK_FILLED && mode != MASK_ALL)))
    SIMLEV_FAIL("interner Fehler: indicator: Werte fehlen");
  if (hat != nullptr && filled == nullptr && m > 0)
    for (int64_t j = 0; j < k; ++j)
      if (hat[j]) SIMLEV_FAIL("interner Fehler: indicator: filled fehlt");
  for (int64_t i = 0; i < m; ++i) mask[i] = 1;
  std::vector<int32_t> mj((std::size_t) m);
  int64_t cnt[Z_N];
  for (int64_t j = 0; j < k; ++j) {
    const int32_t* fj = (hat != nullptr && hat[j]) ? filled + j * m : nullptr;
    const int mo = (mode == MASK_FILLED && fj == nullptr) ? MASK_ALL : mode;
    if (mo == MASK_ALL && regel == 0) continue;           // alle Zeilen
    trading_mask(X == nullptr ? nullptr : X + j * m, m, fj, day, mo, regel, mj.data(), cnt, nullptr);
    for (int64_t i = 0; i < m; ++i)
      if (!mj[(std::size_t) i]) mask[i] = 0;
  }
}

// ---------------------------------------------------------------------------
// Aufruf einer Methode
// ---------------------------------------------------------------------------

struct Call {
  int fam, method;
  const double* X; int64_t m; int k;        // m x k Eingabespalten, spaltenweise (A5)
  const int32_t* trading;                   // m x k Masken 0/1 (je Spalte) oder nullptr (alle Zeilen)
  const double* day;                        // m Tagesnummern oder nullptr (fuer ppy)
  const double* par; int n_par;             // Parameterfeld, NaN = nicht gesetzt
  double* out; int n_out;                   // m x n_out, spaltenweise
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
    const int64_t n = (int64_t) p[IND_MA_P_N];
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
  // seit 1.6.6 (indicator_mom.h, indicator_vol.h)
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
    const int64_t n = (int64_t) p[IND_MA_P_N];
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
  // seit 1.6.6 (indicator_trend.h, indicator_state.h)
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
  // seit 1.6.6: Momentum (indicator_mom.h), Volatilitaet, Baender, Stopps (indicator_vol.h)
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
  case IND_FAM_PERSISTENCE: case IND_FAM_VARIANCE_RATIO: case IND_FAM_TURBULENCE:   // seit 1.6.6 (indicator_persist.h)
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
    ind_roc_kalender(M->method, xt, dt.data(), fin.data(), T, (int64_t) p[IND_ROC_P_N],
                     std::isnan(p[IND_ROC_P_SKIP]) ? 0 : (int64_t) p[IND_ROC_P_SKIP], yt, &laengster);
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

}  // namespace ind
}  // namespace simlev

// seit 1.6.7: Volatilitaet von signal_volatility und der Rotation (nutzt run und roll_cov_core)
#include "indicator_signal.h"

#endif
