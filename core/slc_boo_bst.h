/* core/slc_boo_bst.h – Hilfsrechnungen des Bootstraps: ESS-Zuteilung, Ränder, Regime, MS-GARCH (SimLev core, seit 1.7.0)
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Datenabhängige Meldungen kommen als
 *             Code zurück (die Sprache setzt den Text an der bisherigen Stelle). Kein Zufall.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/bst_fuzz.R (gegen R 1.6.6) und der Katalog (bootstrap, entnahme).
 *
 * Inhalt:     sl_bst_ess_alloc, sl_bst_fit_tail, sl_bst_tail_info, sl_bst_regime_info, sl_bst_ms_info.
 */
#ifndef SLC_BOO_BST_H
#define SLC_BOO_BST_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* .ess_design ab ess_per_boot: m Kombinationen; group 1..G oder NULL (dann n_variants = 1). q = budget * wa / sum(wa),
 * n_sims = max(1, round(q)), Abziehen beim ersten Maximum, Auffüllen nach größtem Bruchteil (bei Gleichstand die erste
 * Kombination); total = ess * n_sims, weight = target / total bzw. 0 mit target = median(total[total > 0]).
 * *n_zero: Zahl der Kombinationen ohne Pfad (die Sprache meldet und entfernt sie).
 * Länge: n_group = m bzw. 0 bei NULL. */
int sl_bst_ess_alloc(sl_ctx *cx, int64_t m, const double *ess_per_boot, int64_t n_group, const int32_t *group,
                     double budget, double *n_variants, double *weight_alloc, double *n_sims, double *total,
                     double *weight, int64_t *n_zero) SL_NOTHROW;
/* .fit_tail: out 3 thresh, scale, shape; *method 1 MLE (ab 30 Überschreitungen), 2 Momente (ab 20), 3 empirisch (ab 5);
 * *ne Überschreitungen; mask n. regel 0 (heute; andere Werte bis zur Korrekturstufe nicht zugelassen). *code: 0, 1 =
 * NA/NaN in base_ret (R: Fehler von quantile), 2 = NA in der Bedingung der Momentenstufe (R: Fehler von if), seit 1.7.0
 * 3 = weniger als 5 Überschreitungen (bis 1.6.6 Standardstufe 4), 4 = alle Überschreitungen gleich (nicht bestimmbar).
 * Länge: cap_out >= 3. */
int sl_bst_fit_tail(sl_ctx *cx, int64_t n, const double *base_ret, double prob, int left, int regel, int64_t cap_out,
                    double *out, int *method, int64_t *ne, unsigned char *mask, int *code) SL_NOTHROW;
/* Vorbereitung von evt (art 1: linker Rand, mit both rechter Rand; Kern = Zeilen zwischen den Schwellen) bzw. tails
 * (art 2: Schwellen quantile(prob) und quantile(1 - prob), Ränder echt kleiner bzw. größer). out_l/out_r 3, meth/ne je
 * Seite (evt), mask_l, mask_r, bulk n (bulk leer: alle Zeilen). *code wie sl_bst_fit_tail; *code_seite 0 links,
 * 1 rechts. Längen: cap_out_l, cap_out_r >= 3, cap_meth, cap_ne >= 2. */
int sl_bst_tail_info(sl_ctx *cx, int64_t n, const double *br, double prob, int art, int both, int regel,
                     int64_t cap_out_l, double *out_l, int64_t cap_out_r, double *out_r, int64_t cap_meth, int *meth,
                     int64_t cap_ne, int64_t *ne, unsigned char *mask_l, unsigned char *mask_r, unsigned char *bulk,
                     int *code, int *code_seite) SL_NOTHROW;
/* .prepare_regime_info: Volatilität (days == NULL: Fenster window Zeilen, sonst Kalendertage window), Schwellen
 * quantile(vol, seq(0, 1, length.out = K + 1)) mit + 1e-10 an der letzten, Regime 1..K, Übergänge mit Glättung 0.1.
 * Längen: n_day = n bzw. 0 bei NULL, cap_P >= K K. */
int sl_bst_regime_info(sl_ctx *cx, int64_t n, const double *x, int64_t n_day, const double *day, double window, int K,
                       double *vol, int32_t *reg, int64_t cap_P, double *P) SL_NOTHROW;
/* .prepare_ms_info nach dem Fit: ex, s2 n, reg 1..K, om/al/be/ga K, P K x K. Ausgaben mu, phi, lam, unc K, delta K x K,
 * z n, stat K (pi / sum(pi)), pool_n K (Tage des Regimes, 0 = Pool sind alle Tage). unc_regel 0: unc = omega / (1 -
 * alpha - beta - gamma/2) (bis 1.6.6), 1 (seit 1.7.0): unc_r = E[h_r | s = r] des Modells mit parallelen Varianzpfaden
 * (sl_msgarch_uncvar); ohne stationäre Lösung beide Male die Stichprobenvarianz des Regimes bzw. aller Tage. Fehler der Regressionen gelten als NA; ihre Warnungen kommen in Reihenfolge.
 * Seit 1.7.1 mit den geglätteten Regimewahrscheinlichkeiten xs der Schätzung (sl_msgarch_smooth): h0s K x K Start der
 * Pfade h0s[j + K k] = sum_t xs[t, j] h[t, k] / sum_t xs[t, j]; ohne ar_gm mu_k = mit xs gewichtetes Mittel plus eine
 * gemeinsame Verschiebung, so dass sum_k stat_k mu_k das Stichprobenmittel ist (mit ar_gm wie bisher auf dem Viterbi-Pfad);
 * kenn 3 Werte: Stichprobenvarianz, kleinstes Volatilitätsverhältnis zweier Regime (Diagonale von h0s), Hinweis 0/1.
 * Längen (ex trägt n, om trägt K): n_reg = n_s2 = n, n_al = n_be = n_ga = K, n_P = K K; cap_delta, cap_h0s >= K K,
 * cap_kenn >= 3. */
int sl_bst_ms_info(sl_ctx *cx, int64_t n, int K, const double *ex, int64_t n_reg, const int32_t *reg, int64_t n_s2,
                   const double *s2, const double *om, int64_t n_al, const double *al, int64_t n_be, const double *be,
                   int64_t n_ga, const double *ga, int64_t n_P, const double *P, int ar_gm, int tvtp, int unc_regel,
                   double *mu, double *phi, double *lam, double *unc, int64_t cap_delta, double *delta, double *z,
                   double *stat, int64_t *pool_n, int64_t cap_h0s, double *h0s, int64_t cap_kenn,
                   double *kenn) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
