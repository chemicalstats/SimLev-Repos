/* core/slc_abh_dep.h – Kennzahlen der Abhängigkeitsanalyse (SimLev core, seit 1.7.0)
 * Zweck:      Tail-Abhängigkeit (tail_dependence), Regimegrenzen und Korrelationen je Regime (.dep_regimes,
 *             .dep_reg_cor), Kennzahlen je Paar und Regime sowie der Bootstrap der Regimevergleiche von
 *             dependence_analysis, Kennzahlen und Auswertung von dependence_validate an je einer Stelle für R, Python
 *             und Julia (bis 1.6.6 je Sprache eine Fassung in dependence.R/.py/.jl, frühere Dateinamen). Prüfungen, Renditen
 *             (.dep_returns), Beschriftungen und cut der Regime, Copula-Anpassungen, Meldungstexte, Tabellen und
 *             Ergebnisobjekte bleiben in den Sprachen. Dazu der unbedingte Teil von dependence_analysis
 *             (Perioden je Jahr, Fenster, Korrelationsmatrizen, Tail je Paar).
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz): Ränge sl_r_rank (Mittel bei
 *             Bindungen), Quantile sl_r_quantile (Typ 7), Korrelationen sl_r_cor (wie stats::cor, use "everything"),
 *             Varianz sl_r_var, Mittel logischer Werte sl_r_mean_int, Median sl_r_median, Kendall slc_kendall_tau_b
 *             (wie kendall_tau_core; nicht endliche Werte wie .kendall über cor), Ziehungen sl_boot_idx_stationary
 *             aus dem übergebenen Strom. Binäre Operationen nach IEEE (ein Zustand fehlend); Blocksummen in
 *             double in Zeilenfolge ab 0.0 (base::rowsum). Paare je Indexpaar 1-basiert, Matrizen spaltenweise,
 *             NA = NA_real_. Keine Threads.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/dep_fuzz.R (gegen R 1.6.6) und der Katalog (modelle, copula).
 */
#ifndef SLC_ABH_DEP_H
#define SLC_ABH_DEP_H

#include <stdint.h>

#include "slc_gkx_ctx.h"
#include "slc_gzu_rng.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Längen (alle Funktionen unten): n_<feld> Werte eines Eingabefelds (genau), cap_<feld> Plätze eines Ausgabefelds
 * (mindestens), NULL-Feld mit Länge 0; Produkte ohne Überlauf; npp = d (d - 1) / 2 Paare der Folge von combn. Falsche
 * Längen: SL_EARG ("interner Fehler: <funktion>: ..."). Je Funktion in der Klammer am Ende ihres Kommentars. */

/* Regeln (Bits) der Kennzahlen; regel = 0 rechnet wie 1.6.6, die Sprachen setzen seit 1.7.0 alle Bits. Andere Bits
 * werden abgelehnt (interner Fehler). */
enum { SL_DEP_TEILER_K = 1 };      /* Tail (sl_dep_tail, _basis, _cond_stats, _pair_stats): Teiler k = Zahl der Ränge
                                    * im Rand, floor(q (n + 1)) (Toleranz der Zählung, höchstens n), statt n q; NA bei
                                    * k = 0 */
enum { SL_DEP_P_ZUSCHLAG = 1,      /* Bootstrap: p = min(1, 2 (Anzahl + 1) / (m + 1)), m gültige Wiederholungen */
       SL_DEP_MINDESTZAHL = 2 };   /* Bootstrap: Intervall und p NA bei fehlendem Schätzwert oder weniger als B / 2
                                    * gültigen Wiederholungen */
enum { SL_DEP_PFADE_GLEICH = 1 };  /* Pfadauswahl gleichmäßig über alle Pfade (seit 1.7.0) */

/* Tail-Abhängigkeit für np Werte p: out np x 6 spaltenweise (lower, upper, exceed_lower, exceed_upper, n_lower,
 * n_upper). u == NULL: endliche Paare von x, y, Ränge im Kern, nf = Zahl der Paare (*m); bei *m < 2 *code = 1
 * (Meldung c.m_tail_dependence_2), out bleibt unberührt. u, v gegeben: Rechnung auf x, y, u, v (n Werte) mit nf wie
 * übergeben (.tail_dep_core). (n_y = n; n_u, n_v = n bzw. 0 bei NULL, v gegeben, wenn u gegeben; cap_out np 6) */
int sl_dep_tail(sl_ctx *cx, int64_t n, const double *x, int64_t n_y, const double *y, int64_t n_u, const double *u,
                int64_t n_v, const double *v, double nf, int64_t np, const double *p, int regel, int64_t cap_out,
                double *out, int64_t *m, int *code) SL_NOTHROW;

/* Innere Grenzen der Regime aus k gleich besetzten Quantilsgruppen (.dep_regimes ohne breaks): br höchstens k - 1
 * Werte, *nbr ihre Zahl. (cap_br k - 1) */
int sl_dep_regime_breaks(sl_ctx *cx, int64_t n, const double *cv, int k, int64_t cap_br, double *br,
                         int *nbr) SL_NOTHROW;

/* Korrelationen je Regime (.dep_reg_cor): X n x d (ohne NA), reg n Werte 1..nlev (0 = kein Regime), Paare pi/pj
 * npair (1-basiert), rank 1: Ränge je Spalte im Regime; out npair x nlev (NA bei weniger als 10 Zeilen). (n_X n d,
 * n_reg n, n_pj npair, cap_out npair nlev) */
int sl_dep_regime_cor(sl_ctx *cx, int64_t n, int64_t d, int64_t n_X, const double *X, int64_t n_reg, const int32_t *reg,
                      int nlev, int64_t npair, const int32_t *pi, int64_t n_pj, const int32_t *pj, int rank,
                      int64_t cap_out, double *out) SL_NOTHROW;

/* Kennzahlen je Paar und Regime (dependence_analysis ohne Copula): Zeile r = Paar * nlev + Regime, out
 * (npair nlev) x 10 spaltenweise: n, vol_1, vol_2 (sd * sqrt(ppy)), pearson, spearman, kendall (ab 10 Zeilen),
 * lambda_lower, lambda_upper, exceed_lower (ab 20 Zeilen bei tail_q), Kendall für die Wahl der Copula-Familien (ab 2
 * Zeilen, sonst NA); mean_state nlev (Mittel des Zustands cv je Regime, NA, wenn Zeilen ohne Regime vorkommen);
 * warn npair nlev: Bit 1 Pearson, Bit 2 Spearman mit Streuung 0 (Warnung "the standard deviation is zero"). (n_X n d,
 * n_cv und n_reg n, n_pj npair, cap_out npair nlev 10, cap_mean_state nlev, cap_warn npair nlev) */
int sl_dep_cond_stats(sl_ctx *cx, int64_t n, int64_t d, int64_t n_X, const double *X, int64_t n_cv, const double *cv,
                      int64_t n_reg, const int32_t *reg, int nlev, int64_t npair, const int32_t *pi, int64_t n_pj,
                      const int32_t *pj, double ppy, double tail_q, int regel, int64_t cap_out, double *out,
                      int64_t cap_mean_state, double *mean_state, int64_t cap_warn, int *warn) SL_NOTHROW;

/* Bootstrap der Regimevergleiche: B Ziehungen sl_boot_idx_stationary(n, n, block) aus rs (eine je Wiederholung), je
 * Ziehung die Korrelationen je Regime (Pearson, Ränge); ci npair x nlev x 2 (5-/95-%-Quantil Pearson ohne NA), dif
 * npair x 8 spaltenweise (lo, hi, p Pearson; lo, hi, p Spearman; Schätzwert Pearson, Spearman) für die Differenz
 * letztes minus erstes Regime (2,5-/97,5-%-Quantil ohne NA; p über die endlichen d nach regel, siehe
 * SL_DEP_P_ZUSCHLAG, sonst min(1, 2 min(mean(d <= 0), mean(d >= 0))); Schätzwert aus cs, der Tabelle von
 * sl_dep_cond_stats (npair nlev) x 10), nfin npair x 2 (Zahl der endlichen Differenzen, gültige Wiederholungen).
 * (n_X n d, n_reg n, n_pj npair, n_cs npair nlev 10, cap_ci npair nlev 2, cap_dif npair 8, cap_nfin npair 2) */
int sl_dep_boot(sl_ctx *cx, sl_rng *rs, int64_t n, int64_t d, int64_t n_X, const double *X, int64_t n_reg,
                const int32_t *reg, int nlev, int64_t npair, const int32_t *pi, int64_t n_pj, const int32_t *pj,
                int64_t B, double block, int64_t n_cs, const double *cs, int regel, int64_t cap_ci, double *ci,
                int64_t cap_dif, double *dif, int64_t cap_nfin, int64_t *nfin) SL_NOTHROW;

/* Korrelationsmatrizen von X n x d (spaltenweise): which Bit 1 Pearson, 2 Spearman, 4 Kendall; C je gesetztem Bit
 * d x d in dieser Folge. Pearson und Spearman wie cor(X) bzw. cor(X, method = "spearman") (sl_r_cor, use
 * "everything"); Kendall wie .kendall(X): alle Werte endlich -> Tau-b je Paar (slc_kendall_tau_b, NA bei weniger als
 * 2 Zeilen), Diagonale 1, sonst cor(X, method = "kendall"). sd0 je gesetztem Bit: 1, wenn cor die Warnung "the
 * standard deviation is zero" gibt. (n_X n d; m = Zahl der gesetzten Bits: cap_C m d d, cap_sd0 m) */
int sl_dep_cormat(sl_ctx *cx, int64_t n, int64_t d, int64_t n_X, const double *X, int which, int64_t cap_C, double *C,
                  int64_t cap_sd0, int *sd0) SL_NOTHROW;

/* Unbedingter Teil von dependence_analysis: X n x d Renditen (endlich), day n Enddaten der Perioden; ppy über
 * sl_kal_ppy (Regel 0); window = w_in bzw. bei w_in NaN max(10, round(ppy)); C 3 x d x d (Pearson, Spearman,
 * Kendall; sl_dep_cormat), sd0 3; Paare in der Folge von combn(d, 2); tail npair x nq x 6 (lower, upper,
 * exceed_lower, exceed_upper, n_lower, n_upper je Paar und q wie sl_dep_tail); ptab npair x (3 + 2 nq): pearson,
 * spearman, kendall, dann je q lambda_lower, lambda_upper. (n_X n d, n_day n, cap_C 3 d d, cap_sd0 3, cap_tail
 * npp nq 6, cap_ptab npp (3 + 2 nq)) */
int sl_dep_basis(sl_ctx *cx, int64_t n, int64_t d, int64_t n_X, const double *X, int64_t n_day, const double *day,
                 double w_in, int64_t nq, const double *q, int regel, double *ppy, double *window, int64_t cap_C,
                 double *C, int64_t cap_sd0, int *sd0, int64_t cap_tail, double *tail, int64_t cap_ptab,
                 double *ptab) SL_NOTHROW;

/* Kennzahlen einer Matrix für dependence_validate: L n x d Log-Renditen, Blocksummen von agg Zeilen, je Paar (Folge von
 * combn) Kendall, Pearson, lambda_lower, lambda_upper, exceed_lower bei q: out 5 x npair. *code 1: weniger als 20
 * Blöcke (c.m_aggr); 2: Tail mit weniger als 2 endlichen Paaren beim Paar *wo (1-basiert; c.m_tail_dependence_2).
 * warn npair: Bit 1 Kendall über cor mit Streuung 0, Bit 2 Pearson mit Streuung 0 (Warnung "the standard deviation is
 * zero" je Aufruf in dieser Folge; bei *code 2 gelten nur die Paare vor *wo). (n_L n d, cap_out 5 npp, cap_warn npp) */
int sl_dep_pair_stats(sl_ctx *cx, int64_t n, int64_t d, int64_t n_L, const double *L, int64_t agg, double q, int regel,
                      int64_t cap_out, double *out, int *code, int64_t *wo, int64_t cap_warn, int *warn) SL_NOTHROW;

/* Auswahl der Pfade für dependence_validate: idx *m Pfadnummern (1-basiert) aus npath; max_paths Inf = alle; regel 0:
 * die ersten max_paths (head), SL_DEP_PFADE_GLEICH: floor(i npath / m) + 1, i = 0 ... m - 1. idx NULL: nur *m.
 * (cap_idx mindestens *m, NULL: 0; geprüft nach dem Zählen, vor dem Schreiben) */
int sl_dep_path_pick(sl_ctx *cx, int64_t npath, double max_paths, int regel, int64_t cap_idx, int32_t *idx,
                     int64_t *m) SL_NOTHROW;

/* Auswertung über die Pfade: P nm x np, h nm; out nm x 4 spaltenweise: median, p05, p95 (ohne NA), percentile
 * (Anteil der Pfade mit Wert <= h ohne NA). (n_P nm np, n_h nm, cap_out nm 4) */
int sl_dep_paths_sum(sl_ctx *cx, int64_t nm, int64_t np, int64_t n_P, const double *P, int64_t n_h, const double *h,
                     int64_t cap_out, double *out) SL_NOTHROW;

/* DCC(1,1) von dependence_dcc ab den standardisierten Residuen Z n x k: Pruefung auf Streuung 0, Qbar = cor(Z),
 * kleinster Eigenwert, Schaetzung sl_dcc_fit, Filter sl_dcc_filter. Qb k x k, *a, *b, *nll (der Schaetzung), Rt n x
 * k (k - 1) / 2. *code 1: Spalten ohne Streuung (flat k: 1 je Spalte); 2: Qbar singulaer (kleinster Eigenwert < 1e-8),
 * ij das erste Paar (Zeile, Spalte, 1-basiert, spaltenweise) mit der groessten Korrelation ausserhalb der Diagonale;
 * 3: Filter nicht positiv definit. regel: SL_DEP_DCC_RASTER Schätzung mit Startraster (sl_dcc_fit_raster);
 * SL_DEP_DCC_TEST Vergleich mit konstanter Korrelation, test 3 Werte (loglik_const = Log-Likelihood bei a = b = 0,
 * lr = max(0, 2 (loglik - loglik_const)), p = exp(-lr / 2), die Verteilung chi^2 mit 2 Freiheitsgraden als Näherung;
 * NA bei code != 0). test darf ohne SL_DEP_DCC_TEST NULL sein. (n_Z n k, cap_Qb k k, cap_Rt n k (k - 1) / 2,
 * cap_ij 2, cap_test 3 bzw. 0 bei NULL) */
enum { SL_DEP_DCC_RASTER = 1, SL_DEP_DCC_TEST = 2 };
int sl_dep_dcc(sl_ctx *cx, int64_t n, int64_t k, int64_t n_Z, const double *Z, int regel, int64_t cap_Qb, double *Qb,
               double *a, double *b, double *nll, int64_t cap_Rt, double *Rt, int *code, unsigned char *flat,
               int64_t cap_ij, int32_t *ij, int64_t cap_test, double *test) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
