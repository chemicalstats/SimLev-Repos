// core/slk_ind_signal.h
// Volatilität auf Handelstagen (seit 1.7.0): signal_volatility (Volatilität der Log-Renditen und Schwellen-Signal) und
// die Schwankung der Anlagen von tactical_rotation(weighting = "inverse_vol") (R .rot_vol), an einer Stelle für R,
// Python und Julia (bis 1.6.6 je Sprache eine Fassung). Teil des geteilten Kerns der Indikatorbibliothek, weil die
// rollierende Varianz (roll_cov_core, slk_gfe_research.h) und der Treiber der Indikatoren (run) nur hier erreichbar
// sind; eingebunden am Ende von slk_ind_core.h, Kopien ueber core/sync.py.
//
// Regeln: eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Handelstage kommen nur als Argument handel
// (Maske von trading_mask, die Huellen holen sie wie bisher); die Log-Renditen zwischen aufeinanderfolgenden
// Handelstagen entstehen an genau einer Stelle (tag_logrenditen_ über sl_ret_quot, core/slc_gre_ret.cpp); log wie R. Kauf- und Verkaufssignal,
// Verzoegerung und Fortschreiben ueber sl_sig_signal (core/slc_ind_sig.cpp). Keine Nutzertexte: Fehler sind interne
// Fehler, die Warnung "NaNs produced" von R's log setzen die Huellen aus dem Zaehler neg.
//
// Einstiege:
//   sig_volatility  Signale von signal_volatility: v = 100 sqrt(max(Varianz, 0) n / max(n - 1, 1) ppy) auf den Handelstagen
//                   (seit 1.7.0 ohne Fenster mit fehlender Rendite; deren Zahl fuer die Warnung der Huellen)
//                   (ppy NaN: Standard der Vektorform PPY_VEKTOR), Kauf v <= threshold - band, Verkauf
//                   v > threshold + band, um lag Handelstage verzoegert, auf alle Zeilen fortgeschrieben
//   rot_vol         Schwankung je Zeile: Wurzel des gleitenden Mittels der quadrierten Log-Renditen ueber n
//                   Handelstagsrenditen (Kern der Indikatoren, indicator_rolling "mean"), mindestens sqrt(1e-12)
//
// Pruefung: Zufallsfamilie vol (tests/werkzeuge/gleichlauf/vol_fuzz.R), dazu sig und handel; Katalog daten, indikatoren,
// planung.
#ifndef SLK_IND_SIGNAL_H
#define SLK_IND_SIGNAL_H
#include "slk_ind_grund.h"

#include "slc_ind_sig.h"
#include <climits>
#include <cmath>
#include <cstdint>
#include <vector>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto ROT_VOL_MIN = 1e-12;


namespace simlev {
namespace ind {

// Perioden je Jahr der Vektorform von signal_volatility ohne Datum und ohne trading (Kalendertage)
static const double PPY_VEKTOR = 365.25;

// Log-Renditen zwischen aufeinanderfolgenden Handelstagen rows[0 .. T-1] (0-basierte Zeilen von x): r[0] = NA,
// r[t] = log x[rows[t]] - log x[rows[t - 1]] (gemeinsame Renditefunktion sl_ret_quot, core/slc_gre_ret.cpp; log wie R)
static void tag_logrenditen_(const double* x, const int64_t* rows, int64_t T, double* r) {
  if (T <= 0) return;
  r[0] = SIMLEV_NA;
  if (T == 1) return;
  std::vector<double> v((std::size_t) T);
  for (int64_t t = 0; t < T; ++t) v[(std::size_t) t] = x[rows[t]];
  ind_ret_(T - 1, v.data() + 1, 1, v.data(), 1, SL_RET_LOG, r + 1);
}

// Zeilen mit handel[i] != 0 (handel nullptr: alle n Zeilen)
static std::vector<int64_t> handelstage_(const int32_t* handel, int64_t n) {
  std::vector<int64_t> rows;
  rows.reserve((std::size_t) n);
  for (int64_t i = 0; i < n; ++i)
    if (handel == nullptr || handel[i] != 0) rows.push_back(i);
  return rows;
}

// signal_volatility: x n Kurse (geprueft: keine Werte <= 0), handel n Werte 0/1 oder nullptr, nwin >= 2, ppy > 0 oder NaN
// (Standard der Vektorform), lag >= 0, tol: Gleichstandsregel wie gleich von sl_sig_signal (bei der Schwelle ohne
// Wirkung). buy, sell: n Werte 0/1. Seit 1.7.0 bleibt eine fehlende
// Rendite (Kurs fehlt oder nicht endlich) fehlend: Fenster mit ihr ergeben keine Volatilitaet und kein Signal (bis 1.6.6
// still Rendite 0); *nfehl (oder nullptr) = Zahl der nicht endlichen Renditen ohne die erste Zeile.
// Laenge: n_handel = n (handel nullptr: 0).
static void sig_volatility(const double* x, int64_t n, int64_t n_handel, const int32_t* handel, int nwin, double ppy,
                           double threshold, double band, int64_t lag, double tol, int32_t* buy, int32_t* sell,
                           int64_t* nfehl = nullptr) {
  if (n < 0 || nwin < 2 || lag < 0 || !(ppy > 0 || std::isnan(ppy)))
    SIMLEV_FAIL("interner Fehler: sig_volatility: Argumente");
  handel_len_("sig_volatility", "handel", n_handel, handel != nullptr ? n : 0);
  if (std::isnan(ppy)) ppy = PPY_VEKTOR;
  const std::vector<int64_t> rows = handelstage_(handel, n);
  const int64_t m = (int64_t) rows.size();
  if (m > INT_MAX) SIMLEV_FAIL("interner Fehler: sig_volatility: zu viele Handelstage");
  std::vector<double> v((std::size_t) m);
  if (m > 0) {
    std::vector<double> r0((std::size_t) m);
    tag_logrenditen_(x, rows.data(), m, r0.data());
    int64_t nf = 0;
    for (int64_t t = 1; t < m; ++t) nf += std::isfinite(r0[(std::size_t) t]) ? 0 : 1;
    if (nfehl) *nfehl = nf;
    auto rv = simlev::roll_cov_core(SIMLEV_IND_VIEW(r0.data(), m), SIMLEV_IND_VIEW(r0.data(), m), nwin);
    const double* p = SIMLEV_IND_PTR(rv);
    const double fac = (double) (nwin - 1 > 1 ? nwin - 1 : 1);
    for (int64_t t = 0; t < m; ++t) {
      const double pm = std::isnan(p[t]) ? p[t] : (p[t] > 0 ? p[t] : 0.0);   // R pmax(rv, 0): NA bleibt
      v[(std::size_t) t] = 100 * std::sqrt(pm * (double) nwin / fac * ppy);
    }
    const int64_t k = m < nwin ? m : (int64_t) nwin;
    for (int64_t t = 0; t < k; ++t) v[(std::size_t) t] = SIMLEV_NA;
  }
  const double par[4] = {threshold, threshold, band, 1};
  sl_ctx cx;
  sl_ctx_init(&cx);
  if (sl_sig_signal(&cx, SL_SIG_SCHWELLE, n, handel, m, (int64_t) v.size(), v.data(), 0, NULL, 4, par, lag, tol, buy,
                    sell) != SL_OK)
    SIMLEV_FAIL("%s", cx.msg);
}

// Schwankung von tactical_rotation(weighting = "inverse_vol"): x n Kurse, handel n Werte 0/1 (Maske trading_mask mit
// HANDEL_POSITIV) oder nullptr (alle Zeilen), nwin >= 1. vol: n Werte (NA vor dem ersten vollen Fenster, Nicht-Handelstage
// mit dem Vorwert); neg: Zahl der Kurse < 0 (dort liefert R's log(x) NaN mit der Warnung "NaNs produced").
// Laenge: n_handel = n (handel nullptr: 0).
static void rot_vol(const double* x, int64_t n, int64_t n_handel, const int32_t* handel, int nwin, double* vol,
                    int64_t* neg) {
  if (n < 0 || nwin < 1) SIMLEV_FAIL("interner Fehler: rot_vol: Argumente");
  handel_len_("rot_vol", "handel", n_handel, handel != nullptr ? n : 0);
  int64_t k = 0;
  for (int64_t i = 0; i < n; ++i) k += x[i] < 0;
  *neg = k;
  const std::vector<int64_t> rows = handelstage_(handel, n);
  const int64_t T = (int64_t) rows.size();
  std::vector<double> r((std::size_t) (T > 0 ? T : 1)), r2((std::size_t) n, SIMLEV_NA);
  std::vector<int32_t> tr((std::size_t) n, 0);
  tag_logrenditen_(x, rows.data(), T, r.data());
  for (int64_t t = 1; t < T; ++t) {
    const double q = r[(std::size_t) t];
    r2[(std::size_t) rows[(std::size_t) t]] = q * q;
    tr[(std::size_t) rows[(std::size_t) t]] = 1;
  }
  const double par[IND_ROLLING_NPAR] = {(double) nwin, NAN, NAN};
  Call c;
  c.fam = IND_FAM_ROLLING; c.method = IND_ROLLING_MEAN;
  c.n_X = (int64_t) r2.size(); c.X = r2.data(); c.m = n; c.k = 1;
  c.n_trading = (int64_t) tr.size(); c.trading = tr.data(); c.day = nullptr;
  c.par = par; c.n_par = IND_ROLLING_NPAR;
  c.cap_out = n; c.out = vol; c.n_out = 1; c.info = nullptr;
  run(c);
  for (int64_t i = 0; i < n; ++i)
    if (!std::isnan(vol[i])) vol[i] = std::sqrt(vol[i] > ROT_VOL_MIN ? vol[i] : ROT_VOL_MIN);   // R sqrt(pmax(m, 1e-12)): NA bleibt
}

}  // namespace ind
}  // namespace simlev

#endif
