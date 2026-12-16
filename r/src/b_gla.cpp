/* r/src/b_gla.cpp -- .Call-Hüllen des Bereichs GLA (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_gla_research.h"

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_gla_research.h), je Rechenart bzw. Unterform
// eine .Call-Huelle mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite
// in R/gla_slc_linalg.R)
// ---------------------------------------------------------------------------

// Residuen a - b (op 63 Art 12): x = (a, b) -> out nx / 2
extern "C" SEXP C_gla_lsfit_resid(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("gla_lsfit_resid", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {12};
    return simlev::rv_bcsc_12(nx, x, 1, par, nout, out);
  });
}

#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#include <string.h>

#include "slc_gkx_ctx.h"
#include "slc_gla_linalg.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */

/* ── Argumente ── */

static int64_t len64(SEXP x, const char *what)
{
    need_real(x, what);
    return (int64_t) XLENGTH(x);
}

static void dims(SEXP x, int *nr, int *nc, const char *what)
{
    SEXP d;
    need_real(x, what);
    d = Rf_getAttrib(x, R_DimSymbol);
    if (TYPEOF(d) != INTSXP || XLENGTH(d) != 2) Rf_errorcall(R_NilValue, "interner Fehler: %s muss eine Matrix sein", what);
    *nr = INTEGER(d)[0];
    *nc = INTEGER(d)[1];
}

static int int1(SEXP x, const char *what)
{
    double v = num1(x, what);
    if (!(v >= -2147483647.0 && v <= 2147483647.0) || v != (double) (int) v)
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss ganzzahlig sein", what);
    return (int) v;
}

static SEXP new_mat(int nr, int nc)
{
    return Rf_allocMatrix(REALSXP, nr, nc);
}

static SEXP named_list(int n, const char **names)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, n)), nm = PROTECT(Rf_allocVector(STRSXP, n));
    int i;
    for (i = 0; i < n; i++) SET_STRING_ELT(nm, i, Rf_mkChar(names[i]));
    Rf_setAttrib(out, R_NamesSymbol, nm);
    UNPROTECT(2);
    return out;
}

/* ── lineare Algebra ── */

SEXP C_sl_chol(SEXP A)
{
    sl_ctx cx;
    int nr, nc, st;
    SEXP R;
    dims(A, &nr, &nc, "x");
    if (nr != nc) Rf_errorcall(R_NilValue, "chol: Matrix nicht quadratisch");
    ctx_init(&cx);
    R = PROTECT(new_mat(nr, nr));
    st = sl_chol(&cx, nr, (int64_t) XLENGTH(A), REAL(A), (int64_t) XLENGTH(R), REAL(R));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return R;
}

SEXP C_sl_chol_band(SEXP ab, SEXP kd)
{
    sl_ctx cx;
    int nr, nc, st;
    SEXP out;
    dims(ab, &nr, &nc, "ab");
    if (nr != int1(kd, "kd") + 1) Rf_errorcall(R_NilValue, "interner Fehler: ab muss kd + 1 Zeilen haben");
    ctx_init(&cx);
    out = PROTECT(Rf_duplicate(ab));
    st = sl_chol_band(&cx, nc, nr - 1, (int64_t) XLENGTH(out), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_trisolve(SEXP R, SEXP B, SEXP upper, SEXP trans)
{
    sl_ctx cx;
    int nr, nc, br, bc, st;
    SEXP out;
    dims(R, &nr, &nc, "r");
    dims(B, &br, &bc, "x");
    if (nr != nc || br != nr) Rf_errorcall(R_NilValue, "backsolve: Dimensionen passen nicht");
    ctx_init(&cx);
    out = PROTECT(Rf_duplicate(B));
    st = sl_trisolve(&cx, nr, bc, (int64_t) XLENGTH(R), REAL(R), lgl1(upper, "upper.tri"), lgl1(trans, "transpose"),
                     (int64_t) XLENGTH(out), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_solve_spd(SEXP A, SEXP B)
{
    sl_ctx cx;
    int nr, nc, br, bc, st;
    SEXP out;
    dims(A, &nr, &nc, "a");
    dims(B, &br, &bc, "b");
    if (nr != nc) Rf_errorcall(R_NilValue, "solve: Matrix nicht quadratisch");
    if (br != nr) Rf_errorcall(R_NilValue, "solve: Dimensionen von a und b passen nicht");
    ctx_init(&cx);
    out = PROTECT(Rf_duplicate(B));
    st = sl_solve_spd(&cx, nr, bc, (int64_t) XLENGTH(A), REAL(A), (int64_t) XLENGTH(out), REAL(out), NULL);
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_logdet_spd(SEXP A)
{
    sl_ctx cx;
    int nr, nc, st;
    double ld = 0.0;
    dims(A, &nr, &nc, "x");
    if (nr != nc) Rf_errorcall(R_NilValue, "determinant: Matrix nicht quadratisch");
    ctx_init(&cx);
    st = sl_logdet_spd(&cx, nr, (int64_t) XLENGTH(A), REAL(A), &ld);
    finish(&cx, st, 0);
    return Rf_ScalarReal(ld);
}

SEXP C_sl_eigen_sym(SEXP A, SEXP vectors)
{
    static const char *nm[] = {"values", "vectors"};
    sl_ctx cx;
    int nr, nc, st, wv;
    SEXP out, val, vec = R_NilValue;
    dims(A, &nr, &nc, "x");
    if (nr != nc) Rf_errorcall(R_NilValue, "eigen: Matrix nicht quadratisch");
    wv = lgl1(vectors, "vectors");
    ctx_init(&cx);
    out = PROTECT(named_list(2, nm));
    val = Rf_allocVector(REALSXP, nr);
    SET_VECTOR_ELT(out, 0, val);
    if (wv) { vec = new_mat(nr, nr); SET_VECTOR_ELT(out, 1, vec); }
    st = sl_eigen_sym(&cx, nr, (int64_t) XLENGTH(A), REAL(A), wv, REAL(val), wv ? (int64_t) XLENGTH(vec) : 0,
                      wv ? REAL(vec) : NULL);
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* ── Matrixprodukt ── */

/* dimnames(C) = list(Namen ia von A, Namen ib von B), wenn eine Seite Namen hat (wie %*%) */
static void set_dn(SEXP C, SEXP A, int ia, SEXP B, int ib)
{
    SEXP da = Rf_getAttrib(A, R_DimNamesSymbol), db = Rf_getAttrib(B, R_DimNamesSymbol), dn;
    SEXP ra = Rf_isNull(da) ? R_NilValue : VECTOR_ELT(da, ia), rb = Rf_isNull(db) ? R_NilValue : VECTOR_ELT(db, ib);
    if (Rf_isNull(ra) && Rf_isNull(rb)) return;
    dn = PROTECT(Rf_allocVector(VECSXP, 2));
    SET_VECTOR_ELT(dn, 0, ra);
    SET_VECTOR_ELT(dn, 1, rb);
    Rf_setAttrib(C, R_DimNamesSymbol, dn);
    UNPROTECT(1);
}

SEXP C_sl_matmul(SEXP A, SEXP B)
{
    sl_ctx cx;
    int m, k, k2, n, st;
    SEXP C;
    dims(A, &m, &k, "x");
    dims(B, &k2, &n, "y");
    if (k != k2) Rf_errorcall(R_NilValue, "%%m%%: nicht passende Argumente");
    ctx_init(&cx);
    C = PROTECT(new_mat(m, n));
    st = sl_matmul(&cx, m, k, n, (int64_t) XLENGTH(A), REAL(A), (int64_t) XLENGTH(B), REAL(B), (int64_t) XLENGTH(C),
                   REAL(C));
    finish(&cx, st, 1);
    set_dn(C, A, 0, B, 1);
    UNPROTECT(1);
    return C;
}

SEXP C_sl_crossprod(SEXP X, SEXP Y)
{
    sl_ctx cx;
    int m, k, m2, n, st;
    SEXP C;
    dims(X, &m, &k, "x");
    dims(Y, &m2, &n, "y");
    if (m != m2) Rf_errorcall(R_NilValue, "crossprod: nicht passende Argumente");
    ctx_init(&cx);
    C = PROTECT(new_mat(k, n));
    st = sl_crossprod(&cx, m, k, n, (int64_t) XLENGTH(X), REAL(X), (int64_t) XLENGTH(Y), REAL(Y),
                      (int64_t) XLENGTH(C), REAL(C));
    finish(&cx, st, 1);
    set_dn(C, X, 1, Y, 1);
    UNPROTECT(1);
    return C;
}

SEXP C_sl_tcrossprod(SEXP X, SEXP Y)
{
    sl_ctx cx;
    int m, k, n, k2, st;
    SEXP C;
    dims(X, &m, &k, "x");
    dims(Y, &n, &k2, "y");
    if (k != k2) Rf_errorcall(R_NilValue, "tcrossprod: nicht passende Argumente");
    ctx_init(&cx);
    C = PROTECT(new_mat(m, n));
    st = sl_tcrossprod(&cx, m, k, n, (int64_t) XLENGTH(X), REAL(X), (int64_t) XLENGTH(Y), REAL(Y),
                       (int64_t) XLENGTH(C), REAL(C));
    finish(&cx, st, 1);
    set_dn(C, X, 0, Y, 0);
    UNPROTECT(1);
    return C;
}

/* ── kleinste Quadrate, Logit-IRLS ── */

SEXP C_sl_lsfit(SEXP X, SEXP y, SEXP w, SEXP tol, SEXP pivot)
{
    static const char *nm[] = {"coefficients", "fitted.values", "rank", "pivot"};
    sl_ctx cx;
    int m, n, st, rank = 0;
    SEXP out, coef, fit, perm;
    dims(X, &m, &n, "x");
    if (len64(y, "y") != m) Rf_errorcall(R_NilValue, "lm: Längen von x und y passen nicht");
    if (w != R_NilValue && len64(w, "w") != m) Rf_errorcall(R_NilValue, "lm: Längen von x und w passen nicht");
    ctx_init(&cx);
    out = PROTECT(named_list(4, nm));
    coef = Rf_allocVector(REALSXP, n); SET_VECTOR_ELT(out, 0, coef);
    fit = Rf_allocVector(REALSXP, m); SET_VECTOR_ELT(out, 1, fit);
    perm = Rf_allocVector(INTSXP, n); SET_VECTOR_ELT(out, 3, perm);
    st = sl_lsfit(&cx, m, n, (int64_t) XLENGTH(X), REAL(X), (int64_t) XLENGTH(y), REAL(y),
                  w == R_NilValue ? 0 : (int64_t) XLENGTH(w),
                  w == R_NilValue ? NULL : REAL(w), num1(tol, "tol"), int1(pivot, "pivot"), REAL(coef), REAL(fit),
                  &rank, INTEGER(perm));
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(rank));
    UNPROTECT(1);
    return out;
}

SEXP C_sl_logit_irls(SEXP X, SEXP y, SEXP maxit, SEXP tol)
{
    static const char *nm[] = {"coefficients", "converged"};
    sl_ctx cx;
    int m, n, st, conv = 0;
    SEXP out, coef;
    dims(X, &m, &n, "x");
    if (len64(y, "y") != m) Rf_errorcall(R_NilValue, "glm: Längen von x und y passen nicht");
    ctx_init(&cx);
    out = PROTECT(named_list(2, nm));
    coef = Rf_allocVector(REALSXP, n); SET_VECTOR_ELT(out, 0, coef);
    st = sl_logit_irls(&cx, m, n, (int64_t) XLENGTH(X), REAL(X), (int64_t) XLENGTH(y), REAL(y), int1(maxit, "maxit"),
                       num1(tol, "tol"),
                       REAL(coef), &conv);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 1, Rf_ScalarLogical(conv));
    UNPROTECT(1);
    return out;
}

/* ── Stineman ── */

SEXP C_sl_stineman(SEXP x, SEXP y, SEXP xout)
{
    sl_ctx cx;
    int64_t n = len64(x, "x"), no = len64(xout, "xout");
    int st;
    SEXP out;
    if (len64(y, "y") != n) Rf_errorcall(R_NilValue, "stinterp: x und y ungleich lang");
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) no));
    st = sl_stineman(&cx, n, REAL(x), (int64_t) XLENGTH(y), REAL(y), no, REAL(xout), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_stineman_slopes(SEXP x, SEXP y, SEXP scale)
{
    sl_ctx cx;
    int64_t n = len64(x, "x");
    int st;
    SEXP out;
    if (len64(y, "y") != n) Rf_errorcall(R_NilValue, "stinterp: x und y ungleich lang");
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) n));
    st = sl_stineman_slopes(&cx, n, REAL(x), (int64_t) XLENGTH(y), REAL(y), lgl1(scale, "scale"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_stineman_eval(SEXP x, SEXP y, SEXP yp, SEXP xout)
{
    sl_ctx cx;
    int64_t n = len64(x, "x"), no = len64(xout, "xout");
    int st;
    SEXP out;
    if (len64(y, "y") != n || len64(yp, "yp") != n) Rf_errorcall(R_NilValue, "stinterp: x, y und yp ungleich lang");
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) no));
    st = sl_stineman_eval(&cx, n, REAL(x), (int64_t) XLENGTH(y), REAL(y), (int64_t) XLENGTH(yp), REAL(yp), no,
                          REAL(xout), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* ── Glaettungsspline ── */

SEXP C_sl_smspline_fit(SEXP x, SEXP y, SEXP w, SEXP lambda)
{
    static const char *nm[] = {"x", "y", "gam", "lambda", "df", "gcv"};
    sl_ctx cx;
    int64_t n = len64(x, "x"), nk = 0, i;
    int st;
    double lam = 0.0, df = 0.0, gcv = 0.0;
    SEXP out, kn, g, gam, tmp;
    if (len64(y, "y") != n) Rf_errorcall(R_NilValue, "smooth.spline: x und y ungleich lang");
    if (w != R_NilValue && len64(w, "w") != n) Rf_errorcall(R_NilValue, "smooth.spline: x und w ungleich lang");
    ctx_init(&cx);
    tmp = PROTECT(Rf_allocVector(REALSXP, 3 * (R_xlen_t) (n > 0 ? n : 1)));
    st = sl_smspline_fit(&cx, n, REAL(x), (int64_t) XLENGTH(y), REAL(y), w == R_NilValue ? 0 : (int64_t) XLENGTH(w),
                         w == R_NilValue ? NULL : REAL(w), num1(lambda, "lambda"), &nk, REAL(tmp), REAL(tmp) + n,
                         REAL(tmp) + 2 * (R_xlen_t) n, &lam, &df, &gcv);
    finish(&cx, st, 1);
    out = PROTECT(named_list(6, nm));
    kn = Rf_allocVector(REALSXP, (R_xlen_t) nk); SET_VECTOR_ELT(out, 0, kn);
    g = Rf_allocVector(REALSXP, (R_xlen_t) nk); SET_VECTOR_ELT(out, 1, g);
    gam = Rf_allocVector(REALSXP, (R_xlen_t) nk); SET_VECTOR_ELT(out, 2, gam);
    for (i = 0; i < nk; i++) {
        REAL(kn)[i] = REAL(tmp)[i];
        REAL(g)[i] = REAL(tmp)[n + i];
        REAL(gam)[i] = REAL(tmp)[2 * (R_xlen_t) n + i];
    }
    SET_VECTOR_ELT(out, 3, Rf_ScalarReal(lam));
    SET_VECTOR_ELT(out, 4, Rf_ScalarReal(df));
    SET_VECTOR_ELT(out, 5, Rf_ScalarReal(gcv));
    UNPROTECT(2);
    return out;
}

SEXP C_sl_smspline_predict(SEXP kn, SEXP g, SEXP gam, SEXP xout)
{
    sl_ctx cx;
    int64_t nk = len64(kn, "knots"), no = len64(xout, "x");
    int st;
    SEXP out;
    if (len64(g, "y") != nk || len64(gam, "gam") != nk)
        Rf_errorcall(R_NilValue, "predict.smooth.spline: ungültiges Splineobjekt");
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) no));
    st = sl_smspline_predict(&cx, nk, REAL(kn), (int64_t) XLENGTH(g), REAL(g), (int64_t) XLENGTH(gam), REAL(gam), no,
                             REAL(xout),
                             REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* ── Kerndichte ── */

}  /* extern "C" */
