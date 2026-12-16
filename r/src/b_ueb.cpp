/* r/src/b_ueb.cpp -- .Call-Hüllen des Bereichs UEB (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_por_research.h"
#include <vector>
#include <cstring>

// ---------------------------------------------------------------------------
// .Call-Huellen (registriert in init.cpp; R-Seite in R/ueb_cores.R)
// ---------------------------------------------------------------------------

// CSCV (simlev::pbo_cscv): B (5 Blocksummen S x N hintereinander), T (5 x N Spaltensummen), combos (S/2 x C,
// ganzzahlig), half, metric (0 sharpe, 1 sortino, 2 geometric, 3 mean), S, N -> list(lambda, is_best, oos_best, oos_median)
extern "C" SEXP C_pbo_cscv(SEXP s_B, SEXP s_T, SEXP s_combos, SEXP s_half, SEXP s_metric, SEXP s_S, SEXP s_N) {
  return sl::call([&]() -> SEXP {
    sl::NumVec B = sl::num_vec(s_B), T = sl::num_vec(s_T);
    sl::IntVec cb = sl::int_vec(s_combos);
    const int S = sl::as_int(s_S), N = sl::as_int(s_N);
    if (S < 2 || S % 2 || N < 1 || B.size() != (R_xlen_t) 5 * S * N || T.size() != (R_xlen_t) 5 * N || cb.size() % (S / 2))
      sl::stop("pbo_cscv: Abmessungen passen nicht");
    const int64_t C = (int64_t) (cb.size() / (S / 2));
    for (R_xlen_t i = 0; i < cb.size(); i++) if (cb[i] < 1 || cb[i] > S) sl::stop("pbo_cscv: Block ausserhalb 1..%d", S);
    // seit 1.6.4: metric 0 bis 3 wie die Julia-Huelle (bis 1.6.3 rechnete ein anderer Wert still wie "mean")
    if (sl::as_int(s_metric) < 0 || sl::as_int(s_metric) > 3) sl::stop("pbo_cscv: metric muss 0, 1, 2 oder 3 sein");
    sl::NumVec lam = sl::new_num(C), isb = sl::new_num(C), oosb = sl::new_num(C), oosm = sl::new_num(C);
    simlev::pbo_cscv(S, N, C, (int64_t) B.size(), B.ptr, (int64_t) T.size(), T.ptr, (int64_t) cb.size(), cb.ptr,
                     sl::as_double(s_half), sl::as_int(s_metric), lam.ptr, isb.ptr, oosb.ptr, oosm.ptr);
    return sl::named_list("lambda", lam, "is_best", isb, "oos_best", oosb, "oos_median", oosm);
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
    // ganzzahlige Steuerwerte erst nach der Bereichspruefung des Kerns umwandeln (falsch: interner Fehler)
    static const char* fn = "sharpe_delta";
    const int method = simlev::por_par_int_(fn, "par[1]", par[1], 0, 1);
    const int stud = simlev::por_par_int_(fn, "par[2]", par[2], 0, 1);
    const int kern = simlev::por_par_int_(fn, "par[3]", par[3], 1, 2);
    const int prew = simlev::por_par_int_(fn, "par[4]", par[4], 0, 1);
    const int regel = simlev::por_par_int_(fn, "par[6]", par[6], 0, 1);
    const int ident = simlev::por_par_int_(fn, "par[7]", par[7], 0, 1);
    if (!simlev::sharpe_delta((int64_t) ra.size(), ra.ptr, (int64_t) rb.size(), rb.ptr, (int64_t) day.size(), day.ptr,
                              par[0], method, stud, kern, prew, par[5], regel, ident, (int64_t) out.size(), out.ptr,
                              (int64_t) aux.size(), aux.ptr, &blk, &fertig, &code, &flags, &cx))
      sl::stop("interner Fehler: sharpe_delta");
    return sl::named_list("out", out, "aux", aux, "block", blk, "fertig", fertig, "code", code, "flags", flags);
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
    static const char* fn = "sharpe_boot";
    const int stud = simlev::por_par_int_(fn, "par[0]", par[0], 0, 1);
    const int regel = simlev::por_par_int_(fn, "par[3]", par[3], 0, 1);
    const int64_t B = simlev::ueb_par_i64_(fn, "par[2]", par[2], 0, 9007199254740992.0);
    if (!simlev::sharpe_boot((int64_t) ra.size(), ra.ptr, (int64_t) rb.size(), rb.ptr, stud, par[1], B,
                             (int64_t) par.size() - 4, par.ptr + 4, regel, &r, (int64_t) out.size(), out.ptr, &nbad,
                             &cx))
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
    const int64_t B = simlev::ueb_par_i64_("reality_check", "par[1]", par[1], 0, 9007199254740992.0);
    if (!simlev::reality_check(R.nrow(), R.ncol(), (int64_t) XLENGTH(R.sexp), R.begin(), (int64_t) b.size(), b.ptr,
                               par[0], B, &r, fbar.ptr, p.ptr, &best, &blk, &cx))
      sl::stop("interner Fehler: reality_check%s%s", cx.msg[0] ? ": " : "", cx.msg);
    return rng_pair(sl::named_list("fbar", fbar, "p", p, "best", (int) best, "block", blk), &r);
  });
  return warn_ctx(res, cx);
}

// overfit_walk_forward, Fenster (seit 1.7.0, simlev::wf_windows; zaehlen und fuellen in einem Aufruf): R (n x N), day (n),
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
      // Werte von nb_ptr ganzzahlig in [0, 2^53] vor der Umwandlung (falsch: interner Fehler)
      for (R_xlen_t i = 0; i < pv.size(); i++)
        simlev::ueb_par_i64_("wf_windows", "nb_ptr", pv[i], 0, 9007199254740992.0);
      if (pv.size() != (R_xlen_t) par[6] + 1) sl::stop("wf_windows: Abmessungen passen nicht");
      ptr.assign(pv.begin(), pv.end());
      if (!ptr.empty() && ptr.back() > (int64_t) iv.size()) sl::stop("wf_windows: Abmessungen passen nicht");
      idx = iv.ptr;
    }
    const int64_t* pp = ptr.empty() ? nullptr : ptr.data();
    int64_t nw = 0, nf = 0, nv = 0, wo = 0;
    int code = 0;
    std::vector<unsigned char> tl((size_t) N);
    // ganzzahlige Steuerwerte erst nach der Bereichspruefung des Kerns umwandeln (falsch: interner Fehler)
    static const char* fn = "wf_windows";
    const int anchored = simlev::por_par_int_(fn, "par[3]", par[3], 0, 1);
    const int metric = simlev::por_par_int_(fn, "par[4]", par[4], 0, 3);
    const int corr = simlev::por_par_int_(fn, "par[5]", par[5], 0, 2);
    const int regel = simlev::por_par_int_(fn, "par[8]", par[8], 0, 1);
    const int art = simlev::por_par_int_(fn, "par[9]", par[9], 0, 0);
    const int64_t nres = simlev::ueb_par_i64_(fn, "par[6]", par[6], 0, 9007199254740992.0);
    const int64_t n_idx = idx ? (int64_t) iv.size() : 0;
    auto kern = [&](int64_t cap, int32_t* rows, int32_t* sel, double* val) {
      return simlev::wf_windows(n, N, (int64_t) XLENGTH(R.sexp), R.begin(), (int64_t) day.size(), day.ptr, par[0],
                                par[1], par[2], anchored, metric, corr, nres, (int64_t) cols.size(), cols.ptr,
                                (int64_t) ptr.size(), pp, n_idx, idx, par[7], regel, art, &nw, 3 * cap, rows, cap, sel,
                                8 * cap, val, &nf, &nv, tl.data(), &code, &wo, &cx);
    };
    if (!kern(0, nullptr, nullptr, nullptr)) sl::stop("interner Fehler: wf_windows");
    const int64_t cap = nw;
    std::vector<int> rows((size_t) (3 * cap)), sel((size_t) cap);
    sl::NumVec val = sl::new_num((R_xlen_t) (8 * cap));
    if (cap > 0 && !kern(cap, rows.data(), sel.data(), val.ptr)) sl::stop("interner Fehler: wf_windows");
    if (cap == 0) nw = 0;
    std::vector<int> tv(tl.begin(), tl.end());
    return sl::named_list("rows", rows, "sel", sel, "val", val, "nw", (double) nw, "cap", (double) cap, "n_flat", (double) nf,
                          "n_val", (double) nv, "tl", tv, "code", code, "wo", (double) wo);
  });
  return warn_ctx(res, cx);
}

// overfit_walk_forward, Reihen und Zusammenfassung (seit 1.7.0, simlev::wf_series): R (n x N), day (n), rows (nw x 3),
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
    if (!simlev::wf_series(n, N, (int64_t) XLENGTH(R.sexp), R.begin(), (int64_t) day.size(), day.ptr, nw,
                           (int64_t) rows.size(), rows.ptr, (int64_t) sel.size(), sel.ptr, (int64_t) val.size(),
                           val.ptr, &m, trow.data(), (int64_t) ser.size(), ser.data(), &h, (int64_t) cagr.size(),
                           cagr.ptr, &yrs, (int64_t) smry.size(), smry.ptr, &cx))
      sl::stop("interner Fehler: wf_series");
    std::vector<int> tr(trow.begin(), trow.begin() + m);
    sl::NumVec se = sl::new_num((R_xlen_t) (3 * m));
    for (int64_t i = 0; i < 3 * m; ++i) se.ptr[i] = ser[(size_t) i];
    return sl::named_list("trow", tr, "series", se, "hind", (int) h, "cagr", cagr, "yrs", yrs, "smry", smry);
  });
  return warn_ctx(res, cx);
}

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_ueb_ana.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */
#include "b_gzu.h"   /* Zufallszustand raw(32), Paar list(Ergebnis, Zustand) */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* 64-Bit-Größe als int (Abmessung eines R-Objekts): Bereich [0, 2^31 - 1], sonst Meldung */
static int int_n(int64_t v, const char *fn, const char *arg)
{
    if (v < 0 || v > 2147483647)
        Rf_errorcall(R_NilValue, "interner Fehler: %s: %s = %lld außerhalb [0, 2147483647]", fn, arg, (long long) v);
    return (int) v;
}

/* Periodenrenditen -> Matrix G x N (ohne Namen) */
SEXP C_sl_ana_period_returns(SEXP R, SEXP last)
{
    sl_ctx cx;
    SEXP d = Rf_getAttrib(R, R_DimSymbol), out;
    R_xlen_t n, N, G, i;
    int64_t *l;
    int st;
    if (TYPEOF(R) != REALSXP || TYPEOF(d) != INTSXP || XLENGTH(d) != 2) bad("ana_period_returns: R");
    n = INTEGER(d)[0]; N = INTEGER(d)[1];
    if (TYPEOF(last) != INTSXP && TYPEOF(last) != REALSXP) bad("ana_period_returns: last");
    G = XLENGTH(last);
    l = (int64_t *) R_alloc((size_t) (G > 0 ? G : 1), sizeof(int64_t));
    for (i = 0; i < G; i++) l[i] = TYPEOF(last) == INTSXP ? (int64_t) INTEGER(last)[i] : (int64_t) REAL(last)[i];
    out = PROTECT(Rf_allocMatrix(REALSXP, int_n(G, "sl_ana_period_returns", "G"), (int) N));
    ctx_init(&cx);
    st = sl_ana_period_returns(&cx, n, N, (int64_t) XLENGTH(R), REAL(R), G, l, (int64_t) XLENGTH(out), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

} /* extern "C" */

#include "slc_ueb_bst.h"

extern "C" {

/* Richtung der Kennzahlen (1 = kleiner ist besser) */
SEXP C_sl_bst_richtung(SEXP metric, SEXP regel)
{
    if (TYPEOF(metric) != STRSXP) bad("richtung: metric");
    const int rg = int1_strict(regel, "richtung: regel");
    R_xlen_t n = XLENGTH(metric);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, n));
    for (R_xlen_t i = 0; i < n; i++)
        INTEGER(out)[i] = STRING_ELT(metric, i) == NA_STRING ? (rg == 1 ? 2 : 0)
                                                             : sl_bst_richtung(Rf_translateCharUTF8(STRING_ELT(metric, i)), rg);
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */

#include "slc_ueb_ps.h"

extern "C" {

static int64_t i64(SEXP x, const char *what)
{
    double v = num1(x, what);
    if (!(v >= 0 && v <= 4503599627370496.0) || v != (double) (int64_t) v) bad(what);
    return (int64_t) v;
}

/* Nachbarn als Liste ganzzahliger Vektoren (CSR: ptr n + 1, idx) */
static SEXP nb_list(int64_t n, const int64_t *ptr, const int32_t *idx, int64_t kk)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, (R_xlen_t) n));
    for (int64_t i = 0; i < n; i++) {
        const int64_t a = ptr ? ptr[i] : i * kk, m = ptr ? ptr[i + 1] - ptr[i] : kk;
        SEXP v = Rf_allocVector(INTSXP, (R_xlen_t) m);
        SET_VECTOR_ELT(out, (R_xlen_t) i, v);
        if (m) memcpy(INTEGER(v), idx + a, (size_t) m * sizeof(int32_t));
    }
    UNPROTECT(1);
    return out;
}

/* .ps_levels: list(Werte, integer-Typ von seq) */
SEXP C_sl_ps_levels(SEXP lower, SEXP upper, SEXP step, SEXP n, SEXP kind, SEXP integer, SEXP typ)
{
    sl_ctx cx;
    int64_t cnt = 0;
    int rint = 0, st;
    const double lo = num1(lower, "lower"), hi = num1(upper, "upper"), sp = num1(step, "step");
    const int k = (int) i64(kind, "kind"), ig = (int) i64(integer, "integer"), ty = (int) i64(typ, "typ");
    const int64_t nn = i64(n, "n");
    ctx_init(&cx);
    st = sl_ps_levels(&cx, lo, hi, sp, nn, k, ig, ty, 0, 0, NULL, &cnt, &rint);
    finish(&cx, st, 0);
    const int64_t cap = cnt;
    double *buf = (double *) R_alloc((size_t) (cnt > 0 ? cnt : 1), sizeof(double));
    ctx_init(&cx);
    st = sl_ps_levels(&cx, lo, hi, sp, nn, k, ig, ty, 0, cap, buf, &cnt, &rint);
    finish(&cx, st, 0);
    SEXP out = PROTECT(Rf_allocVector(VECSXP, 2));
    SEXP v = Rf_allocVector(REALSXP, (R_xlen_t) cnt);
    SET_VECTOR_ELT(out, 0, v);
    if (cnt) memcpy(REAL(v), buf, (size_t) cnt * sizeof(double));
    SET_VECTOR_ELT(out, 1, Rf_ScalarLogical(rint));
    UNPROTECT(1);
    return out;
}

/* .ps_map: Werte (kind 1, 2) bzw. Stellen 1..L (kind 0) */
SEXP C_sl_ps_map(SEXP u, SEXP kind, SEXP L, SEXP lower, SEXP upper, SEXP integer)
{
    sl_ctx cx;
    need_real(u, "u");
    const R_xlen_t m = XLENGTH(u);
    SEXP out = PROTECT(Rf_allocVector(REALSXP, m));
    ctx_init(&cx);
    int st = sl_ps_map(&cx, (int64_t) m, REAL(u), (int) i64(kind, "kind"), i64(L, "L"), num1(lower, "lower"),
                       num1(upper, "upper"), (int) i64(integer, "integer"), 1, REAL(out));   /* Regel 1 seit 1.7.0 */
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Zufallszahlen des Versuchsplans: list(U (m x p), Zustand) */
SEXP C_sl_ps_lhs(SEXP state, SEXP m, SEXP p, SEXP lhs)
{
    sl_rng r;
    sl_ctx cx;
    const int64_t mm = i64(m, "m"), pp = i64(p, "p");
    if (pp > 2147483647) bad("p");
    get_state(state, &r);
    SEXP U = PROTECT(Rf_allocMatrix(REALSXP, int_n(mm, "sl_ps_lhs", "m"), (int) pp));
    ctx_init(&cx);
    int st = sl_ps_lhs(&cx, &r, mm, (int) pp, lgl1(lhs, "lhs"), (int64_t) XLENGTH(U), REAL(U));
    finish(&cx, st, 1);
    SEXP res = pair(U, &r);
    UNPROTECT(1);
    return res;
}

/* Rasternachbarn: L integer n x d (0 = fehlende Stufe), nl Stufenzahlen, radius -> Liste je Punkt */
SEXP C_sl_ps_nb_grid(SEXP L, SEXP nl, SEXP radius)
{
    sl_ctx cx;
    if (TYPEOF(L) != INTSXP || !Rf_isMatrix(L)) bad("L");
    need_real(nl, "nl");
    const int64_t n = Rf_nrows(L), d = Rf_ncols(L);
    if (XLENGTH(nl) != d || d < 1 || d > 2147483647) bad("nl");
    int64_t *nlv = (int64_t *) R_alloc((size_t) d, sizeof(int64_t));
    /* Stufenzahlen ganzzahlig in [0, 2^52] vor der Umwandlung (NaN, Inf oder zu groß: interner Fehler) */
    for (int64_t j = 0; j < d; j++) {
        const double v = REAL(nl)[j];
        if (!(v >= 0 && v <= 4503599627370496.0) || v != (double) (int64_t) v) bad("nl");
        nlv[j] = (int64_t) v;
    }
    int64_t *ptr = (int64_t *) R_alloc((size_t) n + 1, sizeof(int64_t));
    const double rad = num1(radius, "radius");
    ctx_init(&cx);
    int st = sl_ps_neighbours_grid(&cx, n, (int) d, (int64_t) XLENGTH(L), (const int32_t *) INTEGER(L), d, nlv, rad,
                                   n + 1, ptr, 0, NULL);
    finish(&cx, st, 0);
    const int64_t ni = ptr[n] > 0 ? ptr[n] : 0;
    int32_t *idx = (int32_t *) R_alloc((size_t) (ni > 0 ? ni : 1), sizeof(int32_t));
    ctx_init(&cx);
    st = sl_ps_neighbours_grid(&cx, n, (int) d, (int64_t) XLENGTH(L), (const int32_t *) INTEGER(L), d, nlv, rad, n + 1,
                               ptr, ni, idx);
    finish(&cx, st, 0);
    return nb_list(n, ptr, idx, 0);
}

/* Nachbarn bei Zufallssuche: X double n x p (Zahlen bzw. Faktorcodes), k -> Liste je Punkt */
SEXP C_sl_ps_nb_knn(SEXP X, SEXP k)
{
    sl_ctx cx;
    if (TYPEOF(X) != REALSXP || !Rf_isMatrix(X)) bad("X");
    const int64_t n = Rf_nrows(X), p = Rf_ncols(X);
    if (p < 1 || p > 2147483647) bad("X");
    const double kv = num1(k, "k");
    const int64_t kk = kv < (double) n ? (int64_t) kv : n;
    int32_t *idx = (int32_t *) R_alloc((size_t) (n * kk > 0 ? n * kk : 1), sizeof(int32_t));
    ctx_init(&cx);
    int st = sl_ps_neighbours_knn(&cx, n, (int) p, (int64_t) XLENGTH(X), REAL(X), kv, n * kk, idx);
    finish(&cx, st, 0);
    return nb_list(n, NULL, idx, kk);
}

}  /* extern "C" */
