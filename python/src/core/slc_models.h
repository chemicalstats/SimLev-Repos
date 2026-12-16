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
 * Längen (GARCH, GPD, MS-GARCH, HMM, Bootstrap): n_<feld> ist die Zahl der Werte eines Eingabefelds (genau),
 * cap_<feld> der Platz eines Ausgabefelds (mindestens); ein NULL-Feld hat die Länge 0. n_parscale ist die Länge von
 * ctrl->parscale (0 ohne ctrl oder ohne parscale). Falsche Längen ergeben SL_EARG ("interner Fehler: <funktion>: ...").
 * Datenlängen (Beobachtungen, Zeilen, Pfadlängen) sind int64_t, Regime, Reihen und Parameterzahlen int. Wo Zeilennummern
 * in ein 32-Bit-Indexfeld geschrieben werden (Indexkerne des Bootstraps, Fenster des Backcasts), ist die Zahl dieser
 * Zeilen höchstens 2^31 - 1, geprüft am Eingang (SL_EARG).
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
int sl_garch11_filter(sl_ctx *cx, int64_t n, const double *eps, double omega, double alpha, double beta,
                      double gamma, double s2_init, double *s2) SL_NOTHROW;
/* Umparametrisierung (wie .ms_garch_unpack mit K = 1): theta = (mu, log omega, a, [g], b) mit
 * (alpha, beta) = exp(a, b) / (1 + Summe) bzw. bei GJR (alpha/2, (alpha + gamma)/2, beta) =
 * exp(a, g, b) / (1 + Summe), also gamma < 0 zulässig, solange alpha + gamma > 0 (bis 1.0.0
 * (alpha, gamma/2, beta) mit gamma >= 0); par = (mu, omega, alpha, beta, gamma).
 * theta hat 4 (gjr = 0) bzw. 5 Werte. pack: Umkehrung; verlangt omega, alpha, beta > 0,
 * alpha + gamma > 0 (gjr) und alpha + gamma/2 + beta < 1, sonst SL_EARG.
 * Längen: n_theta = sl_garch11_npar(gjr), cap_par >= 5; pack: n_par = 5, cap_theta >= sl_garch11_npar(gjr) */
int sl_garch11_npar(int gjr) SL_NOTHROW;
int sl_garch11_unpack(sl_ctx *cx, int gjr, int64_t n_theta, const double *theta, int64_t cap_par,
                      double *par) SL_NOTHROW;
int sl_garch11_pack(sl_ctx *cx, int gjr, int64_t n_par, const double *par, int64_t cap_theta,
                    double *theta) SL_NOTHROW;
/* NLL = 1/2 sum (log 2 pi + log s2_t + eps_t^2 / s2_t), eps = e - mu, an par (5 Werte; gamma
 * wird bei gjr = 0 nicht gelesen); s2_init = NaN: Stichprobenvarianz von e. Nicht endlich -> +Inf.
 * Länge: n_par = 5 */
int sl_garch11_nll(sl_ctx *cx, int64_t n, const double *e, int gjr, int64_t n_par, const double *par, double s2_init,
                   double *nll) SL_NOTHROW;
/* GJR-NLL (wie im Fit; mit sl_garch11_nll gleich bis auf Rundung, relativ <= 1e-15) und ihr
 * analytischer Gradient nach theta (Vorwärtsrekursion der Ableitungen von s2, siehe slc_gmo_garch.cpp);
 * auch sGARCH (gjr = 0). theta und grad haben sl_garch11_npar(gjr) Werte (4 bzw. 5);
 * s2_init = NaN: Stichprobenvarianz. Nicht endlich: nll = +Inf, grad = NaN.
 * Längen: n_theta = sl_garch11_npar(gjr), cap_grad >= sl_garch11_npar(gjr) */
int sl_garch11_grad(sl_ctx *cx, int64_t n, const double *e, int gjr, int64_t n_theta, const double *theta,
                    double s2_init, double *nll, int64_t cap_grad, double *grad) SL_NOTHROW;
/* ML-Punktschätzer. GJR: Raster-Startwerte, BFGS von allen sieben Rasterpunkten mit analytischem
 * Gradienten, ctrl NULL: maxit 500, reltol 1e-10. sGARCH: ein Lauf Trust-Region-Newton mit
 * exakter Hesse-Matrix und Schranken (omega, alpha, beta >= 0, alpha + beta <= 1 - 2^-50) vom besten von
 * 20 ausgewerteten Startpunkten; von ctrl gilt nur maxit (> 0; sonst 200), code 0 konvergiert, 1 maxit;
 * par = (mu, omega, alpha, beta, gamma), loglik, code (wie optim$convergence).
 * Fehler: n < 10 SL_ESMALL, nicht endliche Werte SL_ENONFINITE, Varianz 0 SL_EARG.
 * Längen: n_parscale = sl_garch11_npar(gjr) bei ctrl->parscale (sonst 0; nur GJR liest es), cap_par >= 5 */
int sl_garch11_fit(sl_ctx *cx, int64_t n, const double *e, int gjr, int64_t n_parscale, const struct sl_opt_ctrl *ctrl,
                   int64_t cap_par, double *par, double *loglik, int *code) SL_NOTHROW;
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
 * Stichprobenvarianz) (NaN bei Persistenz >= 1 und konstant). Fehler nur bei leeren oder nicht endlichen Eingaben und Abbruch.
 * Länge: cap_par >= 5 */
int sl_garch11_estimate(sl_ctx *cx, int64_t n, const double *e, int gjr, int raw, int64_t cap_par, double *par,
                        double *loglik, int *code, int *method, double *s2, double *z, double *s2_init,
                        double *persistence, int *warn, double *lv_ratio) SL_NOTHROW;

/* ── Verallgemeinerte Pareto-Verteilung (slc_gmo_gpd.cpp) ─────────────────── */

/* NLL der Überschreitungen x (>= 0) an (scale, shape); außerhalb des Trägers +Inf */
int sl_gpd_nll(sl_ctx *cx, int64_t n, const double *x, double scale, double shape, double *nll) SL_NOTHROW;
/* Startwerte aus wahrscheinlichkeitsgewichteten Momenten (Hosking, Wallis 1987) */
int sl_gpd_pwm(sl_ctx *cx, int64_t n, const double *x, double *scale, double *shape) SL_NOTHROW;
/* ML in (log scale, shape), shape in [-0.999, 10], projizierter BFGS mit analytischem Gradienten
 * (ctrl NULL: maxit 500, reltol 1e-12). Fehler: n < 10 SL_ESMALL; shape an einer Schranke SL_ECONV.
 * Länge: n_parscale = 2 bei ctrl->parscale, sonst 0 */
int sl_gpd_fit(sl_ctx *cx, int64_t n, const double *x, int64_t n_parscale, const struct sl_opt_ctrl *ctrl,
               double *scale, double *shape, double *loglik, int *code) SL_NOTHROW;

/* ── DCC(1,1) (slc_abh_dcc.cpp) ───────────────────────────────────────────── */

/* Korrelationsteil der Quasi-Log-Likelihood; Z n x k, Qbar k x k. Rt (NULL oder n x k(k-1)/2,
 * nur bei keep). Nicht positiv definit: nll = 1e10, ok = 0, Rt ab dieser Zeile NA.
 * Längen: n_Z = n k, n_Qbar = k k, cap_Rt mindestens n k (k - 1) / 2 bei keep (sonst 0), 0 bei Rt NULL. */
int sl_dcc_filter(sl_ctx *cx, int64_t n, int k, int64_t n_Z, const double *Z, double a, double b, int64_t n_Qbar,
                  const double *Qbar, int keep, double *nll, int64_t cap_Rt, double *Rt, int *ok) SL_NOTHROW;
/* über s = 0.999 plogis(th1), a = s plogis(th2), b = s - a, Start (qlogis(0.98/0.999),
 * qlogis(0.03/0.98)). BFGS mit analytischem Gradienten vom Start
 * (ctrl NULL: maxit 500, reltol 1e-12, gtol 1e-8; ctrl gilt nur
 * für BFGS); scheitert BFGS, Nelder-Mead wie bis 1.1.0 (maxfev 2000, reltol 1e-10).
 * theta (NULL oder 2 Werte) = bester Punkt; code: Ergebnis des letzten Verfahrens.
 * Längen (geprüft am Eingang der Schätzung, nicht je Schritt): n_Z = n k, n_Qbar = k k, n_parscale = 2 bei
 * ctrl->parscale, sonst 0 (an den Optimierer weitergereicht), cap_theta mindestens 2 bzw. 0 bei NULL. */
int sl_dcc_fit(sl_ctx *cx, int64_t n, int k, int64_t n_Z, const double *Z, int64_t n_Qbar, const double *Qbar,
               int64_t n_parscale, const struct sl_opt_ctrl *ctrl, double *a, double *b, double *nll, int *code,
               int64_t cap_theta, double *theta) SL_NOTHROW;
/* Wie sl_dcc_fit, dazu ein Startraster a in {0,01; 0,03; 0,05; 0,1; 0,2; 0,3} mal b in {0,5; 0,7; 0,8; 0,9; 0,95;
 * 0,97} mit a + b < 0,999: ist der beste Rasterpunkt echt besser als die Schätzung vom bisherigen Start, eine zweite
 * Schätzung von dort; das bessere Ergebnis zählt (sonst bitgleich mit sl_dcc_fit). Längen wie sl_dcc_fit. */
int sl_dcc_fit_raster(sl_ctx *cx, int64_t n, int k, int64_t n_Z, const double *Z, int64_t n_Qbar, const double *Qbar,
                      int64_t n_parscale, const struct sl_opt_ctrl *ctrl, double *a, double *b, double *nll, int *code,
                      int64_t cap_theta, double *theta) SL_NOTHROW;

/* ── Backcast (slc_kon_backcast.cpp) ──────────────────────────────────────────── */

/* Problem der Zielfunktion von backcast_fit (r/R/kon_backcast.R) über m Zeilen des Fit-Fensters (in allen Funktionen unten
 * dieselben Argumente m … hnorm): r_t = ((beta lev) x_t + c1_t) - c2_t - spread sp_t - drag dr_t (x == NULL:
 * Regression, r_t = c1_t - spread sp_t - drag dr_t; c2 darf NULL sein), Beobachtungen an pos (nobs Werte, 1-basiert,
 * aufsteigend) mit Log-Kursen logp. objective 1 level, 2 return, 3 hybrid (Gewicht hw des Renditeterms); loss 1 rmse,
 * 2 mse, 3 mae, 4 median, 5 max; horizon >= 1; hnorm: Normierung des hybriden Ziels (seit 1.7.0: 0 = beide mittleren
 * Quadrate in Einheiten der Wirkung von drag, 1 = ohne Normierung wie bis 1.6.6).
 * par = (drag, spread, beta); fit: nfit Indizes (1 drag, 2 spread, 3 beta). Eine Zielfunktion für alle Wege
 * (kompensierte Summen).
 * Längen (Backcast): n_<feld> ist die Zahl der Werte eines Eingabefelds (genau), cap_<feld> der Platz eines
 * Ausgabefelds (mindestens); ein NULL-Feld hat die Länge 0. Im Problem tragen c1 die Länge m und pos die Länge nobs;
 * n_x, n_c2 (bzw. 0 bei NULL), n_sp, n_dr = m, n_logp = nobs. Die Zielfunktion je Schritt der Suche (bc_fg) prüft
 * nicht; geprüft wird am Eingang von sl_backcast_obj, _grid, _fit1 und _fit. */
/* Wert f (nicht endlich wie in R: +Inf bzw. NaN), wenn g != NULL der analytische Gradient nach den nfit gefitteten
 * Parametern (für mae, median, max der aktive Zweig); e_lvl (nobs) und e_ret (max(nobs - horizon, 0)) oder NULL.
 * Längen: n_par = 3, cap_e_ret >= max(nobs - horizon, 0) bei e_ret. */
int sl_backcast_obj(sl_ctx *cx, int64_t m, int64_t n_x, const double *x, const double *c1, int64_t n_c2,
                    const double *c2, double lev, int64_t n_sp, const double *sp, int64_t n_dr, const double *dr,
                    int64_t nobs, const int32_t *pos, int64_t n_logp, const double *logp, int objective, int loss,
                    int horizon, double hw, int hnorm, int64_t n_par, const double *par, int nfit, const int32_t *fit,
                    double *f, double *g, double *e_lvl, int64_t cap_e_ret, double *e_ret) SL_NOTHROW;
/* Verlust (loss 1–5) über die endlichen Werte von e (keiner: +Inf), wie .bc_loss */
int sl_backcast_loss(sl_ctx *cx, int64_t n, const double *e, int loss, double *value) SL_NOTHROW;
/* Gitter für den Parameter which (1–3) ab par0: vals (ng Zielwerte), ibest (erstes Minimum, 1-basiert), vmin (min wie
 * R), mit metrics die besten Gitterindizes je Kennzahl der Fehlerspalten 0 - expm1(e_lvl) (mbest 6, wie
 * sl_backcast_metric_table); rand = Schätzwert am Gitterrand. Längen: n_par0 = 3, cap_mbest >= 6 bei metrics. */
int sl_backcast_grid(sl_ctx *cx, int64_t m, int64_t n_x, const double *x, const double *c1, int64_t n_c2,
                     const double *c2, double lev, int64_t n_sp, const double *sp, int64_t n_dr, const double *dr,
                     int64_t nobs, const int32_t *pos, int64_t n_logp, const double *logp, int objective, int loss,
                     int horizon, double hw, int hnorm, int64_t n_par0, const double *par0, int which, int64_t ng,
                     const double *grid, int metrics, double *vals, int64_t *ibest, double *vmin, int64_t cap_mbest,
                     int32_t *mbest, int *rand) SL_NOTHROW;
/* Brent (wie optimize mit tol) für den Parameter which in [lo, hi]; value = Zielwert am Minimum (eine weitere
 * Auswertung), nbad = Zahl nicht endlicher Werte der Suche (dort DBL_MAX), rand = am Rand (1e-6 der Breite).
 * Länge: n_par0 = 3. */
int sl_backcast_fit1(sl_ctx *cx, int64_t m, int64_t n_x, const double *x, const double *c1, int64_t n_c2,
                     const double *c2, double lev, int64_t n_sp, const double *sp, int64_t n_dr, const double *dr,
                     int64_t nobs, const int32_t *pos, int64_t n_logp, const double *logp, int objective, int loss,
                     int horizon, double hw, int hnorm, int64_t n_par0, const double *par0, int which, double lo,
                     double hi, double tol, double *par, double *value, int64_t *nbad, int *rand) SL_NOTHROW;
/* Fit wie .sl_optim(method = "L-BFGS-B") in backcast_fit: projizierter BFGS in [lo, hi] (nfit Werte)
 * vom Start par0[fit]; Gradient analytisch für rmse, mse, hybrid, sonst zentrale Differenzen; ctrl
 * NULL: maxit 100, reltol 1e7 eps, gtol 1e-8, xtol eps. Ergebnis: par (nfit Werte), value, code, rand (Bit k:
 * Parameter k am Rand, 1e-6 der Breite; NULL erlaubt). Längen: n_par0 = 3, n_lo = n_hi = nfit, n_parscale = nfit bei
 * ctrl->parscale (sonst 0). */
int sl_backcast_fit(sl_ctx *cx, int64_t m, int64_t n_x, const double *x, const double *c1, int64_t n_c2,
                    const double *c2, double lev, int64_t n_sp, const double *sp, int64_t n_dr, const double *dr,
                    int64_t nobs, const int32_t *pos, int64_t n_logp, const double *logp, int objective, int loss,
                    int horizon, double hw, int hnorm, int64_t n_par0, const double *par0, int nfit, const int32_t *fit,
                    int64_t n_lo, const double *lo, int64_t n_hi, const double *hi, int64_t n_parscale,
                    const struct sl_opt_ctrl *ctrl, double *par, double *value, int *code, int *rand) SL_NOTHROW;
/* Kennzahlen je Spalte von err (n × G, NA erlaubt): median, mean, mean(a a), Wurzel, max von a = |x ohne NA| und
 * |letzter endlicher Wert|; best 6: erstes Minimum je Kennzahl (1-basiert); M 6 × G oder NULL.
 * Längen: n_err = n G, cap_best >= 6, cap_M >= 6 G bei M. */
int sl_backcast_metric_table(sl_ctx *cx, int64_t n, int64_t G, int64_t n_err, const double *err, int64_t cap_best,
                             int32_t *best, int64_t cap_M, double *M) SL_NOTHROW;
/* Diagnosen (wie .bc_diagnostics) aus der Modellrendite r (m Zeilen): out 9 = years, tracking_error,
 * tracking_difference, cagr_sim, cagr_product, final_deviation, max_abs_deviation, rmse_level, correlation; rel nobs;
 * flags Bit 0 = Standardabweichung 0 in cor (der Host warnt wie R), Bit 1 (seit 1.7.0) = cor² unter 0,9 (Hinweis der
 * Regressionsmodelle). day_obs: Tage der Beobachtungen. Längen (pos trägt nobs): n_logp = n_day_obs = nobs,
 * cap_out >= 9. */
int sl_backcast_diag(sl_ctx *cx, int64_t m, const double *r, int64_t nobs, const int32_t *pos, int64_t n_logp,
                     const double *logp, int64_t n_day_obs, const double *day_obs, int64_t cap_out, double *out,
                     double *rel, int *flags) SL_NOTHROW;
/* Rechenteil von .bc_prepare: idx (gefüllt, mit fx), day, ter, rate (aufgelöst, verschoben, gefüllt) je n; Ausgaben je
 * n: x (Indexrendite um lag verschoben), dd, ter_cost (geometric: (1 + ter/100)^(dd/ter_basis) - 1), fin, sp_unit,
 * dr_unit. Längen: n_day = n_ter = n_rate = n. */
int sl_backcast_prep(sl_ctx *cx, int64_t n, const double *idx, int64_t n_day, const double *day, int64_t n_ter,
                     const double *ter, int64_t n_rate, const double *rate, double leverage, int geometric,
                     double ter_basis, double rate_basis, int64_t lag, double *x, double *dd, double *ter_cost,
                     double *fin, double *sp_unit, double *dr_unit) SL_NOTHROW;
/* Modellrenditen r (n): modell 0 Struktur (x, c1 = fin, c2 = ter_cost), 1 linear (x, c1 = dd, ab = Achsenabschnitt je
 * Kalendertag und Steigung: ab[0] dd + ab[1] x, seit 1.7.0), 2 Basis c1 gegeben (Spline); dieselbe Formel wie die
 * Zielfunktion. Längen (sp trägt n): n_x, n_c1, n_c2 = n (bzw. 0 bei NULL), n_ab = 2 (bzw. 0), n_dr = n, n_par = 3. */
int sl_backcast_mr(sl_ctx *cx, int64_t n, int modell, int64_t n_x, const double *x, int64_t n_c1, const double *c1,
                   int64_t n_c2, const double *c2, double lev, int64_t n_ab, const double *ab, const double *sp,
                   int64_t n_dr, const double *dr, int64_t n_par, const double *par, double *r) SL_NOTHROW;
/* Lag-Suche: cors 5 (k = -2..2; NA bei < 30 gemeinsamen endlichen Renditen), sd0 5 (cor-Warnung), lag, code 1 = keine
 * Korrelation bestimmbar. Längen: n_prod = n, cap_cors >= 5, cap_sd0 >= 5. */
int sl_backcast_lag(sl_ctx *cx, int64_t n, const double *x, int64_t n_prod, const double *prod, double lev,
                    int64_t cap_cors, double *cors, int64_t cap_sd0, int *sd0, int *lag, int *code) SL_NOTHROW;
/* Fit-Fenster: Zeilen mit Produkt und Index (handel: in 1.7.0 nur NULL = diese Regel), start/end als Tage (NaN =
 * ohne); w0, w1 (1-basiert), code 1 = weniger als 20; Beobachtungen der Zeilen lo..hi (lo <= 0: w0..w1): pos
 * (relativ, 1-basiert), logp = log(prod), nobs. pos/logp mit Platz für hi - lo + 1 Werte.
 * Längen: n_idx = n_day = n, n_handel = 0 (handel NULL); cap_pos, cap_logp >= hi - lo + 1 (lo <= 0: w1 - w0 + 1),
 * geprüft, sobald das Fenster feststeht, vor dem ersten Schreiben. */
int sl_backcast_window(sl_ctx *cx, int64_t n, const double *prod, int64_t n_idx, const double *idx, int64_t n_day,
                       const double *day, double start, double end, int64_t n_handel, const int *handel, int64_t lo,
                       int64_t hi, int64_t *w0, int64_t *w1, int64_t cap_pos, int32_t *pos, int64_t cap_logp,
                       double *logp, int64_t *nobs, int *code) SL_NOTHROW;
/* Regressionspaare der Beobachtungen pos (relativ zur Zeile lo): Produktrendite direkt aufeinanderfolgender Zeilen
 * y und Indexrendite xx, nur endliche; mit ddo (seit 1.7.0) auch dd der Zeile (Kalendertage); nok Paare.
 * Längen: n_x = n, n_dd = n (bzw. 0 bei NULL). */
int sl_backcast_regpairs(sl_ctx *cx, int64_t n, const double *prod, int64_t n_x, const double *x, int64_t n_dd,
                         const double *dd, int64_t nobs, const int32_t *pos, int64_t lo, double *y, double *xx,
                         double *ddo, int64_t *nok) SL_NOTHROW;
/* gefittete Parameter: aus fit (Indizes 1–3) für modell (0 Struktur, sonst Regression) und Hebel lev; codes in der
 * Reihenfolge der Warnungen (4 beta bei Regression, 5 spread bei m(L) = 0, also 0 < L <= 1 (seit 1.7.0; bis 1.6.6
 * L = 1), 6 drag und spread gemeinsam); regel nur 0. Längen: cap_out >= 3, cap_codes >= 3. */
int sl_backcast_fitset(sl_ctx *cx, int regel, int modell, double lev, int nfit, const int32_t *fit, int64_t cap_out,
                       int32_t *out, int *nout, int64_t cap_codes, int *codes, int *ncodes) SL_NOTHROW;
/* Verkettungszeile: modus 0 none, 1 inception, 2 Datum sday (erster Produktkurs ab sday; code 1 = keiner); k0 0 = ohne;
 * last_obs = letzter Produktkurs (0 = keiner). Länge: n_day = n. */
int sl_backcast_k0(sl_ctx *cx, int64_t n, const double *prod, int64_t n_day, const double *day, int modus,
                   double sday, int64_t *k0, int64_t *last_obs, int *code) SL_NOTHROW;
/* Reststreuung (seit 1.7.0): Residuen Produkt- minus Modellrendite der Zeilen lo ... hi als Vorrat, Rückrechnungszeilen
 * 2 ... k0 (bzw. n ohne Verkettung) mit endlicher Modellrendite; ohne draws nur pool_n und back_n, mit draws (back_n
 * Indizes in 1 ... pool_n) out (n Werte, sonst 0). Längen: n_r_mod = n, n_draws = back_n (vor der Arbeit gezählt;
 * 0 ohne draws). */
int sl_backcast_resid(sl_ctx *cx, int64_t n, const double *prod, int64_t n_r_mod, const double *r_mod, int64_t lo,
                      int64_t hi, int64_t k0, int64_t n_draws, const int32_t *draws, int64_t *pool_n, int64_t *back_n,
                      double *out) SL_NOTHROW;
/* Verkettung (wie backcast): resid (seit 1.7.0; n Werte oder NULL) wird zur Modellrendite der Reihe value addiert; fill 1 locf, 3 linear, 5 stine (sl_kal_spalte), 8 model;
 * rebase NaN = ohne; Ausgaben je n value, ret, model, source (0 backcast, 1 product, 2 filled), last_obs, f0. handel
 * (seit 1.7.0; NULL = alle Zeilen): n Zeilen 0/1; prod, idx, r_mod und k0 beziehen sich dann auf die Handelszeilen,
 * die Ausgaben auf alle n Zeilen (ohne Handel der Vorwert, source 2 nach dem Verkettungstag, sonst 0; ret 0).
 * Längen (handel trägt n): n_prod = n_idx = n_r_mod = n_resid = Zahl der Handelszeilen (handel != 0; ohne handel n;
 * n_resid 0 bei NULL), vor der Arbeit gezählt. */
int sl_backcast_chain(sl_ctx *cx, int64_t n, int64_t n_prod, const double *prod, int64_t n_idx, const double *idx,
                      int64_t n_r_mod, const double *r_mod, const int *handel, int64_t n_resid, const double *resid,
                      int64_t k0, int fill, double rebase, double *value, double *ret, double *model, int *source,
                      int64_t *last_obs, int64_t *f0) SL_NOTHROW;

/* ── MS-GARCH und HMM (slc_gfe_msgarch.cpp und slc_gmo_msgarch.cpp) ───────────────────────────────── */

/* Hamilton-Filter mit parallelen Varianzpfaden (wie der frühere Kern ms_garch_impl.c): h, pred,
 * filt, lB je n x K; loglik = -Inf, sobald eine Mischungsdichte nicht endlich oder <= 0 ist.
 * Längen (omega trägt K): n_alpha = n_beta = n_gamma = n_xi0 = K, n_P = K K;
 * cap_h, cap_pred, cap_filt, cap_lB >= n K */
int sl_msgarch_filter(sl_ctx *cx, int64_t n, const double *y, int K, const double *omega, int64_t n_alpha,
                      const double *alpha, int64_t n_beta, const double *beta, int64_t n_gamma, const double *gamma,
                      int64_t n_P, const double *P, int64_t n_xi0, const double *xi0, double h1, int64_t cap_h,
                      double *h, int64_t cap_pred, double *pred, int64_t cap_filt, double *filt, int64_t cap_lB,
                      double *lB, double *loglik) SL_NOTHROW;
/* seit 1.7.1: geglättete Regimewahrscheinlichkeiten xs (Kim 1994) und Varianzpfade h je n x K zu den Parametern der
 * Schätzung (Filter mit h1 = Stichprobenvarianz, Start in der stationären Verteilung von P).
 * Längen (omega trägt K): n_alpha = n_beta = n_gamma = K, n_P = K K; cap_xs, cap_h >= n K */
int sl_msgarch_smooth(sl_ctx *cx, int64_t n, const double *y, int K, const double *omega, int64_t n_alpha,
                      const double *alpha, int64_t n_beta, const double *beta, int64_t n_gamma, const double *gamma,
                      int64_t n_P, const double *P, int64_t cap_xs, double *xs, int64_t cap_h, double *h) SL_NOTHROW;
int sl_msgarch_npar(int K, int gjr) SL_NOTHROW;                 /* K (3 bzw. 4) + K (K - 1) */
/* wie .ms_garch_unpack bzw. .ms_garch_pack (P K x K spaltenweise, Zeile = von); GJR je Regime
 * (alpha/2, (alpha + gamma)/2, beta) statt (alpha, gamma/2, beta), also gamma < 0 mit alpha + gamma > 0.
 * K in [1, 1000]. Längen: unpack n_theta = sl_msgarch_npar(K, gjr), cap_P >= K K (omega, alpha, beta, gamma je K);
 * pack (omega trägt K) n_alpha = n_beta = n_gamma = K (gamma auch bei gjr = 0), n_P = K K,
 * cap_theta >= sl_msgarch_npar(K, gjr). Rückgabe: Status */
int sl_msgarch_unpack(sl_ctx *cx, int K, int gjr, int64_t n_theta, const double *theta, double *omega,
                      double *alpha, double *beta, double *gamma, int64_t cap_P, double *P) SL_NOTHROW;
int sl_msgarch_pack(sl_ctx *cx, int K, int gjr, const double *omega, int64_t n_alpha, const double *alpha,
                    int64_t n_beta, const double *beta, int64_t n_gamma, const double *gamma, int64_t n_P,
                    const double *P, int64_t cap_theta, double *theta) SL_NOTHROW;
/* stationäre Verteilung (seit 1.6.5 direkt gelöst, sl_markov_stat_exact; nur bei singulärem System die
 * Potenziteration bis 1.6.4 mit höchstens 1000 Schritten); pi K Werte. Länge: n_P = K K. Rückgabe: Status */
int sl_msgarch_stat(sl_ctx *cx, int K, int64_t n_P, const double *P, double *pi) SL_NOTHROW;
/* seit 1.6.5: stationäre Verteilung direkt (LU); geloest 1 = gelöst, 0 = singulär/ungültig (pi unverändert); pi K
 * Werte. Länge: n_P = K K. Rückgabe: Status */
int sl_markov_stat_exact(sl_ctx *cx, int K, int64_t n_P, const double *P, double *pi, int *geloest) SL_NOTHROW;
/* seit 1.7.0: stationäre Erwartungen der parallelen Varianzpfade (Haas, Mittnik, Paolella 2004) aus P (K x K, Zeile
 * = von), der stationären Verteilung pi und den Parametern je Regime: H0[j + K k] = E[h_k | s = j] (K x K), V =
 * E[eps^2]; ok 1 = stationäre Lösung (alle Werte endlich und > 0), 0 sonst.
 * Längen: n_P = K K, n_pi = n_om = n_al = n_be = n_ga = K, cap_H0 >= K K. Rückgabe: Status */
int sl_msgarch_uncvar(sl_ctx *cx, int K, int64_t n_P, const double *P, int64_t n_pi, const double *pi, int64_t n_om,
                      const double *om, int64_t n_al, const double *al, int64_t n_be, const double *be, int64_t n_ga,
                      const double *ga, int64_t cap_H0, double *H0, double *V, int *ok) SL_NOTHROW;
/* negative Log-Likelihood an theta (nicht endlich -> +Inf); h1 = NaN: Stichprobenvarianz von y
 * (ebenso in sl_msgarch_fit und sl_msgarch_starts). Länge: n_theta = sl_msgarch_npar(K, gjr) */
int sl_msgarch_nll(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, int64_t n_theta, const double *theta,
                   double h1, double *nll) SL_NOTHROW;
/* negative Log-Likelihood (wie sl_msgarch_nll) und ihr analytischer Gradient nach theta (npar
 * Werte; vorwärts mitdifferenzierter Hamilton-Filter, siehe slc_gmo_msgarch.cpp). Nicht endliche
 * Likelihood: nll = +Inf, grad = NaN. K höchstens 64.
 * Längen: n_theta = sl_msgarch_npar(K, gjr), cap_grad >= sl_msgarch_npar(K, gjr) */
int sl_msgarch_grad(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, int64_t n_theta, const double *theta,
                    double h1, double *nll, int64_t cap_grad, double *grad) SL_NOTHROW;
/* BFGS (analytischer Gradient; ctrl NULL: maxit 500, reltol 1e-10) von jedem der nstart
 * Startpunkte (starts: npar x nstart); der beste Lauf gewinnt, bei Gleichstand der erste. K höchstens 64.
 * Längen (npar = sl_msgarch_npar(K, gjr)): n_starts = npar nstart, n_parscale = npar bei ctrl->parscale (sonst 0),
 * cap_theta >= npar */
int sl_msgarch_fit(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, int nstart, int64_t n_starts,
                   const double *starts, double h1, int64_t n_parscale, const struct sl_opt_ctrl *ctrl,
                   int64_t cap_theta, double *theta, double *nll, int *code) SL_NOTHROW;
/* wie sl_msgarch_fit, die Starts auf bis zu nthreads Threads verteilt (nur mit SLC_THREADS übersetzt, sonst
 * und bei nthreads <= 1 nacheinander); Auswahl in fester Reihenfolge, Ergebnis unabhängig von nthreads.
 * Längen wie sl_msgarch_fit (geprüft vor dem Start der Threads) */
int sl_msgarch_fit_mt(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, int nstart, int64_t n_starts,
                      const double *starts, double h1, int64_t n_parscale, const struct sl_opt_ctrl *ctrl,
                      int64_t cap_theta, double *theta, double *nll, int *code, int nthreads) SL_NOTHROW;
/* Startpunkte wie .ms_garch_fit: Familie 1 aus dem HMM-EM (falls es gelingt), Familie 2 aus der
 * Rangeinteilung der rollierenden Volatilität; je bester Rasterpunkt (all_pts = 0: höchstens 2
 * Spalten). all_pts = 1: danach die übrigen Rasterpunkte je Familie (sGARCH 5, GJR 9 mit
 * zwei Rasterpunkten gamma < 0; höchstens SL_MSGARCH_MAXSTART Spalten, sGARCH 12, GJR 20).
 * starts: npar x SL_MSGARCH_MAXSTART. Länge: cap_starts >= sl_msgarch_npar(K, gjr) SL_MSGARCH_MAXSTART */
#define SL_MSGARCH_MAXSTART 20   /* bis 1.0.0 12 */
/* SL_MSGARCH_MAXSTART für Hüllen ohne Zugriff auf das Makro (Julia; seit 1.6.4) */
int sl_msgarch_maxstart(void) SL_NOTHROW;
int sl_msgarch_starts(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, double h1, int all_pts,
                      int *nstart, int64_t cap_starts, double *starts) SL_NOTHROW;
/* ganzer Fit wie .ms_garch_fit: Starts (all_pts = 1; sGARCH 12, GJR 20), BFGS mit analytischem
 * Gradienten (sl_msgarch_fit_mt, nthreads Threads; Ergebnis unabhängig davon), Sortierung nach
 * unbedingter Varianz, letzter Filterlauf, Mischungsvarianz s2 (n), Viterbi-Pfad regimes (n, 1-basiert).
 * omega, alpha, beta, gamma je K. Länge: cap_P >= K K */
int sl_msgarch_estimate_mt(sl_ctx *cx, int64_t n, const double *y, int K, int gjr, double *omega,
                           double *alpha, double *beta, double *gamma, int64_t cap_P, double *P, int32_t *regimes,
                           double *s2, double *loglik, int *code, int nthreads) SL_NOTHROW;
/* Baum-Welch-EM des univariaten Gauß-HMM wie .hmm_em mit Start .hmm_init_rank (Fenster win,
 * ridge = 1e-10 + 1e-6 var(x)); mu, S (Varianzen) je K, A K x K, ll, iter. Länge: cap_A >= K K */
int sl_hmm_em_univ(sl_ctx *cx, int64_t n, const double *x, int K, int win, int max_iter, double tol,
                   double *mu, double *S, int64_t cap_A, double *A, double *ll, int *iter) SL_NOTHROW;
/* skalierter Vorwärts-Rückwärts-Schritt des HMM: B Emissionsdichten T x K
 * (spaltenweise), A Übergangsmatrix K x K mit lda Zeilen, p0 Start (K); Ergebnisse al, be, ga (T x K), xi (K x K,
 * hier genullt), cs (T); tmp Arbeitsfeld (K). Gleitender Mittelwert über w Werte (inkl. aktueller Zeile;
 * Neumaier-Summe, alle 4096 Schritte neu aufgebaut): gap vor dem ersten vollen Fenster und bei nicht endlichem Wert
 * im Fenster. Seit 1.6.3 je eine Fassung für den HMM-Start von MS-GARCH und slk_por_research.h (hmm_fb_raw,
 * roll_mean_core). sl_hmm_fb: T >= 1, K >= 1, lda >= K; Längen n_B = T K, n_A = lda K, cap_al, cap_be,
 * cap_ga >= T K, cap_xi >= K K (p0, tmp je K, cs T). Rückgabe: Status */
int sl_hmm_fb(sl_ctx *cx, int64_t T, int K, int64_t n_B, const double *B, int64_t n_A, const double *A, int64_t lda,
              const double *p0, int64_t cap_al, double *al, int64_t cap_be, double *be, int64_t cap_ga, double *ga,
              int64_t cap_xi, double *xi, double *cs, double *tmp) SL_NOTHROW;
void sl_roll_mean(int64_t m, const double *x, int w, double gap, double *out) SL_NOTHROW;
/* Viterbi-Pfad wie .hmm_viterbi (lB n x K, lA K x K, lp0 K; erstes Maximum). Längen: n_lB = n K, n_lA = K K */
int sl_hmm_viterbi(sl_ctx *cx, int64_t n, int K, int64_t n_lB, const double *lB, int64_t n_lA, const double *lA,
                   const double *lp0, int32_t *path) SL_NOTHROW;

/* ── Bootstrap-Kerne (slc_boo_boot.cpp und slc_gfe_boot.cpp) ─────────────────────────────────────── */

int sl_boot_idx_iid(sl_ctx *cx, sl_rng *r, int64_t n_src, int64_t n_out, int32_t *idx) SL_NOTHROW;
int sl_boot_idx_block(sl_ctx *cx, sl_rng *r, int64_t n_src, int64_t n_out, int block_length, int circular,
                      int32_t *idx) SL_NOTHROW;
int sl_boot_idx_stationary(sl_ctx *cx, sl_rng *r, int64_t n_src, int64_t n_out, double L, int32_t *idx) SL_NOTHROW;
/* regimes (n, Werte 1 … K; andere zählen nicht), trans K x K. Länge: n_trans = K K */
int sl_boot_idx_regime(sl_ctx *cx, sl_rng *r, int64_t n, const int32_t *regimes, int K, int64_t n_trans,
                       const double *trans, int64_t n_out, int32_t *idx) SL_NOTHROW;
int sl_boot_idx_tails(sl_ctx *cx, sl_rng *r, int64_t n_out, double p_l, double p_r, int64_t nb,
                      const int32_t *bulk_idx, int64_t nl, const int32_t *left_idx, int64_t nr,
                      const int32_t *right_idx, int32_t *idx) SL_NOTHROW;
/* ret n x k; type 0 Rademacher, 1 Mammen, 2 Standardnormal. Längen: n_ret = n k, cap_out >= n k */
int sl_boot_wild(sl_ctx *cx, sl_rng *r, int64_t n, int k, int64_t n_ret, const double *ret, int type, int64_t cap_out,
                 double *out) SL_NOTHROW;
/* Spiegelung um das Spaltenmittel (2 mu - v, seit 1.7.0); Fehler bei v >= 2 oder 2 mu - v <= 0; neues Segment an Tag 1
 * und mit p_break vor jedem weiteren Tag, jedes Segment mit Wahrscheinlichkeit 1/2 gespiegelt (seit 1.7.1).
 * Längen: n_ret = n k, cap_out >= n k */
int sl_boot_reset(sl_ctx *cx, sl_rng *r, int64_t n, int k, int64_t n_ret, const double *ret, double p_break,
                  int64_t cap_out, double *out) SL_NOTHROW;
/* Prüfung und Spaltenmittel (Mittelregel) des Verfahrens reset ohne Zufall: mu k (NULL erlaubt); code 0 in Ordnung,
 * 1 Bruttorendite >= 2, 2 Spiegelbild 2 mu - v <= 0, mit der ersten Stelle row/col (1-basiert; seit 1.7.0).
 * Länge: n_ret = n k */
int sl_boot_reset_check(sl_ctx *cx, int64_t n, int k, int64_t n_ret, const double *ret, double *mu, int *code,
                        int64_t *row, int *col) SL_NOTHROW;
/* base 0-basiert; joint 0/1 (übrige Reihen am Randtag über das Verhältnis bzw. unverändert; mit k > 1 ist der Randtag
 * der mit der nächsten Überschreitung, seit 1.7.0); out n_out x k, idx n_out. Längen: n_ret = n k, cap_out >= n_out k
 * (n_out < 0 ist ein Fehler) */
int sl_boot_evt(sl_ctx *cx, sl_rng *r, int64_t n, int k, int64_t n_ret, const double *ret, int base, int joint,
                int64_t n_out, double p_l, double thresh_l, double scale_l, double shape_l, int64_t nl,
                const int32_t *pool_l, double p_r, double thresh_r, double scale_r, double shape_r, int64_t nr,
                const int32_t *pool_r, int64_t nb, const int32_t *bulk_idx, int64_t cap_out, double *out,
                int32_t *idx) SL_NOTHROW;
/* Nicht-Basisreihen (m Stück): Spalten cols (0-basiert), GARCH-Parameter, ratio (0/1), s2 und
 * standardisierte Residuen z_cross (n_src x m). z_base n_src, valid (nv, 1-basiert).
 * Längen (cross_cols trägt m): n_cmu = n_com = n_cal = n_cbe = n_cratio = n_cs2 = m, n_z_cross = n_src m (ohne
 * Kopplung NULL-Felder mit Länge 0 erlaubt); cap_out >= n_out k (n_out < 0 ist ein Fehler) */
int sl_boot_garch(sl_ctx *cx, sl_rng *r, int64_t n_out, int base, int k, double mu, double omega,
                  double alpha, double beta, double gamma, double s2_init, int64_t n_src,
                  const double *z_base, int64_t nv, const int32_t *valid, int m, const int32_t *cross_cols,
                  int64_t n_cmu, const double *cmu, int64_t n_com, const double *com, int64_t n_cal, const double *cal,
                  int64_t n_cbe, const double *cbe, int64_t n_cratio, const int32_t *cratio, int64_t n_cs2,
                  const double *cs2, int64_t n_z_cross, const double *z_cross, int64_t cap_out, double *out,
                  int32_t *idx) SL_NOTHROW;
/* Regime-Pools als Verkettung pool_idx (1-basiert) mit Grenzen pool_off (K + 1 Werte, 0-basiert);
 * trans, delta K x K; regime n_out (1-basiert). Seit 1.7.0 K parallele Varianzpfade; seit 1.7.1 Start h_start
 * (K x K, [j + K k] = Start von Pfad k bei Start-Regime j; sl_bst_ms_info; NULL: aus sl_msgarch_uncvar wie bis 1.7.0); unc_var
 * normiert die zeitvariablen Übergänge (Varianz des Regimes / unc_var - 1). hoch (1 Wert, seit 1.7.1): 1, wenn die
 * mittlere Varianz des Pfads über dem 4-Fachen von vref liegt (Volatilität über dem 2-Fachen), sonst 0.
 * Längen (mu trägt K): n_omega, n_alpha, n_beta, n_gamma, n_phi, n_lambda, n_unc_var, n_stat_prob = K; n_trans =
 * n_delta = K K; n_h_start = K K bzw. 0 bei NULL; n_pool_off = K + 1, n_pool_idx = pool_off[K]; Kopplung wie
 * sl_boot_garch; cap_out >= n_out k (n_out < 0 ist ein Fehler) */
int sl_boot_ms_garch(sl_ctx *cx, sl_rng *r, int64_t n_out, int base, int k, int K, const double *mu,
                     int64_t n_omega, const double *omega, int64_t n_alpha, const double *alpha, int64_t n_beta,
                     const double *beta, int64_t n_gamma, const double *gamma, int64_t n_phi, const double *phi,
                     int64_t n_lambda, const double *lambda, int64_t n_trans, const double *trans, int64_t n_delta,
                     const double *delta, int64_t n_unc_var, const double *unc_var, int64_t n_stat_prob,
                     const double *stat_prob, int64_t n_h_start, const double *h_start, double vref,
                     int64_t n_pool_off, const int32_t *pool_off, int64_t n_pool_idx, const int32_t *pool_idx,
                     int64_t n_src, const double *z_base, int m, const int32_t *cross_cols,
                     int64_t n_cmu, const double *cmu, int64_t n_com, const double *com, int64_t n_cal,
                     const double *cal, int64_t n_cbe, const double *cbe, int64_t n_cratio, const int32_t *cratio,
                     int64_t n_cs2, const double *cs2, int64_t n_z_cross, const double *z_cross, int64_t cap_out,
                     double *out, int32_t *idx, int32_t *regime, int32_t *hoch) SL_NOTHROW;
/* ohne Zufall */
int sl_rolling_vol(sl_ctx *cx, int64_t n, const double *x, int window, double *vol) SL_NOTHROW;
/* seit 1.6.5: Fenster in Kalendertagen (day streng aufsteigend) */
int sl_rolling_vol_days(sl_ctx *cx, int64_t n, const double *x, const double *day, double days, double *vol)
    SL_NOTHROW;
int sl_assign_regimes(sl_ctx *cx, int64_t n, const double *vol, int nth, const double *thresh, int32_t *reg) SL_NOTHROW;
/* Übergangsmatrix P (K x K) mit Laplace-Glättung alpha. Länge: cap_P >= K K */
int sl_estimate_trans_mat(sl_ctx *cx, int64_t n, const int32_t *regimes, int K, double alpha, int64_t cap_P,
                          double *P) SL_NOTHROW;

/* ── Innere Rechenfunktionen (nur für den Kern; ohne Längenprüfung) ─────────────── */

/* wie sl_garch11_unpack (slc_gmo_garch.cpp) */
void slc_garch11_unpack(int gjr, const double *theta, double *par) SL_NOTHROW;
/* wie sl_msgarch_unpack, sl_msgarch_pack, sl_msgarch_stat (slc_gmo_msgarch.cpp) */
void slc_msgarch_unpack(int K, int gjr, const double *theta, double *omega, double *alpha,
                        double *beta, double *gamma, double *P) SL_NOTHROW;
void slc_msgarch_pack(int K, int gjr, const double *omega, const double *alpha, const double *beta,
                      const double *gamma, const double *P, double *theta) SL_NOTHROW;
void slc_msgarch_stat(int K, const double *P, double *pi) SL_NOTHROW;
/* wie sl_markov_stat_exact und sl_msgarch_uncvar (slc_gmo_msgarch.cpp): Rückgabe 1 = gelöst bzw. stationäre Lösung,
 * sonst 0 */
int slc_markov_stat_exact(int K, const double *P, double *pi) SL_NOTHROW;
int slc_msgarch_uncvar(int K, const double *P, const double *pi, const double *om, const double *al, const double *be,
                       const double *ga, double *H0, double *V) SL_NOTHROW;
/* wie sl_hmm_fb (slc_gmo_msgarch.cpp) */
void slc_hmm_fb(int64_t T, int K, const double *B, const double *A, int64_t lda, const double *p0, double *al,
                double *be, double *ga, double *xi, double *cs, double *tmp) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_MODELS_H */
