// core/slk_iau_research.h
// Rechenarten der Ausgabe (Achsenteilung von R's pretty), reine Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R hat keine Bindung (R nutzt base::pretty);
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_iau.cpp).
// Kanonisch in core/; R und Python bauen aus
// Byte-fuer-Byte-Kopien in r/src/ bzw. python/src/core/ (core/sync.py
// --write/--check); Aenderungen nur in core/ vornehmen und danach kopieren.
// Julia ruft die Kerne ueber die C-ABI-Huelle core/cabi_iau.cpp auf (julia/src/b_iau.jl) und baut aus der
// Byte-fuer-Byte-Kopie in julia/deps/core/ (libslc, julia/deps/build.jl).
//
// Aufbau wie alle C++-Kerne (slk_iho_core.h): statische Funktionen ueber den Host-Makros SIMLEV_* (Fehler, NA),
// die die einbindende Huelle festlegt (R: simlev_capi.h, Python: _ext_common.h, Julia: cabi_iho.h). par[] in der Belegung aus
// core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
//
// Inhalt:     rv_svix_pretty, rv_svix_0 (Achsenteilung r_pretty).
#ifndef SLK_IAU_RESEARCH_H
#define SLK_IAU_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (ueber slk_gnu_research.h eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slk_gnu_research.h"
#include "slc_gel_elem.h"

#include <algorithm>
#include <climits>
#include <limits>
#include <cmath>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
#define SVIX_PRETTY_HOCH 1.5
#define SVIX_PRETTY_U5 0.5
#define SVIX_PRETTY_ZELLE_MAX 10

namespace simlev {

// op 65: uebrige Rechnungen von svg (Achsenteilung r_pretty), indicators (Wochenendtage), cov2cor fuer regime_hmm und
// Pruefung der Zahlungsreihen des Dashboards, par[0] = Art (Belegung in core/README.md). Achsenteilung wie die
// bisherige Nachbildung von R_pretty in Python und Julia (Rechenfolge der Ausdruecke, log10 und pow aus libm); Status
// fuer die Faelle, in denen eine Sprache bisher abbrach (Python: log10 von 0, Division durch die Einheit 0; Julia:
// Int() einer nicht endlichen Zahl). Ist die Teilung unendlich (Spannweite hi - lo bzw. ihr Teil nicht darstellbar),
// bricht der Kern mit einem Fehler ab, in allen Sprachen mit demselben Text (Schluessel m.r_pretty in
// core/meldungen.tsv, die Tests vergleichen beide).
static void rv_svix_pretty(double lo, double hi, double n, double min_n, int64_t cap, double* out) {
  double* v = out + 3;
  out[0] = 0; out[1] = 0; out[2] = 0;
  if (!(std::isfinite(lo) && std::isfinite(hi))) {                // nicht endlich: eine Marke 0
    out[2] = 1;
    if (cap >= 1) v[0] = 0.0;
    return;
  }
  if (hi < lo) std::swap(lo, hi);
  const double h = 1.5, h5 = 0.5 + 1.5 * h, epsv = 1e-10;
  const double dx = hi - lo;
  double cell;
  bool i_small;
  if (dx == 0 && hi == 0) {
    cell = 1.0; i_small = true;
  } else {
    cell = std::max(std::fabs(lo), std::fabs(hi));
    double u = 1 + (h5 >= SVIX_PRETTY_HOCH * h + SVIX_PRETTY_U5 ? 1 / (1 + h) : SVIX_PRETTY_HOCH / (1 + h5));
    u *= std::max(1.0, n) * std::numeric_limits<double>::epsilon();
    i_small = dx < cell * u * 3;
  }
  if (i_small) {
    if (cell > SVIX_PRETTY_ZELLE_MAX) cell = 9 + cell / SVIX_PRETTY_ZELLE_MAX;
    cell *= 0.75;
    if (min_n > 1) cell /= min_n;
  } else {
    cell = dx;
    if (n > 1) cell /= n;
  }
  if (std::isinf(cell))
    SIMLEV_FAIL("%s: Achsenteilung nicht möglich, die Spannweite der Werte ist nicht darstellbar (Überlauf).",
                "r_pretty");
  int st = cell == 0 ? 1 : 0;
  const double base = sl_pow(10.0, std::floor(sl_log10(cell)));
  double unit = base;
  if (2 * base - cell < h * (cell - unit)) {
    unit = 2 * base;
    if (5 * base - cell < h5 * (cell - unit)) {
      unit = 5 * base;
      if (10 * base - cell < h * (cell - unit)) unit = 10 * base;
    }
  }
  if (st == 0 && unit == 0) st = 3;
  double ns = std::floor(lo / unit + epsv), nu = std::ceil(hi / unit - epsv);
  out[0] = st;
  if (st == 1 || st == 3) {                                       // Einheit 0: ohne Marken (Python und Julia brachen ab)
    out[1] = std::floor(0.5 + nu - ns);
    return;
  }
  while (ns * unit > lo + epsv * unit) ns -= 1;
  while (nu * unit < hi - epsv * unit) nu += 1;
  const double kv = std::floor(0.5 + nu - ns);
  out[1] = kv;
  int64_t k = (int64_t) kv;
  if ((double) k < min_n) {
    k = (int64_t) min_n - k;
    if (ns >= 0) {
      nu += (double) (k / 2); ns -= (double) (k / 2 + k % 2);
    } else {
      ns -= (double) (k / 2); nu += (double) (k / 2 + k % 2);
    }
  }
  const int64_t m = (int64_t) (nu - ns) + 1;
  out[2] = (double) m;
  for (int64_t i = 0; i < m && i < cap; ++i) v[i] = (ns + (double) i) * unit;
}

// op 65 Art 0 (rv_svix; iau_r_pretty): Achsenteilung r_pretty
static inline bool rv_svix_0(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_svix";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 3);
  rv_len_(fn, "par", np, 5); rv_len_(fn, "x", nx, 0); rv_lmin_(fn, "out", nout, 3);
  rv_par_(fn, par, 3, par[3] <= INT_MAX, "(-Inf, 2^31 - 1]");                // Markenzahl und Mindestzahl werden zu Ganzzahlen
  rv_par_(fn, par, 4, par[4] <= INT_MAX, "(-Inf, 2^31 - 1]");
  rv_svix_pretty(par[1], par[2], par[3], par[4], nout - 3, out);
  return true;
}
}  // namespace

#endif
