/*
 * src/init.cpp -- Registrierung der .Call-Routinen von SimLev (bis 1.5.2 init.c)
 *
 * Seit 0.5.0 ohne Rcpp: Die C++-Kerne haben extern "C"-Huellen (am Ende der
 * jeweiligen .cpp-Datei, Rahmen in simlev_capi.h). Die C-Uebernahmen (vendor_*.c), der
 * MS-GARCH-Filter (ms_garch.c), der DCC-Filter (dependence_core.cpp) und die
 * frueheren Bootstrap-Kerne (bootstrap_core.cpp) sind seit 1.0.0 entfallen;
 * ihre Aufgaben rechnet die C-Bibliothek slc. Registriert sind nur .Call-Routinen
 * unter Namen ohne Praefix; NAMESPACE laedt sie mit
 * useDynLib(SimLev, .registration = TRUE, .fixes = "C_"), in R heissen sie
 * daher C_<name> (z. B. C_sim_engine_run, gerufen von simulation() in R/simulation.R).
 * Dynamische Symbolsuche ist abgeschaltet. Registriert sind auch die Huellen der C-Bibliothek slc
 * (slc_r.cpp; Kerne slc*.cpp als Kopien aus core/, core/sync.py).
 *
 * Auslass der Fehlwerte (Kernvertrag Regel 6): jede Routine ist ueber AUS(...) registriert. Nach dem Aufruf setzt
 * sl_na_auslass (core/slc_ctx.cpp) in einem Durchgang jedes fehlende double des Ergebnisses (Zahlenvektoren, auch in
 * Listen) auf das eine Bitmuster, das R als NA zeigt. Ergebnisteile, die R schon anderswo referenziert (etwa ein
 * zurueckgegebenes Argument), werden nicht veraendert, sondern bei Bedarf kopiert. Attribute bleiben unberuehrt.
 */
#include <R.h>
#include <Rinternals.h>
#include <R_ext/Rdynload.h>

#include "slc.h"

/* Auslass: Zahlenvektoren von x (rekursiv in Listen) auf das Bitmuster fehlender Werte setzen; frei: x darf
 * veraendert werden. Ergebnis: x oder eine Kopie mit gesetztem Muster. */
static SEXP na_auslass(SEXP x, int frei)
{
    if (TYPEOF(x) == REALSXP) {
        const R_xlen_t n = XLENGTH(x);
        if (n == 0) return x;
        if (frei) {
            sl_na_auslass(REAL(x), (int64_t) n);
            return x;
        }
        if (!sl_na_auslass_noetig(REAL(x), (int64_t) n)) return x;
        PROTECT(x);
        SEXP y = PROTECT(Rf_duplicate(x));
        sl_na_auslass(REAL(y), (int64_t) n);
        UNPROTECT(2);
        return y;
    }
    if (TYPEOF(x) != VECSXP) return x;
    const R_xlen_t n = XLENGTH(x);
    PROTECT_INDEX ix;
    PROTECT_WITH_INDEX(x, &ix);
    for (R_xlen_t i = 0; i < n; i++) {
        SEXP e = VECTOR_ELT(x, i);
        SEXP ne = PROTECT(na_auslass(e, frei && !MAYBE_SHARED(e)));
        if (ne != e) {
            if (!frei) {
                REPROTECT(x = Rf_shallow_duplicate(x), ix);
                frei = 1;
            }
            SET_VECTOR_ELT(x, i, ne);
        }
        UNPROTECT(1);
    }
    UNPROTECT(1);
    return x;
}

template <class F, F f> struct auslass_t;
template <class... A, SEXP (*f)(A...)> struct auslass_t<SEXP (*)(A...), f> {
    static SEXP call(A... a)
    {
        SEXP r = f(a...);
        return na_auslass(r, !MAYBE_REFERENCED(r));
    }
};
#define AUS(fn) (DL_FUNC) &auslass_t<decltype(&fn), &fn>::call

/* alle Routinen und R_init_SimLev mit C-Bindung (R sucht R_init_SimLev ueber dlsym) */
extern "C" {

/* research_core.cpp */
extern SEXP C_proj_box_simplex(SEXP, SEXP, SEXP);
extern SEXP C_qp_box_simplex(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_min_cvar_core(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_min_cdar_core(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_quantile_reg_core(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_hmm_em_core(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_goal_dp(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_goal_forward(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_wrapper_nav_core(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_pbo_cscv(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_roll_mean_core(SEXP, SEXP);
extern SEXP C_kendall_tau_core(SEXP, SEXP);
extern SEXP C_roll_cov_core(SEXP, SEXP, SEXP);
extern SEXP C_roll_max_core(SEXP, SEXP, SEXP);
extern SEXP C_research_vec(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sharpe_delta(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sharpe_boot(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_reality_check(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_tail_reg_boot(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_tail_covar_boot(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_opt_weights(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_frontier(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_wf_windows(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_wf_series(SEXP, SEXP, SEXP, SEXP, SEXP);
/* indicator_core.cpp (Indikatorbibliothek, seit 1.6.6) */
extern SEXP C_ind_mask(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ind_mask_gemeinsam(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ind_run(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sig_cond(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ind_rotvol(SEXP, SEXP, SEXP);
/* slc_r.cpp (C-Bibliothek slc) */
extern SEXP C_sl_version(void);
extern SEXP C_sl_rng_seed(SEXP);
extern SEXP C_sl_rng_seed_entropy(SEXP, SEXP, SEXP);
extern SEXP C_sl_rng_streams(SEXP, SEXP);
extern SEXP C_sl_rng_seed31(SEXP);
extern SEXP C_sl_rng_hex(SEXP);
extern SEXP C_sl_rng_u64(SEXP, SEXP);
extern SEXP C_sl_runif(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_rnorm(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_rgamma(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_rexp(SEXP, SEXP, SEXP);
extern SEXP C_sl_rgeom(SEXP, SEXP, SEXP);
extern SEXP C_sl_rchisq(SEXP, SEXP, SEXP);
extern SEXP C_sl_sample(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_pooled_draw(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_pnorm(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_qnorm(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_dnorm(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_erfc(SEXP);
extern SEXP C_sl_lgamma(SEXP);
extern SEXP C_sl_plogis(SEXP);
extern SEXP C_sl_qlogis(SEXP);
extern SEXP C_sl_pbeta(SEXP, SEXP, SEXP, SEXP);
/* slc_r_linalg.cpp (lineare Algebra, Matrixprodukt, kleinste Quadrate, Stineman, Spline, Kerndichte) */
extern SEXP C_sl_chol(SEXP);
extern SEXP C_sl_chol_band(SEXP, SEXP);
extern SEXP C_sl_trisolve(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_solve_spd(SEXP, SEXP);
extern SEXP C_sl_logdet_spd(SEXP);
extern SEXP C_sl_eigen_sym(SEXP, SEXP);
extern SEXP C_sl_matmul(SEXP, SEXP);
extern SEXP C_sl_crossprod(SEXP, SEXP);
extern SEXP C_sl_tcrossprod(SEXP, SEXP);
extern SEXP C_sl_lsfit(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_logit_irls(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_stineman(SEXP, SEXP, SEXP);
extern SEXP C_sl_stineman_slopes(SEXP, SEXP, SEXP);
extern SEXP C_sl_stineman_eval(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_smspline_fit(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_smspline_predict(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_kde(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_kde_bw(SEXP);
/* engine_core.cpp (Tagesengine) */
extern SEXP C_sim_engine_run(SEXP);
extern SEXP C_sim_dates_flags(SEXP);
extern SEXP C_sim_evaluate(SEXP);
extern SEXP C_sim_run_prepared(SEXP, SEXP);
extern SEXP C_sim_xirr(SEXP, SEXP, SEXP, SEXP);
/* withdrawal_core.cpp */
extern SEXP C_wd_simulate(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_wd_tariff_check(SEXP, SEXP, SEXP);
extern SEXP C_wd_lots(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_wd_metrics(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_wd_pwr(SEXP, SEXP, SEXP);
extern SEXP C_wd_annual_prod(SEXP, SEXP);
extern SEXP C_wd_tariff_compact(SEXP, SEXP);
/* slc_r_opt.cpp (Optimierer der C-Bibliothek slc) */
extern SEXP C_sl_opt_init(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_opt_next(SEXP, SEXP);
extern SEXP C_sl_opt_result(SEXP);
extern SEXP C_sl_opt_testfn(SEXP, SEXP, SEXP);
extern SEXP C_sl_opt_minimize_test(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_numgrad_test(SEXP, SEXP, SEXP, SEXP);
/* slc_r_stats.cpp (Statistikwege cov/cor/var, approx, filter, dist, hclust, optimize; seit 1.6.4) */
extern SEXP C_sl_r_corcov(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_r_approx(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_r_cfilter(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_r_rfilter(SEXP, SEXP, SEXP);
extern SEXP C_sl_r_dist(SEXP, SEXP, SEXP);
extern SEXP C_sl_r_hclust(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_fmin(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
/* slc_r_models.cpp (Modelle der C-Bibliothek slc: GARCH/GJR, GPD, DCC, MS-GARCH und HMM, Bootstrap-Kerne) */
extern SEXP C_sl_garch11_filter(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_garch11_nll(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_garch11_fit(SEXP, SEXP);
extern SEXP C_sl_garch11_grad(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_garch11_estimate(SEXP, SEXP);
extern SEXP C_sl_gpd_nll(SEXP, SEXP, SEXP);
extern SEXP C_sl_gpd_pwm(SEXP);
extern SEXP C_sl_gpd_fit(SEXP);
extern SEXP C_sl_dcc_filter(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_dcc_fit(SEXP, SEXP);
extern SEXP C_sl_backcast_obj(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_fit(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
/* Rueckrechnung im Kern (seit 1.6.7, slc_r_models.cpp) */
extern SEXP C_sl_backcast_err(SEXP, SEXP);
extern SEXP C_sl_backcast_loss(SEXP, SEXP);
extern SEXP C_sl_backcast_grid(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_fit1(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_metric_table(SEXP);
extern SEXP C_sl_backcast_diag(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_prep(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_mr(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_lag(SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_window(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_regpairs(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_fitset(SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_k0(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_chain(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_resid(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ms_garch_filter(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ms_garch_nll(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ms_garch_grad(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ms_garch_starts(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ms_garch_fitstarts(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ms_garch_estimate(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_hmm_em_univ(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_hmm_viterbi(SEXP, SEXP, SEXP);
extern SEXP C_sl_boot_idx_iid(SEXP, SEXP, SEXP);
extern SEXP C_sl_boot_idx_block(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_boot_idx_stationary(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_boot_idx_regime(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_boot_idx_tails(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_boot_wild(SEXP, SEXP, SEXP);
extern SEXP C_sl_boot_reset(SEXP, SEXP, SEXP);
extern SEXP C_sl_boot_evt(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_boot_garch(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_boot_ms_garch(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_rolling_vol(SEXP, SEXP);
extern SEXP C_sl_rolling_vol_days(SEXP, SEXP, SEXP);
extern SEXP C_sl_msgarch_stat(SEXP);
extern SEXP C_sl_r_colsums_idx(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_assign_regimes(SEXP, SEXP);
extern SEXP C_sl_estimate_trans_mat(SEXP, SEXP, SEXP);

/* prep_r.cpp (seit 1.6.0: Kerne fuer Wirtsfunktionen, core/slc_prep.h) */
extern SEXP C_sl_cal_fill(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_mom_score(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_boot_path(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_pt_mt(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_qt_mt(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_nprocs(void);
extern SEXP C_sl_mem_avail(void);
extern SEXP C_sl_mem_self(void);
extern SEXP C_sl_par_probe(SEXP, SEXP);
extern SEXP C_sl_load_running(void);
extern SEXP C_sl_child_guard(SEXP);
extern SEXP C_sl_par_plan(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
/* cop_r.cpp (seit 1.6.6) */
extern SEXP C_sl_cop_eval(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_loglik(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_tau(SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_tau_par(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_tail(SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_fit(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_select(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_indep_test(SEXP, SEXP);
/* cop_r.cpp: Vine-Copulas (seit 1.6.6) */
extern SEXP C_sl_vine_fit(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_vine_order(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_vine_sim(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
/* kal_r.cpp (seit 1.6.7) */
extern SEXP C_sl_kal_key(SEXP, SEXP);
extern SEXP C_sl_kal_ym(SEXP);
extern SEXP C_sl_kal_period_last(SEXP, SEXP);
extern SEXP C_sl_kal_add_months(SEXP, SEXP);
extern SEXP C_sl_kal_anniv_ends(SEXP, SEXP);
extern SEXP C_sl_kal_asof(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_hold(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_match(SEXP, SEXP);
extern SEXP C_sl_kal_spalte(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_ppy(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_fenster(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_termin(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_raster(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_pfadtage(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_kalender(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_align_col(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_macro(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_splice(SEXP, SEXP);
extern SEXP C_sl_kal_umrechnen(SEXP, SEXP, SEXP, SEXP);
/* sig_r.cpp (seit 1.6.7) */
extern SEXP C_sl_sig_run(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_sig_signal(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_sig_state(SEXP, SEXP, SEXP);
extern SEXP C_sl_sig_combine(SEXP, SEXP, SEXP);
/* pf_r.cpp (seit 1.6.7) */
extern SEXP C_sl_pf_cov(SEXP, SEXP, SEXP);
extern SEXP C_sl_pf_risk_parity(SEXP, SEXP);
extern SEXP C_sl_pf_hrp(SEXP);
extern SEXP C_sl_pf_cpcv_masks(SEXP, SEXP, SEXP, SEXP);
/* bst_r.cpp (seit 1.6.7) */
extern SEXP C_sl_bst_ess_alloc(SEXP, SEXP, SEXP);
extern SEXP C_sl_bst_fit_tail(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_bst_tail_info(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_bst_regime_info(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_bst_ms_info(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_bst_richtung(SEXP, SEXP);
/* chk_r.cpp (seit 1.6.7) */
extern SEXP C_sl_trig_run(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_series_dates(SEXP, SEXP);
extern SEXP C_sl_series_scan(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
/* wd_r.cpp (seit 1.6.7) */
extern SEXP C_sl_wd_draw_horizon(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_wd_monthly(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_wd_cohorts(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_wd_path_periods(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_wd_infl_const(SEXP, SEXP);
/* ana_r.cpp (seit 1.6.7) */
extern SEXP C_sl_ana_forward(SEXP, SEXP, SEXP);
extern SEXP C_sl_ana_bins(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ana_group_mean(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ana_polyfit(SEXP, SEXP, SEXP);
extern SEXP C_sl_ana_period_returns(SEXP, SEXP);
/* ps_r.cpp (seit 1.6.7) */
extern SEXP C_sl_ps_levels(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ps_map(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ps_lhs(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ps_nb_grid(SEXP, SEXP, SEXP);
extern SEXP C_sl_ps_nb_knn(SEXP, SEXP);
/* da_r.cpp (seit 1.6.7) */
extern SEXP C_sl_da_rf(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_da_periods(SEXP, SEXP, SEXP);
extern SEXP C_sl_da_drawdowns(SEXP, SEXP);
extern SEXP C_sl_da_metrics(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_da_rolling(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_da_benchmark(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_da_cor(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_da_reihe(SEXP, SEXP);
/* dep_r.cpp (seit 1.6.7) */
extern SEXP C_sl_dep_tail(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_dep_regime_breaks(SEXP, SEXP);
extern SEXP C_sl_dep_regime_cor(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_dep_cond_stats(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_dep_boot(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_dep_basis(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_dep_pair_stats(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_dep_path_pick(SEXP, SEXP, SEXP);
extern SEXP C_sl_dep_paths_sum(SEXP, SEXP);
extern SEXP C_sl_dep_dcc(SEXP, SEXP);
extern SEXP C_sl_scen_crisis(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_scen_cop_fit(SEXP, SEXP, SEXP);
extern SEXP C_sl_scen_cop_draw(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_scen_cop_margins(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_scen_ep_prep(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_scen_ep_solve(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_scen_wstats(SEXP, SEXP, SEXP, SEXP);
/* ret_r.cpp (seit 1.6.7) */
extern SEXP C_sl_ret_dep(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_paar(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_opt(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_roll_lo(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_period_gross(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_portfolio(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_target(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_pooled(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_shift(SEXP, SEXP, SEXP, SEXP, SEXP);
/* idx_r.cpp (seit 1.6.7) */
extern SEXP C_sl_idx_bond(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_idx_money_market(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_idx_hedged(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_idx_total_return(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_idx_leverage(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);

/* tac_r.cpp (seit 1.6.7) */
extern SEXP C_sl_tac_weights(SEXP);
extern SEXP C_sl_tac_regime(SEXP, SEXP);
extern SEXP C_sl_tac_rotation(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_tac_risk_vol(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_tac_exposure_tv(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_tac_exposure_cv(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_tac_risk_weights(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_tac_blend(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_tac_glide(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_tac_lag(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);

static const R_CallMethodDef CallEntries[] = {
    /* research_core.cpp */
    {"proj_box_simplex", AUS(C_proj_box_simplex), 3},
    {"qp_box_simplex", AUS(C_qp_box_simplex), 8},
    {"min_cvar_core", AUS(C_min_cvar_core), 8},
    {"min_cdar_core", AUS(C_min_cdar_core), 5},
    {"quantile_reg_core", AUS(C_quantile_reg_core), 7},
    {"hmm_em_core", AUS(C_hmm_em_core), 8},
    {"goal_dp", AUS(C_goal_dp), 8},
    {"goal_forward", AUS(C_goal_forward), 6},
    {"pbo_cscv", AUS(C_pbo_cscv), 7},
    {"wrapper_nav_core", AUS(C_wrapper_nav_core), 7},
    {"roll_mean_core", AUS(C_roll_mean_core), 2},
    {"kendall_tau_core", AUS(C_kendall_tau_core), 2},
    {"roll_cov_core", AUS(C_roll_cov_core), 3},
    {"roll_max_core", AUS(C_roll_max_core), 3},
    {"research_vec", AUS(C_research_vec), 4},
    {"sharpe_delta", AUS(C_sharpe_delta), 4},
    {"sharpe_boot", AUS(C_sharpe_boot), 4},
    {"reality_check", AUS(C_reality_check), 4},
    {"tail_reg_boot", AUS(C_tail_reg_boot), 6},
    {"tail_covar_boot", AUS(C_tail_covar_boot), 5},
    {"opt_weights", AUS(C_opt_weights), 7},
    {"frontier", AUS(C_frontier), 5},
    {"wf_windows", AUS(C_wf_windows), 6},
    {"wf_series", AUS(C_wf_series), 5},
    {"ind_mask", AUS(C_ind_mask), 5},
    {"ind_mask_gemeinsam", AUS(C_ind_mask_gemeinsam), 6},
    {"ind_run", AUS(C_ind_run), 7},
    {"sig_cond", AUS(C_sig_cond), 8},
    {"ind_rotvol", AUS(C_ind_rotvol), 3},
    /* slc_r.cpp (C-Bibliothek slc) */
    {"sl_version", AUS(C_sl_version), 0},
    {"sl_rng_seed", AUS(C_sl_rng_seed), 1},
    {"sl_rng_seed_entropy", AUS(C_sl_rng_seed_entropy), 3},
    {"sl_rng_streams", AUS(C_sl_rng_streams), 2},
    {"sl_rng_seed31", AUS(C_sl_rng_seed31), 1},
    {"sl_rng_hex", AUS(C_sl_rng_hex), 1},
    {"sl_rng_u64", AUS(C_sl_rng_u64), 2},
    {"sl_runif", AUS(C_sl_runif), 4},
    {"sl_rnorm", AUS(C_sl_rnorm), 4},
    {"sl_rgamma", AUS(C_sl_rgamma), 4},
    {"sl_rexp", AUS(C_sl_rexp), 3},
    {"sl_rgeom", AUS(C_sl_rgeom), 3},
    {"sl_rchisq", AUS(C_sl_rchisq), 3},
    {"sl_sample", AUS(C_sl_sample), 5},
    {"sl_pooled_draw", AUS(C_sl_pooled_draw), 6},
    {"sl_pnorm", AUS(C_sl_pnorm), 4},
    {"sl_qnorm", AUS(C_sl_qnorm), 4},
    {"sl_dnorm", AUS(C_sl_dnorm), 4},
    {"sl_erfc", AUS(C_sl_erfc), 1},
    {"sl_lgamma", AUS(C_sl_lgamma), 1},
    {"sl_plogis", AUS(C_sl_plogis), 1},
    {"sl_qlogis", AUS(C_sl_qlogis), 1},
    {"sl_pbeta", AUS(C_sl_pbeta), 4},
    /* slc_r_linalg.cpp */
    {"sl_chol", AUS(C_sl_chol), 1},
    {"sl_chol_band", AUS(C_sl_chol_band), 2},
    {"sl_trisolve", AUS(C_sl_trisolve), 4},
    {"sl_solve_spd", AUS(C_sl_solve_spd), 2},
    {"sl_logdet_spd", AUS(C_sl_logdet_spd), 1},
    {"sl_eigen_sym", AUS(C_sl_eigen_sym), 2},
    {"sl_matmul", AUS(C_sl_matmul), 2},
    {"sl_crossprod", AUS(C_sl_crossprod), 2},
    {"sl_tcrossprod", AUS(C_sl_tcrossprod), 2},
    {"sl_lsfit", AUS(C_sl_lsfit), 5},
    {"sl_logit_irls", AUS(C_sl_logit_irls), 4},
    {"sl_stineman", AUS(C_sl_stineman), 3},
    {"sl_stineman_slopes", AUS(C_sl_stineman_slopes), 3},
    {"sl_stineman_eval", AUS(C_sl_stineman_eval), 4},
    {"sl_smspline_fit", AUS(C_sl_smspline_fit), 4},
    {"sl_smspline_predict", AUS(C_sl_smspline_predict), 4},
    {"sl_kde", AUS(C_sl_kde), 6},
    {"sl_kde_bw", AUS(C_sl_kde_bw), 1},

    /* slc_r_opt.cpp */
    {"sl_opt_init", AUS(C_sl_opt_init), 7},
    {"sl_opt_next", AUS(C_sl_opt_next), 2},
    {"sl_opt_result", AUS(C_sl_opt_result), 1},
    {"sl_opt_testfn", AUS(C_sl_opt_testfn), 3},
    {"sl_opt_minimize_test", AUS(C_sl_opt_minimize_test), 8},
    {"sl_numgrad_test", AUS(C_sl_numgrad_test), 4},
    /* slc_r_stats.cpp */
    {"sl_r_corcov", AUS(C_sl_r_corcov), 5},
    {"sl_r_approx", AUS(C_sl_r_approx), 8},
    {"sl_r_cfilter", AUS(C_sl_r_cfilter), 4},
    {"sl_r_rfilter", AUS(C_sl_r_rfilter), 3},
    {"sl_r_dist", AUS(C_sl_r_dist), 3},
    {"sl_r_hclust", AUS(C_sl_r_hclust), 4},
    {"sl_fmin", AUS(C_sl_fmin), 7},
    /* slc_r_models.cpp */
    {"sl_garch11_filter", AUS(C_sl_garch11_filter), 6},
    {"sl_garch11_nll", AUS(C_sl_garch11_nll), 4},
    {"sl_garch11_fit", AUS(C_sl_garch11_fit), 2},
    {"sl_garch11_grad", AUS(C_sl_garch11_grad), 4},
    {"sl_garch11_estimate", AUS(C_sl_garch11_estimate), 2},
    {"sl_gpd_nll", AUS(C_sl_gpd_nll), 3},
    {"sl_gpd_pwm", AUS(C_sl_gpd_pwm), 1},
    {"sl_gpd_fit", AUS(C_sl_gpd_fit), 1},
    {"sl_dcc_filter", AUS(C_sl_dcc_filter), 5},
    {"sl_dcc_fit", AUS(C_sl_dcc_fit), 2},
    {"sl_backcast_obj", AUS(C_sl_backcast_obj), 4},
    {"sl_backcast_fit", AUS(C_sl_backcast_fit), 6},
    {"sl_backcast_err", AUS(C_sl_backcast_err), 2},
    {"sl_backcast_loss", AUS(C_sl_backcast_loss), 2},
    {"sl_backcast_grid", AUS(C_sl_backcast_grid), 5},
    {"sl_backcast_fit1", AUS(C_sl_backcast_fit1), 6},
    {"sl_backcast_metric_table", AUS(C_sl_backcast_metric_table), 1},
    {"sl_backcast_diag", AUS(C_sl_backcast_diag), 4},
    {"sl_backcast_prep", AUS(C_sl_backcast_prep), 9},
    {"sl_backcast_mr", AUS(C_sl_backcast_mr), 9},
    {"sl_backcast_lag", AUS(C_sl_backcast_lag), 3},
    {"sl_backcast_window", AUS(C_sl_backcast_window), 7},
    {"sl_backcast_regpairs", AUS(C_sl_backcast_regpairs), 5},
    {"sl_backcast_fitset", AUS(C_sl_backcast_fitset), 3},
    {"sl_backcast_k0", AUS(C_sl_backcast_k0), 4},
    {"sl_backcast_chain", AUS(C_sl_backcast_chain), 8},
    {"sl_backcast_resid", AUS(C_sl_backcast_resid), 6},
    {"sl_ms_garch_filter", AUS(C_sl_ms_garch_filter), 8},
    {"sl_ms_garch_nll", AUS(C_sl_ms_garch_nll), 5},
    {"sl_ms_garch_grad", AUS(C_sl_ms_garch_grad), 5},
    {"sl_ms_garch_starts", AUS(C_sl_ms_garch_starts), 5},
    {"sl_ms_garch_fitstarts", AUS(C_sl_ms_garch_fitstarts), 5},
    {"sl_ms_garch_estimate", AUS(C_sl_ms_garch_estimate), 4},
    {"sl_hmm_em_univ", AUS(C_sl_hmm_em_univ), 5},
    {"sl_hmm_viterbi", AUS(C_sl_hmm_viterbi), 3},
    {"sl_boot_idx_iid", AUS(C_sl_boot_idx_iid), 3},
    {"sl_boot_idx_block", AUS(C_sl_boot_idx_block), 5},
    {"sl_boot_idx_stationary", AUS(C_sl_boot_idx_stationary), 4},
    {"sl_boot_idx_regime", AUS(C_sl_boot_idx_regime), 4},
    {"sl_boot_idx_tails", AUS(C_sl_boot_idx_tails), 7},
    {"sl_boot_wild", AUS(C_sl_boot_wild), 3},
    {"sl_boot_reset", AUS(C_sl_boot_reset), 3},
    {"sl_boot_evt", AUS(C_sl_boot_evt), 10},
    {"sl_boot_garch", AUS(C_sl_boot_garch), 8},
    {"sl_boot_ms_garch", AUS(C_sl_boot_ms_garch), 9},
    {"sl_rolling_vol", AUS(C_sl_rolling_vol), 2},
    {"sl_rolling_vol_days", AUS(C_sl_rolling_vol_days), 3},
    {"sl_msgarch_stat", AUS(C_sl_msgarch_stat), 1},
    {"sl_r_colsums_idx", AUS(C_sl_r_colsums_idx), 4},
    {"sl_assign_regimes", AUS(C_sl_assign_regimes), 2},
    {"sl_estimate_trans_mat", AUS(C_sl_estimate_trans_mat), 3},
    /* engine_core.cpp */
    {"sim_engine_run", AUS(C_sim_engine_run), 1},
    {"sim_dates_flags", AUS(C_sim_dates_flags), 1},
    {"sim_evaluate", AUS(C_sim_evaluate), 1},
    {"sim_run_prepared", AUS(C_sim_run_prepared), 2},
    {"sim_xirr", AUS(C_sim_xirr), 4},
    /* withdrawal_core.cpp */
    {"wd_simulate", AUS(C_wd_simulate), 27},
    {"wd_tariff_check", AUS(C_wd_tariff_check), 3},
    {"wd_lots", AUS(C_wd_lots), 8},
    {"wd_metrics", AUS(C_wd_metrics), 5},
    {"wd_pwr", AUS(C_wd_pwr), 3},
    {"wd_annual_prod", AUS(C_wd_annual_prod), 2},
    {"wd_tariff_compact", AUS(C_wd_tariff_compact), 2},
    /* prep_r.cpp (seit 1.6.0) */
    {"sl_cal_fill", AUS(C_sl_cal_fill), 5},
    {"sl_mom_score", AUS(C_sl_mom_score), 7},
    {"sl_boot_path", AUS(C_sl_boot_path), 9},
    {"sl_pt_mt", AUS(C_sl_pt_mt), 4},
    {"sl_qt_mt", AUS(C_sl_qt_mt), 4},
    {"sl_nprocs", AUS(C_sl_nprocs), 0},
    {"sl_mem_avail", AUS(C_sl_mem_avail), 0},
    {"sl_mem_self", AUS(C_sl_mem_self), 0},
    {"sl_par_probe", AUS(C_sl_par_probe), 2},
    {"sl_load_running", AUS(C_sl_load_running), 0},
    {"sl_child_guard", AUS(C_sl_child_guard), 1},
    {"sl_par_plan", AUS(C_sl_par_plan), 10},
    /* cop_r.cpp (seit 1.6.6) */
    {"sl_cop_eval", AUS(C_sl_cop_eval), 7},
    {"sl_cop_loglik", AUS(C_sl_cop_loglik), 6},
    {"sl_cop_tau", AUS(C_sl_cop_tau), 3},
    {"sl_cop_tau_par", AUS(C_sl_cop_tau_par), 4},
    {"sl_cop_tail", AUS(C_sl_cop_tail), 3},
    {"sl_cop_fit", AUS(C_sl_cop_fit), 6},
    {"sl_cop_select", AUS(C_sl_cop_select), 6},
    {"sl_cop_indep_test", AUS(C_sl_cop_indep_test), 2},
    /* cop_r.cpp: Vine-Copulas (seit 1.6.6) */
    {"sl_vine_fit", AUS(C_sl_vine_fit), 9},
    {"sl_vine_order", AUS(C_sl_vine_order), 4},
    {"sl_vine_sim", AUS(C_sl_vine_sim), 12},
    /* kal_r.cpp (seit 1.6.7) */
    {"sl_kal_key", AUS(C_sl_kal_key), 2},
    {"sl_kal_ym", AUS(C_sl_kal_ym), 1},
    {"sl_kal_period_last", AUS(C_sl_kal_period_last), 2},
    {"sl_kal_add_months", AUS(C_sl_kal_add_months), 2},
    {"sl_kal_anniv_ends", AUS(C_sl_kal_anniv_ends), 2},
    {"sl_kal_asof", AUS(C_sl_kal_asof), 3},
    {"sl_kal_hold", AUS(C_sl_kal_hold), 3},
    {"sl_kal_match", AUS(C_sl_kal_match), 2},
    {"sl_kal_spalte", AUS(C_sl_kal_spalte), 3},
    {"sl_kal_ppy", AUS(C_sl_kal_ppy), 3},
    {"sl_kal_fenster", AUS(C_sl_kal_fenster), 3},
    {"sl_kal_termin", AUS(C_sl_kal_termin), 5},
    {"sl_kal_raster", AUS(C_sl_kal_raster), 3},
    {"sl_kal_pfadtage", AUS(C_sl_kal_pfadtage), 3},
    {"sl_kal_kalender", AUS(C_sl_kal_kalender), 5},
    {"sl_kal_align_col", AUS(C_sl_kal_align_col), 8},
    {"sl_kal_macro", AUS(C_sl_kal_macro), 8},
    {"sl_kal_splice", AUS(C_sl_kal_splice), 2},
    {"sl_kal_umrechnen", AUS(C_sl_kal_umrechnen), 4},
    /* sig_r.cpp (seit 1.6.7) */
    {"sl_sig_run", AUS(C_sl_sig_run), 5},
    {"sl_sig_signal", AUS(C_sl_sig_signal), 7},
    {"sl_sig_state", AUS(C_sl_sig_state), 3},
    {"sl_sig_combine", AUS(C_sl_sig_combine), 3},
    /* pf_r.cpp (seit 1.6.7) */
    {"sl_pf_cov", AUS(C_sl_pf_cov), 3},
    {"sl_pf_risk_parity", AUS(C_sl_pf_risk_parity), 2},
    {"sl_pf_hrp", AUS(C_sl_pf_hrp), 1},
    {"sl_pf_cpcv_masks", AUS(C_sl_pf_cpcv_masks), 4},
    /* bst_r.cpp (seit 1.6.7) */
    {"sl_bst_ess_alloc", AUS(C_sl_bst_ess_alloc), 3},
    {"sl_bst_fit_tail", AUS(C_sl_bst_fit_tail), 4},
    {"sl_bst_tail_info", AUS(C_sl_bst_tail_info), 5},
    {"sl_bst_regime_info", AUS(C_sl_bst_regime_info), 4},
    {"sl_bst_ms_info", AUS(C_sl_bst_ms_info), 9},
    {"sl_bst_richtung", AUS(C_sl_bst_richtung), 2},
    /* chk_r.cpp (seit 1.6.7) */
    {"sl_trig_run", AUS(C_sl_trig_run), 7},
    {"sl_series_dates", AUS(C_sl_series_dates), 2},
    {"sl_series_scan", AUS(C_sl_series_scan), 6},
    /* wd_r.cpp (seit 1.6.7) */
    {"sl_wd_draw_horizon", AUS(C_sl_wd_draw_horizon), 6},
    {"sl_wd_monthly", AUS(C_sl_wd_monthly), 7},
    {"sl_wd_cohorts", AUS(C_sl_wd_cohorts), 8},
    {"sl_wd_path_periods", AUS(C_sl_wd_path_periods), 4},
    {"sl_wd_infl_const", AUS(C_sl_wd_infl_const), 2},
    /* ana_r.cpp (seit 1.6.7) */
    {"sl_ana_forward", AUS(C_sl_ana_forward), 3},
    {"sl_ana_bins", AUS(C_sl_ana_bins), 9},
    {"sl_ana_group_mean", AUS(C_sl_ana_group_mean), 5},
    {"sl_ana_polyfit", AUS(C_sl_ana_polyfit), 3},
    {"sl_ana_period_returns", AUS(C_sl_ana_period_returns), 2},
    /* ps_r.cpp (seit 1.6.7) */
    {"sl_ps_levels", AUS(C_sl_ps_levels), 7},
    {"sl_ps_map", AUS(C_sl_ps_map), 6},
    {"sl_ps_lhs", AUS(C_sl_ps_lhs), 4},
    {"sl_ps_nb_grid", AUS(C_sl_ps_nb_grid), 3},
    {"sl_ps_nb_knn", AUS(C_sl_ps_nb_knn), 2},
    /* da_r.cpp (seit 1.6.7) */
    {"sl_da_rf", AUS(C_sl_da_rf), 4},
    {"sl_da_periods", AUS(C_sl_da_periods), 3},
    {"sl_da_drawdowns", AUS(C_sl_da_drawdowns), 2},
    {"sl_da_metrics", AUS(C_sl_da_metrics), 8},
    {"sl_da_rolling", AUS(C_sl_da_rolling), 6},
    {"sl_da_benchmark", AUS(C_sl_da_benchmark), 11},
    {"sl_da_cor", AUS(C_sl_da_cor), 4},
    {"sl_da_reihe", AUS(C_sl_da_reihe), 2},
    /* dep_r.cpp (seit 1.6.7) */
    {"sl_dep_tail", AUS(C_sl_dep_tail), 7},
    {"sl_dep_regime_breaks", AUS(C_sl_dep_regime_breaks), 2},
    {"sl_dep_regime_cor", AUS(C_sl_dep_regime_cor), 6},
    {"sl_dep_cond_stats", AUS(C_sl_dep_cond_stats), 9},
    {"sl_dep_boot", AUS(C_sl_dep_boot), 10},
    {"sl_dep_basis", AUS(C_sl_dep_basis), 5},
    {"sl_dep_pair_stats", AUS(C_sl_dep_pair_stats), 4},
    {"sl_dep_path_pick", AUS(C_sl_dep_path_pick), 3},
    {"sl_dep_paths_sum", AUS(C_sl_dep_paths_sum), 2},
    {"sl_dep_dcc", AUS(C_sl_dep_dcc), 2},
    {"sl_scen_crisis", AUS(C_sl_scen_crisis), 6},
    {"sl_scen_cop_fit", AUS(C_sl_scen_cop_fit), 3},
    {"sl_scen_cop_draw", AUS(C_sl_scen_cop_draw), 8},
    {"sl_scen_cop_margins", AUS(C_sl_scen_cop_margins), 5},
    {"sl_scen_ep_prep", AUS(C_sl_scen_ep_prep), 4},
    {"sl_scen_ep_solve", AUS(C_sl_scen_ep_solve), 13},
    {"sl_scen_wstats", AUS(C_sl_scen_wstats), 4},
    /* ret_r.cpp (seit 1.6.7) */
    {"sl_ret_dep", AUS(C_sl_ret_dep), 8},
    {"sl_ret_paar", AUS(C_sl_ret_paar), 4},
    {"sl_ret_opt", AUS(C_sl_ret_opt), 9},
    {"sl_ret_roll_lo", AUS(C_sl_ret_roll_lo), 5},
    {"sl_ret_period_gross", AUS(C_sl_ret_period_gross), 4},
    {"sl_ret_portfolio", AUS(C_sl_ret_portfolio), 4},
    {"sl_ret_target", AUS(C_sl_ret_target), 5},
    {"sl_ret_pooled", AUS(C_sl_ret_pooled), 6},
    {"sl_ret_shift", AUS(C_sl_ret_shift), 5},
    /* idx_r.cpp (seit 1.6.7) */
    {"sl_idx_bond", AUS(C_sl_idx_bond), 6},
    {"sl_idx_money_market", AUS(C_sl_idx_money_market), 5},
    {"sl_idx_hedged", AUS(C_sl_idx_hedged), 7},
    {"sl_idx_total_return", AUS(C_sl_idx_total_return), 6},
    {"sl_idx_leverage", AUS(C_sl_idx_leverage), 8},
    /* tac_r.cpp (seit 1.6.7) */
    {"sl_tac_weights", AUS(C_sl_tac_weights), 1},
    {"sl_tac_regime", AUS(C_sl_tac_regime), 2},
    {"sl_tac_rotation", AUS(C_sl_tac_rotation), 14},
    {"sl_tac_risk_vol", AUS(C_sl_tac_risk_vol), 12},
    {"sl_tac_exposure_tv", AUS(C_sl_tac_exposure_tv), 13},
    {"sl_tac_exposure_cv", AUS(C_sl_tac_exposure_cv), 7},
    {"sl_tac_risk_weights", AUS(C_sl_tac_risk_weights), 4},
    {"sl_tac_blend", AUS(C_sl_tac_blend), 5},
    {"sl_tac_glide", AUS(C_sl_tac_glide), 7},
    {"sl_tac_lag", AUS(C_sl_tac_lag), 8},
    {NULL, NULL, 0}
};

void R_init_SimLev(DllInfo *dll)
{
    R_registerRoutines(dll, NULL, CallEntries, NULL, NULL);
    R_useDynamicSymbols(dll, FALSE);
}

}  /* extern "C" */
