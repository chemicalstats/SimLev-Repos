/* core/slc_models.h – Modelle der C-Bibliothek slc (SimLev core): GARCH/GJR(1,1),
 * verallgemeinerte Pareto-Verteilung, DCC(1,1), MS-GARCH mit HMM-Starts, Bootstrap-Kerne
 *
 * Verfahren:  siehe die Kerndateien slc_gmo_garch.cpp, slc_gmo_gpd.cpp, slc_abh_dcc.cpp,
 *             slc_gfe_msgarch.cpp, slc_gmo_msgarch.cpp, slc_boo_boot.cpp, slc_gfe_boot.cpp, slc_kon_backcast.cpp; jede nennt ihre Quellen.
 * Quellen:    Literatur je Kerndatei.
 * Konstanten: keine.
 * Reinraum:   geschrieben nur nach den genannten Quellen und dem eigenen SimLev-Code; kein Code und
 *             keine Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen (rugarch,
 *             Rsolnp, evd, MSGARCH).
 * Prüforakel: rugarch 1.5-6, evd 2.3-7.1, MSGARCH 2.51 und die bisherigen eigenen Kerne (nur
 *             Plausibilität).
 *
 * Eingebunden von slc.h (eine Zeile); nicht direkt einbinden.
 *
 * Felder: double spaltenweise, führende Dimension = Zeilenzahl; Indizes in Ein- und Ausgaben
 * 1-basiert (int32_t). Nur Punktschätzer (keine Standardfehler, keine Hesse-Matrix).
 * Ziehende Funktionen (sl_boot_*) ziehen nur aus dem übergebenen Strom sl_rng *.
 */
#ifndef SLC_MODELS_H
#define SLC_MODELS_H

#include <stdint.h>

#include "slc.h"

struct sl_opt_ctrl;   /* slc_gop_opt.h (Steuerwerte der Optimierer; NULL = Standard des Modells) */

#ifdef __cplusplus
extern "C" {
#endif

/* ── GARCH(1,1) und GJR-GARCH(1,1) (slc_gmo_garch.cpp) ─────────────────────── */

/* Schätzweg (sl_garch11_estimate) */
enum { SL_GARCH_KONSTANT = 0, SL_GARCH_ML = 1, SL_GARCH_MOMENTE = 2, SL_GARCH_RAND = 3 };

/* s2[0] = s2_init, s2[t] = omega + (alpha + gamma 1{eps[t-1] < 0}) eps[t-1]^2 + beta s2[t-1],
 * Untergrenze 1e-14 (wie der frühere Filter garch_filter) */
int sl_garch11_filter(sl_ctx *cx, int n, const double *eps, double omega, double alpha, double beta,
                      double gamma, double s2_init, double *s2) SL_NOTHROW;
/* Umparametrisierung (wie .ms_garch_unpack mit K = 1): theta = (mu, log omega, a, [g], b) mit
 * (alpha, beta) = exp(a, b) / (1 + Summe) bzw. bei GJR (alpha/2, (alpha + gamma)/2, beta) =
 * exp(a, g, b) / (1 + Summe), also gamma < 0 zulässig, solange alpha + gamma > 0 (bis 1.0.0
 * (alpha, gamma/2, beta) mit gamma >= 0); par = (mu, omega, alpha, beta, gamma).
 * theta hat 4 (gjr = 0) bzw. 5 Werte. pack: Umkehrung; verlangt omega, alpha, beta > 0,
 * alpha + gamma > 0 (gjr) und alpha + gamma/2 + beta < 1, sonst SL_EARG. */
int sl_garch11_npar(int gjr) SL_NOTHROW;
void sl_garch11_unpack(int gjr, const double *theta, double *par) SL_NOTHROW;
int sl_garch11_pack(sl_ctx *cx, int gjr, const double *par, double *theta) SL_NOTHROW;
/* NLL = 1/2 sum (log 2 pi + log s2_t + eps_t^2 / s2_t), eps = e - mu, an par (5 Werte; gamma
 * wird bei gjr = 0 nicht gelesen); s2_init = NaN: Stichprobenvarianz von e. Nicht endlich -> +Inf. */
int sl_garch11_nll(sl_ctx *cx, int n, const double *e, int gjr, const double *par, double s2_init,
                   double *nll) SL_NOTHROW;
/* GJR-NLL (wie im Fit; mit sl_garch11_nll gleich bis auf Rundung, relativ <= 1e-15) und ihr
 * analytischer Gradient nach theta (Vorwärtsrekursion der Ableitungen von s2, siehe slc_gmo_garch.cpp);
 * auch sGARCH (gjr = 0). theta und grad haben sl_garch11_npar(gjr) Werte (4 bzw. 5);
 * s2_init = NaN: Stichprobenvarianz. Nicht endlich: nll = +Inf, grad = NaN. */
int sl_garch11_grad(sl_ctx *cx, int n, const double *e, int gjr, const double *theta, double s2_init,
                    double *nll, double *grad) SL_NOTHROW;
/* ML-Punktschätzer. GJR: Raster-Startwerte, BFGS von allen sieben Rasterpunkten mit analytischem
 * Gradienten, ctrl NULL: maxit 500, reltol 1e-10. sGARCH: ein Lauf Trust-Region-Newton mit
 * exakter Hesse-Matrix und Schranken (omega, alpha, beta >= 0, alpha + beta <= 1 - 2^-50) vom besten von
 * 20 ausgewerteten Startpunkten; von ctrl gilt nur maxit (> 0; sonst 200), code 0 konvergiert, 1 maxit;
 * par = (mu, omega, alpha, beta, gamma), loglik, code (wie optim$convergence).
 * Fehler: n < 10 SL_ESMALL, nicht endliche Werte SL_ENONFINITE, Varianz 0 SL_EARG. */
int sl_garch11_fit(sl_ctx *cx, int n, const double *e, int gjr, const struct sl_opt_ctrl *ctrl,
                   double *par, double *loglik, int *code) SL_NOTHROW;
/* Ganze Stufe wie .fit_garch11: Varianz < 1e-16 -> "konstant"; sonst ML, bei Fehler oder
 * nicht endlichem Ergebnis Momente (alpha 0.08, beta 0.88, gamma 0.04 bei gjr); eine Randlösung der ML-Schätzung
 * (omega nicht > 0 oder max(alpha, alpha + gamma) <= 1e-6) fällt auf konstante Schwankung zurück (SL_GARCH_RAND:
 * mu Stichprobenmittel, omega Stichprobenvarianz, alpha = beta = gamma = 0; seit 1.7.0). Danach Filter mit Start
 * Stichprobenvarianz nach ML und Rückfall (seit 1.6.5 wie die Likelihood), nach Momenten
 * omega / max(1e-6, 1 - alpha - beta - gamma/2); z = (e - mu)/sqrt(s2) (nicht endlich -> 0, dann zentriert und auf
 * Streuung 1 gebracht; seit 1.7.1 mit raw != 0 ohne diesen Schritt, die rohen Residuen wie arch std_resid).
 * Persistenz alpha + beta + kappa gamma mit kappa = mean(z^2 1{z < 0}) der gezogenen Residuen z (GJR, seit
 * 1.7.0; ohne gamma alpha + beta), s2_init = omega / (1 - Persistenz) bzw. Stichprobenvarianz ab 0.9999 und beim
 * Rückfall, seit 1.7.1 auch bei Langfrist-Volatilität außerhalb 0,5- bis 2-fach der Daten; Rand seit 1.7.1 auch bei
 * omega <= 1e-6 x Stichprobenvarianz. par (5), loglik (NaN außer bei ML), code (-1 außer bei ML), method (SL_GARCH_*),
 * s2 (n), z (n), s2_init, persistence; seit 1.7.1 warn (Bits: 1 Persistenz >= 0.99, 2 Persistenz >= 1, 4 Langfrist-
 * Volatilität außerhalb 0,5- bis 2-fach; 0 bei Rand und konstant) und lv_ratio = sqrt(omega / (1 - Persistenz) /
 * Stichprobenvarianz) (NaN bei Persistenz >= 1 und konstant). Fehler nur bei leeren oder nicht endlichen Eingaben und Abbruch. */
int sl_garch11_estimate(sl_ctx *cx, int n, const double *e, int gjr, int raw, double *par, double *loglik,
                        int *code, int *method, double *s2, double *z, double *s2_init,
                        double *persistence, int *warn, double *lv_ratio) SL_NOTHROW;

/* ── Verallgemeinerte Pareto-Verteilung (slc_gmo_gpd.cpp) ─────────────────── */

/* NLL der Überschreitungen x (>= 0) an (scale, shape); außerhalb des Trägers +Inf */
int sl_gpd_nll(sl_ctx *cx, int n, const double *x, double scale, double shape, double *nll) SL_NOTHROW;
/* Startwerte aus wahrscheinlichkeitsgewichteten Momenten (Hosking, Wallis 1987) */
int sl_gpd_pwm(sl_ctx *cx, int n, const double *x, double *scale, double *shape) SL_NOTHROW;
/* ML in (log scale, shape), shape in [-0.999, 10], projizierter BFGS mit analytischem Gradienten
 * (ctrl NULL: maxit 500, reltol 1e-12). Fehler: n < 10 SL_ESMALL; shape an einer Schranke SL_ECONV. */
int sl_gpd_fit(sl_ctx *cx, int n, const double *x, const struct sl_opt_ctrl *ctrl, double *scale,
               double *shape, double *loglik, int *code) SL_NOTHROW;

/* ── DCC(1,1) (slc_abh_dcc.cpp) ───────────────────────────────────────────── */

/* Korrelationsteil der Quasi-Log-Likelihood; Z n x k, Qbar k x k. Rt (NULL oder n x k(k-1)/2,
 * nur bei keep). Nicht positiv definit: nll = 1e10, ok = 0, Rt ab dieser Zeile NA. */
int sl_dcc_filter(sl_ctx *cx, int n, int k, const double *Z, double a, double b, const double *Qbar,
                  int keep, double *nll, double *Rt, int *ok) SL_NOTHROW;
/* über s = 0.999 plogis(th1), a = s plogis(th2), b = s - a, Start (qlogis(0.98/0.999),
 * qlogis(0.03/0.98)). BFGS mit analytischem Gradienten vom Start
 * (ctrl NULL: maxit 500, reltol 1e-12, gtol 1e-8; ctrl gilt nur
 * für BFGS); scheitert BFGS, Nelder-Mead wie bis 1.1.0 (maxfev 2000, reltol 1e-10).
 * theta (NULL oder 2 Werte) = bester Punkt; code: Ergebnis des letzten Verfahrens. */
int sl_dcc_fit(sl_ctx *cx, int n, int k, const double *Z, const double *Qbar, const struct sl_opt_ctrl *ctrl,
               double *a, double *b, double *nll, int *code, double *theta) SL_NOTHROW;
/* Wie sl_dcc_fit, dazu ein Startraster a in {0,01; 0,03; 0,05; 0,1; 0,2; 0,3} mal b in {0,5; 0,7; 0,8; 0,9; 0,95;
 * 0,97} mit a + b < 0,999: ist der beste Rasterpunkt echt besser als die Schätzung vom bisherigen Start, eine zweite
 * Schätzung von dort; das bessere Ergebnis zählt (sonst bitgleich mit sl_dcc_fit). */
int sl_dcc_fit_raster(sl_ctx *cx, int n, int k, const double *Z, const double *Qbar, const struct sl_opt_ctrl *ctrl,
                      double *a, double *b, double *nll, int *code, double *theta) SL_NOTHROW;

/* ── Backcast (slc_kon_backcast.cpp) ──────────────────────────────────────────── */

/* Problem der Zielfunktion von backcast_fit (r/R/kon_backcast.R) über m Zeilen des Fit-Fensters (in allen Funktionen unten
 * dieselben Argumente m … hnorm): r_t = ((beta lev) x_t + c1_t) - c2_t - spread sp_t - drag dr_t (x == NULL:
 * Regression, r_t = c1_t - spread sp_t - drag dr_t; c2 darf NULL sein), Beobachtungen an pos (nobs Werte, 1-basiert,
 * aufsteigend) mit Log-Kursen logp. objective 1 level, 2 return, 3 hybrid (Gewicht hw des Renditeterms); loss 1 rmse,
 * 2 mse, 3 mae, 4 median, 5 max; horizon >= 1; hnorm: Normierung des hybriden Ziels (seit 1.7.0: 0 = beide mittleren
 * Quadrate in Einheiten der Wirkung von drag, 1 = ohne Normierung wie bis 1.6.6).
 * par = (drag, spread, beta); fit: nfit Indizes (1 drag, 2 spread, 3 beta). Eine Zielfunktion für alle Wege
 * (kompensierte Summen). */
/* Wert f (nicht endlich wie in R: +Inf bzw. NaN), wenn g != NULL der analytische Gradient nach den nfit gefitteten
 * Parametern (für mae, median, max der aktive Zweig); e_lvl (nobs) und e_ret (max(nobs - horizon, 0)) oder NULL. */
int sl_backcast_obj(sl_ctx *cx, int m, const double *x, const double *c1, const double *c2, double lev,
                    const double *sp, const double *dr, int nobs, const int32_t *pos, const double *logp,
                    int objective, int loss, int horizon, double hw, int hnorm, const double *par, int nfit,
                    const int32_t *fit, double *f, double *g, double *e_lvl, double *e_ret) SL_NOTHROW;
/* Verlust (loss 1–5) über die endlichen Werte von e (keiner: +Inf), wie .bc_loss */
int sl_backcast_loss(sl_ctx *cx, int64_t n, const double *e, int loss, double *value) SL_NOTHROW;
/* Gitter für den Parameter which (1–3) ab par0: vals (ng Zielwerte), ibest (erstes Minimum, 1-basiert), vmin (min wie
 * R), mit metrics die besten Gitterindizes je Kennzahl der Fehlerspalten 0 - expm1(e_lvl) (mbest 6, wie
 * sl_backcast_metric_table); rand = Schätzwert am Gitterrand. */
int sl_backcast_grid(sl_ctx *cx, int m, const double *x, const double *c1, const double *c2, double lev,
                     const double *sp, const double *dr, int nobs, const int32_t *pos, const double *logp,
                     int objective, int loss, int horizon, double hw, int hnorm, const double *par0, int which,
                     int64_t ng, const double *grid, int metrics, double *vals, int64_t *ibest, double *vmin,
                     int32_t *mbest, int *rand) SL_NOTHROW;
/* Brent (wie optimize mit tol) für den Parameter which in [lo, hi]; value = Zielwert am Minimum (eine weitere
 * Auswertung), nbad = Zahl nicht endlicher Werte der Suche (dort DBL_MAX), rand = am Rand (1e-6 der Breite). */
int sl_backcast_fit1(sl_ctx *cx, int m, const double *x, const double *c1, const double *c2, double lev,
                     const double *sp, const double *dr, int nobs, const int32_t *pos, const double *logp,
                     int objective, int loss, int horizon, double hw, int hnorm, const double *par0, int which,
                     double lo, double hi, double tol, double *par, double *value, int64_t *nbad, int *rand) SL_NOTHROW;
/* Fit wie .sl_optim(method = "L-BFGS-B") in backcast_fit: projizierter BFGS in [lo, hi] (nfit Werte)
 * vom Start par0[fit]; Gradient analytisch für rmse, mse, hybrid, sonst zentrale Differenzen; ctrl
 * NULL: maxit 100, reltol 1e7 eps, gtol 1e-8, xtol eps. Ergebnis: par (nfit Werte), value, code, rand (Bit k:
 * Parameter k am Rand, 1e-6 der Breite; NULL erlaubt). */
int sl_backcast_fit(sl_ctx *cx, int m, const double *x, const double *c1, const double *c2, double lev,
                    const double *sp, const double *dr, int nobs, const int32_t *pos, const double *logp,
                    int objective, int loss, int horizon, double hw, int hnorm, const double *par0, int nfit,
                    const int32_t *fit, const double *lo, const double *hi, const struct sl_opt_ctrl *ctrl,
                    double *par, double *value, int *code, int *rand) SL_NOTHROW;
/* Kennzahlen je Spalte von err (n × G, NA erlaubt): median, mean, mean(a a), Wurzel, max von a = |x ohne NA| und
 * |letzter endlicher Wert|; best 6: erstes Minimum je Kennzahl (1-basiert); M 6 × G oder NULL. */
int sl_backcast_metric_table(sl_ctx *cx, int64_t n, int64_t G, const double *err, int32_t *best, double *M) SL_NOTHROW;
/* Diagnosen (wie .bc_diagnostics) aus der Modellrendite r (m Zeilen): out 9 = years, tracking_error,
 * tracking_difference, cagr_sim, cagr_product, final_deviation, max_abs_deviation, rmse_level, correlation; rel nobs;
 * flags Bit 0 = Standardabweichung 0 in cor (der Host warnt wie R), Bit 1 (seit 1.7.0) = cor² unter 0,9 (Hinweis der
 * Regressionsmodelle). day_obs: Tage der Beobachtungen. */
int sl_backcast_diag(sl_ctx *cx, int m, const double *r, int nobs, const int32_t *pos, const double *logp,
                     const double *day_obs, double *out, double *rel, int *flags) SL_NOTHROW;
/* Rechenteil von .bc_prepare: idx (gefüllt, mit fx), day, ter, rate (aufgelöst, verschoben, gefüllt) je n; Ausgaben je
 * n: x (Indexrendite um lag verschoben), dd, ter_cost (geometric: (1 + ter/100)^(dd/ter_basis) - 1), fin, sp_unit,
 * dr_unit. */
int sl_backcast_prep(sl_ctx *cx, int64_t n, const double *idx, const double *day, const double *ter,
                     const double *rate, double leverage, int geometric, double ter_basis, double rate_basis,
                     int64_t lag, double *x, double *dd, double *ter_cost, double *fin, double *sp_unit,
                     double *dr_unit) SL_NOTHROW;
/* Modellrenditen r (n): modell 0 Struktur (x, c1 = fin, c2 = ter_cost), 1 linear (x, c1 = dd, ab = Achsenabschnitt je
 * Kalendertag und Steigung: ab[0] dd + ab[1] x, seit 1.7.0), 2 Basis c1 gegeben (Spline); dieselbe Formel wie die
 * Zielfunktion. */
int sl_backcast_mr(sl_ctx *cx, int64_t n, int modell, const double *x, const double *c1, const double *c2,
                   double lev, const double *ab, const double *sp, const double *dr, const double *par, double *r) SL_NOTHROW;
/* Lag-Suche: cors 5 (k = -2..2; NA bei < 30 gemeinsamen endlichen Renditen), sd0 5 (cor-Warnung), lag, code 1 = keine
 * Korrelation bestimmbar. */
int sl_backcast_lag(sl_ctx *cx, int64_t n, const double *x, const double *prod, double lev, double *cors,
                    int *sd0, int *lag, int *code) SL_NOTHROW;
/* Fit-Fenster: Zeilen mit Produkt und Index (handel: in 1.7.0 nur NULL = diese Regel), start/end als Tage (NaN =
 * ohne); w0, w1 (1-basiert), code 1 = weniger als 20; Beobachtungen der Zeilen lo..hi (lo <= 0: w0..w1): pos
 * (relativ, 1-basiert), logp = log(prod), nobs. pos/logp mit Platz für hi - lo + 1 Werte. */
int sl_backcast_window(sl_ctx *cx, int64_t n, const double *prod, const double *idx, const double *day,
                       double start, double end, const int *handel, int64_t lo, int64_t hi, int64_t *w0,
                       int64_t *w1, int32_t *pos, double *logp, int64_t *nobs, int *code) SL_NOTHROW;
/* Regressionspaare der Beobachtungen pos (relativ zur Zeile lo): Produktrendite direkt aufeinanderfolgender Zeilen
 * y und Indexrendite xx, nur endliche; mit ddo (seit 1.7.0) auch dd der Zeile (Kalendertage); nok Paare. */
int sl_backcast_regpairs(sl_ctx *cx, int64_t n, const double *prod, const double *x, const double *dd, int64_t nobs,
                         const int32_t *pos, int64_t lo, double *y, double *xx, double *ddo, int64_t *nok) SL_NOTHROW;
/* gefittete Parameter: aus fit (Indizes 1–3) für modell (0 Struktur, sonst Regression) und Hebel lev; codes in der
 * Reihenfolge der Warnungen (4 beta bei Regression, 5 spread bei m(L) = 0, also 0 < L <= 1 (seit 1.7.0; bis 1.6.6
 * L = 1), 6 drag und spread gemeinsam); regel nur 0. */
int sl_backcast_fitset(sl_ctx *cx, int regel, int modell, double lev, int nfit, const int32_t *fit, int32_t *out,
                       int *nout, int *codes, int *ncodes) SL_NOTHROW;
/* Verkettungszeile: modus 0 none, 1 inception, 2 Datum sday (erster Produktkurs ab sday; code 1 = keiner); k0 0 = ohne;
 * last_obs = letzter Produktkurs (0 = keiner). */
int sl_backcast_k0(sl_ctx *cx, int64_t n, const double *prod, const double *day, int modus, double sday,
                   int64_t *k0, int64_t *last_obs, int *code) SL_NOTHROW;
/* Reststreuung (seit 1.7.0): Residuen Produkt- minus Modellrendite der Zeilen lo ... hi als Vorrat, Rückrechnungszeilen
 * 2 ... k0 (bzw. n ohne Verkettung) mit endlicher Modellrendite; ohne draws nur pool_n und back_n, mit draws (back_n
 * Indizes in 1 ... pool_n) out (n Werte, sonst 0). */
int sl_backcast_resid(sl_ctx *cx, int64_t n, const double *prod, const double *r_mod, int64_t lo, int64_t hi,
                      int64_t k0, const int32_t *draws, int64_t *pool_n, int64_t *back_n, double *out) SL_NOTHROW;
/* Verkettung (wie backcast): resid (seit 1.7.0; n Werte oder NULL) wird zur Modellrendite der Reihe value addiert; fill 1 locf, 3 linear, 5 stine (sl_kal_spalte), 8 model;
 * rebase NaN = ohne; Ausgaben je n value, ret, model, source (0 backcast, 1 product, 2 filled), last_obs, f0. handel
 * (seit 1.7.0; NULL = alle Zeilen): n Zeilen 0/1; prod, idx, r_mod und k0 beziehen sich dann auf die Handelszeilen,
 * die Ausgaben auf alle n Zeilen (ohne Handel der Vorwert, source 2 nach dem Verkettungstag, sonst 0; ret 0). */
int sl_backcast_chain(sl_ctx *cx, int64_t n, const double *prod, const double *idx, const double *r_mod,
                      const int *handel, const double *resid, int64_t k0, int fill, double rebase, double *value,
                      double *ret, double *model, int *source, int64_t *last_obs, int64_t *f0) SL_NOTHROW;

/* ── MS-GARCH und HMM (slc_gfe_msgarch.cpp und slc_gmo_msgarch.cpp) ───────────────────────────────── */

/* Hamilton-Filter mit parallelen Varianzpfaden (wie der frühere Kern ms_garch_impl.c): h, pred,
 * filt, lB je n x K; loglik = -Inf, sobald eine Mischungsdichte nicht endlich oder <= 0 ist. */
int sl_msgarch_filter(sl_ctx *cx, int n, const double *y, int K, const double *omega,
                      const double *alpha, const double *beta, const double *gamma, const double *P,
                      const double *xi0, double h1, double *h, double *pred, double *filt, double *lB,
                      double *loglik) SL_NOTHROW;
/* seit 1.7.1: geglättete Regimewahrscheinlichkeiten xs (Kim 1994) und Varianzpfade h je n x K zu den Parametern der
 * Schätzung (Filter mit h1 = Stichprobenvarianz, Start in der stationären Verteilung von P) */
int sl_msgarch_smooth(sl_ctx *cx, int n, const double *y, int K, const double *omega, const double *alpha,
                      const double *beta, const double *gamma, const double *P, double *xs, double *h) SL_NOTHROW;
int sl_msgarch_npar(int K, int gjr) SL_NOTHROW;                 /* K (3 bzw. 4) + K (K - 1) */
/* wie .ms_garch_unpack bzw. .ms_garch_pack (P K x K spaltenweise, Zeile = von); GJR je Regime
 * (alpha/2, (alpha + gamma)/2, beta) statt (alpha, gamma/2, beta), also gamma < 0 mit alpha + gamma > 0 */
void sl_msgarch_unpack(int K, int gjr, const double *theta, double *omega, double *alpha,
                       double *beta, double *gamma, double *P) SL_NOTHROW;
void sl_msgarch_pack(int K, int gjr, const double *omega, const double *alpha, const double *beta,
                     const double *gamma, const double *P, double *theta) SL_NOTHROW;
/* stationäre Verteilung (seit 1.6.5 direkt gelöst, sl_markov_stat_exact; nur bei singulärem System die
 * Potenziteration bis 1.6.4 mit höchstens 1000 Schritten) */
void sl_msgarch_stat(int K, const double *P, double *pi) SL_NOTHROW;
/* seit 1.6.5: stationäre Verteilung direkt (LU); 1 = gelöst, 0 = singulär/ungültig (pi unverändert) */
int sl_markov_stat_exact(int K, const double *P, double *pi) SL_NOTHROW;
/* seit 1.7.0: stationäre Erwartungen der parallelen Varianzpfade (Haas, Mittnik, Paolella 2004) aus P (K x K, Zeile
 * = von), der stationären Verteilung pi und den Parametern je Regime: H0[j + K k] = E[h_k | s = j] (K x K), V =
 * E[eps^2]; 1 = stationäre Lösung (alle Werte endlich und > 0), 0 sonst */
int sl_msgarch_uncvar(int K, const double *P, const double *pi, const double *om, const double *al, const double *be,
                      const double *ga, double *H0, double *V) SL_NOTHROW;
/* negative Log-Likelihood an theta (nicht endlich -> +Inf); h1 = NaN: Stichprobenvarianz von y
 * (ebenso in sl_msgarch_fit und sl_msgarch_starts) */
int sl_msgarch_nll(sl_ctx *cx, int n, const double *y, int K, int gjr, const double *theta,
                   double h1, double *nll) SL_NOTHROW;
/* negative Log-Likelihood (wie sl_msgarch_nll) und ihr analytischer Gradient nach theta (npar
 * Werte; vorwärts mitdifferenzierter Hamilton-Filter, siehe slc_gmo_msgarch.cpp). Nicht endliche
 * Likelihood: nll = +Inf, grad = NaN. K höchstens 64. */
int sl_msgarch_grad(sl_ctx *cx, int n, const double *y, int K, int gjr, const double *theta,
                    double h1, double *nll, double *grad) SL_NOTHROW;
/* BFGS (analytischer Gradient; ctrl NULL: maxit 500, reltol 1e-10) von jedem der nstart
 * Startpunkte (starts: npar x nstart); der beste Lauf gewinnt, bei Gleichstand der erste. K höchstens 64. */
int sl_msgarch_fit(sl_ctx *cx, int n, const double *y, int K, int gjr, int nstart,
                   const double *starts, double h1, const struct sl_opt_ctrl *ctrl, double *theta,
                   double *nll, int *code) SL_NOTHROW;
/* wie sl_msgarch_fit, die Starts auf bis zu nthreads Threads verteilt (nur mit SLC_THREADS übersetzt, sonst
 * und bei nthreads <= 1 nacheinander); Auswahl in fester Reihenfolge, Ergebnis unabhängig von nthreads. */
int sl_msgarch_fit_mt(sl_ctx *cx, int n, const double *y, int K, int gjr, int nstart,
                      const double *starts, double h1, const struct sl_opt_ctrl *ctrl, double *theta,
                      double *nll, int *code, int nthreads) SL_NOTHROW;
/* Startpunkte wie .ms_garch_fit: Familie 1 aus dem HMM-EM (falls es gelingt), Familie 2 aus der
 * Rangeinteilung der rollierenden Volatilität; je bester Rasterpunkt (all_pts = 0: höchstens 2
 * Spalten). all_pts = 1: danach die übrigen Rasterpunkte je Familie (sGARCH 5, GJR 9 mit
 * zwei Rasterpunkten gamma < 0; höchstens SL_MSGARCH_MAXSTART Spalten, sGARCH 12, GJR 20).
 * starts: npar x SL_MSGARCH_MAXSTART. */
#define SL_MSGARCH_MAXSTART 20   /* bis 1.0.0 12 */
/* SL_MSGARCH_MAXSTART für Hüllen ohne Zugriff auf das Makro (Julia; seit 1.6.4) */
int sl_msgarch_maxstart(void) SL_NOTHROW;
int sl_msgarch_starts(sl_ctx *cx, int n, const double *y, int K, int gjr, double h1, int all_pts,
                      int *nstart, double *starts) SL_NOTHROW;
/* ganzer Fit wie .ms_garch_fit: Starts (all_pts = 1; sGARCH 12, GJR 20), BFGS mit analytischem
 * Gradienten (sl_msgarch_fit_mt, nthreads Threads; Ergebnis unabhängig davon), Sortierung nach
 * unbedingter Varianz, letzter Filterlauf, Mischungsvarianz s2 (n), Viterbi-Pfad regimes (n, 1-basiert). */
int sl_msgarch_estimate_mt(sl_ctx *cx, int n, const double *y, int K, int gjr, double *omega,
                           double *alpha, double *beta, double *gamma, double *P, int32_t *regimes,
                           double *s2, double *loglik, int *code, int nthreads) SL_NOTHROW;
/* Baum-Welch-EM des univariaten Gauß-HMM wie .hmm_em mit Start .hmm_init_rank (Fenster win,
 * ridge = 1e-10 + 1e-6 var(x)); mu, S (Varianzen) je K, A K x K, ll, iter. */
int sl_hmm_em_univ(sl_ctx *cx, int n, const double *x, int K, int win, int max_iter, double tol,
                   double *mu, double *S, double *A, double *ll, int *iter) SL_NOTHROW;
/* skalierter Vorwärts-Rückwärts-Schritt des HMM: B Emissionsdichten T x K
 * (spaltenweise), A Übergangsmatrix K x K mit lda Zeilen, p0 Start (K); Ergebnisse al, be, ga (T x K), xi (K x K,
 * hier genullt), cs (T); tmp Arbeitsfeld (K). Gleitender Mittelwert über w Werte (inkl. aktueller Zeile;
 * Neumaier-Summe, alle 4096 Schritte neu aufgebaut): gap vor dem ersten vollen Fenster und bei nicht endlichem Wert
 * im Fenster. Seit 1.6.3 je eine Fassung für den HMM-Start von MS-GARCH und slk_por_research.h (hmm_fb_raw,
 * roll_mean_core). */
void sl_hmm_fb(int T, int K, const double *B, const double *A, int lda, const double *p0, double *al,
               double *be, double *ga, double *xi, double *cs, double *tmp) SL_NOTHROW;
void sl_roll_mean(int m, const double *x, int w, double gap, double *out) SL_NOTHROW;
/* Viterbi-Pfad wie .hmm_viterbi (lB n x K, lA K x K, lp0 K; erstes Maximum) */
int sl_hmm_viterbi(sl_ctx *cx, int n, int K, const double *lB, const double *lA, const double *lp0,
                   int32_t *path) SL_NOTHROW;

/* ── Bootstrap-Kerne (slc_boo_boot.cpp und slc_gfe_boot.cpp) ─────────────────────────────────────── */

int sl_boot_idx_iid(sl_ctx *cx, sl_rng *r, int n_src, int n_out, int32_t *idx) SL_NOTHROW;
int sl_boot_idx_block(sl_ctx *cx, sl_rng *r, int n_src, int n_out, int block_length, int circular,
                      int32_t *idx) SL_NOTHROW;
int sl_boot_idx_stationary(sl_ctx *cx, sl_rng *r, int n_src, int n_out, double L, int32_t *idx) SL_NOTHROW;
/* regimes (n, Werte 1 … K; andere zählen nicht), trans K x K */
int sl_boot_idx_regime(sl_ctx *cx, sl_rng *r, int n, const int32_t *regimes, int K,
                       const double *trans, int n_out, int32_t *idx) SL_NOTHROW;
int sl_boot_idx_tails(sl_ctx *cx, sl_rng *r, int n_out, double p_l, double p_r, int nb,
                      const int32_t *bulk_idx, int nl, const int32_t *left_idx, int nr,
                      const int32_t *right_idx, int32_t *idx) SL_NOTHROW;
/* ret n x k; type 0 Rademacher, 1 Mammen, 2 Standardnormal */
int sl_boot_wild(sl_ctx *cx, sl_rng *r, int n, int k, const double *ret, int type, double *out) SL_NOTHROW;
/* Spiegelung um das Spaltenmittel (2 mu - v, seit 1.7.0); Fehler bei v >= 2 oder 2 mu - v <= 0; neues Segment an Tag 1
 * und mit p_break vor jedem weiteren Tag, jedes Segment mit Wahrscheinlichkeit 1/2 gespiegelt (seit 1.7.1) */
int sl_boot_reset(sl_ctx *cx, sl_rng *r, int n, int k, const double *ret, double p_break, double *out) SL_NOTHROW;
/* Prüfung und Spaltenmittel (Mittelregel) des Verfahrens reset ohne Zufall: mu k (NULL erlaubt); code 0 in Ordnung,
 * 1 Bruttorendite >= 2, 2 Spiegelbild 2 mu - v <= 0, mit der ersten Stelle row/col (1-basiert; seit 1.7.0) */
int sl_boot_reset_check(sl_ctx *cx, int n, int k, const double *ret, double *mu, int *code, int *row, int *col) SL_NOTHROW;
/* base 0-basiert; joint 0/1 (übrige Reihen am Randtag über das Verhältnis bzw. unverändert; mit k > 1 ist der Randtag
 * der mit der nächsten Überschreitung, seit 1.7.0); out n_out x k, idx n_out */
int sl_boot_evt(sl_ctx *cx, sl_rng *r, int n, int k, const double *ret, int base, int joint, int n_out,
                double p_l, double thresh_l, double scale_l, double shape_l, int nl, const int32_t *pool_l,
                double p_r, double thresh_r, double scale_r, double shape_r, int nr, const int32_t *pool_r,
                int nb, const int32_t *bulk_idx, double *out, int32_t *idx) SL_NOTHROW;
/* Nicht-Basisreihen (m Stück): Spalten cols (0-basiert), GARCH-Parameter, ratio (0/1), s2 und
 * standardisierte Residuen z_cross (n_src x m). z_base n_src, valid (nv, 1-basiert). */
int sl_boot_garch(sl_ctx *cx, sl_rng *r, int n_out, int base, int k, double mu, double omega,
                  double alpha, double beta, double gamma, double s2_init, int n_src,
                  const double *z_base, int nv, const int32_t *valid, int m, const int32_t *cross_cols,
                  const double *cmu, const double *com, const double *cal, const double *cbe,
                  const int32_t *cratio, const double *cs2, const double *z_cross, double *out,
                  int32_t *idx) SL_NOTHROW;
/* Regime-Pools als Verkettung pool_idx (1-basiert) mit Grenzen pool_off (K + 1 Werte, 0-basiert);
 * trans, delta K x K; regime n_out (1-basiert). Seit 1.7.0 K parallele Varianzpfade; seit 1.7.1 Start h_start
 * (K x K, [j + K k] = Start von Pfad k bei Start-Regime j; sl_bst_ms_info; NULL: aus sl_msgarch_uncvar wie bis 1.7.0); unc_var
 * normiert die zeitvariablen Übergänge (Varianz des Regimes / unc_var - 1). hoch (1 Wert, seit 1.7.1): 1, wenn die
 * mittlere Varianz des Pfads über dem 4-Fachen von vref liegt (Volatilität über dem 2-Fachen), sonst 0. */
int sl_boot_ms_garch(sl_ctx *cx, sl_rng *r, int n_out, int base, int k, int K, const double *mu,
                     const double *omega, const double *alpha, const double *beta,
                     const double *gamma, const double *phi, const double *lambda,
                     const double *trans, const double *delta, const double *unc_var,
                     const double *stat_prob, const double *h_start, double vref,
                     const int32_t *pool_off, const int32_t *pool_idx,
                     int n_src, const double *z_base, int m, const int32_t *cross_cols,
                     const double *cmu, const double *com, const double *cal, const double *cbe,
                     const int32_t *cratio, const double *cs2, const double *z_cross, double *out,
                     int32_t *idx, int32_t *regime, int32_t *hoch) SL_NOTHROW;
/* ohne Zufall */
int sl_rolling_vol(sl_ctx *cx, int n, const double *x, int window, double *vol) SL_NOTHROW;
/* seit 1.6.5: Fenster in Kalendertagen (day streng aufsteigend) */
int sl_rolling_vol_days(sl_ctx *cx, int n, const double *x, const double *day, double days, double *vol) SL_NOTHROW;
int sl_assign_regimes(sl_ctx *cx, int n, const double *vol, int nth, const double *thresh, int32_t *reg) SL_NOTHROW;
int sl_estimate_trans_mat(sl_ctx *cx, int n, const int32_t *regimes, int K, double alpha, double *P) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_MODELS_H */
