/* r/src/b_gnu.cpp -- .Call-Hüllen des Bereichs GNU (Registrierung in init.cpp). */

#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#include <inttypes.h>
#include <stdio.h>
#include <string.h>

#include "slc.h"
#include "slc_gnu_rbase.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */

/* ── weitere Hilfen ── */

/* ── Zustand ── */

/* ── Ziehungen ── */

typedef int (*draw2_fn)(sl_ctx *, sl_rng *, int64_t, double, double, double *);
typedef int (*draw1_fn)(sl_ctx *, sl_rng *, int64_t, double, double *);

/* ── Verteilungen (elementweise; Parameter skalar) ── */

typedef int (*unary_fn)(sl_ctx *, int64_t, const double *, double *);

}  /* extern "C" */

#include <float.h>

#include "slc_gnu_rbase2.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

/* Fehlertext als Rueckgabe (die R-Seite meldet ihn mit dem Aufruf von R's Funktion) */
static SEXP err_text(const char *msg, int nprot)
{
    SEXP s;
    if (nprot) UNPROTECT(nprot);
    PROTECT(s = Rf_mkString(msg));
    UNPROTECT(1);
    return s;
}

/* ── cov/cor/var (stats/src/cov.c, corcov) ──────────────────────────────────
 * Rueckgabe list(ans, sd0) oder Fehlertext; ans wie corcov (Matrix mit Namen bzw. Vektor). */
SEXP C_sl_r_corcov(SEXP x, SEXP y, SEXP na_method, SEXP skendall, SEXP scor)
{
    SEXP ans, ind, out;
    int ansmat, kendall, cor = Rf_asLogical(scor), method, n, ncx, ncy, nprotect = 1, sd0 = 0, st;
    int empty_err;
    sl_ctx cx;
    static const char *var_factor =
        "Calling var(x) on a factor x is defunct.\n  Use something like 'all(duplicated(x)[-1L])' to test for a constant vector.";

    if (Rf_isNull(x)) return err_text("'x' is NULL", 0);
    if (Rf_isFactor(x)) return err_text(var_factor, 0);
    x = PROTECT(Rf_coerceVector(x, REALSXP));
    if ((ansmat = Rf_isMatrix(x))) {
        n = Rf_nrows(x);
        ncx = Rf_ncols(x);
    } else {
        n = Rf_length(x);
        ncx = 1;
    }
    if (Rf_isNull(y)) {
        ncy = ncx;
    } else {
        if (Rf_isFactor(y)) return err_text(var_factor, nprotect);
        y = PROTECT(Rf_coerceVector(y, REALSXP));
        nprotect++;
        if (Rf_isMatrix(y)) {
            if (Rf_nrows(y) != n) return err_text("incompatible dimensions", nprotect);
            ncy = Rf_ncols(y);
            ansmat = 1;
        } else {
            if (Rf_length(y) != n) return err_text("incompatible dimensions", nprotect);
            ncy = 1;
        }
    }
    method = Rf_asInteger(na_method);
    kendall = Rf_asLogical(skendall);
    empty_err = 1;
    switch (method) {
    case 1: case 3: break;
    case 2: if (!LENGTH(x)) return err_text("no complete element pairs", nprotect); break;
    case 4: case 5: empty_err = 0; break;
    default: return err_text("invalid 'use' (computational method)", nprotect);
    }
    if (empty_err && !LENGTH(x)) return err_text("'x' is empty", nprotect);
    if (ansmat) PROTECT(ans = Rf_allocMatrix(REALSXP, ncx, ncy));
    else PROTECT(ans = Rf_allocVector(REALSXP, (R_xlen_t) ncx * ncy));
    nprotect++;
    ctx_init(&cx);
    st = sl_r_cov(&cx, n, ncx, REAL(x), ncy, Rf_isNull(y) ? NULL : REAL(y), method, kendall != 0, cor != 0,
                  REAL(ans), &sd0);
    if (st == SL_ENOMEM) { UNPROTECT(nprotect); Rf_errorcall(R_NilValue, "cov: kein Speicher"); }
    if (st != SL_OK) {
        /* Fehlertexte des Kerns wie R ("missing observations in cov/cor", "no complete element pairs") */
        char msg[SL_MSG_LEN];
        memcpy(msg, cx.msg, SL_MSG_LEN);
        return err_text(msg, nprotect);
    }
    if (ansmat) {   /* Namen wie corcov */
        if (Rf_isNull(y)) {
            SEXP dn = Rf_getAttrib(x, R_DimNamesSymbol);
            if (!Rf_isNull(dn) && !Rf_isNull(VECTOR_ELT(dn, 1))) {
                PROTECT(ind = Rf_allocVector(VECSXP, 2));
                SET_VECTOR_ELT(ind, 0, Rf_duplicate(VECTOR_ELT(dn, 1)));
                SET_VECTOR_ELT(ind, 1, Rf_duplicate(VECTOR_ELT(dn, 1)));
                Rf_setAttrib(ans, R_DimNamesSymbol, ind);
                UNPROTECT(1);
            }
        } else {
            SEXP dx = Rf_getAttrib(x, R_DimNamesSymbol), dy = Rf_getAttrib(y, R_DimNamesSymbol);
            if ((Rf_length(dx) >= 2 && !Rf_isNull(VECTOR_ELT(dx, 1))) ||
                (Rf_length(dy) >= 2 && !Rf_isNull(VECTOR_ELT(dy, 1)))) {
                PROTECT(ind = Rf_allocVector(VECSXP, 2));
                if (Rf_length(dx) >= 2 && !Rf_isNull(VECTOR_ELT(dx, 1)))
                    SET_VECTOR_ELT(ind, 0, Rf_duplicate(VECTOR_ELT(dx, 1)));
                if (Rf_length(dy) >= 2 && !Rf_isNull(VECTOR_ELT(dy, 1)))
                    SET_VECTOR_ELT(ind, 1, Rf_duplicate(VECTOR_ELT(dy, 1)));
                Rf_setAttrib(ans, R_DimNamesSymbol, ind);
                UNPROTECT(1);
            }
        }
    }
    PROTECT(out = Rf_allocVector(VECSXP, 2));
    SET_VECTOR_ELT(out, 0, ans);
    SET_VECTOR_ELT(out, 1, Rf_ScalarLogical(sd0 != 0));
    UNPROTECT(nprotect + 1);
    return out;
}

}   /* extern "C" */
