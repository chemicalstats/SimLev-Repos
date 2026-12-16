/* core/cabi_iba.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich IBA (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_por_research.h"

/* Hilfskerne seit 1.6.5 (slk_por_research.h, research_vec): op, x (nx), par (np) -> out (nout, gehoert dem
 * Aufrufer). Unpassende Abmessungen: Code 5 (BADCALL). Seit 1.7.0 cx (sl_ctx, darf NULL sein): Warnungen der
 * Verteilungsbausteine, die Julia danach wie bei den slc-Kernen ausgibt (SLib._finish). */
SIMLEV_C_EXPORT int simlev_c_research_vec(int op, const double* x, int64_t nx, const double* par, int64_t np,
                                          double* out, int64_t nout, sl_ctx* cx) {
    return cabi::run([&] {
        if (nx < 0 || np < 0 || nout < 0) cabi::badcall("research_vec: Laenge negativ");
        if (!simlev::research_vec(op, nx, x, np, par, nout, out, cx))
            cabi::badcall("research_vec: Abmessungen passen nicht (op %d)", op);
    });
}
