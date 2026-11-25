/*
 * src/slc_r_models.cpp -- R-Huellen (.Call) der Modelle der C-Bibliothek slc
 *
 * Kerne: slc_garch.cpp, slc_gpd.cpp, slc_dcc.cpp, slc_msgarch.cpp, slc_boot.cpp (Kopien aus core/,
 * core/sync.py); Registrierung in init.cpp, die R-Seite steht in
 * R/slc_models.R (interne Funktionen .sl_*).
 *
 * Rueckmeldungen wie slc_r.cpp: Warnungen nach dem Aufruf, Fehler mit Rf_errorcall(R_NilValue, ...)
 * (wie stop(call. = FALSE)), Benutzerabbruch ueber R_UnwindProtect (huelle_r.h). Ziehende Huellen bekommen den
 * Zufallszustand als raw(32) und geben list(Ergebnis, neuer Zustand) zurueck. Die R-Seite wandelt
 * die Argumente (as.double, as.integer); hier werden nur Typ und Laenge geprueft.
 */
#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#include <math.h>
#include <string.h>

#include "slc.h"
#include "slc_opt.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */

/* ── Argumente ── */

static const double *dvec(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != REALSXP || (n >= 0 && XLENGTH(x) != n))
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss double%s sein", what, n >= 0 ? " passender Laenge" : "");
    return REAL(x);
}

static const int32_t *ivec(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != INTSXP || (n >= 0 && XLENGTH(x) != n))
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss integer%s sein", what, n >= 0 ? " passender Laenge" : "");
    return (const int32_t *) INTEGER(x);
}

static double d1(SEXP x, const char *what) { return dvec(x, 1, what)[0]; }

static int len_int(SEXP x)
{
    if (XLENGTH(x) > 2147483647) Rf_errorcall(R_NilValue, "interner Fehler: Vektor zu lang");
    return (int) XLENGTH(x);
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
    int n = len_int(eps), st;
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
    st = sl_garch11_nll(&cx, len_int(e), dvec(e, -1, "e"), lgl1(gjr, "gjr"), dvec(par, 5, "par"), d1(s2i, "s2_init"), &v);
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
    st = sl_garch11_grad(&cx, len_int(e), dvec(e, -1, "e"), g, dvec(theta, np, "theta"), d1(s2i, "s2_init"),
                         &v, REAL(gr));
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
    st = sl_garch11_fit(&cx, len_int(e), dvec(e, -1, "e"), lgl1(gjr, "gjr"), NULL, par, &ll, &code);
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

SEXP C_sl_garch11_estimate(SEXP e, SEXP gjr)
{
    static const char *nm[] = {"mu", "omega", "alpha", "beta", "gamma", "s2", "z", "method", "persistence",
                               "s2_init", "loglik", "convergence"};
    sl_ctx cx;
    double par[5], ll = 0.0, s2i = 0.0, pers = 0.0;
    int n = len_int(e), st, code = 0, meth = 0, i;
    SEXP el[12], s2 = PROTECT(Rf_allocVector(REALSXP, n)), z = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_garch11_estimate(&cx, n, dvec(e, -1, "e"), lgl1(gjr, "gjr"), par, &ll, &code, &meth, REAL(s2), REAL(z),
                             &s2i, &pers);
    finish(&cx, st, 2);
    for (i = 0; i < 5; i++) el[i] = PROTECT(Rf_ScalarReal(par[i]));
    el[5] = s2; el[6] = z;
    el[7] = PROTECT(Rf_ScalarInteger(meth));
    el[8] = PROTECT(Rf_ScalarReal(pers));
    el[9] = PROTECT(Rf_ScalarReal(s2i));
    el[10] = PROTECT(Rf_ScalarReal(ll));
    el[11] = PROTECT(Rf_ScalarInteger(code));
    {
        SEXP out = named(12, nm, el);
        UNPROTECT(12);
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
    st = sl_gpd_nll(&cx, len_int(x), dvec(x, -1, "x"), d1(scale, "scale"), d1(shape, "shape"), &v);
    finish(&cx, st, 0);
    return Rf_ScalarReal(v);
}

SEXP C_sl_gpd_pwm(SEXP x)
{
    sl_ctx cx;
    double v[2] = {0.0, 0.0};
    int st;
    ctx_init(&cx);
    st = sl_gpd_pwm(&cx, len_int(x), dvec(x, -1, "x"), &v[0], &v[1]);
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
    st = sl_gpd_fit(&cx, len_int(x), dvec(x, -1, "x"), NULL, &sc, &sh, &ll, &code);
    finish(&cx, st, 0);
    el[0] = PROTECT(Rf_ScalarReal(sc)); el[1] = PROTECT(Rf_ScalarReal(sh));
    el[2] = PROTECT(Rf_ScalarReal(ll)); el[3] = PROTECT(Rf_ScalarInteger(code));
    out = named(4, nm, el);
    UNPROTECT(4);
    return out;
}

/* ── DCC ── */

SEXP C_sl_dcc_filter(SEXP Z, SEXP a, SEXP b, SEXP Qbar, SEXP keep)
{
    static const char *nm[] = {"nll", "R", "ok"};
    sl_ctx cx;
    int n, k, qr, qc, kp = lgl1(keep, "keep"), ok = 0, st, np;
    const double *z = dmat(Z, &n, &k, "Z"), *q = dmat(Qbar, &qr, &qc, "Qbar");
    double nll = 0.0;
    SEXP el[3], R, out;
    if (qr != k || qc != k) Rf_errorcall(R_NilValue, "interner Fehler: Qbar muss k x k sein");
    np = k * (k - 1) / 2;
    R = PROTECT(Rf_allocMatrix(REALSXP, kp ? n : 0, kp ? np : 0));
    ctx_init(&cx);
    st = sl_dcc_filter(&cx, n, k, z, d1(a, "a"), d1(b, "b"), q, kp, &nll, kp ? REAL(R) : NULL, &ok);
    finish(&cx, st, 1);
    el[0] = PROTECT(Rf_ScalarReal(nll)); el[1] = R; el[2] = PROTECT(Rf_ScalarLogical(ok));
    out = named(3, nm, el);
    UNPROTECT(3);
    return out;
}

SEXP C_sl_dcc_fit(SEXP Z, SEXP Qbar)
{
    static const char *nm[] = {"a", "b", "nll", "convergence", "par"};
    sl_ctx cx;
    int n, k, qr, qc, st, code = 0;
    const double *z = dmat(Z, &n, &k, "Z"), *q = dmat(Qbar, &qr, &qc, "Qbar");
    double a = 0.0, b = 0.0, nll = 0.0, th[2] = {0.0, 0.0};
    SEXP el[5], out;
    if (qr != k || qc != k) Rf_errorcall(R_NilValue, "interner Fehler: Qbar muss k x k sein");
    ctx_init(&cx);
    st = sl_dcc_fit(&cx, n, k, z, q, NULL, &a, &b, &nll, &code, th);
    finish(&cx, st, 0);
    el[0] = PROTECT(Rf_ScalarReal(a)); el[1] = PROTECT(Rf_ScalarReal(b)); el[2] = PROTECT(Rf_ScalarReal(nll));
    el[3] = PROTECT(Rf_ScalarInteger(code)); el[4] = PROTECT(rvec(2, th));
    out = named(5, nm, el);
    UNPROTECT(5);
    return out;
}

/* ── Backcast ── */

/* prob: list(x, c1, c2, lev, sp, dr, pos, logp, opt = c(objective, loss, horizon), hw); x, c2 NULL erlaubt */
typedef struct { int m, nobs, opt[3]; const double *x, *c1, *c2, *sp, *dr, *logp; const int32_t *pos; double lev, hw; } bc_args;

static void bc_args_get(SEXP prob, bc_args *a)
{
    SEXP x, c2, op;
    if (TYPEOF(prob) != VECSXP || XLENGTH(prob) != 10) Rf_errorcall(R_NilValue, "interner Fehler: prob muss eine Liste mit 10 Eintraegen sein");
    a->c1 = dvec(VECTOR_ELT(prob, 1), -1, "c1");
    a->m = len_int(VECTOR_ELT(prob, 1));
    x = VECTOR_ELT(prob, 0); c2 = VECTOR_ELT(prob, 2);
    a->x = Rf_isNull(x) ? NULL : dvec(x, a->m, "x");
    a->c2 = Rf_isNull(c2) ? NULL : dvec(c2, a->m, "c2");
    a->lev = d1(VECTOR_ELT(prob, 3), "lev");
    a->sp = dvec(VECTOR_ELT(prob, 4), a->m, "sp");
    a->dr = dvec(VECTOR_ELT(prob, 5), a->m, "dr");
    a->nobs = len_int(VECTOR_ELT(prob, 6));
    a->pos = ivec(VECTOR_ELT(prob, 6), -1, "pos");
    a->logp = dvec(VECTOR_ELT(prob, 7), a->nobs, "logp");
    op = VECTOR_ELT(prob, 8);
    memcpy(a->opt, ivec(op, 3, "opt"), 3 * sizeof(int));
    a->hw = d1(VECTOR_ELT(prob, 9), "hw");
}

/* Aufruf mit den Problemargumenten von bc_args (hnorm 0) */
#define BC_A(a) (a).m, (a).x, (a).c1, (a).c2, (a).lev, (a).sp, (a).dr, (a).nobs, (a).pos, (a).logp, (a).opt[0], \
    (a).opt[1], (a).opt[2], (a).hw, 0

static SEXP ivec_r(int n, const int32_t *v)
{
    SEXP o = PROTECT(Rf_allocVector(INTSXP, n));
    if (n) memcpy(INTEGER(o), v, (size_t) n * sizeof(int));
    UNPROTECT(1);
    return o;
}

SEXP C_sl_backcast_obj(SEXP prob, SEXP par, SEXP fit, SEXP grad)
{
    static const char *nm[] = {"value", "gradient"};
    sl_ctx cx;
    bc_args a;
    int st, nf = len_int(fit), wg = lgl1(grad, "grad");
    double f = 0.0, g[3] = {0.0, 0.0, 0.0};
    SEXP el[2], out;
    bc_args_get(prob, &a);
    if (nf > 3) Rf_errorcall(R_NilValue, "interner Fehler: hoechstens 3 Parameter");
    ctx_init(&cx);
    st = sl_backcast_obj(&cx, BC_A(a), dvec(par, 3, "par"), nf, ivec(fit, -1, "fit"), &f, wg ? g : NULL, NULL, NULL);
    finish(&cx, st, 0);
    el[0] = PROTECT(Rf_ScalarReal(f)); el[1] = PROTECT(wg ? rvec(nf, g) : R_NilValue);
    out = named(2, nm, el);
    UNPROTECT(2);
    return out;
}

/* Zielwert mit Fehlervektoren (objective wie prob): list(value, level, ret); level nur ohne objective 2 */
SEXP C_sl_backcast_err(SEXP prob, SEXP par)
{
    static const char *nm[] = {"value", "level", "ret"};
    sl_ctx cx;
    bc_args a;
    int st, nr;
    double f = 0.0;
    SEXP el[3], out;
    bc_args_get(prob, &a);
    nr = a.nobs > a.opt[2] ? a.nobs - a.opt[2] : 0;
    el[1] = PROTECT(Rf_allocVector(REALSXP, a.nobs));
    el[2] = PROTECT(Rf_allocVector(REALSXP, nr));
    ctx_init(&cx);
    st = sl_backcast_obj(&cx, BC_A(a), dvec(par, 3, "par"), 0, NULL, &f, NULL, REAL(el[1]), REAL(el[2]));
    finish(&cx, st, 2);
    el[0] = PROTECT(Rf_ScalarReal(f));
    out = named(3, nm, el);
    UNPROTECT(3);
    return out;
}

SEXP C_sl_backcast_loss(SEXP e, SEXP loss)
{
    sl_ctx cx;
    double v = 0.0;
    int st;
    const double *ev = dvec(e, -1, "e");
    ctx_init(&cx);
    st = sl_backcast_loss(&cx, XLENGTH(e), ev, Rf_asInteger(loss), &v);
    finish(&cx, st, 0);
    return Rf_ScalarReal(v);
}

/* Gitter: list(vals, best, value, metrics (6 Indizes oder NULL), rand) */
SEXP C_sl_backcast_grid(SEXP prob, SEXP par0, SEXP which, SEXP grid, SEXP metrics)
{
    static const char *nm[] = {"vals", "best", "value", "metrics", "rand"};
    sl_ctx cx;
    bc_args a;
    int st, met = lgl1(metrics, "metrics"), rand = 0;
    int64_t ib = 0;
    int32_t mb[6];
    double vmin = 0.0;
    const double *g = dvec(grid, -1, "grid");
    R_xlen_t ng = XLENGTH(grid);
    SEXP el[5], out;
    bc_args_get(prob, &a);
    el[0] = PROTECT(Rf_allocVector(REALSXP, ng));
    ctx_init(&cx);
    st = sl_backcast_grid(&cx, BC_A(a), dvec(par0, 3, "par0"), Rf_asInteger(which), ng, g, met, REAL(el[0]), &ib, &vmin,
                          mb, &rand);
    finish(&cx, st, 1);
    el[1] = PROTECT(Rf_ScalarInteger((int) ib)); el[2] = PROTECT(Rf_ScalarReal(vmin));
    el[3] = PROTECT(met ? ivec_r(6, mb) : R_NilValue); el[4] = PROTECT(Rf_ScalarLogical(rand));
    out = named(5, nm, el);
    UNPROTECT(5);
    return out;
}

/* Brent: list(par, value, nbad, rand) */
SEXP C_sl_backcast_fit1(SEXP prob, SEXP par0, SEXP which, SEXP lo, SEXP hi, SEXP tol)
{
    static const char *nm[] = {"par", "value", "nbad", "rand"};
    sl_ctx cx;
    bc_args a;
    int st, rand = 0;
    int64_t nbad = 0;
    double t = 0.0, v = 0.0;
    SEXP el[4], out;
    bc_args_get(prob, &a);
    ctx_init(&cx);
    st = sl_backcast_fit1(&cx, BC_A(a), dvec(par0, 3, "par0"), Rf_asInteger(which), d1(lo, "lower"), d1(hi, "upper"),
                          d1(tol, "tol"), &t, &v, &nbad, &rand);
    finish(&cx, st, 0);
    el[0] = PROTECT(Rf_ScalarReal(t)); el[1] = PROTECT(Rf_ScalarReal(v)); el[2] = PROTECT(Rf_ScalarReal((double) nbad));
    el[3] = PROTECT(Rf_ScalarLogical(rand));
    out = named(4, nm, el);
    UNPROTECT(4);
    return out;
}

/* BFGS: list(par, value, convergence) bzw. mit rand = TRUE zusätzlich rand (Bits je Parameter) */
SEXP C_sl_backcast_fit(SEXP prob, SEXP par0, SEXP fit, SEXP lo, SEXP hi, SEXP srand)
{
    static const char *nm[] = {"par", "value", "convergence", "rand"};
    sl_ctx cx;
    bc_args a;
    int st, nf = len_int(fit), code = 0, rand = 0, wr = lgl1(srand, "rand");
    double v = 0.0, p[3] = {0.0, 0.0, 0.0};
    SEXP el[4], out;
    bc_args_get(prob, &a);
    if (nf < 1 || nf > 3) Rf_errorcall(R_NilValue, "interner Fehler: 1 bis 3 Parameter");
    ctx_init(&cx);
    st = sl_backcast_fit(&cx, BC_A(a), dvec(par0, 3, "par0"), nf, ivec(fit, -1, "fit"), dvec(lo, nf, "lower"),
                         dvec(hi, nf, "upper"), NULL, p, &v, &code, &rand);
    finish(&cx, st, 0);
    el[0] = PROTECT(rvec(nf, p)); el[1] = PROTECT(Rf_ScalarReal(v)); el[2] = PROTECT(Rf_ScalarInteger(code));
    el[3] = PROTECT(Rf_ScalarInteger(rand));
    out = named(wr ? 4 : 3, nm, el);
    UNPROTECT(4);
    return out;
}

/* Kennzahltabelle: Indizes 1..G (6) */
SEXP C_sl_backcast_metric_table(SEXP err)
{
    sl_ctx cx;
    int nr = 0, nc = 0, st;
    int32_t b[6];
    const double *e = dmat(err, &nr, &nc, "err_mat");
    ctx_init(&cx);
    st = sl_backcast_metric_table(&cx, nr, nc, e, b, NULL);
    finish(&cx, st, 0);
    return ivec_r(6, b);
}

/* Diagnosen: list(out (9), rel, flags) */
SEXP C_sl_backcast_diag(SEXP r, SEXP pos, SEXP logp, SEXP day)
{
    static const char *nm[] = {"out", "rel", "flags"};
    sl_ctx cx;
    int st, flags = 0, no = len_int(pos);
    SEXP el[3], out;
    el[0] = PROTECT(Rf_allocVector(REALSXP, 9)); el[1] = PROTECT(Rf_allocVector(REALSXP, no));
    ctx_init(&cx);
    st = sl_backcast_diag(&cx, len_int(r), dvec(r, -1, "r"), no, ivec(pos, -1, "pos"), dvec(logp, no, "logp"),
                          dvec(day, no, "day"), REAL(el[0]), REAL(el[1]), &flags);
    finish(&cx, st, 2);
    el[2] = PROTECT(Rf_ScalarInteger(flags));
    out = named(3, nm, el);
    UNPROTECT(3);
    return out;
}

/* Vorbereitung: list(x, dd, ter_cost, fin, sp_unit, dr_unit) */
SEXP C_sl_backcast_prep(SEXP idx, SEXP day, SEXP ter, SEXP rate, SEXP lev, SEXP geom, SEXP tb, SEXP rb, SEXP lag)
{
    static const char *nm[] = {"x", "dd", "ter_cost", "fin", "sp_unit", "dr_unit"};
    sl_ctx cx;
    int st, k, n = len_int(idx);
    SEXP el[6], out;
    for (k = 0; k < 6; k++) el[k] = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_backcast_prep(&cx, n, dvec(idx, -1, "idx"), dvec(day, n, "day"), dvec(ter, n, "ter"), dvec(rate, n, "rate"),
                          d1(lev, "leverage"), lgl1(geom, "geometric"), d1(tb, "ter_basis"), d1(rb, "rate_basis"),
                          (int64_t) Rf_asInteger(lag), REAL(el[0]), REAL(el[1]), REAL(el[2]), REAL(el[3]), REAL(el[4]),
                          REAL(el[5]));
    finish(&cx, st, 6);
    out = named(6, nm, el);
    UNPROTECT(6);
    return out;
}

/* Modellrenditen (modell 0 Struktur, 1 linear, 2 Basis) */
SEXP C_sl_backcast_mr(SEXP modell, SEXP x, SEXP c1, SEXP c2, SEXP lev, SEXP ab, SEXP sp, SEXP dr, SEXP par)
{
    sl_ctx cx;
    int st, n = len_int(sp);
    SEXP out = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_backcast_mr(&cx, n, Rf_asInteger(modell), Rf_isNull(x) ? NULL : dvec(x, n, "x"),
                        Rf_isNull(c1) ? NULL : dvec(c1, n, "c1"), Rf_isNull(c2) ? NULL : dvec(c2, n, "c2"),
                        d1(lev, "lev"), Rf_isNull(ab) ? NULL : dvec(ab, 2, "ab"), dvec(sp, n, "sp"), dvec(dr, n, "dr"),
                        dvec(par, 3, "par"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Lag-Suche: list(cors, sd0, lag, code) */
SEXP C_sl_backcast_lag(SEXP x, SEXP prod, SEXP lev)
{
    static const char *nm[] = {"cors", "sd0", "lag", "code"};
    sl_ctx cx;
    int st, n = len_int(x), lag = 0, code = 0, sd0[5];
    SEXP el[4], out;
    el[0] = PROTECT(Rf_allocVector(REALSXP, 5));
    ctx_init(&cx);
    st = sl_backcast_lag(&cx, n, dvec(x, -1, "x"), dvec(prod, n, "prod"), d1(lev, "leverage"), REAL(el[0]), sd0, &lag,
                         &code);
    finish(&cx, st, 1);
    el[1] = PROTECT(ivec_r(5, (const int32_t *) sd0)); el[2] = PROTECT(Rf_ScalarInteger(lag));
    el[3] = PROTECT(Rf_ScalarInteger(code));
    out = named(4, nm, el);
    UNPROTECT(4);
    return out;
}

/* Fenster: list(w0, w1, pos, logp, code); lo <= 0: Fit-Fenster */
SEXP C_sl_backcast_window(SEXP prod, SEXP idx, SEXP day, SEXP start, SEXP end, SEXP lo, SEXP hi)
{
    static const char *nm[] = {"w0", "w1", "pos", "logp", "code"};
    sl_ctx cx;
    int st, n = len_int(prod), code = 0;
    int64_t w0 = 0, w1 = 0, no = 0;
    int32_t *pos = (int32_t *) R_alloc((size_t) n, sizeof(int32_t));
    double *lp = (double *) R_alloc((size_t) n, sizeof(double));
    SEXP el[5], out;
    ctx_init(&cx);
    st = sl_backcast_window(&cx, n, dvec(prod, -1, "prod"), dvec(idx, n, "idx"), dvec(day, n, "day"), d1(start, "start"),
                            d1(end, "end"), NULL, (int64_t) Rf_asInteger(lo), (int64_t) Rf_asInteger(hi), &w0, &w1, pos,
                            lp, &no, &code);
    finish(&cx, st, 0);
    el[0] = PROTECT(Rf_ScalarInteger((int) w0)); el[1] = PROTECT(Rf_ScalarInteger((int) w1));
    el[2] = PROTECT(ivec_r((int) no, pos)); el[3] = PROTECT(rvec((int) no, lp)); el[4] = PROTECT(Rf_ScalarInteger(code));
    out = named(5, nm, el);
    UNPROTECT(5);
    return out;
}

/* Regressionspaare: list(y, x) */
SEXP C_sl_backcast_regpairs(SEXP prod, SEXP x, SEXP dd, SEXP pos, SEXP lo)
{
    static const char *nm[] = {"y", "x", "dd"};
    sl_ctx cx;
    int st, n = len_int(prod), no = len_int(pos);
    int64_t k = 0;
    double *y = (double *) R_alloc((size_t) (no + 1), sizeof(double)), *xx = (double *) R_alloc((size_t) (no + 1), sizeof(double));
    double *dz = (double *) R_alloc((size_t) (no + 1), sizeof(double));
    SEXP el[3], out;
    ctx_init(&cx);
    st = sl_backcast_regpairs(&cx, n, dvec(prod, -1, "prod"), dvec(x, n, "x"), dvec(dd, n, "dd"), no, ivec(pos, -1, "pos"),
                              (int64_t) Rf_asInteger(lo), y, xx, dz, &k);
    finish(&cx, st, 0);
    el[0] = PROTECT(rvec((int) k, y)); el[1] = PROTECT(rvec((int) k, xx)); el[2] = PROTECT(rvec((int) k, dz));
    out = named(3, nm, el);
    UNPROTECT(3);
    return out;
}

/* Parametersatz: list(fit, codes) */
SEXP C_sl_backcast_fitset(SEXP modell, SEXP lev, SEXP fit)
{
    static const char *nm[] = {"fit", "codes"};
    sl_ctx cx;
    int st, nf = len_int(fit), no = 0, nc = 0, codes[3];
    int32_t o[3];
    SEXP el[2], out;
    if (nf > 3) Rf_errorcall(R_NilValue, "interner Fehler: hoechstens 3 Parameter");
    ctx_init(&cx);
    st = sl_backcast_fitset(&cx, 0, Rf_asInteger(modell), d1(lev, "leverage"), nf, ivec(fit, -1, "fit"), o, &no, codes, &nc);
    finish(&cx, st, 0);
    el[0] = PROTECT(ivec_r(no, o)); el[1] = PROTECT(ivec_r(nc, (const int32_t *) codes));
    out = named(2, nm, el);
    UNPROTECT(2);
    return out;
}

/* Verkettungszeile: c(k0, last_obs, code) */
SEXP C_sl_backcast_k0(SEXP prod, SEXP day, SEXP modus, SEXP sday)
{
    sl_ctx cx;
    int st, n = len_int(prod), code = 0;
    int64_t k0 = 0, last = 0;
    int32_t r[3];
    ctx_init(&cx);
    st = sl_backcast_k0(&cx, n, dvec(prod, -1, "prod"), dvec(day, n, "day"), Rf_asInteger(modus), d1(sday, "splice"), &k0,
                        &last, &code);
    finish(&cx, st, 0);
    r[0] = (int32_t) k0; r[1] = (int32_t) last; r[2] = code;
    return ivec_r(3, r);
}

/* Verkettung: list(value, ret, model, source, last_obs, f0) */
/* Reststreuung (seit 1.6.7): list(pool_n, back_n, out); draws NULL = nur die Zahlen */
SEXP C_sl_backcast_resid(SEXP prod, SEXP rmod, SEXP lo, SEXP hi, SEXP k0, SEXP draws)
{
    static const char *nm[] = {"pool_n", "back_n", "out"};
    sl_ctx cx;
    int st, n = len_int(prod);
    int64_t np = 0, nb = 0;
    SEXP el[3], out;
    el[2] = PROTECT(Rf_allocVector(REALSXP, Rf_isNull(draws) ? 0 : n));
    ctx_init(&cx);
    st = sl_backcast_resid(&cx, n, dvec(prod, -1, "prod"), dvec(rmod, n, "r_mod"), (int64_t) Rf_asInteger(lo),
                           (int64_t) Rf_asInteger(hi), (int64_t) Rf_asInteger(k0),
                           Rf_isNull(draws) ? NULL : ivec(draws, -1, "draws"), &np, &nb,
                           Rf_isNull(draws) ? NULL : REAL(el[2]));
    finish(&cx, st, 1);
    el[0] = PROTECT(Rf_ScalarInteger((int) np)); el[1] = PROTECT(Rf_ScalarInteger((int) nb));
    out = named(3, nm, el);
    UNPROTECT(3);
    return out;
}

SEXP C_sl_backcast_chain(SEXP prod, SEXP idx, SEXP rmod, SEXP handel, SEXP resid, SEXP k0, SEXP fill, SEXP rebase)
{
    static const char *nm[] = {"value", "ret", "model", "source", "last_obs", "f0"};
    sl_ctx cx;
    int st, m = len_int(prod), n = Rf_isNull(handel) ? m : len_int(handel), k;
    int64_t last = 0, f0 = 0;
    const int *hd = Rf_isNull(handel) ? NULL : ivec(handel, n, "handel");
    SEXP el[6], out;
    for (k = 0; k < 3; k++) el[k] = PROTECT(Rf_allocVector(REALSXP, n));
    el[3] = PROTECT(Rf_allocVector(INTSXP, n));
    ctx_init(&cx);
    st = sl_backcast_chain(&cx, n, dvec(prod, -1, "prod"), dvec(idx, m, "idx"), dvec(rmod, m, "r_mod"), hd,
                           Rf_isNull(resid) ? NULL : dvec(resid, m, "resid"),
                           (int64_t) Rf_asInteger(k0), Rf_asInteger(fill), d1(rebase, "rebase"), REAL(el[0]), REAL(el[1]),
                           REAL(el[2]), INTEGER(el[3]), &last, &f0);
    finish(&cx, st, 4);
    el[4] = PROTECT(Rf_ScalarInteger((int) last)); el[5] = PROTECT(Rf_ScalarInteger((int) f0));
    out = named(6, nm, el);
    UNPROTECT(6);
    return out;
}

/* ── MS-GARCH, HMM ── */

SEXP C_sl_ms_garch_filter(SEXP y, SEXP om, SEXP al, SEXP be, SEXP ga, SEXP P, SEXP xi0, SEXP h1)
{
    static const char *nm[] = {"loglik", "h", "pred", "filt", "lB"};
    sl_ctx cx;
    int n = len_int(y), K = len_int(om), st;
    double ll = 0.0;
    SEXP el[5], out, h, pr, fl, lB;
    const double *yy = dvec(y, -1, "y");
    if (K < 1 || K > 1000) Rf_errorcall(R_NilValue, "ms_garch_filter: 'omega' muss 1 bis 1000 Werte haben (einen je Regime).");
    h = PROTECT(Rf_allocMatrix(REALSXP, n, K)); pr = PROTECT(Rf_allocMatrix(REALSXP, n, K));
    fl = PROTECT(Rf_allocMatrix(REALSXP, n, K)); lB = PROTECT(Rf_allocMatrix(REALSXP, n, K));
    ctx_init(&cx);
    st = sl_msgarch_filter(&cx, n, yy, K, dvec(om, K, "omega"), dvec(al, K, "alpha"), dvec(be, K, "beta"), dvec(ga, K, "gamma"),
                           dvec(P, (R_xlen_t) K * K, "P"), dvec(xi0, K, "xi0"), d1(h1, "h1"),
                           REAL(h), REAL(pr), REAL(fl), REAL(lB), &ll);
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
    st = sl_msgarch_nll(&cx, len_int(y), dvec(y, -1, "y"), k, g, dvec(theta, sl_msgarch_npar(k, g), "theta"),
                        d1(h1, "h1"), &v);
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
    st = sl_msgarch_grad(&cx, len_int(y), dvec(y, -1, "y"), k, g, dvec(theta, np, "theta"), d1(h1, "h1"), &v, REAL(gr));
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
    st = sl_msgarch_starts(&cx, len_int(y), dvec(y, -1, "y"), k, g, d1(h1, "h1"), lgl1(all, "all"), &ns, REAL(buf));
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
    st = sl_msgarch_fit(&cx, len_int(y), dvec(y, -1, "y"), k, g, nc, s, d1(h1, "h1"), NULL, REAL(th), &v, &code);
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
    int k = int1_strict(K, "K"), g = lgl1(gjr, "gjr"), n = len_int(y), st, code = 0;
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
                                REAL(el[4]), (int32_t *) INTEGER(el[5]), REAL(el[6]), &ll, &code, int1_strict(threads, "threads"));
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
    st = sl_hmm_em_univ(&cx, len_int(x), dvec(x, -1, "x"), k, int1_strict(win, "win"), int1_strict(maxit, "max_iter"), d1(tol, "tol"),
                        REAL(el[0]), REAL(el[1]), REAL(el[2]), &ll, &it);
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
    st = sl_hmm_viterbi(&cx, n, K, b, a, dvec(lp0, K, "lp0"), (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* ── Bootstrap-Kerne (Zustand raw(32) -> list(Ergebnis, Zustand)) ── */

#define BOOT_BEGIN(state) sl_rng r; sl_ctx cx; int st; get_state(state, &r); ctx_init(&cx)

static int count_out(SEXP n_out)
{
    int v = int1_strict(n_out, "n_out");
    if (v < 0) Rf_errorcall(R_NilValue, "n_out muss >= 0 sein");
    return v;
}

SEXP C_sl_boot_idx_iid(SEXP state, SEXP n_src, SEXP n_out)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, no)), res;
    st = sl_boot_idx_iid(&cx, &r, int1_strict(n_src, "n_src"), no, (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_idx_block(SEXP state, SEXP n_src, SEXP n_out, SEXP bl, SEXP circ)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, no)), res;
    st = sl_boot_idx_block(&cx, &r, int1_strict(n_src, "n_src"), no, int1_strict(bl, "block_length"), lgl1(circ, "circular"),
                           (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_idx_stationary(SEXP state, SEXP n_src, SEXP n_out, SEXP L)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, no)), res;
    st = sl_boot_idx_stationary(&cx, &r, int1_strict(n_src, "n_src"), no, d1(L, "L"), (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_idx_regime(SEXP state, SEXP regimes, SEXP trans, SEXP n_out)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out), K, kc;
    const double *tr = dmat(trans, &K, &kc, "trans");
    SEXP out, res;
    if (kc != K) Rf_errorcall(R_NilValue, "interner Fehler: trans muss quadratisch sein");
    out = PROTECT(Rf_allocVector(INTSXP, no));
    st = sl_boot_idx_regime(&cx, &r, len_int(regimes), ivec(regimes, -1, "regimes"), K, tr, no, (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_idx_tails(SEXP state, SEXP n_out, SEXP pl, SEXP pr, SEXP bulk, SEXP left, SEXP right)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, no)), res;
    st = sl_boot_idx_tails(&cx, &r, no, d1(pl, "p_l"), d1(pr, "p_r"), len_int(bulk), ivec(bulk, -1, "bulk_idx"),
                           len_int(left), ivec(left, -1, "left_idx"), len_int(right), ivec(right, -1, "right_idx"),
                           (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_wild(SEXP state, SEXP ret, SEXP type)
{
    BOOT_BEGIN(state);
    int n, k;
    const double *x = dmat(ret, &n, &k, "returns");
    SEXP out = PROTECT(Rf_allocMatrix(REALSXP, n, k)), res;
    st = sl_boot_wild(&cx, &r, n, k, x, int1_strict(type, "type"), REAL(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_reset(SEXP state, SEXP ret, SEXP p_break)
{
    BOOT_BEGIN(state);
    int n, k;
    const double *x = dmat(ret, &n, &k, "returns");
    SEXP out = PROTECT(Rf_allocMatrix(REALSXP, n, k)), res;
    st = sl_boot_reset(&cx, &r, n, k, x, d1(p_break, "p_break"), REAL(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

static SEXP ret_idx(SEXP ret, SEXP idx)
{
    static const char *nm[] = {"ret", "idx"};
    SEXP el[2];
    el[0] = ret; el[1] = idx;
    return named(2, nm, el);
}

/* par_l, par_r = c(p, thresh, scale, shape); joint logisch (seit 1.6.7) */
SEXP C_sl_boot_evt(SEXP state, SEXP ret, SEXP base, SEXP joint, SEXP n_out, SEXP par_l, SEXP pool_l, SEXP par_r,
                   SEXP pool_r, SEXP bulk)
{
    BOOT_BEGIN(state);
    int n, k, no = count_out(n_out);
    const double *x = dmat(ret, &n, &k, "returns"), *a = dvec(par_l, 4, "par_l"), *b = dvec(par_r, 4, "par_r");
    SEXP out = PROTECT(Rf_allocMatrix(REALSXP, no, k)), idx = PROTECT(Rf_allocVector(INTSXP, no)), res, lst;
    st = sl_boot_evt(&cx, &r, n, k, x, int1_strict(base, "base"), Rf_asLogical(joint) == 1, no, a[0], a[1], a[2], a[3], len_int(pool_l),
                     ivec(pool_l, -1, "pool_l"), b[0], b[1], b[2], b[3], len_int(pool_r), ivec(pool_r, -1, "pool_r"),
                     len_int(bulk), ivec(bulk, -1, "bulk_idx"), REAL(out), (int32_t *) INTEGER(idx));
    finish(&cx, st, 2);
    lst = PROTECT(ret_idx(out, idx));
    res = pair(lst, &r);
    UNPROTECT(3);
    return res;
}

/* cross = list(cols (int, 0-basiert), mu, om, al, be, ratio (int), s2, z (Matrix n_src x m)) */
typedef struct { int m; const int32_t *cols, *ratio; const double *mu, *om, *al, *be, *s2, *z; } cross_args;

static void get_cross(SEXP cr, int n_src, cross_args *c)
{
    int zr, zc;
    if (TYPEOF(cr) != VECSXP || XLENGTH(cr) != 8) Rf_errorcall(R_NilValue, "interner Fehler: cross muss eine Liste mit 8 Elementen sein");
    c->m = len_int(VECTOR_ELT(cr, 0));
    c->cols = ivec(VECTOR_ELT(cr, 0), -1, "cross_cols");
    c->mu = dvec(VECTOR_ELT(cr, 1), c->m, "cmu");
    c->om = dvec(VECTOR_ELT(cr, 2), c->m, "com");
    c->al = dvec(VECTOR_ELT(cr, 3), c->m, "cal");
    c->be = dvec(VECTOR_ELT(cr, 4), c->m, "cbe");
    c->ratio = ivec(VECTOR_ELT(cr, 5), c->m, "cratio");
    c->s2 = dvec(VECTOR_ELT(cr, 6), c->m, "cs2");
    c->z = dmat(VECTOR_ELT(cr, 7), &zr, &zc, "z_cross");
    if (zc != c->m || (c->m > 0 && zr != n_src)) Rf_errorcall(R_NilValue, "interner Fehler: z_cross muss n_src x m sein");
}

/* g = c(mu, omega, alpha, beta, gamma, s2_init) */
SEXP C_sl_boot_garch(SEXP state, SEXP n_out, SEXP base, SEXP k, SEXP g, SEXP z_base, SEXP valid, SEXP cross)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out), kk = int1_strict(k, "k"), ns = len_int(z_base);
    const double *p = dvec(g, 6, "garch");
    cross_args c;
    SEXP out, idx, lst, res;
    get_cross(cross, ns, &c);
    out = PROTECT(Rf_allocMatrix(REALSXP, no, kk));
    idx = PROTECT(Rf_allocVector(INTSXP, no));
    st = sl_boot_garch(&cx, &r, no, int1_strict(base, "base"), kk, p[0], p[1], p[2], p[3], p[4], p[5], ns, dvec(z_base, -1, "z_base"),
                       len_int(valid), ivec(valid, -1, "valid"), c.m, c.cols, c.mu, c.om, c.al, c.be, c.ratio, c.s2, c.z,
                       REAL(out), (int32_t *) INTEGER(idx));
    finish(&cx, st, 2);
    lst = PROTECT(ret_idx(out, idx));
    res = pair(lst, &r);
    UNPROTECT(3);
    return res;
}

/* m = list(mu, omega, alpha, beta, gamma, phi, lambda, trans, delta, unc_var, stat_prob) */
SEXP C_sl_boot_ms_garch(SEXP state, SEXP n_out, SEXP base, SEXP k, SEXP m, SEXP pool_off, SEXP pool_idx,
                        SEXP z_base, SEXP cross)
{
    static const char *nm[] = {"ret", "idx", "regime"};
    BOOT_BEGIN(state);
    int no = count_out(n_out), kk = int1_strict(k, "k"), ns = len_int(z_base), K, tr, tc, dr, dc, i;
    const double *v[11];
    cross_args c;
    SEXP out, idx, reg, el[3], lst, res;
    if (TYPEOF(m) != VECSXP || XLENGTH(m) != 11) Rf_errorcall(R_NilValue, "interner Fehler: m muss eine Liste mit 11 Elementen sein");
    K = len_int(VECTOR_ELT(m, 0));
    for (i = 0; i < 7; i++) v[i] = dvec(VECTOR_ELT(m, i), K, "Regimeparameter");
    v[7] = dmat(VECTOR_ELT(m, 7), &tr, &tc, "trans");
    v[8] = dmat(VECTOR_ELT(m, 8), &dr, &dc, "delta");
    if (tr != K || tc != K || dr != K || dc != K) Rf_errorcall(R_NilValue, "interner Fehler: trans und delta muessen K x K sein");
    v[9] = dvec(VECTOR_ELT(m, 9), K, "unc_var");
    v[10] = dvec(VECTOR_ELT(m, 10), K, "stat_prob");
    get_cross(cross, ns, &c);
    /* seit 1.6.4: pool_idx mindestens pool_off[K] lang, z_base double (bis 1.6.3 las der Kern dahinter) */
    {
        const int32_t *po = ivec(pool_off, K + 1, "pool_off");
        if (po[K] < 0 || (R_xlen_t) po[K] > XLENGTH(pool_idx))
            Rf_errorcall(R_NilValue, "interner Fehler: pool_idx kuerzer als pool_off[K + 1]");
        (void) dvec(z_base, -1, "z_base");
    }
    out = PROTECT(Rf_allocMatrix(REALSXP, no, kk));
    idx = PROTECT(Rf_allocVector(INTSXP, no));
    reg = PROTECT(Rf_allocVector(INTSXP, no));
    st = sl_boot_ms_garch(&cx, &r, no, int1_strict(base, "base"), kk, K, v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8],
                          v[9], v[10], ivec(pool_off, K + 1, "pool_off"), ivec(pool_idx, -1, "pool_idx"), ns, REAL(z_base),
                          c.m, c.cols, c.mu, c.om, c.al, c.be, c.ratio, c.s2, c.z, REAL(out), (int32_t *) INTEGER(idx),
                          (int32_t *) INTEGER(reg));
    finish(&cx, st, 3);
    el[0] = out; el[1] = idx; el[2] = reg;
    lst = PROTECT(named(3, nm, el));
    res = pair(lst, &r);
    UNPROTECT(4);
    return res;
}

SEXP C_sl_rolling_vol(SEXP x, SEXP window)
{
    sl_ctx cx;
    int n = len_int(x), st;
    SEXP out = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_rolling_vol(&cx, n, dvec(x, -1, "x"), int1_strict(window, "window"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* seit 1.6.5: rollierende Volatilität mit Fenster in Kalendertagen */
SEXP C_sl_rolling_vol_days(SEXP x, SEXP day, SEXP days)
{
    sl_ctx cx;
    int n = len_int(x), st;
    SEXP out = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_rolling_vol_days(&cx, n, dvec(x, -1, "x"), dvec(day, n, "day"), d1(days, "days"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* seit 1.6.5: stationäre Verteilung einer Übergangsmatrix (K x K, spaltenweise) wie im Kern */
SEXP C_sl_msgarch_stat(SEXP P)
{
    int K;
    SEXP out;
    if (!Rf_isReal(P) || !Rf_isMatrix(P) || Rf_nrows(P) != Rf_ncols(P) || Rf_nrows(P) < 1)
        Rf_errorcall(R_NilValue, "interner Fehler: msgarch_stat erwartet eine quadratische Zahlenmatrix.");
    K = Rf_nrows(P);
    out = PROTECT(Rf_allocVector(REALSXP, K));
    sl_msgarch_stat(K, REAL(P), REAL(out));
    UNPROTECT(1);
    return out;
}

SEXP C_sl_assign_regimes(SEXP vol, SEXP thresh)
{
    sl_ctx cx;
    int n = len_int(vol), st;
    SEXP out = PROTECT(Rf_allocVector(INTSXP, n));
    ctx_init(&cx);
    st = sl_assign_regimes(&cx, n, dvec(vol, -1, "vol"), len_int(thresh), dvec(thresh, -1, "thresh"),
                           (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_estimate_trans_mat(SEXP regimes, SEXP K, SEXP alpha)
{
    sl_ctx cx;
    int k = int1_strict(K, "K"), st;
    SEXP out;
    if (k < 1) Rf_errorcall(R_NilValue, "K muss >= 1 sein");
    out = PROTECT(Rf_allocMatrix(REALSXP, k, k));
    ctx_init(&cx);
    st = sl_estimate_trans_mat(&cx, len_int(regimes), ivec(regimes, -1, "regimes"), k, d1(alpha, "alpha"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
