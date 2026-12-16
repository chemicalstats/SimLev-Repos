/* r/src/b_gpa.cpp -- .Call-Hüllen des Bereichs GPA (Registrierung in init.cpp). */

#include <R.h>
#include <Rinternals.h>

#include <stdint.h>
#include <string.h>

#include "slc_gpa_prep.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

static double num1_bad(SEXP x, const char *what)   /* Meldung ueber bad(), anders als num1 */
{
    if (TYPEOF(x) != REALSXP || XLENGTH(x) != 1) bad(what);
    return REAL(x)[0];
}

static int int1(SEXP x, const char *what)
{
    if (TYPEOF(x) != INTSXP || XLENGTH(x) != 1 || INTEGER(x)[0] == NA_INTEGER) bad(what);
    return INTEGER(x)[0];
}

/* ── qt/pt auf mehreren Threads ── */
typedef int (*tmt_fn)(sl_ctx *, int64_t, const double *, double, int, double *, int);

/* Zahl der Prozessoren, mindestens 1: Hoechstwert fuer cores und Kern-Threads (seit 1.6.4, R .sl_nprocs) */
SEXP C_sl_nprocs(void) { return Rf_ScalarInteger(sl_nprocs()); }

/* Planer fuer cores = "auto" (seit 1.6.4, R .sl_par_plan, core/slc_gpa_prep.h): freier Speicher in Bytes (-1 unbekannt)
 * und c(Laeufe, Kern-Threads je Lauf) */
SEXP C_sl_mem_avail(void) { return Rf_ScalarReal(sl_mem_avail()); }
SEXP C_sl_mem_self(void) { return Rf_ScalarReal(sl_mem_self()); }
SEXP C_sl_par_probe(SEXP sys, SEXP self)
{
    return Rf_ScalarReal(sl_par_probe(int1(sys, "par_probe: sys"), num1_bad(self, "par_probe: self")));
}

SEXP C_sl_load_running(void) { return Rf_ScalarReal(sl_load_running()); }

/* Kindprozess nach dem Fork schuetzen (seit 1.6.4; R .par_auto_fork): 1 mit Schutz, 0 ohne */
SEXP C_sl_child_guard(SEXP ppid) { return Rf_ScalarInteger(sl_child_guard((long) Rf_asReal(ppid))); }
#ifdef SLC_ZAEHLBAU
/* Nur im Zählbau: Zähler des Kindprozesses schreiben (tests/werkzeuge/ordnung/huellenzaehler.R) */
SEXP C_sl_zaehl_sichern(void) { sl_zaehl_sichern(); return R_NilValue; }
#endif

SEXP C_sl_par_plan(SEXP sys, SEXP nprocs, SEXP max_runs, SEXP env, SEXP n, SEXP unit_s, SEXP unit_bytes, SEXP mem,
                   SEXP self, SEXP running)
{
    int th = 1, c;
    SEXP out;
    c = sl_par_plan(int1(sys, "par_plan: sys"), int1(nprocs, "par_plan: nprocs"), int1(max_runs, "par_plan: max_runs"),
                    int1(env, "par_plan: env"), (int64_t) num1_bad(n, "par_plan: n"), num1_bad(unit_s, "par_plan: unit_s"),
                    num1_bad(unit_bytes, "par_plan: unit_bytes"), num1_bad(mem, "par_plan: mem"),
                    num1_bad(self, "par_plan: self"), num1_bad(running, "par_plan: running"), &th);
    out = PROTECT(Rf_allocVector(INTSXP, 2));
    INTEGER(out)[0] = c;
    INTEGER(out)[1] = th;
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */
