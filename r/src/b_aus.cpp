/* r/src/b_aus.cpp -- .Call-Hüllen des Bereichs AUS (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_aus_research.h"

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_aus_research.h), je Rechenart eine .Call-Huelle
// mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite in
// R/aus_withdrawal.R, R/dsh_plot_dashboard.R, R/aus_deep_analysis.R und R/aus_analysis_tests.R)
// ---------------------------------------------------------------------------

// Index und Tagesrenditen aus Depotwert und Zahlungen (op 37, result_index und .dashboard_returns): x = (w (n), F (n x
// a), t (nt, 0 oder n)), art 0 result_index / 1 .dashboard_returns, base -> out 2 n bzw. (n - 1) + 2 n
extern "C" SEXP C_aus_twr(SEXP s_x, SEXP s_n, SEXP s_a, SEXP s_nt, SEXP s_art, SEXP s_base, SEXP s_nout) {
  return sl::rv_call("aus_twr", 37, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[5] = {sl::as_double(s_n), sl::as_double(s_a), sl::as_double(s_nt), sl::as_double(s_art), sl::as_double(s_base)};
    return simlev::rv_op_37(nx, x, 5, par, nout, out, nullptr);
  });
}

// .da_deflate (op 59 Art 0): x = (Tage (n), Preisindex (nc, 0 oder n), Werte (n), Depotwert (nw), Zahlungen (nf)),
// inflation (bei nc = 0) -> out 2 + 2 n + nw + nf (Merker NA, erste Zeile mit Wert, Faktor, reale Reihen)
extern "C" SEXP C_aus_da_deflate(SEXP s_x, SEXP s_n, SEXP s_nc, SEXP s_nw, SEXP s_nf, SEXP s_inflation, SEXP s_nout) {
  return sl::rv_call("aus_da_deflate", 59, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[6] = {0, sl::as_double(s_n), sl::as_double(s_nc), sl::as_double(s_nw), sl::as_double(s_nf), sl::as_double(s_inflation)};
    return simlev::rv_da_0(nx, x, 6, par, nout, out);
  });
}

// .da_mwrr (op 59 Art 1): x = (Tage (n), Depotwert (n), Zahlungen (nf)), start -> out 5 + 2 n (Code, CAGR, Horizont,
// Endwert, Zahl der Zahlungen, Zeiten, Betraege von .xirr_rate)
extern "C" SEXP C_aus_da_mwrr(SEXP s_x, SEXP s_n, SEXP s_nf, SEXP s_start, SEXP s_nout) {
  return sl::rv_call("aus_da_mwrr", 59, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {1, sl::as_double(s_n), sl::as_double(s_nf), sl::as_double(s_start)};
    return simlev::rv_da_1(nx, x, 4, par, nout, out);
  });
}

// sum(buys) + sum(sells) (op 59 Art 2): x = (buys (nb), sells) -> out 1
extern "C" SEXP C_aus_da_trades(SEXP s_x, SEXP s_nb, SEXP s_nout) {
  return sl::rv_call("aus_da_trades", 59, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {2, sl::as_double(s_nb)};
    return simlev::rv_da_2(nx, x, 2, par, nout, out);
  });
}

// colMeans(M[, 1:12], na.rm = TRUE) (op 59 Art 3): x = M (nr x 12, spaltenweise) -> out 12
extern "C" SEXP C_aus_season_means(SEXP s_x, SEXP s_nr, SEXP s_nout) {
  return sl::rv_call("aus_season_means", 59, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {3, sl::as_double(s_nr)};
    return simlev::rv_da_3(nx, x, 2, par, nout, out);
  });
}

// v / cummax(v) - 1 (op 59 Art 4) -> out nx
extern "C" SEXP C_aus_dd_line(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("aus_dd_line", 59, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {4};
    return simlev::rv_da_4(nx, x, 1, par, nout, out);
  });
}

// Jahresenden von result_heatmap (op 60 Art 3): x = (Tage (m), filled (m), Werte (m)), max_years -> out 2 m + 6 (ohne
// Luecken, Jahre, Haltedauer, Zahl k, Jahresenden, Werte)
extern "C" SEXP C_aus_heatmap_ends(SEXP s_x, SEXP s_m, SEXP s_max_years, SEXP s_nout) {
  return sl::rv_call("aus_heatmap_ends", 60, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {3, sl::as_double(s_m), sl::as_double(s_max_years)};
    return simlev::rv_optat_3(nx, x, 3, par, nout, out);
  });
}

// Matrix und Zusammenfassung von result_heatmap (op 60 Art 4): x = (Jahresenden (k), Werte (k)), ny Jahre, H
// Haltedauern -> out ny H + 5 H + ny + 1
extern "C" SEXP C_aus_heatmap_matrix(SEXP s_x, SEXP s_k, SEXP s_ny, SEXP s_H, SEXP s_nout) {
  return sl::rv_call("aus_heatmap_matrix", 60, s_x, s_nout,
                     [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {4, sl::as_double(s_k), sl::as_double(s_ny), sl::as_double(s_H)};
    return simlev::rv_optat_4(nx, x, 4, par, nout, out);
  });
}

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_aus_da.h"
#include "slc_gka_kal.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* 64-Bit-Größe als int (Abmessung oder Wert eines R-Objekts, kleine Anzahl): Bereich [0, 2^31 - 1], sonst Meldung */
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

/* optionales double-Feld der Laenge n (NULL erlaubt) */
static const double *opt_real(SEXP x, R_xlen_t n, const char *what)
{
    if (Rf_isNull(x)) return NULL;
    if (TYPEOF(x) != REALSXP || XLENGTH(x) != n) bad(what);
    return REAL(x);
}

/* .da_rf -> list(r, ann, cum, n_nan) */
SEXP C_sl_da_rf(SEXP day, SEXP rate, SEXP kk, SEXP defl)
{
    static const char *nm[] = {"r", "ann", "cum", "n_nan"};
    sl_ctx cx;
    int64_t nn[2] = {0, 0};
    double ann = 0;
    int st;
    need_real(day, "da_rf: day"); need_real(rate, "da_rf: rate");
    const R_xlen_t n = XLENGTH(day);
    if (n < 1 || XLENGTH(rate) != n || TYPEOF(kk) != INTSXP) bad("da_rf: Laengen");
    const R_xlen_t nk = XLENGTH(kk);
    const double *df = opt_real(defl, n, "da_rf: defl");
    SEXP out = PROTECT(liste(4, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocVector(REALSXP, nk > 0 ? nk - 1 : 0));
    SET_VECTOR_ELT(out, 2, Rf_allocVector(REALSXP, n));
    SET_VECTOR_ELT(out, 3, Rf_allocVector(REALSXP, 2));
    ctx_init(&cx);
    st = sl_da_rf(&cx, n, REAL(day), XLENGTH(rate), REAL(rate), df ? XLENGTH(defl) : 0, df, nk,
                  (const int32_t *) INTEGER(kk), XLENGTH(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 0)), &ann,
                  REAL(VECTOR_ELT(out, 2)), 2, nn);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 1, Rf_ScalarReal(ann));
    REAL(VECTOR_ELT(out, 3))[0] = (double) nn[0];
    REAL(VECTOR_ELT(out, 3))[1] = (double) nn[1];
    UNPROTECT(1);
    return out;
}

/* Periodenwerte -> list(idx, ret); unit 1 Monat, 2 Jahr */
SEXP C_sl_da_periods(SEXP day, SEXP value, SEXP unit)
{
    static const char *nm[] = {"idx", "ret"};
    sl_ctx cx;
    int64_t m = 0, *ix;
    double *rt;
    int st;
    need_real(day, "da_periods: day"); need_real(value, "da_periods: value");
    const R_xlen_t n = XLENGTH(day);
    if (n < 1 || XLENGTH(value) != n) bad("da_periods: Laengen");
    const int u = int1_strict(unit, "da_periods: unit");
    if (u != 1 && u != 2) bad("da_periods: unit");
    (void) int_n(n, "sl_da_periods", "n");   /* Zeilennummern (höchstens n) als R-Ganzzahl */
    ix = (int64_t *) R_alloc((size_t) n, sizeof(int64_t));
    rt = (double *) R_alloc((size_t) n, sizeof(double));
    ctx_init(&cx);
    st = sl_da_periods(&cx, n, REAL(day), XLENGTH(value), REAL(value), u == 1 ? SL_KAL_MONAT : SL_KAL_JAHR, &m, ix,
                       rt);
    finish(&cx, st, 0);
    SEXP out = PROTECT(liste(2, nm));
    SEXP a = Rf_allocVector(INTSXP, m); SET_VECTOR_ELT(out, 0, a);
    SEXP b = Rf_allocVector(REALSXP, m); SET_VECTOR_ELT(out, 1, b);
    for (int64_t k = 0; k < m; k++) { INTEGER(a)[k] = (int) ix[k]; REAL(b)[k] = rt[k]; }
    UNPROTECT(1);
    return out;
}

/* Drawdown-Episoden -> list(rows (nd x 3), depth, days (nd x 3)) */
SEXP C_sl_da_drawdowns(SEXP day, SEXP value)
{
    static const char *nm[] = {"rows", "depth", "days"};
    sl_ctx cx;
    int64_t nd = 0;
    int st;
    need_real(day, "da_drawdowns: day"); need_real(value, "da_drawdowns: value");
    const R_xlen_t n = XLENGTH(day);
    if (n < 1 || XLENGTH(value) != n) bad("da_drawdowns: Laengen");
    const R_xlen_t cap = (n + 1) / 2 + 1;
    int32_t *rows = (int32_t *) R_alloc((size_t) (3 * cap), sizeof(int32_t));
    double *dep = (double *) R_alloc((size_t) cap, sizeof(double)), *dys = (double *) R_alloc((size_t) (3 * cap), sizeof(double));
    ctx_init(&cx);
    st = sl_da_drawdowns(&cx, n, REAL(day), XLENGTH(value), REAL(value), &nd, 3 * cap, rows, cap, dep, 3 * cap, dys);
    finish(&cx, st, 0);
    SEXP out = PROTECT(liste(3, nm));
    const int ndi = int_n(nd, "sl_da_drawdowns", "nd");
    SEXP a = Rf_allocMatrix(INTSXP, ndi, 3); SET_VECTOR_ELT(out, 0, a);
    SEXP b = Rf_allocVector(REALSXP, nd); SET_VECTOR_ELT(out, 1, b);
    SEXP c = Rf_allocMatrix(REALSXP, ndi, 3); SET_VECTOR_ELT(out, 2, c);
    for (int64_t j = 0; j < 3 * nd; j++) { INTEGER(a)[j] = rows[j]; REAL(c)[j] = dys[j]; }
    for (int64_t j = 0; j < nd; j++) REAL(b)[j] = dep[j];
    UNPROTECT(1);
    return out;
}

/* Kennzahlen einer Reihe -> list(out, lgl, rw) */
SEXP C_sl_da_metrics(SEXP day, SEXP value, SEXP handel, SEXP rate, SEXP defl, SEXP b0, SEXP ppy, SEXP levels)
{
    static const char *nm[] = {"out", "lgl", "rw"};
    sl_ctx cx;
    int lg[2] = {0, 0}, st;
    int64_t rw[5];
    need_real(day, "da_metrics: day"); need_real(value, "da_metrics: value"); need_real(rate, "da_metrics: rate");
    need_real(levels, "da_metrics: levels");
    const R_xlen_t n = XLENGTH(day);
    if (n < 1 || XLENGTH(value) != n || XLENGTH(rate) != n || TYPEOF(handel) != LGLSXP || XLENGTH(handel) != n)
        bad("da_metrics: Laengen");
    const double *df = opt_real(defl, n, "da_metrics: defl");
    const int nl = int_n(XLENGTH(levels), "sl_da_metrics", "nlev");
    SEXP out = PROTECT(liste(3, nm));
    SEXP o = Rf_allocVector(REALSXP, SL_DA_NKZ + 4 * nl); SET_VECTOR_ELT(out, 0, o);
    SET_VECTOR_ELT(out, 1, Rf_allocVector(LGLSXP, 2));
    SET_VECTOR_ELT(out, 2, Rf_allocVector(REALSXP, 5));
    ctx_init(&cx);
    st = sl_da_metrics(&cx, n, REAL(day), XLENGTH(value), REAL(value), XLENGTH(handel), LOGICAL(handel), XLENGTH(rate),
                       REAL(rate), df ? XLENGTH(defl) : 0, df, num1(b0, "da_metrics: b0"), num1(ppy, "da_metrics: ppy"),
                       nl, REAL(levels), 0, XLENGTH(o), REAL(o), 2, lg, 5, rw);
    finish(&cx, st, 1);
    LOGICAL(VECTOR_ELT(out, 1))[0] = lg[0]; LOGICAL(VECTOR_ELT(out, 1))[1] = lg[1];
    for (int i = 0; i < 5; i++) REAL(VECTOR_ELT(out, 2))[i] = (double) rw[i];
    UNPROTECT(1);
    return out;
}

/* Rollierende Kennzahlen -> NULL (zu kurz) oder list(row, out (m x 6), n_nach_ende) */
SEXP C_sl_da_rolling(SEXP day, SEXP value, SEXP cum, SEXP day_b, SEXP val_b, SEXP w)
{
    static const char *nm[] = {"row", "out", "n_nach_ende"};
    sl_ctx cx;
    int64_t m = 0, ne = 0;
    int st;
    need_real(day, "da_rolling: day"); need_real(value, "da_rolling: value"); need_real(cum, "da_rolling: cum");
    const R_xlen_t n = XLENGTH(day);
    if (n < 1 || XLENGTH(value) != n || XLENGTH(cum) != n) bad("da_rolling: Laengen");
    R_xlen_t nb = 0;
    if (!Rf_isNull(day_b)) {
        need_real(day_b, "da_rolling: day_b"); need_real(val_b, "da_rolling: val_b");
        nb = XLENGTH(day_b);
        if (XLENGTH(val_b) != nb) bad("da_rolling: Laengen b");
    }
    const double wd = num1(w, "da_rolling: w");
    if (!(wd >= 1) || wd != (double) (int64_t) wd) bad("da_rolling: w");
    int32_t *row = (int32_t *) R_alloc((size_t) n + 1, sizeof(int32_t));
    double *o = (double *) R_alloc((size_t) (6 * (n + 1)), sizeof(double));
    ctx_init(&cx);
    st = sl_da_rolling(&cx, n, REAL(day), XLENGTH(value), REAL(value), XLENGTH(cum), REAL(cum), nb,
                       nb ? REAL(day_b) : NULL, nb ? XLENGTH(val_b) : 0, nb ? REAL(val_b) : NULL, (int64_t) wd,
                       1 /* seit 1.7.0: nach dem Benchmarkende NA */, &m, row, 6 * (n + 1), o, &ne);
    finish(&cx, st, 0);
    if (m == 0) return R_NilValue;
    SEXP out = PROTECT(liste(3, nm));
    SEXP a = Rf_allocVector(INTSXP, m); SET_VECTOR_ELT(out, 0, a);
    SEXP b = Rf_allocMatrix(REALSXP, int_n(m, "sl_da_rolling", "m"), 6); SET_VECTOR_ELT(out, 1, b);
    for (int64_t j = 0; j < m; j++) INTEGER(a)[j] = row[j];
    memcpy(REAL(b), o, (size_t) (6 * m) * sizeof(double));
    SET_VECTOR_ELT(out, 2, Rf_ScalarReal((double) ne));
    UNPROTECT(1);
    return out;
}

/* Benchmark-Kennzahlen -> list(out (14), nkeep, code, sd0 (3, logisch), n_nan (2)) */
SEXP C_sl_da_benchmark(SEXP day_s, SEXP val_s, SEXP handel_s, SEXP rate, SEXP defl, SEXP day_b, SEXP val_b,
                       SEXP handel_b, SEXP ppy, SEXP cagr_s, SEXP cagr_b)
{
    static const char *nm[] = {"out", "nkeep", "code", "sd0", "n_nan"};
    sl_ctx cx;
    int64_t nk = 0, nn[2] = {0, 0};
    int sd0[3] = {0, 0, 0}, code = 0, st;
    need_real(day_s, "da_benchmark: day_s"); need_real(val_s, "da_benchmark: val_s"); need_real(rate, "da_benchmark: rate");
    need_real(day_b, "da_benchmark: day_b"); need_real(val_b, "da_benchmark: val_b");
    const R_xlen_t ns = XLENGTH(day_s), nb = XLENGTH(day_b);
    if (ns < 1 || nb < 1 || XLENGTH(val_s) != ns || XLENGTH(rate) != ns || TYPEOF(handel_s) != LGLSXP ||
        XLENGTH(handel_s) != ns || XLENGTH(val_b) != nb || TYPEOF(handel_b) != LGLSXP || XLENGTH(handel_b) != nb)
        bad("da_benchmark: Laengen");
    const double *df = opt_real(defl, ns, "da_benchmark: defl");
    SEXP out = PROTECT(liste(5, nm));
    SEXP o = Rf_allocVector(REALSXP, 14); SET_VECTOR_ELT(out, 0, o);
    for (int i = 0; i < 14; i++) REAL(o)[i] = NA_REAL;
    ctx_init(&cx);
    st = sl_da_benchmark(&cx, ns, REAL(day_s), XLENGTH(val_s), REAL(val_s), XLENGTH(handel_s), LOGICAL(handel_s),
                         XLENGTH(rate), REAL(rate), df ? XLENGTH(defl) : 0, df, nb, REAL(day_b), XLENGTH(val_b),
                         REAL(val_b), XLENGTH(handel_b), LOGICAL(handel_b), num1(ppy, "da_benchmark: ppy"),
                         num1(cagr_s, "da_benchmark: cagr_s"), num1(cagr_b, "da_benchmark: cagr_b"), 1, XLENGTH(o),
                         REAL(o), &nk, 3, sd0, 2, nn, &code);   /* seit 1.7.0 Regel 1 */
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(int_n(nk, "sl_da_benchmark", "nkeep")));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(code));
    SEXP w = Rf_allocVector(LGLSXP, 3); SET_VECTOR_ELT(out, 3, w);
    for (int i = 0; i < 3; i++) LOGICAL(w)[i] = sd0[i] != 0;
    SEXP a = Rf_allocVector(REALSXP, 2); SET_VECTOR_ELT(out, 4, a);
    REAL(a)[0] = (double) nn[0]; REAL(a)[1] = (double) nn[1];
    UNPROTECT(1);
    return out;
}

/* Korrelationen auf gemeinsamen Tagen -> list(code, Cd (k x k), Cm (k x k), sd0 (2, logisch)); n integer k, day/val
 * hintereinander */
SEXP C_sl_da_cor(SEXP n, SEXP day, SEXP val, SEXP handel)
{
    static const char *nm[] = {"code", "Cd", "Cm", "sd0"};
    sl_ctx cx;
    int64_t nc = 0, mm = 0, tot = 0;
    int sd0[2] = {0, 0}, code = 1, st;
    need_real(day, "da_cor: day"); need_real(val, "da_cor: val");
    if (TYPEOF(n) != INTSXP || XLENGTH(n) < 1) bad("da_cor: n");
    const int k = int_n(XLENGTH(n), "sl_da_cor", "k");
    int64_t *nn = (int64_t *) R_alloc((size_t) k, sizeof(int64_t));
    for (int j = 0; j < k; j++) { if (INTEGER(n)[j] == NA_INTEGER || INTEGER(n)[j] < 0) bad("da_cor: n"); nn[j] = INTEGER(n)[j]; tot += nn[j]; }
    if (XLENGTH(day) != tot || XLENGTH(val) != tot) bad("da_cor: Laengen");
    /* seit 1.7.0: handel (logisch, hintereinander wie val; 1 = echter Wert) -> Regel 1 */
    if (handel != R_NilValue && (TYPEOF(handel) != LGLSXP || XLENGTH(handel) != tot)) bad("da_cor: handel");
    SEXP out = PROTECT(liste(4, nm));
    SEXP cd = Rf_allocMatrix(REALSXP, k, k); SET_VECTOR_ELT(out, 1, cd);
    SEXP cm = Rf_allocMatrix(REALSXP, k, k); SET_VECTOR_ELT(out, 2, cm);
    for (R_xlen_t i = 0; i < (R_xlen_t) k * k; i++) { REAL(cd)[i] = NA_REAL; REAL(cm)[i] = NA_REAL; }
    ctx_init(&cx);
    st = sl_da_cor(&cx, k, nn, XLENGTH(day), REAL(day), XLENGTH(val), REAL(val),
                   handel != R_NilValue ? XLENGTH(handel) : 0, handel != R_NilValue ? LOGICAL(handel) : NULL,
                   handel != R_NilValue ? 1 : 0, &nc, &mm, XLENGTH(cd), REAL(cd), XLENGTH(cm), REAL(cm), 2, sd0, &code);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 0, Rf_ScalarInteger(code));
    SEXP w = Rf_allocVector(LGLSXP, 2); SET_VECTOR_ELT(out, 3, w);
    LOGICAL(w)[0] = sd0[0] != 0; LOGICAL(w)[1] = sd0[1] != 0;
    UNPROTECT(1);
    return out;
}

/* Zeilen einer Eingabereihe -> list(rows (1-basiert), n_ohne, n_doppelt, code) */
SEXP C_sl_da_reihe(SEXP day, SEXP value)
{
    static const char *nm[] = {"rows", "n_ohne", "n_doppelt", "code"};
    sl_ctx cx;
    int64_t m = 0, no = 0, nd = 0;
    int code = 0, st;
    need_real(day, "da_reihe: day"); need_real(value, "da_reihe: value");
    const R_xlen_t n = XLENGTH(day);
    if (XLENGTH(value) != n) bad("da_reihe: Laengen");
    (void) int_n(n, "sl_da_reihe", "n");   /* Zeilennummern und Anzahlen (höchstens n) als R-Ganzzahl */
    int64_t *rw = (int64_t *) R_alloc((size_t) n + 1, sizeof(int64_t));
    ctx_init(&cx);
    st = sl_da_reihe(&cx, n, REAL(day), XLENGTH(value), REAL(value), &m, rw, &no, &nd, &code);
    finish(&cx, st, 0);
    SEXP out = PROTECT(liste(4, nm));
    SEXP a = Rf_allocVector(INTSXP, m); SET_VECTOR_ELT(out, 0, a);
    for (int64_t i = 0; i < m; i++) INTEGER(a)[i] = (int) rw[i];
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger((int) no));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger((int) nd));
    SET_VECTOR_ELT(out, 3, Rf_ScalarInteger(code));
    UNPROTECT(1);
    return out;
}

} /* extern "C" */
