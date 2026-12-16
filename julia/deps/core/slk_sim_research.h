// core/slk_sim_research.h
// Rechenkerne der Simulation , reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_sim_research.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_sim_research.cpp).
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
// Inhalt:     bst_max2, rv_tax_rates; Rechenarten des Bereichs: rv_op_36 (.tax_rates), rv_wd_13 (Satz der
//             Abgeltungsteuer mit Kirchensteuer), rv_tsp_5 (Differenz von tax_tariff_compare), rv_eng_0 bis rv_eng_2
//             (Steuerbericht, summary, offene Lots); Bindungen r/src/b_sim_research.cpp,
//             python/src/_ext_sim_research.cpp, core/cabi_sim_research.cpp (Julia julia/src/b_sim.jl). Die Engine-Bindungen (b_sim.cpp, _ext_sim.cpp, cabi_sim.cpp) binden diese Datei
//             nicht ein.
#ifndef SLK_SIM_RESEARCH_H
#define SLK_SIM_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (hier eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gkx_internal.h"
#include "slk_gnu_research.h"

#include <cmath>

namespace simlev {

// ---------------------------------------------------------------------------
// Seit 1.7.0: Hilfsrechnungen des Bootstraps (boo_block_length, ent_wquantile, boo_wprob, boo_wprob_paired, ent_wmean, boo_ess; bis 1.6.6 rechnete jede Sprache sie selbst:
// R boo_bootstrap.R, Python und Julia gleichnamig). Rechenfolge des R-Rumpfs von 1.6.6 mit denselben Bausteinen (sl_r_mean,
// sl_r_sum, sl_r_cumsum, sl_r_order, sl_r_quantile, sl_r_pow1); fehlende Werte nach IEEE (ein
// Zustand); Index- und Recycling-Regeln von R bei Eingaben verschiedener Länge.
// ---------------------------------------------------------------------------

// max(a, b) / min(a, b) für Doubles wie R (fehlend, sobald ein Operand fehlt)
static inline double bst_max2(double a, double b) { return simlev_max2(a, b); }

// ---------------------------------------------------------------------------
// Seit 1.7.0: Rechnungen von Entnahme und Steuer der Sprachen (sim_tax_rates, aus_twr, kon_ls_summary; bis 1.6.6 rechnete jede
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

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

// op 36 (sim_tax_rates; Belegung in core/README.md)
static inline bool rv_op_36(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_36";
  rv_len_(fn, "par", np, 7); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 8);
  rv_tax_rates(par[0], par[1], par[2] != 0, par[3], par[4] != 0, par[5], par[6] != 0, out);
  return true;
}

// op 57 Art 13 (rv_wd; sim_flat_tax_rate): Satz der Abgeltungsteuer mit Kirchensteuer
static inline bool rv_wd_13(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 15);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
  out[0] = 0.25 / (1 + 0.25 * par[1]);
  return true;
}

// op 62 Art 5 (rv_tsp; sim_tariff_diff): Differenz b - a
static inline bool rv_tsp_5(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_tsp";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 5);
  rv_len_(fn, "par", np, 2);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 2 * n); rv_len_(fn, "out", nout, n);
  for (int64_t i = 0; i < n; ++i) out[i] = x[n + i] - x[i];
  return true;
}

// op 64 Art 0 (rv_eng; sim_tax_report): Steuerbericht von simulation()
static inline bool rv_eng_0(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_eng";
  rv_lmin_(fn, "par", np, 2);
  rv_int_(fn, par, 0, 0, 2);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, n + 6); rv_len_(fn, "out", nout, n + 3);
  for (int64_t i = 0; i < n; ++i) out[i] = 100.0 * x[i];
  const double* t = x + n;                                    // used_total, rate, annual, remaining, gains, losses
  out[n] = t[0] * t[1];
  out[n + 1] = bst_max2(0.0, t[2] - t[3]);
  out[n + 2] = t[4] - t[5];
  return true;
}

// op 64 Art 1 (rv_eng; sim_summary): summary.SimLevResult
static inline bool rv_eng_1(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_eng";
  rv_lmin_(fn, "par", np, 2);
  rv_int_(fn, par, 0, 0, 2);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "par", np, 5); rv_len_(fn, "x", nx, n + 5); rv_len_(fn, "out", nout, 4);
  const double* v = x + n;                                    // worth[1], worth[N], twr[N], invested[1], invested[N]
  const bool ext = par[3] != 0, inv = par[4] != 0;
  out[0] = sl_r_fround(par[2] / 365.25, 2.0);
  if (inv) {
    const double s = sl_r_sum(n, x, 1);
    out[1] = v[3] - s;
  } else {
    out[1] = SIMLEV_NA;
  }
  if (ext) {
    out[2] = v[2] - 1.0;
  } else {
    const double den = inv ? v[3] : v[0], q = v[1] / den;
    out[2] = q - 1.0;
  }
  const double iv = inv ? v[4] : v[0], d = v[1] - iv;
  out[3] = d / iv;
  return true;
}

// op 64 Art 2 (rv_eng; sim_open_lots): offene Lots wie Engine::open_lots_out
static inline bool rv_eng_2(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_eng";
  rv_lmin_(fn, "par", np, 2);
  rv_int_(fn, par, 0, 0, 2);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "par", np, 3);
  const bool hv = par[2] != 0;
  rv_len_(fn, "x", nx, (hv ? 5 : 4) * n); rv_len_(fn, "out", nout, 1 + 4 * n);
  const double *date = x, *rem = x + n, *price = x + 2 * n, *vp = x + 3 * n, *has = x + 4 * n;
  for (int64_t i = 0; i < nout; ++i) out[i] = 0.0;
  int64_t k = 0;
  for (int64_t i = 0; i < n; ++i) if (rem[i] > 0) ++k;
  out[0] = (double) k;
  int64_t j = 0;
  for (int64_t i = 0; i < n; ++i) {
    if (!(rem[i] > 0)) continue;
    out[1 + j] = date[i]; out[1 + k + j] = rem[i]; out[1 + 2 * k + j] = price[i];
    out[1 + 3 * k + j] = (!hv || has[i] != 0) ? vp[i] : 0.0;
    ++j;
  }
  return true;
}

}  // namespace

#endif
