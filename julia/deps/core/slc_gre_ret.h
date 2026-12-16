/* core/slc_gre_ret.h – Renditen aus Kursreihen (SimLev core, seit 1.7.0)
 * Zweck:      einzige Stelle, an der SimLev Renditen aus Kursen bildet (sl_ret_quot; auch für die Kerne der Indexreihen,
 *             Signale, Auswertung, Rückrechnung, Datenprüfung, Szenarien und Taktik), dazu die Periodenrenditen der
 *             Planung (.period_gross, portfolio_returns, bootstrap_pooled, series_shift_return), der Abhängigkeits-
 *             analyse (.dep_returns) und der Optimierung (.opt_returns, Fensterrenditen von portfolio_rolling) an
 *             einer Stelle für R, Python und Julia (bis 1.6.6 je Sprache eine Fassung). Prüfungen, Sortieren,
 *             Kursprüfung mit Meldung, Handelstage (Kernstelle trading_mask über die Sprache), Meldungstexte und die
 *             Ergebnistabellen bleiben in den Sprachen.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz): einfache Rendite b / a - 1,
 *             Bruttoquotient b / a (fehlende Werte nach IEEE), Log-Differenz log b - log a (log
 *             wie R, sl_r_log1); Periodenenden über sl_kal_period_last bzw. die übergebene Handelstagsmaske, Füllen
 *             nur über sl_kal_spalte, Perioden je Jahr über sl_kal_ppy. Matrizen spaltenweise, NA = NA_real_,
 *             Zeilen 1-basiert. Keine Threads, kein Zufall.
 * Schnitt:    regel 0 = Regeln von 1.6.6, seit 1.7.0 regel 1 = Lückenregel (sl_ret_dep, sl_ret_opt,
 *             sl_ret_period_gross, sl_ret_quot); bruch und grenze (Abschnittsgrenzen, seit 1.7.0 die Nahtstellen der
 *             Episoden von regime_subset) nur mit regel 1.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/ret_fuzz.R und depr_fuzz.R (gegen R 1.6.6), die Familien der
 *             Kerne, die sl_ret_quot rufen, und der Katalog.
 */
#ifndef SLC_GRE_RET_H
#define SLC_GRE_RET_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Art der Rendite je Paar (b am Ende, a am Anfang) */
enum {
    SL_RET_EINFACH = 0,   /* b / a - 1 */
    SL_RET_BRUTTO = 1,    /* b / a */
    SL_RET_LOG = 2,       /* log b - log a */
    SL_RET_POSITIV = 3,   /* b / a - 1 nur bei a > 0 und b > 0, sonst NA */
    SL_RET_DIFF = 4,      /* (b - a) / a */
    SL_RET_LOG1P = 5      /* log1p((b - a) / a) */
};

/* Renditen je Paar: out[k] = Rendite(b[k sb], a[k sa]), k = 0 ... m - 1 (Kette: b = v + 1, a = v, sb = sa = 1;
 * Bezugswert: sa = 0; Abstand h mit Schritt s: b = v + h, sb = sa = s). art SL_RET_*. bruch (m Werte oder NULL): Paar k
 * überspannt eine Lücke oder Abschnittsgrenze (regel 0: muss NULL sein; regel 1, seit 1.7.0: out[k] = NA); n_bruch
 * (oder NULL): Zahl dieser Paare.
 * cx darf NULL sein (dann ohne Fehlertext; einziger Fehler sind ungültige Argumente, SL_EARG). Längen: n_b =
 * (m - 1) sb + 1, n_a = (m - 1) sa + 1 (beide 0 bei m = 0), n_bruch_werte = m (bruch NULL: 0). */
int sl_ret_quot(sl_ctx *cx, int64_t m, int64_t n_b, const double *b, int64_t sb, int64_t n_a, const double *a,
                int64_t sa, int art, int64_t n_bruch_werte, const unsigned char *bruch, int regel, double *out,
                int64_t *n_bruch) SL_NOTHROW;

/* Periodenrenditen (log) und verzögerte Zustandsspalten (.dep_returns ohne Prüfungen und Sortierung).
 * unit SL_KAL_TAG: Periodenenden = Zeilen mit handel[i] != 0 (handel n Werte aus der Kernstelle Handelstag, NULL =
 * jede Zeile; day darf NULL sein); SL_KAL_WOCHE, SL_KAL_MONAT: letzte Zeile je Periode (sl_kal_period_last auf day,
 * aufsteigend, endlich; handel wird nicht gelesen). X n x na Kurse (geprüft), Z n x nz Zustände, spaltenweise. Füllen je
 * Spalte über sl_kal_spalte (Kurs bzw. Stufe, LOCF mit führenden NA). Rendite je Anlage log V[e(k+1)] - log V[e(k)];
 * Zustand = gefüllter Wert am Ende der Vorperiode (zrow muss NULL sein: Stelle für Zustandszeilen in Kalendertagen,
 * vorgesehen). grenze (n Werte oder NULL; nur mit regel 1, seit 1.7.0): Zeilen, an denen ein neuer Abschnitt beginnt
 * (Episoden von regime_subset); eine Rendite entfällt, wenn nach ihrem Anfangsende bis zu ihrem Endende einschließlich
 * eine solche Zeile liegt (keine Rendite über eine Nahtstelle).
 * Behalten werden Zeilen ohne NaN in den Renditen, bei drop_flat und unit SL_KAL_TAG nur die mit |r| > 0 in mindestens
 * einer Anlage. Ausgabe kompakt: *nr Zeilen; rows nr Datenzeilen (1-basiert) der Periodenenden der Renditen; R nr x na;
 * Zo nr x nz (Platz je für n Zeilen). gap na (oder NULL): Zahl der Renditeperioden ohne eigenen Kurs je Anlage (mit
 * regel 1 nur nach dem ersten eigenen Kurs). regel 0 = Regeln von 1.6.6 (fortschreiben), 1 (seit 1.7.0, Lückenregel)
 * = eine Rendite entfällt, wenn die Anlage in der Anfangs- oder Endperiode keinen eigenen Kurs hat (keine Rendite über
 * eine Lücke). *code 1: unit
 * SL_KAL_WOCHE/SL_KAL_MONAT ohne Zeilen (R: "subscript out of bounds").
 * Längen: n_handel = n, n_grenze = n (je NULL: 0), n_X = n na, n_Z = n nz, cap_R >= n na, cap_Zo >= n nz. */
int sl_ret_dep(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel, int64_t na,
               int64_t n_X, const double *X, int64_t nz, int64_t n_Z, const double *Z, const int64_t *zrow,
               int64_t n_grenze, const unsigned char *grenze, int drop_flat, int regel, int64_t *nr, int64_t *rows,
               int64_t cap_R, double *R, int64_t cap_Zo, double *Zo, int64_t *gap, int *code) SL_NOTHROW;

/* Einfache Periodenrenditen für die Optimierung (.opt_returns auf einer Tabelle, Fenster von portfolio_rolling).
 * Wie sl_ret_dep ohne Zustände auf den Zeilen lo..hi (1-basiert) derselben Felder (n Zeilen): bei SL_KAL_TAG beginnt
 * der Ausschnitt am letzten Handelstag <= lo (Basis der ersten Rendite), sonst bei lo. fenster 1: vorhandene Kurse in
 * lo..hi müssen endlich und > 0 sein (sonst *code 2, bad_col = erste solche Spalte, 1-basiert; die Sprache meldet), außerhalb
 * werden solche Kurse vor dem Logarithmus NA; fenster 0: Kurse geprüft. drop_partial: bei mindestens 3 Zeilen entfällt
 * die letzte, wenn ihr Abstand kleiner ist als die Hälfte des mittleren Abstands (*partial = 1). R = expm1(log-Rendite)
 * nr x na (Platz für hi - lo + 2 Zeilen), rows Datenzeilen (1-basiert, in den Feldern), *ppy = sl_kal_ppy Regel 0 der
 * behaltenen Tage (0 Zeilen: NA). regel 0/1 und grenze (n Werte, Zeilen der Felder) wie sl_ret_dep. *code 1:
 * SL_KAL_WOCHE/SL_KAL_MONAT ohne Zeilen. Längen: n_handel = n, n_grenze = n (je NULL: 0), n_X = n na, cap_R >=
 * (hi - lo + 2) na, cap_rows >= hi - lo + 2 (n = 0: 0). */
int sl_ret_opt(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel, int64_t na,
               int64_t n_X, const double *X, int64_t lo, int64_t hi, int fenster, int drop_partial, int64_t n_grenze,
               const unsigned char *grenze, int regel, int64_t *nr, int64_t cap_R, double *R, int64_t cap_rows,
               int64_t *rows, double *ppy, int *partial, int *code, int64_t *bad_col) SL_NOTHROW;

/* Fensteranfang je Termin für portfolio_rolling(periods = ): unit SL_KAL_TAG: periods Handelstage (handel n Werte) bis
 * zum Termin, lo = Handelstag Nummer #(Handelstage <= r) - periods; sonst Enden = letzte Zeilen der Perioden (ohne die
 * letzte Zeile der Daten), lo = Ende Nummer #(Enden < r) + 1 - periods. lo 1-basiert, 0 = kein Fenster.
 * Länge: n_handel = n (handel NULL: 0). */
int sl_ret_roll_lo(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel,
                   int64_t nrow, const int64_t *rows, int64_t periods, int64_t *lo) SL_NOTHROW;

/* Bruttorenditen je Kalenderperiode (.period_gross ohne Prüfung der Daten): unit SL_KAL_MONAT, _QUARTAL, _JAHR; X n x nc
 * roh; je Spalte LOCF mit führenden NA (sl_kal_spalte, Kurs), Werte an den Periodenenden end (ne, 1-basiert, Platz n).
 * *code 1: ein vorhandener Wert an einem Periodenende ist nicht endlich oder <= 0 (bad_col, bad_row 1-basiert in end;
 * erste Spalte, darin erste Zeile). Sonst G = V[k+1] / V[k]; Renditen über fehlende Perioden (Periodennummer springt um
 * mehr als 1) entfallen (gap_n fehlende Perioden, gap_first erste solche Stelle in end, 0 = keine), dann nur
 * vollständige Zeilen: G nrow x nc (Platz für ne Zeilen). luecke nc (oder NULL): Perioden ohne eigenen Kurs je Spalte
 * (gezählt). grenze (n Werte oder NULL, nur mit regel 1) wie sl_ret_dep. regel 0 = 1.6.6; 1 (seit 1.7.0, Lückenregel): eine Rendite entfällt, wenn die
 * Spalte in der Anfangs- oder Endperiode keinen eigenen Kurs hat (luecke dann nach dem ersten eigenen Kurs).
 * Längen: n_X = n nc, n_grenze = n (grenze NULL: 0), cap_G >= n nc. */
int sl_ret_period_gross(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t nc, int64_t n_X, const double *X,
                        int64_t n_grenze, const unsigned char *grenze, int regel, int64_t *end, int64_t *ne,
                        int64_t cap_G, double *G, int64_t *nrow, int *code, int64_t *bad_col, int64_t *bad_row,
                        int64_t *gap_n, int64_t *gap_first, int64_t *luecke) SL_NOTHROW;

/* Renditen der Kandidaten (portfolio_returns): G nr x nall; Kandidat j nutzt len[j] Spalten col (1-basiert, aneinander)
 * mit Gewichten w (roh, aneinander): M[, j] = G[, col] %m% (w / sum(w)) (sl_r_sum, sl_matmul). M nr x ncand.
 * Längen: n_G = nr nall, n_col = n_w = Summe von len, cap_M >= nr ncand. */
int sl_ret_portfolio(sl_ctx *cx, int64_t nr, int64_t nall, int64_t n_G, const double *G, int64_t ncand,
                     const int64_t *len, int64_t n_col, const int *col, int64_t n_w, const double *w, int64_t cap_M,
                     double *M) SL_NOTHROW;

/* Renditeannahme von bootstrap_pooled je Spalte (an Ort und Stelle, alle Länder untereinander, m Werte):
 * g = g exp(log1p(target / 100) / ppy - mu). regel 0 (bis 1.6.6): mu = mean(log g) über alle Zeilen (sl_r_mean;
 * nland beliebig, len und cw NULL). regel 1 (seit 1.7.0): mu = Summe über die nland Länder (len[c] >= 1 Zeilen, Summe
 * m) von w_c mean(log g des Landes), w = cw / sum(cw) (cw NULL: 1 / nland; sl_r_sum), Summe nach der Summenregel:
 * die erwartete Log-Rendite der Ziehung (Land mit Gewicht w_c, darin jede Zeile gleich wahrscheinlich).
 * Länge: n_cw = nland (cw NULL: 0). */
int sl_ret_target(sl_ctx *cx, int64_t m, double *g, double target, double ppy, int64_t nland, const int64_t *len,
                  int64_t n_cw, const double *cw, int regel) SL_NOTHROW;

/* Auswahl und Mischung von bootstrap_pooled: Gall ntot x nc (alle Länder untereinander), land/zeile N Werte (1-basiert,
 * aus sl_pooled_draw), off nland Zeilenversatz je Land; A N x nc = Gall[off[land] + zeile, ]; Rp = Summe von links über
 * w_k A[, wcol_k] mit w = w / sum(w) (w NULL: 1 / nw). Längen: n_Gall = ntot nc, n_zeile = N, n_w = nw (w NULL:
 * 0), cap_A >= N nc. */
int sl_ret_pooled(sl_ctx *cx, int64_t ntot, int64_t nc, int64_t n_Gall, const double *Gall, int64_t N,
                  const double *land, int64_t n_zeile, const double *zeile, int64_t nland, const int64_t *off,
                  int64_t nw, const int *wcol, int64_t n_w, const double *w, int64_t cap_A, double *A,
                  double *Rp) SL_NOTHROW;

/* Verschiebung der Rendite einer Spalte (series_shift_return): type 0 Brutto-Renditen (mittlere Log-Rendite ohne NA),
 * 1 Kurse (Log-Differenz zwischen erstem und letztem vorhandenen Kurs in Zeitfolge o, 1-basiert; NULL = 1..n); out n
 * Werte, *shift = 100 expm1(delta ppy). Länge: n_o = n (o NULL: 0). */
int sl_ret_shift(sl_ctx *cx, int64_t n, const double *v, int type, int64_t n_o, const int64_t *o, double target,
                 double ppy, double *out, double *shift) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
