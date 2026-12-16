/* r/src/b_gnu.cpp -- .Call-Hüllen des Bereichs GNU (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_gnu_research.h"

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_gnu_research.h), je Rechenart bzw. Unterform
// eine .Call-Huelle mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite
// in R/pz_sim.R, R/ent_sensitivity.R, R/gnu_indicators.R, R/ind_indicators.R, R/ind_signals.R und R/gnu_slc_stats.R)
// ---------------------------------------------------------------------------

// Schiefe und Kurtosis (op 38): x, na_rm 0/1, excess 0/1, regel 0/1 (Rauschschwelle) -> out 4 (Schiefe, Kurtosis, je
// Merker NA)
extern "C" SEXP C_gnu_moments(SEXP s_x, SEXP s_na_rm, SEXP s_excess, SEXP s_regel, SEXP s_nout) {
  return sl::rv_call("gnu_moments", 38, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {sl::as_double(s_na_rm), sl::as_double(s_excess), sl::as_double(s_regel)};
    return simlev::rv_op_38(nx, x, 3, par, nout, out, nullptr);
  });
}

// (1 + a)^b - 1 (op 39 Form 1): x = (a, b) mit na bzw. nb Werten, extra ohne Wirkung -> out max(na, nb) (0, wenn eines
// leer ist)
extern "C" SEXP C_gnu_pow1m(SEXP s_x, SEXP s_na, SEXP s_nb, SEXP s_extra, SEXP s_nout) {
  return sl::rv_call("gnu_pow1m", 39, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {1, sl::as_double(s_na), sl::as_double(s_nb), sl::as_double(s_extra)};
    return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
  });
}

// a^(1 / b) - 1 (op 39 Form 2): x = (a, b) mit na bzw. nb Werten, extra ohne Wirkung -> out max(na, nb)
extern "C" SEXP C_gnu_cagr_q(SEXP s_x, SEXP s_na, SEXP s_nb, SEXP s_extra, SEXP s_nout) {
  return sl::rv_call("gnu_cagr_q", 39, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {2, sl::as_double(s_na), sl::as_double(s_nb), sl::as_double(s_extra)};
    return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
  });
}

// log(1 - a^2) (op 39 Form 3): x = a mit na Werten, nb = 0, extra ohne Wirkung -> out na + 1 (zuletzt die Zahl der NaN)
extern "C" SEXP C_gnu_log1mr2(SEXP s_x, SEXP s_na, SEXP s_nb, SEXP s_extra, SEXP s_nout) {
  return sl::rv_call("gnu_log1mr2", 39, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {3, sl::as_double(s_na), sl::as_double(s_nb), sl::as_double(s_extra)};
    return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
  });
}

// prod(1 + a) - 1 (op 39 Form 4): x = a mit na Werten, nb = 0, extra ohne Wirkung -> out 1
extern "C" SEXP C_gnu_geo_ret(SEXP s_x, SEXP s_na, SEXP s_nb, SEXP s_extra, SEXP s_nout) {
  return sl::rv_call("gnu_geo_ret", 39, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {4, sl::as_double(s_na), sl::as_double(s_nb), sl::as_double(s_extra)};
    return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
  });
}

// prod(1 + a)^(1 / yrs) - 1 (op 39 Form 5): x = a mit na Werten, nb = 0 -> out 1
extern "C" SEXP C_gnu_geo_ann(SEXP s_x, SEXP s_na, SEXP s_nb, SEXP s_yrs, SEXP s_nout) {
  return sl::rv_call("gnu_geo_ann", 39, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {5, sl::as_double(s_na), sl::as_double(s_nb), sl::as_double(s_yrs)};
    return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
  });
}

// Vergleich |a - b| <= tol max(1, |a|, |b|) (op 39 Form 6): x = (a, b) mit na bzw. nb Werten -> out max(na, nb) (1, 0,
// NA)
extern "C" SEXP C_gnu_near_eq(SEXP s_x, SEXP s_na, SEXP s_nb, SEXP s_tol, SEXP s_nout) {
  return sl::rv_call("gnu_near_eq", 39, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {6, sl::as_double(s_na), sl::as_double(s_nb), sl::as_double(s_tol)};
    return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
  });
}

// Hinweise der Handelstage (op 62 Art 1): vektor 0 (x Tagesnummern, k) bzw. 1 (c4, w) -> out 3
extern "C" SEXP C_gnu_werktage(SEXP s_x, SEXP s_vektor, SEXP s_k, SEXP s_c4, SEXP s_w, SEXP s_nout) {
  return sl::rv_call("gnu_werktage", 62, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[5] = {1, sl::as_double(s_vektor), sl::as_double(s_k), sl::as_double(s_c4), sl::as_double(s_w)};
    return simlev::rv_tsp_1(nx, x, 5, par, nout, out);
  });
}

// rank(v, na.last = "keep") je Spalte (op 63 Art 9): x n x m -> out n m
extern "C" SEXP C_gnu_rank_cols(SEXP s_x, SEXP s_n, SEXP s_m, SEXP s_nout) {
  return sl::rv_call("gnu_rank_cols", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {9, sl::as_double(s_n), sl::as_double(s_m)};
    return simlev::rv_bcsc_9(nx, x, 3, par, nout, out);
  });
}

// r + t(r) - diag(diag(r)) (op 63 Art 10): x k x k -> out 1 + k k (zuerst der Merker zu diag bei k = 1)
extern "C" SEXP C_gnu_cor_sym(SEXP s_x, SEXP s_k, SEXP s_nout) {
  return sl::rv_call("gnu_cor_sym", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {10, sl::as_double(s_k)};
    return simlev::rv_bcsc_10(nx, x, 2, par, nout, out);
  });
}

// Wochenendtage (Sa, So) zu Tagesnummern x, nur mit einem Sonntag (op 65 Art 1) -> out nx (0/1)
extern "C" SEXP C_gnu_weekend(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("gnu_weekend", 65, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {1};
    return simlev::rv_svix_1(nx, x, 1, par, nout, out);
  });
}

#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#include <inttypes.h>
#include <stdio.h>
#include <string.h>

#include "slc_gkx_ctx.h"
#include "slc_gnu_rbase.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */

/* ── weitere Hilfen ── */

/* ── Zustand ── */

/* ── Ziehungen ── */


/* ── Verteilungen (elementweise; Parameter skalar) ── */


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
    st = sl_r_cov(&cx, n, ncx, (int64_t) XLENGTH(x), REAL(x), ncy, Rf_isNull(y) ? 0 : (int64_t) XLENGTH(y),
                  Rf_isNull(y) ? NULL : REAL(y), method, kendall != 0, cor != 0, (int64_t) XLENGTH(ans), REAL(ans),
                  &sd0);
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
