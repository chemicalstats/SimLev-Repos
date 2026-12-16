// core/slk_gfe_research.h
// Rollierende Kerne: Mittelwert, Maximum, Kovarianz, reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_gfe.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_gfe.cpp).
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
//   roll_mean_core     rollierender Mittelwert mit kompensierter Summe
//   roll_max_core      rollierendes Maximum in O(n) (seit 1.6.3; Hoch von signal_drawdown(window))
//   roll_cov_core      rollierende Kovarianz
//
// Inhalt:     roll_cov_p.
#ifndef SLK_GFE_RESEARCH_H
#define SLK_GFE_RESEARCH_H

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
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gla_linalg.h"
#include "slc_models.h"
#include "slc_gnu_num.h"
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
// Rollierender Mittelwert (Fenster n inklusive aktueller Zeile)
// ---------------------------------------------------------------------------

// Gleitende Summe mit Neumaier-Kompensation; alle 4096 Schritte wird die
// Fenstersumme neu aufgebaut, damit sich keine Rundungsfehler ansammeln.
// NA/NaN im Fenster ergeben NA (wie die kumulierte Summe in R). Seit 1.6.3 ueber sl_roll_mean (slc_gfe_msgarch.cpp).
static auto roll_mean_core(simlev_host::NumVec x, int n) {
  const int m = x.size();
  auto out = SIMLEV_NUM(m, SIMLEV_NA);
  if (n < 1 || n > m) return SIMLEV_DONE(out);
  sl_roll_mean(m, &x[0], n, SIMLEV_NA, &out[0]);
  return SIMLEV_DONE(out);
}

// ---------------------------------------------------------------------------
// Rollierendes Maximum (seit 1.6.3; Fenster w inklusive aktueller Zeile, am Anfang verkuerzt)
// ---------------------------------------------------------------------------

// out[i] = max(x[max(0, i - w + 1) .. i]) fuer i = 0 .. m - 1, mit NaN (auch NA) als -Inf: das Hoch von
// signal_drawdown(window = w) (R ind_signals.R, Python _ind_signals.py, Julia ind_signals.jl: xp = NaN -> -Inf, je Zeile
// max/np.max/maximum ueber das Fenster, O(m w)) in O(m) ueber eine monotone Schlange der Zeilen (jede Zeile kommt
// einmal hinein und hoechstens einmal heraus). Gleich grosse Werte unterscheiden sich nur bei -0/+0; zero waehlt:
//   0  der frueheste unter den groessten Werten des Fensters (R: max() = rmax mit '>', erstes Auftreten);
//   1  -0 < +0 (Julia: maximum, "maximum([0.0, -0.0]) === 0.0").
// Python (np.max) haengt bei gemischten Nullen von den SIMD-Bahnen von numpy ab und ist dort keiner der Regeln
// gleich; sonst (kein Fenster, dessen Maximum 0 ist und beide Vorzeichen enthaelt) ist jede Regel bitgleich.
// Gelesen wird nur x, geschrieben nur out (m Werte, Speicher des Aufrufers; x und out duerfen nicht ueberlappen).
// Rueckgabe 0 in Ordnung, 1 w < 1 oder zero nicht 0/1 (dann bleibt out unveraendert; die Sprachen behalten fuer
// w < 1 ihren bisherigen Weg). w > m wirkt wie w = m (kumuliertes Maximum). m = 0: nichts zu tun.
static inline int roll_max_core(int64_t m, const double* x, int64_t w, int zero, double* out) {
  if (w < 1 || (zero != 0 && zero != 1)) return 1;
  if (m <= 0) return 0;
  if (w > m) w = m;
  std::vector<int64_t> q((std::size_t) m);   // Zeilennummern, Werte fallend (zero 0: nicht steigend)
  std::vector<double> v((std::size_t) m);    // x mit NaN -> -Inf
  int64_t h = 0, t = 0;                      // Schlange q[h .. t - 1]
  for (int64_t i = 0; i < m; ++i) {
    const double xi = std::isnan(x[i]) ? -INFINITY : x[i];
    v[(std::size_t) i] = xi;
    if (zero == 0) {
      while (t > h && v[(std::size_t) q[(std::size_t) (t - 1)]] < xi) --t;      // gleiche bleiben (frueheste vorn)
    } else {
      while (t > h) {
        const double b = v[(std::size_t) q[(std::size_t) (t - 1)]];
        if (b < xi || (b == xi && std::signbit(b) && !std::signbit(xi))) --t;  // -0 < +0
        else break;
      }
    }
    q[(std::size_t) t++] = i;
    if (q[(std::size_t) h] <= i - w) ++h;     // vorderste Zeile faellt aus dem Fenster
    out[i] = v[(std::size_t) q[(std::size_t) h]];
  }
  return 0;
}

// ---------------------------------------------------------------------------
// Rollierende Kovarianz (Populationsform, Fenster n inklusive aktueller Zeile)
// ---------------------------------------------------------------------------

// Zwei Durchgaenge je Fenster (erst Mittelwerte, dann zentrierte Produkte):
// vermeidet die Ausloeschung von E[xy] - E[x]E[y]. Aufwand O(n * Fenster).
// Fenster mit nicht endlichen Werten ergeben NA.
// Seit 1.7.0 die Rechnung auf Zeigern (roll_cov_p; auch fuer research_vec op 48), roll_cov_core ist die Huelle des
// Hosts. out m Werte, vorher mit NA belegt; Fenster ausserhalb 1 .. m: alle NA.
static void roll_cov_p(int m, const double* x, const double* y, int n, double* out) {
  for (int i = 0; i < m; ++i) out[i] = SIMLEV_NA;
  if (n < 1 || n > m) return;
  for (int i = n - 1; i < m; ++i) {
    slc_sum sx = 0.0, sy = 0.0; bool ok = true;
    for (int k = i - n + 1; k <= i; ++k) { if (!std::isfinite(x[k]) || !std::isfinite(y[k])) { ok = false; break; } sx += x[k]; sy += y[k]; }
    if (!ok) continue;
    const double mx = sx / n, my = sy / n;
    slc_sum c = 0.0, cx = 0.0, cy = 0.0;
    for (int k = i - n + 1; k <= i; ++k) { const double dx = x[k] - mx, dy = y[k] - my; c += dx * dy; cx += dx; cy += dy; }
    out[i] = (c - cx * cy / n) / n;                 // Korrektur fuer Rundung im Mittelwert
  }
}
static auto roll_cov_core(simlev_host::NumVec x, simlev_host::NumVec y, int n) {
  const int m = x.size();
  auto out = SIMLEV_NUM(m, SIMLEV_NA);
  if (n < 1 || n > m || y.size() != m) return SIMLEV_DONE(out);
  std::vector<double> o((size_t) m);
  roll_cov_p(m, x.begin(), y.begin(), n, o.data());
  for (int i = 0; i < m; ++i) out[i] = o[(size_t) i];
  return SIMLEV_DONE(out);
}
}  // namespace

#endif
