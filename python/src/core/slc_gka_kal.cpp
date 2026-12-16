/* core/slc_gka_kal.cpp – Kalender-, Füll- und Haltebausteine (SimLev core, seit 1.7.0; Schnittstelle slc_gka_kal.h)
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz; Meldungstexte von R base nur dort,
 *             wo R sie bis 1.6.6 an derselben Stelle gab: findInterval, approx).
 * Prüfung:    tests/werkzeuge/gleichlauf/kal_fuzz.R, handel_fuzz.R (Ausführungszeilen) und aufb_fuzz.R
 *             (Datenaufbereitung) gegen R 1.6.6, mom_fuzz.R, cal_fuzz.R, folge_fuzz.R (Monate wie seq.Date), Katalog.
 *
 * Inhalt:     ganz_, schluessel_, sl_kal_key, sl_kal_ym, sl_kal_period_last, sl_kal_monat, sl_kal_seq_month,
 *             sl_kal_add_months, sortiert_, sl_kal_anniv_ends, sl_kal_asof, sl_kal_hold, sl_kal_match,
 *             sl_kal_spalte, sl_kal_ppy, sl_kal_fenster, sl_kal_pfadtage, sl_kal_termin, vgl_ti_, match_,
 *             sl_kal_raster, sl_kal_kalender.
 */
#include "slc_gka_kal.h"
#include "slc_gkx_internal.h"
#include "slc_gka_rbase.h"
#include "slc_gla_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gla_linalg.h"

#include <limits.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto KAL_SCHRITT_MAX = 1000000000000LL;
static constexpr auto KAL_MONATE_MAX = 1e13;
static constexpr auto KAL_ABSTAND_MIN = 1e-9;
static constexpr auto KAL_TAGE_MAX = 4e9;
static constexpr auto KAL_RASTER_MAX = 1000000;
static constexpr auto KAL_SEQ_FUZZ = 1e-10;   /* Aufrundungsreserve bei der Schrittzahl von seq.int */


static const char *const SORT_TEXT = "'vec' must be sorted non-decreasingly and not contain NAs";

/* ganzer Tag; 0 = nicht endlich oder außerhalb von |Tag| <= lim */
int ganz_(double d, double lim, int64_t *z)
{
    if (!isfinite(d) || fabs(d) > lim) return 0;
    *z = (int64_t) floor(d);
    return 1;
}

int64_t schluessel_(int64_t z, int unit)
{
    int64_t y;
    int m, md;
    if (unit == SL_KAL_WOCHE) return z - ((z + 3) - 7 * sl_r_fdiv(z + 3, 7));
    sl_r_civil_from_days(z, &y, &m, &md);
    if (unit == SL_KAL_MONAT) return y * 12 + m;
    if (unit == SL_KAL_QUARTAL) return y * 4 + (m - 1) / 3;
    return y;
}

int sl_kal_key(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t *key)
{
    int64_t i, z;
    if (n < 0 || unit < SL_KAL_WOCHE || unit > SL_KAL_JAHR) return sl_fail(cx, SL_EARG, "interner Fehler: kal_key");
    for (i = 0; i < n; i++) {
        SL_POLL(cx, i);
        if (!ganz_(day[i], KAL_TAG_MAX, &z)) return sl_fail(cx, SL_EARG, "interner Fehler: kal_key: Tag nicht endlich");
        key[i] = schluessel_(z, unit);
    }
    return SL_OK;
}

int sl_kal_ym(sl_ctx *cx, int64_t n, const double *day, int64_t *y, int *m)
{
    int64_t i, z;
    int md;
    if (n < 0) return sl_fail(cx, SL_EARG, "interner Fehler: kal_ym");
    for (i = 0; i < n; i++) {
        SL_POLL(cx, i);
        if (!ganz_(day[i], KAL_TAG_MAX, &z)) return sl_fail(cx, SL_EARG, "interner Fehler: kal_ym: Tag nicht endlich");
        sl_r_civil_from_days(z, &y[i], &m[i], &md);
    }
    return SL_OK;
}

/* Klasse eines Tages für die Periodenenden: 0 endlich, 1 fehlend (nicht vergleichbar; bis 1.6.6 nur NA, NaN eigene
 * Klasse), 3 Inf, 4 -Inf */
static int klasse_(double d)
{
    if (isfinite(d)) return 0;
    if (isnan(d)) return 1;
    return d > 0 ? 3 : 4;
}

int sl_kal_period_last(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t *idx, int64_t *m)
{
    int64_t i, c = 0, z = 0, ka = 0, kb = 0;
    int a, b;
    *m = 0;
    if (n < 0 || unit < SL_KAL_TAG || unit > SL_KAL_JAHR) return sl_fail(cx, SL_EARG, "interner Fehler: kal_period_last");
    if (unit == SL_KAL_TAG) {
        for (i = 0; i < n; i++) idx[i] = i + 1;
        *m = n;
        return SL_OK;
    }
    for (i = 0; i < n; i++) if (isfinite(day[i]) && fabs(day[i]) > KAL_TAG_MAX)
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_period_last: Tag außerhalb des Bereichs");
    b = n > 0 ? klasse_(day[0]) : 0;
    if (n > 0 && b == 0) { ganz_(day[0], KAL_TAG_MAX, &z); kb = schluessel_(z, unit); }
    for (i = 0; i + 1 < n; i++) {
        SL_POLL(cx, i);
        a = b; ka = kb;
        b = klasse_(day[i + 1]);
        if (b == 0) { ganz_(day[i + 1], KAL_TAG_MAX, &z); kb = schluessel_(z, unit); }
        if (a == 1 || b == 1) continue;                       /* NA: Vergleich NA, kein Ende */
        if (a != b || (a == 0 && ka != kb)) idx[c++] = i + 1;
    }
    if (n > 0) idx[c++] = n;
    *m = c;
    return SL_OK;
}

/* gemeinsame Monatsrechnung beider Monatsregeln: Zielmonat (y2, mo2 0 ... 11) von z + k Monaten, Tag im Monat von z;
 * Rückgabe der 1. des Zielmonats */
static int64_t zielmonat_(int64_t z, int64_t k, int64_t *y2, int *mo2, int *mday)
{
    int64_t y, m;
    int mon;
    sl_r_civil_from_days(z, &y, &mon, mday);
    m = (int64_t) (mon - 1) + k;                              /* 0 ... 11 wie POSIXlt$mon, plus k */
    *y2 = y + sl_r_fdiv(m, 12);
    *mo2 = (int) (m - 12 * sl_r_fdiv(m, 12));
    return sl_r_days_from_civil(*y2, *mo2 + 1, 1);
}

int64_t sl_kal_monat(int64_t z, int64_t k)
{
    int64_t y2, first, nxt, len;
    int mday, mo2;
    first = zielmonat_(z, k, &y2, &mo2, &mday);
    nxt = sl_r_days_from_civil(y2 + (mo2 + 1) / 12, (mo2 + 1) % 12 + 1, 1);
    len = nxt - first;
    return first + (mday < len ? mday : len) - 1;            /* auf das Monatsende begrenzt */
}

int sl_kal_seq_month(sl_ctx *cx, int64_t n, const double *day, int64_t k, int unit, double *out)
{
    int64_t i, z, y2, km;
    int mday, mo2;
    if (n < 0 || (unit != SL_KAL_MONAT && unit != SL_KAL_JAHR) || k > KAL_SCHRITT_MAX || k < -KAL_SCHRITT_MAX)
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_seq_month");
    km = unit == SL_KAL_JAHR ? 12 * k : k;
    for (i = 0; i < n; i++) {
        SL_POLL(cx, i);
        if (!ganz_(day[i], KAL_TAG_MAX, &z)) { out[i] = SLR_NA; continue; }
        out[i] = (double) (zielmonat_(z, km, &y2, &mo2, &mday) + mday - 1);   /* ohne Begrenzung (31.01. + 1 = 03.03.) */
    }
    return SL_OK;
}

int sl_kal_add_months(sl_ctx *cx, int64_t nd, const double *day, int64_t nk, const double *k, int64_t nout, double *out)
{
    int64_t i, z;
    double b;
    if (nd < 0 || nk < 0 || nout < 0 || (nout > 0 && (nd == 0 || nk == 0)))
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_add_months");
    for (i = 0; i < nout; i++) {
        SL_POLL(cx, i);
        b = k[i % nk];
        if (!ganz_(day[i % nd], KAL_TAG_MAX, &z) || !isfinite(b) || fabs(b) > KAL_MONATE_MAX) { out[i] = SLR_NA; continue; }
        out[i] = (double) sl_kal_monat(z, (int64_t) trunc(b));
    }
    return SL_OK;
}

/* Zahl der t[j] <= x (t aufsteigend) */
static int64_t bis_(int64_t nt, const double *t, double x)
{
    int64_t lo = 0, hi = nt, mid;
    while (lo < hi) {
        mid = lo + (hi - lo) / 2;
        if (t[mid] <= x) lo = mid + 1; else hi = mid;
    }
    return lo;
}

/* wie bis_, wenn die Antwort mindestens p ist (aufsteigende Abfragen wie findInterval: Schritte ab der letzten
 * Stelle, dann binär) */
static int64_t bis_ab_(int64_t nt, const double *t, double x, int64_t p)
{
    int64_t lo = p, hi, mid, step = 1;
    for (;;) {
        hi = lo + step;
        if (hi > nt) { hi = nt; break; }
        if (!(t[hi - 1] <= x)) break;
        lo = hi;
        step *= 2;
    }
    while (lo < hi) {
        mid = lo + (hi - lo) / 2;
        if (t[mid] <= x) lo = mid + 1; else hi = mid;
    }
    return lo;
}

int sortiert_(int64_t n, const double *t)
{
    int64_t i;
    for (i = 0; i < n; i++) {
        if (isnan(t[i])) return 0;
        if (i > 0 && t[i] < t[i - 1]) return 0;
    }
    return 1;
}

/* Rechnung von sl_kal_anniv_ends auf den schon abgerundeten Tagen */
static int anniv_ends_(sl_ctx *cx, int64_t n, const double *day, int step, int64_t *idx, int64_t *m, int64_t *n_zus)
{
    int64_t y0, y1, z0, z1, nm, last, j, it, p, c = 0, zus = 0;
    int m0, m1, md;
    double t;
    *m = 0;
    if (n_zus) *n_zus = 0;
    if (n < 0 || step < 1) return sl_fail(cx, SL_EARG, "interner Fehler: kal_anniv_ends");
    if (n == 0) return SL_OK;
    if (!ganz_(day[0], KAL_TAG_MAX, &z0) || !ganz_(day[n - 1], KAL_TAG_MAX, &z1))
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_anniv_ends: Tag nicht endlich");
    if (!sortiert_(n, day)) return sl_fail(cx, SL_EARG, "%s", SORT_TEXT);
    sl_r_civil_from_days(z0, &y0, &m0, &md);
    sl_r_civil_from_days(z1, &y1, &m1, &md);
    nm = (y1 - y0) * 12 + m1 - m0;
    last = sl_r_fdiv(nm, step) * step;
    p = 0;
    for (j = 0, it = 0; j <= last; j += step, it++) {
        SL_POLL(cx, it);                                        /* laufender Zaehler (j steigt um step) */
        t = (double) sl_kal_monat(z0, j);
        if (!(t <= day[n - 1])) continue;
        p = bis_ab_(n, day, t, p);                              /* Ziele steigen */
        if (p == 0) continue;                                   /* kein Tag <= Ziel (Schutz; erstes Ziel = day[0]) */
        if (c == 0 || idx[c - 1] != p) idx[c++] = p;           /* unique = ohne Wiederholung */
        else zus++;
    }
    *m = c;
    if (n_zus) *n_zus = zus;
    return SL_OK;
}

/* Tage mit Bruchteil zählen als ihr ganzer Tag: abgerundet (floor) in eine Kopie, für ganze Werte ohne Wirkung */
int sl_kal_anniv_ends(sl_ctx *cx, int64_t n, const double *day, int step, int64_t *idx, int64_t *m, int64_t *n_zus)
{
    double *tag;
    int64_t i;
    int st;
    if (n <= 0) return anniv_ends_(cx, n, day, step, idx, m, n_zus);     /* n < 0 Fehler, n = 0 ohne Tage */
    tag = (double *) malloc(sizeof(double) * (size_t) n);
    if (!tag) {
        *m = 0;
        if (n_zus) *n_zus = 0;
        return sl_fail(cx, SL_ENOMEM, "kal_anniv_ends: kein Speicher");
    }
    for (i = 0; i < n; i++) tag[i] = floor(day[i]);
    st = anniv_ends_(cx, n, tag, step, idx, m, n_zus);
    free(tag);
    return st;
}

int sl_kal_asof(sl_ctx *cx, int64_t nt, const double *t, int64_t nx, const double *x, int vor, int64_t *pos)
{
    int64_t i, p, q = 0;
    if (nt < 0 || nx < 0) return sl_fail(cx, SL_EARG, "interner Fehler: kal_asof");
    if (!sortiert_(nt, t)) return sl_fail(cx, SL_EARG, "%s", SORT_TEXT);
    for (i = 0; i < nx; i++) {
        SL_POLL(cx, i);
        if (isnan(x[i])) { pos[i] = -1; continue; }
        p = (i > 0 && !isnan(x[i - 1]) && x[i] >= x[i - 1]) ? bis_ab_(nt, t, x[i], q) : bis_(nt, t, x[i]);
        q = p;
        pos[i] = (vor && p == 0) ? 1 : p;
    }
    return SL_OK;
}

int sl_kal_hold(sl_ctx *cx, int64_t n, int64_t nr, const double *rows, int64_t mr, int64_t nc, int64_t n_M,
                const double *M, int64_t cap_out, double *out)
{
    int64_t i, c, k, s;
    if (n < 0 || nr < 0 || mr < 0 || nc < 0) return sl_fail(cx, SL_EARG, "interner Fehler: kal_hold");
    if (slc_pruef_prod(cx, "sl_kal_hold", "M", mr, nc, &s) != SL_OK || slc_pruef_len(cx, "sl_kal_hold", "M", n_M, s)
        != SL_OK || slc_pruef_prod(cx, "sl_kal_hold", "out", n, nc, &s) != SL_OK ||
        slc_pruef_cap(cx, "sl_kal_hold", "out", cap_out, s) != SL_OK)
        return cx->status;
    if (!sortiert_(nr, rows)) return sl_fail(cx, SL_EARG, "%s", SORT_TEXT);
    for (i = 0, k = 0; i < n; i++) {
        SL_POLL(cx, i);
        k = bis_ab_(nr, rows, (double) (i + 1), k);
        if (k > mr) return sl_fail(cx, SL_EARG, "subscript out of bounds");
        for (c = 0; c < nc; c++) out[c * n + i] = k > 0 ? M[c * mr + k - 1] : SLR_NA;
    }
    return SL_OK;
}
typedef struct { double v; int64_t i; } wert_index_;


static int vgl_wi_(const void *a, const void *b)
{
    const wert_index_ *p = (const wert_index_ *) a, *q = (const wert_index_ *) b;
    if (p->v < q->v) return -1;
    if (p->v > q->v) return 1;
    return (p->i > q->i) - (p->i < q->i);
}

int sl_kal_match(sl_ctx *cx, int64_t nx, const double *x, int64_t nt, const double *table, int64_t *pos)
{
    int64_t i, j, m = 0, lo, hi, mid;
    wert_index_ *w;
    if (nx < 0 || nt < 0) return sl_fail(cx, SL_EARG, "interner Fehler: kal_match");
    w = (wert_index_ *) malloc(sizeof(wert_index_) * (size_t) (nt > 0 ? nt : 1));
    if (!w) return sl_fail(cx, SL_ENOMEM, "kal_match: kein Speicher");
    for (j = 0; j < nt; j++) if (!isnan(table[j])) { w[m].v = table[j]; w[m].i = j; m++; }
    qsort(w, (size_t) m, sizeof(wert_index_), vgl_wi_);      /* gleiche Werte nach Stelle: der erste vorn */
    for (i = 0; i < nx; i++) {
        if ((i & 0xFFFF) == 0 && sl_interrupted(cx)) { free(w); return SL_EINTR; }
        pos[i] = 0;
        if (isnan(x[i])) continue;
        lo = 0; hi = m;
        while (lo < hi) {
            mid = lo + (hi - lo) / 2;
            if (w[mid].v < x[i]) lo = mid + 1; else hi = mid;
        }
        if (lo < m && w[lo].v == x[i]) pos[i] = w[lo].i + 1;
    }
    free(w);
    return SL_OK;
}

int sl_kal_spalte(sl_ctx *cx, int64_t n, const double *x, int rolle, int fuell, double *wert, int *fehlt)
{
    int64_t i, first = -1, last = -1, nok = 0, ng, j;
    double *xs = NULL, *ys = NULL, *xo = NULL, *yo = NULL;
    int st = SL_OK;
    if (n < 0 || rolle < SL_ROLLE_KURS || rolle > SL_ROLLE_EREIGNIS || fuell < SL_FUELL_KEINE || fuell > SL_FUELL_NULL)
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_spalte");
    for (i = 0; i < n; i++) {
        int f = isnan(x[i]);
        if (fehlt) fehlt[i] = f;
        if (!f) { if (first < 0) first = i; last = i; nok++; }
    }
    if (fuell == SL_FUELL_NULL) {
        for (i = 0; i < n; i++) wert[i] = isnan(x[i]) ? 0.0 : x[i];
        return SL_OK;
    }
    if (wert != x) memcpy(wert, x, sizeof(double) * (size_t) n);
    if (fuell == SL_FUELL_KEINE || nok == 0 || nok == n) return SL_OK;
    if (fuell == SL_FUELL_LOCF || fuell == SL_FUELL_LOCF_NA) {
        int64_t q = first;
        for (i = 0; i < n; i++) {
            SL_POLL(cx, i);
            if (!isnan(x[i])) q = i;
            wert[i] = x[i < first ? first : q];
        }
    } else {
        if ((fuell == SL_FUELL_LINEAR || fuell == SL_FUELL_LINEAR_NA) && nok < 2)
            return sl_fail(cx, SL_ESMALL, "need at least two non-NA values to interpolate");
        ng = last - first + 1;
        xs = (double *) calloc((size_t) (2 * nok + 2 * ng), sizeof(double));
        if (!xs) return sl_fail(cx, SL_ENOMEM, "kal_spalte: kein Speicher");
        ys = xs + nok; xo = ys + nok; yo = xo + ng;
        for (i = first, j = 0; i <= last; i++) if (!isnan(x[i])) { xs[j] = (double) (i + 1); ys[j] = x[i]; j++; }
        if (fuell == SL_FUELL_LINEAR || fuell == SL_FUELL_LINEAR_NA) {
            for (i = 0; i < ng; i++) xo[i] = (double) (first + i + 1);         /* first:last */
            slc_r_approx(nok, xs, ys, ng, xo, 1, SLR_NA, SLR_NA, 0.0, yo);
            for (i = 0; i < ng; i++) wert[first + i] = yo[i];
        } else {
            for (i = first, j = 0; i <= last; i++) if (isnan(x[i])) xo[j++] = (double) (i + 1);   /* innere Lücken */
            st = sl_stineman(cx, nok, xs, nok, ys, j, xo, yo);
            if (st == SL_OK) for (i = first, ng = 0; i <= last; i++) if (isnan(x[i])) wert[i] = yo[ng++];
        }
        free(xs);
        if (st != SL_OK) return st;
        for (i = last + 1; i < n; i++) wert[i] = x[last];
        for (i = 0; i < first; i++) wert[i] = x[first];
    }
    if (fuell == SL_FUELL_LOCF_NA || fuell == SL_FUELL_LINEAR_NA || fuell == SL_FUELL_STINE_NA)
        for (i = 0; i < first; i++) wert[i] = SLR_NA;
    return SL_OK;
}

int sl_kal_ppy(sl_ctx *cx, int64_t n, const double *day, int64_t n_zaehlt, const int *zaehlt, int regel, double *ppy)
{
    int64_t i, m = 0;
    double sp;
    if (n < 0 || regel < 0 || regel > 3) return sl_fail(cx, SL_EARG, "interner Fehler: kal_ppy");
    if (slc_pruef_len(cx, "sl_kal_ppy", "zaehlt", n_zaehlt, zaehlt != NULL ? n : 0) != SL_OK) return cx->status;
    if (n == 0) { *ppy = SLR_NA; return SL_OK; }
    if (zaehlt) { for (i = 0; i < n; i++) m += zaehlt[i] != 0; } else m = n;
    if (regel == 3) {   /* Spanne aus kleinstem und größtem Tag ohne fehlende (max - min mit na.rm) */
        double lo = INFINITY, hi = -INFINITY;
        for (i = 0; i < n; i++) if (!isnan(day[i])) { if (day[i] < lo) lo = day[i]; if (day[i] > hi) hi = day[i]; }
        *ppy = ((double) m - 1) / ((hi - lo) / 365.25);
        return SL_OK;
    }
    sp = (day[n - 1] - day[0]) / 365.25;
    if (regel == 0) *ppy = ((double) m - 1) / sp;
    else if (regel == 1) *ppy = (double) m / sp;
    else *ppy = (double) m / (isnan(sp) ? sp : (sp > KAL_ABSTAND_MIN ? sp : KAL_ABSTAND_MIN));
    return SL_OK;
}

int sl_kal_fenster(sl_ctx *cx, int64_t n, const double *day, int modus, double breite, int64_t *lo)
{
    int64_t i, j = 0, b;
    if (n < 0 || (modus != 0 && modus != 1) || !(breite >= 1 || modus == 1) || isnan(breite))
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_fenster");
    if (modus == 0) {
        b = breite > 9e15 ? (int64_t) 9e15 : (int64_t) breite;
        for (i = 0; i < n; i++) lo[i] = i - b + 1 > 0 ? i - b + 2 : 1;
        return SL_OK;
    }
    if (!sortiert_(n, day)) return sl_fail(cx, SL_EARG, "%s", SORT_TEXT);
    for (i = 0; i < n; i++) {
        while (j < i && !(day[j] > day[i] - breite)) j++;
        lo[i] = j + 1;
    }
    return SL_OK;
}

/* Wochentag eines ganzen Tags: 0 Sonntag ... 6 Samstag (1970-01-01 war ein Donnerstag) */
static int wochentag_(int64_t z) { return (int) (((z % 7) + 11) % 7); }

int sl_kal_pfadtage(sl_ctx *cx, int64_t n, double start, int64_t nd, const double *daten, double *day)
{
    int64_t i, z = 0, z0 = 0, g;
    if (n < 0 || nd < 0 || (nd > 0 && !daten) || !ganz_(start, KAL_TAG_MAX, &z))
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_pfadtage");
    if (!daten || nd < 2) {
        /* ohne Kalender der Daten: Montag bis Freitag ab start */
        for (i = 0; i < n; i++) {
            while (wochentag_(z) == 0 || wochentag_(z) == 6) z++;
            day[i] = (double) z++;
        }
        return SL_OK;
    }
    for (i = 0; i < nd; i++) {
        int64_t a = 0, b = 0;
        if (!ganz_(daten[i], KAL_TAG_MAX, &a)) return sl_fail(cx, SL_EARG, "interner Fehler: kal_pfadtage: Tag nicht endlich");
        if (i && (!ganz_(daten[i - 1], KAL_TAG_MAX, &b) || a <= b))
            return sl_fail(cx, SL_EARG, "interner Fehler: kal_pfadtage: Tage nicht streng steigend");
    }
    /* erster Pfadtag: erster Tag ab start mit dem Wochentag des ersten Datentags; danach die Abstände der Daten der
     * Reihe nach, bei längeren Pfaden wieder von vorn */
    ganz_(daten[0], KAL_TAG_MAX, &z0);
    while (wochentag_(z) != wochentag_(z0)) z++;
    for (i = 0; i < n; i++) {
        SL_POLL(cx, i);
        if (i) {
            const int64_t j = (i - 1) % (nd - 1);
            int64_t a = 0, b = 0;
            ganz_(daten[j + 1], KAL_TAG_MAX, &a); ganz_(daten[j], KAL_TAG_MAX, &b);
            g = a - b;
            z += g;
        }
        day[i] = (double) z;
    }
    return SL_OK;
}

/* Zahl der tr[0 .. nt-1] (aufsteigend) mit tr < r bzw. tr <= r (bis = 1) */
static int64_t zahl_bis_(int64_t nt, const int64_t *tr, int64_t r, int bis)
{
    int64_t lo = 0, hi = nt, mid;
    while (lo < hi) {
        mid = lo + (hi - lo) / 2;
        if (tr[mid] < r || (bis && tr[mid] == r)) lo = mid + 1; else hi = mid;
    }
    return lo;
}

int sl_kal_termin(sl_ctx *cx, int64_t n, int64_t k, int64_t n_handel, const int *handel, int64_t m,
                  const int64_t *rows, int64_t lag, int64_t cap_eff, int64_t *eff)
{
    int64_t i, j, nt, c, r, s;
    int64_t *tr;
    if (n < 0 || k < 0 || m < 0 || lag < 0) return sl_fail(cx, SL_EARG, "interner Fehler: kal_termin");
    if (slc_pruef_prod(cx, "sl_kal_termin", "handel", n, k, &s) != SL_OK ||
        slc_pruef_len(cx, "sl_kal_termin", "handel", n_handel, handel != NULL ? s : 0) != SL_OK ||
        slc_pruef_prod(cx, "sl_kal_termin", "eff", m, k, &s) != SL_OK ||
        slc_pruef_cap(cx, "sl_kal_termin", "eff", cap_eff, s) != SL_OK)
        return cx->status;
    if (rows)
        for (i = 0; i < m; i++)
            if (rows[i] < 1 || rows[i] > n) return sl_fail(cx, SL_EARG, "interner Fehler: kal_termin Zeile");
    tr = (int64_t *) malloc(sizeof(int64_t) * (size_t) (n > 0 ? n : 1));
    if (!tr) return sl_fail(cx, SL_ENOMEM, "kal_termin: kein Speicher");
    for (j = 0; j < k; j++) {
        nt = 0;
        if (handel)
            for (i = 0; i < n; i++) if (handel[j * n + i]) tr[nt++] = i + 1;
        if (nt == 0)                                           /* ohne Handelstag: alle Zeilen */
            for (i = 0; i < n; i++) tr[nt++] = i + 1;
        for (i = 0; i < m; i++) {
            if ((((i) + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) { free(tr); return SL_EINTR; }
            r = rows ? rows[i] : i + 1;
            if (lag > 0) {
                const int64_t b = zahl_bis_(nt, tr, r, 1);
                eff[j * m + i] = lag <= nt - b ? tr[b + lag - 1] : n + 1;
            } else {
                c = zahl_bis_(nt, tr, r, 0) + 1;
                eff[j * m + i] = c <= nt ? tr[c - 1] : n + 1;
            }
        }
    }
    free(tr);
    return SL_OK;
}
typedef struct { double v; int64_t i; } tag_index_;

/* ── Datenaufbereitung (seit 1.7.0) ── */


int vgl_ti_(const void *a, const void *b)
{
    const tag_index_ *p = (const tag_index_ *) a, *q = (const tag_index_ *) b;
    if (p->v < q->v) return -1;
    if (p->v > q->v) return 1;
    return (p->i > q->i) - (p->i < q->i);
}

/* match(x, t) wie sl_kal_match, wenn x und t aufsteigend sind (ohne NaN): ein gemeinsamer Lauf statt Sortieren;
 * sonst sl_kal_match */
int match_(sl_ctx *cx, int64_t nx, const double *x, int64_t nt, const double *t, int64_t *pos)
{
    int64_t i, j = 0;
    if (!sortiert_(nx, x) || !sortiert_(nt, t)) return sl_kal_match(cx, nx, x, nt, t, pos);
    for (i = 0; i < nx; i++) {
        while (j < nt && t[j] < x[i]) j++;                     /* erste Stelle mit t[j] >= x[i] = erste Fundstelle */
        pos[i] = (j < nt && t[j] == x[i]) ? j + 1 : 0;
    }
    return SL_OK;
}

int sl_kal_raster(sl_ctx *cx, int64_t n, const double *day, int64_t k, int64_t n_X, const double *X, int64_t *G,
                  int64_t *zeile, int64_t cap_XG, double *XG, int64_t cap_tage, double *tage)
{
    int64_t i, j, t, z0, g, r, s;
    double *tmp = NULL;
    int st = SL_OK;
    if (n < 0 || k < 0 || !G || (n > 0 && !day)) return sl_fail(cx, SL_EARG, "interner Fehler: kal_raster");
    if (slc_pruef_prod(cx, "sl_kal_raster", "X", n, k, &s) != SL_OK ||
        slc_pruef_len(cx, "sl_kal_raster", "X", n_X, X != NULL ? s : 0) != SL_OK ||
        (XG == NULL && slc_pruef_len(cx, "sl_kal_raster", "XG", cap_XG, 0) != SL_OK) ||
        (tage == NULL && slc_pruef_len(cx, "sl_kal_raster", "tage", cap_tage, 0) != SL_OK))
        return cx->status;
    *G = 0;
    if (n == 0) return SL_OK;
    for (i = 0; i < n; i++)
        if (!isfinite(day[i]) || fabs(day[i]) > KAL_TAG_MAX) return sl_fail(cx, SL_EARG, "interner Fehler: kal_raster: Tage");
    z0 = (int64_t) floor(day[0]);
    for (i = 1; i < n; i++)
        if ((int64_t) floor(day[i]) <= (int64_t) floor(day[i - 1])) { *G = -1; return SL_OK; }
    g = (int64_t) floor(day[n - 1]) - z0 + 1;
    if (g > KAL_RASTER_MAX) { *G = -1; return SL_OK; }
    /* Platz der Ausgaben, sobald G feststeht (vor dem ersten Schreiben) */
    if ((XG != NULL && (slc_pruef_prod(cx, "sl_kal_raster", "XG", g, k, &s) != SL_OK ||
                        slc_pruef_cap(cx, "sl_kal_raster", "XG", cap_XG, s) != SL_OK)) ||
        (tage != NULL && slc_pruef_cap(cx, "sl_kal_raster", "tage", cap_tage, g) != SL_OK))
        return cx->status;
    *G = g;
    if (zeile) for (i = 0; i < n; i++) zeile[i] = (int64_t) floor(day[i]) - z0 + 1;
    if (tage) for (t = 0; t < g; t++) tage[t] = (double) (z0 + t);
    if (!XG) return SL_OK;
    if (k > 0 && !X) return sl_fail(cx, SL_EARG, "interner Fehler: kal_raster: X");
    tmp = (double *) malloc(sizeof(double) * (size_t) g);
    if (!tmp) return sl_fail(cx, SL_ENOMEM, "kal_raster: kein Speicher");
    for (j = 0; j < k && st == SL_OK; j++) {
        /* Zeilenwerte an ihre Rastertage, dazwischen fehlend; danach LOCF ohne Rückwärtsfüllen (Rolle stufe) */
        for (t = 0, r = 0; t < g; t++) {
            if (((t + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) { st = SL_EINTR; break; }
            if (r < n && (int64_t) floor(day[r]) - z0 == t) tmp[t] = X[j * n + r++];
            else tmp[t] = SLR_NA;
        }
        if (st == SL_OK) st = sl_kal_spalte(cx, g, tmp, SL_ROLLE_STUFE, SL_FUELL_LOCF_NA, XG + j * g, NULL);
    }
    free(tmp);
    return st;
}

int sl_kal_kalender(sl_ctx *cx, int art, int64_t nq, const int64_t *len, int64_t n_tage, const double *tage, double lo,
                    double hi, int64_t cap_out, double *out, int64_t *m)
{
    int64_t q, i, j, c = 0, tot = 0, nn, *pos = NULL, *off = NULL;
    double d;
    tag_index_ *w;
    *m = 0;
    if (art < 0 || art > 2 || nq < 1 || !(lo <= hi)) return sl_fail(cx, SL_EARG, "interner Fehler: kal_kalender");
    for (q = 0; q < nq; q++) { if (len[q] < 0) return sl_fail(cx, SL_EARG, "interner Fehler: kal_kalender"); tot += len[q]; }
    if (slc_pruef_len(cx, "sl_kal_kalender", "tage", n_tage, tot) != SL_OK ||
        (out == NULL && slc_pruef_len(cx, "sl_kal_kalender", "out", cap_out, 0) != SL_OK))
        return cx->status;
    if (art == 0) {                                            /* seq.int(0, hi - lo, 1) + lo */
        d = hi - lo;
        if (!(d < KAL_TAGE_MAX)) return sl_fail(cx, SL_ENOMEM, "kal_kalender: zu viele Tage");
        nn = (int64_t) (d + KAL_SEQ_FUZZ);
        if (!out) { *m = nn + 1; return SL_OK; }
        if (slc_pruef_cap(cx, "sl_kal_kalender", "out", cap_out, nn + 1) != SL_OK) return cx->status;
        for (i = 0; i <= nn; i++) out[i] = (double) i;
        if (nn > 0 && out[nn] > d) out[nn] = d;                /* wie seq.int: letzter Wert höchstens bis */
        for (i = 0; i <= nn; i++) out[i] = out[i] + lo;
        for (i = 0; i <= nn; i++) if (out[i] >= lo && out[i] <= hi) out[c++] = out[i];
        *m = c;
        return SL_OK;
    }
    if (!out) { *m = art == 1 ? tot : len[0]; return SL_OK; }
    if (slc_pruef_cap(cx, "sl_kal_kalender", "out", cap_out, art == 1 ? tot : len[0]) != SL_OK) return cx->status;
    if (art == 1) {                                            /* sort(unique(c(...))) */
        for (q = 0, j = 0; q < nq; q++) { if (!sortiert_(len[q], tage + j)) break; j += len[q]; }
        if (q == nq) {                                          /* Quellen aufsteigend: zusammenführen */
            double *a = (double *) malloc(sizeof(double) * (size_t) (2 * tot + 1)), *b, *e;
            int64_t na = 0, nb, ia, ib, o = 0;
            if (!a) return sl_fail(cx, SL_ENOMEM, "kal_kalender: kein Speicher");
            b = a + tot;
            for (q = 0, j = 0; q < nq; q++, j += len[q - 1]) {
                const double *t = tage + j;
                for (ia = 0, ib = 0, nb = 0; ia < na || ib < len[q]; ) {   /* gleiche Tage: der frühere bleibt */
                    double v;
                    if (ib >= len[q] || (ia < na && a[ia] <= t[ib])) {
                        v = a[ia];
                        if (ib < len[q] && t[ib] == a[ia]) ib++;
                        ia++;
                    } else v = t[ib++];
                    if (nb == 0 || !(b[nb - 1] == v)) b[nb++] = v;
                }
                e = a; a = b; b = e; na = nb;
            }
            for (ia = 0; ia < na; ia++) if (a[ia] >= lo && a[ia] <= hi) out[o++] = a[ia];
            free(a < b ? a : b);
            *m = o;
            return SL_OK;
        }
        w = (tag_index_ *) malloc(sizeof(tag_index_) * (size_t) (tot > 0 ? tot : 1));
        if (!w) return sl_fail(cx, SL_ENOMEM, "kal_kalender: kein Speicher");
        for (i = 0; i < tot; i++) { w[i].v = tage[i]; w[i].i = i; }
        qsort(w, (size_t) tot, sizeof(tag_index_), vgl_ti_);  /* gleiche Tage nach Stelle: der erste vorn */
        for (i = 0; i < tot; i++) {
            if (i > 0 && w[i].v == w[i - 1].v) continue;
            if (w[i].v >= lo && w[i].v <= hi) out[c++] = w[i].v;
        }
        free(w);
        *m = c;
        return SL_OK;
    }
    /* Reduce(function(a, b) a[a %in% b], ...): Tage der ersten Quelle, die in allen anderen stehen */
    pos = (int64_t *) malloc(sizeof(int64_t) * (size_t) (len[0] > 0 ? len[0] : 1));
    off = (int64_t *) malloc(sizeof(int64_t) * (size_t) nq);
    if (!pos || !off) { free(pos); free(off); return sl_fail(cx, SL_ENOMEM, "kal_kalender: kein Speicher"); }
    for (q = 0, j = 0; q < nq; q++) { off[q] = j; j += len[q]; }
    for (i = 0; i < len[0]; i++) pos[i] = 1;
    for (q = 1; q < nq; q++) {
        int64_t *hit = (int64_t *) malloc(sizeof(int64_t) * (size_t) (len[0] > 0 ? len[0] : 1));
        int st;
        if (!hit) { free(pos); free(off); return sl_fail(cx, SL_ENOMEM, "kal_kalender: kein Speicher"); }
        st = match_(cx, len[0], tage, len[q], tage + off[q], hit);
        if (st != SL_OK) { free(hit); free(pos); free(off); return st; }
        for (i = 0; i < len[0]; i++) if (hit[i] == 0) pos[i] = 0;
        free(hit);
    }
    for (i = 0; i < len[0]; i++) if (pos[i] && tage[i] >= lo && tage[i] <= hi) out[c++] = tage[i];
    free(pos); free(off);
    *m = c;
    return SL_OK;
}
