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
 * daher C_<name> (z. B. C_sim_engine_run, gerufen von simulation() in R/sim_simulation.R).
 * Dynamische Symbolsuche ist abgeschaltet. Registriert sind auch die Huellen der C-Bibliothek slc
 * (b_gkx.cpp, b_gsp.cpp und b_gzu.cpp; Kerne slc*.cpp als Kopien aus core/, core/sync.py).
 *
 * Auslass der Fehlwerte (Kernvertrag Regel 6): jede Routine ist ueber AUS(...) registriert. Nach dem Aufruf setzt
 * sl_na_auslass (core/slc_gkx_ctx.cpp) in einem Durchgang jedes fehlende double des Ergebnisses (Zahlenvektoren, auch in
 * Listen) auf das eine Bitmuster, das R als NA zeigt. Ergebnisteile, die R schon anderswo referenziert (etwa ein
 * zurueckgegebenes Argument), werden nicht veraendert, sondern bei Bedarf kopiert. Attribute bleiben unberuehrt.
 */
#include <R.h>
#include <Rinternals.h>
#include <R_ext/Rdynload.h>

#include "slc_gkx_ctx.h"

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

/* b_abh.cpp, b_gfe.cpp, b_pla.cpp, b_por.cpp, b_reg.cpp, b_sim_eingang.cpp und b_ueb.cpp */
extern SEXP C_proj_box_simplex(SEXP, SEXP, SEXP);
extern SEXP C_qp_box_simplex(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_min_cvar_core(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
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
extern SEXP C_sharpe_delta(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sharpe_boot(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_reality_check(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_tail_reg_boot(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_tail_covar_boot(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_opt_weights(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_frontier(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_wf_windows(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_wf_series(SEXP, SEXP, SEXP, SEXP, SEXP);
/* b_gnu.cpp, b_gla.cpp, b_gmo.cpp, b_ind.cpp, b_kon.cpp, b_sim_research.cpp, b_aus.cpp, b_abh.cpp, b_reg.cpp,
 * b_boo_research.cpp, b_stu.cpp, b_tak.cpp, b_por_research.cpp, b_sze.cpp, b_ent_research.cpp,
 * b_pla_research.cpp, b_ueb_research.cpp und b_dsh.cpp: Rechenarten der Research-Koepfe, je
 * Rechenart bzw. Unterform */
extern SEXP C_gnu_moments(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_gnu_pow1m(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_gnu_cagr_q(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_gnu_log1mr2(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_gnu_geo_ret(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_gnu_geo_ann(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_gnu_near_eq(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_gnu_werktage(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_gnu_rank_cols(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_gnu_cor_sym(SEXP, SEXP, SEXP);
extern SEXP C_gnu_weekend(SEXP, SEXP);
extern SEXP C_gla_lsfit_resid(SEXP, SEXP);
extern SEXP C_gmo_kde_range(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ind_sa_lrv(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ind_hac_cov(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ind_flach(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ind_cut_seq(SEXP, SEXP, SEXP);
extern SEXP C_ind_cutb(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ind_sig_ema(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_kon_ls_summary(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_kon_order_stable(SEXP, SEXP);
extern SEXP C_kon_align_period(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_kon_deflate_ref(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_kon_index_before(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_kon_share_true(SEXP, SEXP, SEXP);
extern SEXP C_kon_mul(SEXP, SEXP, SEXP);
extern SEXP C_kon_nonpos_na(SEXP, SEXP);
extern SEXP C_kon_r_squared(SEXP, SEXP, SEXP);
extern SEXP C_kon_drag_day(SEXP, SEXP);
extern SEXP C_kon_first_valid(SEXP, SEXP);
extern SEXP C_sim_tax_rates(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sim_flat_tax_rate(SEXP, SEXP);
extern SEXP C_sim_tariff_diff(SEXP, SEXP, SEXP);
extern SEXP C_sim_tax_report(SEXP, SEXP, SEXP);
extern SEXP C_sim_summary(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_aus_twr(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_aus_da_deflate(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_aus_da_mwrr(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_aus_da_trades(SEXP, SEXP, SEXP);
extern SEXP C_aus_season_means(SEXP, SEXP, SEXP);
extern SEXP C_aus_dd_line(SEXP, SEXP);
extern SEXP C_aus_heatmap_ends(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_aus_heatmap_matrix(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_abh_qr_scale(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_abh_qr_unscale(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_abh_dep_rollcor(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_abh_dep_block(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_abh_tail_covar(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_abh_pobs(SEXP, SEXP);
extern SEXP C_abh_threshold(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_abh_cut_code(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_abh_class_rows(SEXP, SEXP, SEXP);
extern SEXP C_abh_qr_sd(SEXP, SEXP);
extern SEXP C_abh_tail_block(SEXP, SEXP);
extern SEXP C_abh_log_diff(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_abh_vine_ic(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_abh_bic_aic_order(SEXP, SEXP, SEXP);
extern SEXP C_abh_pct_returns(SEXP, SEXP);
extern SEXP C_abh_equal_w(SEXP, SEXP);
extern SEXP C_abh_tau_cor(SEXP, SEXP);
extern SEXP C_reg_regime_pick(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_reg_hmm_mindest(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_reg_hmm_prep(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_reg_hmm_order(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_reg_hmm_init(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_reg_runs(SEXP, SEXP, SEXP);
extern SEXP C_reg_viterbi(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_reg_which_max(SEXP, SEXP);
extern SEXP C_reg_cov2cor(SEXP, SEXP, SEXP);
extern SEXP C_boo_block_length(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_boo_wprob(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_boo_wprob_paired(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_boo_ess(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_boo_weights(SEXP, SEXP);
extern SEXP C_boo_tries(SEXP, SEXP, SEXP);
extern SEXP C_boo_mode_len(SEXP, SEXP);
extern SEXP C_boo_auto_block(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_boo_mean_sample(SEXP, SEXP);
extern SEXP C_boo_reset_check(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_boo_pooled_setup(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_stu_study_dq(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_stu_rate_level(SEXP, SEXP, SEXP);
extern SEXP C_stu_lev_best(SEXP, SEXP, SEXP);
extern SEXP C_stu_lev_series(SEXP, SEXP);
extern SEXP C_tak_rule_win(SEXP, SEXP);
extern SEXP C_tak_equal_shares(SEXP, SEXP);
extern SEXP C_por_p_adjust(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_por_rank_tol(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_por_cvar_hist(SEXP, SEXP, SEXP);
extern SEXP C_por_cdar_hist(SEXP, SEXP, SEXP);
extern SEXP C_por_opt_summary(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_por_risk_contrib(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_por_cpcv_metrics(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_por_cpcv_summary(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_por_front_best(SEXP, SEXP, SEXP);
extern SEXP C_por_opt_flat(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_por_block_std(SEXP, SEXP);
extern SEXP C_por_resample_mean(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_por_rolling_dates(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_por_rolling_weights(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_por_sq_dev(SEXP, SEXP, SEXP);
extern SEXP C_por_sqrt(SEXP, SEXP);
extern SEXP C_sze_scenario_risk(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ent_wquantile(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ent_wmean(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ent_exp_return_std(SEXP, SEXP);
extern SEXP C_ent_cost_lots(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ent_cost_flows(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ent_all_equal(SEXP, SEXP, SEXP);
extern SEXP C_ent_saver_allowance(SEXP, SEXP, SEXP);
extern SEXP C_ent_infl_period(SEXP, SEXP, SEXP);
extern SEXP C_ent_income_year(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ent_exhaust_year(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ent_bisect_step(SEXP, SEXP, SEXP);
extern SEXP C_ent_horizon_from(SEXP, SEXP, SEXP);
extern SEXP C_ent_min_narm(SEXP, SEXP);
extern SEXP C_ent_draw_stats(SEXP, SEXP);
extern SEXP C_ent_church_share(SEXP, SEXP);
extern SEXP C_ent_real_returns(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ent_consumption_rows(SEXP, SEXP);
extern SEXP C_pla_goal_grid(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_pla_goal_keep(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_pla_ls_dca_end(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_pla_ratio(SEXP, SEXP, SEXP);
extern SEXP C_pla_ls_start_dates(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_pla_ls_open_interest(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_sharpe_psr(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_sharpe_min_track(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_col_metric(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_of_metric(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_col_sd(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_sharpe_deflated(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_sharpe_haircut(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_param_plateau(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_pbo_blocks(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_best_line(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_ratio_m1(SEXP, SEXP);
extern SEXP C_ueb_ppy_dates(SEXP, SEXP, SEXP);
extern SEXP C_ueb_finite_cols(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_excess(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_pbo_stats(SEXP, SEXP, SEXP);
extern SEXP C_ueb_pbo_print(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_sort(SEXP, SEXP);
extern SEXP C_ueb_order(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ueb_dsr_rho(SEXP, SEXP);
extern SEXP C_dsh_flows_tag(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_dsh_total_return(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_dsh_ann_vol(SEXP, SEXP, SEXP);
extern SEXP C_dsh_max_r(SEXP, SEXP);
extern SEXP C_dsh_start_capital(SEXP, SEXP, SEXP);
extern SEXP C_dsh_rolling(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_dsh_monthly(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_dsh_rolling_cor(SEXP, SEXP, SEXP);
extern SEXP C_dsh_daily_pct(SEXP, SEXP, SEXP);
extern SEXP C_dsh_distribution(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_dsh_amount(SEXP, SEXP, SEXP);
extern SEXP C_dsh_compare(SEXP, SEXP);
extern SEXP C_dsh_sign_lines(SEXP, SEXP, SEXP);
extern SEXP C_dsh_flows_ok(SEXP, SEXP);

/* b_gka.cpp und b_ind.cpp (Indikatorbibliothek, seit 1.6.6) */
extern SEXP C_gka_mask(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_gka_mask_gemeinsam(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ind_run(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sig_cond(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_ind_rotvol(SEXP, SEXP, SEXP);
/* b_gkx.cpp, b_gsp.cpp und b_gzu.cpp (C-Bibliothek slc) */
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
/* b_gla.cpp und b_gmo.cpp (lineare Algebra, Matrixprodukt, kleinste Quadrate, Stineman, Spline, Kerndichte) */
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
/* b_sim_eingang.cpp (geprüfte Eingänge der Tagesengine; Rechnung in b_sim.cpp) */
extern SEXP C_sim_engine_run(SEXP);
extern SEXP C_sim_dates_flags(SEXP);
extern SEXP C_sim_evaluate(SEXP);
extern SEXP C_sim_run_prepared(SEXP, SEXP);
extern SEXP C_sim_xirr(SEXP, SEXP, SEXP, SEXP);
/* b_ent.cpp und b_sim.cpp */
extern SEXP C_wd_simulate(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_wd_tariff_check(SEXP, SEXP, SEXP);
extern SEXP C_wd_lots(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_wd_metrics(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_wd_pwr(SEXP, SEXP, SEXP);
extern SEXP C_wd_tariff_compact(SEXP, SEXP);
/* b_gop.cpp und b_prn.cpp (Optimierer der C-Bibliothek slc) */
extern SEXP C_sl_opt_init(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_opt_next(SEXP, SEXP);
extern SEXP C_sl_opt_result(SEXP);
extern SEXP C_sl_opt_testfn(SEXP, SEXP, SEXP);
extern SEXP C_sl_opt_minimize_test(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_numgrad_test(SEXP, SEXP, SEXP, SEXP);
/* b_gnu.cpp (Statistikwege cov/cor/var, approx, filter, dist, hclust, optimize; seit 1.6.4) */
extern SEXP C_sl_r_corcov(SEXP, SEXP, SEXP, SEXP, SEXP);
/* b_abh.cpp, b_boo.cpp, b_gfe.cpp, b_gmo.cpp, b_gnu.cpp und b_kon.cpp (Modelle der C-Bibliothek slc: GARCH/GJR, GPD, DCC, MS-GARCH und HMM, Bootstrap-Kerne) */
extern SEXP C_sl_garch11_filter(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_garch11_nll(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_garch11_fit(SEXP, SEXP);
extern SEXP C_sl_garch11_grad(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_garch11_estimate(SEXP, SEXP, SEXP);
extern SEXP C_sl_gpd_nll(SEXP, SEXP, SEXP);
extern SEXP C_sl_gpd_pwm(SEXP);
extern SEXP C_sl_gpd_fit(SEXP);
extern SEXP C_sl_dcc_filter(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_dcc_fit(SEXP, SEXP);
extern SEXP C_sl_backcast_obj(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_backcast_fit(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
/* Rueckrechnung im Kern (seit 1.7.0, b_kon.cpp) */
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
extern SEXP C_sl_assign_regimes(SEXP, SEXP);
extern SEXP C_sl_estimate_trans_mat(SEXP, SEXP, SEXP);

/* b_boo.cpp, b_gka.cpp, b_gpa.cpp, b_gsp.cpp und b_ind.cpp (seit 1.6.0: Kerne fuer Wirtsfunktionen, core/slc_gka_prep.h, core/slc_ind_prep.h, core/slc_gpa_prep.h) */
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
#ifdef SLC_ZAEHLBAU
extern SEXP C_sl_zaehl_sichern(void);
#endif
extern SEXP C_sl_par_plan(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
/* b_abh.cpp (seit 1.6.6) */
extern SEXP C_sl_cop_eval(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_loglik(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_tau(SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_tau_par(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_tail(SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_fit(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_select(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_cop_indep_test(SEXP, SEXP);
/* b_abh.cpp: Vine-Copulas (seit 1.6.6) */
extern SEXP C_sl_vine_fit(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_vine_paare(SEXP);
extern SEXP C_sl_vine_order(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_vine_sim(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
/* b_gka.cpp und b_kon.cpp (seit 1.7.0) */
extern SEXP C_sl_kal_ym(SEXP);
extern SEXP C_sl_kal_period_last(SEXP, SEXP);
extern SEXP C_sl_kal_add_months(SEXP, SEXP);
extern SEXP C_sl_kal_anniv_ends(SEXP, SEXP);
extern SEXP C_sl_kal_asof(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_hold(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_match(SEXP, SEXP);
extern SEXP C_sl_kal_spalte(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_ppy(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_termin(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_raster(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_pfadtage(SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_kalender(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_align_col(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_macro(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_kal_splice(SEXP, SEXP);
extern SEXP C_sl_kal_umrechnen(SEXP, SEXP, SEXP, SEXP);
/* b_ind.cpp (seit 1.7.0) */
extern SEXP C_sl_sig_run(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_sig_signal(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_sig_state(SEXP, SEXP, SEXP);
extern SEXP C_sl_sig_combine(SEXP, SEXP, SEXP);
/* b_por.cpp (seit 1.7.0) */
extern SEXP C_sl_pf_cov(SEXP, SEXP, SEXP);
extern SEXP C_sl_pf_risk_parity(SEXP, SEXP);
extern SEXP C_sl_pf_hrp(SEXP);
extern SEXP C_sl_pf_cpcv_masks(SEXP, SEXP, SEXP, SEXP);
/* b_boo.cpp und b_ueb.cpp (seit 1.7.0) */
extern SEXP C_sl_bst_ess_alloc(SEXP, SEXP, SEXP);
extern SEXP C_sl_bst_fit_tail(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_bst_tail_info(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_bst_regime_info(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_bst_ms_info(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_bst_richtung(SEXP, SEXP);
/* b_kon.cpp und b_sim_eingang.cpp (seit 1.7.0) */
extern SEXP C_sl_trig_run(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_series_dates(SEXP, SEXP);
extern SEXP C_sl_series_scan(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
/* b_ent.cpp (seit 1.7.0) */
extern SEXP C_sl_wd_draw_horizon(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_wd_monthly(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_wd_cohorts(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_wd_path_periods(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_wd_infl_const(SEXP, SEXP);
/* b_ind.cpp und b_ueb.cpp (seit 1.7.0) */
extern SEXP C_sl_ana_forward(SEXP, SEXP, SEXP);
extern SEXP C_sl_ana_bins(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ana_group_mean(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ana_polyfit(SEXP, SEXP, SEXP);
extern SEXP C_sl_ana_period_returns(SEXP, SEXP);
/* b_ueb.cpp (seit 1.7.0) */
extern SEXP C_sl_ps_levels(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ps_map(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ps_lhs(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ps_nb_grid(SEXP, SEXP, SEXP);
extern SEXP C_sl_ps_nb_knn(SEXP, SEXP);
/* b_aus.cpp (seit 1.7.0) */
extern SEXP C_sl_da_rf(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_da_periods(SEXP, SEXP, SEXP);
extern SEXP C_sl_da_drawdowns(SEXP, SEXP);
extern SEXP C_sl_da_metrics(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_da_rolling(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_da_benchmark(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_da_cor(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_da_reihe(SEXP, SEXP);
/* b_abh.cpp, b_por.cpp und b_sze.cpp (seit 1.7.0) */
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
/* b_gre.cpp (seit 1.7.0) */
extern SEXP C_sl_ret_dep(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_paar(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_opt(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_roll_lo(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_period_gross(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_portfolio(SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_target(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_pooled(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_ret_shift(SEXP, SEXP, SEXP, SEXP, SEXP);
/* b_idx.cpp und b_kon.cpp (seit 1.7.0) */
extern SEXP C_sl_idx_bond(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_idx_money_market(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_idx_hedged(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_idx_total_return(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP C_sl_idx_leverage(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);

/* b_tak.cpp (seit 1.7.0) */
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

/* Eintraege in Bloecken je Bereich (register/einheiten.tsv), von den Grundlagen nach aussen; die Reihenfolge
 * wirkt nicht auf die Registrierung (R sucht ueber den Namen). */
static const R_CallMethodDef CallEntries[] = {
    /* GKX Kontext, Meldungspuffer, Fehlwert */
    {"sl_version", AUS(C_sl_version), 0},
    /* GPA Threads, Planer */
    {"sl_nprocs", AUS(C_sl_nprocs), 0},
    {"sl_mem_avail", AUS(C_sl_mem_avail), 0},
    {"sl_mem_self", AUS(C_sl_mem_self), 0},
    {"sl_par_probe", AUS(C_sl_par_probe), 2},
    {"sl_load_running", AUS(C_sl_load_running), 0},
    {"sl_child_guard", AUS(C_sl_child_guard), 1},
#ifdef SLC_ZAEHLBAU
    {"sl_zaehl_sichern", AUS(C_sl_zaehl_sichern), 0},
#endif
    {"sl_par_plan", AUS(C_sl_par_plan), 10},
    /* GNU Summen, Mittel, Varianz, Sortieren, Quantil, Grundstatistik */
    {"sl_r_corcov", AUS(C_sl_r_corcov), 5},
    {"gnu_moments", AUS(C_gnu_moments), 5},
    {"gnu_pow1m", AUS(C_gnu_pow1m), 5},
    {"gnu_cagr_q", AUS(C_gnu_cagr_q), 5},
    {"gnu_log1mr2", AUS(C_gnu_log1mr2), 5},
    {"gnu_geo_ret", AUS(C_gnu_geo_ret), 5},
    {"gnu_geo_ann", AUS(C_gnu_geo_ann), 5},
    {"gnu_near_eq", AUS(C_gnu_near_eq), 5},
    {"gnu_werktage", AUS(C_gnu_werktage), 6},
    {"gnu_rank_cols", AUS(C_gnu_rank_cols), 4},
    {"gnu_cor_sym", AUS(C_gnu_cor_sym), 3},
    {"gnu_weekend", AUS(C_gnu_weekend), 2},
    /* GFE Fensterkern */
    {"roll_mean_core", AUS(C_roll_mean_core), 2},
    {"roll_cov_core", AUS(C_roll_cov_core), 3},
    {"roll_max_core", AUS(C_roll_max_core), 3},
    {"sl_rolling_vol", AUS(C_sl_rolling_vol), 2},
    /* GSP Spezialfunktionen, Verteilungen */
    {"sl_pnorm", AUS(C_sl_pnorm), 4},
    {"sl_qnorm", AUS(C_sl_qnorm), 4},
    {"sl_dnorm", AUS(C_sl_dnorm), 4},
    {"sl_erfc", AUS(C_sl_erfc), 1},
    {"sl_lgamma", AUS(C_sl_lgamma), 1},
    {"sl_plogis", AUS(C_sl_plogis), 1},
    {"sl_qlogis", AUS(C_sl_qlogis), 1},
    {"sl_pbeta", AUS(C_sl_pbeta), 4},
    {"sl_pt_mt", AUS(C_sl_pt_mt), 4},
    {"sl_qt_mt", AUS(C_sl_qt_mt), 4},
    /* GLA Lineare Algebra, Splines, Interpolation */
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
    {"gla_lsfit_resid", AUS(C_gla_lsfit_resid), 2},
    /* GOP Optimierer */
    {"sl_opt_init", AUS(C_sl_opt_init), 7},
    {"sl_opt_next", AUS(C_sl_opt_next), 2},
    {"sl_opt_result", AUS(C_sl_opt_result), 1},
    /* GKA Kalender, Datum, Handelstage */
    {"gka_mask", AUS(C_gka_mask), 5},
    {"gka_mask_gemeinsam", AUS(C_gka_mask_gemeinsam), 6},
    {"sl_cal_fill", AUS(C_sl_cal_fill), 5},
    {"sl_kal_ym", AUS(C_sl_kal_ym), 1},
    {"sl_kal_period_last", AUS(C_sl_kal_period_last), 2},
    {"sl_kal_add_months", AUS(C_sl_kal_add_months), 2},
    {"sl_kal_anniv_ends", AUS(C_sl_kal_anniv_ends), 2},
    {"sl_kal_asof", AUS(C_sl_kal_asof), 3},
    {"sl_kal_hold", AUS(C_sl_kal_hold), 3},
    {"sl_kal_match", AUS(C_sl_kal_match), 2},
    {"sl_kal_spalte", AUS(C_sl_kal_spalte), 3},
    {"sl_kal_ppy", AUS(C_sl_kal_ppy), 3},
    {"sl_kal_termin", AUS(C_sl_kal_termin), 5},
    {"sl_kal_raster", AUS(C_sl_kal_raster), 3},
    {"sl_kal_pfadtage", AUS(C_sl_kal_pfadtage), 3},
    {"sl_kal_kalender", AUS(C_sl_kal_kalender), 5},
    /* GRE Renditen aus Kursen */
    {"sl_ret_dep", AUS(C_sl_ret_dep), 8},
    {"sl_ret_paar", AUS(C_sl_ret_paar), 4},
    {"sl_ret_opt", AUS(C_sl_ret_opt), 9},
    {"sl_ret_roll_lo", AUS(C_sl_ret_roll_lo), 5},
    {"sl_ret_period_gross", AUS(C_sl_ret_period_gross), 4},
    {"sl_ret_portfolio", AUS(C_sl_ret_portfolio), 4},
    {"sl_ret_target", AUS(C_sl_ret_target), 5},
    {"sl_ret_pooled", AUS(C_sl_ret_pooled), 6},
    {"sl_ret_shift", AUS(C_sl_ret_shift), 5},
    /* GZU Zufall, Stichproben */
    {"sl_rng_seed", AUS(C_sl_rng_seed), 1},
    {"sl_rng_seed_entropy", AUS(C_sl_rng_seed_entropy), 3},
    {"sl_rng_streams", AUS(C_sl_rng_streams), 2},
    {"sl_rng_seed31", AUS(C_sl_rng_seed31), 1},
    {"sl_rng_u64", AUS(C_sl_rng_u64), 2},
    {"sl_runif", AUS(C_sl_runif), 4},
    {"sl_rnorm", AUS(C_sl_rnorm), 4},
    {"sl_rgamma", AUS(C_sl_rgamma), 4},
    {"sl_rexp", AUS(C_sl_rexp), 3},
    {"sl_rgeom", AUS(C_sl_rgeom), 3},
    {"sl_rchisq", AUS(C_sl_rchisq), 3},
    {"sl_sample", AUS(C_sl_sample), 5},
    {"sl_pooled_draw", AUS(C_sl_pooled_draw), 6},
    /* GMO Zeitreihenmodelle */
    {"sl_kde", AUS(C_sl_kde), 6},
    {"gmo_kde_range", AUS(C_gmo_kde_range), 4},
    {"sl_kde_bw", AUS(C_sl_kde_bw), 1},
    {"sl_garch11_filter", AUS(C_sl_garch11_filter), 6},
    {"sl_garch11_nll", AUS(C_sl_garch11_nll), 4},
    {"sl_garch11_fit", AUS(C_sl_garch11_fit), 2},
    {"sl_garch11_grad", AUS(C_sl_garch11_grad), 4},
    {"sl_garch11_estimate", AUS(C_sl_garch11_estimate), 3},
    {"sl_gpd_nll", AUS(C_sl_gpd_nll), 3},
    {"sl_gpd_pwm", AUS(C_sl_gpd_pwm), 1},
    {"sl_gpd_fit", AUS(C_sl_gpd_fit), 1},
    {"sl_ms_garch_filter", AUS(C_sl_ms_garch_filter), 8},
    {"sl_ms_garch_nll", AUS(C_sl_ms_garch_nll), 5},
    {"sl_ms_garch_grad", AUS(C_sl_ms_garch_grad), 5},
    {"sl_ms_garch_starts", AUS(C_sl_ms_garch_starts), 5},
    {"sl_ms_garch_fitstarts", AUS(C_sl_ms_garch_fitstarts), 5},
    {"sl_ms_garch_estimate", AUS(C_sl_ms_garch_estimate), 4},
    {"sl_hmm_em_univ", AUS(C_sl_hmm_em_univ), 5},
    {"sl_hmm_viterbi", AUS(C_sl_hmm_viterbi), 3},
    /* KON Konstruktion */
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
    {"sl_kal_align_col", AUS(C_sl_kal_align_col), 8},
    {"sl_kal_macro", AUS(C_sl_kal_macro), 8},
    {"sl_kal_splice", AUS(C_sl_kal_splice), 2},
    {"sl_kal_umrechnen", AUS(C_sl_kal_umrechnen), 4},
    {"sl_series_dates", AUS(C_sl_series_dates), 2},
    {"sl_series_scan", AUS(C_sl_series_scan), 6},
    {"sl_idx_leverage", AUS(C_sl_idx_leverage), 8},
    {"kon_ls_summary", AUS(C_kon_ls_summary), 4},
    {"kon_order_stable", AUS(C_kon_order_stable), 2},
    {"kon_align_period", AUS(C_kon_align_period), 8},
    {"kon_deflate_ref", AUS(C_kon_deflate_ref), 4},
    {"kon_index_before", AUS(C_kon_index_before), 4},
    {"kon_share_true", AUS(C_kon_share_true), 3},
    {"kon_mul", AUS(C_kon_mul), 3},
    {"kon_nonpos_na", AUS(C_kon_nonpos_na), 2},
    {"kon_r_squared", AUS(C_kon_r_squared), 3},
    {"kon_drag_day", AUS(C_kon_drag_day), 2},
    {"kon_first_valid", AUS(C_kon_first_valid), 2},
    /* IDX Indexreihen */
    {"sl_idx_bond", AUS(C_sl_idx_bond), 6},
    {"sl_idx_money_market", AUS(C_sl_idx_money_market), 5},
    {"sl_idx_hedged", AUS(C_sl_idx_hedged), 7},
    {"sl_idx_total_return", AUS(C_sl_idx_total_return), 6},
    /* IND Indikatoren und Signale */
    {"ind_run", AUS(C_ind_run), 7},
    {"sig_cond", AUS(C_sig_cond), 8},
    {"sl_mom_score", AUS(C_sl_mom_score), 7},
    {"sl_sig_run", AUS(C_sl_sig_run), 5},
    {"sl_sig_signal", AUS(C_sl_sig_signal), 7},
    {"sl_sig_state", AUS(C_sl_sig_state), 3},
    {"sl_sig_combine", AUS(C_sl_sig_combine), 3},
    {"sl_ana_forward", AUS(C_sl_ana_forward), 3},
    {"sl_ana_bins", AUS(C_sl_ana_bins), 11},
    {"sl_ana_group_mean", AUS(C_sl_ana_group_mean), 5},
    {"sl_ana_polyfit", AUS(C_sl_ana_polyfit), 3},
    {"ind_sa_lrv", AUS(C_ind_sa_lrv), 4},
    {"ind_hac_cov", AUS(C_ind_hac_cov), 5},
    {"ind_flach", AUS(C_ind_flach), 5},
    {"ind_cut_seq", AUS(C_ind_cut_seq), 3},
    {"ind_cutb", AUS(C_ind_cutb), 5},
    {"ind_sig_ema", AUS(C_ind_sig_ema), 4},
    /* SIM Simulation */
    {"wrapper_nav_core", AUS(C_wrapper_nav_core), 7},
    {"sim_engine_run", AUS(C_sim_engine_run), 1},
    {"sim_dates_flags", AUS(C_sim_dates_flags), 1},
    {"sim_evaluate", AUS(C_sim_evaluate), 1},
    {"sim_run_prepared", AUS(C_sim_run_prepared), 2},
    {"sim_xirr", AUS(C_sim_xirr), 4},
    {"sim_tax_rates", AUS(C_sim_tax_rates), 8},
    {"sim_flat_tax_rate", AUS(C_sim_flat_tax_rate), 2},
    {"sim_tariff_diff", AUS(C_sim_tariff_diff), 3},
    {"sim_tax_report", AUS(C_sim_tax_report), 3},
    {"sim_summary", AUS(C_sim_summary), 6},
    {"sl_trig_run", AUS(C_sl_trig_run), 7},
    /* AUS Auswertung fertiger Ergebnisse */
    {"sl_da_rf", AUS(C_sl_da_rf), 4},
    {"sl_da_periods", AUS(C_sl_da_periods), 3},
    {"sl_da_drawdowns", AUS(C_sl_da_drawdowns), 2},
    {"sl_da_metrics", AUS(C_sl_da_metrics), 8},
    {"sl_da_rolling", AUS(C_sl_da_rolling), 6},
    {"sl_da_benchmark", AUS(C_sl_da_benchmark), 11},
    {"sl_da_cor", AUS(C_sl_da_cor), 4},
    {"sl_da_reihe", AUS(C_sl_da_reihe), 2},
    {"aus_twr", AUS(C_aus_twr), 7},
    {"aus_da_deflate", AUS(C_aus_da_deflate), 7},
    {"aus_da_mwrr", AUS(C_aus_da_mwrr), 5},
    {"aus_da_trades", AUS(C_aus_da_trades), 3},
    {"aus_season_means", AUS(C_aus_season_means), 3},
    {"aus_dd_line", AUS(C_aus_dd_line), 2},
    {"aus_heatmap_ends", AUS(C_aus_heatmap_ends), 4},
    {"aus_heatmap_matrix", AUS(C_aus_heatmap_matrix), 5},
    /* TAK Taktik */
    {"ind_rotvol", AUS(C_ind_rotvol), 3},
    {"sl_tac_regime", AUS(C_sl_tac_regime), 2},
    {"sl_tac_rotation", AUS(C_sl_tac_rotation), 14},
    {"sl_tac_risk_vol", AUS(C_sl_tac_risk_vol), 12},
    {"sl_tac_exposure_tv", AUS(C_sl_tac_exposure_tv), 13},
    {"sl_tac_exposure_cv", AUS(C_sl_tac_exposure_cv), 7},
    {"sl_tac_risk_weights", AUS(C_sl_tac_risk_weights), 4},
    {"sl_tac_blend", AUS(C_sl_tac_blend), 5},
    {"sl_tac_glide", AUS(C_sl_tac_glide), 7},
    {"sl_tac_lag", AUS(C_sl_tac_lag), 8},
    {"tak_rule_win", AUS(C_tak_rule_win), 2},
    {"tak_equal_shares", AUS(C_tak_equal_shares), 2},
    /* BOO Bootstrap */
    {"sl_boot_idx_iid", AUS(C_sl_boot_idx_iid), 3},
    {"sl_boot_idx_regime", AUS(C_sl_boot_idx_regime), 4},
    {"sl_boot_idx_tails", AUS(C_sl_boot_idx_tails), 7},
    {"sl_boot_wild", AUS(C_sl_boot_wild), 3},
    {"sl_boot_reset", AUS(C_sl_boot_reset), 3},
    {"sl_boot_evt", AUS(C_sl_boot_evt), 10},
    {"sl_boot_garch", AUS(C_sl_boot_garch), 8},
    {"sl_boot_ms_garch", AUS(C_sl_boot_ms_garch), 9},
    {"sl_assign_regimes", AUS(C_sl_assign_regimes), 2},
    {"sl_estimate_trans_mat", AUS(C_sl_estimate_trans_mat), 3},
    {"sl_bst_ess_alloc", AUS(C_sl_bst_ess_alloc), 3},
    {"sl_bst_fit_tail", AUS(C_sl_bst_fit_tail), 4},
    {"sl_bst_tail_info", AUS(C_sl_bst_tail_info), 5},
    {"sl_bst_regime_info", AUS(C_sl_bst_regime_info), 4},
    {"sl_bst_ms_info", AUS(C_sl_bst_ms_info), 9},
    {"boo_block_length", AUS(C_boo_block_length), 6},
    {"boo_wprob", AUS(C_boo_wprob), 6},
    {"boo_wprob_paired", AUS(C_boo_wprob_paired), 6},
    {"boo_ess", AUS(C_boo_ess), 7},
    {"boo_weights", AUS(C_boo_weights), 2},
    {"boo_tries", AUS(C_boo_tries), 3},
    {"boo_mode_len", AUS(C_boo_mode_len), 2},
    {"boo_auto_block", AUS(C_boo_auto_block), 5},
    {"boo_mean_sample", AUS(C_boo_mean_sample), 2},
    {"boo_reset_check", AUS(C_boo_reset_check), 4},
    {"boo_pooled_setup", AUS(C_boo_pooled_setup), 7},
    /* STU Studien */
    {"stu_study_dq", AUS(C_stu_study_dq), 5},
    {"stu_rate_level", AUS(C_stu_rate_level), 3},
    {"stu_lev_best", AUS(C_stu_lev_best), 3},
    {"stu_lev_series", AUS(C_stu_lev_series), 2},
    /* ENT Entnahme */
    {"wd_simulate", AUS(C_wd_simulate), 27},
    {"wd_lots", AUS(C_wd_lots), 8},
    {"wd_metrics", AUS(C_wd_metrics), 5},
    {"wd_pwr", AUS(C_wd_pwr), 3},
    {"wd_tariff_compact", AUS(C_wd_tariff_compact), 2},
    {"sl_wd_draw_horizon", AUS(C_sl_wd_draw_horizon), 6},
    {"sl_wd_monthly", AUS(C_sl_wd_monthly), 7},
    {"sl_wd_cohorts", AUS(C_sl_wd_cohorts), 8},
    {"sl_wd_path_periods", AUS(C_sl_wd_path_periods), 4},
    {"sl_wd_infl_const", AUS(C_sl_wd_infl_const), 2},
    {"ent_wquantile", AUS(C_ent_wquantile), 5},
    {"ent_wmean", AUS(C_ent_wmean), 4},
    {"ent_exp_return_std", AUS(C_ent_exp_return_std), 2},
    {"ent_cost_lots", AUS(C_ent_cost_lots), 5},
    {"ent_cost_flows", AUS(C_ent_cost_flows), 4},
    {"ent_all_equal", AUS(C_ent_all_equal), 3},
    {"ent_saver_allowance", AUS(C_ent_saver_allowance), 3},
    {"ent_infl_period", AUS(C_ent_infl_period), 3},
    {"ent_income_year", AUS(C_ent_income_year), 4},
    {"ent_exhaust_year", AUS(C_ent_exhaust_year), 5},
    {"ent_bisect_step", AUS(C_ent_bisect_step), 3},
    {"ent_horizon_from", AUS(C_ent_horizon_from), 3},
    {"ent_min_narm", AUS(C_ent_min_narm), 2},
    {"ent_draw_stats", AUS(C_ent_draw_stats), 2},
    {"ent_church_share", AUS(C_ent_church_share), 2},
    {"ent_real_returns", AUS(C_ent_real_returns), 5},
    {"ent_consumption_rows", AUS(C_ent_consumption_rows), 2},
    /* PLA Planung */
    {"goal_dp", AUS(C_goal_dp), 8},
    {"goal_forward", AUS(C_goal_forward), 6},
    {"pla_goal_grid", AUS(C_pla_goal_grid), 9},
    {"pla_goal_keep", AUS(C_pla_goal_keep), 5},
    {"pla_ls_dca_end", AUS(C_pla_ls_dca_end), 5},
    {"pla_ratio", AUS(C_pla_ratio), 3},
    {"pla_ls_start_dates", AUS(C_pla_ls_start_dates), 5},
    {"pla_ls_open_interest", AUS(C_pla_ls_open_interest), 5},
    /* POR Portfolio */
    {"proj_box_simplex", AUS(C_proj_box_simplex), 3},
    {"qp_box_simplex", AUS(C_qp_box_simplex), 8},
    {"opt_weights", AUS(C_opt_weights), 7},
    {"frontier", AUS(C_frontier), 5},
    {"sl_pf_cov", AUS(C_sl_pf_cov), 3},
    {"sl_pf_risk_parity", AUS(C_sl_pf_risk_parity), 2},
    {"sl_pf_hrp", AUS(C_sl_pf_hrp), 1},
    {"sl_pf_cpcv_masks", AUS(C_sl_pf_cpcv_masks), 4},
    {"sl_scen_ep_prep", AUS(C_sl_scen_ep_prep), 4},
    {"sl_scen_ep_solve", AUS(C_sl_scen_ep_solve), 13},
    {"sl_scen_wstats", AUS(C_sl_scen_wstats), 4},
    {"por_p_adjust", AUS(C_por_p_adjust), 5},
    {"por_rank_tol", AUS(C_por_rank_tol), 4},
    {"por_cvar_hist", AUS(C_por_cvar_hist), 3},
    {"por_cdar_hist", AUS(C_por_cdar_hist), 3},
    {"por_opt_summary", AUS(C_por_opt_summary), 8},
    {"por_risk_contrib", AUS(C_por_risk_contrib), 6},
    {"por_cpcv_metrics", AUS(C_por_cpcv_metrics), 4},
    {"por_cpcv_summary", AUS(C_por_cpcv_summary), 4},
    {"por_front_best", AUS(C_por_front_best), 3},
    {"por_opt_flat", AUS(C_por_opt_flat), 5},
    {"por_block_std", AUS(C_por_block_std), 2},
    {"por_resample_mean", AUS(C_por_resample_mean), 4},
    {"por_rolling_dates", AUS(C_por_rolling_dates), 5},
    {"por_rolling_weights", AUS(C_por_rolling_weights), 4},
    {"por_sq_dev", AUS(C_por_sq_dev), 3},
    {"por_sqrt", AUS(C_por_sqrt), 2},
    /* ABH Abhaengigkeit */
    {"quantile_reg_core", AUS(C_quantile_reg_core), 7},
    {"kendall_tau_core", AUS(C_kendall_tau_core), 2},
    {"tail_reg_boot", AUS(C_tail_reg_boot), 6},
    {"tail_covar_boot", AUS(C_tail_covar_boot), 5},
    {"sl_dcc_filter", AUS(C_sl_dcc_filter), 5},
    {"sl_dcc_fit", AUS(C_sl_dcc_fit), 2},
    {"sl_cop_eval", AUS(C_sl_cop_eval), 7},
    {"sl_cop_loglik", AUS(C_sl_cop_loglik), 6},
    {"sl_cop_tail", AUS(C_sl_cop_tail), 3},
    {"sl_cop_fit", AUS(C_sl_cop_fit), 6},
    {"sl_cop_indep_test", AUS(C_sl_cop_indep_test), 2},
    {"sl_vine_fit", AUS(C_sl_vine_fit), 9},
    {"sl_vine_paare", AUS(C_sl_vine_paare), 1},
    {"sl_vine_order", AUS(C_sl_vine_order), 4},
    {"sl_vine_sim", AUS(C_sl_vine_sim), 12},
    {"sl_dep_tail", AUS(C_sl_dep_tail), 7},
    {"sl_dep_regime_breaks", AUS(C_sl_dep_regime_breaks), 2},
    {"sl_dep_cond_stats", AUS(C_sl_dep_cond_stats), 9},
    {"sl_dep_boot", AUS(C_sl_dep_boot), 10},
    {"sl_dep_basis", AUS(C_sl_dep_basis), 5},
    {"sl_dep_pair_stats", AUS(C_sl_dep_pair_stats), 4},
    {"sl_dep_path_pick", AUS(C_sl_dep_path_pick), 3},
    {"sl_dep_paths_sum", AUS(C_sl_dep_paths_sum), 2},
    {"sl_dep_dcc", AUS(C_sl_dep_dcc), 2},
    {"sl_scen_cop_fit", AUS(C_sl_scen_cop_fit), 3},
    {"sl_scen_cop_draw", AUS(C_sl_scen_cop_draw), 8},
    {"sl_scen_cop_margins", AUS(C_sl_scen_cop_margins), 5},
    {"abh_qr_scale", AUS(C_abh_qr_scale), 5},
    {"abh_qr_unscale", AUS(C_abh_qr_unscale), 4},
    {"abh_dep_rollcor", AUS(C_abh_dep_rollcor), 6},
    {"abh_dep_block", AUS(C_abh_dep_block), 5},
    {"abh_tail_covar", AUS(C_abh_tail_covar), 7},
    {"abh_pobs", AUS(C_abh_pobs), 2},
    {"abh_threshold", AUS(C_abh_threshold), 4},
    {"abh_cut_code", AUS(C_abh_cut_code), 6},
    {"abh_class_rows", AUS(C_abh_class_rows), 3},
    {"abh_qr_sd", AUS(C_abh_qr_sd), 2},
    {"abh_tail_block", AUS(C_abh_tail_block), 2},
    {"abh_log_diff", AUS(C_abh_log_diff), 5},
    {"abh_vine_ic", AUS(C_abh_vine_ic), 4},
    {"abh_bic_aic_order", AUS(C_abh_bic_aic_order), 3},
    {"abh_pct_returns", AUS(C_abh_pct_returns), 2},
    {"abh_equal_w", AUS(C_abh_equal_w), 2},
    {"abh_tau_cor", AUS(C_abh_tau_cor), 2},
    /* REG Regime */
    {"hmm_em_core", AUS(C_hmm_em_core), 8},
    {"reg_regime_pick", AUS(C_reg_regime_pick), 8},
    {"reg_hmm_mindest", AUS(C_reg_hmm_mindest), 4},
    {"reg_hmm_prep", AUS(C_reg_hmm_prep), 5},
    {"reg_hmm_order", AUS(C_reg_hmm_order), 7},
    {"reg_hmm_init", AUS(C_reg_hmm_init), 7},
    {"reg_runs", AUS(C_reg_runs), 3},
    {"reg_viterbi", AUS(C_reg_viterbi), 4},
    {"reg_which_max", AUS(C_reg_which_max), 2},
    {"reg_cov2cor", AUS(C_reg_cov2cor), 3},
    /* SZE Szenarien */
    {"sl_scen_crisis", AUS(C_sl_scen_crisis), 6},
    {"sze_scenario_risk", AUS(C_sze_scenario_risk), 4},
    /* UEB Ueberanpassung, Sharpe-Tests, Parametersuche */
    {"pbo_cscv", AUS(C_pbo_cscv), 7},
    {"sharpe_delta", AUS(C_sharpe_delta), 4},
    {"sharpe_boot", AUS(C_sharpe_boot), 4},
    {"reality_check", AUS(C_reality_check), 4},
    {"wf_windows", AUS(C_wf_windows), 6},
    {"wf_series", AUS(C_wf_series), 5},
    {"sl_bst_richtung", AUS(C_sl_bst_richtung), 2},
    {"sl_ana_period_returns", AUS(C_sl_ana_period_returns), 2},
    {"sl_ps_levels", AUS(C_sl_ps_levels), 7},
    {"sl_ps_map", AUS(C_sl_ps_map), 6},
    {"sl_ps_lhs", AUS(C_sl_ps_lhs), 4},
    {"sl_ps_nb_grid", AUS(C_sl_ps_nb_grid), 3},
    {"sl_ps_nb_knn", AUS(C_sl_ps_nb_knn), 2},
    {"ueb_sharpe_psr", AUS(C_ueb_sharpe_psr), 5},
    {"ueb_sharpe_min_track", AUS(C_ueb_sharpe_min_track), 6},
    {"ueb_col_metric", AUS(C_ueb_col_metric), 5},
    {"ueb_of_metric", AUS(C_ueb_of_metric), 7},
    {"ueb_col_sd", AUS(C_ueb_col_sd), 4},
    {"ueb_sharpe_deflated", AUS(C_ueb_sharpe_deflated), 12},
    {"ueb_sharpe_haircut", AUS(C_ueb_sharpe_haircut), 7},
    {"ueb_param_plateau", AUS(C_ueb_param_plateau), 8},
    {"ueb_pbo_blocks", AUS(C_ueb_pbo_blocks), 6},
    {"ueb_best_line", AUS(C_ueb_best_line), 4},
    {"ueb_ratio_m1", AUS(C_ueb_ratio_m1), 2},
    {"ueb_ppy_dates", AUS(C_ueb_ppy_dates), 3},
    {"ueb_finite_cols", AUS(C_ueb_finite_cols), 4},
    {"ueb_excess", AUS(C_ueb_excess), 4},
    {"ueb_pbo_stats", AUS(C_ueb_pbo_stats), 3},
    {"ueb_pbo_print", AUS(C_ueb_pbo_print), 6},
    {"ueb_sort", AUS(C_ueb_sort), 2},
    {"ueb_order", AUS(C_ueb_order), 4},
    {"ueb_dsr_rho", AUS(C_ueb_dsr_rho), 2},
    /* DSH Dashboard */
    {"dsh_flows_tag", AUS(C_dsh_flows_tag), 5},
    {"dsh_total_return", AUS(C_dsh_total_return), 5},
    {"dsh_ann_vol", AUS(C_dsh_ann_vol), 3},
    {"dsh_max_r", AUS(C_dsh_max_r), 2},
    {"dsh_start_capital", AUS(C_dsh_start_capital), 3},
    {"dsh_rolling", AUS(C_dsh_rolling), 4},
    {"dsh_monthly", AUS(C_dsh_monthly), 4},
    {"dsh_rolling_cor", AUS(C_dsh_rolling_cor), 3},
    {"dsh_daily_pct", AUS(C_dsh_daily_pct), 3},
    {"dsh_distribution", AUS(C_dsh_distribution), 4},
    {"dsh_amount", AUS(C_dsh_amount), 3},
    {"dsh_compare", AUS(C_dsh_compare), 2},
    {"dsh_sign_lines", AUS(C_dsh_sign_lines), 3},
    {"dsh_flows_ok", AUS(C_dsh_flows_ok), 2},
    /* PRN Pruefnetz */
    {"sl_opt_testfn", AUS(C_sl_opt_testfn), 3},
    {"sl_opt_minimize_test", AUS(C_sl_opt_minimize_test), 8},
    {"sl_numgrad_test", AUS(C_sl_numgrad_test), 4},
    /* noch ohne Bereich (Register: offen) */
    {"min_cvar_core", AUS(C_min_cvar_core), 8},
    {"sl_rng_hex", AUS(C_sl_rng_hex), 1},
    {"sl_boot_idx_block", AUS(C_sl_boot_idx_block), 5},
    {"sl_boot_idx_stationary", AUS(C_sl_boot_idx_stationary), 4},
    {"wd_tariff_check", AUS(C_wd_tariff_check), 3},
    {"sl_boot_path", AUS(C_sl_boot_path), 9},
    {"sl_cop_tau", AUS(C_sl_cop_tau), 3},
    {"sl_cop_tau_par", AUS(C_sl_cop_tau_par), 4},
    {"sl_cop_select", AUS(C_sl_cop_select), 6},
    {"sl_dep_regime_cor", AUS(C_sl_dep_regime_cor), 6},
    {"sl_tac_weights", AUS(C_sl_tac_weights), 1},
    {NULL, NULL, 0}
};

void R_init_SimLev(DllInfo *dll)
{
    R_registerRoutines(dll, NULL, CallEntries, NULL, NULL);
    R_useDynamicSymbols(dll, FALSE);
}

}  /* extern "C" */
