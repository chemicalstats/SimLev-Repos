/* core/slk_gkx_na.h – interne Hilfe der linearen Algebra (SimLev core): Bitmuster für fehlende Werte
 * Inhalt:     slc_na_real (= sl_na, slc_gkx_ctx.h). Fehlende Werte: ein Zustand (x != x).
 * Konstanten: keine.
 * Reinraum:   eigener SimLev-Code.
 */
#ifndef SLK_GKX_NA_H
#define SLK_GKX_NA_H

#include "slc_gkx_ctx.h"


static inline double slc_na_real(void) { return sl_na(); }

#endif
