/* r/src/b_prn.cpp -- .Call-Hüllen des Bereichs PRN (Registrierung in init.cpp). */

#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#include <string.h>

#include "slc_gkx_ctx.h"
#include "slc_gop_opt.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */

static void need_real_n(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != REALSXP || (n >= 0 && XLENGTH(x) != n))
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss double der Laenge %ld sein", what, (long) n);
}

/* ctrl = c(maxit, maxfev, reltol, gtol, xtol, fnscale); parscale NULL oder double(n) */
static void get_ctrl(SEXP ctrl, SEXP parscale, int n, sl_opt_ctrl *c, int method)
{
    const double *v;
    sl_opt_ctrl_default(c, method);
    need_real_n(ctrl, 6, "ctrl");
    v = REAL(ctrl);
    /* seit 1.6.4: nur Werte im Bereich von int umwandeln (bis 1.6.3 undefiniert ab 2^31) */
    if (!(v[0] >= -2147483648.0 && v[0] <= 2147483647.0) || !(v[1] >= -2147483648.0 && v[1] <= 2147483647.0))
        Rf_errorcall(R_NilValue, "interner Fehler: maxit/maxfev ausserhalb des Bereichs von int");
    c->maxit = (int) v[0];
    c->maxfev = (int) v[1];
    c->reltol = v[2];
    c->gtol = v[3];
    c->xtol = v[4];
    c->fnscale = v[5];
    if (parscale != R_NilValue) {
        need_real_n(parscale, n, "parscale");
        c->parscale = REAL(parscale);
    }
}

static const double *opt_bound(SEXP b, int n, const char *what)
{
    if (b == R_NilValue) return NULL;
    need_real_n(b, n, what);
    return REAL(b);
}

/* Länge eines wahlweisen Felds (NULL: 0) */
static int64_t opt_len(SEXP b)
{
    return b == R_NilValue ? 0 : (int64_t) XLENGTH(b);
}

static SEXP result_list(const double *par, int n, double f, int code, int iter, int nfev, int ngev, int ntot, int reason)
{
    const char *nm[] = {"par", "value", "convergence", "iterations", "nfev", "ngev", "evaluations", "message"};
    SEXP out = PROTECT(Rf_allocVector(VECSXP, 8)), names = PROTECT(Rf_allocVector(STRSXP, 8)), p;
    int i;
    p = Rf_allocVector(REALSXP, n);
    SET_VECTOR_ELT(out, 0, p);
    memcpy(REAL(p), par, (size_t) n * sizeof(double));
    SET_VECTOR_ELT(out, 1, Rf_ScalarReal(f));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 3, Rf_ScalarInteger(iter));
    SET_VECTOR_ELT(out, 4, Rf_ScalarInteger(nfev));
    SET_VECTOR_ELT(out, 5, Rf_ScalarInteger(ngev));
    SET_VECTOR_ELT(out, 6, Rf_ScalarInteger(ntot));
    SET_VECTOR_ELT(out, 7, reason < 0 ? Rf_ScalarString(NA_STRING) : Rf_mkString(sl_opt_message(reason)));
    for (i = 0; i < 8; i++) SET_STRING_ELT(names, i, Rf_mkChar(nm[i]));
    Rf_setAttrib(out, R_NamesSymbol, names);
    UNPROTECT(2);
    return out;
}

/* Zahl der Parameter (int): Länge von x; über 2147483647 eine Meldung statt stillem Abschneiden */
static int par_n(SEXP x, const char *fn)
{
    if (XLENGTH(x) > 2147483647)
        Rf_errorcall(R_NilValue, "interner Fehler: %s: n = %lld außerhalb [0, 2147483647]", fn, (long long) XLENGTH(x));
    return (int) XLENGTH(x);
}

/* ── Pruefhilfen: dieselbe C-Zielfunktion fuer R, Python und Julia ── */

SEXP C_sl_opt_testfn(SEXP id, SEXP x, SEXP grad)
{
    int k = int1_strict(id, "id"), n, g;
    SEXP out, gv;
    need_real_n(x, -1, "x");
    n = par_n(x, "sl_opt_testfn");
    g = int1_strict(grad, "grad");
    if (!g) return Rf_ScalarReal(sl_opt_testfn(k, n, REAL(x), NULL));
    gv = PROTECT(Rf_allocVector(REALSXP, n));
    out = PROTECT(Rf_allocVector(VECSXP, 2));
    SET_VECTOR_ELT(out, 0, Rf_ScalarReal(sl_opt_testfn(k, n, REAL(x), REAL(gv))));
    SET_VECTOR_ELT(out, 1, gv);
    UNPROTECT(2);
    return out;
}

/* direkter C-Weg (sl_minimize) mit einer Pruefffunktion */
SEXP C_sl_opt_minimize_test(SEXP id, SEXP method, SEXP x0, SEXP lo, SEXP hi, SEXP ctrl, SEXP parscale, SEXP use_grad)
{
    int m = int1_strict(method, "method"), n, st, code = 0, iter = 0, nfev = 0, ntot = 0;
    double f = 0.0;
    sl_opt_ctrl c;
    sl_ctx cx;
    SEXP x, out;
    need_real_n(x0, -1, "par");
    n = par_n(x0, "sl_opt_test_minimize");
    get_ctrl(ctrl, parscale, n, &c, m);
    x = PROTECT(Rf_duplicate(x0));
    ctx_init(&cx);
    st = sl_opt_test_minimize(&cx, int1_strict(id, "id"), m, n, REAL(x), opt_len(lo), opt_bound(lo, n, "lower"),
                              opt_len(hi), opt_bound(hi, n, "upper"), opt_len(parscale), &c,
                              int1_strict(use_grad, "use_grad"), &f, &code, &iter, &nfev, &ntot);
    finish(&cx, st, 1);
    out = result_list(REAL(x), n, f, code, iter, nfev, NA_INTEGER, ntot, -1);
    UNPROTECT(1);
    return out;
}

/* numerischer Gradient einer Prueffunktion */
SEXP C_sl_numgrad_test(SEXP id, SEXP x, SEXP lo, SEXP hi)
{
    int n, st, cnt = 0;
    sl_ctx cx;
    SEXP g;
    need_real_n(x, -1, "x");
    n = par_n(x, "sl_opt_test_numgrad");
    g = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_opt_test_numgrad(&cx, int1_strict(id, "id"), n, REAL(x), opt_len(lo), opt_bound(lo, n, "lower"),
                             opt_len(hi), opt_bound(hi, n, "upper"), REAL(g), &cnt);
    finish(&cx, st, 1);
    UNPROTECT(1);
    return g;
}

}  /* extern "C" */
