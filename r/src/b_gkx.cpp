/* r/src/b_gkx.cpp -- .Call-Hüllen des Bereichs GKX (Registrierung in init.cpp). */

#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#include <inttypes.h>
#include <stdio.h>
#include <string.h>

#include "slc.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */

/* ── weitere Hilfen ── */

/* ── Zustand ── */

SEXP C_sl_version(void) { return Rf_mkString(sl_version()); }

/* ── Ziehungen ── */

typedef int (*draw2_fn)(sl_ctx *, sl_rng *, int64_t, double, double, double *);
typedef int (*draw1_fn)(sl_ctx *, sl_rng *, int64_t, double, double *);

/* ── Verteilungen (elementweise; Parameter skalar) ── */

typedef int (*unary_fn)(sl_ctx *, int64_t, const double *, double *);

}  /* extern "C" */
