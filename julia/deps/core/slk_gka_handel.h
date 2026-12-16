// core/slk_gka_handel.h
// Indikatorbibliothek (seit 1.6.6): Handelstage, reine Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Einstiege ueber die .Call-Huellen in r/src/b_gka.cpp,
// Python ueber python/src/_ext_gka.cpp (Modul simlev._ext), Julia ueber die C-ABI-Huelle core/cabi_gka.cpp.
// Kanonisch in core/, Kopien ueber core/sync.py. Eingebunden von slk_ind_grund.h; der Treiber slk_ind_core.h
// ruft tage_pruefen, ppy_aus_tagen und trading_mask_gemeinsam.
//
// Einstiege:
//   trading_mask   Handelstage einer Spalte (Stufen mit Zaehlern fuer die Hinweise der Huellen) und ppy aus
//                  den Tagesnummern; seit 1.7.0 mit Zusatzregel (Handelstag nur mit Wert bzw. positivem Wert).
//                  Einzige Stelle fuer "was ist ein Handelstag": kein anderer Kern und keine Sprache leitet Handelstage
//                  selbst aus NA, Kurs oder filled ab, sie bekommen die Maske als Argument
//   trading_mask_gemeinsam  (seit 1.7.0) gemeinsame Handelstage von k Spalten (Mehrspaltenmaske)
//   tage_pruefen, ppy_aus_tagen  Pruefung der Tagesnummern und Perioden je Jahr aus den Tagesnummern
//
// Regeln: Ausgaben endlich oder NA (ein Bitmuster, simlev_na_real); Fehler sind interne Fehler
// (die Huellen pruefen vorher mit den Meldungen aus core/meldungen.tsv).
#ifndef SLK_GKA_HANDEL_H
#define SLK_GKA_HANDEL_H


#include "slc_gka_kal.h"
#include <climits>
#include <cmath>
#include <cstdint>
#include <vector>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto IND_TAG_MAX = 1e8;
namespace simlev {
namespace ind {




// Modi von trading_mask
enum { MASK_VEKTOR = 0, MASK_AUTO = 1, MASK_FILLED = 2, MASK_ALL = 3 };
// Zaehler von trading_mask: aufgefuellt (Attribut filled), Wochenende mit unveraendertem Kurs, Werktag mit unveraendertem
// Kurs (Stufe 3), Wochen mit Wochenendmuster und Zahl der Wochen (nur Vektor), seit 1.7.0 Zeilen ohne Wert (NA/NaN)
// nach dem ersten Wert, die nach den Stufen Handelstage waeren und die Regel HANDEL_WERT ausnimmt (Luecken und Ende)
enum { Z_FILLED = 0, Z_WOCHENENDE = 1, Z_WIEDERHOLT = 2, Z_MUSTER = 3, Z_WOCHEN = 4, Z_OHNE_WERT = 5, Z_N = 6 };
// Zusatzregeln von trading_mask (seit 1.7.0, Bits): HANDEL_WERT Handelstag nur mit Wert (x nicht NA/NaN), HANDEL_POSITIV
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

// Laengen der Felder (Meldungen wie die Pruefhilfen des Kerns, slc_gkx_internal.h): ist == soll bzw. ist >= soll
static inline void handel_len_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist != soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt %lld Werte", fn, feld, (long long) ist, (long long) soll);
}
static inline void handel_cap_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist < soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt mindestens %lld Werte", fn, feld, (long long) ist,
                (long long) soll);
}
// m k ohne Ueberlauf (m, k >= 0 geprueft)
static inline int64_t handel_prod_(const char* fn, const char* feld, int64_t m, int64_t k) {
  int64_t p = 0;
  if (m < 0 || k < 0 || __builtin_mul_overflow(m, k, &p))
    SIMLEV_FAIL("interner Fehler: %s: Laenge von %s nicht darstellbar (%lld x %lld)", fn, feld, (long long) m,
                (long long) k);
  return p;
}

// Wochentag einer Tagesnummer (Tage seit 1970-01-01): 0 Sonntag … 6 Samstag
static inline int wochentag(double day) {
  const int64_t d = (int64_t) std::floor(day);
  int64_t w = (d + 4) % 7;
  if (w < 0) w += 7;
  return (int) w;
}

// ppy aus den Tagesnummern der Zeilen mit ok[i] != 0 (Sonderfallliste 4.7): (N - 1) / (Spanne in Jahren,
// 365.25 Tage); NaN bei weniger als zwei Zeilen oder Spanne 0. Seit 1.7.0 rechnet die Division die eine ppy-Funktion
// sl_kal_ppy (core/slc_gka_kal.cpp, Regel 0) auf den Zeilen von der ersten bis zur letzten gezaehlten (dieselben Bits)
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
  if (sl_kal_ppy(&cx, l - f + 1, day + f, l - f + 1, ok + f, 0, &ppy) != SL_OK) SIMLEV_FAIL("%s", cx.msg);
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
// regel: 0 oder Bits HANDEL_* (seit 1.7.0; danach ist eine Zeile ohne Wert bzw. ohne positiven Wert kein Handelstag).
// mask: m Werte 0/1 (bei MASK_VEKTOR ohne regel auch nullptr: dann nur die Zaehler, die Maske waere 1 in allen Zeilen);
// counts: Z_N Zaehler; ppy: aus den Tagesnummern der Handelstage mit endlichem x (NaN ohne day).
// Laengen: n_filled = m, n_day = m (je nullptr: 0), cap_counts >= Z_N.
static void trading_mask(const double* x, int64_t m, int64_t n_filled, const int32_t* filled, int64_t n_day,
                         const double* day, int mode, int regel, int32_t* mask, int64_t cap_counts, int64_t* counts,
                         double* ppy) {
  handel_len_("trading_mask", "filled", n_filled, filled != nullptr ? m : 0);
  handel_len_("trading_mask", "day", n_day, day != nullptr ? m : 0);
  handel_cap_("trading_mask", "counts", cap_counts, Z_N);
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

// Gemeinsame Handelstage von k Spalten (seit 1.7.0): eine Zeile zaehlt, wenn sie fuer jede Spalte ein Handelstag nach
// trading_mask(mode, regel) ist; ohne Spalte (k = 0) alle Zeilen. X: m x k Werte spaltenweise (nullptr nur bei
// MASK_FILLED/MASK_ALL ohne regel); filled: m x k (0/1) spaltenweise, Spalte j nur gelesen, wenn hat[j] != 0 (hat
// nullptr: keine Spalte hat filled); day: m Tagesnummern oder nullptr. MASK_FILLED: eine Spalte ohne filled zaehlt in
// allen Zeilen (Modus "nur filled"); MASK_VEKTOR ist nicht erlaubt. mask: m Werte 0/1.
// Laengen: n_X = m k, n_filled = m k, n_hat = k, n_day = m (je nullptr: 0).
static void trading_mask_gemeinsam(int64_t n_X, const double* X, int64_t m, int64_t k, int64_t n_filled,
                                   const int32_t* filled, int64_t n_hat, const int32_t* hat, int64_t n_day,
                                   const double* day, int mode, int regel, int32_t* mask) {
  if (mode <= MASK_VEKTOR || mode > MASK_ALL) SIMLEV_FAIL("interner Fehler: indicator: Modus der Handelstage %d", mode);
  if (m < 0 || k < 0 || (mask == nullptr && m > 0)) SIMLEV_FAIL("interner Fehler: indicator: Mehrspaltenmaske");
  {
    const int64_t mk = handel_prod_("trading_mask_gemeinsam", "X", m, k);
    handel_len_("trading_mask_gemeinsam", "X", n_X, X != nullptr ? mk : 0);
    handel_len_("trading_mask_gemeinsam", "filled", n_filled, filled != nullptr ? mk : 0);
    handel_len_("trading_mask_gemeinsam", "hat", n_hat, hat != nullptr ? k : 0);
    handel_len_("trading_mask_gemeinsam", "day", n_day, day != nullptr ? m : 0);
  }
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
    trading_mask(X == nullptr ? nullptr : X + j * m, m, fj != nullptr ? m : 0, fj, day != nullptr ? m : 0, day, mo, regel,
                 mj.data(), Z_N, cnt, nullptr);
    for (int64_t i = 0; i < m; ++i)
      if (!mj[(std::size_t) i]) mask[i] = 0;
  }
}
}  // namespace
}  // namespace

#endif
