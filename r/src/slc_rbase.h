/* core/slc_rbase.h – Grundfunktionen mit R-Regeln für Python und Julia (SimLev core)
 * Verfahren:  siehe slc_rbase.cpp (Summen, Mittel, Varianz, Kumulationen nach der Summenregel, Potenz in
 *             double wie R), slc_rbase_sort.cpp (Ordnung, Rang, partielle Sortierung, Quantile Typ 1–9,
 *             tabulate, findInterval) und slc_rbase_cov.cpp (cov/cor: pearson, kendall; spearman über
 *             die Ränge im Host), slc_rbase_date.cpp (Datumsformat und -lesen),
 *             slc_rbase_num.cpp (R_strtod, %%, %/%, scientific() in long double).
 * Zweck:      Python (simlev._ext) und Julia (ccall auf libslc) bildeten diese Grundfunktionen von R
 *             je für sich nach (python/simlev/_r/, julia/src/r/); seit 1.2.0 rechnen beide mit diesen
 *             Kernen. R selbst behält seine Grundfunktionen; nur slc_rbase.cpp und
 *             diese Datei gehen auch nach r/src/ (Summen der Tagesengine, die
 *             Auswertung evaluate_core_impl.h mit sl_r_zeroin2); nicht von slc.h eingebunden.
 * Summen:     seit 1.6.7 nach der Summen- und Mittelregel des Kerns (slc_la_internal.h: Neumaier in double,
 *             Indexreihenfolge; Mittel mit Korrekturschritt), Produkte in double in fester Reihenfolge; bis 1.6.6
 *             wie R in long double (sum, prod, mean, var, cumsum, cumprod, rowSums/colSums, cov/cor). long double
 *             bleibt nur beim Lesen und Formatieren von Zahlen (slc_rbase_num.cpp, register/ausnahmen.tsv).
 * NA:         ein Zustand "fehlend" (x != x); die Kerne unterscheiden nicht zwischen NA und NaN (bis 1.6.6 wie R).
 * Herkunft:           übersetzt aus R 4.3.3 über die Port-Funktionen
 *                     python/simlev/_r/{rnum,base,stats_sort,stats_cor,stats_smooth}.py und
 *                     julia/src/r/{rnum,base,stats_sort,stats_cor,stats_smooth}.jl (diese nach
 *                     src/main/summary.c, cum.c, array.c, arithmetic.c, sort.c, qsort-body.c,
 *                     util.c, format.c und src/library/stats/src/cov.c, zeroin.c, approx.c); Verhalten laut
 *                     R-Hilfeseiten (?sum, ?mean, ?cumsum, ?quantile, ?order, ?rank, ?sort, ?cor,
 *                     ?tabulate, ?findInterval, ?Arithmetic); Einzelheiten in den Köpfen der
 *                     .c-Dateien
 * Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation
 *                     (laut Kopf der jeweiligen R-Quelle)
 * Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
 * Änderungen:         C99 ohne R-Datenstrukturen, gemeinsamer Kern für Python und Julia (nicht Teil
 *                     des R-Pakets).
 * Prüforakel: R 4.3.3 (Gleichlauf: rbase_fuzz.R, ≥ 10.000 Fälle je Kern).
 */
#ifndef SLC_RBASE_H
#define SLC_RBASE_H

#include <math.h>
#include <stdint.h>
#include <string.h>

#include "slc.h"
#include "slc_elem.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ── slc_rbase.cpp: Summen und Kumulationen ────────────────────────────────────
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
/* x: nr × nc spaltenweise; mean: Mittel statt Summe; out: nc (colSums) bzw. nr (rowSums) */
void   sl_r_colsums(int64_t nr, int64_t nc, const double *x, int narm, int mean, double *out) SL_NOTHROW;
int    sl_r_rowsums(int64_t nr, int64_t nc, const double *x, int narm, int mean, double *out) SL_NOTHROW;
/* wie sl_r_colsums auf x[idx, ] (seit 1.6.3, ohne Kopie): Element (r, j) bei x[r rs + j cs], m Zeilennummern idx ab
 * base (0 oder 1), out nc Werte; SL_OK, SL_EARG (Zeile ausserhalb 0..nr-1); seit 1.6.4 ohne Hilfsspeicher (kein
 * SL_ENOMEM mehr) */
int    sl_r_colsums_idx(int64_t nr, int64_t nc, const double *x, int64_t rs, int64_t cs, int64_t m, const int64_t *idx,
                        int64_t base, int narm, int mean, double *out) SL_NOTHROW;
/* wie sl_r_rowsums, Spalte j bei cols[j] (je nr Werte; seit 1.6.3, ohne Kopie in eine Matrix) */
int    sl_r_rowsums_cols(int64_t nr, int64_t nc, const double *const *cols, int narm, int mean, double *out) SL_NOTHROW;
/* x ^ y elementweise (R's Operator ^ für Doubles); y mit Länge 1. Mit sl_pow des Kerns; die Fassungen *_libm mit pow
 * der libm des Systems wie R (seit 1.6.7, nur für die Nachbauten von R's ^ in den Sprachschichten: R-Ausdrücke,
 * Grafik, rnum.r_pow in Python und Julia) */
void   sl_r_pow(int64_t n, const double *x, double y, double *out) SL_NOTHROW;
void   sl_r_pow_libm(int64_t n, const double *x, double y, double *out) SL_NOTHROW;
double sl_r_pow1(double x, double y) SL_NOTHROW;
double sl_r_pow1_libm(double x, double y) SL_NOTHROW;
/* fma(a, b, c) der libm des Systems (ISO/IEC 9899:2011, 7.12.13.1: a * b + c, einmal gerundet; ungültige Operation
 * NaN, Überlauf ±Inf), seit 1.6.7 für die Grafik in Python (Achsenmarken wie Julia; math.fma erst ab Python 3.13) */
double sl_fma_libm(double a, double b, double c) SL_NOTHROW;
int64_t sl_r_pow_rec(int64_t nx, const double *x, int64_t ny, const double *y, double *out) SL_NOTHROW;   /* mit Recycling; Rückgabe: Zahl der Warnungen (-Inf)^y, y > 2^64 */
int64_t sl_r_pow_rec_libm(int64_t nx, const double *x, int64_t ny, const double *y, double *out) SL_NOTHROW;
/* R's log für ein Double (arithmetic.c R_log über math1): x > 0 log(x), 0 -> -Inf, fehlendes x bleibt x, sonst
 * fehlend. Seit 1.6.3 eine Fassung für sl_r_math1, hmm_em (research_core_impl.h) und die Entnahme
 * (withdrawal_core_impl.h). */
static inline double sl_r_log1(double x)
{
    if (x > 0) return sl_log(x);
    if (x == 0) return -INFINITY;
    if (isnan(x)) return x;
    return NAN;
}
/* round(x, digits) bzw. signif(x, digits) eines Werts; sl_r_round_vec: kind 0 round, 1 signif mit Recycling
 * (Länge max(nx, nd)). Seit 1.6.3 in slc_rbase.cpp (vorher slc_rbase_fmt.cpp), auch für den Tarif. */
double sl_r_fround(double x, double digits) SL_NOTHROW;
double sl_r_fprec(double x, double digits) SL_NOTHROW;
void   sl_r_round_vec(int kind, int64_t nx, const double *x, int64_t nd, const double *digits, double *out) SL_NOTHROW;
/* elementweise wie R's math1, log2/log10 wie math2/logbase (seit 1.5.2; fehlende Werte siehe slc_rbase.cpp);
 * sl_r_math1 mit den Elementarfunktionen des Kerns, sl_r_math1_libm mit der libm des Systems (Python-Hülle
 * simlev._r.libm) */
enum { SL_R_EXP = 0, SL_R_LOG = 1, SL_R_LOG1P = 2, SL_R_EXPM1 = 3, SL_R_LOG2 = 4, SL_R_LOG10 = 5 };
void   sl_r_math1(int kind, int64_t n, const double *x, double *out) SL_NOTHROW;
void   sl_r_math1_libm(int kind, int64_t n, const double *x, double *out) SL_NOTHROW;   /* libm des Systems wie R */
/* Nullstelle nach Brent wie R_zeroin2 (stats::uniroot): f im Intervall [ax, bx] mit den
 * Funktionswerten fa, fb (Vorzeichenwechsel vom Aufrufer geprüft), Toleranz tol, höchstens maxit Schritte.
 * Rückgabe die Näherung; *iter die Zahl der Schritte, -1 ohne Konvergenz. f rechnet der Aufrufer (bei
 * uniroot mit der Ersetzung nicht endlicher Werte durch ±DBL_MAX und deren Warnungen). */
typedef double (*sl_r_fn1)(double x, void *info);
double sl_r_zeroin2(sl_r_fn1 f, void *info, double ax, double bx, double fa, double fb, double tol, int maxit,
                    int *iter) SL_NOTHROW;
/* approx(x, y, xout, method, yleft, yright, f)$y nach der Aufbereitung (stats::approx, approxfun):
 * x aufsteigend ohne NA und y mit Länge n; method 1 linear, 2 konstant; NA/NaN in xout bleibt (seit 1.5.0) */
void   sl_r_approx(int64_t n, const double *x, const double *y, int64_t nout, const double *xout, int method,
                   double yleft, double yright, double f, double *yout) SL_NOTHROW;

/* ── slc_rbase_sort.cpp: Ordnung, Rang, Quantile ───────────────────────────────
 * Rückgabe 0 oder SL_ENOMEM. Indizes 1-basiert wie R. */
/* order(k_1, ..., k_nkey, na.last, decreasing) für Zahlenschlüssel (stabil, -0 == 0, NA und NaN als
 * fehlend): keys nkey Spalten der Länge n; nalast 1 = hinten, 0 = vorne, -1 = entfernen;
 * out: n Plätze, *nout: Anzahl Ergebnisse */
int    sl_r_order(int64_t n, int nkey, const double *keys, const int *decreasing, int nalast,
                  int64_t *out, int64_t *nout) SL_NOTHROW;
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

/* ── slc_rbase_cov.cpp: cov/cor ────────────────────────────────────────────────
 * x: n × ncx, y: n × ncy oder NULL (dann ncy = ncx), spaltenweise; use 1 all.obs, 2 complete.obs,
 * 3 pairwise.complete.obs, 4 everything, 5 na.or.complete; kendall, cor 0/1; ans ncx × ncy
 * spaltenweise; *sd0 = 1, wenn eine Standardabweichung null ist (Warnung des Hosts). Fehlertexte
 * wie R ("missing observations in cov/cor", "no complete element pairs") mit SL_EARG. */
int    sl_r_cov(sl_ctx *cx, int64_t n, int64_t ncx, const double *x, int64_t ncy, const double *y,
                int use, int kendall, int cor, double *ans, int *sd0) SL_NOTHROW;

/* ── slc_rbase_num.cpp: weitere long-double-Rechenwege ──────────────────
 * sl_r_strtod_num: Zahlteil von R_strtod ab s (nach Vorzeichen): *used = gelesene Bytes (-1: keine
 * Ziffer, NA), *gt_max = Betrag > DBL_MAX in long double. sl_r_fmod_ld/sl_r_idiv_ld: long-double-Teil
 * von %% und %/% (endliche Operanden). sl_r_scientific: scientific() von formatReal für r > 0 endlich,
 * 1 <= digits <= 15; Rückgabe "roundingwidens". */
double  sl_r_strtod_num(const char *s, int64_t len, int64_t *used, int *gt_max) SL_NOTHROW;
double  sl_r_fmod_ld(double x1, double x2) SL_NOTHROW;
double  sl_r_idiv_ld(double x1, double x2) SL_NOTHROW;
int     sl_r_scientific(double r, int digits, int *kpower, int *nsig) SL_NOTHROW;

/* ── slc_rbase_date.cpp: Datum ───────────────────────────────────────────
 * Tage seit 1970-01-01, proleptisch gregorianisch. sl_r_strftime: format.Date(z, fmt) in der C-Locale
 * (Schalter, Breiten, E/O wie glibc unter Linux; digits_secs = getOption("digits.secs") für %OS ohne Ziffer,
 * nicht gesetzt 0) nach buf (höchstens cap Bytes, ohne abschließende 0); Rückgabe die volle Länge (höchstens
 * 2048; cap >= 2048 genügt immer), -1 bei |z| >= 1e14 (NA), -2 bei mehr als 2048 Bytes (Fehler wie R:
 * "output string exceeded 2048 bytes"), -3 ohne Speicher. sl_r_strptime_ymd: as.Date(s, format =
 * "%Y<sep>%m<sep>%d"); 1 = gelesen (*z), 0 = NA. */
/* sl_r_civil_from_days, sl_r_days_from_civil (seit 1.6.3 in slc_rbase.cpp, auch für slc_prep.cpp und r/src/);
 * sl_r_fdiv: Abrundungsdivision für int64_t */
static inline int64_t sl_r_fdiv(int64_t a, int64_t b)
{
    int64_t q = a / b;
    if ((a % b != 0) && ((a < 0) != (b < 0))) q--;
    return q;
}
void    sl_r_civil_from_days(int64_t z, int64_t *y, int *m, int *d) SL_NOTHROW;
int64_t sl_r_days_from_civil(int64_t y, int m, int d) SL_NOTHROW;
int64_t sl_r_strftime(int64_t z, const char *fmt, int64_t flen, int digits_secs, char *buf, int64_t cap) SL_NOTHROW;
int     sl_r_strptime_ymd(const char *s, int64_t len, int sep, int64_t *z) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_RBASE_H */
