/* r/src/b_boo.cpp -- .Call-Hüllen des Bereichs BOO (Registrierung in init.cpp). */

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_boo_bst.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */
#include "b_gzu.h"   /* Zufallszustand raw(32), Paar list(Ergebnis, Zustand) */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* Länge oder Anzahl aus einer 64-Bit-Quelle als int (kleine Anzahl, R-Abmessung oder R-Ganzzahl): Bereich prüfen */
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

static R_xlen_t dlen(SEXP x, const char *what)
{
    if (TYPEOF(x) != REALSXP) bad(what);
    return XLENGTH(x);
}

static SEXP lgl_of(R_xlen_t n, const unsigned char *m)
{
    SEXP v = Rf_allocVector(LGLSXP, n);
    for (R_xlen_t i = 0; i < n; i++) LOGICAL(v)[i] = m[i];
    return v;
}

/* Zuteilung -> list(n_variants, weight_alloc, n_sims, total, weight, n_zero) */
SEXP C_sl_bst_ess_alloc(SEXP ess, SEXP group, SEXP budget)
{
    static const char *nm[] = {"n_variants", "weight_alloc", "n_sims", "total", "weight", "n_zero"};
    sl_ctx cx;
    R_xlen_t m = dlen(ess, "ess_alloc: ess");
    int64_t nz = 0;
    int st;
    SEXP out = PROTECT(liste(6, nm));
    if (group != R_NilValue && (TYPEOF(group) != INTSXP || XLENGTH(group) != m)) bad("ess_alloc: group");
    for (int k = 0; k < 5; k++) SET_VECTOR_ELT(out, k, Rf_allocVector(REALSXP, m));
    ctx_init(&cx);
    st = sl_bst_ess_alloc(&cx, m, REAL(ess), group == R_NilValue ? 0 : (int64_t) XLENGTH(group),
                          group == R_NilValue ? NULL : INTEGER(group), num1(budget, "budget"),
                          REAL(VECTOR_ELT(out, 0)), REAL(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 2)),
                          REAL(VECTOR_ELT(out, 3)), REAL(VECTOR_ELT(out, 4)), &nz);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 5, Rf_ScalarReal((double) nz));
    UNPROTECT(1);
    return out;
}

/* .fit_tail -> list(out = c(thresh, scale, shape), method, ne, mask, code) */
SEXP C_sl_bst_fit_tail(SEXP x, SEXP prob, SEXP left, SEXP regel)
{
    static const char *nm[] = {"out", "method", "ne", "mask", "code"};
    sl_ctx cx;
    R_xlen_t n = dlen(x, "fit_tail: x");
    int meth = 0, code = 0, st;
    int64_t ne = 0;
    SEXP out = PROTECT(liste(5, nm)), o = Rf_allocVector(REALSXP, 3);
    SET_VECTOR_ELT(out, 0, o);
    unsigned char *mask = (unsigned char *) R_alloc(n > 0 ? n : 1, 1);
    ctx_init(&cx);
    st = sl_bst_fit_tail(&cx, n, REAL(x), num1(prob, "prob"), lgl1(left, "left"), int1_strict(regel, "regel"),
                         XLENGTH(o), REAL(o), &meth, &ne, mask, &code);
    finish(&cx, st, 1);
    SET_VECTOR_ELT(out, 1, Rf_ScalarInteger(meth));
    SET_VECTOR_ELT(out, 2, Rf_ScalarInteger(int_n(ne, "sl_bst_fit_tail", "ne")));
    SET_VECTOR_ELT(out, 3, lgl_of(n, mask));
    SET_VECTOR_ELT(out, 4, Rf_ScalarInteger(code));
    UNPROTECT(1);
    return out;
}

/* evt/tails -> list(out_l, out_r, method, ne, mask_l, mask_r, bulk, code, seite) */
SEXP C_sl_bst_tail_info(SEXP x, SEXP prob, SEXP art, SEXP both, SEXP regel)
{
    static const char *nm[] = {"out_l", "out_r", "method", "ne", "mask_l", "mask_r", "bulk", "code", "seite"};
    sl_ctx cx;
    R_xlen_t n = dlen(x, "tail_info: x");
    int meth[2] = {0, 0}, code = 0, seite = 0, st;
    int64_t ne[2] = {0, 0};
    SEXP out = PROTECT(liste(9, nm)), ol = Rf_allocVector(REALSXP, 3), orr;
    SET_VECTOR_ELT(out, 0, ol);
    orr = Rf_allocVector(REALSXP, 3);
    SET_VECTOR_ELT(out, 1, orr);
    unsigned char *ml = (unsigned char *) R_alloc(n > 0 ? n : 1, 1), *mr = (unsigned char *) R_alloc(n > 0 ? n : 1, 1),
                  *bk = (unsigned char *) R_alloc(n > 0 ? n : 1, 1);
    ctx_init(&cx);
    st = sl_bst_tail_info(&cx, n, REAL(x), num1(prob, "prob"), int1_strict(art, "art"), lgl1(both, "both"),
                          int1_strict(regel, "regel"), XLENGTH(ol), REAL(ol), XLENGTH(orr), REAL(orr),
                          (int64_t) (sizeof meth / sizeof meth[0]), meth, (int64_t) (sizeof ne / sizeof ne[0]), ne,
                          ml, mr, bk, &code, &seite);
    finish(&cx, st, 1);
    SEXP mv = Rf_allocVector(INTSXP, 2);
    SET_VECTOR_ELT(out, 2, mv);
    INTEGER(mv)[0] = meth[0]; INTEGER(mv)[1] = meth[1];
    SEXP nv = Rf_allocVector(INTSXP, 2);
    SET_VECTOR_ELT(out, 3, nv);
    INTEGER(nv)[0] = int_n(ne[0], "sl_bst_tail_info", "ne"); INTEGER(nv)[1] = int_n(ne[1], "sl_bst_tail_info", "ne");
    SET_VECTOR_ELT(out, 4, lgl_of(n, ml));
    SET_VECTOR_ELT(out, 5, lgl_of(n, mr));
    SET_VECTOR_ELT(out, 6, lgl_of(n, bk));
    SET_VECTOR_ELT(out, 7, Rf_ScalarInteger(code));
    SET_VECTOR_ELT(out, 8, Rf_ScalarInteger(seite));
    UNPROTECT(1);
    return out;
}

/* .prepare_regime_info -> list(vol, reg, P) */
SEXP C_sl_bst_regime_info(SEXP x, SEXP day, SEXP window, SEXP K)
{
    static const char *nm[] = {"vol", "reg", "P"};
    sl_ctx cx;
    R_xlen_t n = dlen(x, "regime_info: x");
    int k = int1_strict(K, "K"), st;
    if (day != R_NilValue && dlen(day, "regime_info: day") != n) bad("regime_info: day");
    SEXP out = PROTECT(liste(3, nm));
    SET_VECTOR_ELT(out, 0, Rf_allocVector(REALSXP, n));
    SET_VECTOR_ELT(out, 1, Rf_allocVector(INTSXP, n));
    SET_VECTOR_ELT(out, 2, Rf_allocMatrix(REALSXP, k > 0 ? k : 0, k > 0 ? k : 0));
    ctx_init(&cx);
    st = sl_bst_regime_info(&cx, n, REAL(x), day == R_NilValue ? 0 : (int64_t) XLENGTH(day),
                            day == R_NilValue ? NULL : REAL(day), num1(window, "window"), k, REAL(VECTOR_ELT(out, 0)),
                            INTEGER(VECTOR_ELT(out, 1)), XLENGTH(VECTOR_ELT(out, 2)), REAL(VECTOR_ELT(out, 2)));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* .prepare_ms_info nach dem Fit -> list(mu, phi, lambda, unc, delta, z, stat, pool_n, h0, kenn) (h0, kenn seit 1.7.1) */
SEXP C_sl_bst_ms_info(SEXP ex, SEXP reg, SEXP s2, SEXP om, SEXP al, SEXP be, SEXP ga, SEXP P, SEXP flags)
{
    static const char *nm[] = {"mu", "phi", "lambda", "unc", "delta", "z", "stat", "pool_n", "h0", "kenn"};
    sl_ctx cx;
    R_xlen_t n = dlen(ex, "ms_info: ex"), K = dlen(om, "ms_info: om");
    int st;
    if (TYPEOF(reg) != INTSXP || XLENGTH(reg) != n || dlen(s2, "ms_info: s2") != n || dlen(al, "ms_info: al") != K ||
        dlen(be, "ms_info: be") != K || dlen(ga, "ms_info: ga") != K || dlen(P, "ms_info: P") != K * K ||
        TYPEOF(flags) != INTSXP || XLENGTH(flags) != 3)
        bad("ms_info: Laengen");
    const int Ki = int_n(K, "sl_bst_ms_info", "K");
    SEXP out = PROTECT(liste(10, nm));
    for (int k = 0; k < 4; k++) SET_VECTOR_ELT(out, k, Rf_allocVector(REALSXP, K));
    SET_VECTOR_ELT(out, 4, Rf_allocMatrix(REALSXP, Ki, Ki));
    SET_VECTOR_ELT(out, 5, Rf_allocVector(REALSXP, n));
    SET_VECTOR_ELT(out, 6, Rf_allocVector(REALSXP, K));
    SET_VECTOR_ELT(out, 8, Rf_allocMatrix(REALSXP, Ki, Ki));
    SET_VECTOR_ELT(out, 9, Rf_allocVector(REALSXP, 3));
    int64_t *pn = (int64_t *) R_alloc(K > 0 ? K : 1, sizeof(int64_t));
    ctx_init(&cx);
    st = sl_bst_ms_info(&cx, n, Ki, REAL(ex), XLENGTH(reg), INTEGER(reg), XLENGTH(s2), REAL(s2), REAL(om),
                        XLENGTH(al), REAL(al), XLENGTH(be), REAL(be), XLENGTH(ga), REAL(ga), XLENGTH(P), REAL(P),
                        INTEGER(flags)[0], INTEGER(flags)[1], INTEGER(flags)[2], REAL(VECTOR_ELT(out, 0)),
                        REAL(VECTOR_ELT(out, 1)), REAL(VECTOR_ELT(out, 2)), REAL(VECTOR_ELT(out, 3)),
                        XLENGTH(VECTOR_ELT(out, 4)), REAL(VECTOR_ELT(out, 4)), REAL(VECTOR_ELT(out, 5)),
                        REAL(VECTOR_ELT(out, 6)), pn, XLENGTH(VECTOR_ELT(out, 8)), REAL(VECTOR_ELT(out, 8)),
                        XLENGTH(VECTOR_ELT(out, 9)), REAL(VECTOR_ELT(out, 9)));
    finish(&cx, st, 1);
    SEXP pv = Rf_allocVector(INTSXP, K);
    SET_VECTOR_ELT(out, 7, pv);
    for (R_xlen_t i = 0; i < K; i++) INTEGER(pv)[i] = int_n(pn[i], "sl_bst_ms_info", "pool_n");
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */

#include "slc_gpa_prep.h"

extern "C" {

static double num1_bad(SEXP x, const char *what)   /* Meldung ueber bad(), anders als num1 */
{
    if (TYPEOF(x) != REALSXP || XLENGTH(x) != 1) bad(what);
    return REAL(x)[0];
}

/* ── Bootstrap-Pfad: ret (n_out x k), idx (ganze Zahlen, 1-basiert), aux/aux_ratio (n_aux x na oder NULL),
 * aux_start (na oder NULL), level (na, logisch), letf (Matrix nL x 10: base, L, rate_col, rate, days_col, days,
 * rate_basis, ter_basis, expense, spread; Spalten 0-basiert, -1 = Wert, -2 = tage), tage (Kalendertage je Quellzeile
 * oder NULL; seit 1.7.0), start -> list(P, lv) oder NULL ── */
SEXP C_sl_boot_path(SEXP ret, SEXP idx, SEXP aux, SEXP aux_ratio, SEXP aux_start, SEXP level, SEXP letf, SEXP tage,
                    SEXP start)
{
    sl_ctx cx;
    SEXP dim, P, lv = R_NilValue, out;
    int64_t n_out, n_aux = 0, i, *ix;
    int k, na = 0, nL, l, st, *lev = NULL;
    sl_letf *L = NULL;
    if (TYPEOF(ret) != REALSXP || TYPEOF(idx) != INTSXP || TYPEOF(letf) != REALSXP ||
        (tage != R_NilValue && TYPEOF(tage) != REALSXP)) bad("boot_path: Typen");
    dim = Rf_getAttrib(ret, R_DimSymbol);
    if (TYPEOF(dim) != INTSXP || XLENGTH(dim) != 2) bad("boot_path: ret ist keine Matrix");
    n_out = INTEGER(dim)[0]; k = INTEGER(dim)[1];
    if (XLENGTH(idx) != n_out) bad("boot_path: idx");
    if (aux != R_NilValue) {
        dim = Rf_getAttrib(aux, R_DimSymbol);
        if (TYPEOF(aux) != REALSXP || TYPEOF(dim) != INTSXP || XLENGTH(dim) != 2) bad("boot_path: aux");
        n_aux = INTEGER(dim)[0]; na = INTEGER(dim)[1];
        if (aux_ratio != R_NilValue && (TYPEOF(aux_ratio) != REALSXP || XLENGTH(aux_ratio) != n_aux * na)) bad("boot_path: aux_ratio");
        if (aux_start != R_NilValue && (TYPEOF(aux_start) != REALSXP || XLENGTH(aux_start) != na)) bad("boot_path: aux_start");
        if (TYPEOF(level) != LGLSXP || XLENGTH(level) != na) bad("boot_path: level");
        lev = LOGICAL(level);
    }
    nL = int_n(XLENGTH(letf) / 10, "sl_boot_path", "nL");
    if (nL * 10 != XLENGTH(letf)) bad("boot_path: letf");
    ix = (int64_t *) R_alloc((size_t) (n_out > 0 ? n_out : 1), sizeof(int64_t));
    for (i = 0; i < n_out; i++) ix[i] = INTEGER(idx)[i];
    if (nL > 0) {
        const double *q = REAL(letf);
        L = (sl_letf *) R_alloc((size_t) nL, sizeof(sl_letf));
        for (l = 0; l < nL; l++) {                 /* Matrix nL x 10, spaltenweise */
            L[l].base = (int) q[l]; L[l].L = q[nL + l];
            L[l].rate_col = (int) q[2 * nL + l]; L[l].rate = q[3 * nL + l];
            L[l].days_col = (int) q[4 * nL + l]; L[l].days = q[5 * nL + l];
            L[l].rate_basis = q[6 * nL + l]; L[l].ter_basis = q[7 * nL + l];
            L[l].expense = q[8 * nL + l]; L[l].spread = q[9 * nL + l];
        }
    }
    const int nz = int_n(n_out + 1, "sl_boot_path", "n_out + 1");   /* Zeilen der R-Matrizen */
    P = PROTECT(Rf_allocMatrix(REALSXP, nz, k + nL + na));
    if (aux_ratio != R_NilValue && na > 0) lv = Rf_allocMatrix(REALSXP, nz, na);
    PROTECT(lv);
    ctx_init(&cx);
    /* aux_start nur mit Zusatzreihen (wie aux; der Kern liest es nur mit aux_ratio) */
    const int mit_start = aux_start != R_NilValue && na > 0;
    st = sl_boot_path(&cx, n_out, k, XLENGTH(ret), REAL(ret), XLENGTH(idx), ix, n_aux, na, na > 0 ? XLENGTH(aux) : 0,
                      na > 0 ? REAL(aux) : NULL, lv != R_NilValue ? XLENGTH(aux_ratio) : 0,
                      lv != R_NilValue ? REAL(aux_ratio) : NULL, mit_start ? XLENGTH(aux_start) : 0,
                      mit_start ? REAL(aux_start) : NULL, lev ? XLENGTH(level) : 0, lev, nL, L,
                      tage != R_NilValue ? (int64_t) XLENGTH(tage) : 0, tage != R_NilValue ? REAL(tage) : NULL,
                      num1_bad(start, "boot_path: start"), XLENGTH(P), REAL(P), lv != R_NilValue ? XLENGTH(lv) : 0,
                      lv != R_NilValue ? REAL(lv) : NULL);
    if (st < 0) finish(&cx, -st, 2);
    if (st == 0) { UNPROTECT(2); return R_NilValue; }
    out = PROTECT(Rf_allocVector(VECSXP, 2));
    SET_VECTOR_ELT(out, 0, P);
    SET_VECTOR_ELT(out, 1, lv);
    UNPROTECT(3);
    return out;
}

/* ── qt/pt auf mehreren Threads ── */
typedef int (*tmt_fn)(sl_ctx *, int64_t, const double *, double, int, double *, int);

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

static const int32_t *ivec(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != INTSXP || (n >= 0 && XLENGTH(x) != n))
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss integer%s sein", what, n >= 0 ? " passender Laenge" : "");
    return (const int32_t *) INTEGER(x);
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

/* ── GARCH ── */

/* ── GPD ── */

/* ── DCC ── */

/* ── Backcast ── */

/* ── MS-GARCH, HMM ── */

/* ── Bootstrap-Kerne (Zustand raw(32) -> list(Ergebnis, Zustand)) ── */

#define BOOT_BEGIN(state) sl_rng r; sl_ctx cx; int st; get_state(state, &r); ctx_init(&cx)

static int count_out(SEXP n_out)
{
    int v = int1_strict(n_out, "n_out");
    if (v < 0) Rf_errorcall(R_NilValue, "n_out muss >= 0 sein");
    return v;
}

SEXP C_sl_boot_idx_iid(SEXP state, SEXP n_src, SEXP n_out)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, no)), res;
    st = sl_boot_idx_iid(&cx, &r, int1_strict(n_src, "n_src"), no, (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_idx_block(SEXP state, SEXP n_src, SEXP n_out, SEXP bl, SEXP circ)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, no)), res;
    st = sl_boot_idx_block(&cx, &r, int1_strict(n_src, "n_src"), no, int1_strict(bl, "block_length"), lgl1(circ, "circular"),
                           (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_idx_stationary(SEXP state, SEXP n_src, SEXP n_out, SEXP L)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, no)), res;
    st = sl_boot_idx_stationary(&cx, &r, int1_strict(n_src, "n_src"), no, d1(L, "L"), (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_idx_regime(SEXP state, SEXP regimes, SEXP trans, SEXP n_out)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out), K, kc;
    const double *tr = dmat(trans, &K, &kc, "trans");
    SEXP out, res;
    if (kc != K) Rf_errorcall(R_NilValue, "interner Fehler: trans muss quadratisch sein");
    out = PROTECT(Rf_allocVector(INTSXP, no));
    st = sl_boot_idx_regime(&cx, &r, (int64_t) XLENGTH(regimes), ivec(regimes, -1, "regimes"), K, XLENGTH(trans), tr,
                            no, (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_idx_tails(SEXP state, SEXP n_out, SEXP pl, SEXP pr, SEXP bulk, SEXP left, SEXP right)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, no)), res;
    st = sl_boot_idx_tails(&cx, &r, no, d1(pl, "p_l"), d1(pr, "p_r"), (int64_t) XLENGTH(bulk),
                           ivec(bulk, -1, "bulk_idx"), (int64_t) XLENGTH(left), ivec(left, -1, "left_idx"),
                           (int64_t) XLENGTH(right), ivec(right, -1, "right_idx"),
                           (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_wild(SEXP state, SEXP ret, SEXP type)
{
    BOOT_BEGIN(state);
    int n, k;
    const double *x = dmat(ret, &n, &k, "returns");
    SEXP out = PROTECT(Rf_allocMatrix(REALSXP, n, k)), res;
    st = sl_boot_wild(&cx, &r, n, k, XLENGTH(ret), x, int1_strict(type, "type"), XLENGTH(out), REAL(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

SEXP C_sl_boot_reset(SEXP state, SEXP ret, SEXP p_break)
{
    BOOT_BEGIN(state);
    int n, k;
    const double *x = dmat(ret, &n, &k, "returns");
    SEXP out = PROTECT(Rf_allocMatrix(REALSXP, n, k)), res;
    st = sl_boot_reset(&cx, &r, n, k, XLENGTH(ret), x, d1(p_break, "p_break"), XLENGTH(out), REAL(out));
    finish(&cx, st, 1);
    res = pair(out, &r);
    UNPROTECT(1);
    return res;
}

static SEXP ret_idx(SEXP ret, SEXP idx)
{
    static const char *nm[] = {"ret", "idx"};
    SEXP el[2];
    el[0] = ret; el[1] = idx;
    return named(2, nm, el);
}

/* par_l, par_r = c(p, thresh, scale, shape); joint logisch (seit 1.7.0) */
SEXP C_sl_boot_evt(SEXP state, SEXP ret, SEXP base, SEXP joint, SEXP n_out, SEXP par_l, SEXP pool_l, SEXP par_r,
                   SEXP pool_r, SEXP bulk)
{
    BOOT_BEGIN(state);
    int n, k, no = count_out(n_out);
    const double *x = dmat(ret, &n, &k, "returns"), *a = dvec(par_l, 4, "par_l"), *b = dvec(par_r, 4, "par_r");
    SEXP out = PROTECT(Rf_allocMatrix(REALSXP, no, k)), idx = PROTECT(Rf_allocVector(INTSXP, no)), res, lst;
    st = sl_boot_evt(&cx, &r, n, k, XLENGTH(ret), x, int1_strict(base, "base"), Rf_asLogical(joint) == 1, no, a[0],
                     a[1], a[2], a[3], (int64_t) XLENGTH(pool_l), ivec(pool_l, -1, "pool_l"), b[0], b[1], b[2], b[3],
                     (int64_t) XLENGTH(pool_r), ivec(pool_r, -1, "pool_r"), (int64_t) XLENGTH(bulk),
                     ivec(bulk, -1, "bulk_idx"),
                     XLENGTH(out), REAL(out), (int32_t *) INTEGER(idx));
    finish(&cx, st, 2);
    lst = PROTECT(ret_idx(out, idx));
    res = pair(lst, &r);
    UNPROTECT(3);
    return res;
}

/* cross = list(cols (int, 0-basiert), mu, om, al, be, ratio (int), s2, z (Matrix n_src x m)); len[i] Länge von
   Element i + 1 (mu ... z) */
typedef struct {
    int m; const int32_t *cols, *ratio; const double *mu, *om, *al, *be, *s2, *z; int64_t len[7];
} cross_args;

static void get_cross(SEXP cr, int64_t n_src, const char *fn, cross_args *c)
{
    int zr, zc;
    if (TYPEOF(cr) != VECSXP || XLENGTH(cr) != 8) Rf_errorcall(R_NilValue, "interner Fehler: cross muss eine Liste mit 8 Elementen sein");
    c->m = int_n(XLENGTH(VECTOR_ELT(cr, 0)), fn, "m");
    c->cols = ivec(VECTOR_ELT(cr, 0), -1, "cross_cols");
    c->mu = dvec(VECTOR_ELT(cr, 1), c->m, "cmu");
    c->om = dvec(VECTOR_ELT(cr, 2), c->m, "com");
    c->al = dvec(VECTOR_ELT(cr, 3), c->m, "cal");
    c->be = dvec(VECTOR_ELT(cr, 4), c->m, "cbe");
    c->ratio = ivec(VECTOR_ELT(cr, 5), c->m, "cratio");
    c->s2 = dvec(VECTOR_ELT(cr, 6), c->m, "cs2");
    c->z = dmat(VECTOR_ELT(cr, 7), &zr, &zc, "z_cross");
    if (zc != c->m || (c->m > 0 && zr != n_src)) Rf_errorcall(R_NilValue, "interner Fehler: z_cross muss n_src x m sein");
    for (int i = 0; i < 7; i++) c->len[i] = XLENGTH(VECTOR_ELT(cr, i + 1));
}

/* Kopplung als Argumentfolge der Kerne (Länge vor jedem Feld) */
#define CROSS_ARGS(c) (c).m, (c).cols, (c).len[0], (c).mu, (c).len[1], (c).om, (c).len[2], (c).al, (c).len[3], (c).be, \
    (c).len[4], (c).ratio, (c).len[5], (c).s2, (c).len[6], (c).z

/* g = c(mu, omega, alpha, beta, gamma, s2_init) */
SEXP C_sl_boot_garch(SEXP state, SEXP n_out, SEXP base, SEXP k, SEXP g, SEXP z_base, SEXP valid, SEXP cross)
{
    BOOT_BEGIN(state);
    int no = count_out(n_out), kk = int1_strict(k, "k");
    const int64_t ns = XLENGTH(z_base);
    const double *p = dvec(g, 6, "garch");
    cross_args c;
    SEXP out, idx, lst, res;
    get_cross(cross, ns, "sl_boot_garch", &c);
    out = PROTECT(Rf_allocMatrix(REALSXP, no, kk));
    idx = PROTECT(Rf_allocVector(INTSXP, no));
    st = sl_boot_garch(&cx, &r, no, int1_strict(base, "base"), kk, p[0], p[1], p[2], p[3], p[4], p[5], ns, dvec(z_base, -1, "z_base"),
                       (int64_t) XLENGTH(valid), ivec(valid, -1, "valid"), CROSS_ARGS(c), XLENGTH(out), REAL(out),
                       (int32_t *) INTEGER(idx));
    finish(&cx, st, 2);
    lst = PROTECT(ret_idx(out, idx));
    res = pair(lst, &r);
    UNPROTECT(3);
    return res;
}

/* m = list(mu, omega, alpha, beta, gamma, phi, lambda, trans, delta, unc_var, stat_prob, h_start, vref); seit 1.7.1
   h_start K x K oder leer (Start im stationären Zustand wie bis 1.7.0), vref eine Zahl (0: keine Prüfung) */
SEXP C_sl_boot_ms_garch(SEXP state, SEXP n_out, SEXP base, SEXP k, SEXP m, SEXP pool_off, SEXP pool_idx,
                        SEXP z_base, SEXP cross)
{
    static const char *nm[] = {"ret", "idx", "regime", "hoch"};
    BOOT_BEGIN(state);
    int no = count_out(n_out), kk = int1_strict(k, "k"), K, tr, tc, dr, dc, i;
    const int64_t ns = XLENGTH(z_base);
    int32_t hoch = 0;
    const double *v[11], *hs = NULL;
    cross_args c;
    SEXP out, idx, reg, el[4], lst, res;
    if (TYPEOF(m) != VECSXP || XLENGTH(m) != 13) Rf_errorcall(R_NilValue, "interner Fehler: m muss eine Liste mit 13 Elementen sein");
    K = int_n(XLENGTH(VECTOR_ELT(m, 0)), "sl_boot_ms_garch", "K");
    for (i = 0; i < 7; i++) v[i] = dvec(VECTOR_ELT(m, i), K, "Regimeparameter");
    v[7] = dmat(VECTOR_ELT(m, 7), &tr, &tc, "trans");
    v[8] = dmat(VECTOR_ELT(m, 8), &dr, &dc, "delta");
    if (tr != K || tc != K || dr != K || dc != K) Rf_errorcall(R_NilValue, "interner Fehler: trans und delta muessen K x K sein");
    v[9] = dvec(VECTOR_ELT(m, 9), K, "unc_var");
    v[10] = dvec(VECTOR_ELT(m, 10), K, "stat_prob");
    if (XLENGTH(VECTOR_ELT(m, 11)) > 0) hs = dvec(VECTOR_ELT(m, 11), K * K, "h_start");
    const double vref = *dvec(VECTOR_ELT(m, 12), 1, "vref");
    get_cross(cross, ns, "sl_boot_ms_garch", &c);
    /* seit 1.6.4: pool_idx mindestens pool_off[K] lang, z_base double (bis 1.6.3 las der Kern dahinter) */
    {
        const int32_t *po = ivec(pool_off, K + 1, "pool_off");
        if (po[K] < 0 || (R_xlen_t) po[K] > XLENGTH(pool_idx))
            Rf_errorcall(R_NilValue, "interner Fehler: pool_idx kuerzer als pool_off[K + 1]");
        (void) dvec(z_base, -1, "z_base");
    }
    out = PROTECT(Rf_allocMatrix(REALSXP, no, kk));
    idx = PROTECT(Rf_allocVector(INTSXP, no));
    reg = PROTECT(Rf_allocVector(INTSXP, no));
#define ML(i) XLENGTH(VECTOR_ELT(m, (i)))
    st = sl_boot_ms_garch(&cx, &r, no, int1_strict(base, "base"), kk, K, v[0], ML(1), v[1], ML(2), v[2], ML(3), v[3],
                          ML(4), v[4], ML(5), v[5], ML(6), v[6], ML(7), v[7], ML(8), v[8], ML(9), v[9], ML(10), v[10],
                          hs ? ML(11) : 0, hs, vref, XLENGTH(pool_off), ivec(pool_off, K + 1, "pool_off"),
                          XLENGTH(pool_idx), ivec(pool_idx, -1, "pool_idx"), ns, REAL(z_base), CROSS_ARGS(c),
                          XLENGTH(out), REAL(out), (int32_t *) INTEGER(idx), (int32_t *) INTEGER(reg), &hoch);
#undef ML
    finish(&cx, st, 3);
    el[0] = out; el[1] = idx; el[2] = reg; el[3] = PROTECT(Rf_ScalarLogical(hoch != 0));
    lst = PROTECT(named(4, nm, el));
    res = pair(lst, &r);
    UNPROTECT(5);
    return res;
}

SEXP C_sl_assign_regimes(SEXP vol, SEXP thresh)
{
    sl_ctx cx;
    const int64_t n = XLENGTH(vol);
    int st;
    SEXP out = PROTECT(Rf_allocVector(INTSXP, n));
    ctx_init(&cx);
    st = sl_assign_regimes(&cx, n, dvec(vol, -1, "vol"), int_n(XLENGTH(thresh), "sl_assign_regimes", "nth"),
                           dvec(thresh, -1, "thresh"),
                           (int32_t *) INTEGER(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

SEXP C_sl_estimate_trans_mat(SEXP regimes, SEXP K, SEXP alpha)
{
    sl_ctx cx;
    int k = int1_strict(K, "K"), st;
    SEXP out;
    if (k < 1) Rf_errorcall(R_NilValue, "K muss >= 1 sein");
    out = PROTECT(Rf_allocMatrix(REALSXP, k, k));
    ctx_init(&cx);
    st = sl_estimate_trans_mat(&cx, (int64_t) XLENGTH(regimes), ivec(regimes, -1, "regimes"), k, d1(alpha, "alpha"),
                               XLENGTH(out), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */

#undef BOOT_BEGIN
#undef CROSS_ARGS
