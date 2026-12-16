/* r/src/b_tak.cpp -- .Call-Hüllen des Bereichs TAK (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_tak_research.h"

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_tak_research.h), je Rechenart eine .Call-Huelle
// mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite in
// R/tak_tactical.R)
// ---------------------------------------------------------------------------

// Fortschreiben der Teilausdruecke von Regeltexten auf alle Zeilen von .rule_win (op 62 Art 2): x = K -> out nx + 1
// (Zahl der Zeilen, dann cumsum(K != 0) mit 0 als NA)
extern "C" SEXP C_tak_rule_win(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("tak_rule_win", 62, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {2};
    return simlev::rv_tsp_2(nx, x, 1, par, nout, out);
  });
}

// gleiche Anteile 1 / n von tactical_blend (op 62 Art 3) -> out n
extern "C" SEXP C_tak_equal_shares(SEXP s_n, SEXP s_nout) {
  return sl::rv_call("tak_equal_shares", 62, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[2] = {3, sl::as_double(s_n)};
    return simlev::rv_tsp_3(0, nullptr, 2, par, nout, out);
  });
}

#include <R.h>
#include <Rinternals.h>

#include <limits.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

#include "slc_tak_tac.h"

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

/* ganze Zahl im Bereich |v| <= 2^53 (Längen, Fenster) */
static int64_t int64_1(SEXP x, const char *what)
{
    double v = num1(x, what);
    if (!(v >= -9007199254740992.0 && v <= 9007199254740992.0) || v != (double) (int64_t) v)
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss ganzzahlig sein", what);
    return (int64_t) v;
}

/* double-Matrix: Zeilen und Spalten */
static void dmat(SEXP x, R_xlen_t *nr, R_xlen_t *nc, const char *what)
{
    SEXP dim;
    if (TYPEOF(x) != REALSXP) bad(what);
    dim = Rf_getAttrib(x, R_DimSymbol);
    if (TYPEOF(dim) != INTSXP || XLENGTH(dim) != 2) bad(what);
    *nr = INTEGER(dim)[0]; *nc = INTEGER(dim)[1];
}

/* integer-Vektor (1-basierte Spalten) */
static const int *ivec(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != INTSXP || XLENGTH(x) != n) bad(what);
    return INTEGER(x);
}

static SEXP liste(int n, const char **nm)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, n)), nms = PROTECT(Rf_allocVector(STRSXP, n));
    for (int i = 0; i < n; i++) SET_STRING_ELT(nms, i, Rf_mkChar(nm[i]));
    Rf_setAttrib(out, R_NamesSymbol, nms);
    UNPROTECT(2);
    return out;
}

static SEXP idx_vec(const int64_t *v, int64_t m)
{
    SEXP out = Rf_allocVector(REALSXP, (R_xlen_t) m);
    for (int64_t i = 0; i < m; i++) REAL(out)[i] = (double) v[i];
    return out;
}

/* Gewichte: list(W, bad) */
SEXP C_sl_tac_weights(SEXP W)
{
    sl_ctx cx;
    R_xlen_t n, k;
    int64_t nb = 0;
    int st;
    static const char *nm[] = {"W", "bad"};
    dmat(W, &n, &k, "tac_weights: W");
    SEXP out = PROTECT(liste(2, nm)), M = PROTECT(Rf_allocMatrix(REALSXP, (int) n, (int) k));
    ctx_init(&cx);
    st = sl_tac_weights(&cx, n, k, (int64_t) XLENGTH(W), REAL(W), (int64_t) XLENGTH(M), REAL(M), &nb);
    finish(&cx, st, 2);
    SET_VECTOR_ELT(out, 0, M);
    SET_VECTOR_ELT(out, 1, Rf_ScalarReal((double) nb));
    UNPROTECT(2);
    return out;
}

/* Regelauswahl: list(regime, W) */
SEXP C_sl_tac_regime(SEXP cond, SEXP P)
{
    sl_ctx cx;
    R_xlen_t n, nr, pr, k;
    int st;
    static const char *nm[] = {"regime", "W"};
    dmat(cond, &n, &nr, "tac_regime: cond");
    dmat(P, &pr, &k, "tac_regime: P");
    if (pr != nr + 1) bad("tac_regime: P");
    SEXP out = PROTECT(liste(2, nm)), rg = PROTECT(Rf_allocVector(INTSXP, n)),
         M = PROTECT(Rf_allocMatrix(REALSXP, (int) n, (int) k));
    ctx_init(&cx);
    st = sl_tac_regime(&cx, n, nr, (int64_t) XLENGTH(cond), REAL(cond), k, (int64_t) XLENGTH(P), REAL(P), INTEGER(rg),
                       (int64_t) XLENGTH(M), REAL(M));
    finish(&cx, st, 3);
    SET_VECTOR_ELT(out, 0, rg);
    SET_VECTOR_ELT(out, 1, M);
    UNPROTECT(3);
    return out;
}

/* Handelstage (seit 1.7.0): logisch der Länge n (TRUE zählt) oder NULL -> int-Feld bzw. NULL */
static const int *tac_handel(SEXP handel, R_xlen_t n, const char *what)
{
    if (Rf_isNull(handel)) return NULL;
    if (TYPEOF(handel) != LGLSXP || XLENGTH(handel) != n) bad(what);
    int *h = (int *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int));
    for (R_xlen_t i = 0; i < n; i++) h[i] = LOGICAL(handel)[i] == 1;
    return h;
}

/* Rotation: list(H, rows, code, aus_n, aus_row, aus_asset, los_asset, can_n, can_row); Anlagenindizes 1-basiert in ja;
 * handel (seit 1.7.0) logisch n oder NULL: Termin am letzten Handelstag der Periode; can_n/can_row (seit 1.7.0): Termine
 * mit einer Kanarie ohne Score */
SEXP C_sl_tac_rotation(SEXP day, SEXP unit, SEXP S, SEXP ja, SEXP sj, SEXP cj, SEXP top, SEXP absolute,
                       SEXP breadth, SEXP vol, SEXP oa, SEXP so, SEXP nout, SEXP handel)
{
    sl_ctx cx;
    R_xlen_t n, nall, vr, vc;
    int st, code = 0, aus_a = 0, los_a = 0, na, ns, nc, no;
    int64_t nrows = 0, aus_n = 0, aus_row = 0, can_n = 0, can_row = 0, *rows;
    static const char *nm[] = {"H", "rows", "code", "aus_n", "aus_row", "aus_asset", "los_asset", "can_n", "can_row"};
    need_real(day, "tac_rotation: day");
    dmat(S, &n, &nall, "tac_rotation: S");
    if (XLENGTH(day) != n) bad("tac_rotation: day");
    na = int_n(XLENGTH(ja), "sl_tac_rotation", "na"); ns = int_n(XLENGTH(sj), "sl_tac_rotation", "ns");
    nc = int_n(XLENGTH(cj), "sl_tac_rotation", "nc");
    no = int_n(int64_1(nout, "tac_rotation: nout"), "sl_tac_rotation", "nout");
    if (!Rf_isNull(vol)) { dmat(vol, &vr, &vc, "tac_rotation: vol"); if (vr != n || vc != na) bad("tac_rotation: vol"); }
    rows = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    SEXP out = PROTECT(liste(9, nm)), H = PROTECT(Rf_allocMatrix(REALSXP, int_n(n, "sl_tac_rotation", "n"), no));
    ctx_init(&cx);
    st = sl_tac_rotation(&cx, n, (int64_t) XLENGTH(day), REAL(day), (int) num1(unit, "tac_rotation: unit"),
                         Rf_isNull(handel) ? 0 : (int64_t) XLENGTH(handel),
                         tac_handel(handel, n, "tac_rotation: handel"), nall, (int64_t) XLENGTH(S), REAL(S), na,
                         ivec(ja, na, "tac_rotation: ja"), ns, ivec(sj, ns, "tac_rotation: sj"), nc,
                         ivec(cj, nc, "tac_rotation: cj"),
                         int_n(int64_1(top, "tac_rotation: top"), "sl_tac_rotation", "top"),
                         lgl1(absolute, "tac_rotation: absolute"), num1(breadth, "tac_rotation: breadth"),
                         Rf_isNull(vol) ? 0 : (int64_t) XLENGTH(vol), Rf_isNull(vol) ? NULL : REAL(vol), no,
                         (int64_t) XLENGTH(oa), ivec(oa, na, "tac_rotation: oa"), (int64_t) XLENGTH(so),
                         ivec(so, ns, "tac_rotation: so"), 0.0, (int64_t) XLENGTH(H), REAL(H), rows, &nrows, &code,
                         &aus_n, &aus_row, &aus_a, &los_a, &can_n, &can_row);
    finish(&cx, st, 2);
    SET_VECTOR_ELT(out, 0, H);
    SET_VECTOR_ELT(out, 1, idx_vec(rows, nrows));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 3, Rf_ScalarReal((double) aus_n));
    SET_VECTOR_ELT(out, 4, Rf_ScalarReal((double) aus_row));
    SET_VECTOR_ELT(out, 5, Rf_ScalarInteger(aus_a + 1));
    SET_VECTOR_ELT(out, 6, Rf_ScalarInteger(los_a + 1));
    SET_VECTOR_ELT(out, 7, Rf_ScalarReal((double) can_n));
    SET_VECTOR_ELT(out, 8, Rf_ScalarReal((double) can_row));
    UNPROTECT(2);
    return out;
}

/* Risiko des Portfolios: list(rs, pr, move, ppy, vol, vol_move, code); kurs Liste von k double-Spalten */
SEXP C_sl_tac_risk_vol(SEXP kurs, SEXP Wr, SEXP day, SEXP window, SEXP ppy_mode, SEXP ppy_in, SEXP measure, SEXP q,
                       SEXP alpha, SEXP est, SEXP lambda, SEXP handel)
{
    sl_ctx cx;
    R_xlen_t n, k, j;
    int st, code = 0;
    double ppy = 0;
    const double **kp;
    int64_t *kl;
    static const char *nm[] = {"rs", "pr", "move", "ppy", "vol", "vol_move", "code"};
    dmat(Wr, &n, &k, "tac_risk_vol: Wr");
    need_real(day, "tac_risk_vol: day");
    if (TYPEOF(kurs) != VECSXP || XLENGTH(kurs) != k || XLENGTH(day) != n) bad("tac_risk_vol: kurs");
    /* seit 1.7.0: handel = Handelstage der Risikoanlagen (logisch, n) oder NULL */
    if (handel != R_NilValue && (TYPEOF(handel) != LGLSXP || XLENGTH(handel) != n)) bad("tac_risk_vol: handel");
    kp = (const double **) R_alloc((size_t) (k > 0 ? k : 1), sizeof(double *));
    kl = (int64_t *) R_alloc((size_t) (k > 0 ? k : 1), sizeof(int64_t));
    for (j = 0; j < k; j++) {
        SEXP c = VECTOR_ELT(kurs, j);
        need_real(c, "tac_risk_vol: kurs");
        if (XLENGTH(c) != n) bad("tac_risk_vol: kurs");
        kp[j] = REAL(c);
        kl[j] = (int64_t) XLENGTH(c);
    }
    SEXP out = PROTECT(liste(7, nm)), rs = PROTECT(Rf_allocVector(REALSXP, n)), pr = PROTECT(Rf_allocVector(REALSXP, n)),
         mv = PROTECT(Rf_allocVector(LGLSXP, n)), vol = PROTECT(Rf_allocVector(REALSXP, n)),
         vm = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_tac_risk_vol(&cx, n, k, (int64_t) XLENGTH(kurs), kl, kp, (int64_t) XLENGTH(Wr), REAL(Wr),
                         (int64_t) XLENGTH(day), REAL(day), handel != R_NilValue ? (int64_t) XLENGTH(handel) : 0,
                         handel != R_NilValue ? LOGICAL(handel) : NULL,
                         int64_1(window, "tac_risk_vol: window"),
                         (int) num1(ppy_mode, "tac_risk_vol: ppy_mode"), num1(ppy_in, "tac_risk_vol: ppy"),
                         (int) num1(measure, "tac_risk_vol: measure"), num1(q, "tac_risk_vol: q"),
                         num1(alpha, "tac_risk_vol: alpha"), (int) num1(est, "tac_risk_vol: est"),
                         num1(lambda, "tac_risk_vol: lambda"), REAL(rs), REAL(pr), LOGICAL(mv), &ppy, REAL(vol),
                         REAL(vm), &code);
    finish(&cx, st, 6);
    SET_VECTOR_ELT(out, 0, rs);
    SET_VECTOR_ELT(out, 1, pr);
    SET_VECTOR_ELT(out, 2, mv);
    SET_VECTOR_ELT(out, 3, Rf_ScalarReal(ppy));
    SET_VECTOR_ELT(out, 4, vol);
    SET_VECTOR_ELT(out, 5, vm);
    SET_VECTOR_ELT(out, 6, Rf_ScalarInteger(code));
    UNPROTECT(6);
    return out;
}

/* Exposure der Zielvolatilitaet: list(expo, ref, cm, code); cushion NaN = ohne (cm NULL) */
SEXP C_sl_tac_exposure_tv(SEXP day, SEXP unit, SEXP vol, SEXP reference, SEXP target, SEXP pr, SEXP cushion,
                          SEXP cushion_window, SEXP max_exposure, SEXP min_exposure, SEXP exponent, SEXP risk_floor,
                          SEXP handel)
{
    sl_ctx cx;
    R_xlen_t n;
    int st, code = 0;
    double cu = num1(cushion, "tac_exposure_tv: cushion");
    static const char *nm[] = {"expo", "ref", "cm", "code"};
    need_real(day, "tac_exposure_tv: day");
    need_real(vol, "tac_exposure_tv: vol");
    need_real(pr, "tac_exposure_tv: pr");
    n = XLENGTH(day);
    if (XLENGTH(vol) != n || XLENGTH(pr) != n) bad("tac_exposure_tv: Laengen");
    SEXP out = PROTECT(liste(4, nm)), ex = PROTECT(Rf_allocVector(REALSXP, n)), rf = PROTECT(Rf_allocVector(REALSXP, n)),
         cm = PROTECT(isnan(cu) ? R_NilValue : Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_tac_exposure_tv(&cx, n, REAL(day), (int) num1(unit, "tac_exposure_tv: unit"),
                            Rf_isNull(handel) ? 0 : (int64_t) XLENGTH(handel),
                            tac_handel(handel, n, "tac_exposure_tv: handel"), (int64_t) XLENGTH(vol), REAL(vol),
                            (int) num1(reference, "tac_exposure_tv: reference"), num1(target, "tac_exposure_tv: target"),
                            (int64_t) XLENGTH(pr), REAL(pr), cu,
                            int64_1(cushion_window, "tac_exposure_tv: cushion_window"),
                            num1(max_exposure, "tac_exposure_tv: max_exposure"),
                            num1(min_exposure, "tac_exposure_tv: min_exposure"),
                            num1(exponent, "tac_exposure_tv: exponent"), num1(risk_floor, "tac_exposure_tv: risk_floor"),
                            0, NULL, 0, REAL(ex), REAL(rf), isnan(cu) ? NULL : REAL(cm), &code);
    finish(&cx, st, 4);
    SET_VECTOR_ELT(out, 0, ex);
    SET_VECTOR_ELT(out, 1, rf);
    SET_VECTOR_ELT(out, 2, cm);
    SET_VECTOR_ELT(out, 3, Rf_ScalarInteger(code));
    UNPROTECT(4);
    return out;
}

/* Exposure der bedingten Steuerung: list(grid, th, state, expo, code, jahre); lower, target NaN = ohne */
SEXP C_sl_tac_exposure_cv(SEXP day, SEXP unit, SEXP vol, SEXP vol_move, SEXP par, SEXP fixed, SEXP handel)
{
    sl_ctx cx;
    R_xlen_t n, i;
    int st, code = 0;
    int64_t ng = 0, *grid;
    double jahre = 0, *th;
    const double *p;
    static const char *nm[] = {"grid", "th", "state", "expo", "code", "jahre"};
    need_real(day, "tac_exposure_cv: day");
    need_real(vol, "tac_exposure_cv: vol");
    need_real(vol_move, "tac_exposure_cv: vol_move");
    need_real(par, "tac_exposure_cv: par");
    n = XLENGTH(day);
    if (XLENGTH(vol) != n || XLENGTH(vol_move) != n || XLENGTH(par) != 10) bad("tac_exposure_cv: Laengen");
    p = REAL(par);   /* base, upper, lower, target, min_history, min_exposure, max_exposure, high, low, unbenutzt */
    grid = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    th = (double *) R_alloc((size_t) (n > 0 ? 3 * n : 1), sizeof(double));
    SEXP out = PROTECT(liste(6, nm)), stt = PROTECT(Rf_allocVector(INTSXP, n)), ex = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_tac_exposure_cv(&cx, n, REAL(day), (int) num1(unit, "tac_exposure_cv: unit"),
                            Rf_isNull(handel) ? 0 : (int64_t) XLENGTH(handel),
                            tac_handel(handel, n, "tac_exposure_cv: handel"), (int64_t) XLENGTH(vol), REAL(vol),
                            (int64_t) XLENGTH(vol_move), REAL(vol_move), p[0], p[1], p[2], p[3], p[4], p[5], p[6],
                            lgl1(fixed, "tac_exposure_cv: fixed"), p[7], p[8], 0, NULL, 0, grid, &ng,
                            (int64_t) (n > 0 ? 3 * n : 1), th, INTEGER(stt), REAL(ex), &code, &jahre);
    finish(&cx, st, 3);
    SEXP thm = PROTECT(Rf_allocMatrix(REALSXP, int_n(ng, "sl_tac_exposure_cv", "ng"), 3));
    for (i = 0; i < ng; i++) for (int j = 0; j < 3; j++) REAL(thm)[j * ng + i] = th[3 * i + j];
    SET_VECTOR_ELT(out, 0, idx_vec(grid, ng));
    SET_VECTOR_ELT(out, 1, thm);
    SET_VECTOR_ELT(out, 2, stt);
    SET_VECTOR_ELT(out, 3, ex);
    SET_VECTOR_ELT(out, 4, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 5, Rf_ScalarReal(jahre));
    UNPROTECT(4);
    return out;
}

/* Risikoteil skalieren: Matrix n x (k + 1); regel (seit 1.7.0) 0 Ziel fuer den Risikoteil, 1 fuer das Depot */
SEXP C_sl_tac_risk_weights(SEXP Wr, SEXP rs, SEXP expo, SEXP regel)
{
    sl_ctx cx;
    R_xlen_t n, k;
    int st;
    dmat(Wr, &n, &k, "tac_risk_weights: Wr");
    need_real(rs, "tac_risk_weights: rs");
    need_real(expo, "tac_risk_weights: expo");
    if (XLENGTH(rs) != n || XLENGTH(expo) != n) bad("tac_risk_weights: Laengen");
    SEXP W = PROTECT(Rf_allocMatrix(REALSXP, (int) n, int_n((int64_t) k + 1, "sl_tac_risk_weights", "k + 1")));
    ctx_init(&cx);
    st = sl_tac_risk_weights(&cx, n, k, (int64_t) XLENGTH(Wr), REAL(Wr), (int64_t) XLENGTH(rs), REAL(rs),
                             (int64_t) XLENGTH(expo), REAL(expo), (int) num1(regel, "tac_risk_weights: regel"),
                             (int64_t) XLENGTH(W), REAL(W));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return W;
}

/* Mischung: Matrix n x nout; w Liste der Summanden (double, je n), col 1-basiert */
SEXP C_sl_tac_blend(SEXP n_, SEXP nout_, SEXP col, SEXP share, SEXP w)
{
    sl_ctx cx;
    R_xlen_t n = int64_1(n_, "tac_blend: n"), nout = int64_1(nout_, "tac_blend: nout"), nt, t;
    int st;
    const double **wp;
    int64_t *wl;
    if (TYPEOF(w) != VECSXP) bad("tac_blend: w");
    nt = XLENGTH(w);
    need_real(share, "tac_blend: share");
    if (XLENGTH(share) != nt) bad("tac_blend: share");
    wp = (const double **) R_alloc((size_t) (nt > 0 ? nt : 1), sizeof(double *));
    wl = (int64_t *) R_alloc((size_t) (nt > 0 ? nt : 1), sizeof(int64_t));
    for (t = 0; t < nt; t++) {
        SEXP c = VECTOR_ELT(w, t);
        need_real(c, "tac_blend: w");
        if (XLENGTH(c) != n) bad("tac_blend: w");
        wp[t] = REAL(c);
        wl[t] = (int64_t) XLENGTH(c);
    }
    SEXP W = PROTECT(Rf_allocMatrix(REALSXP, int_n(n, "sl_tac_blend", "n"), int_n(nout, "sl_tac_blend", "nout")));
    ctx_init(&cx);
    st = sl_tac_blend(&cx, n, nout, nt, ivec(col, nt, "tac_blend: col"), (int64_t) XLENGTH(share), REAL(share), nt, wl,
                      wp, (int64_t) XLENGTH(W), REAL(W));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return W;
}

/* Glidepath: Matrix n x k */
SEXP C_sl_tac_glide(SEXP day, SEXP unit, SEXP f, SEXP t, SEXP s, SEXP e, SEXP handel)
{
    sl_ctx cx;
    R_xlen_t n, k;
    int st;
    need_real(day, "tac_glide: day");
    need_real(f, "tac_glide: f");
    need_real(t, "tac_glide: t");
    n = XLENGTH(day); k = XLENGTH(f);
    if (XLENGTH(t) != k) bad("tac_glide: t");
    SEXP W = PROTECT(Rf_allocMatrix(REALSXP, int_n(n, "sl_tac_glide", "n"), int_n(k, "sl_tac_glide", "k")));
    ctx_init(&cx);
    st = sl_tac_glide(&cx, n, REAL(day), (int) num1(unit, "tac_glide: unit"),
                      Rf_isNull(handel) ? 0 : (int64_t) XLENGTH(handel), tac_handel(handel, n, "tac_glide: handel"),
                      k, REAL(f), (int64_t) XLENGTH(t), REAL(t), num1(s, "tac_glide: s"), num1(e, "tac_glide: e"),
                      (int64_t) XLENGTH(W), REAL(W));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return W;
}

/* Gewichte und Termine von tactical_simulation: list(W, change, ev, switches, w0, src); handel NULL oder logisch n x kh;
 * regel 0 (1.6.6) oder 1 (seit 1.7.0: Zielgewichte ab Handelstagen, Pflege und Sparplan auf Handelstagen) */
SEXP C_sl_tac_lag(SEXP day, SEXP wday, SEXP Wall, SEXP handel, SEXP lag, SEXP rebal_unit, SEXP dca_day, SEXP regel)
{
    sl_ctx cx;
    R_xlen_t n, nw, k, kh = 1;
    int st;
    int64_t sw = 0;
    int64_t *src;
    static const char *nm[] = {"W", "change", "ev", "switches", "w0", "src"};
    need_real(day, "tac_lag: day");
    need_real(wday, "tac_lag: wday");
    dmat(Wall, &nw, &k, "tac_lag: Wall");
    n = XLENGTH(day);
    if (XLENGTH(wday) != nw) bad("tac_lag: wday");
    if (!Rf_isNull(handel)) {
        if (TYPEOF(handel) != LGLSXP && TYPEOF(handel) != INTSXP) bad("tac_lag: handel");
        if (XLENGTH(handel) % (n > 0 ? n : 1) != 0) bad("tac_lag: handel");
        kh = n > 0 ? XLENGTH(handel) / n : 1;
    }
    if (!Rf_isNull(dca_day)) need_real(dca_day, "tac_lag: dca_day");
    src = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    SEXP out = PROTECT(liste(6, nm)), W = PROTECT(Rf_allocMatrix(REALSXP, int_n(n, "sl_tac_lag", "n"), (int) k)),
         ch = PROTECT(Rf_allocVector(LGLSXP, n)), ev = PROTECT(Rf_allocVector(LGLSXP, n)),
         w0 = PROTECT(Rf_allocVector(REALSXP, k));
    ctx_init(&cx);
    st = sl_tac_lag(&cx, n, REAL(day), nw, REAL(wday), k, (int64_t) XLENGTH(Wall), REAL(Wall), kh,
                    Rf_isNull(handel) ? 0 : (int64_t) XLENGTH(handel),
                    Rf_isNull(handel) ? NULL : (TYPEOF(handel) == LGLSXP ? LOGICAL(handel) : INTEGER(handel)),
                    int64_1(lag, "tac_lag: lag"), (int) num1(rebal_unit, "tac_lag: rebal_unit"),
                    Rf_isNull(dca_day) ? 0 : XLENGTH(dca_day), Rf_isNull(dca_day) ? 0 : (int64_t) XLENGTH(dca_day),
                    Rf_isNull(dca_day) ? NULL : REAL(dca_day), (int) num1(regel, "tac_lag: regel"),
                    (int64_t) XLENGTH(W), REAL(W), LOGICAL(ch), LOGICAL(ev), &sw, REAL(w0), src);
    finish(&cx, st, 5);
    SET_VECTOR_ELT(out, 0, W);
    SET_VECTOR_ELT(out, 1, ch);
    SET_VECTOR_ELT(out, 2, ev);
    SET_VECTOR_ELT(out, 3, Rf_ScalarInteger(sw < 0 ? NA_INTEGER : (int) sw));
    SET_VECTOR_ELT(out, 4, w0);
    SET_VECTOR_ELT(out, 5, idx_vec(src, n));
    UNPROTECT(5);
    return out;
}

} // extern "C"
