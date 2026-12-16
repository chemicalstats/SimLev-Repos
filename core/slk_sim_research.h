// core/slk_sim_research.h
// Rechenkerne der Simulation (research_vec), reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_iba.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_iba.cpp).
// Kanonisch in core/; R und Python bauen aus
// Byte-fuer-Byte-Kopien in r/src/ bzw. python/src/core/ (core/sync.py
// --write/--check); Aenderungen nur in core/ vornehmen und danach kopieren.
// Reine Python-Kerne als Rueckfall gibt es seit 1.0.0 nicht mehr.
// Julia ruft die Kerne ueber die C-ABI-Huelle core/cabi_*.cpp auf (simlev_c_*) und baut aus der
// Byte-fuer-Byte-Kopie in julia/deps/core/ (libslc, julia/deps/build.jl); die frueheren Julia-Ports sind entfallen.
//
// Aufbau wie alle C++-Kerne (slk_iho_core.h): statische Funktionen ueber den Sichten
// simlev_host::NumVec/IntVec/NumMat und den Host-Makros SIMLEV_* (Fehler, NA,
// Anlegen der Ergebnisse), die die einbindende Huelle festlegt (R: simlev_capi.h,
// Python: _ext_common.h, Julia: cabi_*.cpp). Die Rechnung ist Zeile fuer Zeile die fruehere aus
// der damaligen R-Huelle research_core.cpp; fuer R setzen die Makros genau die frueheren Aufrufe ein, der
// Compiler erzeugt daher denselben Maschinencode wie vor der Teilung (geprueft per
// Disassemblierung).
//
// Inhalt:     bst_max2, rv_op_36.
#ifndef SLK_SIM_RESEARCH_H
#define SLK_SIM_RESEARCH_H

// Gleitkomma wie im Pilot (slk_iho_core.h): Abbruch bei -ffast-math; kein
// Zusammenziehen von a * b + c zu fma. Das Pragma steht nur dort, wo der Compiler
// fma ueberhaupt erzeugen kann (__FP_FAST_FMA, etwa aarch64 oder -mfma): auf
// x86-64 ohne FMA ist -ffp-contract=off wirkungslos, das GCC-Pragma optimize
// veraendert dort aber die Codeerzeugung der ganzen Datei (geprueft), und R soll
// denselben Maschinencode wie vor der Teilung ausfuehren. Python baut immer mit
// -ffp-contract=off (setup.py) und setzt SIMLEV_FP_CONTRACT_BY_FLAG; Julia ebenso
// (julia/deps/build.jl, C-ABI-Huelle in libslc).

#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_gel_rbase.h"
#include "slc_gka_rbase.h"
#include "slc_gla_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gop_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gla_linalg.h"
#include "slc_models.h"
#include "slc_gnu_num.h"
#include "slc_gka_kal.h"
#include "slc_kon_kal.h"
#include "slc_por_pf.h"

#include <vector>
#include <cmath>
#include <algorithm>
#include <numeric>
#include <limits>
#include <climits>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include "slc_gel_elem.h"

namespace simlev {

// ---------------------------------------------------------------------------
// Seit 1.7.0: Hilfsrechnungen des Bootstraps (research_vec ops 31–34, 42; bis 1.6.6 rechnete jede Sprache sie selbst:
// R boo_bootstrap.R, Python und Julia gleichnamig). Rechenfolge des R-Rumpfs von 1.6.6 mit denselben Bausteinen (sl_r_mean,
// sl_r_sum, sl_r_cumsum, sl_r_order, sl_r_quantile, sl_r_pow1); fehlende Werte nach IEEE (ein
// Zustand); Index- und Recycling-Regeln von R bei Eingaben verschiedener Länge.
// ---------------------------------------------------------------------------

// max(a, b) / min(a, b) für Doubles wie R (fehlend, sobald ein Operand fehlt)
static inline double bst_max2(double a, double b) { return simlev_max2(a, b); }

// ---------------------------------------------------------------------------
// Seit 1.7.0: Rechnungen von Entnahme und Steuer der Sprachen (research_vec ops 36, 37, 40; bis 1.6.6 rechnete jede
// Sprache sie selbst: .tax_rates, result_index und .dashboard_returns ohne twr_index der Engine, .ls_summary)
// ---------------------------------------------------------------------------

// .tax_rates: Satz der Abgeltungsteuer mit Kirchensteuer (100 * 0.25 / (1 + 0.25 k) * (1 + 0.055 + k), von links),
// Prozent -> Anteil, effektiver Satz der Guenstigerpruefung (persoenlicher Satz marginal * ((1 + soli oder 1) + k) gegen
// den Abgeltungsteuersatz; nicht im Tarifweg). church_tax bzw. marginal NaN = nicht angegeben. out 8: tax_rate,
// marginal (NA = nicht angegeben), soli_rate, effective, church_k, soli_factor, personal (NA = nicht gerechnet), Fall
// (0 keine Pruefung, 1 ohne Grenzsteuersatz (Warnung der Sprache), 2 persoenlicher Satz guenstiger, 3 Abgeltungsteuer
// bleibt).
static void rv_tax_rates(double rate, double church_tax, bool gp, double marginal, bool include_soli, double soli_rate,
                         bool tariff_on, double* out) {
  double tax_rate = rate;
  const bool ct = !std::isnan(church_tax) && church_tax > 0;
  if (ct) {
    const double k = church_tax / 100;
    tax_rate = 100 * 0.25 / (1 + 0.25 * k) * (1 + 0.055 + k);
  }
  const double church_k = ct ? church_tax / 100 : 0;
  tax_rate = tax_rate / 100;
  const bool hat_m = !std::isnan(marginal);
  const double m = hat_m ? marginal / 100 : SIMLEV_NA;
  const double so = soli_rate / 100;
  double eff = tax_rate, personal = SIMLEV_NA, fall = 0;
  if (gp && !tariff_on) {
    if (!hat_m) fall = 1;
    else {
      personal = m * ((include_soli ? (1 + so) : 1.0) + church_k);
      if (personal < tax_rate) { eff = personal; fall = 2; } else fall = 3;
    }
  }
  out[0] = tax_rate; out[1] = m; out[2] = so; out[3] = eff; out[4] = church_k; out[5] = include_soli ? (1 + so) : 1.0;
  out[6] = personal; out[7] = fall;
}

// research_vec op 36
static inline bool rv_op_36(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  if (np != 7 || nx != 0 || nout != 8) return false;
  rv_tax_rates(par[0], par[1], par[2] != 0, par[3], par[4] != 0, par[5], par[6] != 0, out);
  return true;
}
}  // namespace

#endif
