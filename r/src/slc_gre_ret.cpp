/* core/slc_gre_ret.cpp – Renditen aus Kursreihen (SimLev core, seit 1.7.0; Schnittstelle slc_gre_ret.h)
 * Rechenwege von SimLev 1.6.6 (R .dep_returns, .opt_returns, .roll_returns, .roll_lo_periods, .period_gross,
 * portfolio_returns, bootstrap_pooled, series_shift_return), Ausdruck für Ausdruck.
 */
#include "slc_gre_ret.h"
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_gka_kal.h"
#include "slc_gla_linalg.h"
#include "slc_gel_rbase.h"
#include "slc_gka_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto RET_OPT_ABFALL = 0.5;


namespace {

/* Arbeitsspeicher, der am Ende freigegeben wird */
struct Mem {
    void *p[12];
    int n = 0;
    void *get(size_t b)
    {
        if (n >= 12) return NULL;
        void *q = malloc(b ? b : 1);
        if (q) p[n++] = q;
        return q;
    }
    ~Mem() { for (int i = 0; i < n; i++) free(p[i]); }
};

/* Rendite eines Paars (einzige Formel der Renditebildung) */
inline double quot(double b, double a, int art)
{
    switch (art) {
    case SL_RET_EINFACH: return (b / a) - 1;
    case SL_RET_BRUTTO:  return b / a;
    case SL_RET_LOG:     return sl_r_log1(b) - sl_r_log1(a);
    case SL_RET_POSITIV: return (b > 0 && a > 0) ? b / a - 1 : SLR_NA;
    case SL_RET_DIFF:    return (b - a) / a;
    default:             return sl_log1p((b - a) / a);
    }
}

/* nicht zulässiger Kurs: vorhanden, aber nicht endlich oder <= 0 */
inline bool unzulaessig(double v) { return v == v && (!isfinite(v) || v <= 0); }

/* .dep_returns auf einem Ausschnitt: n Zeilen ab day/handel/X/Z, Spalte j bei X + ld j bzw. Z + ld j. schlecht_na:
 * unzulässige Kurse an den Periodenenden werden NA (wie .roll_prep). rows 1-basiert im Ausschnitt. regel 1 (seit
 * 1.7.0, Lückenregel): eine Rendite entfällt (NaN), wenn die Anlage in ihrer Anfangs- oder Endperiode keinen eigenen
 * Kurs hat (keine Rendite über eine Lücke; der fortgeschriebene Wert gilt nur zur Bewertung). */
int dep_kern(sl_ctx *cx, int64_t n, int64_t ld, const double *day, int unit, const int *handel, int64_t na,
             const double *X, int64_t nz, const double *Z, const unsigned char *grenze, int drop_flat, int schlecht_na,
             int regel, int64_t *nr, int64_t *rows, double *R, double *Zo, int64_t *gap, int *code)
{
    Mem mem;
    int64_t i, j, k, m = 0, q = 0, nall;
    int64_t *end;
    double *col, *V, *Ra, *Ze;
    unsigned char *ok;
    int st;
    *nr = 0; *code = 0;
    if (gap) for (j = 0; j < na; j++) gap[j] = 0;
    if (unit != SL_KAL_TAG && n == 0) { *code = 1; return SL_OK; }
    end = (int64_t *) mem.get((size_t) (n + 1) * sizeof(int64_t));
    col = (double *) mem.get((size_t) (n + 1) * sizeof(double));
    if (!end || !col) return sl_fail(cx, SL_ENOMEM, "ret_dep: kein Speicher");
    /* Periodenenden (0-basiert) */
    if (unit == SL_KAL_TAG) {
        for (i = 0; i < n; i++) if (!handel || handel[i]) end[m++] = i;
    } else {
        if ((st = sl_kal_period_last(cx, n, day, unit, end, &m)) != SL_OK) return st;
        for (k = 0; k < m; k++) end[k]--;
    }
    nall = m > 0 ? m - 1 : 0;
    V = (double *) mem.get((size_t) (m * na + nall * na + m * nz + 1) * sizeof(double));
    ok = (unsigned char *) mem.get((size_t) (nall + 1));
    if (!V || !ok) return sl_fail(cx, SL_ENOMEM, "ret_dep: kein Speicher");
    Ra = V + m * na; Ze = Ra + nall * na;
    /* je Anlage: Füllen (LOCF, führende NA bleiben), Kurs an den Periodenenden, Log-Renditen */
    for (j = 0; j < na; j++) {
        if ((st = sl_kal_spalte(cx, n, X + ld * j, SL_ROLLE_KURS, SL_FUELL_LOCF_NA, col, NULL)) != SL_OK) return st;
        double *v = V + m * j;
        for (k = 0; k < m; k++) {
            v[k] = col[end[k]];
            if (schlecht_na && unzulaessig(v[k])) v[k] = SLR_NA;
        }
        if (nall && (st = sl_ret_quot(cx, nall, nall, v + 1, 1, nall, v, 1, SL_RET_LOG, 0, NULL, 0, Ra + nall * j,
                                    NULL)) != SL_OK)
            return st;
    }
    /* je Zustand: Füllen, Wert an den Periodenenden */
    for (j = 0; j < nz; j++) {
        if ((st = sl_kal_spalte(cx, n, Z + ld * j, SL_ROLLE_STUFE, SL_FUELL_LOCF_NA, col, NULL)) != SL_OK) return st;
        for (k = 0; k < m; k++) Ze[k + m * j] = col[end[k]];
    }
    /* Renditeperioden ohne eigenen Kurs (gezählt; mit regel 1 entfallen die Renditen in diese und aus dieser Periode) */
    if (gap || regel == 1) {
        unsigned char *eig = (unsigned char *) mem.get((size_t) (m + 1));
        if (!eig) return sl_fail(cx, SL_ENOMEM, "ret_dep: kein Speicher");
        for (j = 0; j < na; j++) {
            int seit = 0;   /* gezählt werden Perioden nach dem ersten eigenen Kurs */
            for (k = 0; k < m; k++) {
                int hat = 0;
                for (i = k ? end[k - 1] + 1 : 0; i <= end[k] && !hat; i++) hat = !isnan(X[i + ld * j]);
                eig[k] = (unsigned char) hat;
                if (k && !hat && gap && (regel == 0 || seit)) gap[j]++;
                if (hat) seit = 1;
            }
            if (regel == 1)
                for (k = 0; k < nall; k++)
                    if (!eig[k] || !eig[k + 1]) Ra[k + nall * j] = SLR_NA;
        }
    }
    /* Abschnittsgrenzen (seit 1.7.0, z. B. Episoden von regime_subset): eine Rendite entfällt, wenn zwischen ihrem
     * Anfangsende (ausschließlich) und ihrem Endende (einschließlich) ein neuer Abschnitt beginnt */
    if (grenze)
        for (k = 0; k < nall; k++)
            for (i = end[k] + 1; i <= end[k + 1]; i++)
                if (grenze[i]) { for (j = 0; j < na; j++) Ra[k + nall * j] = SLR_NA; break; }
    for (k = 0; k < nall; k++) {
        int good = 1, beweg = 0;
        SL_POLL(cx, k);
        for (j = 0; j < na; j++) {
            const double r = Ra[k + nall * j];
            if (isnan(r)) good = 0; else if (fabs(r) > 0) beweg = 1;
        }
        if (good && drop_flat && unit == SL_KAL_TAG && !beweg) good = 0;
        ok[k] = (unsigned char) good;
        q += good;
    }
    *nr = q;
    q = 0;
    for (k = 0; k < nall; k++) {
        if (!ok[k]) continue;
        rows[q] = end[k + 1] + 1;
        for (j = 0; j < na; j++) R[q + *nr * j] = Ra[k + nall * j];
        for (j = 0; j < nz; j++) Zo[q + *nr * j] = Ze[k + m * j];
        q++;
    }
    return SL_OK;
}

/* Länge eines Felds, aus dem m Werte im Abstand s gelesen werden: (m - 1) s + 1, 0 bei m = 0; 0 = nicht darstellbar */
int schritt_len_(int64_t m, int64_t s, int64_t *len)
{
    *len = 0;
    if (m == 0) return 1;
    return !__builtin_mul_overflow(m - 1, s, len) && !__builtin_add_overflow(*len, (int64_t) 1, len);
}

} // namespace

extern "C" {

int sl_ret_quot(sl_ctx *cx, int64_t m, int64_t n_b, const double *b, int64_t sb, int64_t n_a, const double *a,
                int64_t sa, int art, int64_t n_bruch_werte, const unsigned char *bruch, int regel, double *out,
                int64_t *n_bruch)
{
    static const char *fn = "sl_ret_quot";
    int64_t k, lb, la;
    if (m < 0 || sb < 0 || sa < 0 || art < SL_RET_EINFACH || art > SL_RET_LOG1P || (regel != 0 && regel != 1)
        || (regel == 0 && bruch) || (m && (!b || !a || !out)))
        return cx ? sl_fail(cx, SL_EARG, "interner Fehler: ret_quot") : SL_EARG;
    /* Längen (cx NULL: nur der Status) */
    if (!schritt_len_(m, sb, &lb) || !schritt_len_(m, sa, &la))
        return cx ? sl_fail(cx, SL_EARG, "interner Fehler: %s: Länge von b oder a nicht darstellbar", fn) : SL_EARG;
    if (n_b != lb || n_a != la || n_bruch_werte != (bruch ? m : 0)) {
        if (!cx) return SL_EARG;
        if (slc_pruef_len(cx, fn, "b", n_b, lb) != SL_OK || slc_pruef_len(cx, fn, "a", n_a, la) != SL_OK)
            return cx->status;
        return slc_pruef_len(cx, fn, "bruch", n_bruch_werte, bruch ? m : 0);
    }
    if (n_bruch) *n_bruch = 0;
    switch (art) {   /* je Art eine Schleife (die Formel steht nur in quot) */
    case SL_RET_EINFACH: for (k = 0; k < m; k++) out[k] = quot(b[k * sb], a[k * sa], SL_RET_EINFACH); break;
    case SL_RET_BRUTTO:  for (k = 0; k < m; k++) out[k] = quot(b[k * sb], a[k * sa], SL_RET_BRUTTO); break;
    case SL_RET_LOG:     for (k = 0; k < m; k++) out[k] = quot(b[k * sb], a[k * sa], SL_RET_LOG); break;
    case SL_RET_POSITIV: for (k = 0; k < m; k++) out[k] = quot(b[k * sb], a[k * sa], SL_RET_POSITIV); break;
    case SL_RET_DIFF:    for (k = 0; k < m; k++) out[k] = quot(b[k * sb], a[k * sa], SL_RET_DIFF); break;
    default:             for (k = 0; k < m; k++) out[k] = quot(b[k * sb], a[k * sa], SL_RET_LOG1P); break;
    }
    if (bruch)   /* seit 1.7.0 (regel 1): keine Rendite über eine Lücke oder Abschnittsgrenze */
        for (k = 0; k < m; k++)
            if (bruch[k]) { out[k] = SLR_NA; if (n_bruch) (*n_bruch)++; }
    return SL_OK;
}

int sl_ret_dep(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel, int64_t na,
               int64_t n_X, const double *X, int64_t nz, int64_t n_Z, const double *Z, const int64_t *zrow,
               int64_t n_grenze, const unsigned char *grenze, int drop_flat, int regel, int64_t *nr, int64_t *rows,
               int64_t cap_R, double *R, int64_t cap_Zo, double *Zo, int64_t *gap, int *code)
{
    static const char *fn = "sl_ret_dep";
    int64_t sx, sz;
    *nr = 0; *code = 0;
    if (n < 0 || na < 0 || nz < 0 || (regel != 0 && regel != 1) || zrow || (regel == 0 && grenze)
        || (unit != SL_KAL_TAG && unit != SL_KAL_WOCHE && unit != SL_KAL_MONAT)
        || (na && !X) || (nz && !Z) || (unit != SL_KAL_TAG && n && !day))
        return sl_fail(cx, SL_EARG, "interner Fehler: ret_dep");
    if (slc_pruef_len(cx, fn, "handel", n_handel, handel ? n : 0) != SL_OK ||
        slc_pruef_len(cx, fn, "grenze", n_grenze, grenze ? n : 0) != SL_OK ||
        slc_pruef_prod(cx, fn, "X", n, na, &sx) != SL_OK || slc_pruef_len(cx, fn, "X", n_X, sx) != SL_OK ||
        slc_pruef_prod(cx, fn, "Z", n, nz, &sz) != SL_OK || slc_pruef_len(cx, fn, "Z", n_Z, sz) != SL_OK ||
        slc_pruef_cap(cx, fn, "R", cap_R, sx) != SL_OK || slc_pruef_cap(cx, fn, "Zo", cap_Zo, sz) != SL_OK)
        return cx->status;
    return dep_kern(cx, n, n, day, unit, handel, na, X, nz, Z, grenze, drop_flat, 0, regel, nr, rows, R, Zo, gap, code);
}

int sl_ret_opt(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel, int64_t na,
               int64_t n_X, const double *X, int64_t lo, int64_t hi, int fenster, int drop_partial, int64_t n_grenze,
               const unsigned char *grenze, int regel, int64_t *nr, int64_t cap_R, double *R, int64_t cap_rows,
               int64_t *rows, double *ppy, int *partial, int *code, int64_t *bad_col)
{
    static const char *fn = "sl_ret_opt";
    Mem mem;
    int64_t i, j, k, s, m, q, zr;
    double *dd;
    int st;
    *nr = 0; *partial = 0; *code = 0; *bad_col = 0; *ppy = SLR_NA;
    if (n < 0 || na < 0 || (regel != 0 && regel != 1) || (regel == 0 && grenze)
        || (unit != SL_KAL_TAG && unit != SL_KAL_WOCHE && unit != SL_KAL_MONAT)
        || (na && !X) || (n && !day) || (n && (lo < 1 || hi < lo || hi > n)))
        return sl_fail(cx, SL_EARG, "interner Fehler: ret_opt");
    zr = n ? hi - lo + 2 : 0;   /* Platz der Ausgabezeilen */
    if (slc_pruef_len(cx, fn, "handel", n_handel, handel ? n : 0) != SL_OK ||
        slc_pruef_len(cx, fn, "grenze", n_grenze, grenze ? n : 0) != SL_OK ||
        slc_pruef_prod(cx, fn, "X", n, na, &s) != SL_OK || slc_pruef_len(cx, fn, "X", n_X, s) != SL_OK ||
        slc_pruef_prod(cx, fn, "R", zr, na, &s) != SL_OK || slc_pruef_cap(cx, fn, "R", cap_R, s) != SL_OK ||
        slc_pruef_cap(cx, fn, "rows", cap_rows, zr) != SL_OK)
        return cx->status;
    if (n == 0) { lo = 1; hi = 0; }
    /* Kurse im Fenster prüfen (erste Spalte mit unzulässigem Kurs) */
    if (fenster)
        for (j = 0; j < na; j++)
            for (i = lo - 1; i < hi; i++)
                if (unzulaessig(X[i + n * j])) { *code = 2; *bad_col = j + 1; return SL_OK; }
    /* Anfang des Ausschnitts: bei Tagen der letzte Handelstag <= lo */
    s = lo - 1;
    if (unit == SL_KAL_TAG && handel) {
        for (i = lo - 1; i >= 0 && !handel[i]; i--) {}
        if (i >= 0) s = i;
    }
    m = hi - s;
    if ((st = dep_kern(cx, m, n, day + s, unit, handel ? handel + s : NULL, na, X + s, 0, NULL, grenze ? grenze + s : NULL,
                       1, fenster, regel, nr, rows, R, NULL, NULL, code)) != SL_OK || *code)
        return st;
    q = *nr;
    for (k = 0; k < q; k++) rows[k] += s;
    /* angebrochene letzte Periode */
    if (drop_partial && q >= 3) {
        double *g = (double *) mem.get((size_t) q * sizeof(double));
        if (!g) return sl_fail(cx, SL_ENOMEM, "ret_opt: kein Speicher");
        for (k = 0; k + 1 < q; k++) g[k] = day[rows[k + 1] - 1] - day[rows[k] - 1];
        if (g[q - 2] < RET_OPT_ABFALL * sl_r_mean(q - 1, g)) {
            for (j = 1; j < na; j++) memmove(R + (q - 1) * j, R + q * j, (size_t) (q - 1) * sizeof(double));
            q--; *partial = 1; *nr = q;
        }
    }
    for (k = 0; k < q * na; k++) R[k] = sl_expm1(R[k]);
    dd = (double *) mem.get((size_t) (q + 1) * sizeof(double));
    if (!dd) return sl_fail(cx, SL_ENOMEM, "ret_opt: kein Speicher");
    for (k = 0; k < q; k++) dd[k] = day[rows[k] - 1];
    return sl_kal_ppy(cx, q, dd, 0, NULL, 0, ppy);
}

int sl_ret_roll_lo(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t n_handel, const int *handel,
                   int64_t nrow, const int64_t *rows, int64_t periods, int64_t *lo)
{
    Mem mem;
    int64_t i, k, m = 0, c;
    int64_t *e;
    int st;
    if (n < 0 || nrow < 0 || periods < 1 || (unit != SL_KAL_TAG && unit != SL_KAL_WOCHE && unit != SL_KAL_MONAT)
        || (n && !day && unit != SL_KAL_TAG))
        return sl_fail(cx, SL_EARG, "interner Fehler: ret_roll_lo");
    if (slc_pruef_len(cx, "sl_ret_roll_lo", "handel", n_handel, handel ? n : 0) != SL_OK) return cx->status;
    e = (int64_t *) mem.get((size_t) (n + 1) * sizeof(int64_t));
    if (!e) return sl_fail(cx, SL_ENOMEM, "ret_roll_lo: kein Speicher");
    if (unit == SL_KAL_TAG) {
        for (i = 0; i < n; i++) if (!handel || handel[i]) e[m++] = i + 1;
    } else {
        if ((st = sl_kal_period_last(cx, n, day, unit, e, &m)) != SL_OK) return st;
        if (m && e[m - 1] == n) m--;                       /* die letzte Zeile ist kein Periodenwechsel */
    }
    for (i = 0; i < nrow; i++) {
        const int64_t r = rows[i];
        c = 0;
        if (unit == SL_KAL_TAG) { while (c < m && e[c] <= r) c++; k = c - periods; }
        else { while (c < m && e[c] < r) c++; k = c + 1 - periods; }
        lo[i] = k >= 1 ? e[k - 1] : 0;
    }
    return SL_OK;
}

int sl_ret_period_gross(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t nc, int64_t n_X, const double *X,
                        int64_t n_grenze, const unsigned char *grenze, int regel, int64_t *end, int64_t *ne,
                        int64_t cap_G, double *G, int64_t *nrow, int *code, int64_t *bad_col, int64_t *bad_row,
                        int64_t *gap_n, int64_t *gap_first, int64_t *luecke)
{
    static const char *fn = "sl_ret_period_gross";
    Mem mem;
    int64_t i, j, k, m = 0, nall, q, s;
    double *col, *V, *Ga;
    int64_t *pn;
    unsigned char *keep;
    int st;
    *ne = 0; *nrow = 0; *code = 0; *bad_col = 0; *bad_row = 0; *gap_n = 0; *gap_first = 0;
    if (n < 0 || nc < 0 || (regel != 0 && regel != 1) || (regel == 0 && grenze)
        || (unit != SL_KAL_MONAT && unit != SL_KAL_QUARTAL && unit != SL_KAL_JAHR) || (n && !day) || (nc && n && !X))
        return sl_fail(cx, SL_EARG, "interner Fehler: ret_period_gross");
    if (slc_pruef_prod(cx, fn, "X", n, nc, &s) != SL_OK || slc_pruef_len(cx, fn, "X", n_X, s) != SL_OK ||
        slc_pruef_len(cx, fn, "grenze", n_grenze, grenze ? n : 0) != SL_OK ||
        slc_pruef_cap(cx, fn, "G", cap_G, s) != SL_OK)
        return cx->status;
    if (luecke) for (j = 0; j < nc; j++) luecke[j] = 0;
    if ((st = sl_kal_period_last(cx, n, day, unit, end, &m)) != SL_OK) return st;
    *ne = m;
    nall = m > 0 ? m - 1 : 0;
    col = (double *) mem.get((size_t) (n + 1) * sizeof(double));
    V = (double *) mem.get((size_t) (m * nc + nall * nc + 1) * sizeof(double));
    pn = (int64_t *) mem.get((size_t) (m + 1) * sizeof(int64_t));
    keep = (unsigned char *) mem.get((size_t) (nall + 1));
    if (!col || !V || !pn || !keep) return sl_fail(cx, SL_ENOMEM, "ret_period_gross: kein Speicher");
    Ga = V + m * nc;
    for (j = 0; j < nc; j++) {
        if ((st = sl_kal_spalte(cx, n, X + n * j, SL_ROLLE_KURS, SL_FUELL_LOCF_NA, col, NULL)) != SL_OK) return st;
        for (k = 0; k < m; k++) V[k + m * j] = col[end[k] - 1];
    }
    /* vorhandene Werte an den Periodenenden endlich und > 0 (Spalte für Spalte) */
    for (j = 0; j < nc; j++)
        for (k = 0; k < m; k++)
            if (unzulaessig(V[k + m * j])) { *code = 1; *bad_col = j + 1; *bad_row = k + 1; return SL_OK; }
    for (j = 0; j < nc; j++)
        if (nall && (st = sl_ret_quot(cx, nall, nall, V + m * j + 1, 1, nall, V + m * j, 1, SL_RET_BRUTTO, 0, NULL, 0,
                                      Ga + nall * j, NULL)) != SL_OK)
            return st;
    /* Periodennummer der Periodenenden (Jahr, 4 Jahr + Quartal, 12 Jahr + Monat); fehlendes Datum: keine Nummer */
    for (k = 0; k < m; k++) {
        const double z = day[end[k] - 1];
        int64_t y;
        int mo, dd;
        if (!isfinite(z)) { pn[k] = INT64_MIN; continue; }
        sl_r_civil_from_days((int64_t) floor(z), &y, &mo, &dd);
        pn[k] = unit == SL_KAL_JAHR ? y : (unit == SL_KAL_QUARTAL ? 4 * y + (mo - 1) / 3 : 12 * y + (mo - 1));
    }
    for (k = 0; k < nall; k++) {
        keep[k] = 1;
        if (pn[k] != INT64_MIN && pn[k + 1] != INT64_MIN && pn[k + 1] - pn[k] > 1) {
            keep[k] = 0;
            *gap_n += pn[k + 1] - pn[k] - 1;
            if (!*gap_first) *gap_first = k + 1;
        }
    }
    /* Perioden ohne eigenen Kurs (gezählt; mit regel 1 nur nach dem ersten eigenen Kurs, und die Renditen in diese und
     * aus dieser Periode entfallen: keine Rendite über eine Lücke, kein Wert nach dem Ende einer Spalte) */
    if (luecke || regel == 1) {
        unsigned char *eig = (unsigned char *) mem.get((size_t) (m + 1));
        if (!eig) return sl_fail(cx, SL_ENOMEM, "ret_period_gross: kein Speicher");
        for (j = 0; j < nc; j++) {
            int seit = 0;
            for (k = 0; k < m; k++) {
                int hat = 0;
                for (i = k ? end[k - 1] : 0; i < end[k] && !hat; i++) hat = !isnan(X[i + n * j]);
                eig[k] = (unsigned char) hat;
                if (k && !hat && luecke && (regel == 0 || seit)) luecke[j]++;
                if (hat) seit = 1;
            }
            if (regel == 1)
                for (k = 0; k < nall; k++)
                    if (!eig[k] || !eig[k + 1]) Ga[k + nall * j] = SLR_NA;
        }
    }
    /* Abschnittsgrenzen (seit 1.7.0): eine Rendite entfällt, wenn nach dem Anfangsende (Zeile end[k], 1-basiert) bis
     * zum Endende einschließlich ein neuer Abschnitt beginnt */
    if (grenze)
        for (k = 0; k < nall; k++)
            for (i = end[k]; i < end[k + 1]; i++)
                if (grenze[i]) { for (j = 0; j < nc; j++) Ga[k + nall * j] = SLR_NA; break; }
    q = 0;
    for (k = 0; k < nall; k++) {
        if (!keep[k]) continue;
        for (j = 0; j < nc; j++) if (isnan(Ga[k + nall * j])) { keep[k] = 0; break; }
        q += keep[k];
    }
    *nrow = q;
    q = 0;
    for (k = 0; k < nall; k++) {
        if (!keep[k]) continue;
        for (j = 0; j < nc; j++) G[q + *nrow * j] = Ga[k + nall * j];
        q++;
    }
    return SL_OK;
}

int sl_ret_portfolio(sl_ctx *cx, int64_t nr, int64_t nall, int64_t n_G, const double *G, int64_t ncand,
                     const int64_t *len, int64_t n_col, const int *col, int64_t n_w, const double *w, int64_t cap_M,
                     double *M)
{
    static const char *fn = "sl_ret_portfolio";
    Mem mem;
    int64_t j, c, o = 0, lmax = 0, s, tot = 0;
    double *S, *ww;
    if (nr < 0 || nall < 0 || ncand < 0 || nr > INT32_MAX) return sl_fail(cx, SL_EARG, "interner Fehler: ret_portfolio");
    for (j = 0; j < ncand; j++) {
        if (len[j] < 1) return sl_fail(cx, SL_EARG, "interner Fehler: ret_portfolio");
        if (len[j] > lmax) lmax = len[j];
        if (__builtin_add_overflow(tot, len[j], &tot))
            return sl_fail(cx, SL_EARG, "interner Fehler: %s: Länge von col nicht darstellbar", fn);
    }
    if (slc_pruef_prod(cx, fn, "G", nr, nall, &s) != SL_OK || slc_pruef_len(cx, fn, "G", n_G, s) != SL_OK ||
        slc_pruef_len(cx, fn, "col", n_col, tot) != SL_OK || slc_pruef_len(cx, fn, "w", n_w, tot) != SL_OK ||
        slc_pruef_prod(cx, fn, "M", nr, ncand, &s) != SL_OK || slc_pruef_cap(cx, fn, "M", cap_M, s) != SL_OK)
        return cx->status;
    S = (double *) mem.get((size_t) (nr * lmax + 1) * sizeof(double));
    ww = (double *) mem.get((size_t) (lmax + 1) * sizeof(double));
    if (!S || !ww) return sl_fail(cx, SL_ENOMEM, "ret_portfolio: kein Speicher");
    for (j = 0; j < ncand; j++) {
        const double s = sl_r_sum(len[j], w + o, 0);
        for (c = 0; c < len[j]; c++) {
            const int k = col[o + c];
            if (k < 1 || k > nall) return sl_fail(cx, SL_EARG, "interner Fehler: ret_portfolio");
            if (nr) memcpy(S + nr * c, G + nr * (k - 1), (size_t) nr * sizeof(double));
            ww[c] = w[o + c] / s;
        }
        if (nr) slc_matmul(nr, len[j], 1, S, ww, M + nr * j);
        o += len[j];
    }
    return SL_OK;
}

int sl_ret_target(sl_ctx *cx, int64_t m, double *g, double target, double ppy, int64_t nland, const int64_t *len,
                  int64_t n_cw, const double *cw, int regel)
{
    Mem mem;
    int64_t i, c, off;
    double *lr, *w, delta, e, s;
    if (m < 0 || (regel != 0 && regel != 1) || (regel == 0 && (len || cw)) || (regel == 1 && (nland < 1 || !len)))
        return sl_fail(cx, SL_EARG, "interner Fehler: ret_target");
    if (slc_pruef_len(cx, "sl_ret_target", "cw", n_cw, cw ? nland : 0) != SL_OK) return cx->status;
    if (regel == 1) {   /* Längen passen zu m */
        for (c = 0, off = 0; c < nland; c++) { if (len[c] < 1) return sl_fail(cx, SL_EARG, "interner Fehler: ret_target"); off += len[c]; }
        if (off != m) return sl_fail(cx, SL_EARG, "interner Fehler: ret_target");
    }
    lr = (double *) mem.get((size_t) (m + 1) * sizeof(double));
    w = (double *) mem.get((size_t) (nland > 0 ? nland : 1) * sizeof(double));
    if (!lr || !w) return sl_fail(cx, SL_ENOMEM, "ret_target: kein Speicher");
    memset(w, 0, (size_t) (nland > 0 ? nland : 1) * sizeof(double));
    lr[0] = 0.0;
    for (i = 0; i < m; i++) lr[i] = sl_log(g[i]);
    if (regel == 0) {
        delta = sl_log1p(target / 100) / ppy - sl_r_mean(m, lr);
    } else {
        /* seit 1.7.0: erwartete Log-Rendite der Ziehung = Summe der Ländergewichte (cw / Summe, ohne cw gleich) mal
         * Mittel je Land (jede Zeile eines Landes gleich wahrscheinlich); Summen nach der Summenregel */
        slc_acc a;
        for (c = 0; c < nland; c++) w[c] = cw ? cw[c] : 1.0 / (double) nland;
        s = sl_r_sum(nland, w, 0);
        slc_acc_init(&a, 0.0);
        for (c = 0, off = 0; c < nland; c++) {
            slc_acc_add(&a, (w[c] / s) * sl_r_mean(len[c], lr + off));
            off += len[c];
        }
        delta = sl_log1p(target / 100) / ppy - slc_acc_val(&a);
    }
    e = sl_exp(delta);
    for (i = 0; i < m; i++) g[i] = g[i] * e;
    return SL_OK;
}

int sl_ret_pooled(sl_ctx *cx, int64_t ntot, int64_t nc, int64_t n_Gall, const double *Gall, int64_t N,
                  const double *land, int64_t n_zeile, const double *zeile, int64_t nland, const int64_t *off,
                  int64_t nw, const int *wcol, int64_t n_w, const double *w, int64_t cap_A, double *A, double *Rp)
{
    static const char *fn = "sl_ret_pooled";
    Mem mem;
    int64_t i, j, *gi, s;
    double *ww;
    if (ntot < 0 || nc < 0 || N < 0 || nland < 1 || nw < 1) return sl_fail(cx, SL_EARG, "interner Fehler: ret_pooled");
    if (slc_pruef_prod(cx, fn, "Gall", ntot, nc, &s) != SL_OK || slc_pruef_len(cx, fn, "Gall", n_Gall, s) != SL_OK ||
        slc_pruef_len(cx, fn, "zeile", n_zeile, N) != SL_OK || slc_pruef_len(cx, fn, "w", n_w, w ? nw : 0) != SL_OK ||
        slc_pruef_prod(cx, fn, "A", N, nc, &s) != SL_OK || slc_pruef_cap(cx, fn, "A", cap_A, s) != SL_OK)
        return cx->status;
    gi = (int64_t *) mem.get((size_t) (N + 1) * sizeof(int64_t));
    ww = (double *) mem.get((size_t) (nw + 1) * sizeof(double));
    if (!gi || !ww) return sl_fail(cx, SL_ENOMEM, "ret_pooled: kein Speicher");
    for (i = 0; i < N; i++) {
        if (!(land[i] >= 1 && land[i] <= (double) nland) || !(zeile[i] >= 1 && zeile[i] <= (double) ntot))
            return sl_fail(cx, SL_EARG, "interner Fehler: ret_pooled");   /* NaN, unendlich: vor der Umwandlung */
        const int64_t c = (int64_t) land[i];
        if (c < 1 || c > nland) return sl_fail(cx, SL_EARG, "interner Fehler: ret_pooled");
        gi[i] = off[c - 1] + (int64_t) zeile[i] - 1;
        if (gi[i] < 0 || gi[i] >= ntot) return sl_fail(cx, SL_EARG, "interner Fehler: ret_pooled");
    }
    for (j = 0; j < nc; j++)
        for (i = 0; i < N; i++) A[i + N * j] = Gall[gi[i] + ntot * j];
    if (w) {
        const double s = sl_r_sum(nw, w, 0);
        for (j = 0; j < nw; j++) ww[j] = w[j] / s;
    } else {
        const double e = 1 / (double) nw;
        for (j = 0; j < nw; j++) ww[j] = e;
    }
    for (j = 0; j < nw; j++)
        if (wcol[j] < 1 || wcol[j] > nc) return sl_fail(cx, SL_EARG, "interner Fehler: ret_pooled");
    for (i = 0; i < N; i++) {
        slc_sum s = ww[0] * A[i + N * (wcol[0] - 1)];
        SL_POLL(cx, i);
        for (j = 1; j < nw; j++) s += ww[j] * A[i + N * (wcol[j] - 1)];
        Rp[i] = s;
    }
    return SL_OK;
}

int sl_ret_shift(sl_ctx *cx, int64_t n, const double *v, int type, int64_t n_o, const int64_t *o, double target,
                 double ppy, double *out, double *shift)
{
    Mem mem;
    int64_t i, k, a = -1, b = -1, m = 0;
    double g_hist, delta;
    if (n < 1 || (type != 0 && type != 1)) return sl_fail(cx, SL_EARG, "interner Fehler: ret_shift");
    if (slc_pruef_len(cx, "sl_ret_shift", "o", n_o, o ? n : 0) != SL_OK) return cx->status;
    if (type == 0) {
        double *l = (double *) mem.get((size_t) n * sizeof(double));
        if (!l) return sl_fail(cx, SL_ENOMEM, "ret_shift: kein Speicher");
        for (i = 0; i < n; i++) if (v[i] == v[i]) l[m++] = sl_log(v[i]);
        g_hist = sl_r_mean(m, l);
    } else {
        for (k = 0; k < n; k++) {
            const int64_t r = o ? o[k] - 1 : k;
            if (r < 0 || r >= n) return sl_fail(cx, SL_EARG, "interner Fehler: ret_shift");
            if (v[r] == v[r]) { if (a < 0) a = k; b = k; }
        }
        if (a < 0) return sl_fail(cx, SL_EARG, "interner Fehler: ret_shift");
        g_hist = (sl_log(v[o ? o[b] - 1 : b]) - sl_log(v[o ? o[a] - 1 : a])) / (double) (b - a);
    }
    delta = sl_log1p(target / 100) / ppy - g_hist;
    if (type == 0) {
        const double e = sl_exp(delta);
        for (i = 0; i < n; i++) out[i] = v[i] * e;
    } else {
        for (k = 0; k < n; k++) {
            const int64_t r = o ? o[k] - 1 : k;
            out[r] = v[r] * sl_exp(delta * (double) k);
        }
    }
    *shift = 100 * sl_expm1(delta * ppy);
    return SL_OK;
}

} // extern "C"
