/*
 * src/sig_r.cpp -- .Call-Huellen der Signal-Bausteine (seit 1.6.7; core/slc_sig.h)
 *
 * .sig_out und die Bedingungen der signal_* (R/signals.R), signal_state (R/tactical.R), signal_combine. Die R-Seite
 * prueft die Eingaben, bildet die Maske der Handelstage und die gleitenden Mittel und baut die Ergebnisobjekte; die
 * Huellen pruefen nur Typen und Laengen (interne Fehler). Registrierung in init.cpp.
 */
#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_sig.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* Maske der Handelstage (logisch ohne NA) oder NULL; *m = Zahl der Handelstage */
static const int *maske(SEXP h, R_xlen_t *n, R_xlen_t *m)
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
    h = maske(handel, &n, &mh);
    if (h && mh != m) bad("sig_run: Zahl der Handelstage");
    b = PROTECT(Rf_allocVector(LGLSXP, n)); s = PROTECT(Rf_allocVector(LGLSXP, n));
    ctx_init(&cx);
    st = sl_sig_run(&cx, n, h, m, LOGICAL(bc), LOGICAL(sc), lag1(lag), num1(tol, "sig_run: tol"), LOGICAL(b),
                    LOGICAL(s));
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
    h = maske(handel, &n, &mh);
    if (h && mh != m) bad("sig_signal: Zahl der Handelstage");
    b = PROTECT(Rf_allocVector(LGLSXP, n)); s = PROTECT(Rf_allocVector(LGLSXP, n));
    ctx_init(&cx);
    st = sl_sig_signal(&cx, int1_strict(art, "sig_signal: art"), n, h, m, REAL(x), Rf_isNull(y) ? NULL : REAL(y),
                       (int) XLENGTH(par), REAL(par), lag1(lag), num1(tol, "sig_signal: tol"), LOGICAL(b), LOGICAL(s));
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
    st = sl_sig_state(&cx, XLENGTH(buy), REAL(buy), REAL(sell), lgl1(initial, "sig_state: initial"), LOGICAL(out));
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
    st = sl_sig_combine(&cx, n, k, V, lgl1(alle, "sig_combine: alle"), namen, lgl1(allgemein, "sig_combine: allgemein"),
                        LOGICAL(werte), &mit_na, &quelle);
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
