/* core/cabi_iho.cpp -- C-ABI-Huelle der geteilten C++-Kerne (dritter Host: Julia), Teil IHO; die exportierten
 * Funktionen der übrigen Bereiche stehen in core/cabi_<ber>.cpp, der gemeinsame Rahmen in core/cabi_iho.h
 *
 * Inhalt: simlev_c_last_error (Text des letzten Fehlers) und simlev_c_flat_layout (feste Groessen und Schrittweiten
 * der flachen Felder der Tagesengine; Julia prueft sie beim Vorkompilieren).
 *
 * Die C-ABI-Huelle (diese Datei und core/cabi_<ber>.cpp) stellt die geteilten Kerne hinter einer reinen
 * C-Schnittstelle bereit (extern "C"; nur Zeiger, Laengen und Skalare), ueber die Julia sie per ccall aufruft
 * (julia/src/sim_cabi.jl). Gebaut von julia/deps/build.jl in die Bibliothek libslc (neben den C-Quellen von slc),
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
#include "slk_sim_evaluate.h" /* Auswertung von simulation(), xirr */

/* ===========================================================================
 * Exportierte Funktionen (Praefix simlev_c_). Laengen als int64_t, Matrizen spaltenweise.
 * ========================================================================= */

SIMLEV_C_EXPORT const char* simlev_c_last_error(void) { return cabi::last_error(); }

/* Feldlagen der flachen Felder: Julia und die Kerne teilen keine Strukturen, wohl aber feste
 * Groessen und Schrittweiten der flachen Ein- und Ausgaben, die julia/src/sim_engine.jl und sim_evaluate.jl als
 * Zahlen annehmen (_CABI_LAYOUT). Julia vergleicht sie beim Vorkompilieren mit diesen Werten; eine Abweichung
 * (der Kern liest oder schreibt sonst neben die Felder von Julia) bricht mit Namen und Werten ab. Wert k:
 * 0 AI_N, 1 AD_N, 2 CI_N, 3 CD_N, 4 TT_N, 5 PI_N, 6 PD_N, 7 SI_N, 8 TR_N, 9 ST_N, dann die Werte je Eintrag von
 * 10 status_out, 11 lots_out, 12 sells_out, 13 taxes_out und 14, 15 events_out (Ganzzahlen, Zahlen); die
 * letzten sechs stehen dort als Zahlen und sind hier mitzufuehren. Danach -1. Als switch ohne Feld und Schleife:
 * So bleibt der Maschinencode der uebrigen Funktionen dieser Einheit unveraendert (geprueft; eine Fassung mit
 * lokalem Feld aenderte die Codeerzeugung anderer Funktionen). */
SIMLEV_C_EXPORT int64_t simlev_c_flat_layout(int64_t k) {
    switch (k) {
    case 0: return simlev_engine::AI_N; case 1: return simlev_engine::AD_N; case 2: return simlev_engine::CI_N;
    case 3: return simlev_engine::CD_N; case 4: return simlev_engine::TT_N; case 5: return simlev_prepare::PI_N;
    case 6: return simlev_prepare::PD_N; case 7: return simlev_prepare::SI_N; case 8: return simlev::TR_N;
    case 9: return simlev_eval::ST_N; case 10: return 8; case 11: return 7; case 12: return 8; case 13: return 8;
    case 14: return 9; case 15: return 2; default: return -1;
    }
}
