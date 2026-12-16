/* core/cabi_ent.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich ENT (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_ent_withdrawal.h"

static constexpr auto CABI_LOTS_MAX = 1000000000;
static constexpr auto CABI_INT_MAX = 2147483647;

/* ---- slk_ent_withdrawal.h ----
 * mats: R, INF, CAPE, BASE (Zeiger) mit dims[8] (nr, nc je Matrix). Ergebnis in out[11] (Felder in der
 * Reihenfolge wealth, spending, planned, terminal_real, terminal_nominal, taxes_real, depletion_period,
 * failed, wealth_end, taxes_end, tariff_years (25 x (ny + 1) Pfade)) mit den Laengen outlen[11]; odims[8]: ny, paths, wealth
 * (nr, nc), wealth_end (nr, nc), tariff_years (nr, nc). tariff_par/zve wie in R (leer = ohne Tarifweg). Zeilen
 * (dims[0], [2], [4], [6]) gehen als int64_t an die Host-Sicht, >= 0; vor der Umwandlung nach int (falsch: interner
 * Fehler): Spalten (dims[1], [3], [5], [7]) in [0, INT_MAX], ppy in [1, INT_MAX], rule in [1, 14]. */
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
        static const char* fn = "wd_simulate";
        static const char* dn[8] = {"dims[0]", "dims[1]", "dims[2]", "dims[3]",
                                    "dims[4]", "dims[5]", "dims[6]", "dims[7]"};
        for (int i = 0; i < 8; i++)
            if (i % 2 == 0)
                simlev::wd_bereich_(fn, dn[i], (double) dims[i], dims[i] >= 0, "[0, Inf)");
            else
                simlev::wd_bereich_(fn, dn[i], (double) dims[i], dims[i] >= 0 && dims[i] <= CABI_INT_MAX,
                                    "[0, 2147483647]");
        simlev::wd_bereich_(fn, "ppy", (double) ppy, ppy >= 1 && ppy <= CABI_INT_MAX, "[1, 2147483647]");
        simlev::wd_bereich_(fn, "rule", (double) rule, rule >= 1 && rule <= 14, "[1, 14]");
        auto r = simlev::wd_simulate(
            cabi::mat(mats[0], dims[0], (int) dims[1]), cabi::mat(mats[1], dims[2], (int) dims[3]),
            cabi::mat(mats[2], dims[4], (int) dims[5]), cabi::mat(mats[3], dims[6], (int) dims[7]),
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
 *   simlev_c_wd_tariff_count/_compact: M 25 x N -> nkeep bzw. out nkeep x 26 (count: -1 bei Fehler, Text wie bei
 *   den anderen Funktionen).
 * Laengen hinter dem Feld: n_sp, n_AR (ny np), n_H (np bzw. 0 bei NULL), n_out (5 Zeiger) mit cap_je_out (mindestens np
 * je Zeiger), cap_out (pwr: mindestens np; compact: mindestens nkeep 26), n_M (25 N); geprueft im Kern. */
static void wd_horizon(const int* H, int64_t ny, int64_t np, const char* fn) {
    if (!H) return;
    for (int64_t i = 0; i < np; i++)
        if (H[i] < 0 || H[i] > ny) cabi::badcall("%s: Horizont %d ausserhalb 0..%lld", fn, H[i], (long long) ny);
}

SIMLEV_C_EXPORT int simlev_c_wd_metrics(const double* sp, int64_t n_sp, int64_t ny, int64_t np, int64_t nfy,
                                        const int* H, int64_t n_H, double gamma, double start_value, double* const* out,
                                        int64_t n_out, int64_t cap_je_out) {
    return cabi::run([&] {
        if (ny < 0 || np < 0 || nfy < 0 || nfy > ny) cabi::badcall("wd_metrics: Abmessungen passen nicht");
        simlev::wd_len_("wd_metrics", "sp", n_sp, simlev::wd_prod_("wd_metrics", "sp", ny, np));
        simlev::wd_len_("wd_metrics", "H", n_H, H ? np : 0);
        simlev::wd_len_("wd_metrics", "out", n_out, 5);
        simlev::wd_cap_("wd_metrics", "out[k]", cap_je_out, np);
        wd_horizon(H, ny, np, "wd_metrics");
        std::vector<double> tmp(2 * (std::size_t) ny + 1);
        simlev::wd_metrics(ny, np, n_sp, sp, nfy, n_H, H, gamma, start_value, out[0], out[1], out[2], out[3], out[4],
                           (int64_t) tmp.size(), tmp.data());
    });
}

SIMLEV_C_EXPORT int simlev_c_wd_pwr(const double* AR, int64_t n_AR, int64_t ny, int64_t np, double legacy, const int* H,
                                    int64_t n_H, double* out, int64_t cap_out, int32_t* status, int64_t* path) {
    return cabi::run([&] {
        if (ny < 0 || np < 0) cabi::badcall("wd_pwr: Abmessungen passen nicht");
        /* ny np und 2 ny ohne Ueberlauf vor dem Anlegen des Arbeitsfelds */
        const int64_t nn = simlev::wd_prod_("wd_pwr", "AR", ny, np), n2 = simlev::wd_prod_("wd_pwr", "w", 2, ny);
        simlev::wd_len_("wd_pwr", "AR", n_AR, nn);
        simlev::wd_cap_("wd_pwr", "out", cap_out, np);
        wd_horizon(H, ny, np, "wd_pwr");
        std::vector<double> w((std::size_t) std::max(nn, n2) + 1);
        *status = simlev::wd_pwr(ny, np, n_AR, AR, legacy, n_H, H, out, path, (int64_t) w.size(), w.data());
    });
}

SIMLEV_C_EXPORT int64_t simlev_c_wd_tariff_count(const double* M, int64_t n_M, int64_t N) {
    int64_t m = -1;
    if (cabi::run([&] { m = N < 0 ? 0 : simlev::wd_tariff_count(N, n_M, M); }) != SIMLEV_C_OK) return -1;
    return m;
}

SIMLEV_C_EXPORT int simlev_c_wd_tariff_compact(const double* M, int64_t n_M, int64_t N, int64_t ny, int64_t nkeep,
                                               double* out, int64_t cap_out) {
    return cabi::run([&] {
        if (ny < 0) cabi::badcall("wd_tariff_compact: Abmessungen passen nicht");   // seit 1.6.5
        if (N >= 0)
            simlev::wd_len_("wd_tariff_compact", "M", n_M, simlev::wd_prod_("wd_tariff_compact", "M", simlev::TR_N, N));
        if (N < 0 || simlev::wd_tariff_count(N, n_M, M) != nkeep)
            cabi::badcall("wd_tariff_compact: Zahl der Zeilen passt nicht");
        simlev::wd_tariff_compact(N, n_M, M, ny, nkeep, cap_out, out);
    });
}

/* ---- seit 1.7.0: Lots fuer den Start der Entnahme und Zugang zum Tarifkern ----
 * simlev_c_wd_lots: nl (na), units/price/vp hintereinander, wv (na), sv, tol; held (na) immer, n == NULL: nur held,
 * sonst n, basis, vp_out, group (Platz fuer sum(nl) + 1) und *nout (simlev::wd_lots). Laengen hinter dem Feld: n_units,
 * n_price, n_vp (sum(nl)), n_wv (na), cap_n, cap_basis, cap_vp_out, cap_group (mindestens sum(nl) + 1 bzw. 0 bei
 * n == NULL); geprueft im Kern.
 * simlev_c_wd_tariff_check: par (npar), x (nx Werte bzw. bei mode 3 nx x 5 spaltenweise), mode 1 ESt, 2 Soli, 3
 * Jahresabschluss (out nx x 25), 4 x nach § 32a, 5 Grenzsteuersatz (out nx), 6 Beispielwerte (out nx x 4). */
SIMLEV_C_EXPORT int simlev_c_wd_lots(const int32_t* nl, int64_t na, const double* units, int64_t n_units,
                                     const double* price, int64_t n_price, const double* vp, int64_t n_vp,
                                     const double* wv, int64_t n_wv, double sv, double tol, unsigned char* held,
                                     double* n, int64_t cap_n, double* basis, int64_t cap_basis, double* vp_out,
                                     int64_t cap_vp_out, int32_t* group, int64_t cap_group, int64_t* nout) {
    return cabi::run([&] {
        if (na < 0 || na > CABI_LOTS_MAX ||
            simlev::wd_lots((int) na, nl, n_units, units, n_price, price, n_vp, vp, n_wv, wv, sv, tol, held, cap_n, n,
                            cap_basis, basis, cap_vp_out, vp_out, cap_group, group, nout) != 0)
            cabi::badcall("wd_lots: Abmessungen passen nicht");
    });
}
