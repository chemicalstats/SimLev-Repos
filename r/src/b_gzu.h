/*
 * src/b_gzu.h -- Zufallszustand der R-Huellen (.Call) der C-Bibliothek slc: raw(32) <-> sl_rng, Paar list(Ergebnis,
 * Zustand)
 *
 * Bis zur Aufteilung standen get_state, new_state und pair textgleich in huelle_r.h. Einbinden wie huelle_r.h
 * innerhalb von extern "C" { ... }, nach R.h, Rinternals.h, string.h und huelle_r.h; den Generator (slc_gzu_rng.h)
 * bindet der Kopf selbst ein. Benutzt von b_abh.cpp, b_boo.cpp, b_ent.cpp, b_gzu.cpp und b_ueb.cpp.
 */
#ifndef SIMLEV_B_GZU_H
#define SIMLEV_B_GZU_H

#include "slc_gzu_rng.h"

static inline void get_state(SEXP s, sl_rng *r)
{
    if (TYPEOF(s) != RAWSXP || XLENGTH(s) != 32)
        Rf_errorcall(R_NilValue, "interner Fehler: Zufallszustand muss raw(32) sein");
    memcpy(r->s, RAW(s), 32);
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
