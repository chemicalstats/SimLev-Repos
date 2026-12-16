/* r/src/b_gsp.cpp -- .Call-Hüllen des Bereichs GSP (Registrierung in init.cpp). */

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_gpa_prep.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

static double num1_bad(SEXP x, const char *what)   /* Meldung ueber bad(), anders als num1 */
{
    if (TYPEOF(x) != REALSXP || XLENGTH(x) != 1) bad(what);
    return REAL(x)[0];
}

static int int1(SEXP x, const char *what)
{
    if (TYPEOF(x) != INTSXP || XLENGTH(x) != 1 || INTEGER(x)[0] == NA_INTEGER) bad(what);
    return INTEGER(x)[0];
}

/* ── qt/pt auf mehreren Threads ── */
typedef int (*tmt_fn)(sl_ctx *, int64_t, const double *, double, int, double *, int);

static SEXP tdist_mt(tmt_fn f, SEXP x, SEXP df, SEXP lower, SEXP nthreads)
{
    sl_ctx cx;
    SEXP out;
    int st;
    if (TYPEOF(x) != REALSXP) bad("x muss double sein");
    const int lt = lgl1(lower, "lower.tail");   /* seit 1.6.4 die gemeinsame Hilfe (P14-R11; bis 1.6.3 von Hand) */
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, XLENGTH(x)));
    st = f(&cx, XLENGTH(x), REAL(x), num1_bad(df, "df"), lt, REAL(out), int1(nthreads, "nthreads"));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_pt_mt(SEXP x, SEXP df, SEXP lower, SEXP nt) { return tdist_mt(sl_pt_mt, x, df, lower, nt); }
SEXP C_sl_qt_mt(SEXP p, SEXP df, SEXP lower, SEXP nt) { return tdist_mt(sl_qt_mt, p, df, lower, nt); }

}  /* extern "C" */

#include <R_ext/Utils.h>

#include <inttypes.h>
#include <stdio.h>

#include "slc.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

/* ── weitere Hilfen ── */

/* ── Zustand ── */

/* ── Ziehungen ── */

typedef int (*draw2_fn)(sl_ctx *, sl_rng *, int64_t, double, double, double *);
typedef int (*draw1_fn)(sl_ctx *, sl_rng *, int64_t, double, double *);

/* ── Verteilungen (elementweise; Parameter skalar) ── */

SEXP C_sl_pnorm(SEXP x, SEXP mu, SEXP sd, SEXP lower)
{
    sl_ctx cx;
    SEXP out;
    int st;
    need_real(x, "x");
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, XLENGTH(x)));
    st = sl_pnorm(&cx, XLENGTH(x), REAL(x), num1(mu, "mean"), num1(sd, "sd"), lgl1(lower, "lower.tail"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_qnorm(SEXP p, SEXP mu, SEXP sd, SEXP lower)
{
    sl_ctx cx;
    SEXP out;
    int st;
    need_real(p, "p");
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, XLENGTH(p)));
    st = sl_qnorm(&cx, XLENGTH(p), REAL(p), num1(mu, "mean"), num1(sd, "sd"), lgl1(lower, "lower.tail"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_dnorm(SEXP x, SEXP mu, SEXP sd, SEXP give_log)
{
    sl_ctx cx;
    SEXP out;
    int st;
    need_real(x, "x");
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, XLENGTH(x)));
    st = sl_dnorm(&cx, XLENGTH(x), REAL(x), num1(mu, "mean"), num1(sd, "sd"), lgl1(give_log, "log"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

typedef int (*unary_fn)(sl_ctx *, int64_t, const double *, double *);

static SEXP unary(unary_fn f, SEXP x)
{
    sl_ctx cx;
    SEXP out;
    int st;
    need_real(x, "x");
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, XLENGTH(x)));
    st = f(&cx, XLENGTH(x), REAL(x), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_erfc(SEXP x) { return unary(sl_erfc_v, x); }
SEXP C_sl_lgamma(SEXP x) { return unary(sl_lgamma, x); }
SEXP C_sl_plogis(SEXP x) { return unary(sl_plogis, x); }
SEXP C_sl_qlogis(SEXP p) { return unary(sl_qlogis, p); }

SEXP C_sl_pbeta(SEXP x, SEXP a, SEXP b, SEXP lower)
{
    sl_ctx cx;
    SEXP out;
    int st;
    need_real(x, "x");
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, XLENGTH(x)));
    st = sl_pbeta(&cx, XLENGTH(x), REAL(x), num1(a, "shape1"), num1(b, "shape2"), lgl1(lower, "lower.tail"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
