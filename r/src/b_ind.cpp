/* r/src/b_ind.cpp -- .Call-Hüllen des Bereichs IND (Registrierung in init.cpp). */

#include "simlev_capi.h"

// Sicht des Bestands (roll_mean_core, roll_cov_core) auf einen Abschnitt; Ergebnis ist ein R-Vektor
#define SIMLEV_IND_VIEW(p, n) (sl::NumVec{R_NilValue, const_cast<double*>(p), (R_xlen_t) (n)})
#define SIMLEV_IND_PTR(r) (REAL(r))
// slk_gfe_research.h (eingebunden von slk_ind_core.h) nur fuer roll_mean_core, roll_max_core, roll_cov_core: die
// uebrigen statischen Kerne bleiben hier ungenutzt (ohne Warnung)
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "slk_ind_core.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif
#include "slk_ind_research.h"
#include <vector>

// logisch bzw. ganzzahlig (0/1) -> int32 (NA ist ein Fehlaufruf)
static std::vector<int32_t> maske(SEXP s, R_xlen_t want, const char* what) {
  if (Rf_xlength(s) != want) sl::stop("indicator: '%s' hat %ld statt %ld Werte", what, (long) Rf_xlength(s), (long) want);
  sl::IntVec v = sl::int_vec(s);
  std::vector<int32_t> out((std::size_t) want);
  for (R_xlen_t i = 0; i < want; ++i) {
    if (v[i] == NA_INTEGER) sl::stop("indicator: '%s' enthaelt NA", what);
    out[(std::size_t) i] = v[i] != 0;
  }
  return out;
}

extern "C" SEXP C_ind_run(SEXP s_fam, SEXP s_method, SEXP s_X, SEXP s_trading, SEXP s_day, SEXP s_par, SEXP s_nout) {
  return sl::call([&]() -> SEXP {
    sl::NumVec X = sl::num_vec(s_X), par = sl::num_vec(s_par);
    // seit 1.6.6: s_nout = c(n_out, k) und X als Vektor (m * k Werte, ohne matrix()-Kopie in R);
    // Ausgabe dann bei n_out = 1 als Vektor (ohne Spaltenkopie out[, 1]); sonst wie bisher X als Matrix, n_out einzeln
    const bool vek = Rf_length(s_nout) == 2;
    R_xlen_t m;
    int k, nout;
    if (vek) {
      sl::IntVec nk = sl::int_vec(s_nout);
      nout = nk[0];
      k = nk[1];
      if (k < 1 || X.size() % k != 0) sl::stop("indicator: X passt nicht zu k");
      m = X.size() / k;
    } else {
      SEXP dim = Rf_getAttrib(s_X, R_DimSymbol);
      if (Rf_length(dim) != 2) sl::stop("indicator: X muss eine Matrix sein");
      m = INTEGER(dim)[0];
      k = INTEGER(dim)[1];
      nout = sl::as_int(s_nout);
    }
    if (nout < 1) sl::stop("indicator: n_out ungueltig");
    std::vector<int32_t> tr;
    if (s_trading != R_NilValue) tr = maske(s_trading, m * k, "trading");
    sl::NumVec day = {R_NilValue, nullptr, 0};
    if (s_day != R_NilValue) {
      day = sl::num_vec(s_day);
      if (day.size() != m) sl::stop("indicator: 'day' hat %ld statt %ld Werte", (long) day.size(), (long) m);
    }
    SEXP out_s;
    double* out_p;
    if (vek && nout == 1) {
      sl::NumVec o = sl::new_num(m);
      out_s = o.sexp; out_p = o.ptr;
    } else {
      if (m > 2147483647) sl::stop("interner Fehler: indicator: m = %lld außerhalb [0, 2147483647]", (long long) m);
      sl::NumMat o = sl::new_mat((int) m, nout);   // Zeilen einer R-Matrix (int)
      out_s = o.sexp; out_p = o.ptr;
    }
    sl::NumVec info = sl::new_num(4);
    simlev::ind::Call c;
    c.fam = sl::as_int(s_fam); c.method = sl::as_int(s_method);
    c.n_X = X.size(); c.X = X.ptr; c.m = m; c.k = k;
    static const int32_t leer = 0;   // seit 1.6.6: gueltiger Zeiger auch bei 0 Zeilen
    c.n_trading = (int64_t) tr.size();
    c.trading = s_trading == R_NilValue ? nullptr : (tr.empty() ? &leer : tr.data());
    c.n_day = s_day == R_NilValue ? 0 : day.size();
    c.day = s_day == R_NilValue ? nullptr : day.ptr;
    if (par.size() > 2147483647)
      sl::stop("interner Fehler: indicator: n_par = %lld außerhalb [0, 2147483647]", (long long) par.size());
    c.par = par.ptr; c.n_par = (int) par.size();
    c.cap_out = Rf_xlength(out_s); c.out = out_p; c.n_out = nout;
    c.cap_info = info.size(); c.info = info.ptr;
    simlev::ind::run(c);
    return sl::named_list("out", out_s, "info", info.sexp);
  });
}

// Seit 1.7.0 (slk_ind_signal.h): Signale von signal_volatility; handel logisch (n) oder NULL, ppy NaN = Standard der
// Vektorform, lag als Zahl -> list(buy, sell (logisch, n), fehl (Zahl der fehlenden Renditen))
extern "C" SEXP C_sig_cond(SEXP s_x, SEXP s_handel, SEXP s_n, SEXP s_ppy, SEXP s_thr, SEXP s_band, SEXP s_lag,
                           SEXP s_tol) {
  return sl::call([&]() -> SEXP {
    sl::NumVec x = sl::num_vec(s_x);
    const R_xlen_t n = x.size();
    std::vector<int32_t> h;
    if (s_handel != R_NilValue) h = maske(s_handel, n, "handel");
    static const int32_t leer = 0;
    const double lag = sl::as_double(s_lag);
    if (!(lag >= 0 && lag <= 9.0e15)) sl::stop("interner Fehler: sig_cond: lag");
    SEXP b = sl::alloc(LGLSXP, n), s = sl::alloc(LGLSXP, n);
    int64_t nf = 0;
    simlev::ind::sig_volatility(x.ptr, n, (int64_t) h.size(),
                                s_handel == R_NilValue ? nullptr : (h.empty() ? &leer : h.data()), sl::as_int(s_n),
                                sl::as_double(s_ppy), sl::as_double(s_thr), sl::as_double(s_band), (int64_t) lag,
                                sl::as_double(s_tol), LOGICAL(b), LOGICAL(s), &nf);
    return sl::named_list("buy", b, "sell", s, "fehl", (double) nf);
  });
}

// Seit 1.7.0 (slk_ind_signal.h): Schwankung einer Anlage fuer tactical_rotation(weighting = "inverse_vol"); handel
// logisch (n) oder NULL -> list(vol (n), neg (Zahl der Kurse < 0))
extern "C" SEXP C_ind_rotvol(SEXP s_x, SEXP s_handel, SEXP s_n) {
  return sl::call([&]() -> SEXP {
    sl::NumVec x = sl::num_vec(s_x);
    const R_xlen_t n = x.size();
    std::vector<int32_t> h;
    if (s_handel != R_NilValue) h = maske(s_handel, n, "handel");
    static const int32_t leer = 0;
    sl::NumVec vol = sl::new_num(n);
    int64_t neg = 0;
    simlev::ind::rot_vol(x.ptr, n, (int64_t) h.size(),
                         s_handel == R_NilValue ? nullptr : (h.empty() ? &leer : h.data()), sl::as_int(s_n), vol.ptr,
                         &neg);
    return sl::named_list("vol", vol.sexp, "neg", (double) neg);
  });
}

#undef SIMLEV_IND_VIEW
#undef SIMLEV_IND_PTR

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_ind_research.h), je Rechenart bzw. Unterform
// eine .Call-Huelle mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite
// in R/ind_analysis_tests.R, R/pz_ind.R, R/ipr_pruefen.R, R/ind_signals.R, R/reg_regimes.R und
// R/por_optimize.R)
// ---------------------------------------------------------------------------

// Langfristige Varianz (op 11, .sa_lrv): x = (a, b) je n Werte, L (Lag, ohne Pruefung) -> out 1
extern "C" SEXP C_ind_sa_lrv(SEXP s_x, SEXP s_n, SEXP s_L, SEXP s_nout) {
  return sl::rv_call("ind_sa_lrv", 11, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {sl::as_double(s_n), sl::as_double(s_L)};
    return simlev::rv_op_11(nx, x, 2, par, nout, out, nullptr);
  });
}

// Newey-West-Kovarianz (op 12, .hac_cov): x = Y (T x k), lag (NaN = Standard) -> out k k + 1 (zuletzt 1 = trunc(lag) >=
// T)
extern "C" SEXP C_ind_hac_cov(SEXP s_x, SEXP s_T, SEXP s_k, SEXP s_lag, SEXP s_nout) {
  return sl::rv_call("ind_hac_cov", 12, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {sl::as_double(s_T), sl::as_double(s_k), sl::as_double(s_lag)};
    return simlev::rv_op_12(nx, x, 3, par, nout, out, nullptr);
  });
}

// Spalten ohne Schwankung (op 66): x = X (n x d), kurse 0 Werte (Renditen) / 1 Kurse -> out d (1 = ohne Schwankung)
extern "C" SEXP C_ind_flach(SEXP s_x, SEXP s_n, SEXP s_d, SEXP s_kurse, SEXP s_nout) {
  return sl::rv_call("ind_flach", 66, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {sl::as_double(s_n), sl::as_double(s_d), sl::as_double(s_kurse)};
    return simlev::rv_op_66(nx, x, 3, par, nout, out, nullptr);
  });
}

// Klassen von cut(seq_len(T), k) (op 58 Art 11): T, k -> out T + 1 (zuletzt 1 = cut scheitert)
extern "C" SEXP C_ind_cut_seq(SEXP s_T, SEXP s_k, SEXP s_nout) {
  return sl::rv_call("ind_cut_seq", 58, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[3] = {11, sl::as_double(s_T), sl::as_double(s_k)};
    return simlev::rv_dep_11(0, nullptr, 3, par, nout, out);
  });
}

// Bereiche wie cutb() von signal_analysis (op 60 Art 1): x = (Signal (n), Grenzen (nb)), k Klassen -> out 3 + 2 n + nb
extern "C" SEXP C_ind_cutb(SEXP s_x, SEXP s_n, SEXP s_k, SEXP s_nb, SEXP s_nout) {
  return sl::rv_call("ind_cutb", 60, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {1, sl::as_double(s_n), sl::as_double(s_k), sl::as_double(s_nb)};
    return simlev::rv_optat_1(nx, x, 4, par, nout, out);
  });
}

// EMA der Signale (op 62 Art 0): x = v, n, wie_ema 0 .sig_ema / 1 .ema -> out nx
extern "C" SEXP C_ind_sig_ema(SEXP s_x, SEXP s_n, SEXP s_wie_ema, SEXP s_nout) {
  return sl::rv_call("ind_sig_ema", 62, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {0, sl::as_double(s_n), sl::as_double(s_wie_ema)};
    return simlev::rv_tsp_0(nx, x, 3, par, nout, out);
  });
}

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_ind_ana.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* 64-Bit-Größe als int (Abmessung eines R-Objekts, kleine Anzahl): Bereich [0, 2^31 - 1], sonst Meldung */
static int int_n(int64_t v, const char *fn, const char *arg)
{
    if (v < 0 || v > 2147483647)
        Rf_errorcall(R_NilValue, "interner Fehler: %s: %s = %lld außerhalb [0, 2147483647]", fn, arg, (long long) v);
    return (int) v;
}

static SEXP liste(int n, const char **nm)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, n)), s = PROTECT(Rf_allocVector(STRSXP, n));
    for (int i = 0; i < n; i++) SET_STRING_ELT(s, i, Rf_mkChar(nm[i]));
    Rf_setAttrib(out, R_NamesSymbol, s);
    UNPROTECT(2);
    return out;
}

/* Stichtage und Vorwaertsrenditen -> list(t0, fwd, n_inf) */
SEXP C_sl_ana_forward(SEXP px, SEXP horizon, SEXP step)
{
    static const char *nm[] = {"t0", "fwd", "n_inf"};
    sl_ctx cx;
    int64_t m = 0, ni = 0;
    int st;
    SEXP out, t0, fwd;
    need_real(px, "ana_forward: px");
    const int h = int1_strict(horizon, "ana_forward: horizon"), s = int1_strict(step, "ana_forward: step");
    ctx_init(&cx);
    st = sl_ana_forward(&cx, XLENGTH(px), REAL(px), h, s, &m, 0, NULL, 0, NULL, NULL);
    finish(&cx, st, 0);
    out = PROTECT(liste(3, nm));
    t0 = Rf_allocVector(INTSXP, m); SET_VECTOR_ELT(out, 0, t0);
    fwd = Rf_allocVector(REALSXP, m); SET_VECTOR_ELT(out, 1, fwd);
    st = sl_ana_forward(&cx, XLENGTH(px), REAL(px), h, s, &m, XLENGTH(t0), (int32_t *) INTEGER(t0), XLENGTH(fwd),
                        REAL(fwd), &ni);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 2, Rf_ScalarReal((double) ni));
    UNPROTECT(1);
    return out;
}

/* Bereichstabelle -> list(tab nlev x 10, used, overall, spread, verfahren, n_nan 4); seit 1.7.1 px (Kurse der
 * Handelstage, Länge von day) und t0 (Stichtage der Zeilen, integer, 1-basiert) für die Regel SL_ANA_TAGE */
SEXP C_sl_ana_bins(SEXP sig, SEXP fwd, SEXP code, SEXP nlev, SEXP horizon, SEXP step, SEXP day, SEXP px, SEXP t0,
                   SEXP ppy, SEXP regel)
{
    static const char *nm[] = {"tab", "used", "overall", "spread", "verfahren", "n_nan"};
    sl_ctx cx;
    R_xlen_t n, i;
    int st, verf = 0;
    int64_t nn[4] = {0, 0, 0, 0};
    unsigned char *u;
    SEXP out, tab, used, x;
    need_real(sig, "ana_bins: sig"); need_real(fwd, "ana_bins: fwd"); need_real(day, "ana_bins: day");
    n = XLENGTH(sig);
    need_real(px, "ana_bins: px");
    if (XLENGTH(fwd) != n || TYPEOF(code) != INTSXP || XLENGTH(code) != n) bad("ana_bins: Laengen");
    if (XLENGTH(px) != XLENGTH(day) || TYPEOF(t0) != INTSXP || XLENGTH(t0) != n) bad("ana_bins: px, t0");
    const int nl = int1_strict(nlev, "ana_bins: nlev");
    if (nl < 1) bad("ana_bins: nlev");
    out = PROTECT(liste(6, nm));
    tab = Rf_allocMatrix(REALSXP, nl, 10); SET_VECTOR_ELT(out, 0, tab);
    used = Rf_allocVector(LGLSXP, nl); SET_VECTOR_ELT(out, 1, used);
    SET_VECTOR_ELT(out, 2, Rf_allocVector(REALSXP, 6));
    SET_VECTOR_ELT(out, 3, Rf_allocVector(REALSXP, 3));
    u = (unsigned char *) R_alloc((size_t) nl, 1);
    ctx_init(&cx);
    st = sl_ana_bins(&cx, n, REAL(sig), XLENGTH(fwd), REAL(fwd), XLENGTH(code), (const int32_t *) INTEGER(code), nl,
                     int1_strict(horizon, "ana_bins: horizon"), int1_strict(step, "ana_bins: step"), XLENGTH(day),
                     REAL(day), XLENGTH(px), REAL(px), XLENGTH(t0), (const int32_t *) INTEGER(t0),
                     num1(ppy, "ana_bins: ppy"), int1_strict(regel, "ana_bins: regel"), XLENGTH(tab), REAL(tab), u,
                     XLENGTH(VECTOR_ELT(out, 2)), REAL(VECTOR_ELT(out, 2)), XLENGTH(VECTOR_ELT(out, 3)),
                     REAL(VECTOR_ELT(out, 3)), &verf, 4, nn);
    finish(&cx, st, 1);
    for (i = 0; i < nl; i++) LOGICAL(used)[i] = u[i];
    SET_VECTOR_ELT(out, 4, Rf_ScalarInteger(verf));
    x = Rf_allocVector(REALSXP, 4); SET_VECTOR_ELT(out, 5, x);
    for (i = 0; i < 4; i++) REAL(x)[i] = (double) nn[i];
    UNPROTECT(1);
    return out;
}

/* Mittel und Anzahl je Zelle -> list(mean n1 x n2, n n1 x n2 integer) */
SEXP C_sl_ana_group_mean(SEXP x, SEXP g1, SEXP n1, SEXP g2, SEXP n2)
{
    static const char *nm[] = {"mean", "n"};
    sl_ctx cx;
    R_xlen_t n, i;
    int st;
    int64_t *c;
    SEXP out, cn;
    need_real(x, "ana_group_mean: x");
    n = XLENGTH(x);
    if (TYPEOF(g1) != INTSXP || XLENGTH(g1) != n || TYPEOF(g2) != INTSXP || XLENGTH(g2) != n) bad("ana_group_mean: Gruppen");
    const int a = int1_strict(n1, "ana_group_mean: n1"), b = int1_strict(n2, "ana_group_mean: n2");
    if (a < 1 || b < 1) bad("ana_group_mean: Zahl der Gruppen");
    (void) int_n(n, "sl_ana_group_mean", "n");   /* Anzahlen je Zelle (höchstens n) als R-Ganzzahl */
    out = PROTECT(liste(2, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocMatrix(REALSXP, a, b));
    cn = Rf_allocMatrix(INTSXP, a, b); SET_VECTOR_ELT(out, 1, cn);
    c = (int64_t *) R_alloc((size_t) a * b, sizeof(int64_t));
    ctx_init(&cx);
    st = sl_ana_group_mean(&cx, n, REAL(x), XLENGTH(g1), (const int32_t *) INTEGER(g1), a, XLENGTH(g2),
                           (const int32_t *) INTEGER(g2), b, XLENGTH(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 0)),
                           (int64_t) a * b, c);
    finish(&cx, st, 1);
    for (i = 0; i < (R_xlen_t) a * b; i++) INTEGER(cn)[i] = (int) c[i];
    UNPROTECT(1);
    return out;
}

/* Polynom -> list(coefficients, fitted, basis, r_squared, rank, grad) */
SEXP C_sl_ana_polyfit(SEXP x, SEXP y, SEXP degree)
{
    static const char *nm[] = {"coefficients", "fitted", "basis", "r_squared", "rank", "grad"};
    sl_ctx cx;
    R_xlen_t n;
    int st, rk = 0, gr = 0;
    double r2 = 0;
    SEXP out;
    need_real(x, "ana_polyfit: x"); need_real(y, "ana_polyfit: y");
    n = XLENGTH(x);
    if (XLENGTH(y) != n) bad("ana_polyfit: Laengen");
    const int d = int1_strict(degree, "ana_polyfit: degree");
    if (d < 0) bad("ana_polyfit: degree");
    out = PROTECT(liste(6, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocVector(REALSXP, (R_xlen_t) d + 1));
    SET_VECTOR_ELT(out, 1, Rf_allocVector(REALSXP, n));
    SET_VECTOR_ELT(out, 2, Rf_allocVector(REALSXP, 2));
    ctx_init(&cx);
    st = sl_ana_polyfit(&cx, n, REAL(x), XLENGTH(y), REAL(y), d, XLENGTH(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 0)),
                        REAL(VECTOR_ELT(out, 1)), XLENGTH(VECTOR_ELT(out, 2)), REAL(VECTOR_ELT(out, 2)), &r2, &rk, &gr);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 3, Rf_ScalarReal(r2));
    SET_VECTOR_ELT(out, 4, Rf_ScalarInteger(rk));
    SET_VECTOR_ELT(out, 5, Rf_ScalarInteger(gr));
    UNPROTECT(1);
    return out;
}

} /* extern "C" */

#include "slc_ind_prep.h"

extern "C" {

static int int1(SEXP x, const char *what)
{
    if (TYPEOF(x) != INTSXP || XLENGTH(x) != 1 || INTEGER(x)[0] == NA_INTEGER) bad(what);
    return INTEGER(x)[0];
}

/* ── Momentum: d (Tage, sortiert), lb (ganze Monate bzw. seit 1.6.6 Handelstage), X (n x na, double), type (0 Mittel,
 *    1 13612w, seit 1.6.6 2 Gewichte w), unit (0 Monate, 1 Handelstage), w (Gewichte oder NULL),
 *    M (bei unit 1: Handelstage n x na, logisch oder ganzzahlig 0/1) -> S (n x na) ── */
SEXP C_sl_mom_score(SEXP d, SEXP lb, SEXP X, SEXP type, SEXP unit, SEXP w, SEXP M)
{
    sl_ctx cx;
    R_xlen_t n, na;
    int64_t *back;
    int st, ty;
    SEXP S;
    if (TYPEOF(d) != REALSXP || TYPEOF(lb) != INTSXP || TYPEOF(X) != REALSXP) bad("mom_score: Typen");
    n = XLENGTH(d);
    na = n > 0 ? XLENGTH(X) / n : 0;
    if (na * n != XLENGTH(X)) bad("mom_score: Laengen");
    ty = int1(type, "mom_score: type");
    if (ty == 2 && (TYPEOF(w) != REALSXP || XLENGTH(w) != XLENGTH(lb))) bad("mom_score: Gewichte");
    ctx_init(&cx);
    const int nlb = int_n(XLENGTH(lb), "sl_mom_score", "nlb");
    S = PROTECT(Rf_allocMatrix(REALSXP, int_n(n, "sl_mom_score", "n"), int_n(na, "sl_mom_score", "na")));
    if (int1(unit, "mom_score: unit") == 1) {
        if ((TYPEOF(M) != LGLSXP && TYPEOF(M) != INTSXP) || XLENGTH(M) != XLENGTH(X)) bad("mom_score: Handelstage");
        st = sl_mom_score_td(&cx, n, na, XLENGTH(X), REAL(X), XLENGTH(M), TYPEOF(M) == LGLSXP ? LOGICAL(M) : INTEGER(M),
                             nlb, INTEGER(lb), ty, ty == 2 ? XLENGTH(w) : 0, ty == 2 ? REAL(w) : NULL,
                             XLENGTH(S), REAL(S));
        finish(&cx, st, 1);
        UNPROTECT(1);
        return S;
    }
    const int64_t nback = (int64_t) n * XLENGTH(lb);   /* Rückblicke n x nlb (Teil des Puffers) */
    back = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1) * (size_t) (XLENGTH(lb) > 0 ? XLENGTH(lb) : 1), sizeof(int64_t));
    st = sl_mom_back(&cx, n, REAL(d), nlb, INTEGER(lb), nback, back);
    finish(&cx, st, 1);
    if (ty == 2)
        st = sl_mom_score_w(&cx, n, na, XLENGTH(X), REAL(X), nlb, nback, back, XLENGTH(w), REAL(w),
                            XLENGTH(S), REAL(S));
    else st = sl_mom_score(&cx, n, na, XLENGTH(X), REAL(X), nlb, nback, back, ty, XLENGTH(S), REAL(S));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return S;
}

/* ── qt/pt auf mehreren Threads ── */
typedef int (*tmt_fn)(sl_ctx *, int64_t, const double *, double, int, double *, int);

}  /* extern "C" */

extern "C" {

/* Maske der Handelstage (logisch ohne NA) oder NULL; *m = Zahl der Handelstage */
static const int *maske_sig_r(SEXP h, R_xlen_t *n, R_xlen_t *m)
{
    R_xlen_t i;
    const int *p;
    if (Rf_isNull(h)) return NULL;
    if (TYPEOF(h) != LGLSXP) bad("sig: handel");
    p = LOGICAL(h);
    *n = XLENGTH(h); *m = 0;
    for (i = 0; i < *n; i++) *m += p[i] != 0;
    return p;
}

static int64_t lag1(SEXP lag)
{
    double v;
    if ((TYPEOF(lag) != INTSXP && TYPEOF(lag) != REALSXP) || XLENGTH(lag) != 1) bad("sig: lag");
    v = TYPEOF(lag) == INTSXP ? (INTEGER(lag)[0] == NA_INTEGER ? -1.0 : (double) INTEGER(lag)[0]) : REAL(lag)[0];
    if (!(v >= 0 && v <= 9.0e15)) bad("sig: lag");
    return (int64_t) v;
}

static SEXP paar(SEXP b, SEXP s)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, 2)), nm = PROTECT(Rf_allocVector(STRSXP, 2));
    SET_VECTOR_ELT(out, 0, b); SET_VECTOR_ELT(out, 1, s);
    SET_STRING_ELT(nm, 0, Rf_mkChar("buy")); SET_STRING_ELT(nm, 1, Rf_mkChar("sell"));
    Rf_setAttrib(out, R_NamesSymbol, nm);
    UNPROTECT(2);
    return out;
}

/* .sig_out: Bedingungen bc, sc (logisch, m) verzoegern und auf die Zeilen der Maske fortschreiben -> list(buy, sell) */
SEXP C_sl_sig_run(SEXP handel, SEXP bc, SEXP sc, SEXP lag, SEXP tol)
{
    sl_ctx cx;
    R_xlen_t m, n, mh = 0;
    const int *h;
    int st;
    SEXP b, s;
    if (TYPEOF(bc) != LGLSXP || TYPEOF(sc) != LGLSXP || XLENGTH(bc) != XLENGTH(sc)) bad("sig_run: buy, sell");
    m = n = XLENGTH(bc);
    h = maske_sig_r(handel, &n, &mh);
    if (h && mh != m) bad("sig_run: Zahl der Handelstage");
    b = PROTECT(Rf_allocVector(LGLSXP, n)); s = PROTECT(Rf_allocVector(LGLSXP, n));
    ctx_init(&cx);
    st = sl_sig_run(&cx, n, h, m, XLENGTH(bc), LOGICAL(bc), XLENGTH(sc), LOGICAL(sc), lag1(lag),
                    num1(tol, "sig_run: tol"), LOGICAL(b), LOGICAL(s));
    finish(&cx, st, 2);
    b = paar(b, s);
    UNPROTECT(2);
    return b;
}

/* Bedingungen der Art art auf den Handelstagen (x, y je m Werte; y darf NULL sein) und Abschluss -> list(buy, sell) */
SEXP C_sl_sig_signal(SEXP art, SEXP handel, SEXP x, SEXP y, SEXP par, SEXP lag, SEXP tol)
{
    sl_ctx cx;
    R_xlen_t m, n, mh = 0;
    const int *h;
    int st;
    SEXP b, s;
    need_real(x, "sig_signal: x");
    need_real(par, "sig_signal: par");
    m = n = XLENGTH(x);
    if (!Rf_isNull(y) && (TYPEOF(y) != REALSXP || XLENGTH(y) != m)) bad("sig_signal: y");
    h = maske_sig_r(handel, &n, &mh);
    if (h && mh != m) bad("sig_signal: Zahl der Handelstage");
    b = PROTECT(Rf_allocVector(LGLSXP, n)); s = PROTECT(Rf_allocVector(LGLSXP, n));
    ctx_init(&cx);
    st = sl_sig_signal(&cx, int1_strict(art, "sig_signal: art"), n, h, m, XLENGTH(x), REAL(x),
                       Rf_isNull(y) ? 0 : XLENGTH(y), Rf_isNull(y) ? NULL : REAL(y),
                       int_n(XLENGTH(par), "sl_sig_signal", "npar"), REAL(par),
                       lag1(lag), num1(tol, "sig_signal: tol"), LOGICAL(b), LOGICAL(s));
    finish(&cx, st, 2);
    b = paar(b, s);
    UNPROTECT(2);
    return b;
}

/* signal_state: buy, sell als double (0/1/NA/NaN), initial -> logischer Zustand */
SEXP C_sl_sig_state(SEXP buy, SEXP sell, SEXP initial)
{
    sl_ctx cx;
    int st;
    SEXP out;
    need_real(buy, "sig_state: buy");
    need_real(sell, "sig_state: sell");
    if (XLENGTH(buy) != XLENGTH(sell)) bad("sig_state: Laenge");
    out = PROTECT(Rf_allocVector(LGLSXP, XLENGTH(buy)));
    ctx_init(&cx);
    st = sl_sig_state(&cx, XLENGTH(buy), REAL(buy), XLENGTH(sell), REAL(sell), lgl1(initial, "sig_state: initial"),
                      LOGICAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* signal_combine einer Seite: Liste logischer Vektoren gleicher Laenge, alle (TRUE = and-Seite), allgemein (Weg ueber
 * cbind/apply) -> list(werte (logisch), mit_na, quelle) */
SEXP C_sl_sig_combine(SEXP liste, SEXP alle, SEXP allgemein)
{
    sl_ctx cx;
    R_xlen_t n, i;
    int k, j, st, mit_na = 0, quelle = 0, *namen;
    double *V;
    SEXP werte, out, nm;
    if (TYPEOF(liste) != VECSXP || XLENGTH(liste) < 1 || XLENGTH(liste) > 1000000) bad("sig_combine: Liste");
    k = (int) XLENGTH(liste);
    n = XLENGTH(VECTOR_ELT(liste, 0));
    V = (double *) R_alloc((size_t) n * (size_t) k + 1, sizeof(double));
    namen = (int *) R_alloc((size_t) k, sizeof(int));
    for (j = 0; j < k; j++) {
        SEXP v = VECTOR_ELT(liste, j);
        double *d = V + (size_t) j * (size_t) n;
        const int *lv;
        if (TYPEOF(v) != LGLSXP || XLENGTH(v) != n) bad("sig_combine: Signal");
        lv = LOGICAL(v);
        for (i = 0; i < n; i++) d[i] = lv[i] == NA_LOGICAL ? NA_REAL : (double) lv[i];
        namen[j] = !Rf_isNull(Rf_getAttrib(v, R_NamesSymbol));
    }
    werte = PROTECT(Rf_allocVector(LGLSXP, n));
    ctx_init(&cx);
    /* V: n k Werte (der Puffer hat einen Platz mehr, damit er auch bei n = 0 angelegt ist) */
    st = sl_sig_combine(&cx, n, k, (int64_t) n * k, V, lgl1(alle, "sig_combine: alle"), k, namen,
                        lgl1(allgemein, "sig_combine: allgemein"), LOGICAL(werte), &mit_na, &quelle);
    finish(&cx, st, 1);
    out = PROTECT(Rf_allocVector(VECSXP, 3)); nm = PROTECT(Rf_allocVector(STRSXP, 3));
    SET_VECTOR_ELT(out, 0, werte); SET_VECTOR_ELT(out, 1, Rf_ScalarLogical(mit_na));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(quelle));
    SET_STRING_ELT(nm, 0, Rf_mkChar("werte")); SET_STRING_ELT(nm, 1, Rf_mkChar("mit_na"));
    SET_STRING_ELT(nm, 2, Rf_mkChar("quelle"));
    Rf_setAttrib(out, R_NamesSymbol, nm);
    UNPROTECT(3);
    return out;
}

}
