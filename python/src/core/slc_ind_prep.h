/* core/slc_ind_prep.h – Momentum-Scores (SimLev core, seit 1.6.0)
 * Inhalt:     sl_mom_back, sl_mom_score, sl_mom_score_w, sl_mom_score_td (Umsetzung in slc_ind_prep.cpp);
 *             Typ sl_range_fn.
 * Zweck:      Rechenarbeit, die bis 1.5.2 jede Sprache selbst erledigte (R, Python, Julia je eine Fassung), in
 *             einem Kern. Eingabeprüfung, Meldungen und Ergebnisobjekte bleiben in den Sprachen.
 * Bitgleich:  Die Kerne rechnen dieselben Operationen in derselben Reihenfolge wie R 1.5.2 (Mittel über die
 *             R-Grundfunktionen); fehlende Werte nach IEEE (ein Zustand).
 */
#ifndef SLC_IND_PREP_H
#define SLC_IND_PREP_H

#include <stdint.h>

#include "slc.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*sl_range_fn)(void *arg, int64_t lo, int64_t hi, int part);

/* ── Momentum-Scores (slc_ind_prep.cpp) ─────────────────────────────────────────
 * d: n Tagesnummern, aufsteigend (nicht fallend), endlich, |d| <= 1e15 (seit 1.7.0; bis 1.6.6 1e9); lb: nlb Rückblicke in ganzen Monaten.
 * back (n × nlb, spaltenweise): Zahl der Tage d[i] <= Ziel (findInterval), Ziel = gleicher Tag m Monate zuvor,
 * auf das Monatsende begrenzt. */
int  sl_mom_back(sl_ctx *cx, int64_t n, const double *d, int nlb, const int *lb, int64_t *back) SL_NOTHROW;
/* X: n × na Kurse (spaltenweise); je Spalte LOCF mit führenden NA (wie .fill_na(, "locf", keep_leading = TRUE)),
 * Renditen x / x[back] - 1 (back = 0: NA), Score: type 0 Zeilenmittel (rowMeans), 1 (12 r1 + 4 r2 + 2 r3 + r4) / 4
 * (verlangt nlb = 4). S: n × na. */
int  sl_mom_score(sl_ctx *cx, int64_t n, int64_t na, const double *X, int nlb, const int64_t *back, int type,
                  double *S) SL_NOTHROW;
/* seit 1.6.6: Score als gewichtete Summe w_1 r_1 + ... + w_nlb r_nlb (Renditen wie sl_mom_score) */
int  sl_mom_score_w(sl_ctx *cx, int64_t n, int64_t na, const double *X, int nlb, const int64_t *back, const double *w,
                    double *S) SL_NOTHROW;
/* seit 1.6.6: Rückblicke lb in Handelstagen je Anlage; M n × na Handelstage (0/1; seit 1.7.0 von trading_mask mit der
 * Regel "nur mit Wert", Zeilen ohne Kurs sind dort keine Handelstage); Ergebnis des letzten Handelstags auf die übrigen Zeilen fortgeschrieben; type 0/1 wie sl_mom_score,
 * 2 mit Gewichten w wie sl_mom_score_w */
int  sl_mom_score_td(sl_ctx *cx, int64_t n, int64_t na, const double *X, const int *M, int nlb, const int *lb, int type,
                     const double *w, double *S) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_PREP_H */
