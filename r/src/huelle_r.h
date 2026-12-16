/*
 * src/huelle_r.h -- gemeinsame Hilfen der R-Huellen (.Call) der C-Bibliothek slc (seit 1.6.3)
 *
 * Bis 1.6.2 stand jede dieser Funktionen wortgleich in mehreren damaligen Huellen (slc_r.cpp, prep_r.cpp,
 * slc_r_linalg.cpp, slc_r_models.cpp, slc_r_opt.cpp). Einbinden innerhalb von extern "C" { ... }, nach
 * R.h, Rinternals.h, string.h und slc.h. Der Name beginnt bewusst nicht mit "slc": core/sync.py haelt
 * slc*-Dateien in r/src/ ohne Gegenstueck in core/ fuer veraltete Kernkopien.
 *
 * Rueckmeldungen: der Kern springt nie; finish() gibt die gesammelten Warnungen in Reihenfolge mit
 * Rf_warningcall(R_NilValue, ...) aus (wie warning(call. = FALSE)) und einen Fehler mit
 * Rf_errorcall(R_NilValue, ...) (wie stop(call. = FALSE)). Benutzerabbruch: Rueckruf mit R_CheckUserInterrupt()
 * unter R_UnwindProtect (seit 1.7.0; kein longjmp im Kern): springt R dort (Strg-C oder ein Fehler wie ein abgelaufenes
 * Zeitlimit von setTimeLimit()), wird der Sprung angehalten und der Kern bricht mit SL_EINTR ab; finish() setzt den
 * Sprung danach mit R_ContinueUnwind fort, Strg-C bleibt so eine Unterbrechung und ein Zeitlimit wird ein Fehler.
 * 1.6.5 bis 1.6.6 ueber R_ToplevelExec mit anschliessendem Rf_onintr() (auch ein Zeitlimit wurde eine Unterbrechung);
 * bis 1.6.4 R_CheckUserInterrupt(), das nichts mehr fand, dann der Fehler "Benutzerabbruch".
 */
#ifndef SIMLEV_HUELLE_R_H
#define SIMLEV_HUELLE_R_H

#include <setjmp.h>

/* ── Kontext und Rueckmeldungen ── */

/* Angehaltener Sprung aus dem Rueckruf (seit 1.7.0; gesichert mit R_PreserveObject), NULL ohne. R ruft die Kerne nur
 * aus einem Thread; ctx_init gibt einen alten Sprung frei, den kein finish() fortgesetzt hat. */
static SEXP r_abbruch = NULL;

typedef struct { jmp_buf buf; } r_sprungziel;
static inline void r_zurueck(void *d, Rboolean jump)
{
    if (jump) longjmp(((r_sprungziel *) d)->buf, 1);
}
static inline SEXP r_pruefe(void *d) { (void) d; R_CheckUserInterrupt(); return R_NilValue; }

static inline int r_interrupted(void *h)
{
    r_sprungziel z;
    SEXP token;
    (void) h;
    if (r_abbruch != NULL) return 1;   /* schon abgebrochen: nicht erneut fragen */
    token = PROTECT(R_MakeUnwindCont());
    if (setjmp(z.buf)) {
        R_PreserveObject(token);
        UNPROTECT(1);
        r_abbruch = token;
        return 1;
    }
    R_UnwindProtect(r_pruefe, NULL, r_zurueck, &z, token);
    UNPROTECT(1);
    return 0;
}

static inline void ctx_init(sl_ctx *cx)
{
    sl_ctx_init(cx);
    cx->interrupted = r_interrupted;
    if (r_abbruch != NULL) {
        R_ReleaseObject(r_abbruch);
        r_abbruch = NULL;
    }
}

/* Warnungen ausgeben, bei Fehler abbrechen (nprot Schutzstufen vorher freigeben) */
static inline void finish(sl_ctx *cx, int st, int nprot)
{
    int i;
    char msg[SL_MSG_LEN];
    for (i = 0; i < cx->n_warn; i++) Rf_warningcall(R_NilValue, "%s", cx->warn[i]);
    if (r_abbruch != NULL) {
        /* seit 1.7.0: angehaltenen Sprung fortsetzen (Unterbrechung bzw. Fehler, etwa das Zeitlimit) statt des Fehlers
         * "Benutzerabbruch", den tryCatch(error = ) verschluckte (1.6.5 bis 1.6.6 Rf_onintr()) */
        SEXP token = r_abbruch;
        r_abbruch = NULL;
        if (nprot) UNPROTECT(nprot);
        R_ReleaseObject(token);
        R_ContinueUnwind(token);
    }
    if (st != SL_OK) {
        memcpy(msg, cx->msg, SL_MSG_LEN);
        if (nprot) UNPROTECT(nprot);
        Rf_errorcall(R_NilValue, "%s", msg);
    }
}

/* ── Argumente (interne Fehler: die R-Seite uebergibt passende Typen) ── */

static inline void get_state(SEXP s, sl_rng *r)
{
    if (TYPEOF(s) != RAWSXP || XLENGTH(s) != 32)
        Rf_errorcall(R_NilValue, "interner Fehler: Zufallszustand muss raw(32) sein");
    memcpy(r->s, RAW(s), 32);
}

static inline double num1(SEXP x, const char *what)
{
    if (TYPEOF(x) != REALSXP || XLENGTH(x) != 1)
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss eine Zahl (double, Laenge 1) sein", what);
    return REAL(x)[0];
}

static inline int lgl1(SEXP x, const char *what)
{
    if (TYPEOF(x) != LGLSXP || XLENGTH(x) != 1 || LOGICAL(x)[0] == NA_LOGICAL)
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss TRUE oder FALSE sein", what);
    return LOGICAL(x)[0];
}

static inline void need_real(SEXP x, const char *what)
{
    if (TYPEOF(x) != REALSXP) Rf_errorcall(R_NilValue, "interner Fehler: %s muss double sein", what);
}

/* integer der Laenge 1 ohne NA (seit 1.6.4 hier; bis 1.6.3 wortgleich als int1 in den damaligen Huellen slc_r_opt.cpp und i1 in
 * slc_r_models.cpp; b_gka.cpp, b_gpa.cpp, b_gsp.cpp, b_ind.cpp und b_gla.cpp haben eigene int1 mit anderen Regeln,
 * b_gmo.cpp int64_1 fuer Laengen) */
static inline int int1_strict(SEXP x, const char *what)
{
    if (TYPEOF(x) != INTSXP || XLENGTH(x) != 1 || INTEGER(x)[0] == NA_INTEGER)
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss eine ganze Zahl (integer, Laenge 1) sein", what);
    return INTEGER(x)[0];
}

/* Zufallszustand als raw(32) bzw. Paar list(Ergebnis, Zustand) (seit 1.6.4 hier; bis 1.6.3 in den damaligen Huellen slc_r.cpp und
 * gleichwertig in slc_r_models.cpp) */
static inline SEXP new_state(const sl_rng *r)
{
    SEXP s = PROTECT(Rf_allocVector(RAWSXP, 32));
    memcpy(RAW(s), r->s, 32);
    UNPROTECT(1);
    return s;
}

static inline SEXP pair(SEXP a, const sl_rng *r)
{
    SEXP out = PROTECT(Rf_allocVector(VECSXP, 2));
    SET_VECTOR_ELT(out, 0, a);
    SET_VECTOR_ELT(out, 1, new_state(r));
    UNPROTECT(1);
    return out;
}

#endif
