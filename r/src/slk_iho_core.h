/*
 * core/slk_iho_core.h -- Gemeinsame Kerne von R, Python und Julia: Aufbau, Host-Schnittstelle,
 * Rueckmeldungen, Gleitkomma-Regeln
 *
 * GEMEINSAME QUELLE FUER R, PYTHON UND JULIA. Jeder geteilte native Kern ist geteilt in die
 * Rechnung (core/slk_<bereich>_<thema>.h; ohne R- und Python-Header) und die Huellen (R:
 * r/src/b_<bereich>.cpp mit den .Call-Funktionen; Python: python/src/_ext_<bereich>.cpp im Modul
 * simlev._ext). Kanonisch sind die Dateien in core/; R und Python
 * bauen aus Byte-fuer-Byte-Kopien in r/src/ bzw. python/src/core/ (core/sync.py
 * --write/--check). Aenderungen nur in core/, danach kopieren. Julia ist der dritte
 * Host (C-ABI-Huelle core/cabi_*.cpp, Kopie in julia/deps/core/; bis 1.1.0 eigene Ports).
 * Zufallszahlen ziehen die geteilten Kerne nur aus einem uebergebenen Strom sl_rng der C-Bibliothek slc
 * (slk_abh_research.h, slk_pla_research.h, slk_ueb_research.h), nie aus dem Zufall des Hosts (seit 1.0.0);
 * die frueheren Bootstrap-, DCC- und MS-GARCH-Kerne rechnet die C-Bibliothek slc (core/slc_*.cpp).
 *
 * Host-Schnittstelle. Ein Kern sieht seinen Host nur ueber diese Namen; die
 * einbindende Huelle definiert sie vorher (R: simlev_capi.h, Abschnitt "R als Host der
 * gemeinsamen Kerne"; Python: python/src/_ext_common.h, Engine _ext_sim.cpp; Julia:
 * core/cabi_*.cpp, Fehler als C++-Ausnahme, die die Huelle in einen Rueckgabecode umsetzt):
 *
 *   simlev_host::NumVec, IntVec   Sicht auf einen Vektor (ptr, len, bei R und Python auch sexp;
 *                                 v[i], size(), begin(), end())
 *   simlev_host::NumMat           Sicht auf eine Matrix (spaltenweise; m(i, j), nrow() als
 *                                 int64_t, ncol() als int; SIMLEV_MATRIX(nr, nc) ebenso)
 *   SIMLEV_NA                     R's NA_real_ (Python: simlev_na_real())
 *   SIMLEV_FAIL(fmt, ...)         Fehler mit Text (printf-Format, UTF-8); kehrt nicht
 *                                 zurueck. R: stop() mit genau diesem Text (sl::stop);
 *                                 Python: ValueError mit dem Text, den die Python-Seite in
 *                                 die Fehlerklasse des reinen Python-Kerns umsetzt.
 *   SIMLEV_CHECK_INTERRUPT()      Benutzerabbruch pruefen; kehrt bei Abbruch nicht
 *                                 zurueck. R: sl::check_interrupt() wie bisher; Python:
 *                                 PyErr_CheckSignals() (KeyboardInterrupt), der Kern laeuft
 *                                 dazu mit gehaltener GIL.
 *   SIMLEV_NUM, SIMLEV_MATRIX,    Ergebnisfelder anlegen bzw. kopieren (R: neue
 *   SIMLEV_COPY(_VEC)             R-Vektoren; Python: Speicher je Thread, die Huelle
 *                                 kopiert nach dem Kern in Python-Objekte)
 *   SIMLEV_LIST, SIMLEV_DONE,     Ergebnis zurueckgeben (benannte Liste bzw. Vektor;
 *   SIMLEV_SET_FLAG               Python: Tupel), Attribut setzen
 *
 * Seit 1.6.3 entfallen (von keinem Kern genutzt): SIMLEV_WARN, SIMLEV_INT, SIMLEV_CLONE,
 * SIMLEV_R_FINITE, SIMLEV_NA_INTEGER und simlev_host::LglVec.
 *
 * Die Tagesengine (slk_sim_engine.h) und der Tarifkern (slk_sim_tariff.h) haben
 * eigenen Zustand und brauchen vom Host nur die Gleitkomma-Regeln dieser Datei. Die
 * frueheren Engine-Kerne (simulation_core_impl.h, fifo_core_impl.h, tax_core_impl.h) auf
 * dem Simulationszustand des Hosts (simlev_host::Obj) sind seit 1.4.0 entfallen.
 *
 * Fuer R stehen hinter allen Namen genau die Aufrufe, die vor der Teilung im Kern
 * standen (geprueft per Disassemblierung).
 *
 * Fehlwerte (Kernvertrag Regel 6): ein Gleitkommawert ist eine Zahl (endlich oder +-Inf) oder fehlend
 * (x != x). Der Kern unterscheidet nicht zwischen NA und NaN und sagt im Inneren kein Bitmuster zu;
 * Rechenoperationen nach IEEE (ein fehlender Operand ergibt fehlend, ohne Hilfsfunktion je Operation). An der
 * Grenze zur Sprache setzt sl_na_auslass (slc_gkx_ctx.h) jedes fehlende double der Ausgabefelder in einem Durchgang auf
 * genau ein Bitmuster, das stille NaN mit unterem Wort 1954 (0x7FF80000000007A2), das R als NA zeigt (bis 1.6.6
 * zwei Zustaende mit der Regel "NA vor NaN" ueber simlev_add, simlev_sub, simlev_mul, simlev_div).
 *
 * Gleitkomma: jede Kerndatei bricht bei -ffast-math ab und schaltet das
 * Zusammenziehen von a * b + c zu fma ab (Pragma; unter GCC nur, wo fma ueberhaupt
 * erzeugt werden kann, siehe dort; Python setzt SIMLEV_FP_CONTRACT_BY_FLAG und
 * uebersetzt mit -ffp-contract=off). Kein long double (seit 1.1.0: kompensierte Summen in
 * der Tagesengine, ganzzahlig und double-double in kendall_tau_core; vorher wie R 80 Bit auf
 * x86-64, 128 Bit auf aarch64). Elementarfunktionen ueber slc_gel_elem.h (sl_exp, sl_log, sl_pow ...; eigene
 * Umsetzungen seit 1.7.0), sqrt aus der libm des Systems.
 *
 * Diese Datei ist reines C99 und auch aus C++ nutzbar.
 */
#ifndef SLK_IHO_CORE_H
#define SLK_IHO_CORE_H

#include <limits.h>
#include <stdint.h>
#include <string.h>

#include "slc_gkx_ctx.h"   /* sl_na, sl_na_auslass: Fehlwert und Auslass */

#ifdef __cplusplus
extern "C" {
#endif

/* fehlender Wert (sl_na, slc_gkx_ctx.h: das Bitmuster des Auslasses); im Inneren zaehlt nur x != x (bis 1.6.6 R's
 * NA_real_ 0x7FF00000000007A2) */
static inline double simlev_na_real(void) { return sl_na(); }
#define SIMLEV_NA_REAL (simlev_na_real())

/* min(a, b) bzw. max(a, b) zweier Zahlen: fehlend, sobald ein Operand fehlt (sonst wie R's min/max), und R's &
 * dreiwertig (0 FALSE, 1 TRUE, 2 NA); gemeinsam fuer Tagesengine und Auswertung */
static inline double simlev_min2(double a, double b) { return (a != a || b != b) ? a + b : (b < a ? b : a); }
static inline double simlev_max2(double a, double b) { return (a != a || b != b) ? a + b : (b > a ? b : a); }
static inline int simlev_r_and(int a, int b) { return (a == 0 || b == 0) ? 0 : ((a == 2 || b == 2) ? 2 : 1); }

#ifdef __cplusplus
}
#endif

#endif
