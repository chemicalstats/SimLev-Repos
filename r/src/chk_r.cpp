/*
 * src/chk_r.cpp -- .Call-Huellen der Ausloeser und der Pruefung von Kursreihen (seit 1.6.7; core/slc_chk.h)
 *
 * rebalance_trigger (R/compute_rebal_trigger.R) und series_check (R/data_prep.R). Die R-Seite prueft die Eingaben, setzt
 * Texte und Tabellen; die Huellen pruefen nur Typen und Laengen (interne Fehler). Funde unbekannter Zahl: erster Aufruf
 * zaehlt, zweiter fuellt. Registrierung in init.cpp. Gegenstuecke: python/src/_ext_slc_chk.cpp, julia/src/slib_chk.jl.
 */
#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_chk.h"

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

/* Ausloeser -> logischer Vektor (n) */
SEXP C_sl_trig_run(SEXP V, SEXP abs_, SEXP thr, SEXP grp, SEXP modus, SEXP regel, SEXP handel)
{
    sl_ctx cx;
    SEXP d = Rf_getAttrib(V, R_DimSymbol), out;
    R_xlen_t n, L, i;
    unsigned char *a, *t;
    int st;
    if (TYPEOF(V) != REALSXP || TYPEOF(d) != INTSXP || XLENGTH(d) != 2) bad("trig_run: V");
    n = INTEGER(d)[0]; L = INTEGER(d)[1];
    if (TYPEOF(abs_) != LGLSXP || XLENGTH(abs_) != L || TYPEOF(thr) != REALSXP || XLENGTH(thr) != L ||
        TYPEOF(grp) != INTSXP || XLENGTH(grp) != L) bad("trig_run: Teile");
    a = (unsigned char *) R_alloc((size_t) (L > 0 ? L : 1), 1);
    for (i = 0; i < L; i++) a[i] = LOGICAL(abs_)[i] == 1;
    t = (unsigned char *) R_alloc((size_t) (n > 0 ? n : 1), 1);
    const int *h = maske(handel, n, "trig_run: handel");
    ctx_init(&cx);
    st = sl_trig_run(&cx, n, L, REAL(V), a, REAL(thr), (const int32_t *) INTEGER(grp), int1_strict(modus, "trig_run: modus"),
                     int1_strict(regel, "trig_run: regel"), h, t);
    finish(&cx, st, 0);
    out = PROTECT(Rf_allocVector(LGLSXP, n));
    for (i = 0; i < n; i++) LOGICAL(out)[i] = t[i];
    UNPROTECT(1);
    return out;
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
    st = sl_series_dates(&cx, XLENGTH(day), REAL(day), rg, &nf, NULL, NULL, NULL, NULL, &gap);
    finish(&cx, st, 0);
    out = PROTECT(liste(5, nm));
    funde(out, 0, nf, 0, &row, &type, &value, &info, NULL);
    ctx_init(&cx);
    st = sl_series_dates(&cx, XLENGTH(day), REAL(day), rg, &nf, row, type, value, info, &gap);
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
    st = sl_series_scan(&cx, XLENGTH(v), REAL(v), h, j, rv, (int64_t) sv, rg, &nf, NULL, NULL, NULL, NULL, NULL, summ,
                        &first, &last, &code, &wo);
    finish(&cx, st, 0);
    out = PROTECT(liste(10, nm));
    if (code == 0) {
        funde(out, 0, nf, 1, &row, &type, &value, &info, &info2);
        ctx_init(&cx);
        st = sl_series_scan(&cx, XLENGTH(v), REAL(v), h, j, rv, (int64_t) sv, rg, &nf, row, type, value, info, info2,
                            summ, &first, &last, &code, &wo);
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
