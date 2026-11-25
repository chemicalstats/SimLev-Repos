/*
 * src/dep_r.cpp -- .Call-Huellen der Kennzahlen von Abhaengigkeit und Szenarien (seit 1.6.7; core/slc_dep.h,
 * core/slc_scen.h)
 *
 * tail_dependence, .tail_dep_core, .dep_regimes, .dep_reg_cor, dependence_analysis, dependence_validate
 * (R/dependence.R), scenario_crisis, scenario_copula und scenario_entropy_pooling (R/scenarios.R). Die R-Seite prueft die Eingaben, setzt Texte,
 * Namen und Tabellen; die Huellen pruefen nur Typen und Laengen (interne Fehler). Zufall nur in C_sl_dep_boot und
 * C_sl_scen_cop_draw: Rechnung auf einer Kopie des Zustands, Rueckgabe list(Ergebnis, Zustand) wie C_sl_sample.
 * Registrierung in init.cpp. Gegenstuecke:
 * python/src/_ext_slc_dep.cpp, julia/src/slib_dep.jl.
 */
#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_dep.h"
#include "slc_scen.h"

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

static void need_int(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != INTSXP || (n >= 0 && XLENGTH(x) != n)) bad(what);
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

/* Tail-Abhaengigkeit -> list(tab np x 6, m, code); u, v NULL: endliche Paare und Raenge im Kern */
SEXP C_sl_dep_tail(SEXP x, SEXP y, SEXP u, SEXP v, SEXP nf, SEXP p, SEXP regel)
{
    static const char *nm[] = {"tab", "m", "code"};
    sl_ctx cx;
    int64_t m = 0;
    int st, code = 0;
    need_real(x, "dep_tail: x"); need_real(y, "dep_tail: y"); need_real(p, "dep_tail: p");
    const R_xlen_t n = XLENGTH(x);
    if (XLENGTH(y) != n) bad("dep_tail: Laengen");
    if (u != R_NilValue) {
        need_real(u, "dep_tail: u"); need_real(v, "dep_tail: v");
        if (XLENGTH(u) != n || XLENGTH(v) != n) bad("dep_tail: Laengen u, v");
    }
    SEXP out = PROTECT(liste(3, nm));
    SEXP tab = Rf_allocMatrix(REALSXP, (int) XLENGTH(p), 6);
    SET_VECTOR_ELT(out, 0, tab);
    ctx_init(&cx);
    st = sl_dep_tail(&cx, n, REAL(x), REAL(y), u == R_NilValue ? NULL : REAL(u), u == R_NilValue ? NULL : REAL(v),
                     num1(nf, "dep_tail: nf"), XLENGTH(p), REAL(p), int1_strict(regel, "dep_tail: regel"), REAL(tab), &m,
                     &code);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 1, Rf_ScalarReal((double) m));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(code));
    UNPROTECT(1);
    return out;
}

/* innere Regimegrenzen -> double */
SEXP C_sl_dep_regime_breaks(SEXP cv, SEXP k)
{
    sl_ctx cx;
    int nb = 0, st;
    need_real(cv, "dep_regime_breaks: cv");
    const int kk = int1_strict(k, "dep_regime_breaks: k");
    if (kk < 1) bad("dep_regime_breaks: k");
    double *br = (double *) R_alloc((size_t) kk, sizeof(double));
    ctx_init(&cx);
    st = sl_dep_regime_breaks(&cx, XLENGTH(cv), REAL(cv), kk, br, &nb);
    finish(&cx, st, 0);
    SEXP out = PROTECT(Rf_allocVector(REALSXP, nb));
    if (nb) memcpy(REAL(out), br, (size_t) nb * sizeof(double));
    UNPROTECT(1);
    return out;
}

/* Korrelationen je Regime -> Matrix npair x nlev */
SEXP C_sl_dep_regime_cor(SEXP X, SEXP reg, SEXP nlev, SEXP pi, SEXP pj, SEXP rank)
{
    sl_ctx cx;
    R_xlen_t n, d;
    int st;
    if (TYPEOF(X) != REALSXP) bad("dep_regime_cor: X");
    n = Rf_nrows(X);
    need_mat(X, n, &d, "dep_regime_cor: X");
    need_int(reg, n, "dep_regime_cor: reg");
    need_int(pi, -1, "dep_regime_cor: pi");
    need_int(pj, XLENGTH(pi), "dep_regime_cor: pj");
    const int nl = int1_strict(nlev, "dep_regime_cor: nlev");
    if (nl < 0) bad("dep_regime_cor: nlev");
    SEXP out = PROTECT(Rf_allocMatrix(REALSXP, (int) XLENGTH(pi), nl));
    ctx_init(&cx);
    st = sl_dep_regime_cor(&cx, n, d, REAL(X), (const int32_t *) INTEGER(reg), nl, XLENGTH(pi),
                           (const int32_t *) INTEGER(pi), (const int32_t *) INTEGER(pj), lgl1(rank, "dep_regime_cor: rank"),
                           REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Kennzahlen je Paar und Regime -> list(tab (npair nlev) x 10, mean_state, warn) */
SEXP C_sl_dep_cond_stats(SEXP X, SEXP cv, SEXP reg, SEXP nlev, SEXP pi, SEXP pj, SEXP ppy, SEXP tail_q, SEXP regel)
{
    static const char *nm[] = {"tab", "mean_state", "warn"};
    sl_ctx cx;
    R_xlen_t n, d;
    int st;
    if (TYPEOF(X) != REALSXP) bad("dep_cond_stats: X");
    n = Rf_nrows(X);
    need_mat(X, n, &d, "dep_cond_stats: X");
    need_real(cv, "dep_cond_stats: cv");
    if (XLENGTH(cv) != n) bad("dep_cond_stats: cv");
    need_int(reg, n, "dep_cond_stats: reg");
    need_int(pi, -1, "dep_cond_stats: pi");
    need_int(pj, XLENGTH(pi), "dep_cond_stats: pj");
    const int nl = int1_strict(nlev, "dep_cond_stats: nlev");
    if (nl < 0) bad("dep_cond_stats: nlev");
    SEXP out = PROTECT(liste(3, nm));
    SEXP tab = Rf_allocMatrix(REALSXP, (int) (XLENGTH(pi) * nl), 10);
    SET_VECTOR_ELT(out, 0, tab);
    SET_VECTOR_ELT(out, 1, Rf_allocVector(REALSXP, nl));
    SET_VECTOR_ELT(out, 2, Rf_allocVector(INTSXP, XLENGTH(pi) * nl));
    ctx_init(&cx);
    st = sl_dep_cond_stats(&cx, n, d, REAL(X), REAL(cv), (const int32_t *) INTEGER(reg), nl, XLENGTH(pi),
                           (const int32_t *) INTEGER(pi), (const int32_t *) INTEGER(pj), num1(ppy, "dep_cond_stats: ppy"),
                           num1(tail_q, "dep_cond_stats: tail_q"), int1_strict(regel, "dep_cond_stats: regel"), REAL(tab),
                           REAL(VECTOR_ELT(out, 1)), INTEGER(VECTOR_ELT(out, 2)));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Bootstrap der Regimevergleiche -> list(list(ci npair x nlev x 2, dif npair x 8, nfin npair x 2), Zustand); cs Tabelle
 * von sl_dep_cond_stats (Schätzwerte der Differenzen) */
SEXP C_sl_dep_boot(SEXP state, SEXP X, SEXP reg, SEXP nlev, SEXP pi, SEXP pj, SEXP B, SEXP block, SEXP cs, SEXP regel)
{
    static const char *nm[] = {"ci", "dif", "nfin"};
    sl_rng r;
    sl_ctx cx;
    R_xlen_t n, d, ncs;
    int st;
    get_state(state, &r);
    if (TYPEOF(X) != REALSXP) bad("dep_boot: X");
    n = Rf_nrows(X);
    need_mat(X, n, &d, "dep_boot: X");
    need_int(reg, n, "dep_boot: reg");
    need_int(pi, -1, "dep_boot: pi");
    need_int(pj, XLENGTH(pi), "dep_boot: pj");
    const int nl = int1_strict(nlev, "dep_boot: nlev");
    const double bb = num1(B, "dep_boot: B");
    if (nl < 2 || !(bb >= 1) || bb != (double) (int64_t) bb) bad("dep_boot: nlev, B");
    const R_xlen_t np = XLENGTH(pi);
    need_mat(cs, np * nl, &ncs, "dep_boot: cs");
    if (ncs != 10) bad("dep_boot: cs");
    SEXP res = PROTECT(liste(3, nm));
    SEXP ci = Rf_alloc3DArray(REALSXP, (int) np, nl, 2);
    SET_VECTOR_ELT(res, 0, ci);
    SET_VECTOR_ELT(res, 1, Rf_allocMatrix(REALSXP, (int) np, 8));
    SET_VECTOR_ELT(res, 2, Rf_allocMatrix(REALSXP, (int) np, 2));
    int64_t *nf = (int64_t *) R_alloc((size_t) (2 * np), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_dep_boot(&cx, &r, n, d, REAL(X), (const int32_t *) INTEGER(reg), nl, np, (const int32_t *) INTEGER(pi),
                     (const int32_t *) INTEGER(pj), (int64_t) bb, num1(block, "dep_boot: block"), REAL(cs),
                     int1_strict(regel, "dep_boot: regel"), REAL(ci), REAL(VECTOR_ELT(res, 1)), nf);
    finish(&cx, st, 1);
    for (R_xlen_t i = 0; i < 2 * np; i++) REAL(VECTOR_ELT(res, 2))[i] = (double) nf[i];
    SEXP out = pair(res, &r);
    UNPROTECT(1);
    return out;
}

/* Unbedingter Teil von dependence_analysis -> list(ppy, window, C d x d x 3, sd0 3, tail npair x nq x 6,
 * ptab npair x (3 + 2 nq)); window NaN = aus ppy */
SEXP C_sl_dep_basis(SEXP X, SEXP day, SEXP window, SEXP q, SEXP regel)
{
    static const char *nm[] = {"ppy", "window", "C", "sd0", "tail", "ptab"};
    sl_ctx cx;
    R_xlen_t n, d;
    int st;
    if (TYPEOF(X) != REALSXP) bad("dep_basis: X");
    n = Rf_nrows(X);
    need_mat(X, n, &d, "dep_basis: X");
    need_real(day, "dep_basis: day");
    if (XLENGTH(day) != n || d < 2) bad("dep_basis: day");
    need_real(q, "dep_basis: q");
    const R_xlen_t nq = XLENGTH(q), np = d * (d - 1) / 2;
    SEXP out = PROTECT(liste(6, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocVector(REALSXP, 1));
    SET_VECTOR_ELT(out, 1, Rf_allocVector(REALSXP, 1));
    SET_VECTOR_ELT(out, 2, Rf_alloc3DArray(REALSXP, (int) d, (int) d, 3));
    SET_VECTOR_ELT(out, 3, Rf_allocVector(INTSXP, 3));
    SET_VECTOR_ELT(out, 4, Rf_alloc3DArray(REALSXP, (int) np, (int) nq, 6));
    SET_VECTOR_ELT(out, 5, Rf_allocMatrix(REALSXP, (int) np, (int) (3 + 2 * nq)));
    ctx_init(&cx);
    st = sl_dep_basis(&cx, n, d, REAL(X), REAL(day), num1(window, "dep_basis: window"), nq, REAL(q),
                      int1_strict(regel, "dep_basis: regel"), REAL(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 1)),
                      REAL(VECTOR_ELT(out, 2)), INTEGER(VECTOR_ELT(out, 3)), REAL(VECTOR_ELT(out, 4)),
                      REAL(VECTOR_ELT(out, 5)));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Kennzahlen einer Matrix von dependence_validate -> list(out 5 x npair, code, wo, warn) */
SEXP C_sl_dep_pair_stats(SEXP L, SEXP agg, SEXP q, SEXP regel)
{
    static const char *nm[] = {"out", "code", "wo", "warn"};
    sl_ctx cx;
    R_xlen_t n, d;
    int st, code = 0;
    int64_t wo = 0;
    if (TYPEOF(L) != REALSXP) bad("dep_pair_stats: L");
    n = Rf_nrows(L);
    need_mat(L, n, &d, "dep_pair_stats: L");
    if (d < 2) bad("dep_pair_stats: L");
    const double ag = num1(agg, "dep_pair_stats: agg");
    if (!(ag >= 1) || ag != (double) (int64_t) ag) bad("dep_pair_stats: agg");
    const R_xlen_t np = d * (d - 1) / 2;
    SEXP out = PROTECT(liste(4, nm));
    SEXP o = Rf_allocVector(REALSXP, 5 * np);
    SET_VECTOR_ELT(out, 0, o);
    SEXP w = Rf_allocVector(INTSXP, np);
    SET_VECTOR_ELT(out, 3, w);
    ctx_init(&cx);
    st = sl_dep_pair_stats(&cx, n, d, REAL(L), (int64_t) ag, num1(q, "dep_pair_stats: q"),
                           int1_strict(regel, "dep_pair_stats: regel"), REAL(o), &code, &wo, INTEGER(w));
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger((int) wo));
    UNPROTECT(1);
    return out;
}

/* Auswahl der Pfade -> integer (1-basiert) */
SEXP C_sl_dep_path_pick(SEXP npath, SEXP max_paths, SEXP regel)
{
    sl_ctx cx;
    int64_t m = 0;
    int st;
    const double np = num1(npath, "dep_path_pick: npath");
    if (!(np >= 0) || np > 2147483647.0) bad("dep_path_pick: npath");
    ctx_init(&cx);
    st = sl_dep_path_pick(&cx, (int64_t) np, num1(max_paths, "dep_path_pick: max_paths"),
                          int1_strict(regel, "dep_path_pick: regel"), NULL, &m);
    finish(&cx, st, 0);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, m));
    st = sl_dep_path_pick(&cx, (int64_t) np, num1(max_paths, "dep_path_pick: max_paths"),
                          int1_strict(regel, "dep_path_pick: regel"), (int32_t *) INTEGER(out), &m);
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Auswertung ueber die Pfade -> Matrix nm x 4 */
SEXP C_sl_dep_paths_sum(SEXP P, SEXP h)
{
    sl_ctx cx;
    R_xlen_t nm, np;
    int st;
    need_real(h, "dep_paths_sum: h");
    nm = XLENGTH(h);
    need_mat(P, nm, &np, "dep_paths_sum: P");
    SEXP out = PROTECT(Rf_allocMatrix(REALSXP, (int) nm, 4));
    ctx_init(&cx);
    st = sl_dep_paths_sum(&cx, nm, np, REAL(P), REAL(h), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* DCC ab den standardisierten Residuen -> list(Qbar, a, b, nll, R, code, flat, ij) */
SEXP C_sl_dep_dcc(SEXP Z, SEXP regel)
{
    static const char *nm[] = {"Qbar", "a", "b", "nll", "R", "code", "flat", "ij", "test"};
    sl_ctx cx;
    R_xlen_t n, k;
    int st, code = 0;
    double a = 0, b = 0, nll = 0;
    if (TYPEOF(Z) != REALSXP) bad("dep_dcc: Z");
    n = Rf_nrows(Z);
    need_mat(Z, n, &k, "dep_dcc: Z");
    if (k < 2) bad("dep_dcc: Z");
    SEXP out = PROTECT(liste(9, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocMatrix(REALSXP, (int) k, (int) k));
    SET_VECTOR_ELT(out, 4, Rf_allocMatrix(REALSXP, (int) n, (int) (k * (k - 1) / 2)));
    SEXP fl = Rf_allocVector(LGLSXP, k);
    SET_VECTOR_ELT(out, 6, fl);
    SEXP ij = Rf_allocVector(INTSXP, 2);
    SET_VECTOR_ELT(out, 7, ij);
    INTEGER(ij)[0] = INTEGER(ij)[1] = 0;
    SEXP te = Rf_allocVector(REALSXP, 3);
    SET_VECTOR_ELT(out, 8, te);
    unsigned char *f = (unsigned char *) R_alloc((size_t) k, 1);
    ctx_init(&cx);
    st = sl_dep_dcc(&cx, n, k, REAL(Z), int1_strict(regel, "dep_dcc: regel"), REAL(VECTOR_ELT(out, 0)), &a, &b, &nll,
                    REAL(VECTOR_ELT(out, 4)), &code, f, (int32_t *) INTEGER(ij), REAL(te));
    finish(&cx, st, 1);
    for (R_xlen_t j = 0; j < k; j++) LOGICAL(fl)[j] = code == 1 ? f[j] : 0;
    SET_VECTOR_ELT(out, 1, Rf_ScalarReal(a));
    SET_VECTOR_ELT(out, 2, Rf_ScalarReal(b));
    SET_VECTOR_ELT(out, 3, Rf_ScalarReal(nll));
    SET_VECTOR_ELT(out, 5, Rf_ScalarInteger(code));
    UNPROTECT(1);
    return out;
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
    SET_VECTOR_ELT(out, 1, Rf_allocMatrix(INTSXP, (int) nc, 2));
    SET_VECTOR_ELT(out, 2, Rf_allocMatrix(REALSXP, (int) nc, (int) (4 + k)));
    unsigned char *o = (unsigned char *) R_alloc((size_t) (nc > 0 ? nc : 1), 1);
    ctx_init(&cx);
    st = sl_scen_crisis(&cx, n, k, REAL(P), REAL(day), REAL(w), nc, REAL(cs), REAL(ce), lgl1(rebalance, "scen_crisis: rebalance"),
                        NULL, o, (int32_t *) INTEGER(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 2)));
    finish(&cx, st, 1);
    for (i = 0; i < nc; i++) LOGICAL(ok)[i] = o[i];
    UNPROTECT(1);
    return out;
}

/* Anpassung des elliptischen Wegs von scenario_copula -> list(R k x k, nu, korr, rand, sdk, flat) */
SEXP C_sl_scen_cop_fit(SEXP X, SEXP fam, SEXP nthreads)
{
    static const char *nm[] = {"R", "nu", "korr", "rand", "sdk", "flat"};
    sl_ctx cx;
    R_xlen_t T, k, j;
    double nu;
    int st, korr, rnd, sdk;
    if (TYPEOF(X) != REALSXP) bad("scen_cop_fit: X");
    T = Rf_nrows(X);
    need_mat(X, T, &k, "scen_cop_fit: X");
    SEXP out = PROTECT(liste(6, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocMatrix(REALSXP, (int) k, (int) k));
    SET_VECTOR_ELT(out, 5, Rf_allocVector(LGLSXP, k));
    unsigned char *fl = (unsigned char *) R_alloc((size_t) (k > 0 ? k : 1), 1);
    ctx_init(&cx);
    st = sl_scen_cop_fit(&cx, T, (int) k, REAL(X), int1_strict(fam, "scen_cop_fit: fam"),
                         int1_strict(nthreads, "scen_cop_fit: nthreads"), REAL(VECTOR_ELT(out, 0)), &nu, &korr, &rnd,
                         &sdk, fl);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 1, Rf_ScalarReal(nu));
    SET_VECTOR_ELT(out, 2, Rf_ScalarLogical(korr));
    SET_VECTOR_ELT(out, 3, Rf_ScalarInteger(rnd));
    SET_VECTOR_ELT(out, 4, Rf_ScalarLogical(sdk));
    for (j = 0; j < k; j++) LOGICAL(VECTOR_ELT(out, 5))[j] = fl[j];
    UNPROTECT(1);
    return out;
}

/* Ziehung des elliptischen Wegs -> list(list(Z n x k, hits, drawn), Zustand) */
SEXP C_sl_scen_cop_draw(SEXP state, SEXP n, SEXP R, SEXP nu, SEXP st1, SEXP lo, SEXP hi, SEXP nthreads)
{
    sl_rng r;
    sl_ctx cx;
    R_xlen_t k;
    int64_t hits = 0;
    double drawn = 0;
    int st;
    get_state(state, &r);
    const double nn = num1(n, "scen_cop_draw: n");
    if (!(nn >= 1) || nn != (double) (int64_t) nn || nn > (double) INT32_MAX) bad("scen_cop_draw: n");
    if (TYPEOF(R) != REALSXP) bad("scen_cop_draw: R");
    k = Rf_nrows(R);
    R_xlen_t k2;
    need_mat(R, k, &k2, "scen_cop_draw: R");
    if (k2 != k) bad("scen_cop_draw: R");
    need_int(st1, -1, "scen_cop_draw: st");
    need_real(lo, "scen_cop_draw: lo"); need_real(hi, "scen_cop_draw: hi");
    const R_xlen_t ns = XLENGTH(st1);
    if (XLENGTH(lo) != ns || XLENGTH(hi) != ns || ns > k) bad("scen_cop_draw: Baender");
    SEXP res = PROTECT(Rf_allocVector(VECSXP, 3));
    SEXP Z = Rf_allocMatrix(REALSXP, (int) nn, (int) k);
    SET_VECTOR_ELT(res, 0, Z);
    ctx_init(&cx);
    st = sl_scen_cop_draw(&cx, &r, (int64_t) nn, (int) k, REAL(R), num1(nu, "scen_cop_draw: nu"), (int) ns,
                          (const int32_t *) INTEGER(st1), REAL(lo), REAL(hi), int1_strict(nthreads, "scen_cop_draw: nthreads"),
                          REAL(Z), &hits, &drawn);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(res, 1, Rf_ScalarReal((double) hits));
    SET_VECTOR_ELT(res, 2, Rf_ScalarReal(drawn));
    SEXP out = pair(res, &r);
    UNPROTECT(1);
    return out;
}

/* Raender und Zusammenfassung -> list(Y n x k, summ k x 4, C k x k, sd0) */
SEXP C_sl_scen_cop_margins(SEXP X, SEXP Z, SEXP art, SEXP nu, SEXP nthreads)
{
    static const char *nm[] = {"Y", "summ", "C", "sd0"};
    sl_ctx cx;
    R_xlen_t T, k, n, kz;
    int st, sd0;
    if (TYPEOF(X) != REALSXP || TYPEOF(Z) != REALSXP) bad("scen_cop_margins: X, Z");
    T = Rf_nrows(X); n = Rf_nrows(Z);
    need_mat(X, T, &k, "scen_cop_margins: X");
    need_mat(Z, n, &kz, "scen_cop_margins: Z");
    if (kz != k) bad("scen_cop_margins: Spalten");
    SEXP out = PROTECT(liste(4, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocMatrix(REALSXP, (int) n, (int) k));
    SET_VECTOR_ELT(out, 1, Rf_allocMatrix(REALSXP, (int) k, 4));
    SET_VECTOR_ELT(out, 2, Rf_allocMatrix(REALSXP, (int) k, (int) k));
    ctx_init(&cx);
    st = sl_scen_cop_margins(&cx, T, (int) k, REAL(X), n, REAL(Z), int1_strict(art, "scen_cop_margins: art"),
                             num1(nu, "scen_cop_margins: nu"), int1_strict(nthreads, "scen_cop_margins: nthreads"),
                             REAL(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 2)), &sd0);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 3, Rf_ScalarLogical(sd0));
    UNPROTECT(1);
    return out;
}

/* Entropy Pooling, Vorbereitung -> list(p, m0, sdc, flat); X T x K, prior NULL oder T Werte, own K (integer 0/1),
 * ctr K */
SEXP C_sl_scen_ep_prep(SEXP X, SEXP prior, SEXP own, SEXP ctr)
{
    static const char *nm[] = {"p", "m0", "sdc", "flat"};
    sl_ctx cx;
    R_xlen_t T, K;
    int st;
    if (TYPEOF(X) != REALSXP) bad("scen_ep_prep: X");
    T = Rf_nrows(X);
    need_mat(X, T, &K, "scen_ep_prep: X");
    if (prior != R_NilValue) { need_real(prior, "scen_ep_prep: prior"); if (XLENGTH(prior) != T) bad("scen_ep_prep: prior"); }
    need_int(own, K, "scen_ep_prep: own");
    need_real(ctr, "scen_ep_prep: ctr");
    if (XLENGTH(ctr) != K) bad("scen_ep_prep: ctr");
    unsigned char *ow = (unsigned char *) R_alloc((size_t) (K > 0 ? K : 1), 1), *fl = (unsigned char *) R_alloc((size_t) (K > 0 ? K : 1), 1);
    for (R_xlen_t j = 0; j < K; j++) ow[j] = INTEGER(own)[j] != 0;
    SEXP out = PROTECT(liste(4, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocVector(REALSXP, T));
    SET_VECTOR_ELT(out, 1, Rf_allocVector(REALSXP, K));
    SET_VECTOR_ELT(out, 2, Rf_allocVector(REALSXP, K));
    SET_VECTOR_ELT(out, 3, Rf_allocVector(LGLSXP, K));
    ctx_init(&cx);
    st = sl_scen_ep_prep(&cx, T, (int) K, REAL(X), prior == R_NilValue ? NULL : REAL(prior), ow, REAL(ctr),
                         REAL(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 2)), fl);
    finish(&cx, st, 1);
    for (R_xlen_t j = 0; j < K; j++) LOGICAL(VECTOR_ELT(out, 3))[j] = fl[j];
    UNPROTECT(1);
    return out;
}

/* Entropy Pooling, Annahmen und Lösung -> list(q, l, viol, vmax, effn, code, conv); X T x K, F T x nf; art, j1, j2, sg
 * integer m; c1, c2, val, s1, s2 double m; p T; regel (0 bis zur Korrekturstufe) */
SEXP C_sl_scen_ep_solve(SEXP X, SEXP F, SEXP art, SEXP j1, SEXP j2, SEXP c1, SEXP c2, SEXP val, SEXP s1, SEXP s2,
                        SEXP sg, SEXP p, SEXP regel)
{
    static const char *nm[] = {"q", "l", "viol", "vmax", "effn", "code", "conv"};
    sl_ctx cx;
    R_xlen_t T, K, nf, m;
    int st, code = 0, conv = 0;
    double vmax = 0.0, effn = 0.0;
    if (TYPEOF(X) != REALSXP || TYPEOF(F) != REALSXP) bad("scen_ep_solve: X, F");
    T = Rf_nrows(X);
    need_mat(X, T, &K, "scen_ep_solve: X");
    need_mat(F, T, &nf, "scen_ep_solve: F");
    m = XLENGTH(art);
    need_int(art, m, "scen_ep_solve: art"); need_int(j1, m, "scen_ep_solve: j1"); need_int(j2, m, "scen_ep_solve: j2");
    need_int(sg, m, "scen_ep_solve: sg");
    need_real(c1, "scen_ep_solve: c1"); need_real(c2, "scen_ep_solve: c2"); need_real(val, "scen_ep_solve: val");
    need_real(s1, "scen_ep_solve: s1"); need_real(s2, "scen_ep_solve: s2"); need_real(p, "scen_ep_solve: p");
    if (XLENGTH(c1) != m || XLENGTH(c2) != m || XLENGTH(val) != m || XLENGTH(s1) != m || XLENGTH(s2) != m ||
        XLENGTH(p) != T || m > 46340)
        bad("scen_ep_solve: Laengen");
    SEXP out = PROTECT(liste(7, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocVector(REALSXP, T));
    SET_VECTOR_ELT(out, 1, Rf_allocVector(REALSXP, m));
    SET_VECTOR_ELT(out, 2, Rf_allocVector(REALSXP, m));
    ctx_init(&cx);
    st = sl_scen_ep_solve(&cx, T, (int) K, REAL(X), (int) nf, REAL(F), (int) m, INTEGER(art), INTEGER(j1), INTEGER(j2),
                          REAL(c1), REAL(c2), REAL(val), REAL(s1), REAL(s2), INTEGER(sg), REAL(p),
                          int1_strict(regel, "scen_ep_solve: regel"), REAL(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 1)),
                          REAL(VECTOR_ELT(out, 2)), &vmax, &effn, &code, &conv);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 3, Rf_ScalarReal(vmax));
    SET_VECTOR_ELT(out, 4, Rf_ScalarReal(effn));
    SET_VECTOR_ELT(out, 5, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 6, Rf_ScalarInteger(conv));
    UNPROTECT(1);
    return out;
}

/* Entropy Pooling, Zusammenfassung -> list(summ K x 4, R ka x ka, cw); X T x K, ka, p, q */
SEXP C_sl_scen_wstats(SEXP X, SEXP ka, SEXP p, SEXP q)
{
    static const char *nm[] = {"summ", "R", "cw"};
    sl_ctx cx;
    R_xlen_t T, K;
    int st, cw = 0, k1;
    if (TYPEOF(X) != REALSXP) bad("scen_wstats: X");
    T = Rf_nrows(X);
    need_mat(X, T, &K, "scen_wstats: X");
    k1 = int1_strict(ka, "scen_wstats: ka");
    need_real(p, "scen_wstats: p"); need_real(q, "scen_wstats: q");
    if (XLENGTH(p) != T || XLENGTH(q) != T || k1 < 1 || k1 > K) bad("scen_wstats: Laengen");
    SEXP out = PROTECT(liste(3, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocMatrix(REALSXP, (int) K, 4));
    SET_VECTOR_ELT(out, 1, Rf_allocMatrix(REALSXP, k1, k1));
    ctx_init(&cx);
    st = sl_scen_wstats(&cx, T, (int) K, k1, REAL(X), REAL(p), REAL(q), REAL(VECTOR_ELT(out, 0)),
                        REAL(VECTOR_ELT(out, 1)), &cw);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(cw));
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
