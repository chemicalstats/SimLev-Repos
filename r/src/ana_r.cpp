/*
 * src/ana_r.cpp -- .Call-Huellen der Signal-Analyse und der Periodenrenditen (seit 1.6.7; core/slc_ana.h)
 *
 * signal_analysis (R/analysis_tests.R), .sl_poly_fit (R/slc_linalg.R) und .of_returns (R/overfitting.R). Die R-Seite
 * prueft die Eingaben, setzt Texte, Namen und Tabellen; die Huellen pruefen nur Typen und Laengen (interne Fehler).
 * Registrierung in init.cpp. Gegenstuecke: python/src/_ext_slc_ana.cpp, julia/src/slib_ana.jl.
 */
#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_ana.h"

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

/* Stichtage und Vorwaertsrenditen -> list(t0, fwd, n_inf) */
SEXP C_sl_ana_forward(SEXP px, SEXP horizon, SEXP step)
{
    static const char *nm[] = {"t0", "fwd", "n_inf"};
    sl_ctx cx;
    int64_t m = 0, ni = 0;
    int st;
    SEXP out, t0, fwd;
    need_real(px, "ana_forward: px");
    const int h = int1_strict(horizon, "ana_forward: horizon"), s = int1_strict(step, "ana_forward: step");
    ctx_init(&cx);
    st = sl_ana_forward(&cx, XLENGTH(px), REAL(px), h, s, &m, NULL, NULL, NULL);
    finish(&cx, st, 0);
    out = PROTECT(liste(3, nm));
    t0 = Rf_allocVector(INTSXP, m); SET_VECTOR_ELT(out, 0, t0);
    fwd = Rf_allocVector(REALSXP, m); SET_VECTOR_ELT(out, 1, fwd);
    st = sl_ana_forward(&cx, XLENGTH(px), REAL(px), h, s, &m, (int32_t *) INTEGER(t0), REAL(fwd), &ni);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 2, Rf_ScalarReal((double) ni));
    UNPROTECT(1);
    return out;
}

/* Bereichstabelle -> list(tab nlev x 10, used, overall, spread, verfahren, n_nan) */
SEXP C_sl_ana_bins(SEXP sig, SEXP fwd, SEXP code, SEXP nlev, SEXP horizon, SEXP step, SEXP day, SEXP ppy, SEXP regel)
{
    static const char *nm[] = {"tab", "used", "overall", "spread", "verfahren", "n_nan"};
    sl_ctx cx;
    R_xlen_t n, i;
    int st, verf = 0;
    int64_t nn[3] = {0, 0, 0};
    unsigned char *u;
    SEXP out, tab, used, x;
    need_real(sig, "ana_bins: sig"); need_real(fwd, "ana_bins: fwd"); need_real(day, "ana_bins: day");
    n = XLENGTH(sig);
    if (XLENGTH(fwd) != n || TYPEOF(code) != INTSXP || XLENGTH(code) != n) bad("ana_bins: Laengen");
    const int nl = int1_strict(nlev, "ana_bins: nlev");
    if (nl < 1) bad("ana_bins: nlev");
    out = PROTECT(liste(6, nm));
    tab = Rf_allocMatrix(REALSXP, nl, 10); SET_VECTOR_ELT(out, 0, tab);
    used = Rf_allocVector(LGLSXP, nl); SET_VECTOR_ELT(out, 1, used);
    SET_VECTOR_ELT(out, 2, Rf_allocVector(REALSXP, 6));
    SET_VECTOR_ELT(out, 3, Rf_allocVector(REALSXP, 3));
    u = (unsigned char *) R_alloc((size_t) nl, 1);
    ctx_init(&cx);
    st = sl_ana_bins(&cx, n, REAL(sig), REAL(fwd), (const int32_t *) INTEGER(code), nl,
                     int1_strict(horizon, "ana_bins: horizon"), int1_strict(step, "ana_bins: step"), XLENGTH(day),
                     REAL(day), num1(ppy, "ana_bins: ppy"), int1_strict(regel, "ana_bins: regel"), REAL(tab), u,
                     REAL(VECTOR_ELT(out, 2)), REAL(VECTOR_ELT(out, 3)), &verf, nn);
    finish(&cx, st, 1);
    for (i = 0; i < nl; i++) LOGICAL(used)[i] = u[i];
    SET_VECTOR_ELT(out, 4, Rf_ScalarInteger(verf));
    x = Rf_allocVector(REALSXP, 3); SET_VECTOR_ELT(out, 5, x);
    for (i = 0; i < 3; i++) REAL(x)[i] = (double) nn[i];
    UNPROTECT(1);
    return out;
}

/* Mittel und Anzahl je Zelle -> list(mean n1 x n2, n n1 x n2 integer) */
SEXP C_sl_ana_group_mean(SEXP x, SEXP g1, SEXP n1, SEXP g2, SEXP n2)
{
    static const char *nm[] = {"mean", "n"};
    sl_ctx cx;
    R_xlen_t n, i;
    int st;
    int64_t *c;
    SEXP out, cn;
    need_real(x, "ana_group_mean: x");
    n = XLENGTH(x);
    if (TYPEOF(g1) != INTSXP || XLENGTH(g1) != n || TYPEOF(g2) != INTSXP || XLENGTH(g2) != n) bad("ana_group_mean: Gruppen");
    const int a = int1_strict(n1, "ana_group_mean: n1"), b = int1_strict(n2, "ana_group_mean: n2");
    if (a < 1 || b < 1) bad("ana_group_mean: Zahl der Gruppen");
    out = PROTECT(liste(2, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocMatrix(REALSXP, a, b));
    cn = Rf_allocMatrix(INTSXP, a, b); SET_VECTOR_ELT(out, 1, cn);
    c = (int64_t *) R_alloc((size_t) a * b, sizeof(int64_t));
    ctx_init(&cx);
    st = sl_ana_group_mean(&cx, n, REAL(x), (const int32_t *) INTEGER(g1), a, (const int32_t *) INTEGER(g2), b,
                           REAL(VECTOR_ELT(out, 0)), c);
    finish(&cx, st, 1);
    for (i = 0; i < (R_xlen_t) a * b; i++) INTEGER(cn)[i] = (int) c[i];
    UNPROTECT(1);
    return out;
}

/* Polynom -> list(coefficients, fitted, basis, r_squared, rank, grad) */
SEXP C_sl_ana_polyfit(SEXP x, SEXP y, SEXP degree)
{
    static const char *nm[] = {"coefficients", "fitted", "basis", "r_squared", "rank", "grad"};
    sl_ctx cx;
    R_xlen_t n;
    int st, rk = 0, gr = 0;
    double r2 = 0;
    SEXP out;
    need_real(x, "ana_polyfit: x"); need_real(y, "ana_polyfit: y");
    n = XLENGTH(x);
    if (XLENGTH(y) != n) bad("ana_polyfit: Laengen");
    const int d = int1_strict(degree, "ana_polyfit: degree");
    if (d < 0) bad("ana_polyfit: degree");
    out = PROTECT(liste(6, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocVector(REALSXP, (R_xlen_t) d + 1));
    SET_VECTOR_ELT(out, 1, Rf_allocVector(REALSXP, n));
    SET_VECTOR_ELT(out, 2, Rf_allocVector(REALSXP, 2));
    ctx_init(&cx);
    st = sl_ana_polyfit(&cx, n, REAL(x), REAL(y), d, REAL(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 1)),
                        REAL(VECTOR_ELT(out, 2)), &r2, &rk, &gr);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 3, Rf_ScalarReal(r2));
    SET_VECTOR_ELT(out, 4, Rf_ScalarInteger(rk));
    SET_VECTOR_ELT(out, 5, Rf_ScalarInteger(gr));
    UNPROTECT(1);
    return out;
}

/* Periodenrenditen -> Matrix G x N (ohne Namen) */
SEXP C_sl_ana_period_returns(SEXP R, SEXP last)
{
    sl_ctx cx;
    SEXP d = Rf_getAttrib(R, R_DimSymbol), out;
    R_xlen_t n, N, G, i;
    int64_t *l;
    int st;
    if (TYPEOF(R) != REALSXP || TYPEOF(d) != INTSXP || XLENGTH(d) != 2) bad("ana_period_returns: R");
    n = INTEGER(d)[0]; N = INTEGER(d)[1];
    if (TYPEOF(last) != INTSXP && TYPEOF(last) != REALSXP) bad("ana_period_returns: last");
    G = XLENGTH(last);
    l = (int64_t *) R_alloc((size_t) (G > 0 ? G : 1), sizeof(int64_t));
    for (i = 0; i < G; i++) l[i] = TYPEOF(last) == INTSXP ? (int64_t) INTEGER(last)[i] : (int64_t) REAL(last)[i];
    out = PROTECT(Rf_allocMatrix(REALSXP, G, N));
    ctx_init(&cx);
    st = sl_ana_period_returns(&cx, n, N, REAL(R), G, l, REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

} /* extern "C" */
