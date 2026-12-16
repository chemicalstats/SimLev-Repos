/* core/slc_ind_sig.h – Signal-Bausteine (SimLev core, seit 1.7.0)
 * Zweck:      Kauf- und Verkaufsbedingungen der signal_*-Funktionen (Vergleiche gegen Mittel, Rendite, Schwellen,
 *             zweite Reihe, Abstand zum Hoch), Verzögerung und Fortschreiben auf Handelstagen, signal_state und
 *             signal_combine an je einer Stelle für R, Python und Julia (bis 1.6.6 je Sprache eine Fassung: .sig_run,
 *             .sig_out, die Bedingungen der signal_*, .sig_dd, signal_state, signal_combine). Eingabeprüfung, Maske
 *             der Handelstage (trading_mask), gleitende Mittel, Meldungen und Ergebnisobjekte bleiben in den Sprachen.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Bedingungen 0/1/SL_SIG_NA (wie R
 *             NA_LOGICAL); NA oder NaN in einem Vergleich ergibt SL_SIG_NA, im Ergebnis FALSE. Seit 1.7.0
 *             Gleichstandsregel (gleich = 1): Operanden, die relativ höchstens 1e-12 auseinanderliegen, ergeben keine
 *             Bedingung (weder Kauf noch Verkauf; der Zustand des verwendenden Bausteins bleibt); nur Kurs gegen
 *             Mittel bzw. zweite Reihe (band, kreuz), Gleichheit mit einer festen Schwelle wie bisher.
 * Schnitt:    Der Zustand entsteht nur in sl_sig_run (Argument tol reserviert, nur 0); die Gleichstandsregel wirkt
 *             in der einen Vergleichsstelle (Argument gleich von sl_sig_signal und der Bedingungen);
 *             alle Vergleiche über eine innere Funktion; Ereignisspalten (buy/sell von signal_state, signal_combine)
 *             nur über sl_kal_spalte mit der Rolle Ereignis; Handelstage nur als Argument handel.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/sig_fuzz.R (gegen R 1.6.6) und der Katalog (daten, indikatoren,
 *             forschung, planung, statistik).
 */
#ifndef SLC_IND_SIG_H
#define SLC_IND_SIG_H

#include <limits.h>
#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* fehlende Bedingung (wie NA_LOGICAL von R) */
#define SL_SIG_NA INT_MIN
/* Arten der Bedingungen für sl_sig_signal */
enum { SL_SIG_BAND = 1, SL_SIG_MOMENTUM = 2, SL_SIG_SCHWELLE = 3, SL_SIG_KREUZ = 4, SL_SIG_DRAWDOWN = 5 };

/* Abschluss: bc, sc je m Bedingungen auf den Handelstagen; handel n Werte (≠ 0 = Handelstag) oder NULL (alle Zeilen,
 * m = n). Verzögerung um min(lag, m) Handelstage, fehlend -> 0; Zeile i erhält die Bedingung des letzten Handelstags
 * bis i (davor 0). tol: reserviert, nur 0. buy, sell: n Werte 0/1; bc/sc
 * dürfen die ersten m Plätze von buy/sell sein. Längen: n_bc = m, n_sc = m. */
int sl_sig_run(sl_ctx *cx, int64_t n, const int *handel, int64_t m, int64_t n_bc, const int *bc, int64_t n_sc,
               const int *sc, int64_t lag, double tol, int *buy, int *sell) SL_NOTHROW;

/* Bedingungen auf m Werten (bc, sc je m Werte 0/1/SL_SIG_NA); gleich 1: Gleichstand (relativ 1e-12) ergibt 0 für beide
 * Seiten, gleich 0: der Vergleich allein (bis 1.6.6):
 * band: a >= s (1 + band/100), a < s (1 - band/100) (signal_sma, signal_ema, signal_crossover); Länge n_s = m */
int sl_sig_band(sl_ctx *cx, int64_t m, const double *a, int64_t n_s, const double *s, double band, int gleich,
                int *bc, int *sc) SL_NOTHROW;
/* momentum: r = 100 (x[i] / x[i - nlag] - 1) ab i = nlag (davor fehlend); r >= threshold + band, r < threshold - band */
int sl_sig_momentum(sl_ctx *cx, int64_t m, const double *x, int64_t nlag, double threshold, double band, int gleich,
                    int *bc, int *sc) SL_NOTHROW;
/* schwelle: unten = 1: x <= buy - band, x > sell + band; unten = 0: x >= buy + band, x < sell - band */
int sl_sig_threshold(sl_ctx *cx, int64_t m, const double *x, double buy, double sell, double band, int unten,
                     int gleich, int *bc, int *sc) SL_NOTHROW;
/* kreuz: Grenzen y (1 ± band/100) bzw. für y < 0 y (1 ∓ band/100); x >= obere, x < untere; y fehlend -> fehlend;
 * Länge n_y = m */
int sl_sig_cross(sl_ctx *cx, int64_t m, const double *x, int64_t n_y, const double *y, double band, int gleich,
                 int *bc, int *sc) SL_NOTHROW;
/* drawdown: dd = 100 (1 - x / peak); dd < buy_dd, dd >= sell_dd. peak NULL: laufendes Hoch wie R cummax über x mit
 * NA/NaN -> -Inf (bei Gleichstand der spätere Wert). Länge n_peak = m (peak NULL: 0) */
int sl_sig_drawdown(sl_ctx *cx, int64_t m, const double *x, int64_t n_peak, const double *peak, double sell_dd,
                    double buy_dd, int gleich, int *bc, int *sc) SL_NOTHROW;

/* Bedingungen der Art art (SL_SIG_*) auf den m Handelstagen und sl_sig_run in einem Aufruf. y: band = Mittel (bzw.
 * langsames Mittel, x = schnelles), kreuz = zweite Reihe, drawdown = Hoch oder NULL, sonst NULL. par (npar Werte):
 * band {band}; momentum {nlag, threshold, band}; schwelle {buy, sell, band, unten}; kreuz {band};
 * drawdown {sell_dd, buy_dd}. gleich: 1 Gleichstandsregel (seit 1.7.0, Standard der Sprachen), 0 ohne (bis 1.6.6).
 * Längen: n_x = m, n_y = m (y NULL: 0); npar ist die Länge von par (geprüft gegen die Art). */
int sl_sig_signal(sl_ctx *cx, int art, int64_t n, const int *handel, int64_t m, int64_t n_x, const double *x,
                  int64_t n_y, const double *y, int npar, const double *par, int64_t lag, double gleich, int *buy,
                  int *sell) SL_NOTHROW;

/* signal_state: buy, sell je n Werte 0/1, fehlend = NA/NaN (Ereignisspalten); Ereignis +1 bei buy und nicht sell, -1
 * bei sell und nicht buy, kein Ereignis bei einem fehlenden Wert; out[i] = initial bis zum ersten Ereignis, danach
 * 1 nach einem Kauf- und 0 nach einem Verkaufsereignis. Länge n_sell = n. */
int sl_sig_state(sl_ctx *cx, int64_t n, const double *buy, int64_t n_sell, const double *sell, int initial,
                 int *out) SL_NOTHROW;
/* signal_combine einer Seite: V n × k spaltenweise (0/1, fehlend = NA/NaN); alle = 1: alle wahr (R &, all), 0: eines
 * wahr (R |, any), dreiwertig wie R. out n Werte 0/1/SL_SIG_NA; *mit_na = 1, wenn ein Wert von V fehlt. R-Objektinfos:
 * namen (k Werte, 1 = Eingabe trägt names; NULL = keine) und allgemein (1 = R nimmt den Weg über cbind/apply);
 * *quelle = 1-basierte erste Eingabe mit names, deren Namen das Ergebnis trägt (nur allgemein und n > 0), sonst 0.
 * Längen: n_V = n k, n_namen = k (namen NULL: 0). */
int sl_sig_combine(sl_ctx *cx, int64_t n, int k, int64_t n_V, const double *V, int alle, int64_t n_namen,
                   const int *namen, int allgemein, int *out, int *mit_na, int *quelle) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
