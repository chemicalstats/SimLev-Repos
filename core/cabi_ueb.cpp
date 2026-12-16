/* core/cabi_ueb.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich UEB (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_por_research.h"

/* Groesster ganzzahliger Wert aus par[] bzw. info[] fuer Zahlen und Zaehler (2^53, darueber nicht mehr genau) */
static constexpr auto CABI_UEB_GANZ_MAX = 9007199254740992.0;

/* Walk-Forward, Fenster (seit 1.7.0; slk_por_research.h wf_windows): R n x N, day n, cols N, nb_ptr (nres + 1) und
 * nb_idx (Nachbarn als CSR) oder NULL, par 10 (train, test, step, anchored, metric, corr, nres, tol, regel, art); rows
 * NULL: nur zaehlen. info 5 (nw, n_flat, n_val, code, wo), info[0] beim Fuellen = Platz; rows nw x 3, sel nw, val nw x 8,
 * tl N (0/1). Unpassende Argumente: Code 5 (BADCALL). Laengen hinter dem Feld: n_R (n N), n_day (n), n_cols (N),
 * n_nb_ptr (nres + 1 bzw. 0), n_nb_idx (nb_ptr[nres] bzw. 0), n_par (10), cap_rows, cap_sel, cap_val (3, 1, 8 mal
 * Platz), n_info (5); geprueft im Kern. Vor der Umwandlung (falsch: interner Fehler): anchored (par[3]) 0/1, metric
 * (par[4]) 0..3, corr (par[5]) 0..2, nres (par[6]) 0..2^53, regel (par[8]) 0/1, art (par[9]) 0, Platz (info[0])
 * 0..2^53, je ganzzahlig. */
SIMLEV_C_EXPORT int simlev_c_wf_windows(const double* R, int64_t n_R, int64_t n, int64_t N, const double* day,
                                        int64_t n_day, const int32_t* cols, int64_t n_cols, const int64_t* nb_ptr,
                                        int64_t n_nb_ptr, const int32_t* nb_idx, int64_t n_nb_idx, const double* par,
                                        int64_t n_par, int32_t* rows, int64_t cap_rows, int32_t* sel, int64_t cap_sel,
                                        double* val, int64_t cap_val, int32_t* tl, double* info, int64_t n_info,
                                        sl_ctx* cx) {
    return cabi::run([&] {
        static const char* fn = "wf_windows";
        simlev::ueb_len_(fn, "par", n_par, 10);
        simlev::ueb_len_(fn, "info", n_info, 5);
        const int anchored = simlev::por_par_int_(fn, "par[3]", par[3], 0, 1);
        const int metric = simlev::por_par_int_(fn, "par[4]", par[4], 0, 3);
        const int corr = simlev::por_par_int_(fn, "par[5]", par[5], 0, 2);
        const int64_t nres = simlev::ueb_par_i64_(fn, "par[6]", par[6], 0, CABI_UEB_GANZ_MAX);
        const int regel = simlev::por_par_int_(fn, "par[8]", par[8], 0, 1);
        const int art = simlev::por_par_int_(fn, "par[9]", par[9], 0, 0);
        if (N < 1) cabi::badcall("wf_windows: Argumente passen nicht");
        std::vector<unsigned char> t((size_t) N);
        int64_t nw = rows ? simlev::ueb_par_i64_(fn, "info[0]", info[0], 0, CABI_UEB_GANZ_MAX) : 0, nf = 0, nv = 0,
                wo = 0;
        int code = 0;
        if (!simlev::wf_windows(n, N, n_R, R, n_day, day, par[0], par[1], par[2], anchored, metric, corr, nres, n_cols,
                                cols, n_nb_ptr, nb_ptr, n_nb_idx, nb_idx, par[7], regel, art, &nw, cap_rows, rows,
                                cap_sel, sel, cap_val, val, &nf, &nv, t.data(), &code, &wo, cx))
            cabi::badcall("wf_windows: Argumente passen nicht");
        if (rows) for (int64_t c = 0; c < N; ++c) tl[c] = t[(size_t) c];
        info[0] = (double) nw; info[1] = (double) nf; info[2] = (double) nv; info[3] = code; info[4] = (double) wo;
    });
}

/* Walk-Forward, Reihen und Zusammenfassung (seit 1.7.0; slk_por_research.h wf_series): R n x N, day n, nw Fenster
 * (rows nw x 3, sel nw, val nw x 8) -> trow (n Plaetze), series (n x 3 Plaetze, genutzt m x 3), out 11 (m, hind, cagr 3,
 * yrs, smry 5). Laengen hinter dem Feld: n_R (n N), n_day (n), n_rows (3 nw), n_sel (nw), n_val (8 nw), cap_series
 * (mindestens 3 n), cap_out (mindestens 11); geprueft im Kern. */
SIMLEV_C_EXPORT int simlev_c_wf_series(const double* R, int64_t n_R, int64_t n, int64_t N, const double* day,
                                       int64_t n_day, int64_t nw, const int32_t* rows, int64_t n_rows,
                                       const int32_t* sel, int64_t n_sel, const double* val, int64_t n_val,
                                       int32_t* trow, double* series, int64_t cap_series, double* out, int64_t cap_out,
                                       sl_ctx* cx) {
    return cabi::run([&] {
        int64_t m = 0;
        int32_t h = 0;
        simlev::ueb_cap_("wf_series", "out", cap_out, 11);
        if (!simlev::wf_series(n, N, n_R, R, n_day, day, nw, n_rows, rows, n_sel, sel, n_val, val, &m, trow, cap_series,
                               series, &h, cap_out - 2, out + 2, out + 5, cap_out - 6, out + 6, cx))
            cabi::badcall("wf_series: Argumente passen nicht");
        out[0] = (double) m; out[1] = h;
    });
}

/* sharpe_test bis vor die Ziehungen (seit 1.7.0; slk_por_research.h, sharpe_delta): ra, rb (T), day (nd), par 8
 * (ppy oder NaN, method, stud, kern, prew, block oder NaN, regel, ident) -> out 9, aux 4, info 4 (block, fertig, code,
 * flags); cx: Warnungen der Verteilungsbausteine. Unpassende Argumente: Code 5 (BADCALL). Laengen hinter dem Feld: n_rb
 * (T), n_par (8), cap_out (mindestens 9), cap_aux (mindestens 4), cap_info (mindestens 4); geprueft im Kern. Vor der
 * Umwandlung (falsch: interner Fehler): method (par[1]) 0/1, stud (par[2]) 0/1, kern (par[3]) 1/2, prew (par[4]) 0/1,
 * regel (par[6]) 0/1, ident (par[7]) 0/1, je ganzzahlig. */
SIMLEV_C_EXPORT int simlev_c_sharpe_delta(const double* ra, const double* rb, int64_t n_rb, int64_t T,
                                          const double* day, int64_t nd, const double* par, int64_t n_par, double* out,
                                          int64_t cap_out, double* aux, int64_t cap_aux, double* info, int64_t cap_info,
                                          sl_ctx* cx) {
    return cabi::run([&] {
        static const char* fn = "sharpe_delta";
        double blk = 0.0;
        int fertig = 0, code = 0, flags = 0;
        simlev::ueb_len_(fn, "par", n_par, 8);
        simlev::ueb_cap_(fn, "info", cap_info, 4);
        const int method = simlev::por_par_int_(fn, "par[1]", par[1], 0, 1);
        const int stud = simlev::por_par_int_(fn, "par[2]", par[2], 0, 1);
        const int kern = simlev::por_par_int_(fn, "par[3]", par[3], 1, 2);
        const int prew = simlev::por_par_int_(fn, "par[4]", par[4], 0, 1);
        const int regel = simlev::por_par_int_(fn, "par[6]", par[6], 0, 1);
        const int ident = simlev::por_par_int_(fn, "par[7]", par[7], 0, 1);
        if (!simlev::sharpe_delta(T, ra, n_rb, rb, nd, day, par[0], method, stud, kern, prew, par[5], regel, ident,
                                  cap_out, out, cap_aux, aux, &blk, &fertig, &code, &flags, cx))
            cabi::badcall("sharpe_delta: Argumente passen nicht");
        info[0] = blk; info[1] = fertig; info[2] = code; info[3] = flags;
    });
}

/* sharpe_test, Wiederholungen (seit 1.7.0; sharpe_boot): Zustand rs (wird fortgeschrieben; Julia rechnet auf einer
 * Kopie), ra, rb (T), par 8 (stud, block, B, regel, d0, se, z, ppy) -> out 10 (9 Werte, Zahl der Stichproben ohne
 * Schwankung). Laengen hinter dem Feld: n_rb (T), n_par (8), cap_out (mindestens 10); geprueft im Kern. Vor der
 * Umwandlung (falsch: interner Fehler): stud (par[0]) 0/1, B (par[2]) 0..2^53, regel (par[3]) 0/1, je ganzzahlig. */
SIMLEV_C_EXPORT int simlev_c_sharpe_boot(sl_rng* rs, const double* ra, const double* rb, int64_t n_rb, int64_t T,
                                         const double* par, int64_t n_par, double* out, int64_t cap_out, sl_ctx* cx) {
    return cabi::run([&] {
        static const char* fn = "sharpe_boot";
        int64_t nbad = 0;
        simlev::ueb_len_(fn, "par", n_par, 8);
        simlev::ueb_cap_(fn, "out", cap_out, 10);
        const int stud = simlev::por_par_int_(fn, "par[0]", par[0], 0, 1);
        const int64_t B = simlev::ueb_par_i64_(fn, "par[2]", par[2], 0, CABI_UEB_GANZ_MAX);
        const int regel = simlev::por_par_int_(fn, "par[3]", par[3], 0, 1);
        if (!simlev::sharpe_boot(T, ra, n_rb, rb, stud, par[1], B, n_par - 4, par + 4, regel, rs, cap_out, out, &nbad,
                                 cx))
            cabi::badcall("sharpe_boot: Argumente passen nicht");
        out[9] = (double) nbad;
    });
}

/* overfit_reality_check (seit 1.7.0; reality_check): Zustand rs, R (T x K spaltenweise), b (T), block (NaN = Standard),
 * B -> fbar (K), out 6 (p_rc, p_spa, p_spa_lower, p_spa_upper, best 1..K, block). Laengen hinter dem Feld: n_R (T K),
 * n_b (T), cap_out (mindestens 6); geprueft im Kern. */
SIMLEV_C_EXPORT int simlev_c_reality_check(sl_rng* rs, const double* R, int64_t n_R, int64_t T, int64_t K,
                                           const double* b, int64_t n_b, double block, int64_t B, double* fbar,
                                           double* out, int64_t cap_out, sl_ctx* cx) {
    return cabi::run([&] {
        int32_t best = 0;
        double blk = 0.0;
        simlev::ueb_cap_("reality_check", "out", cap_out, 6);
        if (!simlev::reality_check(T, K, n_R, R, n_b, b, block, B, rs, fbar, out, &best, &blk, cx))
            cabi::badcall("reality_check: Argumente passen nicht");
        out[4] = best; out[5] = blk;
    });
}

/* CSCV von overfit_pbo() (seit 1.5.0; slk_por_research.h, pbo_cscv): B 5 x S x N, T 5 x N, combos S/2 x C (1-basiert),
 * metric 0..3 -> lam, isb, oosb, oosm (je C). Laengen hinter dem Feld: n_B (5 S N), n_T (5 N), n_combos (S/2 C);
 * geprueft im Kern; S, N, C hoechstens INT_MAX vor der Umwandlung */
SIMLEV_C_EXPORT int simlev_c_pbo_cscv(const double* B, int64_t n_B, const double* T, int64_t n_T, const int32_t* combos,
                                      int64_t n_combos, int64_t C, double half, int64_t metric, int64_t S, int64_t N,
                                      double* lam, double* isb, double* oosb, double* oosm) {
    return cabi::run([&] {
        if (S < 2 || S % 2 || N < 1 || C < 0 || metric < 0 || metric > 3) cabi::badcall("pbo_cscv: Abmessungen passen nicht");
        simlev::ueb_bereich_("pbo_cscv", "S", (double) S, S <= INT_MAX, "[2, 2147483647]");
        simlev::ueb_bereich_("pbo_cscv", "N", (double) N, N <= INT_MAX, "[1, 2147483647]");
        simlev::ueb_bereich_("pbo_cscv", "C", (double) C, C <= INT_MAX, "[0, 2147483647]");
        simlev::ueb_len_("pbo_cscv", "combos", n_combos, simlev::ueb_prod_("pbo_cscv", "combos", S / 2, C));
        for (int64_t i = 0; i < C * (S / 2); i++)
            if (combos[i] < 1 || combos[i] > S) cabi::badcall("pbo_cscv: Block ausserhalb 1..%lld", (long long) S);
        simlev::pbo_cscv((int) S, (int) N, (int) C, n_B, B, n_T, T, n_combos, combos, half, (int) metric, lam, isb,
                         oosb, oosm);
    });
}
