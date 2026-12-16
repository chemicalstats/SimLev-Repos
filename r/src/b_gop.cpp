/* r/src/b_gop.cpp -- .Call-Hüllen des Bereichs GOP (Registrierung in init.cpp). */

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

/* Zahl der Parameter (int): Länge von x; über 2147483647 eine Meldung statt stillem Abschneiden */
static int par_n(SEXP x, const char *fn)
{
    if (XLENGTH(x) > 2147483647)
        Rf_errorcall(R_NilValue, "interner Fehler: %s: n = %lld außerhalb [0, 2147483647]", fn, (long long) XLENGTH(x));
    return (int) XLENGTH(x);
}

/* Länge eines wahlweisen Felds (NULL: 0) */
static int64_t opt_len(SEXP b)
{
    return b == R_NilValue ? 0 : (int64_t) XLENGTH(b);
}

/* Dimension n des Arbeitsfelds (sl_opt_dim prüft seine Länge gegen den Kopf) */
static int check_ws_r(SEXP ws)
{
    sl_ctx cx;
    int n = -1;
    if (TYPEOF(ws) != REALSXP || XLENGTH(ws) < 64)
        Rf_errorcall(R_NilValue, "interner Fehler: Arbeitsfeld des Optimierers ungueltig");
    ctx_init(&cx);
    finish(&cx, sl_opt_dim(&cx, (int64_t) XLENGTH(ws), REAL(ws), &n), 0);
    if (n < 1 || XLENGTH(ws) < sl_opt_wsize(SL_OPT_BFGS, n))
        Rf_errorcall(R_NilValue, "interner Fehler: Arbeitsfeld des Optimierers ungueltig");
    return n;
}

/* Arbeitsfeld anlegen und initialisieren */
SEXP C_sl_opt_init(SEXP method, SEXP x0, SEXP lo, SEXP hi, SEXP ctrl, SEXP parscale, SEXP have_grad)
{
    int m = int1_strict(method, "method"), n, st;
    int64_t len;
    sl_opt_ctrl c;
    sl_ctx cx;
    SEXP ws;
    need_real_n(x0, -1, "par");
    n = par_n(x0, "sl_opt_init");
    len = sl_opt_wsize(m, n);
    if (len < 0) Rf_errorcall(R_NilValue, "%s: Verfahren oder Zahl der Parameter ungueltig (n = %d)", sl_opt_method_name(m), n);
    get_ctrl(ctrl, parscale, n, &c, m);
    ws = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) len));
    ctx_init(&cx);
    st = sl_opt_init(&cx, m, n, REAL(x0), opt_len(lo), opt_bound(lo, n, "lower"), opt_len(hi),
                     opt_bound(hi, n, "upper"), opt_len(parscale), &c, int1_strict(have_grad, "have_grad"),
                     (int64_t) XLENGTH(ws), REAL(ws));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return ws;
}

/* Antwort (val: NULL beim ersten Aufruf, sonst f bzw. Gradient) geben und naechste Anfrage holen:
 * list(need, x) bzw. NULL, wenn der Optimierer fertig ist */
SEXP C_sl_opt_next(SEXP ws, SEXP val)
{
    sl_ctx cx;
    int need, st, n;
    int64_t nws;
    SEXP x, out;
    n = check_ws_r(ws);
    nws = (int64_t) XLENGTH(ws);
    ctx_init(&cx);
    if (val != R_NilValue) {
        sl_opt_ask(&cx, nws, REAL(ws), 0, NULL, &need);
        if (need == SL_NEED_F) {
            need_real_n(val, 1, "Funktionswert");
            st = sl_opt_tell(&cx, nws, REAL(ws), REAL(val)[0], 0, NULL);
        } else {
            need_real_n(val, n, "Gradient");
            st = sl_opt_tell(&cx, nws, REAL(ws), 0.0, (int64_t) XLENGTH(val), REAL(val));
        }
        finish(&cx, st, 0);
    }
    x = PROTECT(Rf_allocVector(REALSXP, n));
    st = sl_opt_ask(&cx, nws, REAL(ws), (int64_t) XLENGTH(x), REAL(x), &need);
    finish(&cx, st, 1);
    if (need == SL_DONE) { UNPROTECT(1); return R_NilValue; }
    out = PROTECT(Rf_allocVector(VECSXP, 2));
    SET_VECTOR_ELT(out, 0, Rf_ScalarInteger(need));
    SET_VECTOR_ELT(out, 1, x);
    UNPROTECT(2);
    return out;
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

SEXP C_sl_opt_result(SEXP ws)
{
    int n, code, iter, nfev, ngev, reason, ntot, st;
    double f;
    sl_ctx cx;
    SEXP par, out;
    n = check_ws_r(ws);
    par = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    /* Status des Laufs wie bisher nicht ausgewertet; Längenfehler (Meldung in cx) brechen ab */
    (void) sl_opt_result(&cx, (int64_t) XLENGTH(ws), REAL(ws), (int64_t) XLENGTH(par), REAL(par), &f, &code, &iter,
                         &nfev, &ngev);
    if (cx.status != SL_OK) finish(&cx, cx.status, 1);
    st = sl_opt_info(&cx, (int64_t) XLENGTH(ws), REAL(ws), &reason, &ntot);
    finish(&cx, st, 1);
    out = result_list(REAL(par), n, f, code, iter, nfev, ngev, ntot, reason);
    UNPROTECT(1);
    return out;
}

/* ── Pruefhilfen: dieselbe C-Zielfunktion fuer R, Python und Julia ── */

}  /* extern "C" */
