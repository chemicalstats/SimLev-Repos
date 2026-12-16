/* core/slc_tak_tac.h – Rechnungen der Taktik (SimLev core, seit 1.7.0)
 * Zweck:      Zielgewichte und ihre Bausteine (.as_weights, Regelauswahl von tactical_rules, tactical_rotation,
 *             Risiko des Portfolios .risk_vol, Exposure von tactical_target_volatility und
 *             tactical_conditional_volatility, .risk_weights, tactical_blend, tactical_glidepath, Gewichte, Wechsel und
 *             Termine von tactical_simulation) an einer Stelle für R, Python und Julia (bis 1.6.6 je Sprache eine
 *             Fassung in tak_tactical.R/.py/.jl; das Risikomaß je Zeile, der expandierende Median und das Drawdown-Polster
 *             bis 1.6.6 in der damaligen Datei research_core_impl.h). Prüfungen, Momentum-Scores, Schwankung der Rotation (rot_vol im
 *             geteilten Kern), Handelstage (Kernstelle trading_mask über die Sprache), Namen, Tabellen, Attribute und
 *             Meldungen bleiben in den Sprachen.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Summen über die Bausteine mit R-Regeln
 *             (sl_r_rowsums, sl_r_sum, sl_r_cumsum, long double), Potenz sl_r_pow1, Quantile sl_r_quantile Typ 7,
 *             Perioden sl_kal_period_last, Halten sl_kal_hold, Zuordnung sl_kal_match, Füllen nur sl_kal_spalte,
 *             Perioden je Jahr sl_kal_ppy, Ausführungszeilen sl_kal_termin; binäre Operationen mit zwei Eingaben nach
 *             IEEE (ein Zustand fehlend). Matrizen spaltenweise, Zeilen 1-basiert, Tage als double. Handelstage
 *             nur als Argument handel (NULL = heutige Regel der Funktion), nie aus NA, filled oder Bewegung selbst
 *             abgeleitet, außer der heutigen Regel bei handel = NULL. regel 0 = Regeln von 1.6.6, andere Werte
 *             vorgesehen (interner Fehler). Kein Zufall, keine Threads.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/tac_fuzz.R (gegen R 1.6.6), vol_fuzz.R, handel_fuzz.R,
 *             mom_fuzz.R, rolling_fuzz.R und der Katalog (planung, optimierung).
 */
#ifndef SLC_TAK_TAC_H
#define SLC_TAK_TAC_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Längen der Felder (alle Funktionen dieses Kopfs): n_<feld> = Zahl der Werte eines Eingabefelds (geprüft auf
 * Gleichheit), cap_<feld> = Platz eines Ausgabefelds (geprüft auf mindestens); ein Feld, das NULL sein darf, hat dann
 * die Länge 0. Felder aus Zeigern (kurs, w): Zahl der Zeiger n_<feld> und je Zeiger die Länge n_je_<feld>[j].
 * Falsche Längen: SL_EARG mit Text „interner Fehler: <Funktion>: …“, vor jeder Arbeit. */

/* Gewichte (.as_weights): je Zelle nicht endlich -> 0, < 0 -> 0, Zeilensumme s (long double); *n_bad = Zahl der
 * Zeilen mit s <= 0; nur bei *n_bad = 0 out = W / s (sonst out unberührt). W, out n × k (n_W = n k, cap_out >= n k). */
int sl_tac_weights(sl_ctx *cx, int64_t n, int64_t k, int64_t n_W, const double *W, int64_t cap_out, double *out,
                   int64_t *n_bad) SL_NOTHROW;

/* Regelauswahl (tactical_rules): cond n × nr (1, 0, NA/NaN; NA -> 0 über sl_kal_spalte mit Rolle Ereignis), P
 * (nr + 1) × k (Zeile 1 default, dann je Regel); regime[i] = erste Regel mit Wert != 0, sonst 0; W = P[regime + 1, ]
 * (n × k, vor sl_tac_weights). Längen: n_cond = n nr, n_P = (nr + 1) k, cap_W >= n k; regime n; nr <= 2^31 - 1
 * (Regelnummern in regime als int). */
int sl_tac_regime(sl_ctx *cx, int64_t n, int64_t nr, int64_t n_cond, const double *cond, int64_t k, int64_t n_P,
                  const double *P, int *regime, int64_t cap_W, double *W) SL_NOTHROW;

/* Rotation (tactical_rotation): S n × nall Scores; ja (na), sj (ns), cj (nc): Spalte in S (1-basiert) je Anlage,
 * sicherer Anlage, Kanarie; oa (na), so (ns): Spalte im Ergebnis (1 ... nout). Termine = Periodenenden von unit mit
 * mindestens top endlichen Scores der Anlagen; Auswahl stabil absteigend; vol n × na oder NULL (gleich gewichtet);
 * breadth NaN = Zahl der Kanarien; tol 0 (Gleichstand, vorgesehen). handel n (oder NULL = alle Zeilen; seit 1.7.0):
 * Periodenende = letzter Handelstag der Periode. H n × nout (vor sl_tac_weights), rows Platz für n
 * Termine (1-basiert), *nrows. *code 0 in Ordnung, 1 kein Termin mit vollem vol (*los_asset = Index in ja der ersten
 * gewählten Anlage ohne vol am letzten Termin), 2 keine Termine. *aus_n Termine nach dem ersten gültigen, die wegen
 * vol entfallen, *aus_row Zeile und *aus_asset Index in ja des ersten (für den Hinweis). *can_n (seit 1.7.0): Zahl
 * der Termine, an denen mindestens eine Kanarie keinen endlichen Score hat (sie zählt dort nicht als negativ; die
 * Sprache warnt), *can_row Zeile des ersten. Längen: n_day = n, n_handel = n (0 bei NULL), n_S = n nall, n_vol = n na
 * (0 bei NULL), n_oa = na, n_so = ns, cap_H >= n nout. */
int sl_tac_rotation(sl_ctx *cx, int64_t n, int64_t n_day, const double *day, int unit, int64_t n_handel,
                    const int *handel, int64_t nall, int64_t n_S, const double *S, int na, const int *ja, int ns,
                    const int *sj, int nc, const int *cj, int top, int absolute, double breadth, int64_t n_vol,
                    const double *vol, int nout, int64_t n_oa, const int *oa, int64_t n_so, const int *so, double tol,
                    int64_t cap_H, double *H, int64_t *rows, int64_t *nrows, int *code, int64_t *aus_n,
                    int64_t *aus_row, int *aus_asset, int *los_asset, int64_t *can_n, int64_t *can_row) SL_NOTHROW;

/* Risiko des Portfolios (.risk_vol): kurs k Spalten (roh, je n Werte; LOCF mit führenden NA über sl_kal_spalte),
 * Wr n × k Gewichte der Risikoanlagen, day n Tage. Renditen x[i] / x[i-1] - 1 (nicht endlich -> 0), rs = Zeilensumme
 * von Wr, Wn = Wr / (rs > 0 ? rs : 1) (rs NA: NA wie R ifelse), pr[i] = Summe Wn[i-1, ] R[i, ] (pr[0] = 0), move =
 * |pr| > 0 (0/1, NA bei pr NA; handel NULL = diese Regel; seit 1.7.0 handel n Werte: Handelstage der Risikoanlagen,
 * move = handel ab Zeile 2), ppy_mode 0: ppy_in, 1: aus move (sl_kal_ppy Regel 2; NA, wenn ein move NA ist), 2: wie 1,
 * das Risikomaß rechnet gleitend (mit handel: Handelstage der letzten 365,25 Kalendertage). Risikomaß je Zeile (measure 0 sd, 2 LPM, 3 VaR,
 * 4 ES; est 0 Fenster, 1 EWMA) mal sqrt(ppy); vol_move = vol, NA wo move 0. *code 1: k = 0 (Sprache meldet). Längen:
 * n_kurs = k Zeiger mit je n_je_kurs[j] = n Werten, n_Wr = n k, n_day = n, n_handel = n (0 bei NULL). Bereiche: measure
 * 0, 2, 3 oder 4, est 0 oder 1, alpha in (0, 1] (VaR und ES nehmen die k = max(1, floor(alpha window)) kleinsten der
 * letzten window Werte; k <= window). */
int sl_tac_risk_vol(sl_ctx *cx, int64_t n, int64_t k, int64_t n_kurs, const int64_t *n_je_kurs,
                    const double *const *kurs, int64_t n_Wr, const double *Wr, int64_t n_day, const double *day,
                    int64_t n_handel, const int *handel, int64_t window, int ppy_mode, double ppy_in, int measure,
                    double q, double alpha, int est, double lambda, double *rs, double *pr, int *move, double *ppy,
                    double *vol, double *vol_move, int *code) SL_NOTHROW;

/* Exposure der Zielvolatilität (tactical_target_volatility): reference 0 fest (target / 100), 1 expandierender Median
 * von vol (ab 63 Werten); Termine = Periodenenden von unit mit endlichem vol und ref; den = max(vol, 1e-6),
 * risk_floor (NaN = ohne), ref / den, ^exponent (nur bei exponent != 1), min(max_exposure), max(min_exposure) bei
 * min_exposure > 0, mal Polster cm (cushion NaN = ohne; pr n Portfoliorenditen, cushion_window Bewegungstage);
 * gehalten, davor 0. ref n (immer), cm n (oder NULL bei cushion NaN), expo n. rs für regel != 0 vorgesehen (darf NULL
 * sein). handel wie sl_tac_rotation (seit 1.7.0). *code 1: kein Termin (expo unberührt). Längen: n_handel, n_pr, n_rs
 * je n (0 bei NULL), n_vol = n; day, expo, ref, cm n. */
int sl_tac_exposure_tv(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel,
                       int64_t n_vol, const double *vol, int reference, double target, int64_t n_pr, const double *pr,
                       double cushion, int64_t cushion_window, double max_exposure, double min_exposure,
                       double exponent, double risk_floor, int64_t n_rs, const double *rs, int regel, double *expo,
                       double *ref, double *cm, int *code) SL_NOTHROW;

/* Exposure der bedingten Steuerung (tactical_conditional_volatility): grid = Monatsenden (Platz für n, *ng), th
 * ng × 3 (lower, upper, Vergleichswert; NA vor min_history Jahren), Quantile Typ 7 über die bisherigen endlichen
 * vol_move in einem Aufruf; Zustand je Zeile über die Schwellen des letzten Monatsendes; Termine = Periodenenden von
 * unit mit endlichem vol; inverse (fixed 0) bzw. fixed (1); Grenzen; gehalten, davor base; state n = Zustand am
 * letzten Termin (davor 0). lower, target NaN = ohne. *code Bit 1: alle oberen Schwellen NA (*jahre = verfügbare
 * Jahre), Bit 2: kein Termin (state, expo unberührt). rs für regel != 0 vorgesehen. handel wie sl_tac_rotation (seit
 * 1.7.0; auch die Monatsenden der Schwellen am letzten Handelstag des Monats). n >= 1. Längen: n_handel, n_rs je n
 * (0 bei NULL), n_vol = n_vol_move = n, cap_th >= 3 n; day, grid, state, expo n. */
int sl_tac_exposure_cv(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel,
                       int64_t n_vol, const double *vol, int64_t n_vol_move, const double *vol_move,
                       double base, double upper, double lower, double target, double min_history, double min_exposure,
                       double max_exposure, int fixed, double high_exposure, double low_exposure, int64_t n_rs,
                       const double *rs, int regel, int64_t *grid, int64_t *ng, int64_t cap_th, double *th, int *state,
                       double *expo, int *code, double *jahre) SL_NOTHROW;

/* Risikoteil skalieren (.risk_weights): W n × (k + 1) = (Wr * expo, 1 - expo * rs), < 0 -> 0 (vor sl_tac_weights).
 * regel 0: so (das Ziel gilt für den Risikoteil; ein Anteil der sicheren Anlage in Wr bleibt dort). regel 1 (seit
 * 1.7.0, Ziel für das Depot): Wr je Zeile auf Summe 1 normiert (Wr / rs, rs > 0; sonst wie regel 0), W = (Wr / rs *
 * expo, 1 - expo); expo ist dann der Risikoanteil des Depots. Längen: n_Wr = n k, n_rs = n_expo = n,
 * cap_W >= n (k + 1). */
int sl_tac_risk_weights(sl_ctx *cx, int64_t n, int64_t k, int64_t n_Wr, const double *Wr, int64_t n_rs,
                        const double *rs, int64_t n_expo, const double *expo, int regel, int64_t cap_W,
                        double *W) SL_NOTHROW;

/* Mischung (tactical_blend): je Feld von W (n × nout) die Summe von share[t] * w[t] über die Summanden t mit
 * col[t] = Spalte, in der Reihenfolge der Sprache, nach der Summenregel (slc_acc); col 1-basiert. Längen: n_share =
 * nterm, n_w = nterm Zeiger mit je n_je_w[t] = n Werten (jede gemischte Reihe hat n Werte), cap_W >= n nout; col
 * nterm. */
int sl_tac_blend(sl_ctx *cx, int64_t n, int64_t nout, int64_t nterm, const int *col, int64_t n_share,
                 const double *share, int64_t n_w, const int64_t *n_je_w, const double *const *w, int64_t cap_W,
                 double *W) SL_NOTHROW;

/* Glidepath (tactical_glidepath): Stufen an Zeile 1 und den Periodenenden von unit (handel wie sl_tac_rotation, seit
 * 1.7.0), Anteil p = (day - s) / (e - s) auf [0, 1] (e == s: day >= s), Gewicht (1 - p) f + p t (k Anlagen), gehalten.
 * W n × k (vor sl_tac_weights). Längen: n_handel = n (0 bei NULL), n_t = k, cap_W >= n k; day n, f k. */
int sl_tac_glide(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel, int64_t k,
                 const double *f, int64_t n_t, const double *t, double s, double e, int64_t cap_W,
                 double *W) SL_NOTHROW;

/* Gewichte und Termine von tactical_simulation: W = Wall[match(day, wday), ] (nw × k), je Spalte LOCF (führende
 * Lücke = erster Wert; sl_kal_spalte mit Rolle Stufe); lag > 0: Ausführungszeilen über sl_kal_termin mit handel
 * n × kh (kh 1 = eine Maske für alle Anlagen, kh = k je Anlage; NULL = alle Zeilen); change[i] = Summe |W[i] -
 * W[i-1]| > 1e-10 (0/1, NA wie R), ev = change, Periodenenden von rebal_unit (-1 = keine), Sparplantage dca_day
 * (Kalendertage, auf die nächste Zeile), ev[0] = 0; *switches = Summe change (-1 bei NA); w0 = max(W[1, ], 1e-9) /
 * Summe. src n (oder NULL): Zeile von Wall (1-basiert, 0 = keine), aus der der Wert der ersten Spalte stammt (für die
 * Zeilennamen, die R bis 1.6.6 mitführte). regel 0 = 1.6.6; regel 1 (seit 1.7.0, kh = 1): ein Zielgewicht gilt erst
 * ab einem Handelstag (an Zeilen mit handel 0 der Wert der letzten Handelstagszeile), Pflegetermine am letzten
 * Handelstag der Periode, Sparplantage auf den nächsten Handelstag. Längen: n_Wall = nw k, n_handel = n kh (0 bei
 * NULL), n_dca_day = ndca, cap_W >= n k; day, change, ev, src n, wday nw, w0 k. */
int sl_tac_lag(sl_ctx *cx, int64_t n, const double *day, int64_t nw, const double *wday, int64_t k, int64_t n_Wall,
               const double *Wall, int64_t kh, int64_t n_handel, const int *handel, int64_t lag, int rebal_unit,
               int64_t ndca, int64_t n_dca_day, const double *dca_day, int regel, int64_t cap_W, double *W,
               int *change, int *ev, int64_t *switches, double *w0, int64_t *src) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
