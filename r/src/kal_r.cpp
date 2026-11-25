/*
 * src/kal_r.cpp -- .Call-Huellen der Kalender-, Fuell- und Haltebausteine (seit 1.6.7; core/slc_kal.h)
 *
 * .date_key/.date_ym (R/utils.R), .period_last und .hold_rows (R/tactical.R), .period_ends und .anniv_ends
 * (R/withdrawal.R), .add_months (R/data_prep.R), .fill_na und .step_series (R/backcast.R), .date_match (R/utils.R)
 * und die Kalenderhilfen sl_kal_ppy, sl_kal_fenster, sl_kal_pfadtage, sl_kal_termin; seit 1.6.7 auch die Rechnungen von
 * series_align, series_align_macro, series_splice, series_deflate und series_convert_currency (R/data_prep.R). Die
 * R-Seite prueft die Eingaben
 * und baut die Ergebnisobjekte; die Huellen pruefen nur Typen und Laengen (interne Fehler). Registrierung in init.cpp.
 */
#include <R.h>
#include <Rinternals.h>

#include <limits.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

#include "slc_kal.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* linear mit genau einem Wert: Meldung und Aufruf wie bis 1.6.6 (stats::approx in .fill_na) */
static void approx_fehler(sl_ctx *cx)
{
    SEXP call = PROTECT(Rf_lang4(Rf_lang3(Rf_install("::"), Rf_install("stats"), Rf_install("approx")),
                                 Rf_install("ok"), Rf_lang3(Rf_install("["), Rf_install("v"), Rf_install("ok")),
                                 Rf_install("inner")));
    SET_TAG(CDDDR(call), Rf_install("xout"));
    Rf_errorcall(call, "%s", cx->msg);
}

static int int1k(SEXP x, const char *what)
{
    if (TYPEOF(x) != INTSXP || XLENGTH(x) != 1 || INTEGER(x)[0] == NA_INTEGER) bad(what);
    return INTEGER(x)[0];
}

/* 1-basierte Indizes (int64) als integer bzw. double, wenn zu gross; neg = Wert, der NA wird */
static SEXP idx_vec(const int64_t *v, int64_t m, int64_t neg)
{
    int64_t i, mx = 0;
    SEXP out;
    for (i = 0; i < m; i++) if (v[i] > mx) mx = v[i];
    if (mx <= INT_MAX) {
        out = Rf_allocVector(INTSXP, (R_xlen_t) m);
        for (i = 0; i < m; i++) INTEGER(out)[i] = v[i] == neg ? NA_INTEGER : (int) v[i];
    } else {
        out = Rf_allocVector(REALSXP, (R_xlen_t) m);
        for (i = 0; i < m; i++) REAL(out)[i] = v[i] == neg ? NA_REAL : (double) v[i];
    }
    return out;
}

/* alle |floor(Tag)| < 2e9 (dann rechnete .date_ym/.date_key bis 1.6.6 ganzzahlig) */
static int ganz_r(SEXP day)
{
    R_xlen_t i;
    for (i = 0; i < XLENGTH(day); i++) if (!(fabs(floor(REAL(day)[i])) < 2e9)) return 0;
    return 1;
}

/* Schluessel je Tag (unit 1 Woche ... 4 Jahr); Typ wie .date_key bis 1.6.6: Woche und Jahr ganzzahlig, wenn alle
 * |Tag| < 2e9, Monat und Quartal double */
SEXP C_sl_kal_key(SEXP day, SEXP unit)
{
    sl_ctx cx;
    R_xlen_t i, n;
    int64_t *k;
    int st, u = int1k(unit, "kal_key: unit"), ganz;
    SEXP out;
    need_real(day, "kal_key: day");
    n = XLENGTH(day);
    k = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_key(&cx, n, REAL(day), u, k);
    finish(&cx, st, 0);
    ganz = (u == SL_KAL_WOCHE || u == SL_KAL_JAHR) && ganz_r(day);
    out = PROTECT(Rf_allocVector(ganz ? INTSXP : REALSXP, n));
    for (i = 0; i < n; i++) { if (ganz) INTEGER(out)[i] = (int) k[i]; else REAL(out)[i] = (double) k[i]; }
    UNPROTECT(1);
    return out;
}

/* Jahr und Monat je Tag: list(y, m); ganzzahlig, wenn alle |Tag| < 2e9 (wie .date_ym bis 1.6.6), sonst double */
SEXP C_sl_kal_ym(SEXP day)
{
    sl_ctx cx;
    R_xlen_t i, n;
    int64_t *y;
    int *m, st, ganz;
    SEXP out, sy, sm, nm;
    need_real(day, "kal_ym: day");
    n = XLENGTH(day);
    y = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    m = (int *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int));
    ctx_init(&cx);
    st = sl_kal_ym(&cx, n, REAL(day), y, m);
    finish(&cx, st, 0);
    ganz = ganz_r(day);
    out = PROTECT(Rf_allocVector(VECSXP, 2));
    sy = Rf_allocVector(ganz ? INTSXP : REALSXP, n); SET_VECTOR_ELT(out, 0, sy);
    sm = Rf_allocVector(ganz ? INTSXP : REALSXP, n); SET_VECTOR_ELT(out, 1, sm);
    for (i = 0; i < n; i++) {
        if (ganz) { INTEGER(sy)[i] = (int) y[i]; INTEGER(sm)[i] = m[i]; }
        else { REAL(sy)[i] = (double) y[i]; REAL(sm)[i] = (double) m[i]; }
    }
    nm = PROTECT(Rf_allocVector(STRSXP, 2));
    SET_STRING_ELT(nm, 0, Rf_mkChar("y")); SET_STRING_ELT(nm, 1, Rf_mkChar("m"));
    Rf_setAttrib(out, R_NamesSymbol, nm);
    UNPROTECT(2);
    return out;
}

/* letzte Zeile je Periode (unit 0 Tag ... 4 Jahr) */
SEXP C_sl_kal_period_last(SEXP day, SEXP unit)
{
    sl_ctx cx;
    R_xlen_t n;
    int64_t *idx, m = 0;
    int st;
    need_real(day, "kal_period_last: day");
    n = XLENGTH(day);
    idx = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_period_last(&cx, n, REAL(day), int1k(unit, "kal_period_last: unit"), idx, &m);
    finish(&cx, st, 0);
    return idx_vec(idx, m, -1);
}

/* Tag + k Monate (Recycling) */
SEXP C_sl_kal_add_months(SEXP day, SEXP k)
{
    sl_ctx cx;
    R_xlen_t nd, nk, no;
    int st;
    SEXP out;
    need_real(day, "kal_add_months: day");
    need_real(k, "kal_add_months: k");
    nd = XLENGTH(day); nk = XLENGTH(k);
    no = (nd == 0 || nk == 0) ? 0 : (nd > nk ? nd : nk);
    out = PROTECT(Rf_allocVector(REALSXP, no));
    ctx_init(&cx);
    st = sl_kal_add_months(&cx, nd, REAL(day), nk, REAL(k), no, REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Jahrestage ab dem ersten Tag, step Monate */
SEXP C_sl_kal_anniv_ends(SEXP day, SEXP step)
{
    sl_ctx cx;
    R_xlen_t n;
    int64_t *idx, m = 0, zus = 0;
    int st;
    SEXP o;
    need_real(day, "kal_anniv_ends: day");
    n = XLENGTH(day);
    idx = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_anniv_ends(&cx, n, REAL(day), int1k(step, "kal_anniv_ends: step"), idx, &m, &zus);
    finish(&cx, st, 0);
    /* seit 1.6.7 mit Attribut n_zus: Zahl der Ziele, die auf eine schon belegte Zeile fielen */
    o = PROTECT(idx_vec(idx, m, -1));
    Rf_setAttrib(o, Rf_install("n_zus"), Rf_ScalarReal((double) zus));
    UNPROTECT(1);
    return o;
}

/* as-of: Zahl der t <= x (vor TRUE: mindestens 1), x NA -> NA */
SEXP C_sl_kal_asof(SEXP t, SEXP x, SEXP vor)
{
    sl_ctx cx;
    R_xlen_t nx;
    int64_t *pos;
    int st;
    need_real(t, "kal_asof: t");
    need_real(x, "kal_asof: x");
    nx = XLENGTH(x);
    pos = (int64_t *) R_alloc((size_t) (nx > 0 ? nx : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_asof(&cx, XLENGTH(t), REAL(t), nx, REAL(x), lgl1(vor, "kal_asof: vor"), pos);
    finish(&cx, st, 0);
    return idx_vec(pos, nx, -1);
}

/* Halten: n Zeilen, rows (aufsteigend), M (Matrix double) -> n x ncol(M) */
SEXP C_sl_kal_hold(SEXP n, SEXP rows, SEXP M)
{
    sl_ctx cx;
    R_xlen_t nn, mr, nc;
    int st;
    SEXP out, dim;
    need_real(rows, "kal_hold: rows");
    need_real(M, "kal_hold: M");
    dim = Rf_getAttrib(M, R_DimSymbol);
    if (TYPEOF(dim) != INTSXP || XLENGTH(dim) != 2) bad("kal_hold: M ist keine Matrix");
    mr = INTEGER(dim)[0]; nc = INTEGER(dim)[1];
    nn = (R_xlen_t) num1(n, "kal_hold: n");
    if (nn < 0) bad("kal_hold: n");
    out = PROTECT(Rf_allocMatrix(REALSXP, (int) nn, (int) nc));
    ctx_init(&cx);
    st = sl_kal_hold(&cx, nn, XLENGTH(rows), REAL(rows), mr, nc, REAL(M), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* match(x, table) auf Tagen (Werte wie uebergeben) */
SEXP C_sl_kal_match(SEXP x, SEXP table)
{
    sl_ctx cx;
    R_xlen_t nx;
    int64_t *pos;
    int st;
    need_real(x, "kal_match: x");
    need_real(table, "kal_match: table");
    nx = XLENGTH(x);
    pos = (int64_t *) R_alloc((size_t) (nx > 0 ? nx : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_match(&cx, nx, REAL(x), XLENGTH(table), REAL(table), pos);
    finish(&cx, st, 0);
    return idx_vec(pos, nx, 0);
}

/* Spalte fuellen (rolle, fuell wie slc_kal.h). Wie .fill_na bis 1.6.6: ohne Luecke oder nur fehlend die Eingabe
 * selbst; LOCF behaelt integer/logical (ausser mit fuehrenden NA) und von den Attributen nur die Namen (je Zeile der
 * Name der Quellzeile wie v[idx]); linear und Stineman rechnen double und behalten die Attribute. */
SEXP C_sl_kal_spalte(SEXP x, SEXP rolle, SEXP fuell)
{
    sl_ctx cx;
    R_xlen_t i, n, nf = 0;
    int *fehlt, st, fu = int1k(fuell, "kal_spalte: fuell"), np = 0;
    SEXP xd, out;
    if (TYPEOF(x) != REALSXP && TYPEOF(x) != INTSXP && TYPEOF(x) != LGLSXP) bad("kal_spalte: x muss numerisch sein");
    n = XLENGTH(x);
    xd = x;
    if (TYPEOF(x) != REALSXP) { xd = PROTECT(Rf_coerceVector(x, REALSXP)); np++; }
    fehlt = (int *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int));
    out = PROTECT(Rf_allocVector(REALSXP, n)); np++;
    ctx_init(&cx);
    st = sl_kal_spalte(&cx, n, REAL(xd), int1k(rolle, "kal_spalte: rolle"), fu, REAL(out), fehlt);
    if (st == SL_ESMALL) approx_fehler(&cx);
    finish(&cx, st, np);
    for (i = 0; i < n; i++) nf += fehlt[i];
    if (fu != SL_FUELL_NULL && (fu == SL_FUELL_KEINE || nf == 0 || nf == n)) { UNPROTECT(np); return x; }
    if (fu == SL_FUELL_LOCF || fu == SL_FUELL_LOCF_NA) {
        SEXP nm = Rf_getAttrib(x, R_NamesSymbol), nn;
        R_xlen_t first = 0, q;
        if (TYPEOF(x) != REALSXP && !(fu == SL_FUELL_LOCF_NA && fehlt[0])) {
            out = PROTECT(Rf_coerceVector(out, TYPEOF(x))); np++;
        }
        if (!Rf_isNull(nm)) {          /* Namen wie v[idx] bis 1.6.6: je Zeile der Name der Quellzeile */
            while (first < n && fehlt[first]) first++;
            nn = PROTECT(Rf_allocVector(STRSXP, n)); np++;
            for (i = 0, q = first; i < n; i++) {
                if (!fehlt[i]) q = i;
                SET_STRING_ELT(nn, i, STRING_ELT(nm, i < first ? first : q));
            }
            Rf_setAttrib(out, R_NamesSymbol, nn);
        }
    } else {
        DUPLICATE_ATTRIB(out, x);
    }
    UNPROTECT(np);
    return out;
}

/* Perioden je Jahr (zaehlt NULL oder integer/logical der Laenge n) */
SEXP C_sl_kal_ppy(SEXP day, SEXP zaehlt, SEXP regel)
{
    sl_ctx cx;
    R_xlen_t n;
    double ppy = 0;
    int st;
    need_real(day, "kal_ppy: day");
    n = XLENGTH(day);
    if (!Rf_isNull(zaehlt) && ((TYPEOF(zaehlt) != INTSXP && TYPEOF(zaehlt) != LGLSXP) || XLENGTH(zaehlt) != n))
        bad("kal_ppy: zaehlt");
    ctx_init(&cx);
    st = sl_kal_ppy(&cx, n, REAL(day), Rf_isNull(zaehlt) ? NULL : INTEGER(zaehlt), int1k(regel, "kal_ppy: regel"), &ppy);
    finish(&cx, st, 0);
    return Rf_ScalarReal(ppy);
}

/* Fenster: erste Zeile je Zeile (modus 0 Zeilen, 1 Kalendertage) */
SEXP C_sl_kal_fenster(SEXP day, SEXP modus, SEXP breite)
{
    sl_ctx cx;
    R_xlen_t n;
    int64_t *lo;
    int st;
    need_real(day, "kal_fenster: day");
    n = XLENGTH(day);
    lo = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_fenster(&cx, n, REAL(day), int1k(modus, "kal_fenster: modus"), num1(breite, "kal_fenster: breite"), lo);
    finish(&cx, st, 0);
    return idx_vec(lo, n, -1);
}

/* Tage der Pfade ab start */
SEXP C_sl_kal_pfadtage(SEXP n, SEXP start, SEXP daten)
{
    sl_ctx cx;
    double nn = num1(n, "kal_pfadtage: n");
    int st;
    SEXP out;
    if (!(nn >= 0) || nn > 4.5e15) bad("kal_pfadtage: n");
    if (!Rf_isNull(daten) && TYPEOF(daten) != REALSXP) bad("kal_pfadtage: daten");
    out = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) nn));
    ctx_init(&cx);
    st = sl_kal_pfadtage(&cx, (int64_t) nn, num1(start, "kal_pfadtage: start"),
                         Rf_isNull(daten) ? 0 : (int64_t) XLENGTH(daten), Rf_isNull(daten) ? NULL : REAL(daten),
                         REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Ausfuehrungszeilen (seit 1.6.7): handel NULL oder logical/integer der Laenge n * k (Handelstage je Spalte), rows NULL
 * (1 ... n) oder double (Zeilen), lag double >= 0 -> Zeilen (integer, n + 1 = nach dem Ende), Laenge m * k */
SEXP C_sl_kal_termin(SEXP handel, SEXP n, SEXP k, SEXP rows, SEXP lag)
{
    sl_ctx cx;
    double nn = num1(n, "kal_termin: n"), kk = num1(k, "kal_termin: k"), lg = num1(lag, "kal_termin: lag");
    int64_t *ri = NULL, *eff, m, i;
    int st;
    if (!(nn >= 0) || nn > 2e9 || !(kk >= 0) || kk > 2e9 || !(lg >= 0) || lg > 9e15) bad("kal_termin: n, k, lag");
    if (!Rf_isNull(handel) && ((TYPEOF(handel) != INTSXP && TYPEOF(handel) != LGLSXP) ||
                               XLENGTH(handel) != (R_xlen_t) (nn * kk)))
        bad("kal_termin: handel");
    if (Rf_isNull(rows)) {
        m = (int64_t) nn;
    } else {
        need_real(rows, "kal_termin: rows");
        m = XLENGTH(rows);
        ri = (int64_t *) R_alloc((size_t) (m > 0 ? m : 1), sizeof(int64_t));
        for (i = 0; i < m; i++) {
            if (!(REAL(rows)[i] >= 1 && REAL(rows)[i] <= nn)) bad("kal_termin: rows");
            ri[i] = (int64_t) REAL(rows)[i];
        }
    }
    eff = (int64_t *) R_alloc((size_t) (m * (int64_t) kk > 0 ? m * (int64_t) kk : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_termin(&cx, (int64_t) nn, (int64_t) kk, Rf_isNull(handel) ? NULL : INTEGER(handel), m, ri,
                       (int64_t) lg, eff);
    finish(&cx, st, 0);
    return idx_vec(eff, m * (int64_t) kk, -1);
}

/* Kalenderraster einer Stufenreihe (seit 1.6.7): day (n), X (n * k Werte spaltenweise), k -> list(zeile (1-basiert),
 * Spalten (Liste von k Vektoren auf dem Raster), tage (Rastertage)); NULL: kein Raster (Tage nicht streng steigend oder
 * zu lang) */
SEXP C_sl_kal_raster(SEXP day, SEXP X, SEXP k)
{
    sl_ctx cx;
    R_xlen_t i, j, n;
    double kk = num1(k, "kal_raster: k");
    int64_t g = 0, *zl;
    double *xg;
    int st;
    SEXP res, zv, sp, tg;
    need_real(day, "kal_raster: day");
    need_real(X, "kal_raster: X");
    n = XLENGTH(day);
    if (!(kk >= 0) || kk > 1e6 || (double) XLENGTH(X) != (double) n * kk) bad("kal_raster: X");
    zl = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_raster(&cx, (int64_t) n, REAL(day), (int64_t) kk, NULL, &g, zl, NULL, NULL);
    finish(&cx, st, 0);
    if (g < 0) return R_NilValue;
    xg = (double *) R_alloc((size_t) (g * (int64_t) kk > 0 ? g * (int64_t) kk : 1), sizeof(double));
    tg = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) g));
    ctx_init(&cx);
    st = sl_kal_raster(&cx, (int64_t) n, REAL(day), (int64_t) kk, REAL(X), &g, NULL, xg, REAL(tg));
    finish(&cx, st, 1);
    zv = PROTECT(Rf_allocVector(REALSXP, n));
    for (i = 0; i < n; i++) REAL(zv)[i] = (double) zl[i];
    sp = PROTECT(Rf_allocVector(VECSXP, (R_xlen_t) kk));
    for (j = 0; j < (R_xlen_t) kk; j++) {
        SEXP c = Rf_allocVector(REALSXP, (R_xlen_t) g);
        SET_VECTOR_ELT(sp, j, c);
        if (g > 0) memcpy(REAL(c), xg + (int64_t) j * g, sizeof(double) * (size_t) g);
    }
    res = PROTECT(Rf_allocVector(VECSXP, 3));
    SET_VECTOR_ELT(res, 0, zv);
    SET_VECTOR_ELT(res, 1, sp);
    SET_VECTOR_ELT(res, 2, tg);
    UNPROTECT(4);
    return res;
}

/* ── Datenaufbereitung (R/data_prep.R) ── */

/* Kalender von series_align: art (0 day, 1 union, 2 intersect), Tage aller Quellen aneinandergehaengt (tage, double)
 * mit len Tagen je Quelle (double), lo, hi */
SEXP C_sl_kal_kalender(SEXP art, SEXP len, SEXP tage, SEXP lo, SEXP hi)
{
    sl_ctx cx;
    R_xlen_t q, nq;
    int64_t *ln, m, tot = 0;
    int st, a = int1k(art, "kal_kalender: art");
    double l = num1(lo, "kal_kalender: lo"), h = num1(hi, "kal_kalender: hi");
    SEXP out;
    need_real(len, "kal_kalender: len");
    need_real(tage, "kal_kalender: tage");
    nq = XLENGTH(len);
    ln = (int64_t *) R_alloc((size_t) (nq > 0 ? nq : 1), sizeof(int64_t));
    for (q = 0; q < nq; q++) { ln[q] = (int64_t) REAL(len)[q]; tot += ln[q]; }
    if (tot != XLENGTH(tage)) bad("kal_kalender: len");
    ctx_init(&cx);
    st = sl_kal_kalender(&cx, a, nq, ln, REAL(tage), l, h, NULL, &m);
    finish(&cx, st, 0);
    out = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) m));
    ctx_init(&cx);
    st = sl_kal_kalender(&cx, a, nq, ln, REAL(tage), l, h, REAL(out), &m);
    finish(&cx, st, 1);
    out = PROTECT(Rf_xlengthgets(out, (R_xlen_t) m));
    UNPROTECT(2);
    return out;
}

/* Spaltenschritt von series_align: Kalendertage dates, Quelle (fdates, fvals double/integer), rolle, fuell, Laufzeit,
 * max_gap -> list(Werte, filled, Zahl der langen Luecken). Typ wie bis 1.6.6: eine integer-Spalte bleibt integer, wenn
 * nicht gefuellt wird, nichts fehlt oder LOCF mit vorhandenem erstem Wert (Regel von .fill_na), sonst double. Ohne
 * eigenen Wert im Kalender bleibt sie integer, wenn kein Wert entsteht oder LOCF fuellt; lineare Fuellung aus Werten
 * vor und nach dem Kalender ergibt double (die Zwischenwerte sind nicht ganzzahlig). */
SEXP C_sl_kal_align_col(SEXP dates, SEXP fdates, SEXP fvals, SEXP rolle, SEXP fuell, SEXP von, SEXP bis, SEXP max_gap)
{
    sl_ctx cx;
    R_xlen_t i, n, nobs = 0, nval = 0;
    int64_t nl;
    int st, fu = int1k(fuell, "kal_align_col: fuell"), np = 0, ganz;
    SEXP fv = fvals, v, fl, res;
    need_real(dates, "kal_align_col: dates");
    need_real(fdates, "kal_align_col: fdates");
    if (TYPEOF(fvals) != REALSXP && TYPEOF(fvals) != INTSXP) bad("kal_align_col: fvals muss numerisch sein");
    if (XLENGTH(fvals) != XLENGTH(fdates)) bad("kal_align_col: Laengen");
    if (TYPEOF(fvals) != REALSXP) { fv = PROTECT(Rf_coerceVector(fvals, REALSXP)); np++; }
    n = XLENGTH(dates);
    v = PROTECT(Rf_allocVector(REALSXP, n)); np++;
    fl = PROTECT(Rf_allocVector(LGLSXP, n)); np++;
    ctx_init(&cx);
    st = sl_kal_align_col(&cx, n, REAL(dates), XLENGTH(fdates), REAL(fdates), REAL(fv), int1k(rolle, "kal_align_col: rolle"),
                          fu, num1(von, "kal_align_col: von"), num1(bis, "kal_align_col: bis"),
                          num1(max_gap, "kal_align_col: max_gap"), 1 /* seit 1.6.7: per Datum */, REAL(v), LOGICAL(fl),
                          &nl);
    if (st == SL_ESMALL) { UNPROTECT(np); approx_fehler(&cx); }
    finish(&cx, st, np);
    for (i = 0; i < n; i++) { nobs += !LOGICAL(fl)[i] && !ISNAN(REAL(v)[i]); nval += !ISNAN(REAL(v)[i]); }
    ganz = TYPEOF(fvals) == INTSXP &&
           (fu == SL_FUELL_KEINE || (nobs == 0 && (fu != SL_FUELL_LINEAR_NA || nval == 0)) || nobs == n ||
            (fu == SL_FUELL_LOCF_NA && !LOGICAL(fl)[0] && !ISNAN(REAL(v)[0])));
    if (ganz) { v = PROTECT(Rf_coerceVector(v, INTSXP)); np++; }
    res = PROTECT(Rf_allocVector(VECSXP, 3)); np++;
    SET_VECTOR_ELT(res, 0, v);
    SET_VECTOR_ELT(res, 1, fl);
    SET_VECTOR_ELT(res, 2, Rf_ScalarReal((double) nl));
    UNPROTECT(np);
    return res;
}

/* series_align_macro: md, v (double/integer), periods (0 = schaetzen), transform (0 ... 4), lag, unit (0 Tag, 2 Monat),
 * dates, avail (seit 1.6.7: Veroeffentlichungstage je Wert oder NULL). Typ wie ifelse(j > 0, v[j], NA_real_) bis 1.6.6: logisch, wenn kein Datum bekannt ist; double, wenn ein Datum
 * vor dem ersten Wert liegt; sonst der Typ der transformierten Reihe (integer bei integer-Werten und level, diff,
 * yoy_diff; dabei Ueberlauf -> NA mit der Warnung von R). */
SEXP C_sl_kal_macro(SEXP md, SEXP v, SEXP periods, SEXP transform, SEXP lag, SEXP unit, SEXP dates, SEXP avail)
{
    sl_ctx cx;
    R_xlen_t i, k, n;
    int64_t *zl, po;
    int st, np = 0, tf = int1k(transform, "kal_macro: transform"), ivec, hat_t = 0, hat_f = 0, ueber = 0;
    double *tr;
    SEXP vd = v, out, res;
    need_real(md, "kal_macro: md");
    need_real(dates, "kal_macro: dates");
    if (TYPEOF(v) != REALSXP && TYPEOF(v) != INTSXP) bad("kal_macro: v muss numerisch sein");
    if (XLENGTH(v) != XLENGTH(md)) bad("kal_macro: Laengen");
    if (avail != R_NilValue) {                                 /* seit 1.6.7: Veroeffentlichungstage (k) */
        need_real(avail, "kal_macro: avail");
        if (XLENGTH(avail) != XLENGTH(md)) bad("kal_macro: Laengen");
    }
    ivec = TYPEOF(v) == INTSXP;
    if (ivec) { vd = PROTECT(Rf_coerceVector(v, REALSXP)); np++; }
    k = XLENGTH(md); n = XLENGTH(dates);
    zl = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    tr = (double *) R_alloc((size_t) (k > 0 ? k : 1), sizeof(double));
    out = PROTECT(Rf_allocVector(REALSXP, n)); np++;
    ctx_init(&cx);
    st = sl_kal_macro(&cx, k, REAL(md), REAL(vd), (int64_t) num1(periods, "kal_macro: periods"), tf,
                      avail == R_NilValue ? NULL : REAL(avail),
                      num1(lag, "kal_macro: lag"), int1k(unit, "kal_macro: unit"), n, REAL(dates), REAL(out), zl, tr, &po);
    finish(&cx, st, np);
    for (i = 0; i < n; i++) { hat_t |= zl[i] > 0; hat_f |= zl[i] == 0; }
    if (!hat_t && !hat_f) {                                    /* nur NA-Daten (oder keine): logisch */
        res = PROTECT(Rf_allocVector(LGLSXP, n));
        for (i = 0; i < n; i++) LOGICAL(res)[i] = NA_LOGICAL;
        UNPROTECT(np + 1);
        return res;
    }
    if (ivec && (tf == 3 || tf == 4)) {                        /* integer-Ueberlauf von v - shift(...) */
        for (i = 0; i < k; i++) if (!ISNAN(tr[i]) && fabs(tr[i]) > (double) INT_MAX) ueber = 1;
        if (ueber) {
            SEXP call = PROTECT(Rf_lang3(Rf_install("-"), Rf_install("v"),
                                         Rf_lang2(Rf_install("shift"), Rf_install(tf == 3 ? "prev" : "prev_y"))));
            Rf_warningcall(call, "NAs produced by integer overflow");
            UNPROTECT(1);
            for (i = 0; i < n; i++) if (zl[i] > 0 && fabs(tr[zl[i] - 1]) > (double) INT_MAX) REAL(out)[i] = NA_REAL;
        }
    }
    if (!hat_f && ivec && (tf == 0 || tf == 3 || tf == 4)) { out = PROTECT(Rf_coerceVector(out, INTSXP)); np++; }
    UNPROTECT(np);
    return out;
}

/* series_splice: V (Matrix n x nc, double/integer), Fl (logische Matrix n x nc oder NULL) -> list(lv, src, a) */
SEXP C_sl_kal_splice(SEXP V, SEXP Fl)
{
    sl_ctx cx;
    SEXP dim, Vd = V, lv, src, res;
    R_xlen_t n, nc;
    int64_t a;
    int st, np = 0;
    dim = Rf_getAttrib(V, R_DimSymbol);
    if (TYPEOF(dim) != INTSXP || XLENGTH(dim) != 2) bad("kal_splice: V ist keine Matrix");
    if (TYPEOF(V) != REALSXP && TYPEOF(V) != INTSXP) bad("kal_splice: V muss numerisch sein");
    n = INTEGER(dim)[0]; nc = INTEGER(dim)[1];
    if (!Rf_isNull(Fl) && (TYPEOF(Fl) != LGLSXP || XLENGTH(Fl) != n * nc)) bad("kal_splice: Fl");
    if (TYPEOF(V) != REALSXP) { Vd = PROTECT(Rf_coerceVector(V, REALSXP)); np++; }
    lv = PROTECT(Rf_allocVector(REALSXP, n)); np++;
    src = PROTECT(Rf_allocVector(INTSXP, n)); np++;
    ctx_init(&cx);
    st = sl_kal_splice(&cx, n, nc, REAL(Vd), Rf_isNull(Fl) ? NULL : LOGICAL(Fl), REAL(lv), INTEGER(src), &a);
    finish(&cx, st, np);
    res = PROTECT(Rf_allocVector(VECSXP, 3)); np++;
    SET_VECTOR_ELT(res, 0, lv);
    SET_VECTOR_ELT(res, 1, src);
    SET_VECTOR_ELT(res, 2, Rf_ScalarReal((double) a));
    UNPROTECT(np);
    return res;
}

/* Reihe mit Reihe umrechnen: x, f (double, gleich lang), modus (0 teilen, 1 malnehmen, 2 deflationieren), fb */
SEXP C_sl_kal_umrechnen(SEXP x, SEXP f, SEXP modus, SEXP fb)
{
    sl_ctx cx;
    int st;
    SEXP out;
    need_real(x, "kal_umrechnen: x");
    need_real(f, "kal_umrechnen: f");
    if (XLENGTH(x) != XLENGTH(f)) bad("kal_umrechnen: Laengen");
    out = PROTECT(Rf_allocVector(REALSXP, XLENGTH(x)));
    ctx_init(&cx);
    st = sl_kal_umrechnen(&cx, XLENGTH(x), REAL(x), REAL(f), int1k(modus, "kal_umrechnen: modus"),
                          num1(fb, "kal_umrechnen: fb"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
