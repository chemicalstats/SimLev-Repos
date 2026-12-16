/* core/cabi_ent.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich ENT (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_ent_withdrawal.h"

static constexpr auto CABI_LOTS_MAX = 1000000000;

/* ---- slk_ent_withdrawal.h ----
 * mats: R, INF, CAPE, BASE (Zeiger) mit dims[8] (nr, nc je Matrix). Ergebnis in out[11] (Felder in der
 * Reihenfolge wealth, spending, planned, terminal_real, terminal_nominal, taxes_real, depletion_period,
 * failed, wealth_end, taxes_end, tariff_years (25 x (ny + 1) Pfade)) mit den Laengen outlen[11]; odims[8]: ny, paths, wealth
 * (nr, nc), wealth_end (nr, nc), tariff_years (nr, nc). tariff_par/zve wie in R (leer = ohne Tarifweg). */
SIMLEV_C_EXPORT int simlev_c_wd_simulate(const double* const* mats, const int64_t* dims, int64_t ppy, int64_t rule,
                                         const double* rp, int64_t nrp, int start_timing, double start_value,
                                         const double* income, int64_t ninc, int tax_on, double tax_rate, double tfs,
                                         double spb_annual, int vp_on, double cost, double basis_ratio, double loss0,
                                         int keep, const double* lot_n, int64_t nln, const double* lot_basis,
                                         int64_t nlb, const double* lot_vp, int64_t nlv, const int* lot_group,
                                         int64_t nlg, double spb_first, int horizon_end, const double* tariff_par,
                                         int64_t ntp, const double* zve, int64_t nzv, double* const* out,
                                         const int64_t* outlen, int64_t* odims) {
    return cabi::run([&] {
        auto r = simlev::wd_simulate(
            cabi::mat(mats[0], (int) dims[0], (int) dims[1]), cabi::mat(mats[1], (int) dims[2], (int) dims[3]),
            cabi::mat(mats[2], (int) dims[4], (int) dims[5]), cabi::mat(mats[3], (int) dims[6], (int) dims[7]),
            (int) ppy, (int) rule, cabi::vec(rp, nrp), start_timing != 0, start_value, cabi::vec(income, ninc),
            tax_on != 0, tax_rate, tfs, spb_annual, vp_on != 0, cost, basis_ratio, loss0, keep != 0,
            cabi::vec(lot_n, nln), cabi::vec(lot_basis, nlb), cabi::vec(lot_vp, nlv), cabi::ivec(lot_group, nlg),
            spb_first, horizon_end != 0, cabi::vec(tariff_par, ntp), cabi::vec(zve, nzv));
        const cabi::Mat& wealth = std::get<1>(r);
        const cabi::Mat& spending = std::get<3>(r);
        const cabi::Mat& wealth_end = std::get<17>(r);
        const cabi::Mat& tariff_years = std::get<21>(r);
        odims[0] = spending.nr; odims[1] = spending.nc; odims[2] = wealth.nr; odims[3] = wealth.nc;
        odims[4] = wealth_end.nr; odims[5] = wealth_end.nc; odims[6] = tariff_years.nr; odims[7] = tariff_years.nc;
        /* Speicher in der Reihenfolge der Anlage: wealth, spending, planned, terminal, terminal_nom, taxes,
         * depl, fail, wealth_end, taxes_end, tariff_years (seit 1.6.4 ohne den Zustand st, den der Kern lokal haelt) */
        std::deque<std::vector<double>>& st = cabi::alloc().store;
        if (st.size() < 11) cabi::badcall("wd_simulate: unerwartete Ergebnisse");
        for (int k = 0; k < 11; k++) {
            const std::size_t sk = (std::size_t) k;
            cabi::put(out[k], outlen[k], st[sk].data(), (cabi::idx_t) st[sk].size(), "wd_simulate", "Ergebnis");
        }
    });
}

/* ---- Auswertung je Pfad der Entnahme (seit 1.5.0; slk_ent_withdrawal.h) ----
 * Reine Funktionen auf Zeigern; Julia legt die Ergebnisfelder an (julia/src/withdrawal_core.jl).
 * simlev_c_wd_metrics: sp ny x np (spaltenweise), nfy, H (np Werte 0..ny) oder NULL, gamma, start_value; out[5]:
 *   mean, min, dd, ce, total (je np). simlev_c_wd_pwr: AR ny x np, legacy, H oder NULL, out (np) -> *status
 *   (0, 1 nicht endlich, 2 Median < 0.5, 3 negativ), *path.
 *   simlev_c_wd_tariff_count/_compact: M 25 x N -> nkeep bzw. out nkeep x 26. */
static void wd_horizon(const int* H, int64_t ny, int64_t np, const char* fn) {
    if (!H) return;
    for (int64_t i = 0; i < np; i++)
        if (H[i] < 0 || H[i] > ny) cabi::badcall("%s: Horizont %d ausserhalb 0..%lld", fn, H[i], (long long) ny);
}

SIMLEV_C_EXPORT int simlev_c_wd_metrics(const double* sp, int64_t ny, int64_t np, int64_t nfy, const int* H,
                                        double gamma, double start_value, double* const* out) {
    return cabi::run([&] {
        if (ny < 0 || np < 0 || nfy < 0 || nfy > ny) cabi::badcall("wd_metrics: Abmessungen passen nicht");
        wd_horizon(H, ny, np, "wd_metrics");
        std::vector<double> tmp(2 * (std::size_t) ny + 1);
        simlev::wd_metrics(ny, np, sp, nfy, H, gamma, start_value, out[0], out[1], out[2], out[3], out[4], tmp.data());
    });
}

SIMLEV_C_EXPORT int simlev_c_wd_pwr(const double* AR, int64_t ny, int64_t np, double legacy, const int* H, double* out,
                                    int32_t* status, int64_t* path) {
    return cabi::run([&] {
        if (ny < 0 || np < 0) cabi::badcall("wd_pwr: Abmessungen passen nicht");
        wd_horizon(H, ny, np, "wd_pwr");
        std::vector<double> w(std::max((std::size_t) ny * (std::size_t) np, 2 * (std::size_t) ny) + 1);
        *status = simlev::wd_pwr(ny, np, AR, legacy, H, out, path, w.data());
    });
}

SIMLEV_C_EXPORT int64_t simlev_c_wd_tariff_count(const double* M, int64_t N) {
    return N < 0 ? 0 : simlev::wd_tariff_count(N, M);
}

SIMLEV_C_EXPORT int simlev_c_wd_tariff_compact(const double* M, int64_t N, int64_t ny, int64_t nkeep, double* out) {
    return cabi::run([&] {
        if (ny < 0) cabi::badcall("wd_tariff_compact: Abmessungen passen nicht");   // seit 1.6.5
        if (N < 0 || simlev::wd_tariff_count(N, M) != nkeep) cabi::badcall("wd_tariff_compact: Zahl der Zeilen passt nicht");
        simlev::wd_tariff_compact(N, M, ny, nkeep, out);
    });
}

/* ---- seit 1.7.0: Lots fuer den Start der Entnahme und Zugang zum Tarifkern ----
 * simlev_c_wd_lots: nl (na), units/price/vp hintereinander, wv (na), sv, tol; held (na) immer, n == NULL: nur held,
 * sonst n, basis, vp_out, group (Platz fuer sum(nl) + 1) und *nout (simlev::wd_lots).
 * simlev_c_wd_tariff_check: par (npar), x (nx Werte bzw. bei mode 3 nx x 5 spaltenweise), mode 1 ESt, 2 Soli, 3
 * Jahresabschluss (out nx x 25), 4 x nach § 32a, 5 Grenzsteuersatz (out nx), 6 Beispielwerte (out nx x 4). */
SIMLEV_C_EXPORT int simlev_c_wd_lots(const int32_t* nl, int64_t na, const double* units, const double* price,
                                     const double* vp, const double* wv, double sv, double tol, unsigned char* held,
                                     double* n, double* basis, double* vp_out, int32_t* group, int64_t* nout) {
    return cabi::run([&] {
        if (na < 0 || na > CABI_LOTS_MAX ||
            simlev::wd_lots((int) na, nl, units, price, vp, wv, sv, tol, held, n, basis, vp_out, group, nout) != 0)
            cabi::badcall("wd_lots: Abmessungen passen nicht");
    });
}
