/* r/src/b_gfe.cpp -- .Call-Hüllen des Bereichs GFE (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_por_research.h"
#include <vector>
#include <cstring>

// seit 1.6.4: Laengen wie die Python-Huelle pruefen (bis 1.6.3 las der Kern bei zu kurzen Feldern dahinter)
static void need_len(R_xlen_t got, R_xlen_t want, const char* fn, const char* what) {
  if (got != want) sl::stop("%s: '%s' muss die Laenge %ld haben (hat %ld).", fn, what, (long) want, (long) got);
}

// ---------------------------------------------------------------------------
// .Call-Huellen (registriert in init.cpp; R-Seite in R/pz_ent.R)
// ---------------------------------------------------------------------------

extern "C" SEXP C_roll_mean_core(SEXP s_x, SEXP s_n) {
  return sl::call([&]() {
    sl::NumVec x = sl::num_vec(s_x);
    int n = sl::as_int(s_n);
    return simlev::roll_mean_core(x, n);
  });
}

// Rollierendes Maximum (seit 1.6.3, slk_por_research.h roll_max_core): x double (NaN/NA zaehlen als -Inf),
// w >= 1 (Fenster), zero 0 (R: erstes Auftreten) bzw. 1 (-0 < +0); Ergebnis double wie x
extern "C" SEXP C_roll_max_core(SEXP s_x, SEXP s_w, SEXP s_zero) {
  return sl::call([&]() {
    sl::NumVec x = sl::num_vec(s_x);
    const double w = sl::as_double(s_w);
    const int zero = sl::as_int(s_zero);
    if (!(w >= 1)) sl::stop("roll_max_core: Fenster muss >= 1 sein");
    sl::NumVec out = sl::new_num(x.len);
    if (simlev::roll_max_core(x.len, x.ptr, w >= 9.0e18 ? INT64_MAX : (int64_t) w, zero, out.ptr) != 0)
      sl::stop("roll_max_core: zero muss 0 oder 1 sein");
    return out.sexp;
  });
}

extern "C" SEXP C_roll_cov_core(SEXP s_x, SEXP s_y, SEXP s_n) {
  return sl::call([&]() {
    sl::NumVec x = sl::num_vec(s_x);
    sl::NumVec y = sl::num_vec(s_y);
    int n = sl::as_int(s_n);
    need_len(y.size(), x.size(), "roll_cov_core", "y");   // seit 1.6.4
    return simlev::roll_cov_core(x, y, n);
  });
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression (slk_por_research.h).
// Zufallszustand raw(32) wie die slc-Huellen (huelle_r.h): Rechnung auf einer Kopie, Rueckgabe list(Ergebnis, Zustand)
// nur bei Erfolg (R-Seite .sl_draw). Warnungen des Kontexts nach der Rechnung wie C_research_vec.
// ---------------------------------------------------------------------------

#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#include <math.h>
#include <string.h>

#include "slc.h"

/* .Call-Huellen mit C-Bindung (Registrierung in init.cpp) */
extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen (seit 1.6.3 gemeinsam) */

/* ── Argumente ── */

static const double *dvec(SEXP x, R_xlen_t n, const char *what)
{
    if (TYPEOF(x) != REALSXP || (n >= 0 && XLENGTH(x) != n))
        Rf_errorcall(R_NilValue, "interner Fehler: %s muss double%s sein", what, n >= 0 ? " passender Laenge" : "");
    return REAL(x);
}

static int len_int(SEXP x)
{
    if (XLENGTH(x) > 2147483647) Rf_errorcall(R_NilValue, "interner Fehler: Vektor zu lang");
    return (int) XLENGTH(x);
}

/* ── GARCH ── */

/* ── GPD ── */

/* ── DCC ── */

/* ── Backcast ── */

/* prob: list(x, c1, c2, lev, sp, dr, pos, logp, opt = c(objective, loss, horizon), hw); x, c2 NULL erlaubt */
typedef struct { int m, nobs, opt[3]; const double *x, *c1, *c2, *sp, *dr, *logp; const int32_t *pos; double lev, hw; } bc_args;

/* Aufruf mit den Problemargumenten von bc_args (hnorm 0) */
#define BC_A(a) (a).m, (a).x, (a).c1, (a).c2, (a).lev, (a).sp, (a).dr, (a).nobs, (a).pos, (a).logp, (a).opt[0], \
    (a).opt[1], (a).opt[2], (a).hw, 0

/* ── MS-GARCH, HMM ── */

/* ── Bootstrap-Kerne (Zustand raw(32) -> list(Ergebnis, Zustand)) ── */

#define BOOT_BEGIN(state) sl_rng r; sl_ctx cx; int st; get_state(state, &r); ctx_init(&cx)

SEXP C_sl_rolling_vol(SEXP x, SEXP window)
{
    sl_ctx cx;
    int n = len_int(x), st;
    SEXP out = PROTECT(Rf_allocVector(REALSXP, n));
    ctx_init(&cx);
    st = sl_rolling_vol(&cx, n, dvec(x, -1, "x"), int1_strict(window, "window"), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */

#undef BC_A
#undef BOOT_BEGIN
