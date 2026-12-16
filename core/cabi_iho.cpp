/* core/cabi_iho.cpp -- C-ABI-Huelle der geteilten C++-Kerne (dritter Host: Julia), Teil IHO; die exportierten
 * Funktionen der übrigen Bereiche stehen in core/cabi_<ber>.cpp, der gemeinsame Rahmen in core/cabi_iho.h
 *
 * Inhalt: simlev_c_last_error (Text des letzten Fehlers). simlev_c_flat_layout (feste Groessen und Schrittweiten
 * der flachen Felder der Tagesengine) steht in core/cabi_sim.cpp.
 *
 * Die C-ABI-Huelle (diese Datei und core/cabi_<ber>.cpp) stellt die geteilten Kerne hinter einer reinen
 * C-Schnittstelle bereit (extern "C"; nur Zeiger, Laengen und Skalare), ueber die Julia sie per ccall aufruft
 * (julia/src/gfe_cabi.jl). Gebaut von julia/deps/build.jl in die Bibliothek libslc (neben den C-Quellen von slc),
 * mit denselben Gleitkomma-Schaltern wie R und Python (-O2 -ffp-contract=off -fno-fast-math,
 * SIMLEV_FP_CONTRACT_BY_FLAG wie Python). Kanonisch in core/, Kopie in julia/deps/core/ (core/sync.py); R und
 * Python bauen sie nicht.
 *
 * Die frueheren Engine-Kerne (simulation_core_impl.h, fifo_core_impl.h, tax_core_impl.h) mit ihrem Host auf
 * dem Simulationszustand von Julia (simlev_host::Obj, simlev_c_asset, simlev_c_layout) sind seit 1.4.0
 * entfallen; die Tagesengine (slk_sim_engine.h) erreicht Julia ueber simlev_c_engine_* (core/cabi_sim.cpp).
 *
 * Rueckgabecodes: 0 in Ordnung, 1 Fehler des Kerns (Text), 2 Benutzerabbruch (seit 1.7.0 wieder, ueber den
 * Abbruchhaken; 1.6.3 bis 1.6.6 entfallen), 3 kein Speicher, 4 unbekannte Ausnahme, 5 Fehlaufruf der Huelle
 * (Laengen; Text).
 */
#include "cabi_iho.h"

/* ===========================================================================
 * Exportierte Funktionen (Praefix simlev_c_). Laengen als int64_t, Matrizen spaltenweise.
 * ========================================================================= */

SIMLEV_C_EXPORT const char* simlev_c_last_error(void) { return cabi::last_error(); }
