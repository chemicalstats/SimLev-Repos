/* core/cabi_ueb.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich UEB (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_por_research.h"

/* Walk-Forward, Fenster (seit 1.7.0; slk_por_research.h wf_windows): R n x N, day n, cols N, nb_ptr (nres + 1) und
 * nb_idx (Nachbarn als CSR) oder NULL, par 10 (train, test, step, anchored, metric, corr, nres, tol, regel, art); rows
 * NULL: nur zaehlen. info 5 (nw, n_flat, n_val, code, wo), info[0] beim Fuellen = Platz; rows nw x 3, sel nw, val nw x 8,
 * tl N (0/1). Unpassende Argumente: Code 5 (BADCALL). */
SIMLEV_C_EXPORT int simlev_c_wf_windows(const double* R, int64_t n, int64_t N, const double* day, const int32_t* cols,
                                        const int64_t* nb_ptr, const int32_t* nb_idx, const double* par, int32_t* rows,
                                        int32_t* sel, double* val, int32_t* tl, double* info, sl_ctx* cx) {
    return cabi::run([&] {
        if (N < 1) cabi::badcall("wf_windows: Argumente passen nicht");
        std::vector<unsigned char> t((size_t) N);
        int64_t nw = rows ? (int64_t) info[0] : 0, nf = 0, nv = 0, wo = 0;
        int code = 0;
        if (!simlev::wf_windows(n, N, R, day, par[0], par[1], par[2], (int) par[3], (int) par[4], (int) par[5], (int64_t) par[6],
                                cols, nb_ptr, nb_idx, par[7], (int) par[8], (int) par[9], &nw, rows, sel, val, &nf, &nv,
                                t.data(), &code, &wo, cx))
            cabi::badcall("wf_windows: Argumente passen nicht");
        if (rows) for (int64_t c = 0; c < N; ++c) tl[c] = t[(size_t) c];
        info[0] = (double) nw; info[1] = (double) nf; info[2] = (double) nv; info[3] = code; info[4] = (double) wo;
    });
}

/* Walk-Forward, Reihen und Zusammenfassung (seit 1.7.0; slk_por_research.h wf_series): R n x N, day n, nw Fenster
 * (rows nw x 3, sel nw, val nw x 8) -> trow (n Plaetze), series (n x 3 Plaetze, genutzt m x 3), out 11 (m, hind, cagr 3,
 * yrs, smry 5). */
SIMLEV_C_EXPORT int simlev_c_wf_series(const double* R, int64_t n, int64_t N, const double* day, int64_t nw,
                                       const int32_t* rows, const int32_t* sel, const double* val, int32_t* trow,
                                       double* series, double* out, sl_ctx* cx) {
    return cabi::run([&] {
        int64_t m = 0;
        int32_t h = 0;
        if (!simlev::wf_series(n, N, R, day, nw, rows, sel, val, &m, trow, series, &h, out + 2, out + 5, out + 6, cx))
            cabi::badcall("wf_series: Argumente passen nicht");
        out[0] = (double) m; out[1] = h;
    });
}

/* sharpe_test bis vor die Ziehungen (seit 1.7.0; slk_por_research.h, sharpe_delta): ra, rb (T), day (nd), par 8
 * (ppy oder NaN, method, stud, kern, prew, block oder NaN, regel, ident) -> out 9, aux 4, info 4 (block, fertig, code,
 * flags); cx: Warnungen der Verteilungsbausteine. Unpassende Argumente: Code 5 (BADCALL). */
SIMLEV_C_EXPORT int simlev_c_sharpe_delta(const double* ra, const double* rb, int64_t T, const double* day, int64_t nd,
                                          const double* par, double* out, double* aux, double* info, sl_ctx* cx) {
    return cabi::run([&] {
        double blk = 0.0;
        int fertig = 0, code = 0, flags = 0;
        if (!simlev::sharpe_delta(T, ra, rb, nd, day, par[0], (int) par[1], (int) par[2], (int) par[3], (int) par[4], par[5],
                                  (int) par[6], (int) par[7], out, aux, &blk, &fertig, &code, &flags, cx))
            cabi::badcall("sharpe_delta: Argumente passen nicht");
        info[0] = blk; info[1] = fertig; info[2] = code; info[3] = flags;
    });
}

/* sharpe_test, Wiederholungen (seit 1.7.0; sharpe_boot): Zustand rs (wird fortgeschrieben; Julia rechnet auf einer
 * Kopie), ra, rb (T), par 8 (stud, block, B, regel, d0, se, z, ppy) -> out 10 (9 Werte, Zahl der Stichproben ohne
 * Schwankung). */
SIMLEV_C_EXPORT int simlev_c_sharpe_boot(sl_rng* rs, const double* ra, const double* rb, int64_t T, const double* par,
                                         double* out, sl_ctx* cx) {
    return cabi::run([&] {
        int64_t nbad = 0;
        if (!(par[2] >= 0) || !simlev::sharpe_boot(T, ra, rb, (int) par[0], par[1], (int64_t) par[2], par + 4, (int) par[3],
                                                     rs, out, &nbad, cx))
            cabi::badcall("sharpe_boot: Argumente passen nicht");
        out[9] = (double) nbad;
    });
}

/* overfit_reality_check (seit 1.7.0; reality_check): Zustand rs, R (T x K spaltenweise), b (T), block (NaN = Standard),
 * B -> fbar (K), out 6 (p_rc, p_spa, p_spa_lower, p_spa_upper, best 1..K, block). */
SIMLEV_C_EXPORT int simlev_c_reality_check(sl_rng* rs, const double* R, int64_t T, int64_t K, const double* b,
                                           double block, int64_t B, double* fbar, double* out, sl_ctx* cx) {
    return cabi::run([&] {
        int32_t best = 0;
        double blk = 0.0;
        if (!simlev::reality_check(T, K, R, b, block, B, rs, fbar, out, &best, &blk, cx))
            cabi::badcall("reality_check: Argumente passen nicht");
        out[4] = best; out[5] = blk;
    });
}

/* CSCV von overfit_pbo() (seit 1.5.0; slk_por_research.h, pbo_cscv): B 5 x S x N, T 5 x N, combos S/2 x C (1-basiert),
 * metric 0..3 -> lam, isb, oosb, oosm (je C) */
SIMLEV_C_EXPORT int simlev_c_pbo_cscv(const double* B, const double* T, const int32_t* combos, int64_t C, double half,
                                      int64_t metric, int64_t S, int64_t N, double* lam, double* isb, double* oosb,
                                      double* oosm) {
    return cabi::run([&] {
        if (S < 2 || S % 2 || N < 1 || C < 0 || metric < 0 || metric > 3) cabi::badcall("pbo_cscv: Abmessungen passen nicht");
        for (int64_t i = 0; i < C * (S / 2); i++)
            if (combos[i] < 1 || combos[i] > S) cabi::badcall("pbo_cscv: Block ausserhalb 1..%lld", (long long) S);
        simlev::pbo_cscv((int) S, (int) N, (int) C, B, T, combos, half, (int) metric, lam, isb, oosb, oosm);
    });
}
