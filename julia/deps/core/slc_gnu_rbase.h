/* core/slc_gnu_rbase.h – Grundfunktionen mit R-Regeln für Python und Julia (SimLev core)
 * Inhalt:     Schnittstelle zu slc_gnu_rbase.cpp (Summen, Mittel, Varianz, Kumulationen, Zeilen- und
 *             Spaltensummen, Runden), slc_gnu_rbase_sort.cpp (Ordnung, Rang, partielle Sortierung, Quantile
 *             Typ 1–9, tabulate, findInterval), slc_gnu_rbase_cov.cpp (cov/cor: pearson, kendall; spearman über
 *             die Ränge im Host), slc_gka_rbase_date.cpp (Datumsformat und -lesen) und slc_gnu_rbase_num.cpp
 *             (R_strtod, %%, %/%, scientific() in long double).
 * Zweck:      Python (simlev._ext) und Julia (ccall auf libslc) bildeten diese Grundfunktionen von R
 *             je für sich nach (python/simlev/_r/, julia/src/r/); seit 1.2.0 rechnen beide mit diesen
 *             Kernen; Kopien auch in r/src/ (core/dateien.tsv); nicht von slc.h eingebunden.
 * Summen:     seit 1.7.0 nach der Summen- und Mittelregel des Kerns (slk_gnu_la.h: Neumaier in double,
 *             Indexreihenfolge; Mittel mit Korrekturschritt), Produkte in double in fester Reihenfolge; bis 1.6.6
 *             wie R in long double (sum, prod, mean, var, cumsum, cumprod, rowSums/colSums, cov/cor). long double
 *             bleibt nur beim Lesen und Formatieren von Zahlen (slc_gnu_rbase_num.cpp, register/ausnahmen.tsv).
 * NA:         ein Zustand "fehlend" (x != x); die Kerne unterscheiden nicht zwischen NA und NaN (bis 1.6.6 wie R).
 * Herkunft:           übersetzt aus R 4.3.3 über die Port-Funktionen
 *                     python/simlev/_r/{rnum,base,stats_sort,stats_cor}.py und
 *                     julia/src/r/{rnum,base,stats_sort,stats_cor}.jl (diese nach
 *                     src/main/summary.c, cum.c, array.c, sort.c, qsort-body.c,
 *                     util.c, format.c und src/library/stats/src/cov.c); Verhalten laut
 *                     R-Hilfeseiten (?sum, ?mean, ?cumsum, ?quantile, ?order, ?rank, ?sort, ?cor,
 *                     ?tabulate, ?findInterval); Einzelheiten in den Köpfen der Umsetzungsdateien
 * Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation
 *                     (laut Kopf der jeweiligen R-Quelle)
 * Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
 * Änderungen:         C99 ohne R-Datenstrukturen, gemeinsamer Kern für R, Python und Julia (Kopien in
 *                     r/src/, python/src/core/, julia/deps/core/; core/dateien.tsv).
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R, ≥ 10.000 Fälle je Kern).
 */
#ifndef SLC_GNU_RBASE_H
#define SLC_GNU_RBASE_H

#include <math.h>
#include <stdint.h>
#include <string.h>

#include "slc_gkx_ctx.h"
#include "slc_gel_elem.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ── slc_gnu_rbase.cpp: Summen und Kumulationen ────────────────────────────────────
 * narm: NaN/NA auslassen. Leere Eingaben: sum 0, prod 1, mean NaN, var NA. */
double sl_r_sum(int64_t n, const double *x, int narm) SL_NOTHROW;
double sl_r_prod(int64_t n, const double *x, int narm) SL_NOTHROW;
double sl_r_mean(int64_t n, const double *x) SL_NOTHROW;                 /* mean(x) für Doubles */
double sl_r_mean_int(int64_t n, const int64_t *x) SL_NOTHROW;            /* mean(x) für ganze Zahlen */
double sl_r_var(int64_t n, const double *x) SL_NOTHROW;                  /* var(x) ohne NA; n <= 1: NA */
void   sl_r_cumsum(int64_t n, const double *x, double *out) SL_NOTHROW;
void   sl_r_cumprod(int64_t n, const double *x, double *out) SL_NOTHROW;
void   sl_r_cummax(int64_t n, const double *x, double *out) SL_NOTHROW;
void   sl_r_cummin(int64_t n, const double *x, double *out) SL_NOTHROW;
/* x: nr × nc spaltenweise; mean: Mittel statt Summe; out: nc (colSums) bzw. nr (rowSums). Länge: n_x = nr nc.
 * Rückgabe Status (SL_ENOMEM nur rowSums) */
int    sl_r_colsums(sl_ctx *cx, int64_t nr, int64_t nc, int64_t n_x, const double *x, int narm, int mean,
                    double *out) SL_NOTHROW;
int    sl_r_rowsums(sl_ctx *cx, int64_t nr, int64_t nc, int64_t n_x, const double *x, int narm, int mean,
                    double *out) SL_NOTHROW;
/* wie sl_r_colsums auf x[idx, ] (seit 1.6.3, ohne Kopie): Element (r, j) bei x[r rs + j cs], m Zeilennummern idx ab
 * base (0 oder 1), out nc Werte; SL_OK, SL_EARG (Zeile ausserhalb 0..nr-1); seit 1.6.4 ohne Hilfsspeicher (kein
 * SL_ENOMEM mehr). Länge: n_x = (nr - 1) rs + (nc - 1) cs + 1 (0 bei nr = 0 oder nc = 0; rs, cs >= 0) */
int    sl_r_colsums_idx(sl_ctx *cx, int64_t nr, int64_t nc, int64_t n_x, const double *x, int64_t rs, int64_t cs,
                        int64_t m, const int64_t *idx, int64_t base, int narm, int mean, double *out) SL_NOTHROW;
/* wie sl_r_rowsums, Spalte j bei cols[j] (je nr Werte; seit 1.6.3, ohne Kopie in eine Matrix). Längen: n_cols = nc
 * Zeiger, n_je_col = nr Werte je Zeiger (vom Aufrufer zugesichert; geprüft wird die Angabe gegen nr) */
int    sl_r_rowsums_cols(sl_ctx *cx, int64_t nr, int64_t nc, int64_t n_cols, int64_t n_je_col,
                         const double *const *cols, int narm, int mean, double *out) SL_NOTHROW;
/* fma(a, b, c) der libm des Systems (ISO/IEC 9899:2011, 7.12.13.1: a * b + c, einmal gerundet; ungültige Operation
 * NaN, Überlauf ±Inf), seit 1.7.0 für die Grafik in Python (Achsenmarken wie Julia; math.fma erst ab Python 3.13) */
double sl_fma_libm(double a, double b, double c) SL_NOTHROW;
/* round(x, digits) bzw. signif(x, digits) eines Werts; sl_r_round_vec: kind 0 round, 1 signif mit Recycling
 * (Länge max(nx, nd)). Seit 1.6.3 in slc_gnu_rbase.cpp (vorher in der damaligen Datei slc_rbase_fmt.cpp), auch für den Tarif. */
double sl_r_fround(double x, double digits) SL_NOTHROW;
double sl_r_fprec(double x, double digits) SL_NOTHROW;
/* Länge: cap_out >= max(nx, nd) (0, wenn nx oder nd 0 ist); nx, nd >= 0 */
int    sl_r_round_vec(sl_ctx *cx, int kind, int64_t nx, const double *x, int64_t nd, const double *digits,
                      int64_t cap_out, double *out) SL_NOTHROW;
/* elementweise wie R's math1, log2/log10 wie math2/logbase (seit 1.5.2; fehlende Werte siehe slc_gnu_rbase.cpp);
 * sl_r_math1 mit den Elementarfunktionen des Kerns, sl_r_math1_libm mit der libm des Systems (Python-Hülle
 * simlev._r.libm) */
enum { SL_R_EXP = 0, SL_R_LOG = 1, SL_R_LOG1P = 2, SL_R_EXPM1 = 3, SL_R_LOG2 = 4, SL_R_LOG10 = 5 };
/* Nullstelle nach Brent wie R_zeroin2 (stats::uniroot): f im Intervall [ax, bx] mit den
 * Funktionswerten fa, fb (Vorzeichenwechsel vom Aufrufer geprüft), Toleranz tol, höchstens maxit Schritte.
 * Rückgabe die Näherung; *iter die Zahl der Schritte, -1 ohne Konvergenz. f rechnet der Aufrufer (bei
 * uniroot mit der Ersetzung nicht endlicher Werte durch ±DBL_MAX und deren Warnungen). */
typedef double (*sl_r_fn1)(double x, void *info);

/* ── slc_gnu_rbase_sort.cpp: Ordnung, Rang, Quantile ───────────────────────────────
 * Rückgabe 0 oder SL_ENOMEM. Indizes 1-basiert wie R. */
/* order(k_1, ..., k_nkey, na.last, decreasing) für Zahlenschlüssel (stabil, -0 == 0, NA und NaN als
 * fehlend): keys nkey Spalten der Länge n; nalast 1 = hinten, 0 = vorne, -1 = entfernen;
 * out: n Plätze, *nout: Anzahl Ergebnisse. Längen: n_keys = n nkey, n_decreasing = nkey. Rückgabe Status */
int    sl_r_order(sl_ctx *cx, int64_t n, int nkey, int64_t n_keys, const double *keys, int64_t n_decreasing,
                  const int *decreasing, int nalast, int64_t *out, int64_t *nout) SL_NOTHROW;
/* rank(x, ties.method) für x ohne NA: ties 0 average, 1 first, 2 last, 3 min, 4 max */
int    sl_r_rank(int64_t n, const double *x, int ties, double *out) SL_NOTHROW;
/* sort(x, partial = k) an Ort und Stelle für x ohne NA; k 1-basiert (1 <= k <= n) */
int    sl_r_psort(int64_t n, double *x, int64_t nk, const int64_t *k) SL_NOTHROW;
/* quantile(x, probs, type) für x ohne NA; p: auf [0, 1] begrenzte Wahrscheinlichkeiten oder NaN
 * (Ergebnis dann p); type 1–9 */
int    sl_r_quantile(int64_t n, const double *x, int64_t np, const double *p, int type, double *out) SL_NOTHROW;
/* tabulate(bin, nbins): bin ganzzahlig abgeschnitten, NaN ignoriert */
void   sl_r_tabulate(int64_t n, const double *bin, int64_t nbins, int64_t *out) SL_NOTHROW;
/* findInterval(x, vec, rightmost.closed, all.inside, left.open); vec aufsteigend ohne NA;
 * out double (NA für NA/NaN in x) */
void   sl_r_findinterval(int64_t nv, const double *vec, int64_t nx, const double *x,
                         int rightmost_closed, int all_inside, int left_open, double *out) SL_NOTHROW;

/* ── slc_gnu_rbase_cov.cpp: cov/cor ────────────────────────────────────────────────
 * x: n × ncx, y: n × ncy oder NULL (dann ncy = ncx), spaltenweise; use 1 all.obs, 2 complete.obs,
 * 3 pairwise.complete.obs, 4 everything, 5 na.or.complete; kendall, cor 0/1; ans ncx × ncy
 * spaltenweise; *sd0 = 1, wenn eine Standardabweichung null ist (Warnung des Hosts). Fehlertexte
 * wie R ("missing observations in cov/cor", "no complete element pairs") mit SL_EARG.
 * Längen: n_x = n ncx, n_y = n ncy (y NULL: 0), cap_ans >= ncx ncy (ohne y ncx ncx). */
int    sl_r_cov(sl_ctx *cx, int64_t n, int64_t ncx, int64_t n_x, const double *x, int64_t ncy, int64_t n_y,
                const double *y, int use, int kendall, int cor, int64_t cap_ans, double *ans, int *sd0) SL_NOTHROW;

/* ── slc_gnu_rbase_num.cpp: weitere long-double-Rechenwege ──────────────────
 * sl_r_strtod_num: Zahlteil von R_strtod ab s (nach Vorzeichen): *used = gelesene Bytes (-1: keine
 * Ziffer, NA), *gt_max = Betrag > DBL_MAX in long double. sl_r_fmod_ld/sl_r_idiv_ld: long-double-Teil
 * von %% und %/% (endliche Operanden). sl_r_scientific: scientific() von formatReal für r > 0 endlich,
 * 1 <= digits <= 15; Rückgabe "roundingwidens". */
double  sl_r_strtod_num(const char *s, int64_t len, int64_t *used, int *gt_max) SL_NOTHROW;
double  sl_r_fmod_ld(double x1, double x2) SL_NOTHROW;
double  sl_r_idiv_ld(double x1, double x2) SL_NOTHROW;
int     sl_r_scientific(double r, int digits, int *kpower, int *nsig) SL_NOTHROW;

/* ── slc_gka_rbase_date.cpp: Datum ───────────────────────────────────────────
 * Tage seit 1970-01-01, proleptisch gregorianisch. sl_r_strftime: format.Date(z, fmt) in der C-Locale
 * (Schalter, Breiten, E/O wie glibc unter Linux; digits_secs = getOption("digits.secs") für %OS ohne Ziffer,
 * nicht gesetzt 0) nach buf (höchstens cap Bytes, ohne abschließende 0); Rückgabe die volle Länge (höchstens
 * 2048; cap >= 2048 genügt immer), -1 bei |z| >= 1e14 (NA), -2 bei mehr als 2048 Bytes (Fehler wie R:
 * "output string exceeded 2048 bytes"), -3 ohne Speicher. sl_r_strptime_ymd: as.Date(s, format =
 * "%Y<sep>%m<sep>%d"); 1 = gelesen (*z), 0 = NA. */
/* sl_r_civil_from_days, sl_r_days_from_civil (seit 1.6.3 in slc_gka_rbase.cpp, auch für r/src/);
 * sl_r_fdiv: Abrundungsdivision für int64_t */
static inline int64_t sl_r_fdiv(int64_t a, int64_t b)
{
    int64_t q = a / b;
    if ((a % b != 0) && ((a < 0) != (b < 0))) q--;
    return q;
}
int64_t sl_r_strftime(int64_t z, const char *fmt, int64_t flen, int digits_secs, char *buf, int64_t cap) SL_NOTHROW;
int     sl_r_strptime_ymd(const char *s, int64_t len, int sep, int64_t *z) SL_NOTHROW;

/* ── Innere Rechenfunktionen (nur für den Kern; ohne Längenprüfung) ─────────────── */

/* wie sl_r_colsums, sl_r_rowsums, sl_r_colsums_idx, sl_r_rowsums_cols (slc_gnu_rbase.cpp): Rückgabe 0, SL_ENOMEM
 * (rowsums) bzw. SL_EARG (colsums_idx) ohne Text */
void   slc_r_colsums(int64_t nr, int64_t nc, const double *x, int narm, int mean, double *out) SL_NOTHROW;
int    slc_r_rowsums(int64_t nr, int64_t nc, const double *x, int narm, int mean, double *out) SL_NOTHROW;
int    slc_r_colsums_idx(int64_t nr, int64_t nc, const double *x, int64_t rs, int64_t cs, int64_t m,
                         const int64_t *idx, int64_t base, int narm, int mean, double *out) SL_NOTHROW;
int    slc_r_rowsums_cols(int64_t nr, int64_t nc, const double *const *cols, int narm, int mean,
                          double *out) SL_NOTHROW;
/* wie sl_r_round_vec (slc_gnu_rbase.cpp) */
void   slc_r_round_vec(int kind, int64_t nx, const double *x, int64_t nd, const double *digits, double *out) SL_NOTHROW;
/* wie sl_r_order (slc_gnu_rbase_sort.cpp); Rückgabe 0 oder SL_ENOMEM ohne Text */
int    slc_r_order(int64_t n, int nkey, const double *keys, const int *decreasing, int nalast,
                   int64_t *out, int64_t *nout) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GNU_RBASE_H */
