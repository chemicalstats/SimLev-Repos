/* r/src/b_kon.cpp -- .Call-Hüllen des Bereichs KON (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_kon_research.h"

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_kon_research.h), je Rechenart bzw. Unterform
// eine .Call-Huelle mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite
// in R/pla_sensitivity.R, R/kon_planning.R, R/abh_dependence.R, R/kon_data_prep.R, R/kon_backcast.R
// und R/por_scenarios.R)
// ---------------------------------------------------------------------------

// Zusammenfassung von planning_lumpsum_vs_dca (op 40, .ls_summary): x = adv (n Werte), tol -> out 6
extern "C" SEXP C_kon_ls_summary(SEXP s_x, SEXP s_n, SEXP s_tol, SEXP s_nout) {
  return sl::rv_call("kon_ls_summary", 40, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {sl::as_double(s_n), sl::as_double(s_tol)};
    return simlev::rv_op_40(nx, x, 2, par, nout, out, nullptr);
  });
}

// order(x) (stabil, fehlende zuletzt; op 58 Art 12) -> out nx (1-basiert)
extern "C" SEXP C_kon_order_stable(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("kon_order_stable", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {12};
    return simlev::rv_dep_12(nx, x, 1, par, nout, out);
  });
}

// Zeitraum von series_align (op 59 Art 5): x = (Anfaenge (k), Enden (k), start (ns), end (ne)), common 0/1, mit_start
// 0/1, mit_end 0/1 -> out 2 (von, bis)
extern "C" SEXP C_kon_align_period(SEXP s_x, SEXP s_k, SEXP s_ns, SEXP s_ne, SEXP s_common, SEXP s_mit_start,
                                   SEXP s_mit_end, SEXP s_nout) {
  return sl::rv_call("kon_align_period", 59, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[7] = {5, sl::as_double(s_k), sl::as_double(s_ns), sl::as_double(s_ne), sl::as_double(s_common), sl::as_double(s_mit_start), sl::as_double(s_mit_end)};
    return simlev::rv_da_5(nx, x, 7, par, nout, out);
  });
}

// Bezugszeile von series_deflate (op 59 Art 6): x = (Werte (n), Tage (n), Bezugstag (nb, 0 oder 1)) -> out 2 (erste
// Zeile mit Wert, Bezugszeile; 1-basiert)
extern "C" SEXP C_kon_deflate_ref(SEXP s_x, SEXP s_n, SEXP s_nb, SEXP s_nout) {
  return sl::rv_call("kon_deflate_ref", 59, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {6, sl::as_double(s_n), sl::as_double(s_nb)};
    return simlev::rv_da_6(nx, x, 3, par, nout, out);
  });
}

// Preisindex vor seinem ersten Datum NA (op 59 Art 7): x = (Werte (n), Tage (n), Tage des Index (m)) -> out n + 2
// (Werte, erster und letzter Tag des Index)
extern "C" SEXP C_kon_index_before(SEXP s_x, SEXP s_n, SEXP s_m, SEXP s_nout) {
  return sl::rv_call("kon_index_before", 59, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {7, sl::as_double(s_n), sl::as_double(s_m)};
    return simlev::rv_da_7(nx, x, 3, par, nout, out);
  });
}

// length(b) > 0 && mean(b) >= schwelle (op 59 Art 10): x = b (0/1) -> out 1 (1/0)
extern "C" SEXP C_kon_share_true(SEXP s_x, SEXP s_schwelle, SEXP s_nout) {
  return sl::rv_call("kon_share_true", 59, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {10, sl::as_double(s_schwelle)};
    return simlev::rv_da_10(nx, x, 2, par, nout, out);
  });
}

// a * b (op 63 Art 0): x = (a (n), b (n oder 1)) -> out n
extern "C" SEXP C_kon_mul(SEXP s_x, SEXP s_n, SEXP s_nout) {
  return sl::rv_call("kon_mul", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {0, sl::as_double(s_n)};
    return simlev::rv_bcsc_0(nx, x, 2, par, nout, out);
  });
}

// Werte <= 0 als NA, NA/NaN bleiben (op 63 Art 1) -> out nx
extern "C" SEXP C_kon_nonpos_na(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("kon_nonpos_na", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {1};
    return simlev::rv_bcsc_1(nx, x, 1, par, nout, out);
  });
}

// r_squared (op 63 Art 2): x = (Korrelation c), m -> out 1 (c * c bei m - 1 > 2, sonst NA)
extern "C" SEXP C_kon_r_squared(SEXP s_x, SEXP s_m, SEXP s_nout) {
  return sl::rv_call("kon_r_squared", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {2, sl::as_double(s_m)};
    return simlev::rv_bcsc_2(nx, x, 2, par, nout, out);
  });
}

// drag_per_day (op 63 Art 3): x = (drag) -> out 1 (drag / 100 / 365 * 100)
extern "C" SEXP C_kon_drag_day(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("kon_drag_day", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {3};
    return simlev::rv_bcsc_3(nx, x, 1, par, nout, out);
  });
}

// erste Stelle mit Wert (op 63 Art 4) -> out 1 (1-basiert, 0 = keine)
extern "C" SEXP C_kon_first_valid(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("kon_first_valid", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {4};
    return simlev::rv_bcsc_4(nx, x, 1, par, nout, out);
  });
}

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_kon_chk.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

static SEXP liste(int n, const char **nm)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, n)), s = PROTECT(Rf_allocVector(STRSXP, n));
    for (int i = 0; i < n; i++) SET_STRING_ELT(s, i, Rf_mkChar(nm[i]));
    Rf_setAttrib(out, R_NamesSymbol, s);
    UNPROTECT(2);
    return out;
}

/* Maske (logisch oder ganzzahlig, Laenge n) oder NULL */
static const int *maske(SEXP h, R_xlen_t n, const char *what)
{
    if (h == R_NilValue) return NULL;
    if ((TYPEOF(h) != LGLSXP && TYPEOF(h) != INTSXP) || XLENGTH(h) != n) bad(what);
    return TYPEOF(h) == LGLSXP ? LOGICAL(h) : INTEGER(h);
}

/* Funde -> Felder der Liste out ab Platz k (row, type, value, info[, info2]) */
static void funde(SEXP out, int k, int64_t nf, int mit2, int32_t **row, int **type, double **value, double **info,
                  double **info2)
{
    SEXP x;
    x = Rf_allocVector(INTSXP, nf); SET_VECTOR_ELT(out, k, x); *row = (int32_t *) INTEGER(x);
    x = Rf_allocVector(INTSXP, nf); SET_VECTOR_ELT(out, k + 1, x); *type = INTEGER(x);
    x = Rf_allocVector(REALSXP, nf); SET_VECTOR_ELT(out, k + 2, x); *value = REAL(x);
    x = Rf_allocVector(REALSXP, nf); SET_VECTOR_ELT(out, k + 3, x); *info = REAL(x);
    if (mit2) { x = Rf_allocVector(REALSXP, nf); SET_VECTOR_ELT(out, k + 4, x); *info2 = REAL(x); }
}

/* Datumsfunde -> list(row, type, value, info, gap) */
SEXP C_sl_series_dates(SEXP day, SEXP regel)
{
    static const char *nm[] = {"row", "type", "value", "info", "gap"};
    sl_ctx cx;
    int64_t nf = 0;
    double gap = 0;
    int32_t *row; int *type; double *value, *info;
    int st, rg;
    SEXP out;
    need_real(day, "series_dates: day");
    rg = int1_strict(regel, "series_dates: regel");
    ctx_init(&cx);
    st = sl_series_dates(&cx, XLENGTH(day), REAL(day), rg, &nf, 0, NULL, 0, NULL, 0, NULL, 0, NULL, &gap);
    finish(&cx, st, 0);
    out = PROTECT(liste(5, nm));
    funde(out, 0, nf, 0, &row, &type, &value, &info, NULL);
    ctx_init(&cx);
    st = sl_series_dates(&cx, XLENGTH(day), REAL(day), rg, &nf, XLENGTH(VECTOR_ELT(out, 0)), row,
                         XLENGTH(VECTOR_ELT(out, 1)), type, XLENGTH(VECTOR_ELT(out, 2)), value,
                         XLENGTH(VECTOR_ELT(out, 3)), info, &gap);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 4, Rf_ScalarReal(gap));
    UNPROTECT(1);
    return out;
}

/* Funde einer Spalte -> list(row, type, value, info, info2, summ, first, last, code, wo) */
SEXP C_sl_series_scan(SEXP v, SEXP handel, SEXP jump, SEXP revert, SEXP stale, SEXP regel)
{
    static const char *nm[] = {"row", "type", "value", "info", "info2", "summ", "first", "last", "code", "wo"};
    sl_ctx cx;
    int64_t nf = 0, summ[7];
    int32_t first = 0, last = 0, wo = 0, *row = NULL;
    int code = 0, st, rg, *type = NULL;
    double *value = NULL, *info = NULL, *info2 = NULL, j, rv, sv;
    SEXP out, s;
    need_real(v, "series_scan: v");
    const int *h = maske(handel, XLENGTH(v), "series_scan: handel");
    j = num1(jump, "series_scan: jump"); rv = num1(revert, "series_scan: revert"); sv = num1(stale, "series_scan: stale");
    rg = int1_strict(regel, "series_scan: regel");
    ctx_init(&cx);
    st = sl_series_scan(&cx, XLENGTH(v), REAL(v), Rf_isNull(handel) ? 0 : XLENGTH(handel), h, j, rv, (int64_t) sv, rg,
                        &nf, 0, NULL, 0, NULL, 0, NULL, 0, NULL, 0, NULL, (int64_t) (sizeof summ / sizeof summ[0]),
                        summ, &first, &last, &code, &wo);
    finish(&cx, st, 0);
    out = PROTECT(liste(10, nm));
    if (code == 0) {
        funde(out, 0, nf, 1, &row, &type, &value, &info, &info2);
        ctx_init(&cx);
        st = sl_series_scan(&cx, XLENGTH(v), REAL(v), Rf_isNull(handel) ? 0 : XLENGTH(handel), h, j, rv, (int64_t) sv,
                            rg, &nf, XLENGTH(VECTOR_ELT(out, 0)), row, XLENGTH(VECTOR_ELT(out, 1)), type,
                            XLENGTH(VECTOR_ELT(out, 2)), value, XLENGTH(VECTOR_ELT(out, 3)), info,
                            XLENGTH(VECTOR_ELT(out, 4)), info2, (int64_t) (sizeof summ / sizeof summ[0]), summ, &first,
                            &last, &code, &wo);
        finish(&cx, st, 1);
    }
    s = Rf_allocVector(REALSXP, 7);
    SET_VECTOR_ELT(out, 5, s);
    for (int k = 0; k < 7; k++) REAL(s)[k] = (double) summ[k];
    SET_VECTOR_ELT(out, 6, Rf_ScalarInteger(first));
    SET_VECTOR_ELT(out, 7, Rf_ScalarInteger(last));
    SET_VECTOR_ELT(out, 8, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 9, Rf_ScalarInteger(wo));
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */

#include "slc_kon_idx.h"

extern "C" {

/* double-Vektor der Laenge n (n < 0: beliebig) oder NULL (opt) */
static const double *vek(SEXP x, R_xlen_t n, int opt, const char *what)
{
    if (opt && Rf_isNull(x)) return NULL;
    if (TYPEOF(x) != REALSXP || (n >= 0 && XLENGTH(x) != n)) bad(what);
    return REAL(x);
}

/* gehebelte Reihe (Indexwerte ungefuellt); handel logisch der Laenge n oder NULL (seit 1.7.0) */
SEXP C_sl_idx_leverage(SEXP idx, SEXP day, SEXP rt, SEXP handel, SEXP leverage, SEXP expense, SEXP spread, SEXP start)
{
    sl_ctx cx;
    R_xlen_t n = XLENGTH(idx);
    int st;
    SEXP o;
    vek(idx, -1, 0, "idx_leverage: idx"); vek(day, n, 0, "idx_leverage: day"); vek(rt, n, 0, "idx_leverage: rt");
    if (!Rf_isNull(handel) && (TYPEOF(handel) != LGLSXP || XLENGTH(handel) != n)) bad("idx_leverage: handel");
    o = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_idx_leverage(&cx, n, REAL(idx), XLENGTH(day), REAL(day), XLENGTH(rt), REAL(rt),
                         Rf_isNull(handel) ? 0 : XLENGTH(handel), Rf_isNull(handel) ? NULL : LOGICAL(handel),
                         num1(leverage, "idx_leverage: leverage"),
                         num1(expense, "idx_leverage: expense"), num1(spread, "idx_leverage: spread"),
                         num1(start, "idx_leverage: start"), REAL(o));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return o;
}

}

#include <limits.h>
#include <math.h>

#include "slc_gka_kal.h"

#include "slc_kon_kal.h"

extern "C" {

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

/* ── Datenaufbereitung (R/kon_data_prep.R) ── */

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
    st = sl_kal_align_col(&cx, n, REAL(dates), XLENGTH(fdates), REAL(fdates), XLENGTH(fv), REAL(fv),
                          int1k(rolle, "kal_align_col: rolle"), fu, num1(von, "kal_align_col: von"),
                          num1(bis, "kal_align_col: bis"),
                          num1(max_gap, "kal_align_col: max_gap"), 1 /* seit 1.7.0: per Datum */, REAL(v), LOGICAL(fl),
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
 * dates, avail (seit 1.7.0: Veroeffentlichungstage je Wert oder NULL). Typ wie ifelse(j > 0, v[j], NA_real_) bis 1.6.6: logisch, wenn kein Datum bekannt ist; double, wenn ein Datum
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
    if (avail != R_NilValue) {                                 /* seit 1.7.0: Veroeffentlichungstage (k) */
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
    st = sl_kal_macro(&cx, k, REAL(md), XLENGTH(vd), REAL(vd), (int64_t) num1(periods, "kal_macro: periods"), tf,
                      avail == R_NilValue ? 0 : XLENGTH(avail), avail == R_NilValue ? NULL : REAL(avail),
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
    st = sl_kal_splice(&cx, n, nc, XLENGTH(Vd), REAL(Vd), Rf_isNull(Fl) ? 0 : XLENGTH(Fl),
                       Rf_isNull(Fl) ? NULL : LOGICAL(Fl), REAL(lv), INTEGER(src), &a);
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
    st = sl_kal_umrechnen(&cx, XLENGTH(x), REAL(x), XLENGTH(f), REAL(f), int1k(modus, "kal_umrechnen: modus"),
                          num1(fb, "kal_umrechnen: fb"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */

#include <R_ext/Utils.h>

#include "slc_gkx_ctx.h"
#include "slc_models.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

/* ── Argumente ── */

static const double *dvec(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != REALSXP || (n >= 0 && XLENGTH(x) != n))
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss double%s sein", what, n >= 0 ? " passender Laenge" : "");
    return REAL(x);
}

static const int32_t *ivec(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != INTSXP || (n >= 0 && XLENGTH(x) != n))
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss integer%s sein", what, n >= 0 ? " passender Laenge" : "");
    return (const int32_t *) INTEGER(x);
}

static double d1(SEXP x, const char *what) { return dvec(x, 1, what)[0]; }

static int64_t len64(SEXP x) { return (int64_t) XLENGTH(x); }

/* kleine Anzahl oder R-Ganzzahl aus einer 64-Bit-Größe als int: Bereich prüfen */
static int int_n(int64_t v, const char *fn, const char *arg)
{
    if (v < 0 || v > 2147483647)
        Rf_errorcall(R_NilValue, "interner Fehler: %s: %s = %lld außerhalb [0, 2147483647]", fn, arg, (long long) v);
    return (int) v;
}

/* Matrix (double): Zeilen und Spalten */
static const double *dmat(SEXP x, int *nr, int *nc, const char *what)
{
    SEXP d;
    if (TYPEOF(x) != REALSXP) Rf_errorcall(R_NilValue, "interner Fehler: %s muss eine double-Matrix sein", what);
    d = Rf_getAttrib(x, R_DimSymbol);
    if (d == R_NilValue || XLENGTH(d) != 2) Rf_errorcall(R_NilValue, "interner Fehler: %s muss eine Matrix sein", what);
    *nr = INTEGER(d)[0]; *nc = INTEGER(d)[1];
    return REAL(x);
}

/* benannte Liste aus nn Elementen (Elemente geschuetzt uebergeben) */
static SEXP named(int nn, const char **nm, SEXP *el)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, nn)), names = PROTECT(Rf_allocVector(STRSXP, nn));
    int i;
    for (i = 0; i < nn; i++) { SET_VECTOR_ELT(out, i, el[i]); SET_STRING_ELT(names, i, Rf_mkCharCE(nm[i], CE_UTF8)); }
    Rf_setAttrib(out, R_NamesSymbol, names);
    UNPROTECT(2);
    return out;
}

static SEXP rvec(R_xlen_t n, const double *v)
{
    SEXP x = PROTECT(Rf_allocVector(REALSXP, n));
    if (n) memcpy(REAL(x), v, (size_t) n * sizeof(double));
    UNPROTECT(1);
    return x;
}

/* ── GARCH ── */

/* ── GPD ── */

/* ── DCC ── */

/* ── Backcast ── */

/* prob: list(x, c1, c2, lev, sp, dr, pos, logp, opt = c(objective, loss, horizon), hw); x, c2 NULL erlaubt */
typedef struct {
    int64_t m, nobs; int opt[3]; const double *x, *c1, *c2, *sp, *dr, *logp; const int32_t *pos; double lev, hw;
    int64_t nx, nc2, nsp, ndr, nlogp;   /* Längen der übergebenen Felder (NULL: 0) */
} bc_args;

static void bc_args_get(SEXP prob, bc_args *a)
{
    SEXP x, c2, op;
    if (TYPEOF(prob) != VECSXP || XLENGTH(prob) != 10) Rf_errorcall(R_NilValue, "interner Fehler: prob muss eine Liste mit 10 Eintraegen sein");
    a->c1 = dvec(VECTOR_ELT(prob, 1), -1, "c1");
    a->m = len64(VECTOR_ELT(prob, 1));
    x = VECTOR_ELT(prob, 0); c2 = VECTOR_ELT(prob, 2);
    a->x = Rf_isNull(x) ? NULL : dvec(x, a->m, "x");
    a->c2 = Rf_isNull(c2) ? NULL : dvec(c2, a->m, "c2");
    a->lev = d1(VECTOR_ELT(prob, 3), "lev");
    a->sp = dvec(VECTOR_ELT(prob, 4), a->m, "sp");
    a->dr = dvec(VECTOR_ELT(prob, 5), a->m, "dr");
    a->nobs = len64(VECTOR_ELT(prob, 6));
    a->pos = ivec(VECTOR_ELT(prob, 6), -1, "pos");
    a->logp = dvec(VECTOR_ELT(prob, 7), a->nobs, "logp");
    op = VECTOR_ELT(prob, 8);
    memcpy(a->opt, ivec(op, 3, "opt"), 3 * sizeof(int));
    a->hw = d1(VECTOR_ELT(prob, 9), "hw");
    a->nx = Rf_isNull(x) ? 0 : XLENGTH(x); a->nc2 = Rf_isNull(c2) ? 0 : XLENGTH(c2);
    a->nsp = XLENGTH(VECTOR_ELT(prob, 4)); a->ndr = XLENGTH(VECTOR_ELT(prob, 5));
    a->nlogp = XLENGTH(VECTOR_ELT(prob, 7));
}

/* Aufruf mit den Problemargumenten von bc_args (hnorm 0) */
#define BC_A(a) (a).m, (a).nx, (a).x, (a).c1, (a).nc2, (a).c2, (a).lev, (a).nsp, (a).sp, (a).ndr, (a).dr, (a).nobs, \
    (a).pos, (a).nlogp, (a).logp, (a).opt[0], (a).opt[1], (a).opt[2], (a).hw, 0

static SEXP ivec_r(R_xlen_t n, const int32_t *v)
{
    SEXP o = PROTECT(Rf_allocVector(INTSXP, n));
    if (n) memcpy(INTEGER(o), v, (size_t) n * sizeof(int));
    UNPROTECT(1);
    return o;
}

SEXP C_sl_backcast_obj(SEXP prob, SEXP par, SEXP fit, SEXP grad)
{
    static const char *nm[] = {"value", "gradient"};
    sl_ctx cx;
    bc_args a;
    int st, nf = int_n(len64(fit), "sl_backcast_obj", "nfit"), wg = lgl1(grad, "grad");
    double f = 0.0, g[3] = {0.0, 0.0, 0.0};
    SEXP el[2], out;
    bc_args_get(prob, &a);
    if (nf > 3) Rf_errorcall(R_NilValue, "interner Fehler: hoechstens 3 Parameter");
    ctx_init(&cx);
    st = sl_backcast_obj(&cx, BC_A(a), XLENGTH(par), dvec(par, 3, "par"), nf, ivec(fit, -1, "fit"), &f, wg ? g : NULL,
                         NULL, 0, NULL);
    finish(&cx, st, 0);
    el[0] = PROTECT(Rf_ScalarReal(f)); el[1] = PROTECT(wg ? rvec(nf, g) : R_NilValue);
    out = named(2, nm, el);
    UNPROTECT(2);
    return out;
}

/* Zielwert mit Fehlervektoren (objective wie prob): list(value, level, ret); level nur ohne objective 2 */
SEXP C_sl_backcast_err(SEXP prob, SEXP par)
{
    static const char *nm[] = {"value", "level", "ret"};
    sl_ctx cx;
    bc_args a;
    int st;
    int64_t nr;
    double f = 0.0;
    SEXP el[3], out;
    bc_args_get(prob, &a);
    nr = a.nobs > a.opt[2] ? a.nobs - a.opt[2] : 0;
    el[1] = PROTECT(Rf_allocVector(REALSXP, a.nobs));
    el[2] = PROTECT(Rf_allocVector(REALSXP, nr));
    ctx_init(&cx);
    st = sl_backcast_obj(&cx, BC_A(a), XLENGTH(par), dvec(par, 3, "par"), 0, NULL, &f, NULL, REAL(el[1]),
                         XLENGTH(el[2]), REAL(el[2]));
    finish(&cx, st, 2);
    el[0] = PROTECT(Rf_ScalarReal(f));
    out = named(3, nm, el);
    UNPROTECT(3);
    return out;
}

SEXP C_sl_backcast_loss(SEXP e, SEXP loss)
{
    sl_ctx cx;
    double v = 0.0;
    int st;
    const double *ev = dvec(e, -1, "e");
    ctx_init(&cx);
    st = sl_backcast_loss(&cx, XLENGTH(e), ev, Rf_asInteger(loss), &v);
    finish(&cx, st, 0);
    return Rf_ScalarReal(v);
}

/* Gitter: list(vals, best, value, metrics (6 Indizes oder NULL), rand) */
SEXP C_sl_backcast_grid(SEXP prob, SEXP par0, SEXP which, SEXP grid, SEXP metrics)
{
    static const char *nm[] = {"vals", "best", "value", "metrics", "rand"};
    sl_ctx cx;
    bc_args a;
    int st, met = lgl1(metrics, "metrics"), rand = 0;
    int64_t ib = 0;
    int32_t mb[6];
    double vmin = 0.0;
    const double *g = dvec(grid, -1, "grid");
    R_xlen_t ng = XLENGTH(grid);
    SEXP el[5], out;
    bc_args_get(prob, &a);
    el[0] = PROTECT(Rf_allocVector(REALSXP, ng));
    ctx_init(&cx);
    st = sl_backcast_grid(&cx, BC_A(a), XLENGTH(par0), dvec(par0, 3, "par0"), Rf_asInteger(which), ng, g, met,
                          REAL(el[0]), &ib, &vmin, (int64_t) (sizeof mb / sizeof mb[0]), mb, &rand);
    finish(&cx, st, 1);
    el[1] = PROTECT(Rf_ScalarInteger(int_n(ib, "sl_backcast_grid", "best"))); el[2] = PROTECT(Rf_ScalarReal(vmin));
    el[3] = PROTECT(met ? ivec_r(6, mb) : R_NilValue); el[4] = PROTECT(Rf_ScalarLogical(rand));
    out = named(5, nm, el);
    UNPROTECT(5);
    return out;
}

/* Brent: list(par, value, nbad, rand) */
SEXP C_sl_backcast_fit1(SEXP prob, SEXP par0, SEXP which, SEXP lo, SEXP hi, SEXP tol)
{
    static const char *nm[] = {"par", "value", "nbad", "rand"};
    sl_ctx cx;
    bc_args a;
    int st, rand = 0;
    int64_t nbad = 0;
    double t = 0.0, v = 0.0;
    SEXP el[4], out;
    bc_args_get(prob, &a);
    ctx_init(&cx);
    st = sl_backcast_fit1(&cx, BC_A(a), XLENGTH(par0), dvec(par0, 3, "par0"), Rf_asInteger(which), d1(lo, "lower"),
                          d1(hi, "upper"),
                          d1(tol, "tol"), &t, &v, &nbad, &rand);
    finish(&cx, st, 0);
    el[0] = PROTECT(Rf_ScalarReal(t)); el[1] = PROTECT(Rf_ScalarReal(v)); el[2] = PROTECT(Rf_ScalarReal((double) nbad));
    el[3] = PROTECT(Rf_ScalarLogical(rand));
    out = named(4, nm, el);
    UNPROTECT(4);
    return out;
}

/* BFGS: list(par, value, convergence) bzw. mit rand = TRUE zusätzlich rand (Bits je Parameter) */
SEXP C_sl_backcast_fit(SEXP prob, SEXP par0, SEXP fit, SEXP lo, SEXP hi, SEXP srand)
{
    static const char *nm[] = {"par", "value", "convergence", "rand"};
    sl_ctx cx;
    bc_args a;
    int st, nf = int_n(len64(fit), "sl_backcast_fit", "nfit"), code = 0, rand = 0, wr = lgl1(srand, "rand");
    double v = 0.0, p[3] = {0.0, 0.0, 0.0};
    SEXP el[4], out;
    bc_args_get(prob, &a);
    if (nf < 1 || nf > 3) Rf_errorcall(R_NilValue, "interner Fehler: 1 bis 3 Parameter");
    ctx_init(&cx);
    st = sl_backcast_fit(&cx, BC_A(a), XLENGTH(par0), dvec(par0, 3, "par0"), nf, ivec(fit, -1, "fit"), XLENGTH(lo),
                         dvec(lo, nf, "lower"), XLENGTH(hi), dvec(hi, nf, "upper"), 0, NULL, p, &v, &code, &rand);
    finish(&cx, st, 0);
    el[0] = PROTECT(rvec(nf, p)); el[1] = PROTECT(Rf_ScalarReal(v)); el[2] = PROTECT(Rf_ScalarInteger(code));
    el[3] = PROTECT(Rf_ScalarInteger(rand));
    out = named(wr ? 4 : 3, nm, el);
    UNPROTECT(4);
    return out;
}

/* Kennzahltabelle: Indizes 1..G (6) */
SEXP C_sl_backcast_metric_table(SEXP err)
{
    sl_ctx cx;
    int nr = 0, nc = 0, st;
    int32_t b[6];
    const double *e = dmat(err, &nr, &nc, "err_mat");
    ctx_init(&cx);
    st = sl_backcast_metric_table(&cx, nr, nc, XLENGTH(err), e, (int64_t) (sizeof b / sizeof b[0]), b, 0, NULL);
    finish(&cx, st, 0);
    return ivec_r(6, b);
}

/* Diagnosen: list(out (9), rel, flags) */
SEXP C_sl_backcast_diag(SEXP r, SEXP pos, SEXP logp, SEXP day)
{
    static const char *nm[] = {"out", "rel", "flags"};
    sl_ctx cx;
    int st, flags = 0;
    const int64_t no = len64(pos);
    SEXP el[3], out;
    el[0] = PROTECT(Rf_allocVector(REALSXP, 9)); el[1] = PROTECT(Rf_allocVector(REALSXP, no));
    ctx_init(&cx);
    st = sl_backcast_diag(&cx, len64(r), dvec(r, -1, "r"), no, ivec(pos, -1, "pos"), XLENGTH(logp),
                          dvec(logp, no, "logp"), XLENGTH(day), dvec(day, no, "day"), XLENGTH(el[0]), REAL(el[0]),
                          REAL(el[1]), &flags);
    finish(&cx, st, 2);
    el[2] = PROTECT(Rf_ScalarInteger(flags));
    out = named(3, nm, el);
    UNPROTECT(3);
    return out;
}

/* Vorbereitung: list(x, dd, ter_cost, fin, sp_unit, dr_unit) */
SEXP C_sl_backcast_prep(SEXP idx, SEXP day, SEXP ter, SEXP rate, SEXP lev, SEXP geom, SEXP tb, SEXP rb, SEXP lag)
{
    static const char *nm[] = {"x", "dd", "ter_cost", "fin", "sp_unit", "dr_unit"};
    sl_ctx cx;
    int st, k;
    const int64_t n = len64(idx);
    SEXP el[6], out;
    for (k = 0; k < 6; k++) el[k] = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_backcast_prep(&cx, n, dvec(idx, -1, "idx"), XLENGTH(day), dvec(day, n, "day"), XLENGTH(ter),
                          dvec(ter, n, "ter"), XLENGTH(rate), dvec(rate, n, "rate"),
                          d1(lev, "leverage"), lgl1(geom, "geometric"), d1(tb, "ter_basis"), d1(rb, "rate_basis"),
                          (int64_t) Rf_asInteger(lag), REAL(el[0]), REAL(el[1]), REAL(el[2]), REAL(el[3]), REAL(el[4]),
                          REAL(el[5]));
    finish(&cx, st, 6);
    out = named(6, nm, el);
    UNPROTECT(6);
    return out;
}

/* Modellrenditen (modell 0 Struktur, 1 linear, 2 Basis) */
SEXP C_sl_backcast_mr(SEXP modell, SEXP x, SEXP c1, SEXP c2, SEXP lev, SEXP ab, SEXP sp, SEXP dr, SEXP par)
{
    sl_ctx cx;
    int st;
    const int64_t n = len64(sp);
    SEXP out = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_backcast_mr(&cx, n, Rf_asInteger(modell), Rf_isNull(x) ? 0 : XLENGTH(x),
                        Rf_isNull(x) ? NULL : dvec(x, n, "x"),
                        Rf_isNull(c1) ? 0 : XLENGTH(c1), Rf_isNull(c1) ? NULL : dvec(c1, n, "c1"),
                        Rf_isNull(c2) ? 0 : XLENGTH(c2), Rf_isNull(c2) ? NULL : dvec(c2, n, "c2"), d1(lev, "lev"),
                        Rf_isNull(ab) ? 0 : XLENGTH(ab), Rf_isNull(ab) ? NULL : dvec(ab, 2, "ab"), dvec(sp, n, "sp"),
                        XLENGTH(dr), dvec(dr, n, "dr"), XLENGTH(par), dvec(par, 3, "par"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Lag-Suche: list(cors, sd0, lag, code) */
SEXP C_sl_backcast_lag(SEXP x, SEXP prod, SEXP lev)
{
    static const char *nm[] = {"cors", "sd0", "lag", "code"};
    sl_ctx cx;
    int st, lag = 0, code = 0, sd0[5];
    const int64_t n = len64(x);
    SEXP el[4], out;
    el[0] = PROTECT(Rf_allocVector(REALSXP, 5));
    ctx_init(&cx);
    st = sl_backcast_lag(&cx, n, dvec(x, -1, "x"), XLENGTH(prod), dvec(prod, n, "prod"), d1(lev, "leverage"),
                         XLENGTH(el[0]), REAL(el[0]), (int64_t) (sizeof sd0 / sizeof sd0[0]), sd0, &lag, &code);
    finish(&cx, st, 1);
    el[1] = PROTECT(ivec_r(5, (const int32_t *) sd0)); el[2] = PROTECT(Rf_ScalarInteger(lag));
    el[3] = PROTECT(Rf_ScalarInteger(code));
    out = named(4, nm, el);
    UNPROTECT(4);
    return out;
}

/* Fenster: list(w0, w1, pos, logp, code); lo <= 0: Fit-Fenster */
SEXP C_sl_backcast_window(SEXP prod, SEXP idx, SEXP day, SEXP start, SEXP end, SEXP lo, SEXP hi)
{
    static const char *nm[] = {"w0", "w1", "pos", "logp", "code"};
    sl_ctx cx;
    int st, code = 0;
    const int64_t n = len64(prod);
    int64_t w0 = 0, w1 = 0, no = 0;
    int32_t *pos = (int32_t *) R_alloc((size_t) n, sizeof(int32_t));
    double *lp = (double *) R_alloc((size_t) n, sizeof(double));
    SEXP el[5], out;
    ctx_init(&cx);
    st = sl_backcast_window(&cx, n, dvec(prod, -1, "prod"), XLENGTH(idx), dvec(idx, n, "idx"), XLENGTH(day),
                            dvec(day, n, "day"), d1(start, "start"), d1(end, "end"), 0, NULL,
                            (int64_t) Rf_asInteger(lo), (int64_t) Rf_asInteger(hi), &w0, &w1, n, pos, n, lp, &no,
                            &code);
    finish(&cx, st, 0);
    el[0] = PROTECT(Rf_ScalarInteger(int_n(w0, "sl_backcast_window", "w0")));
    el[1] = PROTECT(Rf_ScalarInteger(int_n(w1, "sl_backcast_window", "w1")));
    el[2] = PROTECT(ivec_r(no, pos)); el[3] = PROTECT(rvec(no, lp)); el[4] = PROTECT(Rf_ScalarInteger(code));
    out = named(5, nm, el);
    UNPROTECT(5);
    return out;
}

/* Regressionspaare: list(y, x) */
SEXP C_sl_backcast_regpairs(SEXP prod, SEXP x, SEXP dd, SEXP pos, SEXP lo)
{
    static const char *nm[] = {"y", "x", "dd"};
    sl_ctx cx;
    int st;
    const int64_t n = len64(prod), no = len64(pos);
    int64_t k = 0;
    double *y = (double *) R_alloc((size_t) (no + 1), sizeof(double)), *xx = (double *) R_alloc((size_t) (no + 1), sizeof(double));
    double *dz = (double *) R_alloc((size_t) (no + 1), sizeof(double));
    SEXP el[3], out;
    ctx_init(&cx);
    st = sl_backcast_regpairs(&cx, n, dvec(prod, -1, "prod"), XLENGTH(x), dvec(x, n, "x"), XLENGTH(dd),
                              dvec(dd, n, "dd"), no, ivec(pos, -1, "pos"), (int64_t) Rf_asInteger(lo), y, xx, dz, &k);
    finish(&cx, st, 0);
    el[0] = PROTECT(rvec(k, y)); el[1] = PROTECT(rvec(k, xx)); el[2] = PROTECT(rvec(k, dz));
    out = named(3, nm, el);
    UNPROTECT(3);
    return out;
}

/* Parametersatz: list(fit, codes) */
SEXP C_sl_backcast_fitset(SEXP modell, SEXP lev, SEXP fit)
{
    static const char *nm[] = {"fit", "codes"};
    sl_ctx cx;
    int st, nf = int_n(len64(fit), "sl_backcast_fitset", "nfit"), no = 0, nc = 0, codes[3];
    int32_t o[3];
    SEXP el[2], out;
    if (nf > 3) Rf_errorcall(R_NilValue, "interner Fehler: hoechstens 3 Parameter");
    ctx_init(&cx);
    st = sl_backcast_fitset(&cx, 0, Rf_asInteger(modell), d1(lev, "leverage"), nf, ivec(fit, -1, "fit"),
                            (int64_t) (sizeof o / sizeof o[0]), o, &no, (int64_t) (sizeof codes / sizeof codes[0]),
                            codes, &nc);
    finish(&cx, st, 0);
    el[0] = PROTECT(ivec_r(no, o)); el[1] = PROTECT(ivec_r(nc, (const int32_t *) codes));
    out = named(2, nm, el);
    UNPROTECT(2);
    return out;
}

/* Verkettungszeile: c(k0, last_obs, code) */
SEXP C_sl_backcast_k0(SEXP prod, SEXP day, SEXP modus, SEXP sday)
{
    sl_ctx cx;
    int st, code = 0;
    const int64_t n = len64(prod);
    int64_t k0 = 0, last = 0;
    int32_t r[3];
    ctx_init(&cx);
    st = sl_backcast_k0(&cx, n, dvec(prod, -1, "prod"), XLENGTH(day), dvec(day, n, "day"), Rf_asInteger(modus),
                        d1(sday, "splice"), &k0, &last, &code);
    finish(&cx, st, 0);
    r[0] = int_n(k0, "sl_backcast_k0", "k0"); r[1] = int_n(last, "sl_backcast_k0", "last_obs"); r[2] = code;
    return ivec_r(3, r);
}

/* Verkettung: list(value, ret, model, source, last_obs, f0) */
/* Reststreuung (seit 1.7.0): list(pool_n, back_n, out); draws NULL = nur die Zahlen */
SEXP C_sl_backcast_resid(SEXP prod, SEXP rmod, SEXP lo, SEXP hi, SEXP k0, SEXP draws)
{
    static const char *nm[] = {"pool_n", "back_n", "out"};
    sl_ctx cx;
    int st;
    const int64_t n = len64(prod);
    int64_t np = 0, nb = 0;
    SEXP el[3], out;
    el[2] = PROTECT(Rf_allocVector(REALSXP, Rf_isNull(draws) ? 0 : n));
    ctx_init(&cx);
    st = sl_backcast_resid(&cx, n, dvec(prod, -1, "prod"), XLENGTH(rmod), dvec(rmod, n, "r_mod"),
                           (int64_t) Rf_asInteger(lo), (int64_t) Rf_asInteger(hi), (int64_t) Rf_asInteger(k0),
                           Rf_isNull(draws) ? 0 : XLENGTH(draws), Rf_isNull(draws) ? NULL : ivec(draws, -1, "draws"),
                           &np, &nb,
                           Rf_isNull(draws) ? NULL : REAL(el[2]));
    finish(&cx, st, 1);
    el[0] = PROTECT(Rf_ScalarInteger(int_n(np, "sl_backcast_resid", "pool_n")));
    el[1] = PROTECT(Rf_ScalarInteger(int_n(nb, "sl_backcast_resid", "back_n")));
    out = named(3, nm, el);
    UNPROTECT(3);
    return out;
}

SEXP C_sl_backcast_chain(SEXP prod, SEXP idx, SEXP rmod, SEXP handel, SEXP resid, SEXP k0, SEXP fill, SEXP rebase)
{
    static const char *nm[] = {"value", "ret", "model", "source", "last_obs", "f0"};
    sl_ctx cx;
    int st, k;
    const int64_t m = len64(prod), n = Rf_isNull(handel) ? m : len64(handel);
    int64_t last = 0, f0 = 0;
    const int *hd = Rf_isNull(handel) ? NULL : ivec(handel, n, "handel");
    SEXP el[6], out;
    for (k = 0; k < 3; k++) el[k] = PROTECT(Rf_allocVector(REALSXP, n));
    el[3] = PROTECT(Rf_allocVector(INTSXP, n));
    ctx_init(&cx);
    st = sl_backcast_chain(&cx, n, XLENGTH(prod), dvec(prod, -1, "prod"), XLENGTH(idx), dvec(idx, m, "idx"),
                           XLENGTH(rmod), dvec(rmod, m, "r_mod"), hd, Rf_isNull(resid) ? 0 : XLENGTH(resid),
                           Rf_isNull(resid) ? NULL : dvec(resid, m, "resid"),
                           (int64_t) Rf_asInteger(k0), Rf_asInteger(fill), d1(rebase, "rebase"), REAL(el[0]), REAL(el[1]),
                           REAL(el[2]), INTEGER(el[3]), &last, &f0);
    finish(&cx, st, 4);
    el[4] = PROTECT(Rf_ScalarInteger(int_n(last, "sl_backcast_chain", "last_obs")));
    el[5] = PROTECT(Rf_ScalarInteger(int_n(f0, "sl_backcast_chain", "f0")));
    out = named(6, nm, el);
    UNPROTECT(6);
    return out;
}

/* ── MS-GARCH, HMM ── */

}  /* extern "C" */

#undef BC_A
