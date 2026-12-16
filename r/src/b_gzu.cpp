/* r/src/b_gzu.cpp -- .Call-Hüllen des Bereichs GZU (Registrierung in init.cpp). */

#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#include <inttypes.h>
#include <stdio.h>
#include <string.h>

#include "slc_gkx_ctx.h"
#include "slc_gzu_rng.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */
#include "b_gzu.h"   /* Zufallszustand raw(32), Paar list(Ergebnis, Zustand) */

/* ── weitere Hilfen ── */

static int64_t count1(SEXP x, const char *what)
{
    double v = num1(x, what);
    if (!(v >= 0 && v <= 4503599627370496.0) || v != (double) (int64_t) v)
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss eine ganze Zahl >= 0 sein", what);
    return (int64_t) v;
}

/* ── Zustand ── */

SEXP C_sl_rng_seed(SEXP seed)
{
    sl_rng r;
    double v = num1(seed, "seed");
    sl_rng_seed(&r, (int64_t) v);        /* R/gzu_slc.R prueft: ganzzahlig, |seed| < 2^53 */
    return new_state(&r);
}

SEXP C_sl_rng_seed_entropy(SEXP t_ns, SEXP pid, SEXP counter)
{
    sl_rng r;
    double a = num1(t_ns, "t_ns"), b = num1(pid, "pid"), c = num1(counter, "counter");
    uint64_t ua = (a > 0 && a < 1.8e19) ? (uint64_t) a : 0u;
    uint64_t ub = (b > 0 && b < 1.8e19) ? (uint64_t) b : 0u;
    uint64_t uc = (c > 0 && c < 1.8e19) ? (uint64_t) c : 0u;
    sl_rng_seed_entropy(&r, ua, ub, uc);
    return new_state(&r);
}

SEXP C_sl_rng_streams(SEXP state, SEXP n)
{
    sl_rng r, *buf;
    sl_ctx cx;
    int64_t k = count1(n, "n"), i;
    int st;
    SEXP out;
    get_state(state, &r);
    ctx_init(&cx);
    buf = (sl_rng *) R_alloc((size_t) (k > 0 ? k : 1), sizeof(sl_rng));
    st = sl_rng_streams(&cx, &r, k, buf);
    finish(&cx, st, 0);
    out = PROTECT(Rf_allocVector(VECSXP, (R_xlen_t) k));
    for (i = 0; i < k; i++) SET_VECTOR_ELT(out, (R_xlen_t) i, new_state(&buf[i]));
    UNPROTECT(1);
    return out;
}

SEXP C_sl_rng_seed31(SEXP state)
{
    sl_rng r;
    SEXP v;
    get_state(state, &r);
    v = PROTECT(Rf_ScalarInteger((int) sl_rng_seed31(&r)));
    v = pair(v, &r);
    UNPROTECT(1);
    return v;
}

SEXP C_sl_rng_hex(SEXP state)
{
    sl_rng r;
    char buf[17];
    int i;
    SEXP out;
    get_state(state, &r);
    out = PROTECT(Rf_allocVector(STRSXP, 4));
    for (i = 0; i < 4; i++) {
        snprintf(buf, sizeof buf, "%016" PRIx64, r.s[i]);
        SET_STRING_ELT(out, i, Rf_mkChar(buf));
    }
    UNPROTECT(1);
    return out;
}

SEXP C_sl_rng_u64(SEXP state, SEXP n)
{
    sl_rng r;
    char buf[17];
    int64_t k = count1(n, "n"), i;
    SEXP out, res;
    get_state(state, &r);
    out = PROTECT(Rf_allocVector(STRSXP, (R_xlen_t) k));
    for (i = 0; i < k; i++) {
        snprintf(buf, sizeof buf, "%016" PRIx64, sl_rng_next(&r));
        SET_STRING_ELT(out, (R_xlen_t) i, Rf_mkChar(buf));
    }
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

/* ── Ziehungen ── */

typedef int (*draw2_fn)(sl_ctx *, sl_rng *, int64_t, double, double, double *);
typedef int (*draw1_fn)(sl_ctx *, sl_rng *, int64_t, double, double *);

static SEXP draw2(draw2_fn f, SEXP state, SEXP n, SEXP a, SEXP b)
{
    sl_rng r;
    sl_ctx cx;
    int64_t k = count1(n, "n");
    double pa = num1(a, "Parameter"), pb = num1(b, "Parameter");
    int st;
    SEXP out, res;
    get_state(state, &r);
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) k));
    st = f(&cx, &r, k, pa, pb, REAL(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

static SEXP draw1(draw1_fn f, SEXP state, SEXP n, SEXP a)
{
    sl_rng r;
    sl_ctx cx;
    int64_t k = count1(n, "n");
    double pa = num1(a, "Parameter");
    int st;
    SEXP out, res;
    get_state(state, &r);
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) k));
    st = f(&cx, &r, k, pa, REAL(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_runif(SEXP state, SEXP n, SEXP a, SEXP b) { return draw2(sl_runif, state, n, a, b); }
SEXP C_sl_rnorm(SEXP state, SEXP n, SEXP mu, SEXP sd) { return draw2(sl_rnorm, state, n, mu, sd); }
SEXP C_sl_rgamma(SEXP state, SEXP n, SEXP shape, SEXP scale) { return draw2(sl_rgamma, state, n, shape, scale); }
SEXP C_sl_rexp(SEXP state, SEXP n, SEXP rate) { return draw1(sl_rexp, state, n, rate); }
SEXP C_sl_rgeom(SEXP state, SEXP n, SEXP p) { return draw1(sl_rgeom, state, n, p); }
SEXP C_sl_rchisq(SEXP state, SEXP n, SEXP df) { return draw1(sl_rchisq, state, n, df); }

SEXP C_sl_sample(SEXP state, SEXP n, SEXP size, SEXP replace, SEXP prob)
{
    sl_rng r;
    sl_ctx cx;
    int64_t nn = count1(n, "n"), sz = count1(size, "size");
    int rep = lgl1(replace, "replace"), st;
    const double *pp = NULL;
    SEXP out, res;
    get_state(state, &r);
    if (prob != R_NilValue) {
        need_real(prob, "prob");
        if (XLENGTH(prob) != nn) Rf_errorcall(R_NilValue, "sample: Länge von prob passt nicht zu n");
        pp = REAL(prob);
    }
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(INTSXP, (R_xlen_t) sz));
    st = sl_sample(&cx, &r, nn, sz, rep, pp ? (int64_t) XLENGTH(prob) : 0, pp, INTEGER(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

/* Länderblöcke von bootstrap_pooled (seit 1.6.5; R/boo_planning.R): nr Zeilen je Land (double),
 * cw Ländergewichte, L, nper, n -> list(list(c, r) als ganzzahlige nper x n-Matrizen, Zustand) */
SEXP C_sl_pooled_draw(SEXP state, SEXP nr, SEXP cw, SEXP L, SEXP nper, SEXP n)
{
    sl_rng r;
    sl_ctx cx;
    int64_t np = count1(nper, "nper"), nn = count1(n, "n"), nc, i;
    int64_t *rows;
    int st;
    SEXP ctry, row, val, nms, res;
    get_state(state, &r);
    need_real(nr, "nr");
    need_real(cw, "cw");
    nc = (int64_t) XLENGTH(nr);
    if (XLENGTH(cw) != nc) Rf_errorcall(R_NilValue, "pooled_draw: Länge von cw passt nicht zu nr");
    rows = (int64_t *) R_alloc((size_t) (nc > 0 ? nc : 1), sizeof(int64_t));
    for (i = 0; i < nc; i++) rows[i] = (int64_t) REAL(nr)[i];
    ctry = PROTECT(Rf_allocMatrix(INTSXP, (int) np, (int) nn));
    row = PROTECT(Rf_allocMatrix(INTSXP, (int) np, (int) nn));
    ctx_init(&cx);
    st = sl_pooled_draw(&cx, &r, nc, rows, (int64_t) XLENGTH(cw), REAL(cw), num1(L, "L"), np, nn,
                        (int64_t) XLENGTH(ctry), INTEGER(ctry), (int64_t) XLENGTH(row), INTEGER(row));
    finish(&cx, st, 1);
    val = PROTECT(Rf_allocVector(VECSXP, 2));
    SET_VECTOR_ELT(val, 0, ctry);
    SET_VECTOR_ELT(val, 1, row);
    nms = PROTECT(Rf_allocVector(STRSXP, 2));
    SET_STRING_ELT(nms, 0, Rf_mkChar("c"));
    SET_STRING_ELT(nms, 1, Rf_mkChar("r"));
    Rf_setAttrib(val, R_NamesSymbol, nms);
    res = pair(val, &r);
    UNPROTECT(4);
    return res;
}

/* ── Verteilungen (elementweise; Parameter skalar) ── */

typedef int (*unary_fn)(sl_ctx *, int64_t, const double *, double *);

}  /* extern "C" */
