// src/research_core.cpp
// .Call-Huellen der Rechenkerne fuer Optimierung, Regression, Regime und
// Zeitreihen-Hilfen.
//
// Die Rechnung steht in src/research_core_impl.h (ohne R-Bezug,
// gemeinsam mit Python und Julia; kanonisch in core/, Kopie hier ueber
// core/sync.py). Diese Datei wandelt
// nur die Argumente um (wie die frueheren Rcpp-Huellen) und ruft die Kerne auf; die
// Sichten und Aufrufe der Kerne bindet simlev_capi.h an R (Abschnitt "R als Host
// der gemeinsamen Kerne").
//
//   .proj_box_simplex   exakte Projektion auf {w : sum w = 1, lo <= w <= hi}
//   .qp_box_simplex     min 0.5 w'Qw + c'w auf dem beschraenkten Simplex
//   .min_cvar_core      minimaler CVaR
//   .min_cdar_core      minimaler Conditional Drawdown at Risk
//   .quantile_reg_core  lineare Quantilsregression
//   .hmm_em_core        Baum-Welch-EM aus einem Startwert (seit 1.5.0)
//   .goal_dp            Rueckwaertsrekursion von planning_goal() (seit 1.5.0)
//   .pbo_cscv           Aufteilungen der CSCV von overfit_pbo() (seit 1.5.0)
//   .wrapper_nav_core   Tagesschleife des NAV von wrapper_nav() (seit 1.5.1; src/wrapper_core_impl.h)
//   (.garch_filter: bis 1.0.0, ersetzt durch die C-Bibliothek slc)
//   .roll_mean_core     rollierender Mittelwert mit kompensierter Summe
//   .kendall_tau_core   Kendalls Tau-b
//   .roll_cov_core      rollierende Kovarianz
//   C_roll_max_core     rollierendes Maximum (seit 1.6.3; ohne R-Huelle, .Call direkt)
//   .research_vec       Hilfskerne seit 1.6.5 (simlev::research_vec: erwartetes Maximum, harmonische Summe,
//                       Risikozustand, expandierender Median, Drawdown-Polster; seit 1.6.7 die Statistik-Helfer)
//   C_sharpe_delta, C_sharpe_boot, C_reality_check, C_tail_reg_boot  (seit 1.6.7; ohne R-Huelle, .Call direkt bzw. ueber
//                       .sl_draw) sharpe_test, overfit_reality_check und der Bootstrap von tail_regression
//   C_opt_weights, C_frontier  (seit 1.6.7; .Call direkt) Gewichte von .opt_core und die Effizienzgrenze von
//                       portfolio_frontier (bis 1.6.6 .qp_max_ratio und je Programm ein Aufruf von .qp_box_simplex)
//   C_wf_windows, C_wf_series  (seit 1.6.7; .Call direkt) Fenster, Reihen und Zusammenfassung von overfit_walk_forward
//
// Zufallszahlen ziehen nur C_sharpe_boot, C_reality_check und C_tail_reg_boot (seit 1.6.7), aus dem uebergebenen
// Zustand raw(32).

#include "simlev_capi.h"
#include "research_core_impl.h"
#include "wrapper_core_impl.h"
#include <vector>
#include <cstring>

// seit 1.6.4: Laengen wie die Python-Huelle pruefen (bis 1.6.3 las der Kern bei zu kurzen Feldern dahinter)
static void need_len(R_xlen_t got, R_xlen_t want, const char* fn, const char* what) {
  if (got != want) sl::stop("%s: '%s' muss die Laenge %ld haben (hat %ld).", fn, what, (long) want, (long) got);
}

static SEXP proj_box_simplex_r(sl::NumVec v, sl::NumVec lo, sl::NumVec hi) {
  const int n = v.size();
  need_len(lo.size(), n, "proj_box_simplex", "lo");
  need_len(hi.size(), n, "proj_box_simplex", "hi");
  sl::NumVec out = sl::new_num(n);
  simlev::proj_box_simplex(v.begin(), lo.begin(), hi.begin(), n, out.begin());
  return out.sexp;
}

// ---------------------------------------------------------------------------
// .Call-Huellen (registriert in init.cpp; R-Seite in R/cores.R)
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

extern "C" SEXP C_min_cdar_core(SEXP s_R, SEXP s_alpha, SEXP s_lo, SEXP s_hi, SEXP s_iters) {
  return sl::call([&]() {
    sl::NumMat R = sl::num_mat(s_R);
    double alpha = sl::as_double(s_alpha);
    sl::NumVec lo = sl::num_vec(s_lo);
    sl::NumVec hi = sl::num_vec(s_hi);
    int iters = sl::as_int(s_iters);
    need_len(lo.size(), R.ncol(), "min_cdar_core", "lo"); need_len(hi.size(), R.ncol(), "min_cdar_core", "hi");
    return simlev::min_cdar_core(R, alpha, lo, hi, iters);
  });
}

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

// Baum-Welch-EM (simlev::hmm_em): X (Tn x d), k, mu (k x d), S (d x d x k als Vektor), A (k x k), Zahl der
// Iterationen, tol, ridge (d x d) -> NULL bei Fehler, sonst list(mu, S, A, p0, ll, filtered, smoothed, lB, iter)
extern "C" SEXP C_hmm_em_core(SEXP s_X, SEXP s_k, SEXP s_mu, SEXP s_S, SEXP s_A, SEXP s_n, SEXP s_tol, SEXP s_ridge) {
  return sl::call([&]() -> SEXP {
    sl::NumMat X = sl::num_mat(s_X);
    const int Tn = X.nrow(), d = X.ncol(), k = sl::as_int(s_k);
    sl::NumVec mu0 = sl::num_vec(s_mu), S0 = sl::num_vec(s_S), A0 = sl::num_vec(s_A), ridge = sl::num_vec(s_ridge);
    if (k < 1 || Tn < 1 || d < 1 || mu0.size() != (R_xlen_t) k * d || S0.size() != (R_xlen_t) d * d * k ||
        A0.size() != (R_xlen_t) k * k || ridge.size() != (R_xlen_t) d * d)
      sl::stop("hmm_em: Abmessungen passen nicht");
    sl::NumMat mu = sl::new_mat(k, d), A = sl::new_mat(k, k), filt = sl::new_mat(Tn, k), smooth = sl::new_mat(Tn, k),
               lB = sl::new_mat(Tn, k);
    sl::NumVec S = sl::new_num(S0.size()), p0 = sl::new_num(k);
    std::copy(mu0.begin(), mu0.end(), mu.ptr); std::copy(S0.begin(), S0.end(), S.ptr); std::copy(A0.begin(), A0.end(), A.ptr);
    double ll = 0.0;
    int iter = 0, abbruch = 0;
    if (simlev::hmm_em(Tn, d, k, X.ptr, mu.ptr, S.ptr, A.ptr, p0.ptr, sl::as_int(s_n), sl::as_double(s_tol), ridge.ptr,
                       &ll, filt.ptr, smooth.ptr, lB.ptr, &iter, &abbruch))
      return R_NilValue;
    return sl::named_list("mu", mu, "S", S, "A", A, "p0", p0, "ll", ll, "filtered", filt, "smoothed", smooth, "lB", lB,
                          "iter", iter, "abbruch", abbruch);
  });
}

// Zielplanung (simlev::goal_dp): R (S x K), grid, cf, goal, wmin, wmax, start_value, tie_score
// -> list(static, policy (horizon x ng, ganzzahlig), value (ng x (horizon + 1)), p_dp, collapsed)
extern "C" SEXP C_goal_dp(SEXP s_R, SEXP s_grid, SEXP s_cf, SEXP s_goal, SEXP s_wmin, SEXP s_wmax, SEXP s_sv,
                          SEXP s_tie) {
  return sl::call([&]() -> SEXP {
    sl::NumMat R = sl::num_mat(s_R);
    sl::NumVec grid = sl::num_vec(s_grid), cf = sl::num_vec(s_cf), tie = sl::num_vec(s_tie);
    const int S = R.nrow(), K = R.ncol(), ng = (int) grid.size(), h = (int) cf.size();
    if (S < 1 || K < 1 || ng < 2 || h < 1 || tie.size() != K) sl::stop("goal_dp: Abmessungen passen nicht");
    sl::NumVec stat = sl::new_num(K);
    sl::NumMat value = sl::new_mat(ng, h + 1);
    // seit 1.6.4 ueber sl::alloc (Groesse h x ng vom Aufrufer) und dim unter rcall wie sl::new_mat
    SEXP pol = sl::alloc(INTSXP, (R_xlen_t) h * (R_xlen_t) ng);
    sl::rcall([&]() {
      SEXP dim = PROTECT(Rf_allocVector(INTSXP, 2));
      INTEGER(dim)[0] = h;
      INTEGER(dim)[1] = ng;
      Rf_setAttrib(pol, R_DimSymbol, dim);
      UNPROTECT(1);
      return R_NilValue;
    });
    double p_dp = 0.0;
    const int64_t nc = simlev::goal_dp(S, K, R.ptr, ng, grid.ptr, h, cf.ptr, sl::as_double(s_goal), sl::as_double(s_wmin),
                                       sl::as_double(s_wmax), sl::as_double(s_sv), tie.ptr, stat.ptr, INTEGER(pol),
                                       value.ptr, &p_dp);
    if (nc < 0) sl::stop("goal_dp: Fehler der Normalverteilung");
    return sl::named_list("static", stat, "policy", pol, "value", value, "p_dp", p_dp, "collapsed", (int) nc);
  });
}

// CSCV (simlev::pbo_cscv): B (5 Blocksummen S x N hintereinander), T (5 x N Spaltensummen), combos (S/2 x C,
// ganzzahlig), half, metric (0 sharpe, 1 sortino, 2 geometric, 3 mean), S, N -> list(lambda, is_best, oos_best, oos_median)
extern "C" SEXP C_pbo_cscv(SEXP s_B, SEXP s_T, SEXP s_combos, SEXP s_half, SEXP s_metric, SEXP s_S, SEXP s_N) {
  return sl::call([&]() -> SEXP {
    sl::NumVec B = sl::num_vec(s_B), T = sl::num_vec(s_T);
    sl::IntVec cb = sl::int_vec(s_combos);
    const int S = sl::as_int(s_S), N = sl::as_int(s_N);
    if (S < 2 || S % 2 || N < 1 || B.size() != (R_xlen_t) 5 * S * N || T.size() != (R_xlen_t) 5 * N || cb.size() % (S / 2))
      sl::stop("pbo_cscv: Abmessungen passen nicht");
    const int C = (int) (cb.size() / (S / 2));
    for (R_xlen_t i = 0; i < cb.size(); i++) if (cb[i] < 1 || cb[i] > S) sl::stop("pbo_cscv: Block ausserhalb 1..%d", S);
    // seit 1.6.4: metric 0 bis 3 wie die Julia-Huelle (bis 1.6.3 rechnete ein anderer Wert still wie "mean")
    if (sl::as_int(s_metric) < 0 || sl::as_int(s_metric) > 3) sl::stop("pbo_cscv: metric muss 0, 1, 2 oder 3 sein");
    sl::NumVec lam = sl::new_num(C), isb = sl::new_num(C), oosb = sl::new_num(C), oosm = sl::new_num(C);
    simlev::pbo_cscv(S, N, C, B.ptr, T.ptr, cb.ptr, sl::as_double(s_half), sl::as_int(s_metric), lam.ptr, isb.ptr, oosb.ptr,
                     oosm.ptr);
    return sl::named_list("lambda", lam, "is_best", isb, "oos_best", oosb, "oos_median", oosm);
  });
}

// NAV eines Fonds-Wrappers (simlev::wrapper_nav_core): G, day, yr (ganzzahlig), fee, pf, S, d0
// -> list(bad (0 = ok, sonst erster Tag 1-basiert), nav, gross, fee, perf_fee, perf_paid, hwm)
extern "C" SEXP C_wrapper_nav_core(SEXP s_G, SEXP s_day, SEXP s_yr, SEXP s_fee, SEXP s_pf, SEXP s_S, SEXP s_d0) {
  return sl::call([&]() -> SEXP {
    sl::NumVec G = sl::num_vec(s_G), day = sl::num_vec(s_day);
    sl::IntVec yi = sl::int_vec(s_yr);
    const R_xlen_t n = G.size();
    if (day.size() != n || yi.size() != n) sl::stop("wrapper_nav_core: Abmessungen passen nicht");
    std::vector<int64_t> yr((std::size_t) n);
    for (R_xlen_t i = 0; i < n; i++) yr[i] = yi[i];
    sl::NumVec nav = sl::new_num(n), gross = sl::new_num(n), fee = sl::new_num(n), acc = sl::new_num(n),
               paid = sl::new_num(n), hwm = sl::new_num(n);
    const int64_t bad = simlev::wrapper_nav_core(n, G.ptr, day.ptr, yr.data(), sl::as_double(s_fee), sl::as_double(s_pf),
                                                 sl::as_double(s_S), sl::as_double(s_d0), nav.ptr, gross.ptr, fee.ptr,
                                                 acc.ptr, paid.ptr, hwm.ptr);
    return sl::named_list("bad", (double) (bad + 1), "nav", nav, "gross", gross, "fee", fee, "perf_fee", acc,
                          "perf_paid", paid, "hwm", hwm);
  });
}

extern "C" SEXP C_roll_mean_core(SEXP s_x, SEXP s_n) {
  return sl::call([&]() {
    sl::NumVec x = sl::num_vec(s_x);
    int n = sl::as_int(s_n);
    return simlev::roll_mean_core(x, n);
  });
}

// Rollierendes Maximum (seit 1.6.3, research_core_impl.h roll_max_core): x double (NaN/NA zaehlen als -Inf),
// w >= 1 (Fenster), zero 0 (R: erstes Auftreten) bzw. 1 (-0 < +0); Ergebnis double wie x
extern "C" SEXP C_roll_max_core(SEXP s_x, SEXP s_w, SEXP s_zero) {
  return sl::call([&]() {
    sl::NumVec x = sl::num_vec(s_x);
    const double w = sl::as_double(s_w);
    const int zero = sl::as_int(s_zero);
    if (!(w >= 1)) sl::stop("roll_max_core: Fenster muss >= 1 sein");
    sl::NumVec out = sl::new_num(x.len);
    if (simlev::roll_max_core(x.len, x.ptr, w >= 9.0e18 ? INT64_MAX : (int64_t) w, zero, out.ptr) != 0)
      sl::stop("roll_max_core: zero muss 0 oder 1 sein");
    return out.sexp;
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

extern "C" SEXP C_roll_cov_core(SEXP s_x, SEXP s_y, SEXP s_n) {
  return sl::call([&]() {
    sl::NumVec x = sl::num_vec(s_x);
    sl::NumVec y = sl::num_vec(s_y);
    int n = sl::as_int(s_n);
    need_len(y.size(), x.size(), "roll_cov_core", "y");   // seit 1.6.4
    return simlev::roll_cov_core(x, y, n);
  });
}

// Hilfskerne seit 1.6.5 (simlev::research_vec): op, x, par (double), nout -> double-Vektor der Laenge nout; seit 1.6.7
// gibt der Kern Warnungen der Verteilungsbausteine im Kontext zurueck (Ausgabe danach wie finish in huelle_r.h)
extern "C" SEXP C_research_vec(SEXP s_op, SEXP s_x, SEXP s_par, SEXP s_nout) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  SEXP res = sl::call([&]() -> SEXP {
    sl::NumVec x = sl::num_vec(s_x), par = sl::num_vec(s_par);
    const int op = sl::as_int(s_op);
    const double nd = sl::as_double(s_nout);
    if (!(nd >= 0) || nd > 4.5e15) sl::stop("research_vec: nout ungueltig");
    const R_xlen_t nout = (R_xlen_t) nd;
    sl::NumVec out = sl::new_num(nout);
    if (!simlev::research_vec(op, (int64_t) x.size(), x.ptr, (int64_t) par.size(), par.ptr, (int64_t) nout, out.ptr, &cx))
      sl::stop("research_vec: Abmessungen passen nicht (op %d)", op);
    return out.sexp;
  });
  if (cx.n_warn) {
    PROTECT(res);
    for (int i = 0; i < cx.n_warn; i++) Rf_warningcall(R_NilValue, "%s", cx.warn[i]);
    UNPROTECT(1);
  }
  return res;
}

// ---------------------------------------------------------------------------
// Seit 1.6.7: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression (research_core_impl.h).
// Zufallszustand raw(32) wie die slc-Huellen (huelle_r.h): Rechnung auf einer Kopie, Rueckgabe list(Ergebnis, Zustand)
// nur bei Erfolg (R-Seite .sl_draw). Warnungen des Kontexts nach der Rechnung wie C_research_vec.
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

// sharpe_test bis vor die Ziehungen: ra, rb (T), day (gemeinsame Perioden-Enddaten, sonst numeric(0)), par = (ppy oder NA,
// method 0/1, stud, kern 1/2, prew, block oder NA, regel, ident) -> list(out 9, aux 4, block, fertig, code, flags)
extern "C" SEXP C_sharpe_delta(SEXP s_ra, SEXP s_rb, SEXP s_day, SEXP s_par) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  SEXP res = sl::call([&]() -> SEXP {
    sl::NumVec ra = sl::num_vec(s_ra), rb = sl::num_vec(s_rb), day = sl::num_vec(s_day), par = sl::num_vec(s_par);
    if (rb.size() != ra.size() || par.size() != 8) sl::stop("sharpe_delta: Abmessungen passen nicht");
    sl::NumVec out = sl::new_num(9), aux = sl::new_num(4);
    double blk = 0.0;
    int fertig = 0, code = 0, flags = 0;
    if (!simlev::sharpe_delta((int64_t) ra.size(), ra.ptr, rb.ptr, (int64_t) day.size(), day.ptr, par[0], (int) par[1],
                              (int) par[2], (int) par[3], (int) par[4], par[5], (int) par[6], (int) par[7], out.ptr, aux.ptr,
                              &blk, &fertig, &code, &flags, &cx))
      sl::stop("interner Fehler: sharpe_delta");
    return sl::named_list("out", out, "aux", aux, "block", blk, "fertig", fertig, "code", code, "flags", flags);
  });
  return warn_ctx(res, cx);
}

// planning_goal, Vorwaertssimulation (seit 1.6.7, simlev::goal_forward): state, R (S x K), grid (ng), cf (horizon), policy
// (horizon x ng, ganzzahlig), par = (start, goal, wmin, n_sim, p_dp) -> list(list(terminal, choice (horizon x n_sim,
// ganzzahlig), success (logisch), kz (p_sim, se, tol), warn), Zustand)
extern "C" SEXP C_goal_forward(SEXP state, SEXP s_R, SEXP s_grid, SEXP s_cf, SEXP s_pol, SEXP s_par) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  SEXP res = sl::call([&]() -> SEXP {
    sl_rng r;
    rng_get(state, &r);
    sl::NumMat R = sl::num_mat(s_R);
    sl::NumVec grid = sl::num_vec(s_grid), cf = sl::num_vec(s_cf), par = sl::num_vec(s_par);
    sl::IntVec pol = sl::int_vec(s_pol);
    const int64_t S = R.nrow(), K = R.ncol(), ng = grid.size(), h = cf.size();
    if (par.size() != 5 || !(par[3] >= 1) || pol.size() != (R_xlen_t) (h * ng)) sl::stop("goal_forward: Abmessungen passen nicht");
    const int64_t n_sim = (int64_t) par[3];
    sl::NumVec term = sl::new_num((R_xlen_t) n_sim), kz = sl::new_num(3);
    SEXP ch = sl::alloc(INTSXP, (R_xlen_t) (h * n_sim));
    SEXP su = sl::alloc(LGLSXP, (R_xlen_t) n_sim);
    sl::rcall([&]() {
      SEXP dim = PROTECT(Rf_allocVector(INTSXP, 2));
      INTEGER(dim)[0] = (int) h;
      INTEGER(dim)[1] = (int) n_sim;
      Rf_setAttrib(ch, R_DimSymbol, dim);
      UNPROTECT(1);
      return R_NilValue;
    });
    int warn = 0;
    if (!simlev::goal_forward(S, K, R.ptr, ng, grid.ptr, h, cf.ptr, pol.ptr, par[0], par[1], par[2], n_sim, par[4], &r,
                              term.ptr, INTEGER(ch), LOGICAL(su), kz.ptr, &warn, &cx))
      sl::stop("interner Fehler: goal_forward%s%s", cx.msg[0] ? ": " : "", cx.msg);
    return rng_pair(sl::named_list("terminal", term, "choice", ch, "success", su, "kz", kz, "warn", warn), &r);
  });
  return warn_ctx(res, cx);
}

// sharpe_test, Wiederholungen: state, ra, rb, par = (stud, block, B, regel, d0, se, z, ppy) -> list(list(out 9, n_bad), Zustand)
extern "C" SEXP C_sharpe_boot(SEXP state, SEXP s_ra, SEXP s_rb, SEXP s_par) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  SEXP res = sl::call([&]() -> SEXP {
    sl_rng r;
    rng_get(state, &r);
    sl::NumVec ra = sl::num_vec(s_ra), rb = sl::num_vec(s_rb), par = sl::num_vec(s_par);
    if (rb.size() != ra.size() || par.size() != 8 || !(par[2] >= 0)) sl::stop("sharpe_boot: Abmessungen passen nicht");
    sl::NumVec out = sl::new_num(9);
    int64_t nbad = 0;
    if (!simlev::sharpe_boot((int64_t) ra.size(), ra.ptr, rb.ptr, (int) par[0], par[1], (int64_t) par[2], par.ptr + 4,
                             (int) par[3], &r, out.ptr, &nbad, &cx))
      sl::stop("interner Fehler: sharpe_boot%s%s", cx.msg[0] ? ": " : "", cx.msg);
    return rng_pair(sl::named_list("out", out, "n_bad", (double) nbad), &r);
  });
  return warn_ctx(res, cx);
}

// overfit_reality_check: state, R (T x K), b (T), par = (block oder NA, B) -> list(list(fbar, p 4, best, block), Zustand)
extern "C" SEXP C_reality_check(SEXP state, SEXP s_R, SEXP s_b, SEXP s_par) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  SEXP res = sl::call([&]() -> SEXP {
    sl_rng r;
    rng_get(state, &r);
    sl::NumMat R = sl::num_mat(s_R);
    sl::NumVec b = sl::num_vec(s_b), par = sl::num_vec(s_par);
    if (b.size() != R.nrow() || par.size() != 2 || !(par[1] >= 0)) sl::stop("reality_check: Abmessungen passen nicht");
    sl::NumVec fbar = sl::new_num(R.ncol()), p = sl::new_num(4);
    int32_t best = 0;
    double blk = 0.0;
    if (!simlev::reality_check(R.nrow(), R.ncol(), R.begin(), b.ptr, par[0], (int64_t) par[1], &r, fbar.ptr, p.ptr, &best,
                               &blk, &cx))
      sl::stop("interner Fehler: reality_check%s%s", cx.msg[0] ? ": " : "", cx.msg);
    return rng_pair(sl::named_list("fbar", fbar, "p", p, "best", (int) best, "block", blk), &r);
  });
  return warn_ctx(res, cx);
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
    if (!simlev::tail_reg_boot(n, p, y.ptr, X1.begin(), nq, tau.ptr, est.ptr, par[0], (int64_t) par[1], &r, se.ptr, lo.ptr,
                               hi.ptr, &nf, &cx))
      sl::stop("interner Fehler: tail_reg_boot%s%s", cx.msg[0] ? ": " : "", cx.msg);
    return rng_pair(sl::named_list("se", se, "lo", lo, "hi", hi, "n_failed", (double) nf), &r);
  });
  return warn_ctx(res, cx);
}

// tail_covar, Bootstrap (seit 1.6.7): state, ys (n), Xa (n x na), M (n x m oder 0 Spalten), par = (q, block, B)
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
    if (!simlev::covar_boot(n, na, m, ys.ptr, Xa.begin(), M.begin(), par[0], par[1], (int64_t) par[2], &r, out.ptr, &cx))
      sl::stop("interner Fehler: tail_covar_boot%s%s", cx.msg[0] ? ": " : "", cx.msg);
    return rng_pair(sl::named_list("out", out), &r);
  });
  return warn_ctx(res, cx);
}

// .opt_core ab fertiger Kovarianz (seit 1.6.7): R (T x N), S (N x N), mu (N in Prozent oder NULL), lo, hi (N), budget (N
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
    if (!simlev::opt_weights(R.nrow(), N, R.begin(), S.begin(), par[0], mu, (int) par[1], lo.ptr, hi.ptr, par[2], par[3], bu,
                             par[4], (int) par[5], (int) par[6], w.ptr, &code, nw, &info, &cx))
      sl::stop("interner Fehler: opt_weights%s%s", cx.msg[0] ? ": " : "", cx.msg);
    for (int i = 0; i < 8; ++i) warn.ptr[i] = (double) nw[i];
    return sl::named_list("w", w, "code", code, "warn", warn, "info", info, "msg", code == 4 ? cx.msg : "");
  });
}

// portfolio_frontier ab S (seit 1.6.7): R (T x N), S (N x N), lo, hi (N), par = (ppy, n, risk_free)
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
    if (!simlev::frontier(R.nrow(), N, R.begin(), S.begin(), par[0], lo.ptr, hi.ptr, n, par[2], W.begin(), ret.ptr, vol.ptr,
                          sh.ptr, keep.data(), m.ptr, av.ptr, &nneg, &code, &cx))
      sl::stop("interner Fehler: frontier%s%s", cx.msg[0] ? ": " : "", cx.msg);
    std::vector<int> kv(keep.begin(), keep.end());
    return sl::named_list("W", W, "ret", ret, "vol", vol, "sharpe", sh, "keep", kv, "m", m, "avol", av, "nneg", (double) nneg,
                          "code", code, "msg", code == 4 ? cx.msg : "");
  });
}

// overfit_walk_forward, Fenster (seit 1.6.7, simlev::wf_windows; zaehlen und fuellen in einem Aufruf): R (n x N), day (n),
// cols (N, ganzzahlig), nb_ptr (nres + 1) und nb_idx oder NULL, par = (train, test, step, anchored, metric, corr, nres,
// tol, regel, art) -> list(rows (nw x 3), sel, val (nw x 8), n_flat, n_val, tl (N, 0/1), code, wo)
extern "C" SEXP C_wf_windows(SEXP s_R, SEXP s_day, SEXP s_cols, SEXP s_ptr, SEXP s_idx, SEXP s_par) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  SEXP res = sl::call([&]() -> SEXP {
    sl::NumMat R = sl::num_mat(s_R);
    sl::NumVec day = sl::num_vec(s_day), par = sl::num_vec(s_par);
    sl::IntVec cols = sl::int_vec(s_cols);
    const int64_t n = R.nrow(), N = R.ncol();
    if (day.size() != n || cols.size() != N || par.size() != 10) sl::stop("wf_windows: Abmessungen passen nicht");
    std::vector<int64_t> ptr;
    const int32_t* idx = nullptr;
    sl::IntVec iv;
    if (!Rf_isNull(s_ptr)) {
      sl::NumVec pv = sl::num_vec(s_ptr);
      iv = sl::int_vec(s_idx);
      if (pv.size() != (R_xlen_t) par[6] + 1) sl::stop("wf_windows: Abmessungen passen nicht");
      ptr.assign(pv.begin(), pv.end());
      if (ptr.back() > (int64_t) iv.size()) sl::stop("wf_windows: Abmessungen passen nicht");
      idx = iv.ptr;
    }
    const int64_t* pp = ptr.empty() ? nullptr : ptr.data();
    int64_t nw = 0, nf = 0, nv = 0, wo = 0;
    int code = 0;
    std::vector<unsigned char> tl((size_t) N);
    auto kern = [&](int32_t* rows, int32_t* sel, double* val) {
      return simlev::wf_windows(n, N, R.begin(), day.ptr, par[0], par[1], par[2], (int) par[3], (int) par[4], (int) par[5],
                                (int64_t) par[6], cols.ptr, pp, idx, par[7], (int) par[8], (int) par[9], &nw, rows, sel, val,
                                &nf, &nv, tl.data(), &code, &wo, &cx);
    };
    if (!kern(nullptr, nullptr, nullptr)) sl::stop("interner Fehler: wf_windows");
    const int64_t cap = nw;
    std::vector<int> rows((size_t) (3 * cap)), sel((size_t) cap);
    sl::NumVec val = sl::new_num((R_xlen_t) (8 * cap));
    if (cap > 0 && !kern(rows.data(), sel.data(), val.ptr)) sl::stop("interner Fehler: wf_windows");
    if (cap == 0) nw = 0;
    std::vector<int> tv(tl.begin(), tl.end());
    return sl::named_list("rows", rows, "sel", sel, "val", val, "nw", (double) nw, "cap", (double) cap, "n_flat", (double) nf,
                          "n_val", (double) nv, "tl", tv, "code", code, "wo", (double) wo);
  });
  return warn_ctx(res, cx);
}

// overfit_walk_forward, Reihen und Zusammenfassung (seit 1.6.7, simlev::wf_series): R (n x N), day (n), rows (nw x 3),
// sel (nw), val (nw x 8) -> list(trow, series (m x 3 spaltenweise), hind, cagr (3), yrs, smry (5))
extern "C" SEXP C_wf_series(SEXP s_R, SEXP s_day, SEXP s_rows, SEXP s_sel, SEXP s_val) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  SEXP res = sl::call([&]() -> SEXP {
    sl::NumMat R = sl::num_mat(s_R);
    sl::NumVec day = sl::num_vec(s_day), val = sl::num_vec(s_val);
    sl::IntVec rows = sl::int_vec(s_rows), sel = sl::int_vec(s_sel);
    const int64_t n = R.nrow(), N = R.ncol(), nw = sel.size();
    if (day.size() != n || rows.size() != 3 * nw || val.size() != 8 * nw) sl::stop("wf_series: Abmessungen passen nicht");
    std::vector<int32_t> trow((size_t) n);
    std::vector<double> ser((size_t) (3 * n));
    sl::NumVec cagr = sl::new_num(3), smry = sl::new_num(5);
    int64_t m = 0;
    int32_t h = 0;
    double yrs = 0.0;
    if (!simlev::wf_series(n, N, R.begin(), day.ptr, nw, rows.ptr, sel.ptr, val.ptr, &m, trow.data(), ser.data(), &h,
                           cagr.ptr, &yrs, smry.ptr, &cx))
      sl::stop("interner Fehler: wf_series");
    std::vector<int> tr(trow.begin(), trow.begin() + m);
    sl::NumVec se = sl::new_num((R_xlen_t) (3 * m));
    for (int64_t i = 0; i < 3 * m; ++i) se.ptr[i] = ser[(size_t) i];
    return sl::named_list("trow", tr, "series", se, "hind", (int) h, "cagr", cagr, "yrs", yrs, "smry", smry);
  });
  return warn_ctx(res, cx);
}
