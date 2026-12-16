/* r/src/b_abh.cpp -- .Call-Hüllen des Bereichs ABH (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_por_research.h"
#include <vector>
#include <cstring>

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_abh_research.h), je Rechenart bzw. Unterform
// eine .Call-Huelle mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp;
// R-Seite in R/abh_dependence.R, R/abh_vine.R und R/abh_scenarios.R)
// ---------------------------------------------------------------------------

// .qr_scale (op 23): x = X (n x p, spaltenweise), intercept 0/1 -> out n p + 2 p (Z, m, s; qr_scale_p)
extern "C" SEXP C_abh_qr_scale(SEXP s_x, SEXP s_n, SEXP s_p, SEXP s_intercept, SEXP s_nout) {
  return sl::rv_call("abh_qr_scale", 23, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {sl::as_double(s_n), sl::as_double(s_p), sl::as_double(s_intercept)};
    return simlev::rv_op_23(nx, x, 3, par, nout, out, nullptr);
  });
}

// .qr_unscale (op 24): x = (g, m, s) je p, intercept 0/1 -> out p (qr_unscale_p)
extern "C" SEXP C_abh_qr_unscale(SEXP s_x, SEXP s_p, SEXP s_intercept, SEXP s_nout) {
  return sl::rv_call("abh_qr_unscale", 24, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {sl::as_double(s_p), sl::as_double(s_intercept)};
    return simlev::rv_op_24(nx, x, 2, par, nout, out, nullptr);
  });
}

// Rollierende Korrelation von dependence_analysis (op 48): x = X (n x d), Fenster w, regel 0/1 -> out n d (d - 1) / 2 +
// 1 (je Paar die Reihe, zuletzt die Zahl der Fenster ohne Schwankung; rv_dep_rollcor)
extern "C" SEXP C_abh_dep_rollcor(SEXP s_x, SEXP s_n, SEXP s_d, SEXP s_w, SEXP s_regel, SEXP s_nout) {
  return sl::rv_call("abh_dep_rollcor", 48, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {sl::as_double(s_n), sl::as_double(s_d), sl::as_double(s_w), sl::as_double(s_regel)};
    return simlev::rv_op_48(nx, x, 4, par, nout, out, nullptr);
  });
}

// Pruefung auf Schwankung und Blocklaenge von dependence_analysis (op 49): x = X (n x d), regel 0 -> out d + 1 (Merker
// je Spalte, Blocklaenge; rv_dep_block)
extern "C" SEXP C_abh_dep_block(SEXP s_x, SEXP s_n, SEXP s_d, SEXP s_regel, SEXP s_nout) {
  return sl::rv_call("abh_dep_block", 49, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {sl::as_double(s_n), sl::as_double(s_d), sl::as_double(s_regel)};
    return simlev::rv_op_49(nx, x, 3, par, nout, out, nullptr);
  });
}

// tail_covar (op 50): x = (ys (n), Xa (n x na), M (n x m)), Quantil q, B 0 -> out na (8 + 3 n) (rv_tail_covar)
extern "C" SEXP C_abh_tail_covar(SEXP s_x, SEXP s_n, SEXP s_na, SEXP s_m, SEXP s_q, SEXP s_B, SEXP s_nout) {
  return sl::rv_call("abh_tail_covar", 50, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[5] = {sl::as_double(s_n), sl::as_double(s_na), sl::as_double(s_m), sl::as_double(s_q),
        sl::as_double(s_B)};
    return simlev::rv_op_50(nx, x, 5, par, nout, out, nullptr);
  });
}

// .pobs (op 58 Art 0): rank(x, "average") / (n + 1), NA zuletzt -> out nx
extern "C" SEXP C_abh_pobs(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("abh_pobs", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {0};
    return simlev::rv_dep_0(nx, x, 1, par, nout, out);
  });
}

// Vergleich mit einer Schwelle (op 58 Art 1): s, below 0 (x >= s) / 1 (x < s) -> out nx (1, 0, NA)
extern "C" SEXP C_abh_threshold(SEXP s_x, SEXP s_s, SEXP s_below, SEXP s_nout) {
  return sl::rv_call("abh_threshold", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {1, sl::as_double(s_s), sl::as_double(s_below)};
    return simlev::rv_dep_1(nx, x, 3, par, nout, out);
  });
}

// cut(x, breaks) als Code (op 58 Art 2): x = (Werte (n), Grenzen (nb)), right 0/1, include_lowest 0/1 -> out n (Code 0
// = NA)
extern "C" SEXP C_abh_cut_code(SEXP s_x, SEXP s_n, SEXP s_nb, SEXP s_right, SEXP s_include_lowest, SEXP s_nout) {
  return sl::rv_call("abh_cut_code", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[5] = {2, sl::as_double(s_n), sl::as_double(s_nb), sl::as_double(s_right),
        sl::as_double(s_include_lowest)};
    return simlev::rv_dep_2(nx, x, 5, par, nout, out);
  });
}

// Zeilen je Klasse 1..nl (op 58 Art 3, Code 0 = NA zaehlt nicht) -> out nl
extern "C" SEXP C_abh_class_rows(SEXP s_x, SEXP s_nl, SEXP s_nout) {
  return sl::rv_call("abh_class_rows", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {3, sl::as_double(s_nl)};
    return simlev::rv_dep_3(nx, x, 2, par, nout, out);
  });
}

// max(sd(y), 1e-12) wie R (op 58 Art 4) -> out 1
extern "C" SEXP C_abh_qr_sd(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("abh_qr_sd", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {4};
    return simlev::rv_dep_4(nx, x, 1, par, nout, out);
  });
}

// min(max(2, Blocklaenge von |y - mean(y)|), n / 10) (op 58 Art 5) -> out 1
extern "C" SEXP C_abh_tail_block(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("abh_tail_block", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {5};
    return simlev::rv_dep_5(nx, x, 1, par, nout, out);
  });
}

// log(M) bzw. diff(log(M)) je Spalte (op 58 Art 6): x = M (nr x nc), diff 0/1 -> out nr nc bzw. (nr - 1) nc
extern "C" SEXP C_abh_log_diff(SEXP s_x, SEXP s_nr, SEXP s_nc, SEXP s_diff, SEXP s_nout) {
  return sl::rv_call("abh_log_diff", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {6, sl::as_double(s_nr), sl::as_double(s_nc), sl::as_double(s_diff)};
    return simlev::rv_dep_6(nx, x, 4, par, nout, out);
  });
}

// Vine (op 58 Art 8): x = (loglik (ne), Parameterzahl (ne)), n Beobachtungen -> out 4 (loglik, Parameter, AIC, BIC)
extern "C" SEXP C_abh_vine_ic(SEXP s_x, SEXP s_ne, SEXP s_n, SEXP s_nout) {
  return sl::rv_call("abh_vine_ic", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {8, sl::as_double(s_ne), sl::as_double(s_n)};
    return simlev::rv_dep_8(nx, x, 3, par, nout, out);
  });
}

// copula_fit criterion bic_aic (op 58 Art 14): x = (AIC (m), BIC (m)) -> out m + 1 (1 Unabhaengigkeit, dann order(AIC))
extern "C" SEXP C_abh_bic_aic_order(SEXP s_x, SEXP s_m, SEXP s_nout) {
  return sl::rv_call("abh_bic_aic_order", 58, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {14, sl::as_double(s_m)};
    return simlev::rv_dep_14(nx, x, 2, par, nout, out);
  });
}

// Renditen in Prozent 100 * expm1(x) (op 63 Art 5) -> out nx
extern "C" SEXP C_abh_pct_returns(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("abh_pct_returns", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {5};
    return simlev::rv_bcsc_5(nx, x, 1, par, nout, out);
  });
}

// gleiche Gewichte 1 / n (op 63 Art 7) -> out 1
extern "C" SEXP C_abh_equal_w(SEXP s_n, SEXP s_nout) {
  return sl::rv_call("abh_equal_w", 63, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[2] = {7, sl::as_double(s_n)};
    return simlev::rv_bcsc_7(0, nullptr, 2, par, nout, out);
  });
}

// Korrelation aus Kendalls tau sin(pi x / 2) (op 63 Art 8) -> out nx
extern "C" SEXP C_abh_tau_cor(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("abh_tau_cor", 63, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {8};
    return simlev::rv_bcsc_8(nx, x, 1, par, nout, out);
  });
}

// seit 1.6.4: Laengen wie die Python-Huelle pruefen (bis 1.6.3 las der Kern bei zu kurzen Feldern dahinter)
static void need_len(R_xlen_t got, R_xlen_t want, const char* fn, const char* what) {
  if (got != want) sl::stop("%s: '%s' muss die Laenge %ld haben (hat %ld).", fn, what, (long) want, (long) got);
}

// ---------------------------------------------------------------------------
// .Call-Huellen (registriert in init.cpp; R-Seite in R/abh_cores.R)
// ---------------------------------------------------------------------------

extern "C" SEXP C_quantile_reg_core(SEXP s_y, SEXP s_X, SEXP s_tau, SEXP s_beta0, SEXP s_sc, SEXP s_tol,
                                    SEXP s_maxit) {
  return sl::call([&]() {
    sl::NumVec y = sl::num_vec(s_y);
    sl::NumMat X = sl::num_mat(s_X);
    double tau = sl::as_double(s_tau);
    sl::NumVec beta0 = sl::num_vec(s_beta0);
    double sc = sl::as_double(s_sc);
    double tol = sl::as_double(s_tol);
    int maxit = sl::as_int(s_maxit);
    need_len(y.size(), X.nrow(), "quantile_reg_core", "y"); need_len(beta0.size(), X.ncol(), "quantile_reg_core", "beta0");
    return simlev::quantile_reg_core(y, X, tau, beta0, sc, tol, maxit);
  });
}

extern "C" SEXP C_kendall_tau_core(SEXP s_x, SEXP s_y) {
  return sl::call([&]() {
    sl::NumVec x = sl::num_vec(s_x);
    sl::NumVec y = sl::num_vec(s_y);
    need_len(y.size(), x.size(), "kendall_tau_core", "y");   // seit 1.6.4
    return sl::wrap(simlev::kendall_tau_core(x, y));
  });
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression (slk_por_research.h).
// Zufallszustand raw(32) wie die slc-Huellen (huelle_r.h): Rechnung auf einer Kopie, Rueckgabe list(Ergebnis, Zustand)
// nur bei Erfolg (R-Seite .sl_draw). Warnungen des Kontexts nach der Rechnung (Rf_warningcall).
// ---------------------------------------------------------------------------

static void rng_get(SEXP s, sl_rng* r) {
  if (TYPEOF(s) != RAWSXP || XLENGTH(s) != 32) sl::stop("interner Fehler: Zufallszustand muss raw(32) sein");
  std::memcpy(r->s, RAW(s), 32);
}
static SEXP rng_pair(SEXP a, const sl_rng* r) {
  SEXP st = sl::alloc(RAWSXP, 32);
  std::memcpy(RAW(st), r->s, 32);
  SEXP out = sl::alloc(VECSXP, 2);
  SET_VECTOR_ELT(out, 0, a);
  SET_VECTOR_ELT(out, 1, st);
  return out;
}
static SEXP warn_ctx(SEXP res, const sl_ctx& cx) {
  if (cx.n_warn) {
    PROTECT(res);
    for (int i = 0; i < cx.n_warn; i++) Rf_warningcall(R_NilValue, "%s", cx.warn[i]);
    UNPROTECT(1);
  }
  return res;
}

// tail_regression, Bootstrap: state, y (n), X1 (n x p, erste Spalte 1), tau (nq), est (p x nq), par = (block, B)
// -> list(list(se, lo, hi (je p * nq), n_failed), Zustand)
extern "C" SEXP C_tail_reg_boot(SEXP state, SEXP s_y, SEXP s_X1, SEXP s_tau, SEXP s_est, SEXP s_par) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  SEXP res = sl::call([&]() -> SEXP {
    sl_rng r;
    rng_get(state, &r);
    sl::NumMat X1 = sl::num_mat(s_X1);
    sl::NumVec y = sl::num_vec(s_y), tau = sl::num_vec(s_tau), est = sl::num_vec(s_est), par = sl::num_vec(s_par);
    const int64_t n = X1.nrow(), p = X1.ncol(), nq = (int64_t) tau.size();
    if ((int64_t) y.size() != n || (int64_t) est.size() != p * nq || par.size() != 2 || !(par[1] >= 0))
      sl::stop("tail_reg_boot: Abmessungen passen nicht");
    sl::NumVec se = sl::new_num(p * nq), lo = sl::new_num(p * nq), hi = sl::new_num(p * nq);
    int64_t nf = 0;
    if (!simlev::tail_reg_boot(n, p, y.ptr, (int64_t) XLENGTH(s_X1), X1.begin(), nq, tau.ptr, (int64_t) est.size(),
                               est.ptr, par[0], (int64_t) par[1], &r, (int64_t) se.size(), se.ptr,
                               (int64_t) lo.size(), lo.ptr, (int64_t) hi.size(), hi.ptr, &nf, &cx))
      sl::stop("interner Fehler: tail_reg_boot%s%s", cx.msg[0] ? ": " : "", cx.msg);
    return rng_pair(sl::named_list("se", se, "lo", lo, "hi", hi, "n_failed", (double) nf), &r);
  });
  return warn_ctx(res, cx);
}

// tail_covar, Bootstrap (seit 1.7.0): state, ys (n), Xa (n x na), M (n x m oder 0 Spalten), par = (q, block, B)
// -> list(list(out (7 je Anlage)), Zustand)
extern "C" SEXP C_tail_covar_boot(SEXP state, SEXP s_ys, SEXP s_Xa, SEXP s_M, SEXP s_par) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  SEXP res = sl::call([&]() -> SEXP {
    sl_rng r;
    rng_get(state, &r);
    sl::NumMat Xa = sl::num_mat(s_Xa), M = sl::num_mat(s_M);
    sl::NumVec ys = sl::num_vec(s_ys), par = sl::num_vec(s_par);
    const int64_t n = Xa.nrow(), na = Xa.ncol(), m = M.ncol();
    if ((int64_t) ys.size() != n || M.nrow() != n || par.size() != 3 || !(par[2] >= 1))
      sl::stop("tail_covar_boot: Abmessungen passen nicht");
    sl::NumVec out = sl::new_num(7 * na);
    if (!simlev::covar_boot(n, na, m, ys.ptr, (int64_t) XLENGTH(s_Xa), Xa.begin(), (int64_t) XLENGTH(s_M), M.begin(),
                            par[0], par[1], (int64_t) par[2], &r, (int64_t) out.size(), out.ptr, &cx))
      sl::stop("interner Fehler: tail_covar_boot%s%s", cx.msg[0] ? ": " : "", cx.msg);
    return rng_pair(sl::named_list("out", out), &r);
  });
  return warn_ctx(res, cx);
}

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_abh_cop.h"
#include "slc_abh_vine.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */
#include "b_gzu.h"   /* Zufallszustand raw(32), Paar list(Ergebnis, Zustand) */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* 64-Bit-Größe als int (Abmessung eines R-Objekts, kleine Anzahl): Bereich [0, 2^31 - 1], sonst Meldung */
static int int_n(int64_t v, const char *fn, const char *arg)
{
    if (v < 0 || v > 2147483647)
        Rf_errorcall(R_NilValue, "interner Fehler: %s: %s = %lld außerhalb [0, 2147483647]", fn, arg, (long long) v);
    return (int) v;
}

/* ganze Zahl im Bereich |v| <= 2^53 (Längen) */
static int64_t int64_1(SEXP x, const char *what)
{
    double v = num1(x, what);
    if (!(v >= -9007199254740992.0 && v <= 9007199254740992.0) || v != (double) (int64_t) v)
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss ganzzahlig sein", what);
    return (int64_t) v;
}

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
    st = sl_cop_eval(&cx, int1_strict(fam, "fam"), int1_strict(rot, "rot"), XLENGTH(par), par_of(par), XLENGTH(u),
                     REAL(u), XLENGTH(v), REAL(v), int1_strict(what, "what"), int1_strict(nthreads, "nthreads"),
                     REAL(out), &flag);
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
    st = sl_cop_loglik(&cx, int1_strict(fam, "fam"), int1_strict(rot, "rot"), XLENGTH(par), par_of(par), XLENGTH(u),
                       REAL(u), XLENGTH(v), REAL(v), int1_strict(nthreads, "nthreads"), &ll);
    finish(&cx, st, 0);
    return Rf_ScalarReal(ll);
}

SEXP C_sl_cop_tau(SEXP fam, SEXP rot, SEXP par)
{
    sl_ctx cx;
    double t;
    int st;
    ctx_init(&cx);
    st = sl_cop_tau(&cx, int1_strict(fam, "fam"), int1_strict(rot, "rot"), XLENGTH(par), par_of(par), &t);
    finish(&cx, st, 0);
    return Rf_ScalarReal(t);
}

SEXP C_sl_cop_tau_par(SEXP fam, SEXP rot, SEXP tau, SEXP par)
{
    sl_ctx cx;
    double p;
    int st;
    ctx_init(&cx);
    st = sl_cop_tau_par(&cx, int1_strict(fam, "fam"), int1_strict(rot, "rot"), num1(tau, "tau"), XLENGTH(par),
                        par_of(par), &p);
    finish(&cx, st, 0);
    return Rf_ScalarReal(p);
}

SEXP C_sl_cop_tail(SEXP fam, SEXP rot, SEXP par)
{
    sl_ctx cx;
    SEXP out = PROTECT(Rf_allocVector(REALSXP, 2));
    int st;
    ctx_init(&cx);
    st = sl_cop_tail(&cx, int1_strict(fam, "fam"), int1_strict(rot, "rot"), XLENGTH(par), par_of(par), XLENGTH(out),
                     REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Anpassung: numeric(SL_COP_R_LEN + 2) = Ergebnisfelder (core/slc_abh_cop.h) und Tail-Koeffizienten unten, oben; opt =
 * Schalter SL_COP_FIT_* (seit 1.7.0) */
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
    st = sl_cop_fit(&cx, f, ro, int1_strict(opt, "opt"), XLENGTH(u), REAL(u), XLENGTH(v), REAL(v),
                    int1_strict(nthreads, "nthreads"), XLENGTH(out), r);
    if (st == SL_OK) {
        double p[2];
        p[0] = r[SL_COP_R_PAR1]; p[1] = r[SL_COP_R_PAR2];
        if (sl_cop_npar(f) == 0) { r[SL_COP_R_LEN] = r[SL_COP_R_LEN + 1] = 0.0; }
        else st = sl_cop_tail(&cx, f, ro, (int64_t) (sizeof p / sizeof p[0]), p, XLENGTH(out) - SL_COP_R_LEN,
                              r + SL_COP_R_LEN);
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
    nc = int_n(XLENGTH(fam), "sl_cop_select", "nc");
    tmp = (double *) R_alloc((size_t) nc * SL_COP_R_LEN, sizeof(double));
    ctx_init(&cx);
    st = sl_cop_select(&cx, nc, INTEGER(fam), XLENGTH(rot), INTEGER(rot), int1_strict(crit, "crit"), XLENGTH(u),
                       REAL(u), XLENGTH(v), REAL(v), int1_strict(nthreads, "nthreads"), (int64_t) nc * SL_COP_R_LEN,
                       tmp, &best);   /* tmp: R_alloc mit nc SL_COP_R_LEN Plätzen */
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
    return int_n(XLENGTH(x), what, "Laenge");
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
    /* ti, tg, td: R_alloc mit ne SL_VINE_I_LEN, ne gmax, ne SL_VINE_D_LEN Plätzen */
    st = sl_vine_fit(&cx, (int64_t) n, d, XLENGTH(U), REAL(U), nc, INTEGER(cfam), XLENGTH(crot), INTEGER(crot),
                     int1_strict(structure, "structure"), int1_strict(trunc, "trunc"), int1_strict(crit, "crit"),
                     num1(level, "level"), order == R_NilValue ? 0 : XLENGTH(order),
                     order == R_NilValue ? NULL : INTEGER(order), int1_strict(nthreads, "nthreads"), XLENGTH(M),
                     INTEGER(M), (int64_t) ne * SL_VINE_I_LEN, ti, (int64_t) ne * gmax, tg,
                     (int64_t) ne * SL_VINE_D_LEN, td, XLENGTH(TM), REAL(TM), XLENGTH(INF), INTEGER(INF));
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

/* Zahl der Paare d (d - 1) / 2 einer Vine (sl_vine_paare): double(1) */
SEXP C_sl_vine_paare(SEXP d)
{
    sl_ctx cx;
    int64_t ne = 0;
    int st;
    ctx_init(&cx);
    st = sl_vine_paare(&cx, int1_strict(d, "vine: d"), &ne);
    finish(&cx, st, 1);
    return Rf_ScalarReal((double) ne);
}

/* Ziehreihenfolge: integer(d) */
SEXP C_sl_vine_order(SEXP M, SEXP s_idx, SEXP s_lo, SEXP s_hi)
{
    sl_ctx cx;
    int d = mat_of(M), ns = stress_of(s_idx, s_lo, s_hi), st;
    SEXP out = PROTECT(Rf_allocVector(INTSXP, d));
    ctx_init(&cx);
    st = sl_vine_order(&cx, d, XLENGTH(M), INTEGER(M), ns, INTEGER(s_idx), XLENGTH(s_lo), REAL(s_lo), XLENGTH(s_hi),
                       REAL(s_hi), INTEGER(out));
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
    int64_t nn = int64_1(N, "N"), hits = 0;
    double drawn = 0, *par;
    SEXP res, U, out;
    ints_of(e_var1, ne, "vine_sim: e_var1"); ints_of(e_var2, ne, "vine_sim: e_var2");
    ints_of(e_fam, ne, "vine_sim: e_fam"); ints_of(e_rot, ne, "vine_sim: e_rot");
    if (TYPEOF(e_par) != REALSXP || XLENGTH(e_par) != 2 * (R_xlen_t) ne) bad("vine_sim: e_par");
    par = (double *) R_alloc((size_t) ne * 2, sizeof(double));
    for (i = 0; i < ne; i++) { par[2 * i] = REAL(e_par)[i]; par[2 * i + 1] = REAL(e_par)[i + ne]; }
    get_state(state, &r);
    U = PROTECT(Rf_allocMatrix(REALSXP, int_n(nn, "sl_vine_sim", "N"), d));
    ctx_init(&cx);
    /* par: R_alloc mit 2 ne Plätzen (aus e_par umgeordnet); U: tatsächliche Länge (prüft N d im Kern) */
    st = sl_vine_sim(&cx, d, XLENGTH(M), INTEGER(M), XLENGTH(e_var1), INTEGER(e_var1), XLENGTH(e_var2), INTEGER(e_var2),
                     XLENGTH(e_fam), INTEGER(e_fam), XLENGTH(e_rot), INTEGER(e_rot), (int64_t) ne * 2, par, &r, nn, ns,
                     INTEGER(s_idx), XLENGTH(s_lo), REAL(s_lo), XLENGTH(s_hi), REAL(s_hi),
                     int1_strict(nthreads, "nthreads"), XLENGTH(U), REAL(U), &hits, &drawn, &flag);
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

#include "slc_abh_dep.h"
#include "slc_abh_scen.h"

extern "C" {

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
    SEXP tab = Rf_allocMatrix(REALSXP, int_n(XLENGTH(p), "sl_dep_tail", "np"), 6);
    SET_VECTOR_ELT(out, 0, tab);
    ctx_init(&cx);
    st = sl_dep_tail(&cx, n, REAL(x), XLENGTH(y), REAL(y), u == R_NilValue ? 0 : XLENGTH(u),
                     u == R_NilValue ? NULL : REAL(u), u == R_NilValue ? 0 : XLENGTH(v),
                     u == R_NilValue ? NULL : REAL(v), num1(nf, "dep_tail: nf"), XLENGTH(p), REAL(p),
                     int1_strict(regel, "dep_tail: regel"), XLENGTH(tab), REAL(tab), &m, &code);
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
    st = sl_dep_regime_breaks(&cx, XLENGTH(cv), REAL(cv), kk, kk, br, &nb);   /* br: R_alloc mit kk Plätzen */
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
    SEXP out = PROTECT(Rf_allocMatrix(REALSXP, int_n(XLENGTH(pi), "sl_dep_regime_cor", "npair"), nl));
    ctx_init(&cx);
    st = sl_dep_regime_cor(&cx, n, d, XLENGTH(X), REAL(X), XLENGTH(reg), (const int32_t *) INTEGER(reg), nl,
                           XLENGTH(pi), (const int32_t *) INTEGER(pi), XLENGTH(pj), (const int32_t *) INTEGER(pj),
                           lgl1(rank, "dep_regime_cor: rank"), XLENGTH(out), REAL(out));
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
    SEXP tab = Rf_allocMatrix(REALSXP, int_n(XLENGTH(pi) * nl, "sl_dep_cond_stats", "npair nlev"), 10);
    SET_VECTOR_ELT(out, 0, tab);
    SET_VECTOR_ELT(out, 1, Rf_allocVector(REALSXP, nl));
    SET_VECTOR_ELT(out, 2, Rf_allocVector(INTSXP, XLENGTH(pi) * nl));
    ctx_init(&cx);
    st = sl_dep_cond_stats(&cx, n, d, XLENGTH(X), REAL(X), XLENGTH(cv), REAL(cv), XLENGTH(reg),
                           (const int32_t *) INTEGER(reg), nl, XLENGTH(pi), (const int32_t *) INTEGER(pi), XLENGTH(pj),
                           (const int32_t *) INTEGER(pj), num1(ppy, "dep_cond_stats: ppy"),
                           num1(tail_q, "dep_cond_stats: tail_q"), int1_strict(regel, "dep_cond_stats: regel"),
                           XLENGTH(tab), REAL(tab), XLENGTH(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 1)),
                           XLENGTH(VECTOR_ELT(out, 2)), INTEGER(VECTOR_ELT(out, 2)));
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
    const int npi = int_n(np, "sl_dep_boot", "npair");
    SEXP ci = Rf_alloc3DArray(REALSXP, npi, nl, 2);
    SET_VECTOR_ELT(res, 0, ci);
    SET_VECTOR_ELT(res, 1, Rf_allocMatrix(REALSXP, npi, 8));
    SET_VECTOR_ELT(res, 2, Rf_allocMatrix(REALSXP, npi, 2));
    int64_t *nf = (int64_t *) R_alloc((size_t) (2 * np), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_dep_boot(&cx, &r, n, d, XLENGTH(X), REAL(X), XLENGTH(reg), (const int32_t *) INTEGER(reg), nl, np,
                     (const int32_t *) INTEGER(pi), XLENGTH(pj), (const int32_t *) INTEGER(pj), (int64_t) bb,
                     num1(block, "dep_boot: block"), XLENGTH(cs), REAL(cs), int1_strict(regel, "dep_boot: regel"),
                     XLENGTH(ci), REAL(ci), XLENGTH(VECTOR_ELT(res, 1)), REAL(VECTOR_ELT(res, 1)),
                     2 * (int64_t) np, nf);   /* nf: R_alloc mit 2 np Plätzen */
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
    const int npi = int_n(np, "sl_dep_basis", "npair"), nqi = int_n(nq, "sl_dep_basis", "nq");
    SET_VECTOR_ELT(out, 4, Rf_alloc3DArray(REALSXP, npi, nqi, 6));
    SET_VECTOR_ELT(out, 5, Rf_allocMatrix(REALSXP, npi, int_n(3 + 2 * (int64_t) nqi, "sl_dep_basis", "3 + 2 nq")));
    ctx_init(&cx);
    st = sl_dep_basis(&cx, n, d, XLENGTH(X), REAL(X), XLENGTH(day), REAL(day), num1(window, "dep_basis: window"), nq,
                      REAL(q), int1_strict(regel, "dep_basis: regel"), REAL(VECTOR_ELT(out, 0)),
                      REAL(VECTOR_ELT(out, 1)), XLENGTH(VECTOR_ELT(out, 2)), REAL(VECTOR_ELT(out, 2)),
                      XLENGTH(VECTOR_ELT(out, 3)), INTEGER(VECTOR_ELT(out, 3)), XLENGTH(VECTOR_ELT(out, 4)),
                      REAL(VECTOR_ELT(out, 4)), XLENGTH(VECTOR_ELT(out, 5)), REAL(VECTOR_ELT(out, 5)));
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
    st = sl_dep_pair_stats(&cx, n, d, XLENGTH(L), REAL(L), (int64_t) ag, num1(q, "dep_pair_stats: q"),
                           int1_strict(regel, "dep_pair_stats: regel"), XLENGTH(o), REAL(o), &code, &wo, XLENGTH(w),
                           INTEGER(w));
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(int_n(wo, "sl_dep_pair_stats", "wo")));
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
                          int1_strict(regel, "dep_path_pick: regel"), 0, NULL, &m);
    finish(&cx, st, 0);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, m));
    st = sl_dep_path_pick(&cx, (int64_t) np, num1(max_paths, "dep_path_pick: max_paths"),
                          int1_strict(regel, "dep_path_pick: regel"), XLENGTH(out), (int32_t *) INTEGER(out), &m);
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
    st = sl_dep_paths_sum(&cx, nm, np, XLENGTH(P), REAL(P), XLENGTH(h), REAL(h), XLENGTH(out), REAL(out));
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
    SET_VECTOR_ELT(out, 4, Rf_allocMatrix(REALSXP, (int) n, int_n(k * (k - 1) / 2, "sl_dep_dcc", "npair")));
    SEXP fl = Rf_allocVector(LGLSXP, k);
    SET_VECTOR_ELT(out, 6, fl);
    SEXP ij = Rf_allocVector(INTSXP, 2);
    SET_VECTOR_ELT(out, 7, ij);
    INTEGER(ij)[0] = INTEGER(ij)[1] = 0;
    SEXP te = Rf_allocVector(REALSXP, 3);
    SET_VECTOR_ELT(out, 8, te);
    unsigned char *f = (unsigned char *) R_alloc((size_t) k, 1);
    ctx_init(&cx);
    st = sl_dep_dcc(&cx, n, k, XLENGTH(Z), REAL(Z), int1_strict(regel, "dep_dcc: regel"), XLENGTH(VECTOR_ELT(out, 0)),
                    REAL(VECTOR_ELT(out, 0)), &a, &b, &nll, XLENGTH(VECTOR_ELT(out, 4)), REAL(VECTOR_ELT(out, 4)),
                    &code, f, XLENGTH(ij), (int32_t *) INTEGER(ij), XLENGTH(te), REAL(te));
    finish(&cx, st, 1);
    for (R_xlen_t j = 0; j < k; j++) LOGICAL(fl)[j] = code == 1 ? f[j] : 0;
    SET_VECTOR_ELT(out, 1, Rf_ScalarReal(a));
    SET_VECTOR_ELT(out, 2, Rf_ScalarReal(b));
    SET_VECTOR_ELT(out, 3, Rf_ScalarReal(nll));
    SET_VECTOR_ELT(out, 5, Rf_ScalarInteger(code));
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
    st = sl_scen_cop_fit(&cx, T, (int) k, XLENGTH(X), REAL(X), int1_strict(fam, "scen_cop_fit: fam"),
                         int1_strict(nthreads, "scen_cop_fit: nthreads"), XLENGTH(VECTOR_ELT(out, 0)),
                         REAL(VECTOR_ELT(out, 0)), &nu, &korr, &rnd, &sdk, fl);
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
    st = sl_scen_cop_draw(&cx, &r, (int64_t) nn, (int) k, XLENGTH(R), REAL(R), num1(nu, "scen_cop_draw: nu"), (int) ns,
                          (const int32_t *) INTEGER(st1), XLENGTH(lo), REAL(lo), XLENGTH(hi), REAL(hi),
                          int1_strict(nthreads, "scen_cop_draw: nthreads"), XLENGTH(Z), REAL(Z), &hits, &drawn);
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
    st = sl_scen_cop_margins(&cx, T, (int) k, XLENGTH(X), REAL(X), n, XLENGTH(Z), REAL(Z),
                             int1_strict(art, "scen_cop_margins: art"), num1(nu, "scen_cop_margins: nu"),
                             int1_strict(nthreads, "scen_cop_margins: nthreads"), XLENGTH(VECTOR_ELT(out, 0)),
                             REAL(VECTOR_ELT(out, 0)), XLENGTH(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 1)),
                             XLENGTH(VECTOR_ELT(out, 2)), REAL(VECTOR_ELT(out, 2)), &sd0);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 3, Rf_ScalarLogical(sd0));
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */

#include <R_ext/Utils.h>

#include <math.h>

#include "slc_gkx_ctx.h"
#include "slc_gzu_rng.h"
#include "slc_models.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

/* ── Argumente ── */

static const double *dvec(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != REALSXP || (n >= 0 && XLENGTH(x) != n))
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss double%s sein", what, n >= 0 ? " passender Laenge" : "");
    return REAL(x);
}

static double d1(SEXP x, const char *what) { return dvec(x, 1, what)[0]; }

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

/* ── GPD ── */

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
    np = int_n((int64_t) k * (k - 1) / 2, "sl_dcc_filter", "npair");
    R = PROTECT(Rf_allocMatrix(REALSXP, kp ? n : 0, kp ? np : 0));
    ctx_init(&cx);
    st = sl_dcc_filter(&cx, n, k, XLENGTH(Z), z, d1(a, "a"), d1(b, "b"), XLENGTH(Qbar), q, kp, &nll,
                       kp ? XLENGTH(R) : 0, kp ? REAL(R) : NULL, &ok);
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
    st = sl_dcc_fit(&cx, n, k, XLENGTH(Z), z, XLENGTH(Qbar), q, 0, NULL, &a, &b, &nll, &code,
                    (int64_t) (sizeof th / sizeof th[0]), th);
    finish(&cx, st, 0);
    el[0] = PROTECT(Rf_ScalarReal(a)); el[1] = PROTECT(Rf_ScalarReal(b)); el[2] = PROTECT(Rf_ScalarReal(nll));
    el[3] = PROTECT(Rf_ScalarInteger(code)); el[4] = PROTECT(rvec(2, th));
    out = named(5, nm, el);
    UNPROTECT(5);
    return out;
}

}  /* extern "C" */
