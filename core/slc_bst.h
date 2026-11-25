/* core/slc_bst.h – Hilfsrechnungen des Bootstraps (SimLev core, seit 1.6.7)
 * Zweck:      Zuteilung der Pfade auf ESS-Kombinationen (.ess_design), Randschätzung (.fit_tail) und Vorbereitung der
 *             Verfahren evt/tails (Schwellen, Ränder, Kern), Regime aus rollierender Volatilität
 *             (.prepare_regime_info), Vorbereitung der MS-GARCH-Verfahren nach dem Fit (.prepare_ms_info) und die
 *             Richtung der Kennzahlen im gepaarten Vergleich von summary() einer Studie an je einer Stelle für R,
 *             Python und Julia (bis 1.6.6 je Sprache eine Fassung in bootstrap.R/.py/.jl). Prüfungen, Namen,
 *             Meldungstexte und Ergebnisobjekte bleiben in den Sprachen; Blocklänge, gewichtete Quantile,
 *             Wahrscheinlichkeiten, gewichtetes Mittel und ESS je Verfahren rechnet research_vec (ops 31–34, 42).
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Datenabhängige Meldungen kommen als
 *             Code zurück (die Sprache setzt den Text an der bisherigen Stelle). Kein Zufall.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/bst_fuzz.R (gegen R 1.6.6) und der Katalog (bootstrap, entnahme).
 */
#ifndef SLC_BST_H
#define SLC_BST_H

#include <stdint.h>

#include "slc.h"

#ifdef __cplusplus
extern "C" {
#endif

/* .ess_design ab ess_per_boot: m Kombinationen; group 1..G oder NULL (dann n_variants = 1). q = budget * wa / sum(wa),
 * n_sims = max(1, round(q)), Abziehen beim ersten Maximum, Auffüllen nach größtem Bruchteil (bei Gleichstand die erste
 * Kombination); total = ess * n_sims, weight = target / total bzw. 0 mit target = median(total[total > 0]).
 * *n_zero: Zahl der Kombinationen ohne Pfad (die Sprache meldet und entfernt sie). */
int sl_bst_ess_alloc(sl_ctx *cx, int64_t m, const double *ess_per_boot, const int32_t *group, double budget,
                     double *n_variants, double *weight_alloc, double *n_sims, double *total, double *weight,
                     int64_t *n_zero) SL_NOTHROW;
/* .fit_tail: out 3 thresh, scale, shape; *method 1 MLE (ab 30 Überschreitungen), 2 Momente (ab 20), 3 empirisch (ab 5);
 * *ne Überschreitungen; mask n. regel 0 (heute; andere Werte bis zur Korrekturstufe nicht zugelassen). *code: 0, 1 =
 * NA/NaN in base_ret (R: Fehler von quantile), 2 = NA in der Bedingung der Momentenstufe (R: Fehler von if), seit 1.6.7
 * 3 = weniger als 5 Überschreitungen (bis 1.6.6 Standardstufe 4), 4 = alle Überschreitungen gleich (nicht bestimmbar). */
int sl_bst_fit_tail(sl_ctx *cx, int64_t n, const double *base_ret, double prob, int left, int regel, double *out,
                    int *method, int64_t *ne, unsigned char *mask, int *code) SL_NOTHROW;
/* Vorbereitung von evt (art 1: linker Rand, mit both rechter Rand; Kern = Zeilen zwischen den Schwellen) bzw. tails
 * (art 2: Schwellen quantile(prob) und quantile(1 - prob), Ränder echt kleiner bzw. größer). out_l/out_r 3, meth/ne je
 * Seite (evt), mask_l, mask_r, bulk n (bulk leer: alle Zeilen). *code wie sl_bst_fit_tail; *code_seite 0 links, 1 rechts. */
int sl_bst_tail_info(sl_ctx *cx, int64_t n, const double *br, double prob, int art, int both, int regel,
                     double *out_l, double *out_r, int *meth, int64_t *ne, unsigned char *mask_l,
                     unsigned char *mask_r, unsigned char *bulk, int *code, int *code_seite) SL_NOTHROW;
/* .prepare_regime_info: Volatilität (days == NULL: Fenster window Zeilen, sonst Kalendertage window), Schwellen
 * quantile(vol, seq(0, 1, length.out = K + 1)) mit + 1e-10 an der letzten, Regime 1..K, Übergänge mit Glättung 0.1. */
int sl_bst_regime_info(sl_ctx *cx, int64_t n, const double *x, const double *day, double window, int K, double *vol,
                       int32_t *reg, double *P) SL_NOTHROW;
/* .prepare_ms_info nach dem Fit: ex, s2 n, reg 1..K, om/al/be/ga K, P K x K. Ausgaben mu, phi, lam, unc K, delta K x K,
 * z n, stat K (pi / sum(pi)), pool_n K (Tage des Regimes, 0 = Pool sind alle Tage). unc_regel 0: unc = omega / (1 -
 * alpha - beta - gamma/2) (bis 1.6.6), 1 (seit 1.6.7): unc_r = E[h_r | s = r] des Modells mit parallelen Varianzpfaden
 * (sl_msgarch_uncvar); ohne stationäre Lösung beide Male die Stichprobenvarianz des Regimes bzw. aller Tage. Fehler der Regressionen gelten als NA; ihre Warnungen kommen in Reihenfolge. */
int sl_bst_ms_info(sl_ctx *cx, int64_t n, int K, const double *ex, const int32_t *reg, const double *s2,
                   const double *om, const double *al, const double *be, const double *ga, const double *P,
                   int ar_gm, int tvtp, int unc_regel, double *mu, double *phi, double *lam, double *unc,
                   double *delta, double *z, double *stat, int64_t *pool_n) SL_NOTHROW;
/* Richtung einer Kennzahl im gepaarten Vergleich: 1 = kleiner ist besser, 0 = größer ist besser; regel 0 wie bis 1.6.6
 * (Drawdown-Kennzahlen kleiner), regel 1 (seit 1.6.7, summary() einer Studie) zusätzlich sd, lpm, taxes kleiner und 2 =
 * neutral für Kennzahlen ohne feste Richtung (Anteil der Pfade mit größerem Wert) */
int sl_bst_richtung(const char *metric, int regel) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
