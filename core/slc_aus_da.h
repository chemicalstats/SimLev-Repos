/* core/slc_aus_da.h – Rechnungen der Auswertung result_analysis() (SimLev core, seit 1.7.0)
 * Zweck:      Zins je Rendite, Periodenwerte, Drawdown-Episoden, Kennzahlen einer Reihe, rollierende Kennzahlen,
 *             Benchmark-Kennzahlen, Korrelationen auf gemeinsamen Tagen und die Zeilenauswahl der Eingabereihen
 *             (.da_rf, .da_period_values, .da_drawdowns, .da_metrics, .da_rolling, Rechenteil von .da_monthly_table,
 *             .da_benchmark, Rechenteil von result_analysis und .da_series) an einer Stelle für R, Python und Julia
 *             (bis 1.6.6 je Sprache eine Fassung in deep_analysis.R/.py/.jl, frühere Dateinamen). Die Kennzahlformeln teilt die Datei mit
 *             der Auswertung von simulation() (core/slc_gnu_num.h, gerufen auch von core/slk_sim_evaluate.h). Prüfungen,
 *             Lesen der Eingaben, Handelstage (Kernstelle trading_mask über die Sprache), Füllen (sl_kal_spalte über die
 *             Sprache), Deflationieren, geldgewichtete Rendite, Steuern, Namen, Tabellen, Datumstexte und Meldungen
 *             bleiben in den Sprachen.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz) mit einer Ausnahme seit 1.7.0: wo die
 *             beiden Auswertungen verschieden rechneten, gilt die Formel von simulation() (Drawdown (Hoch - Wert) /
 *             Hoch, Läufe Wert < Hoch, Schiefe und Kurtosis mit der Rauschschwelle, Sortino mit Nenner 0 NA). Summen und
 *             Mittel über die Bausteine mit R-Regeln (sl_r_sum, sl_r_mean, sl_r_mean_int, sl_r_var, sl_r_cumsum,
 *             sl_r_cummax, sl_r_quantile Typ 7, sl_r_cov), x^2 als x * x, binäre Operationen mit zwei Eingaben nach
 *             IEEE (ein Zustand fehlend), Perioden über sl_kal_period_last, as-of über sl_kal_asof. Tage als
 *             ganzzahlige double, aufsteigend (vom Aufrufer geprüft; außer
 *             sl_da_reihe). Indizes 1-basiert. Kein Zufall, keine Threads.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/da_fuzz.R (gegen R 1.6.6, ausgewiesene Abweichungen), dab_fuzz.R und
 *             rolling_fuzz.R, der Katalog (statistik).
 */
#ifndef SLC_AUS_DA_H
#define SLC_AUS_DA_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Zahl der festen Kennzahlen von sl_da_metrics (ohne mwrr, taxes, trades_per_year) */
#define SL_DA_NKZ 28

/* Zins je ausgewerteter Rendite: g = c(0, log1p(rate[-1] / 100) * diff(day) / 365.25) (defl != NULL: minus
 * diff(log(defl))), cum = cumsum(g) (n), r = expm1(diff(cum[kk])) (nk - 1), *ann = expm1((cum_n - cum_1) / max(Jahre,
 * 1e-9)). kk nk Zeilen (1-basiert). n_nan 2 (NULL erlaubt): Zahl der NaN aus log1p(rate / 100) und aus log(defl) (R:
 * je eine Warnung „NaNs produced“). Längen: n_rate = n, n_defl = n (defl NULL: 0), cap_r >= max(nk - 1, 0),
 * cap_n_nan >= 2 (n_nan NULL: 0). */
int sl_da_rf(sl_ctx *cx, int64_t n, const double *day, int64_t n_rate, const double *rate, int64_t n_defl,
             const double *defl, int64_t nk, const int32_t *kk, int64_t cap_r, double *r, double *ann, double *cum,
             int64_t cap_n_nan, int64_t *n_nan) SL_NOTHROW;

/* Periodenwerte: letzte Zeile je Monat (unit SL_KAL_MONAT) bzw. Jahr (SL_KAL_JAHR) in idx (1-basiert, Platz für n),
 * *m Perioden; ret (Platz für n oder NULL) = c(value[idx_1] / value[1], value[idx_k] / value[idx_(k-1)]) - 1.
 * Länge: n_value = n (value NULL, nur ohne ret: 0). */
int sl_da_periods(sl_ctx *cx, int64_t n, const double *day, int64_t n_value, const double *value, int unit, int64_t *m,
                  int64_t *idx, double *ret) SL_NOTHROW;

/* Drawdown-Episoden (Läufe value < cummax(value)), stabil nach Tiefe sortiert: *nd Episoden; rows3 nd x 3 (Start =
 * Zeile vor dem ersten Tag unter dem Hoch, mindestens 1; Tief = erstes Minimum; Erholung, 0 = offen), depth nd
 * (negativ), days nd x 3 (bis Tief, bis Erholung (NA offen), gesamt); Platz für (n + 1) / 2 Episoden; rows3 == NULL:
 * nur zählen. Längen: n_value = n; mit rows3 cap_rows3 >= 3 e, cap_depth >= e, cap_days >= 3 e (e = (n + 1) / 2;
 * ohne rows3 alle Felder NULL erlaubt, je NULL: 0). */
int sl_da_drawdowns(sl_ctx *cx, int64_t n, const double *day, int64_t n_value, const double *value, int64_t *nd,
                    int64_t cap_rows3, int32_t *rows3, int64_t cap_depth, double *depth, int64_t cap_days, double *days)
    SL_NOTHROW;

/* Kennzahlen einer Reihe: handel n (1 = echter Wert; die erste Zeile ist immer Basis; NULL = alle), rate n (Prozent
 * p. a.), defl n oder NULL, b0 Bezugswert (100 bei einem Ergebnis von simulation(), sonst value[1]), ppy, levels nlev.
 * out SL_DA_NKZ + 4 nlev: start_value, end_value, years, total_return, cagr, volatility, sharpe, sortino, calmar,
 * max_drawdown, avg_drawdown, ulcer_index, upi, longest_drawdown_days, recovery_factor, required_to_recover, skewness,
 * excess_kurtosis, best_day, worst_day, best_month, worst_month, best_year, worst_year, positive_months, avg_gain,
 * avg_loss, gain_loss_ratio, dahinter je Stufe var_daily, cvar_daily, var_monthly, cvar_monthly. lgl 2: Schiefe bzw.
 * Kurtosis logisches NA (R). rw 5: Zahl leerer Mengen wie R's Warnungen (max(abs(ex)), max(r), min(r)) und die NaN
 * aus log1p(rate / 100) und log(defl) wie bei sl_da_rf. regel 0 (andere Werte vorgesehen: Schwelle SL_SD_FLACH;
 * interner Fehler). Längen: n_value = n, n_handel = n (handel NULL: 0), n_rate = n, n_defl = n (defl NULL: 0),
 * cap_out >= SL_DA_NKZ + 4 nlev, cap_lgl >= 2, cap_rw >= 5. */
int sl_da_metrics(sl_ctx *cx, int64_t n, const double *day, int64_t n_value, const double *value, int64_t n_handel,
                  const int *handel, int64_t n_rate, const double *rate, int64_t n_defl, const double *defl, double b0,
                  double ppy, int nlev, const double *levels, int regel, int64_t cap_out, double *out, int64_t cap_lgl,
                  int *lgl, int64_t cap_rw, int64_t *rw) SL_NOTHROW;

/* Rollierende Kennzahlen auf Monatsbasis über w Monate: Monatswerte von value (Startwert vorn), Benchmark as-of
 * (letzter Wert am oder vor dem Monatsende, sl_kal_asof; ungültige Werte NA; nb = 0: ohne), cum n kumulierter Log-Zins
 * (sl_da_rf). *m Zeilen (0: Reihe zu kurz), row m Monatsenden (1-basiert, Platz für n), out m x 6 spaltenweise (cagr,
 * volatility, sharpe, max_drawdown, beta, excess_cagr; Platz für 6 n). *n_nach_ende: Zeilen nach dem letzten Benchmarktag
 * (gezählt). regel 0 = as-of ohne Grenze wie bis 1.6.6, 1 (seit 1.7.0) = nach dem letzten Benchmarktag NA.
 * Längen: n_value = n, n_cum = n, n_val_b = nb (val_b NULL: 0), cap_out >= 6 n. */
int sl_da_rolling(sl_ctx *cx, int64_t n, const double *day, int64_t n_value, const double *value, int64_t n_cum,
                  const double *cum, int64_t nb, const double *day_b, int64_t n_val_b, const double *val_b, int64_t w,
                  int regel, int64_t *m, int32_t *row, int64_t cap_out, double *out, int64_t *n_nach_ende) SL_NOTHROW;

/* Gemeinsame Tage von k Reihen (day hintereinander, n k Längen): Tage der ersten Reihe in ihrer Reihenfolge, die in
 * allen anderen vorkommen, ohne Doppel (R Reduce(intersect, ...)); sortieren != 0: aufsteigend (sort(intersect(...))).
 * common: Platz für n[0]. Längen: n_day = Summe von n (day NULL: 0), cap_common >= n[0]. */
int sl_da_common(sl_ctx *cx, int k, const int64_t *n, int64_t n_day, const double *day, int sortieren,
                 int64_t cap_common, double *common, int64_t *nc) SL_NOTHROW;

/* Benchmark-Kennzahlen auf den gemeinsamen Tagen von Reihe s und Benchmark b (.da_benchmark): handel_s ns bzw.
 * handel_b nb (1 = echter Wert, NULL = alle), rate_s ns (Prozent p. a.), defl_s ns oder NULL, ppy, cagr_s, cagr_b.
 * Renditen von echtem zu echtem gemeinsamen Tag (keine der beiden Reihen aufgefüllt; die erste gemeinsame Zeile ist
 * Basis). *nkeep: Zahl dieser Renditen; *code 1 bei *nkeep < 3 (out unberührt), sonst 0 und out 14: alpha, beta,
 * correlation, r_squared, correlation_up, correlation_down, up_capture, down_capture, capture_spread, active_return,
 * tracking_error, information_ratio, m2, treynor. sd0 3: Warnmerker „the standard deviation is zero“ der drei
 * Korrelationen (gesamt, Benchmark steigend, fallend); n_nan 2 (oder NULL) wie bei sl_da_rf. regel 0 = ppy wie
 * übergeben, 1 (seit 1.7.0) = ppy aus den gemeinsamen Renditen (Zahl der Renditen je Jahr der Spanne der behaltenen
 * Tage, sl_kal_ppy Regel 1; ppy wird dann nicht gelesen). Längen: n_val_s = ns, n_handel_s = ns, n_rate_s = ns,
 * n_defl_s = ns, n_val_b = nb, n_handel_b = nb (handel_s, defl_s, handel_b NULL: 0), cap_out >= 14, cap_sd0 >= 3,
 * cap_n_nan >= 2 (n_nan NULL: 0). */
int sl_da_benchmark(sl_ctx *cx, int64_t ns, const double *day_s, int64_t n_val_s, const double *val_s,
                    int64_t n_handel_s, const int *handel_s, int64_t n_rate_s, const double *rate_s, int64_t n_defl_s,
                    const double *defl_s, int64_t nb, const double *day_b, int64_t n_val_b, const double *val_b,
                    int64_t n_handel_b, const int *handel_b, double ppy, double cagr_s, double cagr_b, int regel,
                    int64_t cap_out, double *out, int64_t *nkeep, int64_t cap_sd0, int *sd0, int64_t cap_n_nan,
                    int64_t *n_nan, int *code) SL_NOTHROW;

/* Korrelationen der Tages- und Monatsrenditen von k Reihen auf ihren gemeinsamen Tagen (result_analysis): day und val
 * hintereinander (n k Längen). *nc gemeinsame Tage, *nm Monatsrenditen (Monatsenden ohne Startwert). *code 1: keine
 * Matrix (k < 2 oder *nc <= 30); 2: Cd gerechnet, genau eine Monatsrendite (R: Fehler von cor()); 0: Cd und Cm (je
 * k x k). sd0 2: Warnmerker der beiden Korrelationen. regel 0 (handel NULL) = Tagesrenditen aller gemeinsamen Zeilen
 * wie bis 1.6.6; regel 1 (seit 1.7.0): handel (Werte hintereinander wie val, 1 = echter Wert) und Tagesrenditen nur von
 * echtem zu echtem gemeinsamen Tag (keine Reihe aufgefüllt; die erste gemeinsame Zeile ist Basis).
 * Längen (s = Summe von n): n_day = s, n_val = s, n_handel = s (je NULL: 0), cap_Cd >= k k, cap_Cm >= k k,
 * cap_sd0 >= 2. */
int sl_da_cor(sl_ctx *cx, int k, const int64_t *n, int64_t n_day, const double *day, int64_t n_val, const double *val,
              int64_t n_handel, const int *handel, int regel, int64_t *nc, int64_t *nm, int64_t cap_Cd, double *Cd,
              int64_t cap_Cm, double *Cm, int64_t cap_sd0, int *sd0, int *code) SL_NOTHROW;

/* Zeilen einer Eingabereihe (.da_series): Zeilen mit Datum (day nicht NaN) stabil nach Datum, je Datum die letzte
 * Zeile mit Wert (sonst die letzte), führende und nachlaufende Zeilen ohne Wert weg. rows: Platz für n, *m Zeilen
 * (1-basiert); *n_ohne Zeilen ohne Datum, *n_doppelt doppelte Daten; *code 1: kein Wert (*m = 0).
 * Länge: n_value = n. */
int sl_da_reihe(sl_ctx *cx, int64_t n, const double *day, int64_t n_value, const double *value, int64_t *m,
                int64_t *rows, int64_t *n_ohne, int64_t *n_doppelt, int *code) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
