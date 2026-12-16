// core/slk_dsh_research.h
// Rechenkerne des Dashboards (research_vec), reine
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
// Inhalt:     rv_dash_ext, rv_dash_betrag.
#ifndef SLK_DSH_RESEARCH_H
#define SLK_DSH_RESEARCH_H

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

#define DASH_EINHEIT_MIO 1e6
#define DASH_EINHEIT_TSD 1e3
#define DASH_RUND_TOL (1e-8)
#define DASH_TSD_GANZ 1000
namespace simlev {

// ── Dashboard (plot.SimLevResult, plot_dashboard; seit 1.7.0) ───────────────────────────────────────────────────────
// R's max(x) bzw. min(x) ohne na.rm (summary.c rmax/rmin): erstes NaN, ein NA geht jedem NaN vor; leer: -Inf bzw. Inf
// und *leer = 1 (R warnt dann).
static double rv_dash_ext(int64_t n, const double* x, bool mx, int* leer) {
  double s = 0.0;
  bool upd = false;
  for (int64_t i = 0; i < n; ++i) {
    if (std::isnan(x[i])) { s = x[i]; upd = true; break; }
    else if ((mx ? x[i] > s : x[i] < s) || !upd) { s = x[i]; upd = true; }
  }
  if (leer) *leer = upd ? 0 : 1;
  return upd ? s : (mx ? -INFINITY : INFINITY);
}

// R's max(a, b) zweier Zahlen (NaN bzw. NA bleibt)
static inline double rv_dash_max2(double a, double b) { return simlev_max2(a, b); }

// sprintf("%.*f", d, v) als Zahl (as.numeric des Textes; "Inf", "NaN" wie R)
static double rv_dash_fmtnum(int d, double v) {
  char buf[512];
  SlcCNum cnum_;   // Text und Lesen mit Dezimalpunkt (seit 1.7.0)
  std::snprintf(buf, sizeof buf, "%.*f", d, v);
  return std::strtod(buf, nullptr);
}

// Wahl von Einheit und Nachkommastellen eines Betrags (format_amount): v = z / u, d Stellen, Einheit 0 (1), 1 (Tsd.),
// 2 (Mio.); Achsenwerte (s3 = 0) mit so vielen Stellen (0 bis 3), dass sie bis 1e-8 relativ exakt sind, Endwert
// (s3 = 1) mit 3 gültigen Stellen; erreicht der gerundete Betrag 1000, die nächste Einheit. Vergleiche mit NaN sind
// falsch; Zustand 1 = z fehlt, 2 = z unendlich. Seit 1.7.0 zeichnen die Sprachen beide Fälle statt abzubrechen:
// fehlend v = NaN, 0 Stellen, ohne Einheit (Text „NA“); unendlich v = z, 0 Stellen, Mio. („Inf Mio.“, „-Inf Mio.“).
static void rv_dash_betrag(double z, bool s3, double* o) {
  if (std::isnan(z)) { o[0] = z; o[1] = 0; o[2] = 0; o[3] = 1; return; }
  if (std::isinf(z)) { o[0] = z; o[1] = 0; o[2] = 2; o[3] = 2; return; }
  double u = std::fabs(z) >= DASH_EINHEIT_MIO ? DASH_EINHEIT_MIO : (std::fabs(z) >= DASH_EINHEIT_TSD ? DASH_EINHEIT_TSD : 1.0);
  double v = 0.0, d = 0.0;
  auto pick = [&](double uu) {
    u = uu;
    v = z / uu;
    if (s3) {
      const double lg = std::floor(sl_log10(rv_dash_max2(std::fabs(v), 1.0)));
      d = rv_dash_max2(0.0, 2 - lg);
    } else {
      d = 3;
      for (int k = 0; k <= 2; ++k)
        if (std::fabs(v - sl_r_fround(v, k)) < DASH_RUND_TOL * rv_dash_max2(1.0, std::fabs(v))) { d = k; break; }
    }
  };
  pick(u);
  const bool dok = d >= 0 && d <= 3;
  if (dok && u < DASH_EINHEIT_MIO && std::fabs(rv_dash_fmtnum((int) d, v)) >= DASH_TSD_GANZ) pick(u * DASH_TSD_GANZ);
  if (s3 && d > 0 && d <= 3 && std::fabs(rv_dash_fmtnum((int) d, v)) >= sl_r_pow1(10.0, 3 - d)) d -= 1;
  o[0] = v; o[1] = d; o[2] = u == DASH_EINHEIT_MIO ? 2 : (u == DASH_EINHEIT_TSD ? 1 : 0); o[3] = 0;
}
}  // namespace

#endif
