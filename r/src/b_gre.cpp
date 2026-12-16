/* r/src/b_gre.cpp -- .Call-Hüllen des Bereichs GRE (Registrierung in init.cpp). */

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_gre_ret.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* Spalten einer double-Matrix mit n Zeilen (NULL: 0 Spalten) */
static R_xlen_t spalten(SEXP X, R_xlen_t n, const char *what)
{
    if (X == R_NilValue) return 0;
    if (TYPEOF(X) != REALSXP) bad(what);
    SEXP dm = Rf_getAttrib(X, R_DimSymbol);
    if (TYPEOF(dm) != INTSXP || XLENGTH(dm) != 2 || INTEGER(dm)[0] != n) bad(what);
    return INTEGER(dm)[1];
}

/* Abschnittsgrenzen (seit 1.7.0): logisch der Länge n (TRUE = hier beginnt ein neuer Abschnitt) oder NULL */
static unsigned char *grenze_von(SEXP g, R_xlen_t n, const char *what)
{
    if (g == R_NilValue) return NULL;
    if (TYPEOF(g) != LGLSXP || XLENGTH(g) != n) bad(what);
    unsigned char *u = (unsigned char *) R_alloc((size_t) (n > 0 ? n : 1), 1);
    for (R_xlen_t i = 0; i < n; i++) u[i] = LOGICAL(g)[i] == 1;
    return u;
}

/* Periodenrenditen -> list(rows, R nr x na, Z nr x nz, code); unit 0 Tag (handel logisch n), 1 Woche, 2 Monat; grenze
 * logisch n oder NULL (seit 1.7.0) */
SEXP C_sl_ret_dep(SEXP day, SEXP unit, SEXP handel, SEXP X, SEXP Z, SEXP drop_flat, SEXP regel, SEXP grenze)
{
    static const char *nm[] = {"rows", "R", "Z", "code", "gap"};
    sl_ctx cx;
    int64_t nr = 0;
    int st, code = 0;
    need_real(day, "ret_dep: day");
    const R_xlen_t n = XLENGTH(day);
    const R_xlen_t na = spalten(X, n, "ret_dep: X"), nz = spalten(Z, n, "ret_dep: Z");
    const R_xlen_t cap = n > 0 ? n : 1;
    int *hd = NULL;
    if (handel != R_NilValue) {                       /* which(handel): nur TRUE zählt */
        if (TYPEOF(handel) != LGLSXP || XLENGTH(handel) != n) bad("ret_dep: handel");
        hd = (int *) R_alloc((size_t) cap, sizeof(int));
        for (R_xlen_t i = 0; i < n; i++) hd[i] = LOGICAL(handel)[i] == 1;
    }
    int64_t *rows = (int64_t *) R_alloc((size_t) cap, sizeof(int64_t));
    double *R = (double *) R_alloc((size_t) (cap * (na > 0 ? na : 1)), sizeof(double));
    double *Zo = (double *) R_alloc((size_t) (cap * (nz > 0 ? nz : 1)), sizeof(double));
    int64_t *gp = (int64_t *) R_alloc((size_t) (na > 0 ? na : 1), sizeof(int64_t));
    const unsigned char *gr = grenze_von(grenze, n, "ret_dep: grenze");
    ctx_init(&cx);
    st = sl_ret_dep(&cx, n, REAL(day), int1_strict(unit, "ret_dep: unit"), hd ? (int64_t) XLENGTH(handel) : 0, hd, na,
                    na ? (int64_t) XLENGTH(X) : 0, na ? REAL(X) : NULL, nz, nz ? (int64_t) XLENGTH(Z) : 0,
                    nz ? REAL(Z) : NULL, NULL, gr ? (int64_t) XLENGTH(grenze) : 0, gr,
                    lgl1(drop_flat, "ret_dep: drop_flat"), int1_strict(regel, "ret_dep: regel"), &nr, rows,
                    (int64_t) (cap * (na > 0 ? na : 1)), R, (int64_t) (cap * (nz > 0 ? nz : 1)), Zo, gp, &code);
    finish(&cx, st, 0);
    SEXP out = PROTECT(Rf_allocVector(VECSXP, 5)), s = PROTECT(Rf_allocVector(STRSXP, 5));
    for (int i = 0; i < 5; i++) SET_STRING_ELT(s, i, Rf_mkChar(nm[i]));
    Rf_setAttrib(out, R_NamesSymbol, s);
    SEXP ro = Rf_allocVector(INTSXP, nr);
    SET_VECTOR_ELT(out, 0, ro);
    for (int64_t i = 0; i < nr; i++) INTEGER(ro)[i] = (int) rows[i];
    SEXP Rm = Rf_allocMatrix(REALSXP, (int) nr, (int) na);
    SET_VECTOR_ELT(out, 1, Rm);
    if (nr > 0 && na > 0) memcpy(REAL(Rm), R, sizeof(double) * (size_t) (nr * na));
    SEXP Zm = Rf_allocMatrix(REALSXP, (int) nr, (int) nz);
    SET_VECTOR_ELT(out, 2, Zm);
    if (nr > 0 && nz > 0) memcpy(REAL(Zm), Zo, sizeof(double) * (size_t) (nr * nz));
    SET_VECTOR_ELT(out, 3, Rf_ScalarInteger(code));
    SEXP gv = Rf_allocVector(REALSXP, na);   /* seit 1.7.0: Perioden ohne eigenen Kurs je Anlage */
    SET_VECTOR_ELT(out, 4, gv);
    for (R_xlen_t j = 0; j < na; j++) REAL(gv)[j] = (double) gp[j];
    UNPROTECT(2);
    return out;
}

/* benannte Liste aus k Elementen */
static SEXP liste(int k, const char *const *nm, SEXP *v)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, k)), s = PROTECT(Rf_allocVector(STRSXP, k));
    for (int i = 0; i < k; i++) { SET_STRING_ELT(s, i, Rf_mkChar(nm[i])); SET_VECTOR_ELT(out, i, v[i]); }
    Rf_setAttrib(out, R_NamesSymbol, s);
    UNPROTECT(2);
    return out;
}

/* Handelstage: logisch n (nur TRUE zaehlt) oder NULL */
static int *handel_von(SEXP handel, R_xlen_t n, const char *what)
{
    if (handel == R_NilValue) return NULL;
    if (TYPEOF(handel) != LGLSXP || XLENGTH(handel) != n) bad(what);
    int *hd = (int *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int));
    for (R_xlen_t i = 0; i < n; i++) hd[i] = LOGICAL(handel)[i] == 1;
    return hd;
}

static SEXP matrix_von(const double *x, int64_t nr, R_xlen_t nc)
{
    SEXP m = Rf_allocMatrix(REALSXP, (int) nr, (int) nc);
    if (nr > 0 && nc > 0) memcpy(REAL(m), x, sizeof(double) * (size_t) (nr * nc));
    return m;
}

/* Renditen je Element: Rendite(b[i], a[i]) der Art art (SL_RET_*), Attribute von b; bruch (seit 1.7.0) logisch oder
 * NULL, Länge teilt length(b) und wird wiederholt (je Zeile einer Matrix): Paar über eine Abschnittsgrenze -> NA */
SEXP C_sl_ret_paar(SEXP b, SEXP a, SEXP art, SEXP bruch)
{
    sl_ctx cx;
    need_real(b, "ret_paar: b"); need_real(a, "ret_paar: a");
    if (XLENGTH(a) != XLENGTH(b)) bad("ret_paar: Laengen");
    const R_xlen_t n = XLENGTH(b);
    unsigned char *br = NULL;
    if (bruch != R_NilValue) {
        const R_xlen_t nb = XLENGTH(bruch);
        if (TYPEOF(bruch) != LGLSXP || nb < 1 || n % nb != 0) bad("ret_paar: bruch");
        br = (unsigned char *) R_alloc((size_t) (n > 0 ? n : 1), 1);
        for (R_xlen_t i = 0; i < n; i++) br[i] = LOGICAL(bruch)[i % nb] == 1;
    }
    SEXP out = PROTECT(Rf_allocVector(REALSXP, n));
    DUPLICATE_ATTRIB(out, b);
    ctx_init(&cx);
    int st = sl_ret_quot(&cx, n, XLENGTH(b), REAL(b), 1, XLENGTH(a), REAL(a), 1, int1_strict(art, "ret_paar: art"),
                         br ? (int64_t) n : 0, br, br ? 1 : 0, REAL(out), NULL);
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Einfache Periodenrenditen (.opt_returns, Fenster lo..hi) -> list(R, rows, ppy, partial, code, bad_col) */
SEXP C_sl_ret_opt(SEXP day, SEXP unit, SEXP handel, SEXP X, SEXP lo, SEXP hi, SEXP fenster, SEXP drop_partial, SEXP grenze)
{
    static const char *nm[] = {"R", "rows", "ppy", "partial", "code", "bad_col"};
    sl_ctx cx;
    int64_t nr = 0, bc = 0;
    int st, code = 0, partial = 0;
    double ppy = 0;
    need_real(day, "ret_opt: day");
    const R_xlen_t n = XLENGTH(day), na = spalten(X, n, "ret_opt: X");
    const int l = int1_strict(lo, "ret_opt: lo"), h = int1_strict(hi, "ret_opt: hi");
    const R_xlen_t cap = (n ? h - l + 2 : 1) > 1 ? (n ? h - l + 2 : 1) : 1;
    int *hd = handel_von(handel, n, "ret_opt: handel");
    int64_t *rows = (int64_t *) R_alloc((size_t) cap, sizeof(int64_t));
    double *R = (double *) R_alloc((size_t) (cap * (na > 0 ? na : 1)), sizeof(double));
    const unsigned char *gr = grenze_von(grenze, n, "ret_opt: grenze");
    ctx_init(&cx);
    st = sl_ret_opt(&cx, n, REAL(day), int1_strict(unit, "ret_opt: unit"), hd ? (int64_t) XLENGTH(handel) : 0, hd, na,
                    na ? (int64_t) XLENGTH(X) : 0, na ? REAL(X) : NULL, l, h, lgl1(fenster, "ret_opt: fenster"),
                    lgl1(drop_partial, "ret_opt: drop_partial"), gr ? (int64_t) XLENGTH(grenze) : 0, gr,
                    1 /* seit 1.7.0 Lueckenregel */, &nr, (int64_t) (cap * (na > 0 ? na : 1)), R, (int64_t) cap, rows,
                    &ppy, &partial, &code, &bc);
    finish(&cx, st, 0);
    SEXP v[6];
    v[0] = PROTECT(matrix_von(R, nr, na));
    v[1] = PROTECT(Rf_allocVector(INTSXP, nr));
    for (int64_t i = 0; i < nr; i++) INTEGER(v[1])[i] = (int) rows[i];
    v[2] = PROTECT(Rf_ScalarReal(ppy));
    v[3] = PROTECT(Rf_ScalarLogical(partial));
    v[4] = PROTECT(Rf_ScalarInteger(code));
    v[5] = PROTECT(Rf_ScalarInteger((int) bc));
    SEXP out = liste(6, nm, v);
    UNPROTECT(6);
    return out;
}

/* Fensteranfang je Termin (portfolio_rolling(periods = )) -> integer (1-basiert, 0 = kein Fenster) */
SEXP C_sl_ret_roll_lo(SEXP day, SEXP unit, SEXP handel, SEXP rows, SEXP periods)
{
    sl_ctx cx;
    need_real(day, "ret_roll_lo: day");
    if (TYPEOF(rows) != INTSXP) bad("ret_roll_lo: rows");
    const R_xlen_t n = XLENGTH(day), nr = XLENGTH(rows);
    int *hd = handel_von(handel, n, "ret_roll_lo: handel");
    int64_t *r = (int64_t *) R_alloc((size_t) (nr + 1), sizeof(int64_t)), *lo = (int64_t *) R_alloc((size_t) (nr + 1), sizeof(int64_t));
    for (R_xlen_t i = 0; i < nr; i++) r[i] = INTEGER(rows)[i];
    ctx_init(&cx);
    int st = sl_ret_roll_lo(&cx, n, REAL(day), int1_strict(unit, "ret_roll_lo: unit"),
                            hd ? (int64_t) XLENGTH(handel) : 0, hd, nr, r, int1_strict(periods, "ret_roll_lo: periods"),
                            lo);
    finish(&cx, st, 0);
    SEXP out = PROTECT(Rf_allocVector(INTSXP, nr));
    for (R_xlen_t i = 0; i < nr; i++) INTEGER(out)[i] = (int) lo[i];
    UNPROTECT(1);
    return out;
}

/* Bruttorenditen je Kalenderperiode -> list(end, G, code, bad_col, bad_row, gap_n, gap_first, luecke); unit 2 Monat,
 * 3 Quartal, 4 Jahr */
SEXP C_sl_ret_period_gross(SEXP day, SEXP unit, SEXP X, SEXP grenze)
{
    static const char *nm[] = {"end", "G", "code", "bad_col", "bad_row", "gap_n", "gap_first", "luecke"};
    sl_ctx cx;
    int64_t ne = 0, nrow = 0, bc = 0, br = 0, gn = 0, gf = 0;
    int code = 0;
    need_real(day, "ret_period_gross: day");
    const R_xlen_t n = XLENGTH(day), nc = spalten(X, n, "ret_period_gross: X");
    const R_xlen_t cap = n > 0 ? n : 1;
    int64_t *end = (int64_t *) R_alloc((size_t) cap, sizeof(int64_t));
    double *G = (double *) R_alloc((size_t) (cap * (nc > 0 ? nc : 1)), sizeof(double));
    int64_t *lk = (int64_t *) R_alloc((size_t) (nc > 0 ? nc : 1), sizeof(int64_t));
    const unsigned char *gr = grenze_von(grenze, n, "ret_period_gross: grenze");
    ctx_init(&cx);
    /* seit 1.7.0 Regel 1 (Lueckenregel) und luecke je Spalte; Abschnittsgrenzen */
    int st = sl_ret_period_gross(&cx, n, REAL(day), int1_strict(unit, "ret_period_gross: unit"), nc,
                                 nc ? (int64_t) XLENGTH(X) : 0, nc ? REAL(X) : NULL, gr ? (int64_t) XLENGTH(grenze) : 0,
                                 gr, 1, end, &ne, (int64_t) (cap * (nc > 0 ? nc : 1)), G, &nrow, &code, &bc, &br, &gn,
                                 &gf, lk);
    finish(&cx, st, 0);
    SEXP v[8];
    v[0] = PROTECT(Rf_allocVector(INTSXP, ne));
    for (int64_t i = 0; i < ne; i++) INTEGER(v[0])[i] = (int) end[i];
    v[1] = PROTECT(matrix_von(G, nrow, nc));
    v[2] = PROTECT(Rf_ScalarInteger(code));
    v[3] = PROTECT(Rf_ScalarInteger((int) bc));
    v[4] = PROTECT(Rf_ScalarInteger((int) br));
    v[5] = PROTECT(Rf_ScalarInteger((int) gn));
    v[6] = PROTECT(Rf_ScalarInteger((int) gf));
    v[7] = PROTECT(Rf_allocVector(REALSXP, nc));
    for (R_xlen_t j = 0; j < nc; j++) REAL(v[7])[j] = (double) lk[j];
    SEXP out = liste(8, nm, v);
    UNPROTECT(8);
    return out;
}

/* Renditen der Kandidaten: G nr x nall, len (Spalten je Kandidat), col (1-basiert), w -> M nr x ncand */
SEXP C_sl_ret_portfolio(SEXP G, SEXP len, SEXP col, SEXP w)
{
    sl_ctx cx;
    if (TYPEOF(G) != REALSXP || !Rf_isMatrix(G) || TYPEOF(len) != INTSXP || TYPEOF(col) != INTSXP) bad("ret_portfolio");
    need_real(w, "ret_portfolio: w");
    const int nr = Rf_nrows(G), nall = Rf_ncols(G);
    const R_xlen_t nk = XLENGTH(len);
    int64_t *ln = (int64_t *) R_alloc((size_t) (nk + 1), sizeof(int64_t)), tot = 0;
    for (R_xlen_t j = 0; j < nk; j++) { ln[j] = INTEGER(len)[j]; tot += ln[j]; }
    if (tot != XLENGTH(col) || tot != XLENGTH(w)) bad("ret_portfolio: Laengen");
    SEXP M = PROTECT(Rf_allocMatrix(REALSXP, nr, (int) nk));
    ctx_init(&cx);
    int st = sl_ret_portfolio(&cx, nr, nall, XLENGTH(G), REAL(G), nk, ln, XLENGTH(col), INTEGER(col), XLENGTH(w),
                              REAL(w), XLENGTH(M), REAL(M));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return M;
}

/* Renditeannahme von bootstrap_pooled: g (Kopie) * exp(log1p(target / 100) / ppy - mu); len (Zeilen je Land, double)
 * NULL: regel 0 (mu = Mittel aller Zeilen), sonst regel 1 mit cw (Ländergewichte, double) oder NULL (gleich) */
SEXP C_sl_ret_target(SEXP g, SEXP target, SEXP ppy, SEXP len, SEXP cw)
{
    sl_ctx cx;
    need_real(g, "ret_target: g");
    if (!Rf_isNull(len)) need_real(len, "ret_target: len");
    if (!Rf_isNull(cw)) need_real(cw, "ret_target: cw");
    const R_xlen_t nl = Rf_isNull(len) ? 0 : XLENGTH(len);
    if (!Rf_isNull(cw) && XLENGTH(cw) != nl) Rf_error("interner Fehler: ret_target: cw");
    SEXP out = PROTECT(Rf_duplicate(g));
    int64_t *li = (int64_t *) R_alloc((size_t) (nl > 0 ? nl : 1), sizeof(int64_t));
    for (R_xlen_t i = 0; i < nl; i++) li[i] = (int64_t) REAL(len)[i];
    ctx_init(&cx);
    int st = sl_ret_target(&cx, XLENGTH(out), REAL(out), num1(target, "ret_target: target"), num1(ppy, "ret_target: ppy"),
                           (int64_t) nl, nl ? li : NULL, Rf_isNull(cw) ? 0 : (int64_t) XLENGTH(cw),
                           Rf_isNull(cw) ? NULL : REAL(cw), nl ? 1 : 0);
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Auswahl und Mischung von bootstrap_pooled: Gall ntot x nc, land/zeile (N), off (Laender), wcol (1-basiert), w (oder
 * NULL) -> list(A N x nc, Rp) */
SEXP C_sl_ret_pooled(SEXP Gall, SEXP land, SEXP zeile, SEXP off, SEXP wcol, SEXP w)
{
    static const char *nm[] = {"A", "Rp"};
    sl_ctx cx;
    if (TYPEOF(Gall) != REALSXP || !Rf_isMatrix(Gall) || TYPEOF(wcol) != INTSXP) bad("ret_pooled");
    need_real(land, "ret_pooled: land"); need_real(zeile, "ret_pooled: zeile"); need_real(off, "ret_pooled: off");
    if (w != R_NilValue) { need_real(w, "ret_pooled: w"); if (XLENGTH(w) != XLENGTH(wcol)) bad("ret_pooled: w"); }
    const R_xlen_t N = XLENGTH(land), nl = XLENGTH(off);
    if (XLENGTH(zeile) != N) bad("ret_pooled: zeile");
    const int ntot = Rf_nrows(Gall), nc = Rf_ncols(Gall);
    int64_t *of = (int64_t *) R_alloc((size_t) (nl + 1), sizeof(int64_t));
    for (R_xlen_t i = 0; i < nl; i++) of[i] = (int64_t) REAL(off)[i];
    SEXP v[2];
    v[0] = PROTECT(Rf_allocMatrix(REALSXP, (int) N, nc));
    v[1] = PROTECT(Rf_allocVector(REALSXP, N));
    ctx_init(&cx);
    int st = sl_ret_pooled(&cx, ntot, nc, XLENGTH(Gall), REAL(Gall), N, REAL(land), XLENGTH(zeile), REAL(zeile), nl, of,
                           XLENGTH(wcol), INTEGER(wcol), w == R_NilValue ? 0 : (int64_t) XLENGTH(w),
                           w == R_NilValue ? NULL : REAL(w), XLENGTH(v[0]), REAL(v[0]), REAL(v[1]));
    finish(&cx, st, 2);
    SEXP out = liste(2, nm, v);
    UNPROTECT(2);
    return out;
}

/* Verschiebung der Rendite einer Spalte (series_shift_return): type 0 Renditen, 1 Kurse (o Zeitfolge, integer, oder
 * NULL) -> list(out, shift) */
SEXP C_sl_ret_shift(SEXP v, SEXP type, SEXP o, SEXP target, SEXP ppy)
{
    static const char *nm[] = {"out", "shift"};
    sl_ctx cx;
    double sh = 0;
    need_real(v, "ret_shift: v");
    const R_xlen_t n = XLENGTH(v);
    int64_t *oo = NULL;
    if (o != R_NilValue) {
        if (TYPEOF(o) != INTSXP || XLENGTH(o) != n) bad("ret_shift: o");
        oo = (int64_t *) R_alloc((size_t) (n + 1), sizeof(int64_t));
        for (R_xlen_t i = 0; i < n; i++) oo[i] = INTEGER(o)[i];
    }
    SEXP vv[2];
    vv[0] = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    int st = sl_ret_shift(&cx, n, REAL(v), int1_strict(type, "ret_shift: type"), oo ? (int64_t) XLENGTH(o) : 0, oo,
                          num1(target, "ret_shift: target"), num1(ppy, "ret_shift: ppy"), REAL(vv[0]), &sh);
    finish(&cx, st, 1);
    vv[1] = PROTECT(Rf_ScalarReal(sh));
    SEXP out = liste(2, nm, vv);
    UNPROTECT(2);
    return out;
}

} // extern "C"
