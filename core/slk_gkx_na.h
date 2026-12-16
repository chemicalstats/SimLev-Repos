/* core/slk_gkx_na.h – interne Hilfe der linearen Algebra (SimLev core): Bitmuster für fehlende Werte
 * Inhalt:     slc_na_real (= sl_na, slc.h). Fehlende Werte: ein Zustand (x != x).
 * Konstanten: keine.
 * Reinraum:   eigener SimLev-Code.
 */
#ifndef SLK_GKX_NA_H
#define SLK_GKX_NA_H

#include <math.h>
#include <stdint.h>
#include <string.h>


static inline double slc_na_real(void) { return sl_na(); }

#endif
