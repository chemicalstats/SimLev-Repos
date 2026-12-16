// core/slk_ind_grund.h -- Grunddatei der Indikatorbibliothek: Gleitkomma-Regeln, Einbindungen, Renditehilfen
// (ind_ret_, ind_ret1_) und die Prüfung der Wirtsmakros SIMLEV_IND_VIEW/SIMLEV_IND_PTR. Eingebunden vom Verteiler
// slk_ind_core.h vor den Familien und von jeder Familie (slk_ind_roll.h bis slk_ind_signal.h) selbst, so dass keine
// Familie auf den Verteiler zurückgreift.
#ifndef SLK_IND_GRUND_H
#define SLK_IND_GRUND_H

#if defined(__FAST_MATH__)
#error "Gemeinsame Kerne duerfen nicht mit -ffast-math uebersetzt werden (Bitgleichheit)."
#endif
#if defined(__clang__)
#pragma STDC FP_CONTRACT OFF
#elif defined(_MSC_VER)
#pragma fp_contract (off)
#elif defined(__GNUC__) && (defined(__FP_FAST_FMA) || defined(__FP_FAST_FMAF)) && !defined(SIMLEV_FP_CONTRACT_BY_FLAG)
#pragma GCC optimize ("fp-contract=off")
#endif

#include "slk_gfe_research.h"   // Rollkerne roll_mean_core, roll_max_core, roll_cov_core (slk_ind_roll.h)
#include "slc_gnu_rbase.h"
#include "slc_gka_rbase.h"
#include "slc_gnu_num.h"
#include "indicator_ids.h"
#include "slc_gka_kal.h"
#include "slc_gre_ret.h"   // seit 1.7.0: Renditen aus Kursen ueber sl_ret_quot
#include <climits>
#include <cmath>
#include <cstdint>
#include <vector>
#include "slc_gel_elem.h"
#include "slk_gka_handel.h"

namespace simlev {
namespace ind {

// Abbruchpruefung der Fensterkerne (seit 1.8.2): poll(w) zaehlt die Rechenschritte
// einer Zeile (etwa die Fensterlaenge) und ruft alle IND_POLL_SCHRITTE Schritte SIMLEV_CHECK_INTERRUPT() (wirft beim
// Abbruch; die Kerne halten Arbeitsspeicher nur in std::vector)
#define IND_POLL_SCHRITTE ((int64_t) 1 << 20)
struct ind_poll {
  int64_t a = 0;
  void operator()(int64_t w) { if ((a += w) >= IND_POLL_SCHRITTE) { a = 0; SIMLEV_CHECK_INTERRUPT(); } }
};


// Renditen aus Kursen nur ueber die gemeinsame Renditefunktion (core/slc_gre_ret.cpp): out[k] = Rendite(b[k sb], a[k sa])
// der Art art (SL_RET_*), k < m; ind_ret1_ fuer ein Paar
static inline void ind_ret_(int64_t m, const double* b, int64_t sb, const double* a, int64_t sa, int art, double* out) {
  if (m > 0 && sl_ret_quot(nullptr, m, (m - 1) * sb + 1, b, sb, (m - 1) * sa + 1, a, sa, art, 0, nullptr, 0, out,
                             nullptr) != SL_OK)
    SIMLEV_FAIL("interner Fehler: ret_quot");
}
static inline double ind_ret1_(int art, double b, double a) {
  double r = SIMLEV_NA;
  ind_ret_(1, &b, 0, &a, 0, art, &r);
  return r;
}
}  // namespace
}  // namespace
#if !defined(SIMLEV_IND_VIEW) || !defined(SIMLEV_IND_PTR)
#error "Vor slk_ind_core.h SIMLEV_IND_VIEW und SIMLEV_IND_PTR des Hosts festlegen (siehe Kopf)."
#endif

#endif
