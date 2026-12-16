/* core/slc_kon_kal.cpp – Datenaufbereitung: Spaltenschritt von series_align, series_align_macro, series_splice und Umrechnen (SimLev core, seit 1.7.0; Schnittstelle slc_kon_kal.h)
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz; Meldungstexte von R base nur dort,
 *             wo R sie bis 1.6.6 an derselben Stelle gab: findInterval, approx).
 * Prüfung:    tests/werkzeuge/gleichlauf/kal_fuzz.R, handel_fuzz.R (Ausführungszeilen) und aufb_fuzz.R
 *             (Datenaufbereitung) gegen R 1.6.6, mom_fuzz.R, cal_fuzz.R, folge_fuzz.R (Monate wie seq.Date), Katalog.
 *
 * Inhalt:     sl_kal_align_col, sl_kal_macro, sl_kal_splice, sl_kal_umrechnen.
 */
#include "slc_kon_kal.h"
#include "slc_gka_kal.h"
#include "slc_gkx_internal.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"

#include <limits.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

static constexpr auto KAL_ABSTAND_JAHR = 300;
static constexpr auto KAL_ABSTAND_MONAT = 25;
static constexpr auto KAL_ABSTAND_QUARTAL = 80;
typedef struct { double v; int64_t i; } wert_index_;
typedef struct { double v; int64_t i; } tag_index_;

/* Spaltenschritt per Datum (regel 1 von sl_kal_align_col, seit 1.7.0): Werte der Quelle an ihren eigenen Tagen; ein Tag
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
        if ((((i) + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) { free(ob); return SL_EINTR; }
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

int sl_kal_align_col(sl_ctx *cx, int64_t n, const double *dates, int64_t nf, const double *fdates, int64_t n_fvals,
                     const double *fvals, int rolle, int fuell, double leben_von, double leben_bis, double max_gap,
                     int regel, double *out, int *filled, int64_t *n_long)
{
    int64_t i, j, nobs = 0, last = -1, *mi;
    double *v;
    int st;
    *n_long = 0;
    if (n < 0 || nf < 0 || (fuell != SL_FUELL_KEINE && fuell != SL_FUELL_LOCF_NA && fuell != SL_FUELL_LINEAR_NA) ||
        (regel != 0 && regel != 1))
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_align_col");
    if (slc_pruef_len(cx, "sl_kal_align_col", "fvals", n_fvals, nf) != SL_OK) return cx->status;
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
 * (erste Zeile mit Schlüssel - 1 bzw. - p), sonst Vorperiode = Vorzeile und seit 1.7.0 Vorjahr per Datum: letzte Zeile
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
            if (!ganz_(md[i], KAL_TAG_MAX, &z)) return sl_fail(cx, SL_EARG, "interner Fehler: kal_macro: Tag");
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
        if (!ganz_(md[i], KAL_TAG_MAX, &z)) {
            free(key); free(w);
            return sl_fail(cx, SL_EARG, "interner Fehler: kal_macro: Tag");
        }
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

int sl_kal_macro(sl_ctx *cx, int64_t k, const double *md, int64_t n_v, const double *v, int64_t periods, int transform,
                 int64_t n_avail, const double *avail, double lag, int lag_unit, int64_t n, const double *dates,
                 double *out, int64_t *zeile, double *trans, int64_t *periods_out)
{
    int64_t i, j, *vor1 = NULL, *vorp = NULL, *o = NULL, *pos = NULL, no;
    double *w = NULL, *tr = NULL, *av = NULL, *as = NULL, *df = NULL, sp, s, q;
    int dec = 0, st = SL_OK;
    if (k < 1 || n < 0 || periods < 0 || transform < 0 || transform > 4 || (periods == 0 && k < 2) ||
        (lag_unit != SL_KAL_TAG && lag_unit != SL_KAL_MONAT) || !isfinite(lag))
        return sl_fail(cx, SL_EARG, "interner Fehler: kal_macro");
    if (slc_pruef_len(cx, "sl_kal_macro", "v", n_v, k) != SL_OK ||
        slc_pruef_len(cx, "sl_kal_macro", "avail", n_avail, avail != NULL ? k : 0) != SL_OK)
        return cx->status;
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
    if (slc_r_order(k, 1, av, &dec, 1, o, &no) != SL_OK) { st = sl_fail(cx, SL_ENOMEM, "kal_macro: kein Speicher"); goto ende; }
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

int sl_kal_splice(sl_ctx *cx, int64_t n, int64_t nc, int64_t n_V, const double *V, int64_t n_Fl, const int *Fl,
                  double *lv, int *src, int64_t *a)
{
    int64_t t, j, c, s;
    double *W = NULL, *p = NULL, *r = NULL, x;
    int *fehlt = NULL, *gap = NULL, *pick = NULL, *gj = NULL, st = SL_OK;
    *a = 0;
    if (n < 0 || nc < 1) return sl_fail(cx, SL_EARG, "interner Fehler: kal_splice");
    /* Nummer der Quelle (bis nc) im int-Feld src */
    if (slc_pruef_bereich(cx, "sl_kal_splice", "nc", (double) nc, nc <= INT_MAX, "[1, 2147483647]") != SL_OK)
        return cx->status;
    if (slc_pruef_prod(cx, "sl_kal_splice", "V", n, nc, &s) != SL_OK ||
        slc_pruef_len(cx, "sl_kal_splice", "V", n_V, s) != SL_OK ||
        slc_pruef_len(cx, "sl_kal_splice", "Fl", n_Fl, Fl != NULL ? s : 0) != SL_OK)
        return cx->status;
    W = (double *) malloc(sizeof(double) * (size_t) (n * nc + 2 * n + 1));
    fehlt = (int *) malloc(sizeof(int) * (size_t) (2 * n * nc + 2 * n + 1));
    if (!W || !fehlt) { st = sl_fail(cx, SL_ENOMEM, "kal_splice: kein Speicher"); goto ende; }
    p = W + n * nc; r = p + n; gap = fehlt + n * nc; pick = gap + n;
    gj = pick + n;                                             /* Lücken der übrigen Quellen (seit 1.7.0) */
    for (j = 0; j < nc; j++) {                                 /* Kursspalten lesen */
        st = sl_kal_spalte(cx, n, V + j * n, SL_ROLLE_KURS, SL_FUELL_KEINE, W + j * n, fehlt + j * n);
        if (st != SL_OK) goto ende;
    }
    for (t = 0; t < n; t++) gap[t] = 0;
    for (t = 0; t < n * nc; t++) gj[t] = 0;
    if (Fl) {
        luecke_(n, nc, fehlt, Fl, gap);
        /* seit 1.7.0 dieselbe Lückenregel für alle Quellen: keine Rendite einer Quelle in oder aus ihrer Lücke */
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

int sl_kal_umrechnen(sl_ctx *cx, int64_t n, const double *x, int64_t n_f, const double *f, int modus, double fb,
                     double *out)
{
    int64_t i;
    double q;
    if (n < 0 || modus < 0 || modus > 2) return sl_fail(cx, SL_EARG, "interner Fehler: kal_umrechnen");
    if (slc_pruef_len(cx, "sl_kal_umrechnen", "f", n_f, n) != SL_OK) return cx->status;
    for (i = 0; i < n; i++) {
        SL_POLL(cx, i);
        if (modus == 1) { out[i] = x[i] * f[i]; continue; }
        q = x[i] / f[i];
        out[i] = modus == 0 ? q : (q * fb);
    }
    return SL_OK;
}
