/* r/src/b_por.cpp -- .Call-Hüllen des Bereichs POR (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_por_research.h"
#include <vector>
#include <cstring>

// seit 1.6.4: Laengen wie die Python-Huelle pruefen (bis 1.6.3 las der Kern bei zu kurzen Feldern dahinter)
static void need_len(R_xlen_t got, R_xlen_t want, const char* fn, const char* what) {
  if (got != want) sl::stop("%s: '%s' muss die Laenge %ld haben (hat %ld).", fn, what, (long) want, (long) got);
}

static SEXP proj_box_simplex_r(sl::NumVec v, sl::NumVec lo, sl::NumVec hi) {
  simlev::por_bereich_("proj_box_simplex", "n", (double) v.size(), v.size() <= INT_MAX, "[0, 2147483647]");
  const int n = (int) v.size();
  need_len(lo.size(), n, "proj_box_simplex", "lo");
  need_len(hi.size(), n, "proj_box_simplex", "hi");
  sl::NumVec out = sl::new_num(n);
  simlev::proj_box_simplex(v.begin(), (int64_t) lo.size(), lo.begin(), (int64_t) hi.size(), hi.begin(), n, out.begin());
  return out.sexp;
}

// ---------------------------------------------------------------------------
// .Call-Huellen (registriert in init.cpp; R-Seite in R/por_cores.R und R/pz_por.R)
// ---------------------------------------------------------------------------

extern "C" SEXP C_proj_box_simplex(SEXP s_v, SEXP s_lo, SEXP s_hi) {
  return sl::call([&]() {
    sl::NumVec v = sl::num_vec(s_v);
    sl::NumVec lo = sl::num_vec(s_lo);
    sl::NumVec hi = sl::num_vec(s_hi);
    return proj_box_simplex_r(v, lo, hi);
  });
}

extern "C" SEXP C_qp_box_simplex(SEXP s_Q, SEXP s_cvec, SEXP s_lo, SEXP s_hi, SEXP s_w0, SEXP s_L,
                                 SEXP s_maxit, SEXP s_tol) {
  return sl::call([&]() {
    sl::NumMat Q = sl::num_mat(s_Q);
    sl::NumVec cvec = sl::num_vec(s_cvec);
    sl::NumVec lo = sl::num_vec(s_lo);
    sl::NumVec hi = sl::num_vec(s_hi);
    sl::NumVec w0 = sl::num_vec(s_w0);
    double L = sl::as_double(s_L);
    int maxit = sl::as_int(s_maxit);
    double tol = sl::as_double(s_tol);
    const char* fn = "qp_box_simplex";
    if (Q.nrow() < Q.ncol()) sl::stop("%s: 'Q' braucht mindestens so viele Zeilen wie Spalten.", fn);
    need_len(cvec.size(), Q.ncol(), fn, "cvec"); need_len(lo.size(), Q.ncol(), fn, "lo");
    need_len(hi.size(), Q.ncol(), fn, "hi"); need_len(w0.size(), Q.ncol(), fn, "w0");
    return simlev::qp_box_simplex(Q, cvec, lo, hi, w0, L, maxit, tol);
  });
}

extern "C" SEXP C_min_cvar_core(SEXP s_R, SEXP s_alpha, SEXP s_lo, SEXP s_hi, SEXP s_w0, SEXP s_zeta0,
                                SEXP s_scales, SEXP s_maxit) {
  return sl::call([&]() {
    sl::NumMat R = sl::num_mat(s_R);
    double alpha = sl::as_double(s_alpha);
    sl::NumVec lo = sl::num_vec(s_lo);
    sl::NumVec hi = sl::num_vec(s_hi);
    sl::NumVec w0 = sl::num_vec(s_w0);
    double zeta0 = sl::as_double(s_zeta0);
    sl::NumVec scales = sl::num_vec(s_scales);
    int maxit = sl::as_int(s_maxit);
    const char* fn = "min_cvar_core";
    need_len(lo.size(), R.ncol(), fn, "lo"); need_len(hi.size(), R.ncol(), fn, "hi");
    need_len(w0.size(), R.ncol(), fn, "w0");
    return simlev::min_cvar_core(R, alpha, lo, hi, w0, zeta0, scales, maxit);
  });
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression (slk_por_research.h).
// Zufallszustand raw(32) wie die slc-Huellen (huelle_r.h): Rechnung auf einer Kopie, Rueckgabe list(Ergebnis, Zustand)
// nur bei Erfolg (R-Seite .sl_draw). Warnungen des Kontexts nach der Rechnung wie C_research_vec.
// ---------------------------------------------------------------------------

// .opt_core ab fertiger Kovarianz (seit 1.7.0): R (T x N), S (N x N), mu (N in Prozent oder NULL), lo, hi (N), budget (N
// oder NULL), par = (ppy, method 1..10, risk_free, risk_aversion, alpha, coarse, regel)
// -> list(w, code, warn (8 Zaehler), info, msg)
extern "C" SEXP C_opt_weights(SEXP s_R, SEXP s_S, SEXP s_mu, SEXP s_lo, SEXP s_hi, SEXP s_budget, SEXP s_par) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  return sl::call([&]() -> SEXP {
    sl::NumMat R = sl::num_mat(s_R), S = sl::num_mat(s_S);
    sl::NumVec lo = sl::num_vec(s_lo), hi = sl::num_vec(s_hi), par = sl::num_vec(s_par);
    const int N = S.ncol();
    if (S.nrow() != N || R.ncol() != N || lo.size() != N || hi.size() != N || par.size() != 7)
      sl::stop("opt_weights: Abmessungen passen nicht");
    const double* mu = nullptr;
    const double* bu = nullptr;
    sl::NumVec muv, buv;
    if (!Rf_isNull(s_mu)) { muv = sl::num_vec(s_mu); if (muv.size() != N) sl::stop("opt_weights: Abmessungen passen nicht"); mu = muv.ptr; }
    if (!Rf_isNull(s_budget)) { buv = sl::num_vec(s_budget); if (buv.size() != N) sl::stop("opt_weights: Abmessungen passen nicht"); bu = buv.ptr; }
    sl::NumVec w = sl::new_num(N), warn = sl::new_num(8);
    int64_t nw[8];
    int code = 0, info = 0;
    const int method = simlev::por_par_int_("opt_weights", "par[1]", par[1], 1, 10);
    const int coarse = simlev::por_par_int_("opt_weights", "par[5]", par[5], 0, 1);
    const int regel = simlev::por_par_int_("opt_weights", "par[6]", par[6], 0, 1);
    if (!simlev::opt_weights(R.nrow(), N, (int64_t) XLENGTH(s_R), R.begin(), (int64_t) XLENGTH(s_S), S.begin(), par[0],
                             mu ? (int64_t) muv.size() : 0, mu, method, (int64_t) lo.size(), lo.ptr,
                             (int64_t) hi.size(), hi.ptr, par[2], par[3], bu ? (int64_t) buv.size() : 0, bu, par[4],
                             coarse, regel, w.ptr, &code, 8, nw, &info, &cx))
      sl::stop("interner Fehler: opt_weights%s%s", cx.msg[0] ? ": " : "", cx.msg);
    for (int i = 0; i < 8; ++i) warn.ptr[i] = (double) nw[i];
    return sl::named_list("w", w, "code", code, "warn", warn, "info", info, "msg", code == 4 ? cx.msg : "");
  });
}

// portfolio_frontier ab S (seit 1.7.0): R (T x N), S (N x N), lo, hi (N), par = (ppy, n, risk_free)
// -> list(W (n x N), ret, vol, sharpe, keep (0/1), m, avol, nneg, code, msg)
extern "C" SEXP C_frontier(SEXP s_R, SEXP s_S, SEXP s_lo, SEXP s_hi, SEXP s_par) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  return sl::call([&]() -> SEXP {
    sl::NumMat R = sl::num_mat(s_R), S = sl::num_mat(s_S);
    sl::NumVec lo = sl::num_vec(s_lo), hi = sl::num_vec(s_hi), par = sl::num_vec(s_par);
    const int N = S.ncol();
    if (S.nrow() != N || R.ncol() != N || lo.size() != N || hi.size() != N || par.size() != 3 || !(par[1] >= 0) ||
        par[1] > INT_MAX)
      sl::stop("frontier: Abmessungen passen nicht");
    const int n = (int) par[1];
    sl::NumMat W = sl::new_mat(n, N);
    sl::NumVec ret = sl::new_num(n), vol = sl::new_num(n), sh = sl::new_num(n), m = sl::new_num(N), av = sl::new_num(N);
    std::vector<unsigned char> keep((size_t) n);
    int64_t nneg = 0;
    int code = 0;
    if (!simlev::frontier(R.nrow(), N, (int64_t) XLENGTH(s_R), R.begin(), (int64_t) XLENGTH(s_S), S.begin(), par[0],
                          (int64_t) lo.size(), lo.ptr, (int64_t) hi.size(), hi.ptr, n, par[2],
                          (int64_t) XLENGTH(W.sexp), W.begin(), ret.ptr, vol.ptr, sh.ptr, keep.data(), m.ptr, av.ptr,
                          &nneg, &code, &cx))
      sl::stop("interner Fehler: frontier%s%s", cx.msg[0] ? ": " : "", cx.msg);
    std::vector<int> kv(keep.begin(), keep.end());
    return sl::named_list("W", W, "ret", ret, "vol", vol, "sharpe", sh, "keep", kv, "m", m, "avol", av, "nneg", (double) nneg,
                          "code", code, "msg", code == 4 ? cx.msg : "");
  });
}

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_por_scen.h"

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
    st = sl_scen_ep_prep(&cx, T, (int) K, (int64_t) XLENGTH(X), REAL(X), prior == R_NilValue ? NULL : REAL(prior), ow,
                         (int64_t) XLENGTH(ctr), REAL(ctr), REAL(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 1)),
                         REAL(VECTOR_ELT(out, 2)), fl);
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
    st = sl_scen_ep_solve(&cx, T, (int) K, (int64_t) XLENGTH(X), REAL(X), (int) nf, (int64_t) XLENGTH(F), REAL(F),
                          (int) m, INTEGER(art), (int64_t) XLENGTH(j1), INTEGER(j1), (int64_t) XLENGTH(j2), INTEGER(j2),
                          (int64_t) XLENGTH(c1), REAL(c1), (int64_t) XLENGTH(c2), REAL(c2), (int64_t) XLENGTH(val),
                          REAL(val), (int64_t) XLENGTH(s1), REAL(s1), (int64_t) XLENGTH(s2), REAL(s2),
                          (int64_t) XLENGTH(sg), INTEGER(sg), REAL(p), int1_strict(regel, "scen_ep_solve: regel"),
                          REAL(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 2)), &vmax, &effn,
                          &code, &conv);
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
    st = sl_scen_wstats(&cx, T, (int) K, k1, (int64_t) XLENGTH(X), REAL(X), REAL(p), (int64_t) XLENGTH(q), REAL(q),
                        (int64_t) XLENGTH(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 0)),
                        (int64_t) XLENGTH(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 1)), &cw);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(cw));
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */

extern "C" {

/* 64-Bit-Größe als int (kleine Anzahl): Bereich [0, 2^31 - 1], sonst Meldung */
static int int_n(int64_t v, const char *fn, const char *arg)
{
    if (v < 0 || v > 2147483647)
        Rf_errorcall(R_NilValue, "interner Fehler: %s: %s = %lld außerhalb [0, 2147483647]", fn, arg, (long long) v);
    return (int) v;
}

/* double-Matrix: Zeilen und Spalten */
static void mat(SEXP x, int *nr, int *nc, const char *what)
{
    SEXP d = Rf_getAttrib(x, R_DimSymbol);
    if (TYPEOF(x) != REALSXP || TYPEOF(d) != INTSXP || XLENGTH(d) != 2) bad(what);
    *nr = INTEGER(d)[0]; *nc = INTEGER(d)[1];
}

/* Kovarianzschaetzer -> list(S, code, warn, msg) (warn: Warnstellen von cov2cor in Reihenfolge; msg: Text bei code 4) */
SEXP C_sl_pf_cov(SEXP R, SEXP type, SEXP scale)
{
    static const char *nm[] = {"S", "code", "warn", "msg"};
    sl_ctx cx;
    int T, N, code = 0, w[16], nw = 0, st;
    SEXP S, out, wv;
    mat(R, &T, &N, "pf_cov: R");
    S = PROTECT(Rf_allocMatrix(REALSXP, N, N));
    ctx_init(&cx);
    st = sl_pf_cov(&cx, T, N, (int64_t) XLENGTH(R), REAL(R), int1_strict(type, "pf_cov: type"),
                   num1(scale, "pf_cov: scale"), (int64_t) XLENGTH(S), REAL(S), &code, w, 16, &nw);
    finish(&cx, st, 1);
    if (nw > 16) nw = 16;
    out = PROTECT(liste(4, nm));
    wv = Rf_allocVector(INTSXP, nw);
    SET_VECTOR_ELT(out, 2, wv);
    for (int i = 0; i < nw; i++) INTEGER(wv)[i] = w[i];
    SET_VECTOR_ELT(out, 0, S);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 3, Rf_ScalarString(Rf_mkCharCE(code == 4 ? cx.msg : "", CE_UTF8)));
    UNPROTECT(2);
    return out;
}

/* Risikoparitaet -> list(w, code, warn, msg) (warn: sqrt mit negativem Wert, Zahl der log-Aufrufe mit NaN; msg: Text
 * bei code 4) */
SEXP C_sl_pf_risk_parity(SEXP S, SEXP b)
{
    static const char *nm[] = {"w", "code", "warn", "msg"};
    sl_ctx cx;
    int nr, N, code = 0, st;
    int64_t nw[2] = {0, 0};
    SEXP w, out, wv;
    mat(S, &nr, &N, "pf_risk_parity: S");
    if (nr != N || TYPEOF(b) != REALSXP || XLENGTH(b) != N) bad("pf_risk_parity: b");
    w = PROTECT(Rf_allocVector(REALSXP, N));
    ctx_init(&cx);
    st = sl_pf_risk_parity(&cx, N, (int64_t) XLENGTH(S), REAL(S), (int64_t) XLENGTH(b), REAL(b), REAL(w), &code, 2, nw);
    finish(&cx, st, 1);
    out = PROTECT(liste(4, nm));
    SET_VECTOR_ELT(out, 0, w);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 3, Rf_ScalarString(Rf_mkCharCE(code == 4 ? cx.msg : "", CE_UTF8)));
    wv = Rf_allocVector(REALSXP, 2);
    SET_VECTOR_ELT(out, 2, wv);
    REAL(wv)[0] = (double) nw[0]; REAL(wv)[1] = (double) nw[1];
    UNPROTECT(2);
    return out;
}

/* HRP -> list(w, warn, code) */
SEXP C_sl_pf_hrp(SEXP S)
{
    static const char *nm[] = {"w", "warn", "code"};
    sl_ctx cx;
    int nr, N, nw = 0, code = 0, st;
    SEXP w, out;
    mat(S, &nr, &N, "pf_hrp: S");
    if (nr != N) bad("pf_hrp: S");
    w = PROTECT(Rf_allocVector(REALSXP, N));
    ctx_init(&cx);
    st = sl_pf_hrp(&cx, N, (int64_t) XLENGTH(S), REAL(S), REAL(w), &nw, &code);
    finish(&cx, st, 1);
    out = PROTECT(liste(3, nm));
    SET_VECTOR_ELT(out, 0, w);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(nw));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(code));
    UNPROTECT(2);
    return out;
}

/* Masken einer Aufteilung von portfolio_cpcv -> list(test, train) (logisch) */
SEXP C_sl_pf_cpcv_masks(SEXP grp, SEXP combo, SEXP purge, SEXP embargo)
{
    static const char *nm[] = {"test", "train"};
    sl_ctx cx;
    R_xlen_t T = XLENGTH(grp), i;
    int st;
    unsigned char *te, *tr;
    SEXP out, a, b;
    if (TYPEOF(grp) != INTSXP || TYPEOF(combo) != INTSXP) bad("pf_cpcv_masks: grp, combo");
    const int k = int_n(XLENGTH(combo), "sl_pf_cpcv_masks", "k");
    te = (unsigned char *) R_alloc((size_t) (T > 0 ? T : 1), 1);
    tr = (unsigned char *) R_alloc((size_t) (T > 0 ? T : 1), 1);
    ctx_init(&cx);
    st = sl_pf_cpcv_masks(&cx, T, (const int32_t *) INTEGER(grp), k, (const int32_t *) INTEGER(combo),
                          (int64_t) num1(purge, "pf_cpcv_masks: purge"), (int64_t) num1(embargo, "pf_cpcv_masks: embargo"),
                          te, tr);
    finish(&cx, st, 0);
    out = PROTECT(liste(2, nm));
    a = Rf_allocVector(LGLSXP, T);
    SET_VECTOR_ELT(out, 0, a);
    b = Rf_allocVector(LGLSXP, T);
    SET_VECTOR_ELT(out, 1, b);
    for (i = 0; i < T; i++) { LOGICAL(a)[i] = te[i]; LOGICAL(b)[i] = tr[i]; }
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
