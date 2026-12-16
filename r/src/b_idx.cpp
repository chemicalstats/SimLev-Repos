/* r/src/b_idx.cpp -- .Call-Hüllen des Bereichs IDX (Registrierung in init.cpp). */

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_idx_idx.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* double-Vektor der Laenge n (n < 0: beliebig) oder NULL (opt) */
static const double *vek(SEXP x, R_xlen_t n, int opt, const char *what)
{
    if (opt && Rf_isNull(x)) return NULL;
    if (TYPEOF(x) != REALSXP || (n >= 0 && XLENGTH(x) != n)) bad(what);
    return REAL(x);
}

/* Anleihe-Index -> list(index, duration, convexity, bad) */
SEXP C_sl_idx_bond(SEXP y, SEXP day, SEXP maturity, SEXP m, SEXP exact, SEXP start)
{
    sl_ctx cx;
    R_xlen_t n = XLENGTH(y);
    int64_t b = 0;
    int st;
    SEXP o, du, cv, out, nm;
    vek(y, -1, 0, "idx_bond: y"); vek(day, n, 0, "idx_bond: day");
    o = PROTECT(Rf_allocVector(REALSXP, n)); du = PROTECT(Rf_allocVector(REALSXP, n));
    cv = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_idx_bond(&cx, n, REAL(y), XLENGTH(day), REAL(day), num1(maturity, "idx_bond: maturity"),
                     num1(m, "idx_bond: m"), lgl1(exact, "idx_bond: exact"), num1(start, "idx_bond: start"), REAL(o),
                     REAL(du), REAL(cv), &b);
    finish(&cx, st, 3);
    out = PROTECT(Rf_allocVector(VECSXP, 4)); nm = PROTECT(Rf_allocVector(STRSXP, 4));
    SET_VECTOR_ELT(out, 0, o); SET_VECTOR_ELT(out, 1, du); SET_VECTOR_ELT(out, 2, cv);
    SET_VECTOR_ELT(out, 3, Rf_ScalarReal((double) b));
    SET_STRING_ELT(nm, 0, Rf_mkChar("index")); SET_STRING_ELT(nm, 1, Rf_mkChar("duration"));
    SET_STRING_ELT(nm, 2, Rf_mkChar("convexity")); SET_STRING_ELT(nm, 3, Rf_mkChar("bad"));
    Rf_setAttrib(out, R_NamesSymbol, nm);
    UNPROTECT(5);
    return out;
}

/* Geldmarkt-Index -> list(index, bad) */
SEXP C_sl_idx_money_market(SEXP i, SEXP day, SEXP spread, SEXP basis, SEXP start)
{
    sl_ctx cx;
    R_xlen_t n = XLENGTH(i);
    int64_t b = 0;
    int st;
    SEXP o, out, nm;
    vek(i, -1, 0, "idx_money_market: i"); vek(day, n, 0, "idx_money_market: day");
    o = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_idx_money_market(&cx, n, REAL(i), XLENGTH(day), REAL(day), num1(spread, "idx_money_market: spread"),
                             num1(basis, "idx_money_market: basis"), num1(start, "idx_money_market: start"), REAL(o), &b);
    finish(&cx, st, 1);
    out = PROTECT(Rf_allocVector(VECSXP, 2)); nm = PROTECT(Rf_allocVector(STRSXP, 2));
    SET_VECTOR_ELT(out, 0, o); SET_VECTOR_ELT(out, 1, Rf_ScalarReal((double) b));
    SET_STRING_ELT(nm, 0, Rf_mkChar("index")); SET_STRING_ELT(nm, 1, Rf_mkChar("bad"));
    Rf_setAttrib(out, R_NamesSymbol, nm);
    UNPROTECT(3);
    return out;
}

/* waehrungsgesicherte Reihe; start NULL = erster Kurs */
SEXP C_sl_idx_hedged(SEXP x, SEXP id, SEXP ifr, SEXP day, SEXP cost, SEXP basis, SEXP start)
{
    sl_ctx cx;
    R_xlen_t n = XLENGTH(x);
    int st, hs = !Rf_isNull(start);
    SEXP o;
    vek(x, -1, 0, "idx_hedged: x"); vek(id, n, 0, "idx_hedged: id"); vek(ifr, n, 0, "idx_hedged: ifr");
    vek(day, n, 0, "idx_hedged: day");
    o = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_idx_hedged(&cx, n, REAL(x), XLENGTH(id), REAL(id), XLENGTH(ifr), REAL(ifr), XLENGTH(day), REAL(day),
                       num1(cost, "idx_hedged: cost"),
                       num1(basis, "idx_hedged: basis"), hs, hs ? num1(start, "idx_hedged: start") : 0.0, REAL(o));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return o;
}

/* Total-Return-Index; D, y, day, start jeweils NULL = keine bzw. erster Kurs */
SEXP C_sl_idx_total_return(SEXP p, SEXP D, SEXP y, SEXP withholding, SEXP day, SEXP start)
{
    sl_ctx cx;
    R_xlen_t n = XLENGTH(p), ny = Rf_isNull(y) ? 0 : XLENGTH(y);
    int st, hs = !Rf_isNull(start);
    const double *dv, *yv, *tv;
    SEXP o;
    vek(p, -1, 0, "idx_total_return: p");
    dv = vek(D, n, 1, "idx_total_return: D"); yv = vek(y, -1, 1, "idx_total_return: y");
    tv = vek(day, n, 1, "idx_total_return: day");
    if (ny != 0 && ny != 1 && ny != n) bad("idx_total_return: y");
    o = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_idx_total_return(&cx, n, REAL(p), dv ? XLENGTH(D) : 0, dv, ny, yv,
                             num1(withholding, "idx_total_return: withholding"), tv ? XLENGTH(day) : 0, tv, hs,
                             hs ? num1(start, "idx_total_return: start") : 0.0, REAL(o));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return o;
}

}
