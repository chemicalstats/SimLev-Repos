/*
 * src/bst_r.cpp -- .Call-Huellen der Hilfsrechnungen des Bootstraps (seit 1.6.7; core/slc_bst.h)
 *
 * .ess_design (Zuteilung), .fit_tail, die Zweige evt und tails von .prepare_method_info, .prepare_regime_info,
 * .prepare_ms_info (nach dem Fit) und die Richtung der Kennzahlen in summary() einer Studie (R/bootstrap.R). Die R-Seite
 * prueft die Eingaben, setzt Namen und Meldungen aus den Codes; die Huellen pruefen nur Typen und Laengen (interne
 * Fehler). Registrierung in init.cpp. Gegenstuecke: python/src/_ext_slc_bst.cpp, julia/src/slib_bst.jl.
 */
#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_bst.h"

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

static R_xlen_t dlen(SEXP x, const char *what)
{
    if (TYPEOF(x) != REALSXP) bad(what);
    return XLENGTH(x);
}

static SEXP lgl_of(R_xlen_t n, const unsigned char *m)
{
    SEXP v = Rf_allocVector(LGLSXP, n);
    for (R_xlen_t i = 0; i < n; i++) LOGICAL(v)[i] = m[i];
    return v;
}

/* Zuteilung -> list(n_variants, weight_alloc, n_sims, total, weight, n_zero) */
SEXP C_sl_bst_ess_alloc(SEXP ess, SEXP group, SEXP budget)
{
    static const char *nm[] = {"n_variants", "weight_alloc", "n_sims", "total", "weight", "n_zero"};
    sl_ctx cx;
    R_xlen_t m = dlen(ess, "ess_alloc: ess");
    int64_t nz = 0;
    int st;
    SEXP out = PROTECT(liste(6, nm));
    if (group != R_NilValue && (TYPEOF(group) != INTSXP || XLENGTH(group) != m)) bad("ess_alloc: group");
    for (int k = 0; k < 5; k++) SET_VECTOR_ELT(out, k, Rf_allocVector(REALSXP, m));
    ctx_init(&cx);
    st = sl_bst_ess_alloc(&cx, m, REAL(ess), group == R_NilValue ? NULL : INTEGER(group), num1(budget, "budget"),
                          REAL(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 2)),
                          REAL(VECTOR_ELT(out, 3)), REAL(VECTOR_ELT(out, 4)), &nz);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 5, Rf_ScalarReal((double) nz));
    UNPROTECT(1);
    return out;
}

/* .fit_tail -> list(out = c(thresh, scale, shape), method, ne, mask, code) */
SEXP C_sl_bst_fit_tail(SEXP x, SEXP prob, SEXP left, SEXP regel)
{
    static const char *nm[] = {"out", "method", "ne", "mask", "code"};
    sl_ctx cx;
    R_xlen_t n = dlen(x, "fit_tail: x");
    int meth = 0, code = 0, st;
    int64_t ne = 0;
    SEXP out = PROTECT(liste(5, nm)), o = Rf_allocVector(REALSXP, 3);
    SET_VECTOR_ELT(out, 0, o);
    unsigned char *mask = (unsigned char *) R_alloc(n > 0 ? n : 1, 1);
    ctx_init(&cx);
    st = sl_bst_fit_tail(&cx, n, REAL(x), num1(prob, "prob"), lgl1(left, "left"), int1_strict(regel, "regel"), REAL(o),
                         &meth, &ne, mask, &code);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(meth));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger((int) ne));
    SET_VECTOR_ELT(out, 3, lgl_of(n, mask));
    SET_VECTOR_ELT(out, 4, Rf_ScalarInteger(code));
    UNPROTECT(1);
    return out;
}

/* evt/tails -> list(out_l, out_r, method, ne, mask_l, mask_r, bulk, code, seite) */
SEXP C_sl_bst_tail_info(SEXP x, SEXP prob, SEXP art, SEXP both, SEXP regel)
{
    static const char *nm[] = {"out_l", "out_r", "method", "ne", "mask_l", "mask_r", "bulk", "code", "seite"};
    sl_ctx cx;
    R_xlen_t n = dlen(x, "tail_info: x");
    int meth[2] = {0, 0}, code = 0, seite = 0, st;
    int64_t ne[2] = {0, 0};
    SEXP out = PROTECT(liste(9, nm)), ol = Rf_allocVector(REALSXP, 3), orr;
    SET_VECTOR_ELT(out, 0, ol);
    orr = Rf_allocVector(REALSXP, 3);
    SET_VECTOR_ELT(out, 1, orr);
    unsigned char *ml = (unsigned char *) R_alloc(n > 0 ? n : 1, 1), *mr = (unsigned char *) R_alloc(n > 0 ? n : 1, 1),
                  *bk = (unsigned char *) R_alloc(n > 0 ? n : 1, 1);
    ctx_init(&cx);
    st = sl_bst_tail_info(&cx, n, REAL(x), num1(prob, "prob"), int1_strict(art, "art"), lgl1(both, "both"),
                          int1_strict(regel, "regel"), REAL(ol), REAL(orr), meth, ne, ml, mr, bk, &code, &seite);
    finish(&cx, st, 1);
    SEXP mv = Rf_allocVector(INTSXP, 2);
    SET_VECTOR_ELT(out, 2, mv);
    INTEGER(mv)[0] = meth[0]; INTEGER(mv)[1] = meth[1];
    SEXP nv = Rf_allocVector(INTSXP, 2);
    SET_VECTOR_ELT(out, 3, nv);
    INTEGER(nv)[0] = (int) ne[0]; INTEGER(nv)[1] = (int) ne[1];
    SET_VECTOR_ELT(out, 4, lgl_of(n, ml));
    SET_VECTOR_ELT(out, 5, lgl_of(n, mr));
    SET_VECTOR_ELT(out, 6, lgl_of(n, bk));
    SET_VECTOR_ELT(out, 7, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 8, Rf_ScalarInteger(seite));
    UNPROTECT(1);
    return out;
}

/* .prepare_regime_info -> list(vol, reg, P) */
SEXP C_sl_bst_regime_info(SEXP x, SEXP day, SEXP window, SEXP K)
{
    static const char *nm[] = {"vol", "reg", "P"};
    sl_ctx cx;
    R_xlen_t n = dlen(x, "regime_info: x");
    int k = int1_strict(K, "K"), st;
    if (day != R_NilValue && dlen(day, "regime_info: day") != n) bad("regime_info: day");
    SEXP out = PROTECT(liste(3, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocVector(REALSXP, n));
    SET_VECTOR_ELT(out, 1, Rf_allocVector(INTSXP, n));
    SET_VECTOR_ELT(out, 2, Rf_allocMatrix(REALSXP, k > 0 ? k : 0, k > 0 ? k : 0));
    ctx_init(&cx);
    st = sl_bst_regime_info(&cx, n, REAL(x), day == R_NilValue ? NULL : REAL(day), num1(window, "window"), k,
                            REAL(VECTOR_ELT(out, 0)), INTEGER(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 2)));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* .prepare_ms_info nach dem Fit -> list(mu, phi, lambda, unc, delta, z, stat, pool_n) */
SEXP C_sl_bst_ms_info(SEXP ex, SEXP reg, SEXP s2, SEXP om, SEXP al, SEXP be, SEXP ga, SEXP P, SEXP flags)
{
    static const char *nm[] = {"mu", "phi", "lambda", "unc", "delta", "z", "stat", "pool_n"};
    sl_ctx cx;
    R_xlen_t n = dlen(ex, "ms_info: ex"), K = dlen(om, "ms_info: om");
    int st;
    if (TYPEOF(reg) != INTSXP || XLENGTH(reg) != n || dlen(s2, "ms_info: s2") != n || dlen(al, "ms_info: al") != K ||
        dlen(be, "ms_info: be") != K || dlen(ga, "ms_info: ga") != K || dlen(P, "ms_info: P") != K * K ||
        TYPEOF(flags) != INTSXP || XLENGTH(flags) != 3)
        bad("ms_info: Laengen");
    SEXP out = PROTECT(liste(8, nm));
    for (int k = 0; k < 4; k++) SET_VECTOR_ELT(out, k, Rf_allocVector(REALSXP, K));
    SET_VECTOR_ELT(out, 4, Rf_allocMatrix(REALSXP, K, K));
    SET_VECTOR_ELT(out, 5, Rf_allocVector(REALSXP, n));
    SET_VECTOR_ELT(out, 6, Rf_allocVector(REALSXP, K));
    int64_t *pn = (int64_t *) R_alloc(K > 0 ? K : 1, sizeof(int64_t));
    ctx_init(&cx);
    st = sl_bst_ms_info(&cx, n, (int) K, REAL(ex), INTEGER(reg), REAL(s2), REAL(om), REAL(al), REAL(be), REAL(ga),
                        REAL(P), INTEGER(flags)[0], INTEGER(flags)[1], INTEGER(flags)[2], REAL(VECTOR_ELT(out, 0)),
                        REAL(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 2)), REAL(VECTOR_ELT(out, 3)),
                        REAL(VECTOR_ELT(out, 4)), REAL(VECTOR_ELT(out, 5)), REAL(VECTOR_ELT(out, 6)), pn);
    finish(&cx, st, 1);
    SEXP pv = Rf_allocVector(INTSXP, K);
    SET_VECTOR_ELT(out, 7, pv);
    for (R_xlen_t i = 0; i < K; i++) INTEGER(pv)[i] = (int) pn[i];
    UNPROTECT(1);
    return out;
}

/* Richtung der Kennzahlen (1 = kleiner ist besser) */
SEXP C_sl_bst_richtung(SEXP metric, SEXP regel)
{
    if (TYPEOF(metric) != STRSXP) bad("richtung: metric");
    const int rg = int1_strict(regel, "richtung: regel");
    R_xlen_t n = XLENGTH(metric);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, n));
    for (R_xlen_t i = 0; i < n; i++)
        INTEGER(out)[i] = STRING_ELT(metric, i) == NA_STRING ? (rg == 1 ? 2 : 0)
                                                             : sl_bst_richtung(Rf_translateCharUTF8(STRING_ELT(metric, i)), rg);
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
