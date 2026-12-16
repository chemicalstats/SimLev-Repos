/* r/src/b_iba.cpp -- .Call-Hüllen des Bereichs IBA (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_iba_verteiler.h"
#include <vector>
#include <cstring>

// ---------------------------------------------------------------------------
// .Call-Huellen (registriert in init.cpp; R-Seite in R/pz_sim.R und R/ueb_overfitting.R)
// ---------------------------------------------------------------------------

// Hilfskerne seit 1.6.5 (simlev::research_vec): op, x, par (double), nout -> double-Vektor der Laenge nout; seit 1.7.0
// gibt der Kern Warnungen der Verteilungsbausteine im Kontext zurueck (Ausgabe danach wie finish in huelle_r.h)
extern "C" SEXP C_research_vec(SEXP s_op, SEXP s_x, SEXP s_par, SEXP s_nout) {
  sl_ctx cx;
  sl_ctx_init(&cx);
  SEXP res = sl::call([&]() -> SEXP {
    sl::NumVec x = sl::num_vec(s_x), par = sl::num_vec(s_par);
    const int op = sl::as_int(s_op);
    const double nd = sl::as_double(s_nout);
    if (!(nd >= 0) || nd > 4.5e15) sl::stop("research_vec: nout ungueltig");
    const R_xlen_t nout = (R_xlen_t) nd;
    sl::NumVec out = sl::new_num(nout);
    if (!simlev::research_vec(op, (int64_t) x.size(), x.ptr, (int64_t) par.size(), par.ptr, (int64_t) nout, out.ptr, &cx))
      sl::stop("research_vec: Abmessungen passen nicht (op %d)", op);
    return out.sexp;
  });
  if (cx.n_warn) {
    PROTECT(res);
    for (int i = 0; i < cx.n_warn; i++) Rf_warningcall(R_NilValue, "%s", cx.warn[i]);
    UNPROTECT(1);
  }
  return res;
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression (slk_por_research.h).
// Zufallszustand raw(32) wie die slc-Huellen (huelle_r.h): Rechnung auf einer Kopie, Rueckgabe list(Ergebnis, Zustand)
// nur bei Erfolg (R-Seite .sl_draw). Warnungen des Kontexts nach der Rechnung wie C_research_vec.
// ---------------------------------------------------------------------------
