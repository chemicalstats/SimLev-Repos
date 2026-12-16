/* r/src/b_gmo.cpp -- .Call-Hüllen des Bereichs GMO (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_gmo_research.h"

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_gmo_research.h), je Rechenart bzw. Unterform
// eine .Call-Huelle mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite
// in R/gmo_slc_linalg.R)
// ---------------------------------------------------------------------------

// Bereich der Kerndichte min(x) - cut bw, max(x) + cut bw (op 63 Art 13) -> out 2
extern "C" SEXP C_gmo_kde_range(SEXP s_x, SEXP s_cut, SEXP s_bw, SEXP s_nout) {
  return sl::rv_call("gmo_kde_range", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {13, sl::as_double(s_cut), sl::as_double(s_bw)};
    return simlev::rv_bcsc_13(nx, x, 3, par, nout, out);
  });
}

#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#include <string.h>

#include "slc_gkx_ctx.h"
#include "slc_gla_linalg.h"
#include "slc_models.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */

/* ── Argumente ── */

/* ganze Zahl im Bereich |v| <= 2^53 (Längen) */
static int64_t int64_1(SEXP x, const char *what)
{
    double v = num1(x, what);
    if (!(v >= -9007199254740992.0 && v <= 9007199254740992.0) || v != (double) (int64_t) v)
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss ganzzahlig sein", what);
    return (int64_t) v;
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

/* ── Matrixprodukt ── */

/* ── kleinste Quadrate, Logit-IRLS ── */

/* ── Stineman ── */

/* ── Glaettungsspline ── */

/* ── Kerndichte ── */

SEXP C_sl_kde(SEXP x, SEXP w, SEXP bw, SEXP ngrid, SEXP from, SEXP to)
{
    static const char *nm[] = {"x", "y"};
    sl_ctx cx;
    int64_t ng = int64_1(ngrid, "n");
    int st;
    SEXP out, gx, gy;
    need_real(x, "x");
    if (w != R_NilValue && (TYPEOF(w) != REALSXP || XLENGTH(w) != XLENGTH(x)))
        Rf_errorcall(R_NilValue, "density: x und weights ungleich lang");
    if (ng < 2) Rf_errorcall(R_NilValue, "density: mindestens 2 Gitterpunkte");
    ctx_init(&cx);
    out = PROTECT(named_list(2, nm));
    gx = Rf_allocVector(REALSXP, (R_xlen_t) ng); SET_VECTOR_ELT(out, 0, gx);
    gy = Rf_allocVector(REALSXP, (R_xlen_t) ng); SET_VECTOR_ELT(out, 1, gy);
    st = sl_kde(&cx, (int64_t) XLENGTH(x), REAL(x), w == R_NilValue ? 0 : (int64_t) XLENGTH(w),
                w == R_NilValue ? NULL : REAL(w), num1(bw, "bw"), ng,
                num1(from, "from"), num1(to, "to"), REAL(gx), REAL(gy));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_kde_bw(SEXP x)
{
    sl_ctx cx;
    int st;
    double bw = 0.0;
    need_real(x, "x");
    ctx_init(&cx);
    st = sl_kde_bw(&cx, (int64_t) XLENGTH(x), REAL(x), &bw);
    finish(&cx, st, 0);
    return Rf_ScalarReal(bw);
}

}  /* extern "C" */

#include <math.h>

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

/* ── Argumente ── */

static const double *dvec(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != REALSXP || (n >= 0 && XLENGTH(x) != n))
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss double%s sein", what, n >= 0 ? " passender Laenge" : "");
    return REAL(x);
}

static double d1(SEXP x, const char *what) { return dvec(x, 1, what)[0]; }

static int64_t len64(SEXP x) { return (int64_t) XLENGTH(x); }

/* kleine Anzahl oder R-Abmessung aus einer 64-Bit-Länge als int: Bereich prüfen */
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

static SEXP rvec(int n, const double *v)
{
    SEXP x = PROTECT(Rf_allocVector(REALSXP, n));
    if (n) memcpy(REAL(x), v, (size_t) n * sizeof(double));
    UNPROTECT(1);
    return x;
}

/* ── GARCH ── */

SEXP C_sl_garch11_filter(SEXP eps, SEXP om, SEXP al, SEXP be, SEXP ga, SEXP s2i)
{
    sl_ctx cx;
    const int64_t n = len64(eps);
    int st;
    SEXP out = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_garch11_filter(&cx, n, dvec(eps, -1, "eps"), d1(om, "omega"), d1(al, "alpha"), d1(be, "beta"),
                           d1(ga, "gamma"), d1(s2i, "s2_init"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_garch11_nll(SEXP e, SEXP par, SEXP gjr, SEXP s2i)
{
    sl_ctx cx;
    double v = 0.0;
    int st;
    ctx_init(&cx);
    {
        const double *pp = dvec(par, 5, "par");
        st = sl_garch11_nll(&cx, len64(e), dvec(e, -1, "e"), lgl1(gjr, "gjr"), (int64_t) XLENGTH(par), pp,
                            d1(s2i, "s2_init"), &v);
    }
    finish(&cx, st, 0);
    return Rf_ScalarReal(v);
}

/* GJR-NLL und analytischer Gradient an theta (5 Werte) -> list(value, gradient); auch sGARCH (4 Werte) */
SEXP C_sl_garch11_grad(SEXP e, SEXP theta, SEXP gjr, SEXP s2i)
{
    static const char *nm[] = {"value", "gradient"};
    sl_ctx cx;
    double v = 0.0;
    int st, g = lgl1(gjr, "gjr"), np = sl_garch11_npar(g);
    SEXP gr = PROTECT(Rf_allocVector(REALSXP, np)), el[2], out;
    ctx_init(&cx);
    {
        const double *tp = dvec(theta, np, "theta");
        st = sl_garch11_grad(&cx, len64(e), dvec(e, -1, "e"), g, (int64_t) XLENGTH(theta), tp, d1(s2i, "s2_init"),
                             &v, (int64_t) XLENGTH(gr), REAL(gr));
    }
    finish(&cx, st, 1);
    el[0] = PROTECT(Rf_ScalarReal(v)); el[1] = gr;
    out = named(2, nm, el);
    UNPROTECT(2);
    return out;
}

SEXP C_sl_garch11_fit(SEXP e, SEXP gjr)
{
    static const char *nm[] = {"mu", "omega", "alpha", "beta", "gamma", "loglik", "convergence"};
    sl_ctx cx;
    double par[5], ll = 0.0;
    int st, code = 0, i;
    SEXP el[7];
    ctx_init(&cx);
    st = sl_garch11_fit(&cx, len64(e), dvec(e, -1, "e"), lgl1(gjr, "gjr"), 0, NULL, 5, par, &ll, &code);
    finish(&cx, st, 0);
    for (i = 0; i < 5; i++) el[i] = PROTECT(Rf_ScalarReal(par[i]));
    el[5] = PROTECT(Rf_ScalarReal(ll));
    el[6] = PROTECT(Rf_ScalarInteger(code));
    {
        SEXP out = named(7, nm, el);
        UNPROTECT(7);
        return out;
    }
}

SEXP C_sl_garch11_estimate(SEXP e, SEXP gjr, SEXP raw)
{
    static const char *nm[] = {"mu", "omega", "alpha", "beta", "gamma", "s2", "z", "method", "persistence",
                               "s2_init", "loglik", "convergence", "warn", "lv_ratio"};
    sl_ctx cx;
    double par[5], ll = 0.0, s2i = 0.0, pers = 0.0, lvr = 0.0;
    const int64_t n = len64(e);
    int st, code = 0, meth = 0, wn = 0, i;
    SEXP el[14], s2 = PROTECT(Rf_allocVector(REALSXP, n)), z = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_garch11_estimate(&cx, n, dvec(e, -1, "e"), lgl1(gjr, "gjr"), lgl1(raw, "raw"), 5, par, &ll, &code, &meth,
                             REAL(s2), REAL(z),
                             &s2i, &pers, &wn, &lvr);
    finish(&cx, st, 2);
    for (i = 0; i < 5; i++) el[i] = PROTECT(Rf_ScalarReal(par[i]));
    el[5] = s2; el[6] = z;
    el[7] = PROTECT(Rf_ScalarInteger(meth));
    el[8] = PROTECT(Rf_ScalarReal(pers));
    el[9] = PROTECT(Rf_ScalarReal(s2i));
    el[10] = PROTECT(Rf_ScalarReal(ll));
    el[11] = PROTECT(Rf_ScalarInteger(code));
    el[12] = PROTECT(Rf_ScalarInteger(wn));
    el[13] = PROTECT(Rf_ScalarReal(lvr));
    {
        SEXP out = named(14, nm, el);
        UNPROTECT(14);
        return out;
    }
}

/* ── GPD ── */

SEXP C_sl_gpd_nll(SEXP x, SEXP scale, SEXP shape)
{
    sl_ctx cx;
    double v = 0.0;
    int st;
    ctx_init(&cx);
    st = sl_gpd_nll(&cx, len64(x), dvec(x, -1, "x"), d1(scale, "scale"), d1(shape, "shape"), &v);
    finish(&cx, st, 0);
    return Rf_ScalarReal(v);
}

SEXP C_sl_gpd_pwm(SEXP x)
{
    sl_ctx cx;
    double v[2] = {0.0, 0.0};
    int st;
    ctx_init(&cx);
    st = sl_gpd_pwm(&cx, len64(x), dvec(x, -1, "x"), &v[0], &v[1]);
    finish(&cx, st, 0);
    return rvec(2, v);
}

SEXP C_sl_gpd_fit(SEXP x)
{
    static const char *nm[] = {"scale", "shape", "loglik", "convergence"};
    sl_ctx cx;
    double sc = 0.0, sh = 0.0, ll = 0.0;
    int st, code = 0;
    SEXP el[4], out;
    ctx_init(&cx);
    st = sl_gpd_fit(&cx, len64(x), dvec(x, -1, "x"), 0, NULL, &sc, &sh, &ll, &code);
    finish(&cx, st, 0);
    el[0] = PROTECT(Rf_ScalarReal(sc)); el[1] = PROTECT(Rf_ScalarReal(sh));
    el[2] = PROTECT(Rf_ScalarReal(ll)); el[3] = PROTECT(Rf_ScalarInteger(code));
    out = named(4, nm, el);
    UNPROTECT(4);
    return out;
}

/* ── DCC ── */

/* ── MS-GARCH, HMM ── */

SEXP C_sl_ms_garch_filter(SEXP y, SEXP om, SEXP al, SEXP be, SEXP ga, SEXP P, SEXP xi0, SEXP h1)
{
    static const char *nm[] = {"loglik", "h", "pred", "filt", "lB"};
    sl_ctx cx;
    const int64_t n = len64(y);
    const int K = int_n(len64(om), "sl_msgarch_filter", "K"), nr = int_n(n, "sl_msgarch_filter", "n");
    int st;
    double ll = 0.0;
    SEXP el[5], out, h, pr, fl, lB;
    const double *yy = dvec(y, -1, "y");
    if (K < 1 || K > 1000) Rf_errorcall(R_NilValue, "ms_garch_filter: 'omega' muss 1 bis 1000 Werte haben (einen je Regime).");
    h = PROTECT(Rf_allocMatrix(REALSXP, nr, K)); pr = PROTECT(Rf_allocMatrix(REALSXP, nr, K));
    fl = PROTECT(Rf_allocMatrix(REALSXP, nr, K)); lB = PROTECT(Rf_allocMatrix(REALSXP, nr, K));
    ctx_init(&cx);
    {
        const double *a1 = dvec(om, K, "omega"), *a2 = dvec(al, K, "alpha"), *a3 = dvec(be, K, "beta"),
                     *a4 = dvec(ga, K, "gamma"), *a5 = dvec(P, (R_xlen_t) K * K, "P"), *a6 = dvec(xi0, K, "xi0");
        st = sl_msgarch_filter(&cx, n, yy, K, a1, (int64_t) XLENGTH(al), a2, (int64_t) XLENGTH(be), a3,
                               (int64_t) XLENGTH(ga), a4, (int64_t) XLENGTH(P), a5, (int64_t) XLENGTH(xi0), a6,
                               d1(h1, "h1"), (int64_t) XLENGTH(h), REAL(h), (int64_t) XLENGTH(pr), REAL(pr),
                               (int64_t) XLENGTH(fl), REAL(fl), (int64_t) XLENGTH(lB), REAL(lB), &ll);
    }
    finish(&cx, st, 4);
    el[0] = PROTECT(Rf_ScalarReal(ll)); el[1] = h; el[2] = pr; el[3] = fl; el[4] = lB;
    out = named(5, nm, el);
    UNPROTECT(5);
    return out;
}

SEXP C_sl_ms_garch_nll(SEXP y, SEXP theta, SEXP K, SEXP gjr, SEXP h1)
{
    sl_ctx cx;
    int k = int1_strict(K, "K"), g = lgl1(gjr, "gjr"), st;
    double v = 0.0;
    if (k < 1 || k > 1000) Rf_errorcall(R_NilValue, "interner Fehler: K");
    ctx_init(&cx);
    {
        const double *tp = dvec(theta, sl_msgarch_npar(k, g), "theta");
        st = sl_msgarch_nll(&cx, len64(y), dvec(y, -1, "y"), k, g, (int64_t) XLENGTH(theta), tp, d1(h1, "h1"), &v);
    }
    finish(&cx, st, 0);
    return Rf_ScalarReal(v);
}

/* NLL und analytischer Gradient an theta -> list(value, gradient) */
SEXP C_sl_ms_garch_grad(SEXP y, SEXP theta, SEXP K, SEXP gjr, SEXP h1)
{
    static const char *nm[] = {"value", "gradient"};
    sl_ctx cx;
    int k = int1_strict(K, "K"), g = lgl1(gjr, "gjr"), st, np;
    double v = 0.0;
    SEXP gr, el[2], out;
    if (k < 1 || k > 64) Rf_errorcall(R_NilValue, "interner Fehler: K");
    np = sl_msgarch_npar(k, g);
    gr = PROTECT(Rf_allocVector(REALSXP, np));
    ctx_init(&cx);
    {
        const double *tp = dvec(theta, np, "theta");
        st = sl_msgarch_grad(&cx, len64(y), dvec(y, -1, "y"), k, g, (int64_t) XLENGTH(theta), tp, d1(h1, "h1"), &v,
                             (int64_t) XLENGTH(gr), REAL(gr));
    }
    finish(&cx, st, 1);
    el[0] = PROTECT(Rf_ScalarReal(v)); el[1] = gr;
    out = named(2, nm, el);
    UNPROTECT(2);
    return out;
}

SEXP C_sl_ms_garch_starts(SEXP y, SEXP K, SEXP gjr, SEXP h1, SEXP all)
{
    sl_ctx cx;
    int k = int1_strict(K, "K"), g = lgl1(gjr, "gjr"), st, ns = 0, np;
    SEXP buf, out;
    if (k < 2 || k > 64) Rf_errorcall(R_NilValue, "MS-GARCH: Anzahl Regime muss zwischen 2 und 64 liegen (erhalten: %d)", k);
    np = sl_msgarch_npar(k, g);
    buf = PROTECT(Rf_allocVector(REALSXP, SL_MSGARCH_MAXSTART * (R_xlen_t) np));
    ctx_init(&cx);
    st = sl_msgarch_starts(&cx, len64(y), dvec(y, -1, "y"), k, g, d1(h1, "h1"), lgl1(all, "all"), &ns,
                           (int64_t) XLENGTH(buf), REAL(buf));
    finish(&cx, st, 1);
    out = PROTECT(Rf_allocMatrix(REALSXP, np, ns));
    if (ns) memcpy(REAL(out), REAL(buf), (size_t) np * ns * sizeof(double));
    UNPROTECT(2);
    return out;
}

SEXP C_sl_ms_garch_fitstarts(SEXP y, SEXP K, SEXP gjr, SEXP starts, SEXP h1)
{
    static const char *nm[] = {"par", "value", "convergence"};
    sl_ctx cx;
    int k = int1_strict(K, "K"), g = lgl1(gjr, "gjr"), st, nr, nc, code = 0, np;
    const double *s = dmat(starts, &nr, &nc, "starts");
    double v = 0.0;
    SEXP th, el[3], out;
    if (k < 1 || k > 1000) Rf_errorcall(R_NilValue, "interner Fehler: K");
    np = sl_msgarch_npar(k, g);
    if (nr != np) Rf_errorcall(R_NilValue, "interner Fehler: starts muss %d Zeilen haben", np);
    th = PROTECT(Rf_allocVector(REALSXP, np));
    ctx_init(&cx);
    st = sl_msgarch_fit(&cx, len64(y), dvec(y, -1, "y"), k, g, nc, (int64_t) XLENGTH(starts), s, d1(h1, "h1"), 0,
                        NULL, (int64_t) XLENGTH(th), REAL(th), &v, &code);
    finish(&cx, st, 1);
    el[0] = th; el[1] = PROTECT(Rf_ScalarReal(v)); el[2] = PROTECT(Rf_ScalarInteger(code));
    out = named(3, nm, el);
    UNPROTECT(3);
    return out;
}

SEXP C_sl_ms_garch_estimate(SEXP y, SEXP K, SEXP gjr, SEXP threads)
{
    static const char *nm[] = {"omega", "alpha", "beta", "gamma", "P", "regimes", "s2", "loglik", "convergence"};
    sl_ctx cx;
    int k = int1_strict(K, "K"), g = lgl1(gjr, "gjr"), st, code = 0;
    const int64_t n = len64(y);
    double ll = 0.0;
    SEXP el[9], out;
    if (k < 2 || k > 64) Rf_errorcall(R_NilValue, "MS-GARCH: Anzahl Regime muss zwischen 2 und 64 liegen (erhalten: %d)", k);
    el[0] = PROTECT(Rf_allocVector(REALSXP, k)); el[1] = PROTECT(Rf_allocVector(REALSXP, k));
    el[2] = PROTECT(Rf_allocVector(REALSXP, k)); el[3] = PROTECT(Rf_allocVector(REALSXP, k));
    el[4] = PROTECT(Rf_allocMatrix(REALSXP, k, k)); el[5] = PROTECT(Rf_allocVector(INTSXP, n));
    el[6] = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    /* Starts auf bis zu threads Threads (Ergebnis unabhängig davon) */
    st = sl_msgarch_estimate_mt(&cx, n, dvec(y, -1, "y"), k, g, REAL(el[0]), REAL(el[1]), REAL(el[2]), REAL(el[3]),
                                (int64_t) XLENGTH(el[4]), REAL(el[4]), (int32_t *) INTEGER(el[5]), REAL(el[6]), &ll,
                                &code, int1_strict(threads, "threads"));
    finish(&cx, st, 7);
    el[7] = PROTECT(Rf_ScalarReal(ll)); el[8] = PROTECT(Rf_ScalarInteger(code));
    out = named(9, nm, el);
    UNPROTECT(9);
    return out;
}

SEXP C_sl_hmm_em_univ(SEXP x, SEXP K, SEXP win, SEXP maxit, SEXP tol)
{
    static const char *nm[] = {"mu", "S", "A", "ll", "iter"};
    sl_ctx cx;
    int k = int1_strict(K, "K"), st, it = 0;
    double ll = 0.0;
    SEXP el[5], out;
    if (k < 2 || k > 64) Rf_errorcall(R_NilValue, "HMM: Anzahl Zustände muss zwischen 2 und 64 liegen (erhalten: %d)", k);
    el[0] = PROTECT(Rf_allocVector(REALSXP, k)); el[1] = PROTECT(Rf_allocVector(REALSXP, k));
    el[2] = PROTECT(Rf_allocMatrix(REALSXP, k, k));
    ctx_init(&cx);
    st = sl_hmm_em_univ(&cx, len64(x), dvec(x, -1, "x"), k, int1_strict(win, "win"), int1_strict(maxit, "max_iter"),
                        d1(tol, "tol"), REAL(el[0]), REAL(el[1]), (int64_t) XLENGTH(el[2]), REAL(el[2]), &ll, &it);
    finish(&cx, st, 3);
    el[3] = PROTECT(Rf_ScalarReal(ll)); el[4] = PROTECT(Rf_ScalarInteger(it));
    out = named(5, nm, el);
    UNPROTECT(5);
    return out;
}

SEXP C_sl_hmm_viterbi(SEXP lB, SEXP lA, SEXP lp0)
{
    sl_ctx cx;
    int n, K, ar, ac, st;
    const double *b = dmat(lB, &n, &K, "lB"), *a = dmat(lA, &ar, &ac, "lA");
    SEXP out;
    if (ar != K || ac != K) Rf_errorcall(R_NilValue, "interner Fehler: lA muss K x K sein");
    out = PROTECT(Rf_allocVector(INTSXP, n));
    ctx_init(&cx);
    st = sl_hmm_viterbi(&cx, n, K, (int64_t) XLENGTH(lB), b, (int64_t) XLENGTH(lA), a, dvec(lp0, K, "lp0"),
                        (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
