/* core/cabi_gka.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich GKA (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_gka_handel.h"

/* Indikatorbibliothek (seit 1.6.6, slk_ind_core.h). Handelstage einer Spalte: x (m), filled (m, 0/1) oder NULL,
 * day (m Tagesnummern) oder NULL, mode 0 Vektor / 1 auto / 2 filled / 3 all, seit 1.7.0 regel (0 oder Bits 1 nur mit
 * Wert, 2 nur mit positivem Wert) -> mask (m, 0/1; bei mode 0 ohne regel auch NULL), counts (seit 1.7.0 6: dazu Zeilen
 * ohne Wert nach dem ersten Wert, die die Regel 1 ausnimmt), ppy (1). Laengen hinter dem Feld: n_filled, n_day (je
 * m, NULL: 0), n_counts (mindestens 6); geprueft im Kern */
SIMLEV_C_EXPORT int simlev_c_gka_mask(const double* x, int64_t m, const int32_t* filled, int64_t n_filled,
                                      const double* day, int64_t n_day, int mode, int regel, int32_t* mask,
                                      double* counts, int64_t n_counts, double* ppy) {
    return cabi::run([&] {
        if (m < 0) cabi::badcall("gka_mask: Laenge negativ");
        int64_t c[simlev::ind::Z_N];
        simlev::ind::handel_cap_("simlev_c_gka_mask", "counts", n_counts, simlev::ind::Z_N);
        simlev::ind::trading_mask(x, m, n_filled, filled, n_day, day, mode, regel, mask, simlev::ind::Z_N, c, ppy);
        for (int k = 0; k < simlev::ind::Z_N; ++k) counts[k] = (double) c[k];
    });
}

/* Seit 1.7.0: gemeinsame Handelstage von k Spalten: X (m x k, spaltenweise) oder NULL, filled (m x k, 0/1) und hat (k,
 * 0/1: Spalte hat filled) oder NULL, day (m) oder NULL, mode 1 auto / 2 nur filled / 3 all, regel wie simlev_c_gka_mask
 * -> mask (m, 0/1). Laengen hinter dem Feld: n_X (m x k), n_filled (m x k), n_hat (k), n_day (m), je NULL: 0;
 * geprueft im Kern */
SIMLEV_C_EXPORT int simlev_c_gka_mask_gemeinsam(const double* X, int64_t n_X, int64_t m, int64_t k,
                                                const int32_t* filled, int64_t n_filled, const int32_t* hat,
                                                int64_t n_hat, const double* day, int64_t n_day, int mode, int regel,
                                                int32_t* mask) {
    return cabi::run([&] {
        if (m < 0 || k < 0) cabi::badcall("gka_mask_gemeinsam: Laenge negativ");
        simlev::ind::trading_mask_gemeinsam(n_X, X, m, k, n_filled, filled, n_hat, hat, n_day, day, mode, regel, mask);
    });
}
