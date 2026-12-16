/* r/src/b_sze.cpp -- .Call-Hüllen des Bereichs SZE (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_sze_research.h"

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_sze_research.h), je Rechenart eine .Call-Huelle
// mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite in
// R/sze_scenarios.R)
// ---------------------------------------------------------------------------

// Risikokennzahlen von scenario_risk (op 25): x = (r, q) je n, Quantile mit Toleranz, CVaR nach Rockafellar und Uryasev
// -> out 8 (rv_scen_risk)
extern "C" SEXP C_sze_scenario_risk(SEXP s_x, SEXP s_n, SEXP s_alpha, SEXP s_nout) {
  return sl::rv_call("sze_scenario_risk", 25, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {sl::as_double(s_n), sl::as_double(s_alpha)};
    return simlev::rv_op_25(nx, x, 2, par, nout, out, nullptr);
  });
}

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_sze_scen.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

static SEXP liste(int n, const char **nm)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, n)), s = PROTECT(Rf_allocVector(STRSXP, n));
    for (int i = 0; i < n; i++) SET_STRING_ELT(s, i, Rf_mkChar(nm[i]));
    Rf_setAttrib(out, R_NamesSymbol, s);
    UNPROTECT(2);
    return out;
}

/* Matrix (double) mit nr Zeilen; *nc Spalten */
static void need_mat(SEXP X, R_xlen_t nr, R_xlen_t *nc, const char *what)
{
    if (TYPEOF(X) != REALSXP) bad(what);
    SEXP dm = Rf_getAttrib(X, R_DimSymbol);
    if (TYPEOF(dm) != INTSXP || XLENGTH(dm) != 2) bad(what);
    if (nr >= 0 && INTEGER(dm)[0] != nr) bad(what);
    *nc = INTEGER(dm)[1];
}

/* 64-Bit-Größe als int (Abmessung eines R-Objekts): Bereich [0, 2^31 - 1], sonst Meldung */
static int int_n(int64_t v, const char *fn, const char *arg)
{
    if (v < 0 || v > 2147483647)
        Rf_errorcall(R_NilValue, "interner Fehler: %s: %s = %lld außerhalb [0, 2147483647]", fn, arg, (long long) v);
    return (int) v;
}

/* Krisenfenster -> list(ok logical nc, se integer nc x 2, res nc x (4 + k)) */
SEXP C_sl_scen_crisis(SEXP P, SEXP day, SEXP w, SEXP cs, SEXP ce, SEXP rebalance)
{
    static const char *nm[] = {"ok", "se", "res"};
    sl_ctx cx;
    R_xlen_t n, k, nc, i;
    int st;
    need_real(day, "scen_crisis: day"); need_real(w, "scen_crisis: w");
    need_real(cs, "scen_crisis: cs"); need_real(ce, "scen_crisis: ce");
    n = XLENGTH(day);
    need_mat(P, n, &k, "scen_crisis: P");
    nc = XLENGTH(cs);
    if (XLENGTH(w) != k || XLENGTH(ce) != nc) bad("scen_crisis: Laengen");
    SEXP out = PROTECT(liste(3, nm));
    SEXP ok = Rf_allocVector(LGLSXP, nc);
    SET_VECTOR_ELT(out, 0, ok);
    const int nci = int_n(nc, "sl_scen_crisis", "nc");
    SET_VECTOR_ELT(out, 1, Rf_allocMatrix(INTSXP, nci, 2));
    SET_VECTOR_ELT(out, 2, Rf_allocMatrix(REALSXP, nci, int_n(4 + k, "sl_scen_crisis", "4 + k")));
    unsigned char *o = (unsigned char *) R_alloc((size_t) (nc > 0 ? nc : 1), 1);
    ctx_init(&cx);
    st = sl_scen_crisis(&cx, n, k, (int64_t) XLENGTH(P), REAL(P), REAL(day), REAL(w), nc, REAL(cs),
                        (int64_t) XLENGTH(ce), REAL(ce), lgl1(rebalance, "scen_crisis: rebalance"), 0, NULL, o,
                        (int64_t) XLENGTH(VECTOR_ELT(out, 1)), (int32_t *) INTEGER(VECTOR_ELT(out, 1)),
                        (int64_t) XLENGTH(VECTOR_ELT(out, 2)), REAL(VECTOR_ELT(out, 2)));
    finish(&cx, st, 1);
    for (i = 0; i < nc; i++) LOGICAL(ok)[i] = o[i];
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
