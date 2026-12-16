/* r/src/b_gkx.cpp -- .Call-Hüllen des Bereichs GKX (Registrierung in init.cpp). */

#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#include <inttypes.h>
#include <stdio.h>
#include <string.h>

#include "slc_gkx_ctx.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */

/* ── weitere Hilfen ── */

/* ── Zustand ── */

SEXP C_sl_version(void) { return Rf_mkString(sl_version()); }

/* ── Ziehungen ── */


/* ── Verteilungen (elementweise; Parameter skalar) ── */


}  /* extern "C" */
