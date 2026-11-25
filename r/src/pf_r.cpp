/*
 * src/pf_r.cpp -- .Call-Huellen der Portfolio-Schaetzer (seit 1.6.7; core/slc_pf.h)
 *
 * .opt_cov, .risk_parity, .hrp und die Masken von portfolio_cpcv (R/optimize.R). Die R-Seite prueft die Eingaben, setzt
 * Namen und Meldungen aus den Codes; die Huellen pruefen nur Typen und Laengen (interne Fehler). Registrierung in
 * init.cpp. Gegenstuecke: python/src/_ext_slc_pf.cpp, julia/src/slib_pf.jl.
 */
#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_pf.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* double-Matrix: Zeilen und Spalten */
static void mat(SEXP x, int *nr, int *nc, const char *what)
{
    SEXP d = Rf_getAttrib(x, R_DimSymbol);
    if (TYPEOF(x) != REALSXP || TYPEOF(d) != INTSXP || XLENGTH(d) != 2) bad(what);
    *nr = INTEGER(d)[0]; *nc = INTEGER(d)[1];
}

static SEXP liste(int n, const char **nm)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, n)), s = PROTECT(Rf_allocVector(STRSXP, n));
    for (int i = 0; i < n; i++) SET_STRING_ELT(s, i, Rf_mkChar(nm[i]));
    Rf_setAttrib(out, R_NamesSymbol, s);
    UNPROTECT(2);
    return out;
}

/* Kovarianzschaetzer -> list(S, code, warn, msg) (warn: Warnstellen von cov2cor in Reihenfolge; msg: Text bei code 4) */
SEXP C_sl_pf_cov(SEXP R, SEXP type, SEXP scale)
{
    static const char *nm[] = {"S", "code", "warn", "msg"};
    sl_ctx cx;
    int T, N, code = 0, w[16], nw = 0, st;
    SEXP S, out, wv;
    mat(R, &T, &N, "pf_cov: R");
    S = PROTECT(Rf_allocMatrix(REALSXP, N, N));
    ctx_init(&cx);
    st = sl_pf_cov(&cx, T, N, REAL(R), int1_strict(type, "pf_cov: type"), num1(scale, "pf_cov: scale"), REAL(S),
                   &code, w, 16, &nw);
    finish(&cx, st, 1);
    if (nw > 16) nw = 16;
    out = PROTECT(liste(4, nm));
    wv = Rf_allocVector(INTSXP, nw);
    SET_VECTOR_ELT(out, 2, wv);
    for (int i = 0; i < nw; i++) INTEGER(wv)[i] = w[i];
    SET_VECTOR_ELT(out, 0, S);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 3, Rf_ScalarString(Rf_mkCharCE(code == 4 ? cx.msg : "", CE_UTF8)));
    UNPROTECT(2);
    return out;
}

/* Risikoparitaet -> list(w, code, warn, msg) (warn: sqrt mit negativem Wert, Zahl der log-Aufrufe mit NaN; msg: Text
 * bei code 4) */
SEXP C_sl_pf_risk_parity(SEXP S, SEXP b)
{
    static const char *nm[] = {"w", "code", "warn", "msg"};
    sl_ctx cx;
    int nr, N, code = 0, st;
    int64_t nw[2] = {0, 0};
    SEXP w, out, wv;
    mat(S, &nr, &N, "pf_risk_parity: S");
    if (nr != N || TYPEOF(b) != REALSXP || XLENGTH(b) != N) bad("pf_risk_parity: b");
    w = PROTECT(Rf_allocVector(REALSXP, N));
    ctx_init(&cx);
    st = sl_pf_risk_parity(&cx, N, REAL(S), REAL(b), REAL(w), &code, nw);
    finish(&cx, st, 1);
    out = PROTECT(liste(4, nm));
    SET_VECTOR_ELT(out, 0, w);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 3, Rf_ScalarString(Rf_mkCharCE(code == 4 ? cx.msg : "", CE_UTF8)));
    wv = Rf_allocVector(REALSXP, 2);
    SET_VECTOR_ELT(out, 2, wv);
    REAL(wv)[0] = (double) nw[0]; REAL(wv)[1] = (double) nw[1];
    UNPROTECT(2);
    return out;
}

/* HRP -> list(w, warn, code) */
SEXP C_sl_pf_hrp(SEXP S)
{
    static const char *nm[] = {"w", "warn", "code"};
    sl_ctx cx;
    int nr, N, nw = 0, code = 0, st;
    SEXP w, out;
    mat(S, &nr, &N, "pf_hrp: S");
    if (nr != N) bad("pf_hrp: S");
    w = PROTECT(Rf_allocVector(REALSXP, N));
    ctx_init(&cx);
    st = sl_pf_hrp(&cx, N, REAL(S), REAL(w), &nw, &code);
    finish(&cx, st, 1);
    out = PROTECT(liste(3, nm));
    SET_VECTOR_ELT(out, 0, w);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(nw));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(code));
    UNPROTECT(2);
    return out;
}

/* Masken einer Aufteilung von portfolio_cpcv -> list(test, train) (logisch) */
SEXP C_sl_pf_cpcv_masks(SEXP grp, SEXP combo, SEXP purge, SEXP embargo)
{
    static const char *nm[] = {"test", "train"};
    sl_ctx cx;
    R_xlen_t T = XLENGTH(grp), i;
    int k = (int) XLENGTH(combo), st;
    unsigned char *te, *tr;
    SEXP out, a, b;
    if (TYPEOF(grp) != INTSXP || TYPEOF(combo) != INTSXP) bad("pf_cpcv_masks: grp, combo");
    te = (unsigned char *) R_alloc((size_t) (T > 0 ? T : 1), 1);
    tr = (unsigned char *) R_alloc((size_t) (T > 0 ? T : 1), 1);
    ctx_init(&cx);
    st = sl_pf_cpcv_masks(&cx, T, (const int32_t *) INTEGER(grp), k, (const int32_t *) INTEGER(combo),
                          (int64_t) num1(purge, "pf_cpcv_masks: purge"), (int64_t) num1(embargo, "pf_cpcv_masks: embargo"),
                          te, tr);
    finish(&cx, st, 0);
    out = PROTECT(liste(2, nm));
    a = Rf_allocVector(LGLSXP, T);
    SET_VECTOR_ELT(out, 0, a);
    b = Rf_allocVector(LGLSXP, T);
    SET_VECTOR_ELT(out, 1, b);
    for (i = 0; i < T; i++) { LOGICAL(a)[i] = te[i]; LOGICAL(b)[i] = tr[i]; }
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
