/* r/src/b_pla.cpp -- .Call-Hüllen des Bereichs PLA (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_por_research.h"
#include <vector>
#include <cstring>

// ---------------------------------------------------------------------------
// .Call-Huellen (registriert in init.cpp; R-Seite in R/pla_cores.R)
// ---------------------------------------------------------------------------

// 64-Bit-Groesse als int (Abmessung eines R-Objekts, kleine Anzahl): Bereich [0, 2^31 - 1], sonst Meldung
static int int_n(int64_t v, const char* fn, const char* arg) {
  if (v < 0 || v > 2147483647)
    sl::stop("interner Fehler: %s: %s = %lld außerhalb [0, 2147483647]", fn, arg, (long long) v);
  return (int) v;
}

// Zielplanung (simlev::goal_dp): R (S x K), grid, cf, goal, wmin, wmax, start_value, tie_score
// -> list(static, policy (horizon x ng, ganzzahlig), value (ng x (horizon + 1)), p_dp, collapsed)
extern "C" SEXP C_goal_dp(SEXP s_R, SEXP s_grid, SEXP s_cf, SEXP s_goal, SEXP s_wmin, SEXP s_wmax, SEXP s_sv,
                          SEXP s_tie) {
  return sl::call([&]() -> SEXP {
    sl::NumMat R = sl::num_mat(s_R);
    sl::NumVec grid = sl::num_vec(s_grid), cf = sl::num_vec(s_cf), tie = sl::num_vec(s_tie);
    const int64_t S = R.nrow();
    const int K = R.ncol(), ng = int_n(grid.size(), "goal_dp", "ng"), h = int_n(cf.size(), "goal_dp", "h");
    if (S < 1 || K < 1 || ng < 2 || h < 1 || tie.size() != K) sl::stop("goal_dp: Abmessungen passen nicht");
    sl::NumVec stat = sl::new_num(K);
    sl::NumMat value = sl::new_mat(ng, int_n((int64_t) h + 1, "goal_dp", "h + 1"));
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
    const int64_t nc = simlev::goal_dp(S, K, (int64_t) XLENGTH(R.sexp), R.ptr, ng, grid.ptr, h, cf.ptr,
                                       sl::as_double(s_goal), sl::as_double(s_wmin), sl::as_double(s_wmax),
                                       sl::as_double(s_sv), (int64_t) tie.size(), tie.ptr, stat.ptr,
                                       (int64_t) XLENGTH(pol), INTEGER(pol), (int64_t) XLENGTH(value.sexp), value.ptr,
                                       &p_dp);
    if (nc < 0) sl::stop("goal_dp: Fehler der Normalverteilung");
    return sl::named_list("static", stat, "policy", pol, "value", value, "p_dp", p_dp, "collapsed", (int) nc);
  });
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression (slk_por_research.h).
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

// planning_goal, Vorwaertssimulation (seit 1.7.0, simlev::goal_forward): state, R (S x K), grid (ng), cf (horizon), policy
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
    // Spaltenzahl von choice (R-Matrix): n_sim und h als int
    if (!(par[3] < 2147483648.0))
      sl::stop("interner Fehler: goal_forward: n_sim = %.17g außerhalb [1, 2147483647]", par[3]);
    const int64_t n_sim = (int64_t) par[3];
    const int hi = int_n(h, "goal_forward", "h"), ni = int_n(n_sim, "goal_forward", "n_sim");
    sl::NumVec term = sl::new_num((R_xlen_t) n_sim), kz = sl::new_num(3);
    SEXP ch = sl::alloc(INTSXP, (R_xlen_t) (h * n_sim));
    SEXP su = sl::alloc(LGLSXP, (R_xlen_t) n_sim);
    sl::rcall([&]() {
      SEXP dim = PROTECT(Rf_allocVector(INTSXP, 2));
      INTEGER(dim)[0] = hi;
      INTEGER(dim)[1] = ni;
      Rf_setAttrib(ch, R_DimSymbol, dim);
      UNPROTECT(1);
      return R_NilValue;
    });
    int warn = 0;
    if (!simlev::goal_forward(S, K, (int64_t) XLENGTH(R.sexp), R.ptr, ng, grid.ptr, h, cf.ptr, (int64_t) pol.size(),
                              pol.ptr, par[0], par[1], par[2], n_sim, par[4], &r, term.ptr, (int64_t) XLENGTH(ch),
                              INTEGER(ch), LOGICAL(su), (int64_t) kz.size(), kz.ptr, &warn, &cx))
      sl::stop("interner Fehler: goal_forward%s%s", cx.msg[0] ? ": " : "", cx.msg);
    return rng_pair(sl::named_list("terminal", term, "choice", ch, "success", su, "kz", kz, "warn", warn), &r);
  });
  return warn_ctx(res, cx);
}
