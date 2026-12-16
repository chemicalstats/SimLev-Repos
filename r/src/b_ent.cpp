/* r/src/b_ent.cpp -- .Call-Hüllen des Bereichs ENT (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_ent_withdrawal.h"

// ---------------------------------------------------------------------------
// .Call-Huelle (registriert in init.cpp; R-Seite mit den Standardwerten in R/ent_cores.R)
// ---------------------------------------------------------------------------

// 64-Bit-Groesse als int (Abmessung eines R-Objekts, kleine Anzahl): Bereich [0, 2^31 - 1], sonst Meldung
static int int_n(int64_t v, const char* fn, const char* arg) {
  if (v < 0 || v > 2147483647)
    sl::stop("interner Fehler: %s: %s = %lld außerhalb [0, 2147483647]", fn, arg, (long long) v);
  return (int) v;
}

extern "C" SEXP C_wd_simulate(SEXP s_R, SEXP s_INF, SEXP s_CAPE, SEXP s_BASE, SEXP s_ppy, SEXP s_rule,
                              SEXP s_rp, SEXP s_start_timing, SEXP s_start_value, SEXP s_income_real,
                              SEXP s_tax_on, SEXP s_tax_rate, SEXP s_tfs, SEXP s_spb_annual, SEXP s_vp_on,
                              SEXP s_cost, SEXP s_basis_ratio, SEXP s_loss0, SEXP s_keep, SEXP s_lot_n,
                              SEXP s_lot_basis, SEXP s_lot_vp, SEXP s_lot_group, SEXP s_spb_first,
                              SEXP s_horizon_end, SEXP s_tariff_par, SEXP s_zve) {
  return sl::call([&]() {
    sl::NumMat R = sl::num_mat(s_R);
    sl::NumMat INF = sl::num_mat(s_INF);
    sl::NumMat CAPE = sl::num_mat(s_CAPE);
    sl::NumMat BASE = sl::num_mat(s_BASE);
    int ppy = sl::as_int(s_ppy);
    int rule = sl::as_int(s_rule);
    sl::NumVec rp = sl::num_vec(s_rp);
    bool start_timing = sl::as_bool(s_start_timing);
    double start_value = sl::as_double(s_start_value);
    sl::NumVec income_real = sl::num_vec(s_income_real);
    bool tax_on = sl::as_bool(s_tax_on);
    double tax_rate = sl::as_double(s_tax_rate);
    double tfs = sl::as_double(s_tfs);
    double spb_annual = sl::as_double(s_spb_annual);
    bool vp_on = sl::as_bool(s_vp_on);
    double cost = sl::as_double(s_cost);
    double basis_ratio = sl::as_double(s_basis_ratio);
    double loss0 = sl::as_double(s_loss0);
    bool keep = sl::as_bool(s_keep);
    sl::NumVec lot_n = sl::num_vec(s_lot_n);
    sl::NumVec lot_basis = sl::num_vec(s_lot_basis);
    sl::NumVec lot_vp = sl::num_vec(s_lot_vp);
    sl::IntVec lot_group = sl::int_vec(s_lot_group);
    double spb_first = sl::as_double(s_spb_first);
    bool horizon_end = sl::as_bool(s_horizon_end);
    sl::NumVec tariff_par = sl::num_vec(s_tariff_par);
    sl::NumVec zve = sl::num_vec(s_zve);
    return simlev::wd_simulate(R, INF, CAPE, BASE, ppy, rule, rp, start_timing, start_value, income_real,
                               tax_on, tax_rate, tfs, spb_annual, vp_on, cost, basis_ratio, loss0, keep,
                               lot_n, lot_basis, lot_vp, lot_group, spb_first, horizon_end, tariff_par, zve);
  });
}

// Lots fuer den Start der Entnahme (seit 1.7.0, simlev::wd_lots): nl (Lots je Anlage), units/price/vp hintereinander,
// wv (letzter Wert je Anlage, NA = keiner), sv, tol, only_held -> list(held, n, basis, vp, group) (ohne Lots nur held)
extern "C" SEXP C_wd_lots(SEXP s_nl, SEXP s_units, SEXP s_price, SEXP s_vp, SEXP s_wv, SEXP s_sv, SEXP s_tol,
                          SEXP s_only) {
  return sl::call([&]() {
    sl::IntVec nl = sl::int_vec(s_nl);
    sl::NumVec units = sl::num_vec(s_units), price = sl::num_vec(s_price), vp = sl::num_vec(s_vp), wv = sl::num_vec(s_wv);
    const int na = int_n(nl.size(), "wd_lots", "na");
    R_xlen_t nt = 0;
    for (int a = 0; a < na; a++) nt += nl[a] > 0 ? nl[a] : 0;
    if (wv.size() != na || units.size() != nt || price.size() != nt || vp.size() != nt) sl::stop("wd_lots: Abmessungen passen nicht");
    SEXP hl = sl::alloc(LGLSXP, na);
    std::vector<unsigned char> held((std::size_t) na + 1);
    const bool only = sl::as_int(s_only) != 0;
    std::vector<double> n(only ? 1 : (std::size_t) nt + 1), basis(n.size()), vpo(n.size());
    std::vector<int32_t> grp(n.size());
    int64_t m = 0;
    if (simlev::wd_lots(na, nl.ptr, (int64_t) units.size(), units.ptr, (int64_t) price.size(), price.ptr,
                        (int64_t) vp.size(), vp.ptr, (int64_t) wv.size(), wv.ptr, sl::as_double(s_sv),
                        sl::as_double(s_tol), held.data(), (int64_t) n.size(), only ? nullptr : n.data(),
                        (int64_t) basis.size(), basis.data(), (int64_t) vpo.size(), vpo.data(), (int64_t) grp.size(),
                        grp.data(), &m) != 0)
      sl::stop("wd_lots: Abmessungen passen nicht");
    for (int a = 0; a < na; a++) LOGICAL(hl)[a] = held[(std::size_t) a];
    if (only) return sl::named_list("held", hl);
    n.resize((std::size_t) m); basis.resize((std::size_t) m); vpo.resize((std::size_t) m);
    std::vector<int> g(grp.begin(), grp.begin() + m);
    return sl::named_list("held", hl, "n", n, "basis", basis, "vp", vpo, "group", g);
  });
}

// ---------------------------------------------------------------------------
// Auswertung je Pfad (seit 1.5.0; Kerne wd_metrics, wd_pwr, wd_tariff_compact)
// ---------------------------------------------------------------------------

namespace {
// Horizont je Pfad (ganze Zahlen 0..ny) oder NULL
const int* horizon_arg(SEXP s_H, int64_t ny, int np, const char* fn) {
  if (Rf_isNull(s_H)) return nullptr;
  sl::IntVec H = sl::int_vec(s_H);
  if (H.size() != np) sl::stop("%s: Horizont hat %lld statt %d Werte", fn, (long long) H.size(), np);
  for (int i = 0; i < np; i++)
    if (H[i] == NA_INTEGER || H[i] < 0 || H[i] > ny)
      sl::stop("%s: Horizont %d ausserhalb 0..%lld", fn, H[i], (long long) ny);
  return H.ptr;
}
}  // namespace

// Kennzahlen der Entnahmen je Pfad: sp (ny x np), nfy, H (NULL oder je Pfad), gamma, start_value
// -> list(mean_spending, min_spending, spending_drawdown, ce_spending, total_spending)
extern "C" SEXP C_wd_metrics(SEXP s_sp, SEXP s_nfy, SEXP s_H, SEXP s_gamma, SEXP s_sv) {
  return sl::call([&]() {
    sl::NumMat sp = sl::num_mat(s_sp);
    const int64_t ny = sp.nrow();
    const int np = sp.ncol();
    const int nfy = sl::as_int(s_nfy);
    if (nfy < 0 || nfy > ny) sl::stop("wd_metrics: nfy ausserhalb 0..%lld", (long long) ny);
    const int* H = horizon_arg(s_H, ny, np, "wd_metrics");
    sl::NumVec mean = sl::new_num(np), mn = sl::new_num(np), dd = sl::new_num(np), ce = sl::new_num(np),
               total = sl::new_num(np);
    std::vector<double> tmp(2 * (std::size_t) ny + 1);
    simlev::wd_metrics(ny, np, (int64_t) XLENGTH(sp.sexp), sp.ptr, nfy, H ? (int64_t) Rf_xlength(s_H) : 0, H,
                       sl::as_double(s_gamma), sl::as_double(s_sv), mean.ptr, mn.ptr, dd.ptr, ce.ptr, total.ptr,
                       (int64_t) tmp.size(), tmp.data());
    return sl::named_list("mean_spending", mean, "min_spending", mn, "spending_drawdown", dd, "ce_spending", ce,
                          "total_spending", total);
  });
}

// Perfect Withdrawal Rate je Pfad: AR (Jahre x Pfade), legacy, H (NULL oder je Pfad)
// -> list(pwr, status, path) (status wie simlev::wd_pwr_check; dann pwr unvollstaendig)
extern "C" SEXP C_wd_pwr(SEXP s_AR, SEXP s_legacy, SEXP s_H) {
  return sl::call([&]() {
    sl::NumMat AR = sl::num_mat(s_AR);
    const int64_t ny = AR.nrow();
    const int np = AR.ncol();
    const int* H = horizon_arg(s_H, ny, np, "wd_pwr");
    sl::NumVec out = sl::new_num(np);
    std::vector<double> w(std::max((std::size_t) ny * (std::size_t) np, 2 * (std::size_t) ny) + 1);
    int64_t path = 0;
    const int st = simlev::wd_pwr(ny, np, (int64_t) XLENGTH(AR.sexp), AR.ptr, sl::as_double(s_legacy),
                                  H ? (int64_t) Rf_xlength(s_H) : 0, H, out.ptr, &path, (int64_t) w.size(), w.data());
    return sl::named_list("pwr", out, "status", st, "path", (int) path);
  });
}

// Jahreszeilen des Tarifwegs: M (TR_N x N aus .wd_simulate), ny -> Matrix nkeep x (TR_N + 1) (Pfad, Zeilen von M)
extern "C" SEXP C_wd_tariff_compact(SEXP s_M, SEXP s_ny) {
  return sl::call([&]() {
    sl::NumMat M = sl::num_mat(s_M);
    if (M.nrow() != (int64_t) simlev::TR_N)
      sl::stop("wd_tariff_compact: %lld statt %d Zeilen", (long long) M.nrow(), (int) simlev::TR_N);
    if (sl::as_int(s_ny) < 0) sl::stop("wd_tariff_compact: Abmessungen passen nicht");   // seit 1.6.5
    const int64_t n = simlev::wd_tariff_count(M.ncol(), (int64_t) XLENGTH(M.sexp), M.ptr);
    sl::NumMat out = sl::new_mat(n, (int) simlev::TR_N + 1);
    simlev::wd_tariff_compact(M.ncol(), (int64_t) XLENGTH(M.sexp), M.ptr, sl::as_int(s_ny), n,
                              (int64_t) XLENGTH(out.sexp), out.ptr);
    return out.sexp;
  });
}

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>

#include "slc_ent_wd.h"

#include <limits.h>
#include <string.h>

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */
#include "b_gzu.h"   /* Zufallszustand raw(32), Paar list(Ergebnis, Zustand) */

/* state (NULL nur bei fixed), type, par (4), vals, prob (NULL), n -> list(integer n, Zustand bzw. NULL) */
SEXP C_sl_wd_draw_horizon(SEXP state, SEXP type, SEXP par, SEXP vals, SEXP prob, SEXP n)
{
    sl_rng r;
    sl_ctx cx;
    const int ty = int1_strict(type, "type");
    const double nn = num1(n, "n");
    const double *pp = NULL;
    SEXP out, res;
    int st;
    if (!(nn >= 0 && nn <= 4503599627370496.0) || nn != (double) (int64_t) nn)
        Rf_errorcall(R_NilValue, "interner Fehler: n muss eine ganze Zahl >= 0 sein");
    need_real(par, "par");
    need_real(vals, "vals");
    if (XLENGTH(par) != 4) Rf_errorcall(R_NilValue, "interner Fehler: par braucht 4 Werte");
    if (prob != R_NilValue) {
        need_real(prob, "prob");
        if (XLENGTH(prob) != XLENGTH(vals)) Rf_errorcall(R_NilValue, "interner Fehler: prob passt nicht zu vals");
        pp = REAL(prob);
    }
    if (state != R_NilValue) get_state(state, &r);
    ctx_init(&cx);
    out = PROTECT(Rf_allocVector(INTSXP, (R_xlen_t) nn));
    st = sl_wd_draw_horizon(&cx, state == R_NilValue ? NULL : &r, ty, (int64_t) XLENGTH(par), REAL(par),
                            (int64_t) XLENGTH(vals), REAL(vals), pp ? (int64_t) XLENGTH(prob) : 0, pp, (int64_t) nn,
                            INTEGER(out));
    finish(&cx, st, 1);
    if (state == R_NilValue) {
        res = PROTECT(Rf_allocVector(VECSXP, 2));
        SET_VECTOR_ELT(res, 0, out);
        UNPROTECT(2);
        return res;
    }
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* 64-Bit-Größe als int (Länge eines R-Ergebnisses mit Ganzzahlen): Bereich [0, 2^31 - 1], sonst Meldung */
static int int_nc(int64_t v, const char *fn, const char *arg)
{
    if (v < 0 || v > 2147483647)
        Rf_errorcall(R_NilValue, "interner Fehler: %s: %s = %lld außerhalb [0, 2147483647]", fn, arg, (long long) v);
    return (int) v;
}

/* double der Laenge n oder NULL */
static const double *opt_real(SEXP x, R_xlen_t n, const char *what)
{
    if (x == R_NilValue) return NULL;
    if (TYPEOF(x) != REALSXP || XLENGTH(x) != n) bad(what);
    return REAL(x);
}

static SEXP int_vec(const int64_t *v, int64_t m)
{
    SEXP out = Rf_allocVector(INTSXP, (R_xlen_t) m);
    for (int64_t i = 0; i < m; i++) INTEGER(out)[i] = (int) v[i];
    return out;
}

static SEXP real_kopf(const double *v, int64_t m)
{
    SEXP out = Rf_allocVector(REALSXP, (R_xlen_t) m);
    if (m) memcpy(REAL(out), v, (size_t) m * sizeof(double));
    return out;
}

/* Monatsraster von withdrawal_cohorts: day, price (double n), infl_mode, infl (double n oder NULL), infl_zahl, cape,
 * brate (double n oder NULL) -> list(ends, mret, minf, mcape, mbrate, code, bad, jahresdaten) */
SEXP C_sl_wd_monthly(SEXP day, SEXP price, SEXP infl_mode, SEXP infl, SEXP infl_zahl, SEXP cape, SEXP brate)
{
    sl_ctx cx;
    R_xlen_t n;
    int64_t ne = 0, bd = 0, *ends;
    double *mret, *minf, *mc, *mb;
    const double *pi, *pc, *pb;
    int code = 0, jd = 0, st;
    const int im = int1_strict(infl_mode, "wd_monthly: infl_mode");
    SEXP out;
    need_real(day, "wd_monthly: day");
    n = XLENGTH(day);
    need_real(price, "wd_monthly: price");
    if (XLENGTH(price) != n) bad("wd_monthly: price");
    int_nc(n, "sl_wd_monthly", "n");   /* Monatsenden und Zeile bad als R-Ganzzahl */
    pi = opt_real(infl, n, "wd_monthly: infl");
    pc = opt_real(cape, n, "wd_monthly: cape");
    pb = opt_real(brate, n, "wd_monthly: brate");
    const size_t nn = (size_t) (n > 0 ? n : 1);
    ends = (int64_t *) R_alloc(nn, sizeof(int64_t));
    mret = (double *) R_alloc(nn, sizeof(double));
    minf = (double *) R_alloc(nn, sizeof(double));
    mc = pc ? (double *) R_alloc(nn, sizeof(double)) : NULL;
    mb = pb ? (double *) R_alloc(nn, sizeof(double)) : NULL;
    ctx_init(&cx);
    st = sl_wd_monthly(&cx, n, REAL(day), (int64_t) XLENGTH(price), REAL(price), im, pi ? (int64_t) XLENGTH(infl) : 0,
                       pi, num1(infl_zahl, "wd_monthly: infl_zahl"), pc ? (int64_t) XLENGTH(cape) : 0, pc,
                       pb ? (int64_t) XLENGTH(brate) : 0, pb, 0, &ne, ends, (int64_t) nn, mret, (int64_t) nn, minf, mc,
                       mb, &code, &bd, &jd, 0, NULL);
    finish(&cx, st, 0);
    const int64_t nr = ne > 0 ? ne - 1 : 0;
    out = PROTECT(Rf_allocVector(VECSXP, 8));
    SET_VECTOR_ELT(out, 0, int_vec(ends, ne));
    SET_VECTOR_ELT(out, 1, real_kopf(mret, code ? 0 : nr));
    SET_VECTOR_ELT(out, 2, real_kopf(minf, code ? 0 : nr));
    if (mc && !code) SET_VECTOR_ELT(out, 3, real_kopf(mc, ne));
    if (mb && !code) SET_VECTOR_ELT(out, 4, real_kopf(mb, ne));
    SET_VECTOR_ELT(out, 5, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 6, Rf_ScalarInteger((int) bd));
    SET_VECTOR_ELT(out, 7, Rf_ScalarLogical(jd));
    UNPROTECT(1);
    return out;
}

/* Kohorten: mret, minf (nm), mcape, mbrate (nm + 1 oder NULL), len_m, mpp, step12, wrap
 * -> list(starts, R, I, C, B) mit Matrizen (len_m / mpp) x ns */
SEXP C_sl_wd_cohorts(SEXP mret, SEXP minf, SEXP mcape, SEXP mbrate, SEXP len_m, SEXP mpp, SEXP step12, SEXP wrap)
{
    sl_ctx cx;
    R_xlen_t nm;
    int64_t ns = 0, *starts;
    const double *pc, *pb;
    int st, i;
    const int lm = int1_strict(len_m, "wd_cohorts: len_m"), mp = int1_strict(mpp, "wd_cohorts: mpp");
    const int s12 = lgl1(step12, "wd_cohorts: step12"), wr = lgl1(wrap, "wd_cohorts: wrap");
    SEXP out, M[4];
    need_real(mret, "wd_cohorts: mret");
    nm = XLENGTH(mret);
    need_real(minf, "wd_cohorts: minf");
    if (XLENGTH(minf) != nm || lm < 1 || mp < 1 || lm % mp) bad("wd_cohorts: Laengen");
    int_nc(nm, "sl_wd_cohorts", "nm");   /* Starts (<= nm) als R-Ganzzahl, Zahl der Kohorten als Spaltenzahl */
    pc = opt_real(mcape, nm + 1, "wd_cohorts: mcape");
    pb = opt_real(mbrate, nm + 1, "wd_cohorts: mbrate");
    starts = (int64_t *) R_alloc((size_t) (nm > 0 ? nm : 1), sizeof(int64_t));
    ctx_init(&cx);
    const int64_t lc = pc ? (int64_t) XLENGTH(mcape) : 0, lb = pb ? (int64_t) XLENGTH(mbrate) : 0;
    st = sl_wd_cohorts(&cx, nm, REAL(mret), (int64_t) XLENGTH(minf), REAL(minf), lc, pc, lb, pb, lm, mp, s12, wr, &ns,
                       starts, 0, NULL, 0, NULL, 0, NULL, 0, NULL);
    finish(&cx, st, 0);
    const int np = lm / mp;
    out = PROTECT(Rf_allocVector(VECSXP, 5));
    SET_VECTOR_ELT(out, 0, int_vec(starts, ns));
    for (i = 0; i < 4; i++) {
        M[i] = R_NilValue;
        if ((i == 2 && !pc) || (i == 3 && !pb)) continue;
        M[i] = Rf_allocMatrix(REALSXP, np, int_nc(ns, "sl_wd_cohorts", "ns"));
        SET_VECTOR_ELT(out, i + 1, M[i]);
    }
    ctx_init(&cx);
    st = sl_wd_cohorts(&cx, nm, REAL(mret), (int64_t) XLENGTH(minf), REAL(minf), lc, pc, lb, pb, lm, mp, s12, wr, &ns,
                       starts, (int64_t) XLENGTH(M[0]), REAL(M[0]), (int64_t) XLENGTH(M[1]), REAL(M[1]),
                       pc ? (int64_t) XLENGTH(M[2]) : 0, pc ? REAL(M[2]) : NULL, pb ? (int64_t) XLENGTH(M[3]) : 0,
                       pb ? REAL(M[3]) : NULL);
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Periodenwerte eines Pfads: day (double n oder NULL), ends (integer), mode, v (double n) -> list(out, bad) */
SEXP C_sl_wd_path_periods(SEXP day, SEXP ends, SEXP mode, SEXP v)
{
    sl_ctx cx;
    R_xlen_t n, ne, k;
    int64_t *e;
    int b = 0, st;
    const int md = int1_strict(mode, "wd_path_periods: mode");
    SEXP out, r;
    need_real(v, "wd_path_periods: v");
    n = XLENGTH(v);
    const double *pd = opt_real(day, n, "wd_path_periods: day");
    if (TYPEOF(ends) != INTSXP) bad("wd_path_periods: ends");
    ne = XLENGTH(ends);
    e = (int64_t *) R_alloc((size_t) (ne > 0 ? ne : 1), sizeof(int64_t));
    for (k = 0; k < ne; k++) e[k] = INTEGER(ends)[k];
    r = PROTECT(Rf_allocVector(REALSXP, ne > 1 ? ne - 1 : 0));
    ctx_init(&cx);
    st = sl_wd_path_periods(&cx, n, pd, ne, e, md, (int64_t) XLENGTH(v), REAL(v), (int64_t) XLENGTH(r), REAL(r), &b);
    finish(&cx, st, 1);
    out = PROTECT(Rf_allocVector(VECSXP, 2));
    SET_VECTOR_ELT(out, 0, r);
    SET_VECTOR_ELT(out, 1, Rf_ScalarLogical(b));
    UNPROTECT(2);
    return out;
}

/* Inflation als Zahl je Periode: day_ends (double), infl -> double (Laenge ne - 1) */
SEXP C_sl_wd_infl_const(SEXP day_ends, SEXP infl)
{
    sl_ctx cx;
    R_xlen_t ne;
    int st;
    SEXP out;
    need_real(day_ends, "wd_infl_const: day_ends");
    ne = XLENGTH(day_ends);
    out = PROTECT(Rf_allocVector(REALSXP, ne > 1 ? ne - 1 : 0));
    ctx_init(&cx);
    st = sl_wd_infl_const(&cx, ne, REAL(day_ends), num1(infl, "wd_infl_const: infl"), (int64_t) XLENGTH(out),
                          REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
