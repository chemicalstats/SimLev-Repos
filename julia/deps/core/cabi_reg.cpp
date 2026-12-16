/* core/cabi_reg.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich REG (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_iho_core.h"
#include "slk_gnu_research.h"
#include "slk_reg_research.h"

/* HMM-EM aus einem Startwert (seit 1.5.0; slk_por_research.h, hmm_em): X Tn x d, mu k x d, S d x d x k, A k x k
 * (an Ort und Stelle), p0 (k), filt, smooth, lB (Tn x k) -> *status 0 oder 1 (Fehler: Startwert verwerfen), *ll, *iter,
 * seit 1.7.0 *abbruch (1 = die Schleife endete an der Abbruchschranke) */
SIMLEV_C_EXPORT int simlev_c_hmm_em(const double* X, int64_t Tn, int64_t d, int64_t k, double* mu, double* S, double* A,
                                    double* p0, int64_t n_iter, double tol, const double* ridge, double* filt,
                                    double* smooth, double* lB, int32_t* status, double* ll, int64_t* iter,
                                    int32_t* abbruch) {
    return cabi::run([&] {
        if (Tn < 1 || d < 1 || k < 1) cabi::badcall("hmm_em: Abmessungen passen nicht");
        int it = 0, ab = 0;
        *status = simlev::hmm_em((int) Tn, (int) d, (int) k, X, mu, S, A, p0, (int) n_iter, tol, ridge, ll, filt, smooth,
                                 lB, &it, &ab);
        *iter = it;
        *abbruch = ab;
    });
}
