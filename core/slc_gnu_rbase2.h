/* core/slc_gnu_rbase2.h – Grundfunktionen mit R-Regeln für Python und Julia, Teil 2 (SimLev core, seit 1.6.0)
 * Verfahren:  siehe slc_gnu_rbase_clust.cpp (dist, hclust), slc_gnu_rbase_vec.cpp (sort mit NA-Regeln, cut/.bincode, rle,
 *             median, weighted.mean), slc_gnu_rbase_cor.cpp (cor/cov mit spearman, cov2cor, scale),
 *             slc_gnu_rbase_smooth.cpp (regularize.values, filter), slc_gmo_rbase_models.cpp (p.adjust, ecdf) und
 *             slc_gfm_rbase_fmt.cpp (formatReal/encodeReal, round/signif, sprintf, formatC, prettyNum).
 * Zweck:      Bis 1.5.2 bildeten Python (python/simlev/_r/) und Julia (julia/src/r/) diese Funktionen von R je für
 *             sich nach; seit 1.6.0 rechnen beide mit diesen Kernen, die Sprachen behalten dünne Hüllen
 *             (Argumente, NA-Kennung, Rückgabe). R selbst behält seine Grundfunktionen; nach r/src/ gehen seit 1.6.4
 *             nur diese Datei, slc_gnu_rbase_cov.cpp, slc_gnu_rbase_smooth.cpp und slc_gnu_rbase_clust.cpp (Statistikwege
 *             von R, r/R/por_slc_stats.R; core/sync.py); keine geht in slc.h.
 * NA:         ein Zustand "fehlend" (x != x): die Kerne unterscheiden nicht zwischen NA und NaN (bis 1.6.6 wie R
 *             über die Nutzlast 1954).
 * Herkunft:           übersetzt aus R 4.3.3 über die Port-Funktionen python/simlev/_r/ und julia/src/r/ bis 1.5.2;
 *                     Einzelheiten in den Köpfen der .cpp-Dateien
 * Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut Kopf der
 *                     jeweiligen R-Quelle)
 * Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
 * Änderungen:         C++ im gemeinsamen Teil von C und C++, ohne R-Datenstrukturen, gemeinsamer Kern für Python und
 *                     Julia (seit 1.6.4 teils auch für R, siehe Zweck).
 * Prüforakel: R 1.5.2 von SimLev (Gleichlauf: clust_fuzz.R, vec_fuzz.R, cor_fuzz.R, smooth_fuzz.R, padj_fuzz.R,
 *             fmt_fuzz.R).
 */
#ifndef SLC_GNU_RBASE2_H
#define SLC_GNU_RBASE2_H

#include <math.h>
#include <stdint.h>
#include <string.h>

#include "slc_gel_rbase.h"

#include "slc_gka_rbase.h"

#include "slc_gla_rbase.h"

#include "slc_gnu_rbase.h"

#include "slc_gop_rbase.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ── fehlender Wert der rbase-Dateien (sl_na, slc_gkx_ctx.h; im Inneren zählt nur x != x; bis 1.6.6 hier R's ISNA, NA_real_
 * und R_NaN als eigene Bitmuster) ── */
#define SLR_NA  sl_na()
#define SLR_NAN sl_na()

/* ── slc_gnu_rbase_clust.cpp: dist, hclust ──────────────────────────────────────
 * sl_r_dist: Zeilenabstände der nr × nc-Matrix x (spaltenweise); method 1 euclidean, 2 maximum, 3 manhattan,
 * 4 canberra, 5 binary, 6 minkowski (p); out nr(nr-1)/2 Werte; *warn = 1: "treating non-finite values as NA".
 * sl_r_hclust: n >= 2 Objekte, iopt 1 ward.D, 2 single, 3 complete, 4 average, 5 mcquitty, 6 median,
 * 7 centroid, 8 ward.D2; membr n Gewichte, diss n(n-1)/2 Abstände (nicht verändert); merge (n-1) × 2
 * spaltenweise, height n-1, order n. Rückgabe Status (SL_EARG bei n < 2, SL_ENOMEM).
 * Längen: sl_r_dist n_x = nr nc, cap_out >= nr (nr - 1) / 2; sl_r_hclust n_diss = n (n - 1) / 2,
 * cap_merge >= 2 (n - 1), cap_height >= n - 1. */
int  sl_r_dist(sl_ctx *cx, int64_t nr, int64_t nc, int64_t n_x, const double *x, int method, double p,
               int64_t cap_out, double *out, int *warn) SL_NOTHROW;
/* Ein Abstand wie sl_r_dist zwischen den Zeilen i1 und i2 (0-basiert; sl_r_dist rechnet je Paar mit i1 > i2), seit
 * 1.7.0 für Rechnungen ohne die volle Abstandsmatrix (param_plateau, Nachbarn der Zufallssuche); Ergebnis *d.
 * Länge: n_x = nr nc; i1, i2 in [0, nr - 1] */
int  sl_r_dist1(sl_ctx *cx, int64_t nr, int64_t nc, int64_t n_x, const double *x, int64_t i1, int64_t i2, int method,
                double p, int *warn, double *d) SL_NOTHROW;
int  sl_r_hclust(sl_ctx *cx, int64_t n, int iopt, const double *membr, int64_t n_diss, const double *diss,
                 int64_t cap_merge, int64_t *merge, int64_t cap_height, double *height, int64_t *order) SL_NOTHROW;

/* ── slc_gnu_rbase_vec.cpp: .bincode, seq.int(length.out), median; seit 1.7.0 seq.default, cut mit Intervallzahl ──
 * sl_r_bincode: Intervallnummer (1-basiert, double) der x in nb aufsteigenden Grenzen b, sonst NA.
 * sl_r_seq_len: seq.int(from, to, length.out = n) nach out (n Werte).
 * sl_r_median: median(x, na.rm); isint: ganzzahlige Eingabe (Mittel wie mean für ganze Zahlen). Rückgabe 0 (*res),
 * 1 = NA (NA ohne na.rm oder leer; *res NA) oder SL_ENOMEM. */
void sl_r_bincode(int64_t n, const double *x, int64_t nb, const double *b, int right, int include_lowest,
                  double *out) SL_NOTHROW;
void sl_r_seq_len(double from, double to, int64_t n, double *out) SL_NOTHROW;
int  sl_r_median(int64_t n, const double *x, int narm, int isint, double *res) SL_NOTHROW;
/* seit 1.7.0: seq.default und cut mit Intervallzahl. Rückgabecodes SL_SEQ_* bzw. SL_CUT_* (Texte von R in den
 * Sprachen: NA/NaN argument; result would be too long a vector; invalid '(to - from)/by'; wrong sign in 'by' argument;
 * 'by' argument is much too small; missing value where TRUE/FALSE needed; 'from' bzw. 'to' must be a finite number;
 * 'breaks' are not unique).
 * sl_r_seq_out: seq.default(from, to, length.out = n), from und to endlich (prüft der Aufrufer).
 * sl_r_seq_by: seq.default(from, to, by) für Doubles; out NULL (cap_out = 0): nur *n; *code SL_SEQ_* (out nur bei
 * SL_SEQ_OK beschrieben); Länge cap_out >= *n. Rückgabe Status.
 * sl_r_cut_n: cut(x, nb - 1) mit nb = as.integer(breaks + 1) >= 3: Grenzen br (nb), code (n; NULL = keine) wie
 * .bincode(right, include_lowest); *leer = 1: kein Wert ohne NA (R warnt dann zweimal vor dem Fehler). */
enum { SL_SEQ_OK = 0, SL_SEQ_NA = 1, SL_SEQ_LANG = 2, SL_SEQ_UNGUELTIG = 3, SL_SEQ_VORZEICHEN = 4, SL_SEQ_KLEIN = 5 };
enum { SL_CUT_OK = 0, SL_CUT_BEDINGUNG = 1, SL_CUT_FROM = 2, SL_CUT_TO = 3, SL_CUT_DOPPELT = 4 };
void sl_r_seq_out(double from, double to, int64_t n, double *out) SL_NOTHROW;
int  sl_r_seq_by(sl_ctx *cx, double from, double to, double by, int64_t *n, int64_t cap_out, double *out,
                 int *code) SL_NOTHROW;
int  sl_r_cut_n(int64_t n, const double *x, int64_t nb, int right, int include_lowest, double *br, double *code,
                int *leer) SL_NOTHROW;
/* sl_r_combn (seit 1.7.0): utils::combn(n, k) als k x C (spaltenweise, 1-basiert, lexikographisch) nach out; out
 * NULL (cap_out = 0): nur zählen. *nc = C, -1 über .Machine$integer.max (R: Warnung und Fehler), 0 bei k > n.
 * Länge: cap_out >= k C (bei C > 0). Rückgabe Status */
int  sl_r_combn(sl_ctx *cx, int n, int k, int64_t cap_out, int32_t *out, int64_t *nc) SL_NOTHROW;

/* ── slc_gnu_rbase_cor.cpp: cor/cov mit Rängen, cov2cor, scale ───────────────────
 * sl_r_cor: x n × ncx, y n × ncy oder NULL (spaltenweise); xmat/ymat: Eingabe ist eine Matrix (Rang einer Zeile = 1);
 * use 1–5 wie sl_r_cov; method 0 pearson, 1 kendall, 2 spearman; ans ncx × ncy (ohne y ncx × ncx; paarweise mit
 * ncx = 1 die rohe Zelle r, die Prüfung von r + t(r) - diag(diag(r)) bleibt beim Host). Fehlertexte wie R mit SL_EARG.
 * sl_r_cov2cor: p × p; *warn = 1: "diag(V) had non-positive or NA entries; ...".
 * sl_r_scale: x nr × nc an Ort und Stelle; center/scale 0 nein, 1 berechnen (Ergebnis in cen/sc), 2 vorgegeben.
 * Längen: sl_r_cor n_x = n ncx, n_y = n ncy (y NULL: 0), cap_ans >= ncx ncy (ohne y ncx ncx); sl_r_cov2cor n_v = p p,
 * cap_out >= p p; sl_r_scale n_x = nr nc, n_cen = n_sc = nc (NULL: 0, nur ohne center bzw. scale). Rückgabe Status. */
int  sl_r_cor(sl_ctx *cx, int64_t n, int64_t ncx, int64_t n_x, const double *x, int xmat, int64_t ncy, int64_t n_y,
              const double *y, int ymat, int use, int method, int cor, int64_t cap_ans, double *ans,
              int *sd0) SL_NOTHROW;
int  sl_r_cov2cor(sl_ctx *cx, int64_t p, int64_t n_v, const double *v, int64_t cap_out, double *out,
                  int *warn) SL_NOTHROW;
int  sl_r_scale(sl_ctx *cx, int64_t nr, int64_t nc, int64_t n_x, double *x, int center, int64_t n_cen, double *cen,
                int scale, int64_t n_sc, double *sc) SL_NOTHROW;

/* ── slc_gnu_rbase_smooth.cpp: regularize.values, filter ────────────────────────
 * sl_r_regularize: Paare (x, y) der Länge n; narm wie na.rm; mode 0 Funktion bzw. mean (sortieren, zusammenfassen),
 * 1 list("ordered", f) (nur zusammenfassen), 2 "ordered" (nichts); mean: y je Gruppe über mean, sonst liefert yo die
 * m umgeordneten y und grp ihre Gruppennummern (0-basiert) für die Funktion des Hosts. xo, yo, grp: n Plätze;
 * *m_out Paare nach dem Entfernen, *nout Länge von xo (und yo bei mean oder ohne Zusammenfassen), *collapsed: Warnung
 * "collapsing to unique 'x' values", *kept_na: NA behalten (na.rm = FALSE). Rückgabe 0 oder SL_ENOMEM.
 * sl_r_filter_conv / sl_r_filter_rec: eine Reihe der Länge n, Filter nf; init nf Startwerte (jüngster zuerst wie R).
 * Längen: sl_r_regularize n_y = n; sl_r_filter_rec n_init = nf. */
int  sl_r_regularize(sl_ctx *cx, int64_t n, const double *x, int64_t n_y, const double *y, int narm, int mode, int mean,
                     double *xo, double *yo, int64_t *grp, int64_t *m_out, int64_t *nout, int *collapsed,
                     int *kept_na) SL_NOTHROW;
void sl_r_filter_conv(int64_t n, const double *x, int64_t nf, const double *f, int sides, int circular,
                      double *out) SL_NOTHROW;
int  sl_r_filter_rec(sl_ctx *cx, int64_t n, const double *x, int64_t nf, const double *f, int64_t n_init,
                     const double *init, double *out) SL_NOTHROW;

/* ── slc_gmo_rbase_models.cpp: p.adjust, ecdf ─────────────────────────────────────
 * sl_r_p_adjust: lp Werte ohne NA, n >= lp (> 1; geprüft vom Host), Verfahren SL_PADJ_*; out lp Werte.
 * sl_r_ecdf: Sprungstellen vals und Höhen y (je höchstens n), *nv ihre Zahl; SL_EARG ohne Wert ohne NA. */
enum { SL_PADJ_HOLM = 0, SL_PADJ_HOCHBERG = 1, SL_PADJ_HOMMEL = 2, SL_PADJ_BONFERRONI = 3, SL_PADJ_BH = 4,
       SL_PADJ_BY = 5, SL_PADJ_NONE = 6 };
int sl_r_p_adjust(int64_t lp, const double *p, double n, int method, double *out) SL_NOTHROW;
int sl_r_ecdf(int64_t n, const double *x, double *vals, double *y, int64_t *nv) SL_NOTHROW;

/* ── slc_gfm_rbase_fmt.cpp: round/signif, formatReal, encodeReal, as.character, str_signif, sprintf ─────────────
 * Texte als ein Puffer *out (UTF-8, Bytes) mit n + 1 Grenzen *off (malloc, freigeben mit sl_r_free).
 * sl_r_fround, sl_r_fprec, sl_r_round_vec: seit 1.6.3 in slc_gnu_rbase.cpp (Deklaration in slc_gnu_rbase.h).
 * sl_r_format_real: (w, d, e) wie formatReal für digits, nsmall, scipen; na: ohne Wirkung (jeder fehlende Wert gilt
 * als NA; bis 1.6.6 Maske der NA, NULL: Nutzlast 1954).
 * sl_r_encode_real: encodeReal0 je Wert (NA als nastr, rechtsbündig in w), drop0: Endnullen entfernen, dec: Dezimalzeichen.
 * sl_r_as_character_real: as.character je Wert (15 Stellen, ohne Endnullen; NA als "NA").
 * sl_r_str_signif: formatC (str_signif) mit width, digits, format ("d", "f", "e", "E", "g", "G", "fg"), flag; istrlen je
 * Wert (Ausgabe höchstens istrlen + 2 Bytes); isint: Ganzzahlen ("d"). Fehler mit SL_EARG.
 * sl_r_sprintf: nfmt Formate (NULL = NA), nargs Argumente mit Typ SL_RS_*, Länge, Daten (int32 mit NA = INT_MIN bzw.
 * double) und Texten str[k] (character: Pflicht; factor: Beschriftung je Element; Date: as.character je Element; sonst
 * NULL); scipen und dec für as.character von Zahlen bei %s. *nout Ergebnisse, *nunused nicht benutzte Argumente (Warnung
 * des Hosts). Fehlertexte wie R mit SL_EARG.
 * Längen: sl_r_format_real, sl_r_encode_real n_na = n (na NULL: 0); sl_r_str_signif n_istrlen = n; sl_r_sprintf
 * n_len = n_data = nargs (Zahl der Zeiger in data), n_str = nargs (str NULL: 0); je Zeiger data[k] bzw. str[k] gilt
 * len[k] (vom Aufrufer aus dem Argument selbst; der Kern kann es nicht nachzählen). */
enum { SL_RS_LGL = 0, SL_RS_INT = 1, SL_RS_DBL = 2, SL_RS_CHR = 3, SL_RS_FACTOR = 4, SL_RS_DATE = 5 };
void   sl_r_free(void *p) SL_NOTHROW;
int    sl_r_format_real(sl_ctx *cx, int64_t n, const double *x, int64_t n_na, const unsigned char *na, int digits,
                        int nsmall, int scipen, int *w, int *d, int *e) SL_NOTHROW;
int    sl_r_encode_real(sl_ctx *cx, int64_t n, const double *x, int64_t n_na, const unsigned char *na, int w, int d,
                        int e, const char *dec, const char *nastr, int drop0, char **out, int64_t **off) SL_NOTHROW;
int    sl_r_as_character_real(int64_t n, const double *x, int scipen, const char *dec, char **out,
                              int64_t **off) SL_NOTHROW;
int    sl_r_str_signif(sl_ctx *cx, int64_t n, const double *x, int isint, int width, int digits, const char *format,
                       const char *flag, int64_t n_istrlen, const int64_t *istrlen, char **out,
                       int64_t **off) SL_NOTHROW;
int    sl_r_sprintf(sl_ctx *cx, int64_t nfmt, const char *const *fmt, int nargs, const int *type, int64_t n_len,
                    const int64_t *len, int64_t n_data, const void *const *data, int64_t n_str,
                    const char *const *const *str, int scipen, const char *dec, char **out, int64_t **off,
                    int64_t *nout, int *nunused) SL_NOTHROW;
/* sl_r_sprintf1: ein Format, höchstens 16 skalare Argumente (dv[k] bzw. iv[k] bzw. sv[k] je Typ); Ergebnis nach out
 * (cap Bytes), *len die volle Länge (> cap: erneut mit größerem Puffer), -1 Fehler (Text nach err), -2 ohne
 * Speicher. Ohne Speicher des Hosts (schneller Weg der Engine-Texte). Längen (Platz der Puffer): n_dv, n_iv, n_sv
 * >= nargs.
 * Rückgabe Status (nur die Längenprüfung; Fehler des Formats über *len wie oben) */
int    sl_r_sprintf1(sl_ctx *cx, const char *fmt, int nargs, const int *type, int64_t n_dv, const double *dv,
                     int64_t n_iv, const int32_t *iv, int64_t n_sv, const char *const *sv, int scipen, const char *dec,
                     char *out, int64_t cap, char *err, int64_t errcap, int *nunused, int64_t *len) SL_NOTHROW;

/* ── Innere Rechenfunktionen (nur für den Kern; ohne Längenprüfung) ─────────────── */

/* wie sl_r_dist, sl_r_dist1 (Rückgabe der Abstand), sl_r_hclust (Rückgabe 0, SL_EARG, SL_ENOMEM ohne Text)
 * (slc_gnu_rbase_clust.cpp) */
void   slc_r_dist(int64_t nr, int64_t nc, const double *x, int method, double p, double *out, int *warn) SL_NOTHROW;
double slc_r_dist1(int64_t nr, int64_t nc, const double *x, int64_t i1, int64_t i2, int method, double p,
                   int *warn) SL_NOTHROW;
int    slc_r_hclust(int64_t n, int iopt, const double *membr, const double *diss, int64_t *merge, double *height,
                    int64_t *order) SL_NOTHROW;
/* wie sl_r_seq_by (Rückgabe SL_SEQ_*), sl_r_combn (Rückgabe C) (slc_gnu_rbase_vec.cpp) */
int    slc_r_seq_by(double from, double to, double by, int64_t *n, double *out) SL_NOTHROW;
int64_t slc_r_combn(int n, int k, int32_t *out) SL_NOTHROW;
/* wie sl_r_cov2cor, sl_r_scale (Rückgabe 0 oder SL_ENOMEM ohne Text) (slc_gnu_rbase_cor.cpp) */
void   slc_r_cov2cor(int64_t p, const double *v, double *out, int *warn) SL_NOTHROW;
int    slc_r_scale(int64_t nr, int64_t nc, double *x, int center, double *cen, int scale, double *sc) SL_NOTHROW;
/* wie sl_r_regularize, sl_r_filter_rec (Rückgabe 0 oder SL_ENOMEM ohne Text) (slc_gnu_rbase_smooth.cpp) */
int    slc_r_regularize(int64_t n, const double *x, const double *y, int narm, int mode, int mean, double *xo,
                        double *yo, int64_t *grp, int64_t *m_out, int64_t *nout, int *collapsed,
                        int *kept_na) SL_NOTHROW;
int    slc_r_filter_rec(int64_t n, const double *x, int64_t nf, const double *f, const double *init,
                        double *out) SL_NOTHROW;
/* wie sl_r_format_real, sl_r_encode_real (Rückgabe 0 oder SL_ENOMEM ohne Text), sl_r_sprintf1 (Rückgabe die Länge)
 * (slc_gfm_rbase_fmt.cpp) */
void   slc_r_format_real(int64_t n, const double *x, const unsigned char *na, int digits, int nsmall, int scipen,
                         int *w, int *d, int *e) SL_NOTHROW;
int    slc_r_encode_real(int64_t n, const double *x, const unsigned char *na, int w, int d, int e, const char *dec,
                         const char *nastr, int drop0, char **out, int64_t **off) SL_NOTHROW;
int64_t slc_r_sprintf1(const char *fmt, int nargs, const int *type, const double *dv, const int32_t *iv,
                       const char *const *sv, int scipen, const char *dec, char *out, int64_t cap, char *err,
                       int64_t errcap, int *nunused) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GNU_RBASE2_H */
