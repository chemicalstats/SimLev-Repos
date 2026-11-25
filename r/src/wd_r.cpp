/*
 * src/wd_r.cpp -- .Call-Huellen der Entnahmephase (seit 1.6.7; core/slc_wd.h)
 *
 * .draw_horizon (R/withdrawal.R): Laufzeiten ziehen. Die R-Seite prueft die Angaben (withdrawal_horizon) und legt den
 * Hauptstrom an; die Huelle prueft nur Typen und Laengen (interne Fehler) und rechnet auf einer Kopie des Zustands
 * (Rueckgabe list(Ergebnis, Zustand) wie C_sl_sample). withdrawal_cohorts (Monatsraster, Kohorten) und
 * withdrawal_paths (Periodenwerte je Pfad, Inflation als Zahl): die R-Seite prueft, sortiert und setzt die Meldungen
 * aus den Codes. Registrierung in init.cpp. Gegenstuecke: python/src/_ext_slc_wd.cpp, julia/src/slib_wd.jl.
 */
#include <R.h>
#include <Rinternals.h>

#include <stdint.h>

#include "slc_wd.h"

#include <limits.h>
#include <string.h>

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

/* state (NULL nur bei fixed), type, par (4), vals, prob (NULL), n -> list(integer n, Zustand bzw. NULL) */
SEXP C_sl_wd_draw_horizon(SEXP state, SEXP type, SEXP par, SEXP vals, SEXP prob, SEXP n)
{
    sl_rng r;
    sl_ctx cx;
    const int ty = int1_strict(type, "type");
    const double nn = num1(n, "n");
    const double *pp = NULL;
    SEXP out, res;
    int st;
    if (!(nn >= 0 && nn <= 4503599627370496.0) || nn != (double) (int64_t) nn)
        Rf_errorcall(R_NilValue, "interner Fehler: n muss eine ganze Zahl >= 0 sein");
    need_real(par, "par");
    need_real(vals, "vals");
    if (XLENGTH(par) != 4) Rf_errorcall(R_NilValue, "interner Fehler: par braucht 4 Werte");
    if (prob != R_NilValue) {
        need_real(prob, "prob");
        if (XLENGTH(prob) != XLENGTH(vals)) Rf_errorcall(R_NilValue, "interner Fehler: prob passt nicht zu vals");
        pp = REAL(prob);
    }
    if (state != R_NilValue) get_state(state, &r);
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(INTSXP, (R_xlen_t) nn));
    st = sl_wd_draw_horizon(&cx, state == R_NilValue ? NULL : &r, ty, REAL(par), (int64_t) XLENGTH(vals), REAL(vals), pp,
                            (int64_t) nn, INTEGER(out));
    finish(&cx, st, 1);
    if (state == R_NilValue) {
        res = PROTECT(Rf_allocVector(VECSXP, 2));
        SET_VECTOR_ELT(res, 0, out);
        UNPROTECT(2);
        return res;
    }
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* double der Laenge n oder NULL */
static const double *opt_real(SEXP x, R_xlen_t n, const char *what)
{
    if (x == R_NilValue) return NULL;
    if (TYPEOF(x) != REALSXP || XLENGTH(x) != n) bad(what);
    return REAL(x);
}

static SEXP int_vec(const int64_t *v, int64_t m)
{
    SEXP out = Rf_allocVector(INTSXP, (R_xlen_t) m);
    for (int64_t i = 0; i < m; i++) INTEGER(out)[i] = (int) v[i];
    return out;
}

static SEXP real_kopf(const double *v, int64_t m)
{
    SEXP out = Rf_allocVector(REALSXP, (R_xlen_t) m);
    if (m) memcpy(REAL(out), v, (size_t) m * sizeof(double));
    return out;
}

/* Monatsraster von withdrawal_cohorts: day, price (double n), infl_mode, infl (double n oder NULL), infl_zahl, cape,
 * brate (double n oder NULL) -> list(ends, mret, minf, mcape, mbrate, code, bad, jahresdaten) */
SEXP C_sl_wd_monthly(SEXP day, SEXP price, SEXP infl_mode, SEXP infl, SEXP infl_zahl, SEXP cape, SEXP brate)
{
    sl_ctx cx;
    R_xlen_t n;
    int64_t ne = 0, bd = 0, *ends;
    double *mret, *minf, *mc, *mb;
    const double *pi, *pc, *pb;
    int code = 0, jd = 0, st;
    const int im = int1_strict(infl_mode, "wd_monthly: infl_mode");
    SEXP out;
    need_real(day, "wd_monthly: day");
    n = XLENGTH(day);
    need_real(price, "wd_monthly: price");
    if (XLENGTH(price) != n || n > INT_MAX) bad("wd_monthly: price");
    pi = opt_real(infl, n, "wd_monthly: infl");
    pc = opt_real(cape, n, "wd_monthly: cape");
    pb = opt_real(brate, n, "wd_monthly: brate");
    const size_t nn = (size_t) (n > 0 ? n : 1);
    ends = (int64_t *) R_alloc(nn, sizeof(int64_t));
    mret = (double *) R_alloc(nn, sizeof(double));
    minf = (double *) R_alloc(nn, sizeof(double));
    mc = pc ? (double *) R_alloc(nn, sizeof(double)) : NULL;
    mb = pb ? (double *) R_alloc(nn, sizeof(double)) : NULL;
    ctx_init(&cx);
    st = sl_wd_monthly(&cx, n, REAL(day), REAL(price), im, pi, num1(infl_zahl, "wd_monthly: infl_zahl"), pc, pb, 0, &ne,
                       ends, mret, minf, mc, mb, &code, &bd, &jd, NULL);
    finish(&cx, st, 0);
    const int64_t nr = ne > 0 ? ne - 1 : 0;
    out = PROTECT(Rf_allocVector(VECSXP, 8));
    SET_VECTOR_ELT(out, 0, int_vec(ends, ne));
    SET_VECTOR_ELT(out, 1, real_kopf(mret, code ? 0 : nr));
    SET_VECTOR_ELT(out, 2, real_kopf(minf, code ? 0 : nr));
    if (mc && !code) SET_VECTOR_ELT(out, 3, real_kopf(mc, ne));
    if (mb && !code) SET_VECTOR_ELT(out, 4, real_kopf(mb, ne));
    SET_VECTOR_ELT(out, 5, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 6, Rf_ScalarInteger((int) bd));
    SET_VECTOR_ELT(out, 7, Rf_ScalarLogical(jd));
    UNPROTECT(1);
    return out;
}

/* Kohorten: mret, minf (nm), mcape, mbrate (nm + 1 oder NULL), len_m, mpp, step12, wrap
 * -> list(starts, R, I, C, B) mit Matrizen (len_m / mpp) x ns */
SEXP C_sl_wd_cohorts(SEXP mret, SEXP minf, SEXP mcape, SEXP mbrate, SEXP len_m, SEXP mpp, SEXP step12, SEXP wrap)
{
    sl_ctx cx;
    R_xlen_t nm;
    int64_t ns = 0, *starts;
    const double *pc, *pb;
    int st, i;
    const int lm = int1_strict(len_m, "wd_cohorts: len_m"), mp = int1_strict(mpp, "wd_cohorts: mpp");
    const int s12 = lgl1(step12, "wd_cohorts: step12"), wr = lgl1(wrap, "wd_cohorts: wrap");
    SEXP out, M[4];
    need_real(mret, "wd_cohorts: mret");
    nm = XLENGTH(mret);
    need_real(minf, "wd_cohorts: minf");
    if (XLENGTH(minf) != nm || lm < 1 || mp < 1 || lm % mp) bad("wd_cohorts: Laengen");
    pc = opt_real(mcape, nm + 1, "wd_cohorts: mcape");
    pb = opt_real(mbrate, nm + 1, "wd_cohorts: mbrate");
    starts = (int64_t *) R_alloc((size_t) (nm > 0 ? nm : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_wd_cohorts(&cx, nm, REAL(mret), REAL(minf), pc, pb, lm, mp, s12, wr, &ns, starts, NULL, NULL, NULL, NULL);
    finish(&cx, st, 0);
    const int np = lm / mp;
    out = PROTECT(Rf_allocVector(VECSXP, 5));
    SET_VECTOR_ELT(out, 0, int_vec(starts, ns));
    for (i = 0; i < 4; i++) {
        M[i] = R_NilValue;
        if ((i == 2 && !pc) || (i == 3 && !pb)) continue;
        M[i] = Rf_allocMatrix(REALSXP, np, (int) ns);
        SET_VECTOR_ELT(out, i + 1, M[i]);
    }
    ctx_init(&cx);
    st = sl_wd_cohorts(&cx, nm, REAL(mret), REAL(minf), pc, pb, lm, mp, s12, wr, &ns, starts, REAL(M[0]), REAL(M[1]),
                       pc ? REAL(M[2]) : NULL, pb ? REAL(M[3]) : NULL);
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Periodenwerte eines Pfads: day (double n oder NULL), ends (integer), mode, v (double n) -> list(out, bad) */
SEXP C_sl_wd_path_periods(SEXP day, SEXP ends, SEXP mode, SEXP v)
{
    sl_ctx cx;
    R_xlen_t n, ne, k;
    int64_t *e;
    int b = 0, st;
    const int md = int1_strict(mode, "wd_path_periods: mode");
    SEXP out, r;
    need_real(v, "wd_path_periods: v");
    n = XLENGTH(v);
    const double *pd = opt_real(day, n, "wd_path_periods: day");
    if (TYPEOF(ends) != INTSXP) bad("wd_path_periods: ends");
    ne = XLENGTH(ends);
    e = (int64_t *) R_alloc((size_t) (ne > 0 ? ne : 1), sizeof(int64_t));
    for (k = 0; k < ne; k++) e[k] = INTEGER(ends)[k];
    r = PROTECT(Rf_allocVector(REALSXP, ne > 1 ? ne - 1 : 0));
    ctx_init(&cx);
    st = sl_wd_path_periods(&cx, n, pd, ne, e, md, REAL(v), REAL(r), &b);
    finish(&cx, st, 1);
    out = PROTECT(Rf_allocVector(VECSXP, 2));
    SET_VECTOR_ELT(out, 0, r);
    SET_VECTOR_ELT(out, 1, Rf_ScalarLogical(b));
    UNPROTECT(2);
    return out;
}

/* Inflation als Zahl je Periode: day_ends (double), infl -> double (Laenge ne - 1) */
SEXP C_sl_wd_infl_const(SEXP day_ends, SEXP infl)
{
    sl_ctx cx;
    R_xlen_t ne;
    int st;
    SEXP out;
    need_real(day_ends, "wd_infl_const: day_ends");
    ne = XLENGTH(day_ends);
    out = PROTECT(Rf_allocVector(REALSXP, ne > 1 ? ne - 1 : 0));
    ctx_init(&cx);
    st = sl_wd_infl_const(&cx, ne, REAL(day_ends), num1(infl, "wd_infl_const: infl"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
