/* core/cabi_reg.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich REG (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_iho_core.h"
#include "slk_gnu_research.h"
#include "slk_reg_research.h"

/* HMM-EM aus einem Startwert (seit 1.5.0; slk_por_research.h, hmm_em): X Tn x d, mu k x d, S d x d x k, A k x k
 * (an Ort und Stelle), p0 (k), filt, smooth, lB (Tn x k) -> *status 0 oder 1 (Fehler: Startwert verwerfen), *ll, *iter,
 * seit 1.7.0 *abbruch (1 = die Schleife endete an der Abbruchschranke). Längen hinter dem Feld: n_X (Tn d), n_mu (k d),
 * n_S (d d k), n_A (k k), n_p0 (k), n_ridge (d d), cap_filt, cap_smooth, cap_lB (mindestens Tn k); geprüft im Kern */
SIMLEV_C_EXPORT int simlev_c_hmm_em(const double* X, int64_t n_X, int64_t Tn, int64_t d, int64_t k, double* mu,
                                    int64_t n_mu, double* S, int64_t n_S, double* A, int64_t n_A, double* p0,
                                    int64_t n_p0, int64_t n_iter, double tol, const double* ridge, int64_t n_ridge,
                                    double* filt, int64_t cap_filt, double* smooth, int64_t cap_smooth, double* lB,
                                    int64_t cap_lB, int32_t* status, double* ll, int64_t* iter, int32_t* abbruch) {
    return cabi::run([&] {
        if (Tn < 1 || d < 1 || k < 1 || Tn > INT_MAX || d > INT_MAX || k > INT_MAX || n_iter < INT_MIN ||
            n_iter > INT_MAX)
            cabi::badcall("hmm_em: Abmessungen passen nicht");
        int it = 0, ab = 0;
        *status = simlev::hmm_em((int) Tn, (int) d, (int) k, n_X, X, n_mu, mu, n_S, S, n_A, A, n_p0, p0, (int) n_iter,
                                 tol, n_ridge, ridge, ll, cap_filt, filt, cap_smooth, smooth, cap_lB, lB, &it, &ab);
        *iter = it;
        *abbruch = ab;
    });
}
