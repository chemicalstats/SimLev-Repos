/* core/slc_gop_opt.h – Optimierer und numerischer Gradient der C-Bibliothek slc (SimLev core)
 *
 * Verfahren:  BFGS mit starker Wolfe-Liniensuche, projizierter BFGS für Schranken, Nelder-Mead,
 *             Gradient über zentrale Differenzen (einseitig an Schranken); Einzelheiten und
 *             Quellen im Kopf von core/slc_gop_opt.cpp, Prüffunktionen in core/slc_prn_opt_test.cpp.
 * Quellen:    Literatur in core/slc_gop_opt.cpp.
 * Konstanten: keine (Verfahrensparameter in core/slc_gop_opt.cpp).
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: R 4.3.3 optim (nur Plausibilität).
 *
 * Zwei Wege:
 *
 *   1. Rückfrage an den Host (reverse communication), für Zielfunktionen in R, Python, Julia:
 *        ws = Feld mit sl_opt_wsize(method, n) double (vom Host angelegt; keine Zeiger darin)
 *        sl_opt_init(cx, method, n, x0, lo, hi, &ctrl, have_grad, ws);
 *        while (sl_opt_ask(cx, ws, x, &need) == SL_OK && need != SL_DONE) {
 *            if (need == SL_NEED_F) f = fn(x);  else  gr(x, g);      (Host rechnet selbst)
 *            if (sl_opt_tell(cx, ws, f, g) != SL_OK) break;            (Fehler: cx->msg)
 *        }
 *        sl_opt_result(ws, x, &f, &code, &iter, &nfev, &ngev);
 *      Zwischen ask und tell ist der Kern nicht aktiv; Fehler der Zielfunktion laufen als
 *      gewöhnliche Host-Fehler durch. Ohne Gradient (have_grad = 0) fragt der Kern nur
 *      Funktionswerte ab und bildet den Gradienten selbst.
 *
 *   2. Direkt in C (Zielfunktionen der Modelle): sl_minimize mit Funktionszeigern.
 *      Er durchläuft dieselbe Schleife wie 1., die Ergebnisse sind also bitgleich.
 *
 * Steuerung (sl_opt_ctrl, Standardwerte mit sl_opt_ctrl_default):
 *   maxit    Iterationen (BFGS, PBFGS: angenommene Schritte; NM: Simplex-Schritte);
 *            0 = ohne Grenze. Standard 100 (BFGS, PBFGS) bzw. 0 (NM).
 *   maxfev   Auswertungen der Zielfunktion ohne die Differenzen des Gradienten; 0 = ohne
 *            Grenze. Standard 0 (BFGS, PBFGS) bzw. 500 (NM; so begrenzt optim mit maxit).
 *   reltol   relative Abnahme |f_k - f_k+1| <= reltol (|f_k| + reltol); NM: Spanne der
 *            Funktionswerte im Simplex. Standard sqrt(eps) = 1.490116e-8.
 *   gtol     ||P(x - g) - x||_inf <= gtol (ohne Schranken ||g||_inf), nur BFGS/PBFGS;
 *            Standard 1e-8; 0 = nur exakt null.
 *   xtol     Schritt ||s||_inf <= xtol (1 + ||x||_inf) (NM: Durchmesser des Simplex);
 *            Standard eps = 2^-52.
 *   fnscale  minimiert wird f / fnscale (negativ: Maximum); Standard 1.
 *   parscale NULL oder n Werte > 0: gerechnet wird in z = x / parscale; Standard NULL (= 1).
 *   trace    nur für die Hüllen (Mitschrift der Auswertungen), der Kern ignoriert es.
 *   Alle Toleranzen gelten in den skalierten Größen (z, f / fnscale).
 *
 * Ergebnis (code, wie optim$convergence):
 *   0 konvergiert (reltol, gtol oder xtol), 1 maxit bzw. maxfev erreicht, 2 Liniensuche ohne
 *   Fortschritt (bester Punkt), 3 Simplex entartet (NM). Kein Code erzeugt eine Warnung.
 *   sl_opt_message(reason) gibt den Text zum genauen Grund (sl_opt_info).
 * Fehler: SL_EARG (Argumente), SL_ENONFINITE ("<Verfahren>: Zielfunktion am Startwert nicht
 *   endlich", ebenso Startwert bzw. Gradient am Startwert), SL_EINTR (Benutzerabbruch, je
 *   Iteration geprüft). Ein nicht endlicher Wert während der Suche zählt als +Inf.
 */
#ifndef SLC_GOP_OPT_H
#define SLC_GOP_OPT_H

#include "slc.h"

#ifdef __cplusplus
extern "C" {
#endif

enum { SL_OPT_BFGS = 1, SL_OPT_PBFGS = 2, SL_OPT_NM = 3 };

/* Anfrage an den Host (sl_opt_ask) */
enum { SL_DONE = 0, SL_NEED_F = 1, SL_NEED_G = 2 };

/* Ergebniscodes (wie optim$convergence) */
enum { SL_OPT_CONV = 0, SL_OPT_MAXIT = 1, SL_OPT_LSFAIL = 2, SL_OPT_DEGEN = 3 };

/* genauer Grund des Endes (sl_opt_info, sl_opt_message) */
enum { SL_WHY_NONE = 0, SL_WHY_RELTOL = 1, SL_WHY_GTOL = 2, SL_WHY_XTOL = 3, SL_WHY_MAXIT = 4,
       SL_WHY_MAXFEV = 5, SL_WHY_LSFAIL = 6, SL_WHY_DEGEN = 7, SL_WHY_ERROR = 8 };

typedef struct sl_opt_ctrl {
    int           maxit;      /* Iterationen, 0 = ohne Grenze */
    int           maxfev;     /* Funktionsauswertungen (ohne Differenzen), 0 = ohne Grenze */
    double        reltol;     /* relative Abnahme bzw. Spanne im Simplex */
    double        gtol;       /* projizierte Gradientennorm (BFGS, PBFGS) */
    double        xtol;       /* Schritt bzw. Durchmesser des Simplex, relativ zu 1 + ||x|| */
    double        fnscale;    /* f / fnscale wird minimiert */
    const double *parscale;   /* NULL oder n Werte > 0 (nur in sl_opt_init gelesen) */
    int           trace;      /* nur Hüllen */
} sl_opt_ctrl;

void        sl_opt_ctrl_default(sl_opt_ctrl *ctrl, int method) SL_NOTHROW;
int64_t     sl_opt_wsize(int method, int n) SL_NOTHROW;          /* Länge des Arbeitsfelds; -1 bei Fehler */
const char *sl_opt_method_name(int method) SL_NOTHROW;           /* "BFGS", "PBFGS", "Nelder-Mead" */

/* lo, hi: NULL oder n Werte (nur PBFGS; -Inf/+Inf erlaubt; BFGS und NM verlangen NULL) */
int sl_opt_init(sl_ctx *cx, int method, int n, const double *x0, const double *lo, const double *hi,
                const sl_opt_ctrl *ctrl, int have_grad, double *ws) SL_NOTHROW;
/* nächste Anfrage: need = SL_NEED_F (f(x) liefern), SL_NEED_G (Gradient an x liefern) oder SL_DONE */
int sl_opt_ask(sl_ctx *cx, const double *ws, double *x_eval, int *need) SL_NOTHROW;
/* Antwort: f bei SL_NEED_F (g wird nicht gelesen), g (n Werte) bei SL_NEED_G (f wird nicht gelesen) */
int sl_opt_tell(sl_ctx *cx, double *ws, double f, const double *g) SL_NOTHROW;
/* bester Punkt (x: n Werte, ungeskaliert), f (ungeskaliert), code, Iterationen,
 * Funktionsauswertungen (ohne Differenzen), Gradienten; Rückgabe: Status des Laufs */
int sl_opt_result(const double *ws, double *x, double *f, int *code, int *iter, int *nfev, int *ngev) SL_NOTHROW;
/* genauer Grund (SL_WHY_*) und alle Auswertungen der Zielfunktion (mit Differenzen) */
int sl_opt_info(const double *ws, int *reason, int *ntot) SL_NOTHROW;
int sl_opt_dim(const double *ws) SL_NOTHROW;                     /* n eines initialisierten Arbeitsfelds, sonst -1 */
const char *sl_opt_message(int reason) SL_NOTHROW;

/* Direkt in C (GARCH, GPD, DCC, MS-GARCH, Backcast). f liefert den Wert (nicht endlich = +Inf),
 * g den Gradienten (NULL: zentrale Differenzen). x: Start und Ergebnis. */
typedef double (*sl_fn)(const double *x, void *data);
typedef void   (*sl_gr)(const double *x, double *g, void *data);
int sl_minimize(sl_ctx *cx, int method, int n, double *x, const double *lo, const double *hi,
                const sl_opt_ctrl *ctrl, sl_fn f, sl_gr g, void *data,
                double *fmin, int *code, int *iter, int *nfev) SL_NOTHROW;

/* Numerischer Gradient (zentrale Differenzen, slc_gop_opt.cpp) an x mit f(x) = fx (lo, hi: NULL oder n Werte); nfev: Zahl
 * der Auswertungen (darf NULL sein). Dieselbe Schrittweitenregel wie in den Optimierern. */
int sl_numgrad(sl_ctx *cx, int n, const double *x, const double *lo, const double *hi, double fx,
               sl_fn f, void *data, double *g, int *nfev) SL_NOTHROW;

/* Prüffunktionen (core/slc_prn_opt_test.cpp; Plausibilität und Gleichlauf): Wert an x, Gradient nach
 * g (NULL: ohne). id: 1 Rosenbrock (verkettet, n >= 2), 2 Beale (n = 2), 3 Powell singulär
 * (n = 4), 4 Wood (n = 4), 5 schlecht skalierte Quadratik (n >= 2), 6 nicht glatt (Betrag),
 * 7 log-Schranke (NaN für x <= 0, n >= 1), 8 Quadratik mit Kopplung (Schrankentests).
 * Unbekannte id oder unpassendes n: NaN. */
double sl_opt_testfn(int id, int n, const double *x, double *g) SL_NOTHROW;
/* sl_minimize bzw. sl_numgrad mit der Prüffunktion id (ntot: alle Auswertungen) */
int sl_opt_test_minimize(sl_ctx *cx, int id, int method, int n, double *x, const double *lo, const double *hi,
                         const sl_opt_ctrl *ctrl, int use_grad, double *fmin, int *code, int *iter, int *nfev,
                         int *ntot) SL_NOTHROW;
int sl_opt_test_numgrad(sl_ctx *cx, int id, int n, const double *x, const double *lo, const double *hi,
                        double *g, int *nfev) SL_NOTHROW;

/* ── Brent fmin (core/slc_gop_opt_fmin.cpp, seit 1.6.0) ──────────────────────────
 * Minimum von f auf [ax, bx] wie stats::optimize (Brent_fmin von R, bitgleich): Arbeitsfeld ws mit SL_FMIN_WS
 * Werten; Frage/Antwort: sl_fmin_ask gibt 1 und den Punkt x_eval (f liefern mit sl_fmin_tell) oder 0 und das
 * Ergebnis in x_eval. Die Hüllen von optimize werten danach wie R f am Ergebnis noch einmal aus. */
#define SL_FMIN_WS 24
void sl_fmin_init(double *ws, double ax, double bx, double tol) SL_NOTHROW;
int  sl_fmin_ask(double *ws, double *x_eval) SL_NOTHROW;
void sl_fmin_tell(double *ws, double f) SL_NOTHROW;
/* dasselbe mit Funktionszeiger: Ergebnis x */
typedef double (*sl_fn1)(double x, void *data);
double sl_fmin(double ax, double bx, sl_fn1 f, void *data, double tol) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GOP_OPT_H */
