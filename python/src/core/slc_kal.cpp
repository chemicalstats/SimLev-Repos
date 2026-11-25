/* core/slc_kal.cpp – Kalender-, Füll- und Haltebausteine (SimLev core, seit 1.6.7; Schnittstelle slc_kal.h)
 * Verfahren:  Kalender über sl_r_civil_from_days/sl_r_days_from_civil (slc_rbase.cpp, Hinnant), ganze Tage über
 *             floor; Suche wie findInterval (Zahl der Werte <= x, binär); Füllen wie .fill_na bis 1.6.6 (LOCF als
 *             Auswahl der Werte, linear über sl_r_approx mit den Positionen als Stützstellen, Stineman über
 *             sl_stineman); Werte werden nur kopiert oder von diesen Kernen gerechnet, daher bitgleich zu den
 *             Sprachfassungen bis 1.6.6.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz; Meldungstexte von R base nur dort,
 *             wo R sie bis 1.6.6 an derselben Stelle gab: findInterval, approx).
 * Prüfung:    tests/werkzeuge/gleichlauf/kal_fuzz.R, handel_fuzz.R (Ausführungszeilen) und aufb_fuzz.R
 *             (Datenaufbereitung) gegen R 1.6.6, mom_fuzz.R, cal_fuzz.R, folge_fuzz.R (Monate wie seq.Date), Katalog.
 */
#include "slc_kal.h"
#include "slc_internal.h"
#include "slc_rbase.h"
#include "slc_rbase2.h"
#include "slc_linalg.h"

#include <limits.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto KAL_TAG_MAX = 1e15;
static constexpr auto KAL_SCHRITT_MAX = 1000000000000LL;
static constexpr auto KAL_MONATE_MAX = 1e13;
static constexpr auto KAL_ABSTAND_MIN = 1e-9;
static constexpr auto KAL_TAGE_MAX = 4e9;
static constexpr auto KAL_ABSTAND_JAHR = 300;
static constexpr auto KAL_ABSTAND_MONAT = 25;
static constexpr auto KAL_ABSTAND_QUARTAL = 80;
static constexpr auto KAL_RASTER_MAX = 1000000;


static const char *const SORT_TEXT = "'vec' must be sorted non-decreasingly and not contain NAs";

/* ganzer Tag; 0 = nicht endlich oder außerhalb von |Tag| <= lim */
static int ganz_(double d, double lim, int64_t *z)
{
    if (!isfinite(d) || fabs(d) > lim) return 0;
    *z = (int64_t) floor(d);
    return 1;
}

static int64_t schluessel_(int64_t z, int unit)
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
        if (!ganz_(day[i], 1e15, &z)) return sl_fail(cx, SL_EARG, "interner Fehler: kal_key: Tag nicht endlich");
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
        if (!ganz_(day[i], 1e15, &z)) return sl_fail(cx, SL_EARG, "interner Fehler: kal_ym: Tag nicht endlich");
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
    if (n > 0 && b == 0) { ganz_(day[0], 1e15, &z); kb = schluessel_(z, unit); }
    for (i = 0; i + 1 < n; i++) {
        SL_POLL(cx, i);
        a = b; ka = kb;
        b = klasse_(day[i + 1]);
        if (b == 0) { ganz_(day[i + 1], 1e15, &z); kb = schluessel_(z, unit); }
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
        if (!ganz_(day[i], 1e15, &z)) { out[i] = SLR_NA; continue; }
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

static int sortiert_(int64_t n, const double *t)
{
    int64_t i;
    for (i = 0; i < n; i++) {
        if (isnan(t[i])) return 0;
        if (i > 0 && t[i] < t[i - 1]) return 0;
    }
    return 1;
}

int sl_kal_anniv_ends(sl_ctx *cx, int64_t n, const double *day, int step, int64_t *idx, int64_t *m, int64_t *n_zus)
{
    int64_t y0, y1, z0, z1, nm, last, j, p, c = 0, zus = 0;
    int m0, m1, md;
    double t;
    *m = 0;
    if (n_zus) *n_zus = 0;
    if (n < 0 || step < 1) return sl_fail(cx, SL_EARG, "interner Fehler: kal_anniv_ends");
    if (n == 0) return SL_OK;
    if (!ganz_(day[0], 1e15, &z0) || !ganz_(day[n - 1], 1e15, &z1))
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_anniv_ends: Tag nicht endlich");
    if (!sortiert_(n, day)) return sl_fail(cx, SL_EARG, "%s", SORT_TEXT);
    sl_r_civil_from_days(z0, &y0, &m0, &md);
    sl_r_civil_from_days(z1, &y1, &m1, &md);
    nm = (y1 - y0) * 12 + m1 - m0;
    last = sl_r_fdiv(nm, step) * step;
    p = 0;
    for (j = 0; j <= last; j += step) {
        SL_POLL(cx, j);
        t = (double) sl_kal_monat(z0, j);
        if (!(t <= day[n - 1])) continue;
        p = bis_ab_(n, day, t, p);                              /* Ziele steigen */
        if (c == 0 || idx[c - 1] != p) idx[c++] = p;           /* unique = ohne Wiederholung */
        else zus++;
    }
    *m = c;
    if (n_zus) *n_zus = zus;
    return SL_OK;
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

int sl_kal_hold(sl_ctx *cx, int64_t n, int64_t nr, const double *rows, int64_t mr, int64_t nc, const double *M,
                double *out)
{
    int64_t i, c, k;
    if (n < 0 || nr < 0 || mr < 0 || nc < 0) return sl_fail(cx, SL_EARG, "interner Fehler: kal_hold");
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
        if (nok > INT_MAX || n > INT_MAX) return sl_fail(cx, SL_EARG, "interner Fehler: kal_spalte: zu lang");
        ng = last - first + 1;
        xs = (double *) calloc((size_t) (2 * nok + 2 * ng), sizeof(double));
        if (!xs) return sl_fail(cx, SL_ENOMEM, "kal_spalte: kein Speicher");
        ys = xs + nok; xo = ys + nok; yo = xo + ng;
        for (i = first, j = 0; i <= last; i++) if (!isnan(x[i])) { xs[j] = (double) (i + 1); ys[j] = x[i]; j++; }
        if (fuell == SL_FUELL_LINEAR || fuell == SL_FUELL_LINEAR_NA) {
            for (i = 0; i < ng; i++) xo[i] = (double) (first + i + 1);         /* first:last */
            sl_r_approx(nok, xs, ys, ng, xo, 1, SLR_NA, SLR_NA, 0.0, yo);
            for (i = 0; i < ng; i++) wert[first + i] = yo[i];
        } else {
            for (i = first, j = 0; i <= last; i++) if (isnan(x[i])) xo[j++] = (double) (i + 1);   /* innere Lücken */
            st = sl_stineman(cx, (int) nok, xs, ys, (int) j, xo, yo);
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

int sl_kal_ppy(sl_ctx *cx, int64_t n, const double *day, const int *zaehlt, int regel, double *ppy)
{
    int64_t i, m = 0;
    double sp;
    if (n < 0 || regel < 0 || regel > 3) return sl_fail(cx, SL_EARG, "interner Fehler: kal_ppy");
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

int sl_kal_termin(sl_ctx *cx, int64_t n, int64_t k, const int *handel, int64_t m, const int64_t *rows, int64_t lag,
                  int64_t *eff)
{
    int64_t i, j, nt, c, r;
    int64_t *tr;
    if (n < 0 || k < 0 || m < 0 || lag < 0) return sl_fail(cx, SL_EARG, "interner Fehler: kal_termin");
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
            SL_POLL(cx, i);
            r = rows ? rows[i] : i + 1;
            c = lag > 0 ? zahl_bis_(nt, tr, r, 1) + lag : zahl_bis_(nt, tr, r, 0) + 1;
            eff[j * m + i] = c <= nt ? tr[c - 1] : n + 1;
        }
    }
    free(tr);
    return SL_OK;
}

/* ── Datenaufbereitung (seit 1.6.7) ── */

typedef struct { double v; int64_t i; } tag_index_;

static int vgl_ti_(const void *a, const void *b)
{
    const tag_index_ *p = (const tag_index_ *) a, *q = (const tag_index_ *) b;
    if (p->v < q->v) return -1;
    if (p->v > q->v) return 1;
    return (p->i > q->i) - (p->i < q->i);
}

/* match(x, t) wie sl_kal_match, wenn x und t aufsteigend sind (ohne NaN): ein gemeinsamer Lauf statt Sortieren;
 * sonst sl_kal_match */
static int match_(sl_ctx *cx, int64_t nx, const double *x, int64_t nt, const double *t, int64_t *pos)
{
    int64_t i, j = 0;
    if (!sortiert_(nx, x) || !sortiert_(nt, t)) return sl_kal_match(cx, nx, x, nt, t, pos);
    for (i = 0; i < nx; i++) {
        while (j < nt && t[j] < x[i]) j++;                     /* erste Stelle mit t[j] >= x[i] = erste Fundstelle */
        pos[i] = (j < nt && t[j] == x[i]) ? j + 1 : 0;
    }
    return SL_OK;
}

int sl_kal_raster(sl_ctx *cx, int64_t n, const double *day, int64_t k, const double *X, int64_t *G, int64_t *zeile,
                  double *XG, double *tage)
{
    int64_t i, j, t, z0, g, r;
    double *tmp = NULL;
    int st = SL_OK;
    if (n < 0 || k < 0 || !G || (n > 0 && !day)) return sl_fail(cx, SL_EARG, "interner Fehler: kal_raster");
    *G = 0;
    if (n == 0) return SL_OK;
    for (i = 0; i < n; i++)
        if (!isfinite(day[i]) || fabs(day[i]) > KAL_TAG_MAX) return sl_fail(cx, SL_EARG, "interner Fehler: kal_raster: Tage");
    z0 = (int64_t) floor(day[0]);
    for (i = 1; i < n; i++)
        if ((int64_t) floor(day[i]) <= (int64_t) floor(day[i - 1])) { *G = -1; return SL_OK; }
    g = (int64_t) floor(day[n - 1]) - z0 + 1;
    if (g > KAL_RASTER_MAX) { *G = -1; return SL_OK; }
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

int sl_kal_kalender(sl_ctx *cx, int art, int64_t nq, const int64_t *len, const double *tage, double lo, double hi,
                    double *out, int64_t *m)
{
    int64_t q, i, j, c = 0, tot = 0, nn, *pos = NULL, *off = NULL;
    double d;
    tag_index_ *w;
    *m = 0;
    if (art < 0 || art > 2 || nq < 1 || !(lo <= hi)) return sl_fail(cx, SL_EARG, "interner Fehler: kal_kalender");
    for (q = 0; q < nq; q++) { if (len[q] < 0) return sl_fail(cx, SL_EARG, "interner Fehler: kal_kalender"); tot += len[q]; }
    if (art == 0) {                                            /* seq.int(0, hi - lo, 1) + lo */
        d = hi - lo;
        if (!(d < KAL_TAGE_MAX)) return sl_fail(cx, SL_ENOMEM, "kal_kalender: zu viele Tage");
        nn = (int64_t) (d + 1e-10);
        if (!out) { *m = nn + 1; return SL_OK; }
        for (i = 0; i <= nn; i++) out[i] = (double) i;
        if (nn > 0 && out[nn] > d) out[nn] = d;                /* wie seq.int: letzter Wert höchstens bis */
        for (i = 0; i <= nn; i++) out[i] = out[i] + lo;
        for (i = 0; i <= nn; i++) if (out[i] >= lo && out[i] <= hi) out[c++] = out[i];
        *m = c;
        return SL_OK;
    }
    if (!out) { *m = art == 1 ? tot : len[0]; return SL_OK; }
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

/* Spaltenschritt per Datum (regel 1 von sl_kal_align_col, seit 1.6.7): Werte der Quelle an ihren eigenen Tagen; ein Tag
 * ohne eigenen Wert erhält bei LOCF den letzten Wert der Quelle mit Tag <= Tag (auch vor dem Fensteranfang), bei linear
 * den Wert auf der Geraden zwischen dem letzten und dem nächsten Wert der Quelle über das Datum; nie vor dem ersten und
 * nie nach dem letzten Wert der Spalte (Laufzeit je Spalte, dazu [leben_von, leben_bis]); max_gap über die Abstände der
 * Quellwerte. fdates aufsteigend. */
static int align_datum_(sl_ctx *cx, int64_t n, const double *dates, int64_t nf, const double *fdates,
                        const double *fvals, int fuell, double leben_von, double leben_bis, double max_gap,
                        const int64_t *mi, double *out, int *filled, int64_t *n_long)
{
    int64_t i, no = 0, p, q, lo, hi, mid, zuletzt = -1;
    int64_t *ob = (int64_t *) malloc(sizeof(int64_t) * (size_t) (nf > 0 ? nf : 1));
    if (!ob) return sl_fail(cx, SL_ENOMEM, "kal_align_col: kein Speicher");
    for (i = 0; i < nf; i++) if (!isnan(fvals[i]) && !isnan(fdates[i])) ob[no++] = i;
    const double von = no ? (fdates[ob[0]] > leben_von ? fdates[ob[0]] : leben_von) : 0.0;
    const double bis = no ? (fdates[ob[no - 1]] < leben_bis ? fdates[ob[no - 1]] : leben_bis) : 0.0;
    for (i = 0; i < n; i++) {
        SL_POLL(cx, i);
        filled[i] = 0;
        if (mi[i] > 0 && !isnan(fvals[mi[i] - 1])) { out[i] = fvals[mi[i] - 1]; continue; }
        out[i] = SLR_NA;
        if (fuell == SL_FUELL_KEINE || !no || isnan(dates[i]) || !(dates[i] >= von && dates[i] <= bis)) continue;
        /* p = letzter Quellwert mit Tag <= Tag, q = nächster mit Tag >= Tag */
        lo = 0; hi = no;
        while (lo < hi) { mid = lo + (hi - lo) / 2; if (fdates[ob[mid]] <= dates[i]) lo = mid + 1; else hi = mid; }
        p = lo - 1;
        if (p < 0) continue;
        q = p + 1 < no ? p + 1 : -1;
        if (fdates[ob[p]] == dates[i]) q = p;
        if (q >= 0 && q != p && isfinite(max_gap) && fdates[ob[q]] - fdates[ob[p]] > max_gap) {
            if (zuletzt != p) { (*n_long)++; zuletzt = p; }
            continue;
        }
        if (fuell == SL_FUELL_LOCF_NA || q == p) out[i] = fvals[ob[p]];
        else if (q >= 0) {
            const double x0 = fdates[ob[p]], x1 = fdates[ob[q]], y0 = fvals[ob[p]], y1 = fvals[ob[q]];
            out[i] = y0 + (y1 - y0) * ((dates[i] - x0) / (x1 - x0));
        }
        filled[i] = !isnan(out[i]);
    }
    free(ob);
    return SL_OK;
}

int sl_kal_align_col(sl_ctx *cx, int64_t n, const double *dates, int64_t nf, const double *fdates, const double *fvals,
                     int rolle, int fuell, double leben_von, double leben_bis, double max_gap, int regel, double *out,
                     int *filled, int64_t *n_long)
{
    int64_t i, j, nobs = 0, last = -1, *mi;
    double *v;
    int st;
    *n_long = 0;
    if (n < 0 || nf < 0 || (fuell != SL_FUELL_KEINE && fuell != SL_FUELL_LOCF_NA && fuell != SL_FUELL_LINEAR_NA) ||
        (regel != 0 && regel != 1))
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_align_col");
    if (regel == 1 && !sortiert_(nf, fdates)) regel = 0;      /* Quelle nicht aufsteigend: Zeilenweg */
    mi = (int64_t *) malloc(sizeof(int64_t) * (size_t) (n > 0 ? n : 1));
    v = (double *) malloc(sizeof(double) * (size_t) (n > 0 ? n : 1));
    if (!mi || !v) { free(mi); free(v); return sl_fail(cx, SL_ENOMEM, "kal_align_col: kein Speicher"); }
    st = match_(cx, n, dates, nf, fdates, mi);                 /* match(dates, Daten der Quelle) */
    if (st != SL_OK) { free(mi); free(v); return st; }
    if (regel == 1) {
        st = align_datum_(cx, n, dates, nf, fdates, fvals, fuell, leben_von, leben_bis, max_gap, mi, out, filled, n_long);
        free(mi); free(v);
        return st;
    }
    for (i = 0; i < n; i++) { v[i] = mi[i] > 0 ? fvals[mi[i] - 1] : SLR_NA; nobs += !isnan(v[i]); }
    if (fuell != SL_FUELL_KEINE && nobs > 0) {
        st = sl_kal_spalte(cx, n, v, rolle, fuell, out, NULL);
        if (st != SL_OK) { free(mi); free(v); return st; }
        for (i = 0; i < n; i++) if (!(dates[i] >= leben_von && dates[i] <= leben_bis)) out[i] = SLR_NA;
        if (isfinite(max_gap))                                  /* lange Lücken bleiben NA */
            for (i = 0; i < n; i++) {
                if (isnan(v[i])) continue;
                if (last >= 0 && dates[i] - dates[last] > max_gap && i - last > 1) {
                    for (j = last + 1; j < i; j++) out[j] = SLR_NA;
                    (*n_long)++;
                }
                last = i;
            }
    } else if (out != v) {
        memcpy(out, v, sizeof(double) * (size_t) n);
    }
    for (i = 0; i < n; i++) filled[i] = isnan(v[i]) && !isnan(out[i]);
    free(mi); free(v);
    return SL_OK;
}

/* Bezugszeilen (0-basiert, -1 = keine) für Vorperiode (vor1) und Vorjahr (vorp): bei p 1, 4, 12 per Kalenderschlüssel
 * (erste Zeile mit Schlüssel - 1 bzw. - p), sonst Vorperiode = Vorzeile und seit 1.6.7 Vorjahr per Datum: letzte Zeile
 * mit Tag <= Tag - 12 Monate (sl_kal_monat; bis 1.6.6 die Zeile i - p) */
static int bezug_(sl_ctx *cx, int64_t k, const double *md, int64_t p, int64_t *vor1, int64_t *vorp)
{
    int64_t i, lo, hi, mid, z, ky, *key;
    int unit = p == 1 ? SL_KAL_JAHR : p == 4 ? SL_KAL_QUARTAL : p == 12 ? SL_KAL_MONAT : SL_KAL_TAG, r;
    tag_index_ *w;
    if (unit == SL_KAL_TAG) {
        for (i = 0; i < k; i++) {
            double t;
            vor1[i] = i - 1;
            if (!ganz_(md[i], 1e15, &z)) return sl_fail(cx, SL_EARG, "interner Fehler: kal_macro: Tag");
            t = (double) sl_kal_monat(z, -12);
            lo = 0; hi = k;                                    /* md aufsteigend */
            while (lo < hi) { mid = lo + (hi - lo) / 2; if (md[mid] <= t) lo = mid + 1; else hi = mid; }
            vorp[i] = lo - 1;
        }
        return SL_OK;
    }
    key = (int64_t *) malloc(sizeof(int64_t) * (size_t) (k > 0 ? k : 1));
    w = (tag_index_ *) malloc(sizeof(tag_index_) * (size_t) (k > 0 ? k : 1));
    if (!key || !w) { free(key); free(w); return sl_fail(cx, SL_ENOMEM, "kal_macro: kein Speicher"); }
    for (i = 0; i < k; i++) {
        if (!ganz_(md[i], 1e15, &z)) { free(key); free(w); return sl_fail(cx, SL_EARG, "interner Fehler: kal_macro: Tag"); }
        key[i] = schluessel_(z, unit);
        w[i].v = (double) key[i]; w[i].i = i;
    }
    qsort(w, (size_t) k, sizeof(tag_index_), vgl_ti_);
    for (r = 0; r < 2; r++)                                    /* match(key - 1, key) bzw. match(key - p, key) */
        for (i = 0; i < k; i++) {
            ky = key[i] - (r == 0 ? 1 : p);
            lo = 0; hi = k;
            while (lo < hi) { mid = lo + (hi - lo) / 2; if (w[mid].v < (double) ky) lo = mid + 1; else hi = mid; }
            (r == 0 ? vor1 : vorp)[i] = (lo < k && w[lo].v == (double) ky) ? w[lo].i : -1;
        }
    free(key); free(w);
    return SL_OK;
}

int sl_kal_macro(sl_ctx *cx, int64_t k, const double *md, const double *v, int64_t periods, int transform,
                 const double *avail, double lag, int lag_unit, int64_t n, const double *dates, double *out,
                 int64_t *zeile, double *trans, int64_t *periods_out)
{
    int64_t i, j, *vor1 = NULL, *vorp = NULL, *o = NULL, *pos = NULL, no;
    double *w = NULL, *tr = NULL, *av = NULL, *as = NULL, *df = NULL, sp, s, q;
    int dec = 0, st = SL_OK;
    if (k < 1 || n < 0 || periods < 0 || transform < 0 || transform > 4 || (periods == 0 && k < 2) ||
        (lag_unit != SL_KAL_TAG && lag_unit != SL_KAL_MONAT) || !isfinite(lag))
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_macro");
    w = (double *) malloc(sizeof(double) * (size_t) (5 * k + 1));
    vor1 = (int64_t *) malloc(sizeof(int64_t) * (size_t) (3 * k + 1));
    pos = (int64_t *) malloc(sizeof(int64_t) * (size_t) (n > 0 ? n : 1));
    if (!w || !vor1 || !pos) { st = sl_fail(cx, SL_ENOMEM, "kal_macro: kein Speicher"); goto ende; }
    tr = w + k; av = tr + k; as = av + k; df = as + k;
    vorp = vor1 + k; o = vorp + k;
    st = sl_kal_spalte(cx, k, v, SL_ROLLE_STUFE, SL_FUELL_KEINE, w, NULL);       /* Werte der Stufenreihe */
    if (st != SL_OK) goto ende;
    if (periods == 0) {                                        /* median(diff(md)) für die Schwellen */
        for (i = 0; i + 1 < k; i++) df[i] = md[i + 1] - md[i];
        if (sl_r_median(k - 1, df, 0, 0, &sp) == SL_ENOMEM) { st = sl_fail(cx, SL_ENOMEM, "kal_macro: kein Speicher"); goto ende; }
        periods = sp >= KAL_ABSTAND_JAHR ? 1 : sp >= KAL_ABSTAND_QUARTAL ? 4 : sp >= KAL_ABSTAND_MONAT ? 12 : sp >= 6 ? 52 : 252;
    }
    *periods_out = periods;
    st = bezug_(cx, k, md, periods, vor1, vorp);
    if (st != SL_OK) goto ende;
    for (i = 0; i < k; i++) {
        if (transform == 0) { tr[i] = w[i]; continue; }
        j = (transform == 1 || transform == 4) ? vorp[i] : vor1[i];
        s = j >= 0 ? w[j] : SLR_NA;
        if (transform == 1 || transform == 2) {
            q = w[i] / s;
            tr[i] = 100 * (q - 1);
        } else {
            tr[i] = w[i] - s;
        }
    }
    if (trans) memcpy(trans, tr, sizeof(double) * (size_t) k);
    if (avail) memcpy(av, avail, sizeof(double) * (size_t) k);
    else if (lag_unit == SL_KAL_TAG || lag == 0) for (i = 0; i < k; i++) av[i] = md[i] + (lag_unit == SL_KAL_TAG ? lag : 0.0);
    else { st = sl_kal_add_months(cx, k, md, 1, &lag, k, av); if (st != SL_OK) goto ende; }
    if (sl_r_order(k, 1, av, &dec, 1, o, &no) != SL_OK) { st = sl_fail(cx, SL_ENOMEM, "kal_macro: kein Speicher"); goto ende; }
    for (i = 0; i < k; i++) as[i] = av[o[i] - 1];
    st = sl_kal_asof(cx, k, as, n, dates, 0, pos);              /* findInterval(dates, avail) */
    if (st != SL_OK) goto ende;
    for (i = 0; i < n; i++) {
        j = pos[i] > 0 ? o[pos[i] - 1] - 1 : -1;
        out[i] = j >= 0 ? tr[j] : SLR_NA;
        if (zeile) zeile[i] = pos[i] > 0 ? j + 1 : pos[i] < 0 ? -1 : 0;
    }
ende:
    free(w); free(vor1); free(pos);
    return st;
}

/* Lücken der ersten Reihe: gefüllte Zeile in einem Lauf (Zeile mit echtem Wert und die gefüllten danach) mit mehr als
 * 4 gefüllten Zeilen, in dem an einer gefüllten Zeile eine andere Quelle einen echten Wert hat */
static void luecke_(int64_t n, int64_t nc, const int *fehlt, const int *Fl, int *gap, int64_t col = 0)
{
    int64_t t, j, a = 0, b, sum;
    int mx;
    const int *F = Fl + col * n;
    while (a < n) {
        b = a + 1;
        while (b < n && F[b]) b++;                             /* Lauf a .. b-1: run = cumsum(!Fl[, col]) */
        sum = 0; mx = 0;
        for (t = a; t < b; t++) {
            if (!F[t]) continue;
            sum++;
            for (j = 0; j < nc && !mx; j++) if (j != col && !fehlt[j * n + t] && !Fl[j * n + t]) mx = 1;
        }
        for (t = a; t < b; t++) gap[t] = F[t] && mx && sum > 4;
        a = b;
    }
}

int sl_kal_splice(sl_ctx *cx, int64_t n, int64_t nc, const double *V, const int *Fl, double *lv, int *src, int64_t *a)
{
    int64_t t, j, c;
    double *W = NULL, *p = NULL, *r = NULL, x;
    int *fehlt = NULL, *gap = NULL, *pick = NULL, *gj = NULL, st = SL_OK;
    *a = 0;
    if (n < 0 || nc < 1) return sl_fail(cx, SL_EARG, "interner Fehler: kal_splice");
    W = (double *) malloc(sizeof(double) * (size_t) (n * nc + 2 * n + 1));
    fehlt = (int *) malloc(sizeof(int) * (size_t) (2 * n * nc + 2 * n + 1));
    if (!W || !fehlt) { st = sl_fail(cx, SL_ENOMEM, "kal_splice: kein Speicher"); goto ende; }
    p = W + n * nc; r = p + n; gap = fehlt + n * nc; pick = gap + n;
    gj = pick + n;                                             /* Lücken der übrigen Quellen (seit 1.6.7) */
    for (j = 0; j < nc; j++) {                                 /* Kursspalten lesen */
        st = sl_kal_spalte(cx, n, V + j * n, SL_ROLLE_KURS, SL_FUELL_KEINE, W + j * n, fehlt + j * n);
        if (st != SL_OK) goto ende;
    }
    for (t = 0; t < n; t++) gap[t] = 0;
    for (t = 0; t < n * nc; t++) gj[t] = 0;
    if (Fl) {
        luecke_(n, nc, fehlt, Fl, gap);
        /* seit 1.6.7 dieselbe Lückenregel für alle Quellen: keine Rendite einer Quelle in oder aus ihrer Lücke */
        for (j = 1; j < nc; j++) luecke_(n, nc, fehlt, Fl, gj + j * n, j);
    }
    for (t = 0; t < n; t++) {
        if ((t & 0xFFFF) == 0 && sl_interrupted(cx)) { st = SL_EINTR; goto ende; }
        p[t] = gap[t] ? SLR_NA : W[t];
        pick[t] = 0; r[t] = SLR_NA;
        if (t == 0) continue;
        for (j = 0; j < nc; j++) {                             /* erste Quelle mit endlicher Rendite */
            if (j == 0 && gap[t]) continue;
            if (j > 0 && (gj[j * n + t] || gj[j * n + t - 1])) continue;
            x = W[j * n + t] / W[j * n + t - 1] - 1;
            if (isfinite(x)) { pick[t] = (int) (j + 1); r[t] = x; break; }
        }
    }
    for (t = 0; t < n && *a == 0; t++) if (!isnan(p[t])) *a = t + 1;
    for (t = 0; t < n; t++) lv[t] = SLR_NA;
    if (*a > 0) {
        c = *a - 1;
        lv[c] = p[c];
        for (t = c + 1; t < n; t++)
            lv[t] = !isnan(p[t]) ? p[t] : !isnan(r[t]) ? lv[t - 1] * (1 + r[t]) : lv[t - 1];
        for (t = c; t >= 1; t--) {                             /* rückwärts, solange Renditen vorliegen */
            if (isnan(r[t])) break;
            lv[t - 1] = lv[t] / (1 + r[t]);
        }
    }
    for (t = 0; t < n; t++) src[t] = isnan(lv[t]) ? 0 : !isnan(p[t]) ? 1 : pick[t];
ende:
    free(W); free(fehlt);
    return st;
}

int sl_kal_umrechnen(sl_ctx *cx, int64_t n, const double *x, const double *f, int modus, double fb, double *out)
{
    int64_t i;
    double q;
    if (n < 0 || modus < 0 || modus > 2) return sl_fail(cx, SL_EARG, "interner Fehler: kal_umrechnen");
    for (i = 0; i < n; i++) {
        SL_POLL(cx, i);
        if (modus == 1) { out[i] = x[i] * f[i]; continue; }
        q = x[i] / f[i];
        out[i] = modus == 0 ? q : (q * fb);
    }
    return SL_OK;
}
