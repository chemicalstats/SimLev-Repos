/* core/slc_idx_idx.h – Indexreihen: Anleihe, Geldmarkt, Währungssicherung, Total Return (SimLev core, seit 1.7.0)
 * Inhalt:     sl_idx_bond, sl_idx_money_market, sl_idx_hedged, sl_idx_total_return, index_ (Umsetzung in
 *             slc_idx_idx.cpp).
 * Zweck:      Anleihe-Index konstanter Laufzeit (exakt oder über Duration/Konvexität, dazu Duration und Konvexität je
 *             Tag), Geldmarkt-Index, währungsgesicherte Reihe und Total-Return-Index an je einer Stelle für R, Python
 *             und Julia (bis 1.6.6 je Sprache eine Fassung: index_bond mit .bond_price/.bond_dur/.bond_cvx,
 *             index_money_market, index_currency_hedged, index_total_return). Eingabeprüfung, Auflösen der
 *             Zinsangaben (Spalte, Zahl, Stufentabelle), Meldungen und Ergebnisobjekte bleiben in den Sprachen.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Zinsen, Renditen, Kosten in Prozent
 *             p. a.; Tage sind Tagesnummern (double, aufsteigend); Zeilen 1-basiert, 0 = keine. Datenabhängige Abbrüche
 *             kommen als Zeile in *bad zurück (die Sprache setzt den Text); fehlend heißt NA oder NaN.
 * Schnitt:    die Kurse von index_currency_hedged und index_total_return füllt und prüft die Sprache vorher über
 *             sl_kal_spalte (slc_gka_kal.h). Der Kuponertrag des Anleihe-Index steht in einer inneren Funktion.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/idx_fuzz.R (gegen R 1.6.6) und der Katalog (daten, forschung).
 */
#ifndef SLC_IDX_IDX_H
#define SLC_IDX_IDX_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Anleihe-Index (index_bond): y n Renditen in Prozent p. a. (NA/NaN erlaubt), day n Tage; maturity Laufzeit in Jahren,
 * m Kupons je Jahr (beide > 0), exact 1 = Neubewertung, 0 = Duration/Konvexität; start > 0. *bad = erste Zeile mit
 * y / 100 / m <= -1 (dann ohne Rechnung zurück, out/dur/cvx unbestimmt), sonst 0. out Index, dur und cvx je Tag aus
 * y / 100 / m (NA bei fehlender Rendite); je n Werte. Länge (y trägt n): n_day = n. */
int sl_idx_bond(sl_ctx *cx, int64_t n, const double *y, int64_t n_day, const double *day, double maturity, double m,
                int exact, double start, double *out, double *dur, double *cvx, int64_t *bad) SL_NOTHROW;
/* Geldmarkt-Index (index_money_market): i n Zinsen ohne Lücke, day n Tage; spread, basis > 0, start > 0.
 * *bad = erste Zeile mit nicht positivem Tagesfaktor 1 + (i[t-1] - spread) / 100 * Tage / basis (out dann
 * unbestimmt), sonst 0. Länge (i trägt n): n_day = n. */
int sl_idx_money_market(sl_ctx *cx, int64_t n, const double *i, int64_t n_day, const double *day, double spread,
                        double basis, double start, double *out, int64_t *bad) SL_NOTHROW;
/* Währungsgesicherte Reihe (index_currency_hedged): x n gefüllte Kurse, id, ifr n Zinsen (Heimat, Fremd), day n Tage;
 * cost Kosten (Basis 365), basis Tagesbasis der Zinsdifferenz; hat_start 0: Startwert = x[0], sonst start.
 * Längen (x trägt n): n_id = n_ifr = n_day = n. */
int sl_idx_hedged(sl_ctx *cx, int64_t n, const double *x, int64_t n_id, const double *id, int64_t n_ifr,
                  const double *ifr, int64_t n_day, const double *day, double cost, double basis, int hat_start,
                  double start, double *out) SL_NOTHROW;
/* Total-Return-Index (index_total_return): p n gefüllte Kurse; D n Ausschüttungen (fehlend = keine) oder NULL; y ny
 * Renditen in Prozent p. a. (ny 0 = keine, 1 = für alle Zeilen, n); withholding Quellensteuer in Prozent; day n Tage
 * oder NULL (seit 1.7.0 eine Zeile = ein Handelstag Montag bis Freitag, 7/5 Kalendertage; bis 1.6.6 1 Tag);
 * hat_start 0: Startwert = p[0], sonst start. Längen (p trägt n, y trägt ny): n_D = n_day = n (0 bei NULL). */
int sl_idx_total_return(sl_ctx *cx, int64_t n, const double *p, int64_t n_D, const double *D, int64_t ny,
                        const double *y, double withholding, int64_t n_day, const double *day, int hat_start,
                        double start, double *out) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

/* Bindungswechsel: im Teil definiert, von anderen Teilen gerufen (C++-Bindung) */
void index_(int64_t n, const double *f, double s, double *out);

#endif
