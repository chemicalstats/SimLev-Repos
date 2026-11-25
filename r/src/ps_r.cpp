/*
 * src/ps_r.cpp -- .Call-Huellen der Parametersuche (seit 1.6.7; core/slc_ps.h)
 *
 * Rasterwerte (.ps_levels), Abbildung (.ps_map), Ziehung des Versuchsplans (.ps_design) und Nachbarschaften
 * (.ps_neighbours) in R/param_search.R. Die R-Seite prueft die Eingaben, bildet Stufen und Faktorcodes und setzt
 * Typen; die Huellen pruefen nur Typen und Laengen (interne Fehler). Registrierung in init.cpp. Gegenstuecke:
 * python/src/_ext_slc_ps.cpp, julia/src/slib_ps.jl.
 */
#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_ps.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

static int64_t i64(SEXP x, const char *what)
{
    double v = num1(x, what);
    if (!(v >= 0 && v <= 4503599627370496.0) || v != (double) (int64_t) v) bad(what);
    return (int64_t) v;
}

/* Nachbarn als Liste ganzzahliger Vektoren (CSR: ptr n + 1, idx) */
static SEXP nb_list(int64_t n, const int64_t *ptr, const int32_t *idx, int64_t kk)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, (R_xlen_t) n));
    for (int64_t i = 0; i < n; i++) {
        const int64_t a = ptr ? ptr[i] : i * kk, m = ptr ? ptr[i + 1] - ptr[i] : kk;
        SEXP v = Rf_allocVector(INTSXP, (R_xlen_t) m);
        SET_VECTOR_ELT(out, (R_xlen_t) i, v);
        if (m) memcpy(INTEGER(v), idx + a, (size_t) m * sizeof(int32_t));
    }
    UNPROTECT(1);
    return out;
}

/* .ps_levels: list(Werte, integer-Typ von seq) */
SEXP C_sl_ps_levels(SEXP lower, SEXP upper, SEXP step, SEXP n, SEXP kind, SEXP integer, SEXP typ)
{
    sl_ctx cx;
    int64_t cnt = 0;
    int rint = 0, st;
    const double lo = num1(lower, "lower"), hi = num1(upper, "upper"), sp = num1(step, "step");
    const int k = (int) i64(kind, "kind"), ig = (int) i64(integer, "integer"), ty = (int) i64(typ, "typ");
    const int64_t nn = i64(n, "n");
    ctx_init(&cx);
    st = sl_ps_levels(&cx, lo, hi, sp, nn, k, ig, ty, 0, NULL, &cnt, &rint);
    finish(&cx, st, 0);
    double *buf = (double *) R_alloc((size_t) (cnt > 0 ? cnt : 1), sizeof(double));
    ctx_init(&cx);
    st = sl_ps_levels(&cx, lo, hi, sp, nn, k, ig, ty, 0, buf, &cnt, &rint);
    finish(&cx, st, 0);
    SEXP out = PROTECT(Rf_allocVector(VECSXP, 2));
    SEXP v = Rf_allocVector(REALSXP, (R_xlen_t) cnt);
    SET_VECTOR_ELT(out, 0, v);
    if (cnt) memcpy(REAL(v), buf, (size_t) cnt * sizeof(double));
    SET_VECTOR_ELT(out, 1, Rf_ScalarLogical(rint));
    UNPROTECT(1);
    return out;
}

/* .ps_map: Werte (kind 1, 2) bzw. Stellen 1..L (kind 0) */
SEXP C_sl_ps_map(SEXP u, SEXP kind, SEXP L, SEXP lower, SEXP upper, SEXP integer)
{
    sl_ctx cx;
    need_real(u, "u");
    const R_xlen_t m = XLENGTH(u);
    SEXP out = PROTECT(Rf_allocVector(REALSXP, m));
    ctx_init(&cx);
    int st = sl_ps_map(&cx, (int64_t) m, REAL(u), (int) i64(kind, "kind"), i64(L, "L"), num1(lower, "lower"),
                       num1(upper, "upper"), (int) i64(integer, "integer"), 1, REAL(out));   /* Regel 1 seit 1.6.7 */
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Zufallszahlen des Versuchsplans: list(U (m x p), Zustand) */
SEXP C_sl_ps_lhs(SEXP state, SEXP m, SEXP p, SEXP lhs)
{
    sl_rng r;
    sl_ctx cx;
    const int64_t mm = i64(m, "m"), pp = i64(p, "p");
    if (pp > 2147483647) bad("p");
    get_state(state, &r);
    SEXP U = PROTECT(Rf_allocMatrix(REALSXP, (int) mm, (int) pp));
    ctx_init(&cx);
    int st = sl_ps_lhs(&cx, &r, mm, (int) pp, lgl1(lhs, "lhs"), REAL(U));
    finish(&cx, st, 1);
    SEXP res = pair(U, &r);
    UNPROTECT(1);
    return res;
}

/* Rasternachbarn: L integer n x d (0 = fehlende Stufe), nl Stufenzahlen, radius -> Liste je Punkt */
SEXP C_sl_ps_nb_grid(SEXP L, SEXP nl, SEXP radius)
{
    sl_ctx cx;
    if (TYPEOF(L) != INTSXP || !Rf_isMatrix(L)) bad("L");
    need_real(nl, "nl");
    const int64_t n = Rf_nrows(L), d = Rf_ncols(L);
    if (XLENGTH(nl) != d || d < 1 || d > 2147483647) bad("nl");
    int64_t *nlv = (int64_t *) R_alloc((size_t) d, sizeof(int64_t));
    for (int64_t j = 0; j < d; j++) nlv[j] = (int64_t) REAL(nl)[j];
    int64_t *ptr = (int64_t *) R_alloc((size_t) n + 1, sizeof(int64_t));
    const double rad = num1(radius, "radius");
    ctx_init(&cx);
    int st = sl_ps_neighbours_grid(&cx, n, (int) d, (const int32_t *) INTEGER(L), nlv, rad, ptr, NULL);
    finish(&cx, st, 0);
    int32_t *idx = (int32_t *) R_alloc((size_t) (ptr[n] > 0 ? ptr[n] : 1), sizeof(int32_t));
    ctx_init(&cx);
    st = sl_ps_neighbours_grid(&cx, n, (int) d, (const int32_t *) INTEGER(L), nlv, rad, ptr, idx);
    finish(&cx, st, 0);
    return nb_list(n, ptr, idx, 0);
}

/* Nachbarn bei Zufallssuche: X double n x p (Zahlen bzw. Faktorcodes), k -> Liste je Punkt */
SEXP C_sl_ps_nb_knn(SEXP X, SEXP k)
{
    sl_ctx cx;
    if (TYPEOF(X) != REALSXP || !Rf_isMatrix(X)) bad("X");
    const int64_t n = Rf_nrows(X), p = Rf_ncols(X);
    if (p < 1 || p > 2147483647) bad("X");
    const double kv = num1(k, "k");
    const int64_t kk = kv < (double) n ? (int64_t) kv : n;
    int32_t *idx = (int32_t *) R_alloc((size_t) (n * kk > 0 ? n * kk : 1), sizeof(int32_t));
    ctx_init(&cx);
    int st = sl_ps_neighbours_knn(&cx, n, (int) p, REAL(X), kv, idx);
    finish(&cx, st, 0);
    return nb_list(n, NULL, idx, kk);
}

}  /* extern "C" */
