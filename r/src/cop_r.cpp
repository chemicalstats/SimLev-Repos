/*
 * src/cop_r.cpp -- .Call-Huellen der bivariaten Copula-Familien (seit 1.6.6; core/slc_cop.h)
 *
 * Auswertung (C_sl_cop_eval: Log-Dichte, h-Funktionen, Umkehrungen, Verteilung), Summe der Log-Dichte
 * (C_sl_cop_loglik), Kendalls tau und zurueck (C_sl_cop_tau, C_sl_cop_tau_par), Tail-Koeffizienten (C_sl_cop_tail),
 * Anpassung einer Familie (C_sl_cop_fit; seit 1.6.7 copula_fit fuer alle Familien), Auswahl (C_sl_cop_select) und
 * Unabhaengigkeitstest (C_sl_cop_indep_test). Seit 1.6.6 (core/slc_vine.h): Vine-Anpassung (C_sl_vine_fit),
 * Ziehreihenfolge (C_sl_vine_order) und Simulation (C_sl_vine_sim) fuer R/vine.R und R/scenarios.R. Die R-Seite
 * prueft die Eingaben und baut die Ergebnisobjekte; die Huellen pruefen nur Typen und Laengen (interne Fehler).
 * Registrierung in init.cpp.
 */
#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_cop.h"
#include "slc_vine.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

static const double *par_of(SEXP par)
{
    if (TYPEOF(par) != REALSXP || XLENGTH(par) != 2) bad("cop: par (double, Laenge 2)");
    return REAL(par);
}

static void uv_of(SEXP u, SEXP v)
{
    if (TYPEOF(u) != REALSXP || TYPEOF(v) != REALSXP || XLENGTH(u) != XLENGTH(v)) bad("cop: u, v");
}

/* Auswertung: numeric(n), Attribut "flag" = TRUE bei nicht ausiterierter Umkehrung oder Warnung von qt/pt */
SEXP C_sl_cop_eval(SEXP fam, SEXP rot, SEXP par, SEXP u, SEXP v, SEXP what, SEXP nthreads)
{
    sl_ctx cx;
    SEXP out;
    int st, flag = 0;
    uv_of(u, v);
    out = PROTECT(Rf_allocVector(REALSXP, XLENGTH(u)));
    ctx_init(&cx);
    st = sl_cop_eval(&cx, int1_strict(fam, "fam"), int1_strict(rot, "rot"), par_of(par), XLENGTH(u), REAL(u), REAL(v),
                     int1_strict(what, "what"), int1_strict(nthreads, "nthreads"), REAL(out), &flag);
    finish(&cx, st, 1);
    if (flag) Rf_setAttrib(out, Rf_install("flag"), Rf_ScalarLogical(1));
    UNPROTECT(1);
    return out;
}

SEXP C_sl_cop_loglik(SEXP fam, SEXP rot, SEXP par, SEXP u, SEXP v, SEXP nthreads)
{
    sl_ctx cx;
    double ll;
    int st;
    uv_of(u, v);
    ctx_init(&cx);
    st = sl_cop_loglik(&cx, int1_strict(fam, "fam"), int1_strict(rot, "rot"), par_of(par), XLENGTH(u), REAL(u), REAL(v),
                       int1_strict(nthreads, "nthreads"), &ll);
    finish(&cx, st, 0);
    return Rf_ScalarReal(ll);
}

SEXP C_sl_cop_tau(SEXP fam, SEXP rot, SEXP par)
{
    sl_ctx cx;
    double t;
    int st;
    ctx_init(&cx);
    st = sl_cop_tau(&cx, int1_strict(fam, "fam"), int1_strict(rot, "rot"), par_of(par), &t);
    finish(&cx, st, 0);
    return Rf_ScalarReal(t);
}

SEXP C_sl_cop_tau_par(SEXP fam, SEXP rot, SEXP tau, SEXP par)
{
    sl_ctx cx;
    double p;
    int st;
    ctx_init(&cx);
    st = sl_cop_tau_par(&cx, int1_strict(fam, "fam"), int1_strict(rot, "rot"), num1(tau, "tau"), par_of(par), &p);
    finish(&cx, st, 0);
    return Rf_ScalarReal(p);
}

SEXP C_sl_cop_tail(SEXP fam, SEXP rot, SEXP par)
{
    sl_ctx cx;
    SEXP out = PROTECT(Rf_allocVector(REALSXP, 2));
    int st;
    ctx_init(&cx);
    st = sl_cop_tail(&cx, int1_strict(fam, "fam"), int1_strict(rot, "rot"), par_of(par), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Anpassung: numeric(SL_COP_R_LEN + 2) = Ergebnisfelder (core/slc_cop.h) und Tail-Koeffizienten unten, oben; opt =
 * Schalter SL_COP_FIT_* (seit 1.6.7) */
SEXP C_sl_cop_fit(SEXP fam, SEXP rot, SEXP opt, SEXP u, SEXP v, SEXP nthreads)
{
    sl_ctx cx;
    SEXP out;
    double *r;
    int st, f, ro;
    uv_of(u, v);
    f = int1_strict(fam, "fam"); ro = int1_strict(rot, "rot");
    out = PROTECT(Rf_allocVector(REALSXP, SL_COP_R_LEN + 2));
    r = REAL(out);
    ctx_init(&cx);
    st = sl_cop_fit(&cx, f, ro, int1_strict(opt, "opt"), XLENGTH(u), REAL(u), REAL(v), int1_strict(nthreads, "nthreads"), r);
    if (st == SL_OK) {
        double p[2];
        p[0] = r[SL_COP_R_PAR1]; p[1] = r[SL_COP_R_PAR2];
        if (sl_cop_npar(f) == 0) { r[SL_COP_R_LEN] = r[SL_COP_R_LEN + 1] = 0.0; }
        else st = sl_cop_tail(&cx, f, ro, p, r + SL_COP_R_LEN);
    }
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Auswahl: list(Matrix nc x SL_COP_R_LEN, best (1-basiert)) */
SEXP C_sl_cop_select(SEXP fam, SEXP rot, SEXP crit, SEXP u, SEXP v, SEXP nthreads)
{
    sl_ctx cx;
    SEXP res, out;
    double *tmp;
    int st, best, nc, i, j;
    uv_of(u, v);
    if (TYPEOF(fam) != INTSXP || TYPEOF(rot) != INTSXP || XLENGTH(fam) != XLENGTH(rot) || XLENGTH(fam) < 1) bad("cop_select: fam, rot");
    nc = (int) XLENGTH(fam);
    tmp = (double *) R_alloc((size_t) nc * SL_COP_R_LEN, sizeof(double));
    ctx_init(&cx);
    st = sl_cop_select(&cx, nc, INTEGER(fam), INTEGER(rot), int1_strict(crit, "crit"), XLENGTH(u), REAL(u), REAL(v),
                       int1_strict(nthreads, "nthreads"), tmp, &best);
    finish(&cx, st, 0);
    res = PROTECT(Rf_allocMatrix(REALSXP, nc, SL_COP_R_LEN));
    for (i = 0; i < nc; i++) for (j = 0; j < SL_COP_R_LEN; j++) REAL(res)[i + (R_xlen_t) j * nc] = tmp[(R_xlen_t) i * SL_COP_R_LEN + j];
    out = PROTECT(Rf_allocVector(VECSXP, 2));
    SET_VECTOR_ELT(out, 0, res);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(best + 1));
    UNPROTECT(2);
    return out;
}

SEXP C_sl_cop_indep_test(SEXP n, SEXP tau)
{
    SEXP out = PROTECT(Rf_allocVector(REALSXP, 2));
    sl_cop_indep_test((int64_t) num1(n, "n"), num1(tau, "tau"), REAL(out), REAL(out) + 1);
    UNPROTECT(1);
    return out;
}

/* ── Vine-Copulas (seit 1.6.6) ── */

static int ints_of(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != INTSXP || (n >= 0 && XLENGTH(x) != n)) bad(what);
    return (int) XLENGTH(x);
}

/* Anpassung: list(matrix (d x d), e_int (ne x SL_VINE_I_LEN), e_given (ne x max(d - 2, 1)), e_dbl (ne x SL_VINE_D_LEN),
 * tau (d x d), info (2)); order NULL oder integer(d) */
SEXP C_sl_vine_fit(SEXP U, SEXP cfam, SEXP crot, SEXP structure, SEXP trunc, SEXP crit, SEXP level, SEXP order,
                   SEXP nthreads)
{
    sl_ctx cx;
    SEXP dim, out, M, EI, EG, ED, TM, INF;
    int n, d, ne, gmax, nc, st, i, j, *ti, *tg;
    double *td;
    if (TYPEOF(U) != REALSXP || !Rf_isMatrix(U)) bad("vine_fit: U");
    dim = Rf_getAttrib(U, R_DimSymbol);
    n = INTEGER(dim)[0]; d = INTEGER(dim)[1];
    if (d < 2) bad("vine_fit: d");
    nc = ints_of(cfam, -1, "vine_fit: cfam");
    ints_of(crot, nc, "vine_fit: crot");
    if (order != R_NilValue) ints_of(order, d, "vine_fit: order");
    ne = d * (d - 1) / 2; gmax = d - 2 > 1 ? d - 2 : 1;
    ti = (int *) R_alloc((size_t) ne * SL_VINE_I_LEN, sizeof(int));
    tg = (int *) R_alloc((size_t) ne * gmax, sizeof(int));
    td = (double *) R_alloc((size_t) ne * SL_VINE_D_LEN, sizeof(double));
    out = PROTECT(Rf_allocVector(VECSXP, 6));
    M = PROTECT(Rf_allocMatrix(INTSXP, d, d));
    TM = PROTECT(Rf_allocMatrix(REALSXP, d, d));
    INF = PROTECT(Rf_allocVector(INTSXP, 2));
    ctx_init(&cx);
    st = sl_vine_fit(&cx, (int64_t) n, d, REAL(U), nc, INTEGER(cfam), INTEGER(crot), int1_strict(structure, "structure"),
                     int1_strict(trunc, "trunc"), int1_strict(crit, "crit"), num1(level, "level"),
                     order == R_NilValue ? NULL : INTEGER(order), int1_strict(nthreads, "nthreads"), INTEGER(M), ti, tg,
                     td, REAL(TM), INTEGER(INF));
    finish(&cx, st, 4);
    EI = PROTECT(Rf_allocMatrix(INTSXP, ne, SL_VINE_I_LEN));
    EG = PROTECT(Rf_allocMatrix(INTSXP, ne, gmax));
    ED = PROTECT(Rf_allocMatrix(REALSXP, ne, SL_VINE_D_LEN));
    for (i = 0; i < ne; i++) {
        for (j = 0; j < SL_VINE_I_LEN; j++) INTEGER(EI)[i + (R_xlen_t) j * ne] = ti[(R_xlen_t) i * SL_VINE_I_LEN + j];
        for (j = 0; j < gmax; j++) INTEGER(EG)[i + (R_xlen_t) j * ne] = tg[(R_xlen_t) i * gmax + j];
        for (j = 0; j < SL_VINE_D_LEN; j++) REAL(ED)[i + (R_xlen_t) j * ne] = td[(R_xlen_t) i * SL_VINE_D_LEN + j];
    }
    SET_VECTOR_ELT(out, 0, M); SET_VECTOR_ELT(out, 1, EI); SET_VECTOR_ELT(out, 2, EG); SET_VECTOR_ELT(out, 3, ED);
    SET_VECTOR_ELT(out, 4, TM); SET_VECTOR_ELT(out, 5, INF);
    UNPROTECT(7);
    return out;
}

static int stress_of(SEXP s_idx, SEXP s_lo, SEXP s_hi)
{
    int ns = ints_of(s_idx, -1, "vine: s_idx");
    if (TYPEOF(s_lo) != REALSXP || TYPEOF(s_hi) != REALSXP || XLENGTH(s_lo) != ns || XLENGTH(s_hi) != ns) bad("vine: s_lo, s_hi");
    return ns;
}

static int mat_of(SEXP M)
{
    SEXP dim;
    if (TYPEOF(M) != INTSXP || !Rf_isMatrix(M)) bad("vine: matrix");
    dim = Rf_getAttrib(M, R_DimSymbol);
    if (INTEGER(dim)[0] != INTEGER(dim)[1] || INTEGER(dim)[0] < 2) bad("vine: matrix");
    return INTEGER(dim)[0];
}

/* Ziehreihenfolge: integer(d) */
SEXP C_sl_vine_order(SEXP M, SEXP s_idx, SEXP s_lo, SEXP s_hi)
{
    sl_ctx cx;
    int d = mat_of(M), ns = stress_of(s_idx, s_lo, s_hi), st;
    SEXP out = PROTECT(Rf_allocVector(INTSXP, d));
    ctx_init(&cx);
    st = sl_vine_order(&cx, d, INTEGER(M), ns, INTEGER(s_idx), REAL(s_lo), REAL(s_hi), INTEGER(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Simulation: pair(list(U (N x d), hits, drawn, flag), Zustand); e_par ne x 2 (spaltenweise) */
SEXP C_sl_vine_sim(SEXP state, SEXP M, SEXP e_var1, SEXP e_var2, SEXP e_fam, SEXP e_rot, SEXP e_par, SEXP N,
                   SEXP s_idx, SEXP s_lo, SEXP s_hi, SEXP nthreads)
{
    sl_rng r;
    sl_ctx cx;
    int d = mat_of(M), ne = d * (d - 1) / 2, ns = stress_of(s_idx, s_lo, s_hi), st, flag = 0, i;
    int64_t nn = (int64_t) num1(N, "N"), hits = 0;
    double drawn = 0, *par;
    SEXP res, U, out;
    ints_of(e_var1, ne, "vine_sim: e_var1"); ints_of(e_var2, ne, "vine_sim: e_var2");
    ints_of(e_fam, ne, "vine_sim: e_fam"); ints_of(e_rot, ne, "vine_sim: e_rot");
    if (TYPEOF(e_par) != REALSXP || XLENGTH(e_par) != 2 * (R_xlen_t) ne) bad("vine_sim: e_par");
    par = (double *) R_alloc((size_t) ne * 2, sizeof(double));
    for (i = 0; i < ne; i++) { par[2 * i] = REAL(e_par)[i]; par[2 * i + 1] = REAL(e_par)[i + ne]; }
    get_state(state, &r);
    U = PROTECT(Rf_allocMatrix(REALSXP, (int) nn, d));
    ctx_init(&cx);
    st = sl_vine_sim(&cx, d, INTEGER(M), INTEGER(e_var1), INTEGER(e_var2), INTEGER(e_fam), INTEGER(e_rot), par, &r, nn,
                     ns, INTEGER(s_idx), REAL(s_lo), REAL(s_hi), int1_strict(nthreads, "nthreads"), REAL(U), &hits,
                     &drawn, &flag);
    finish(&cx, st, 1);
    res = PROTECT(Rf_allocVector(VECSXP, 4));
    SET_VECTOR_ELT(res, 0, U);
    SET_VECTOR_ELT(res, 1, Rf_ScalarReal((double) hits));
    SET_VECTOR_ELT(res, 2, Rf_ScalarReal(drawn));
    SET_VECTOR_ELT(res, 3, Rf_ScalarLogical(flag));
    out = pair(res, &r);
    UNPROTECT(2);
    return out;
}

}  /* extern "C" */
