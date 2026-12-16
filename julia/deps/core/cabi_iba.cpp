/* core/cabi_iba.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich IBA (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_iba_verteiler.h"

/* Hilfskerne seit 1.6.5 (slk_iba_verteiler.h, research_vec): op, x (nx), par (np) -> out (nout, gehoert dem
 * Aufrufer). Negative Laenge oder NULL bei Laenge > 0: Code 5 (BADCALL); Abmessungen und par[] prueft der Verteiler
 * (interner Fehler, Code 1). Seit 1.7.0 cx (sl_ctx, darf NULL sein): Warnungen der
 * Verteilungsbausteine, die Julia danach wie bei den slc-Kernen ausgibt (SLib._finish). */
SIMLEV_C_EXPORT int simlev_c_research_vec(int op, const double* x, int64_t nx, const double* par, int64_t np,
                                          double* out, int64_t nout, sl_ctx* cx) {
    return cabi::run([&] {
        if (nx < 0 || np < 0 || nout < 0) cabi::badcall("research_vec: Laenge negativ");
        if ((nx > 0 && !x) || (np > 0 && !par) || (nout > 0 && !out))
            cabi::badcall("research_vec: Feld NULL bei Laenge > 0 (x %lld, par %lld, out %lld Werte)", (long long) nx,
                          (long long) np, (long long) nout);
        if (!simlev::research_vec(op, nx, x, np, par, nout, out, cx))
            cabi::badcall("research_vec: Abmessungen passen nicht (op %d)", op);
    });
}
