# Exporte der Erweiterungsmodule: die Funktionen der R-Exporte (r/NAMESPACE)
# stehen nach `using SimLev` direkt zur Verfügung.

const _MODULE_EXPORTS = (
    (:DataPrep, (:series_align, :series_check, :series_align_macro, :series_convert_currency, :index_total_return, :series_deflate,
                 :series_splice, :strategy_from_weights, :portfolio_template, :series_roles)),
    (:Backcast, (:backcast_fit, :backcast)),
    (:Bonds, (:index_bond, :index_money_market, :index_currency_hedged)),
    (:Signals, (:signal_sma, :signal_ema, :signal_crossover, :signal_momentum, :signal_drawdown,
                :signal_volatility, :signal_combine, :signal_threshold, :signal_cross)),
    (:Indicators, (:indicator_adx, :indicator_aroon, :indicator_atr, :indicator_bands, :indicator_cci,
                   :indicator_connors_rsi, :indicator_correlation, :indicator_distance, :indicator_drawdown,
                   :indicator_efficiency, :indicator_ichimoku, :indicator_ma, :indicator_macd, :indicator_quantile,
                   :indicator_regression, :indicator_roc, :indicator_rolling, :indicator_rsi, :indicator_sar,
                   :indicator_schaff, :indicator_sharpe, :indicator_stochastic, :indicator_stop, :indicator_trix,
                   :indicator_tsi, :indicator_volatility,
                   :series_trading_days)),   # seit 1.6.6
    (:Indicators, (:indicator_adaptive_ma, :indicator_cog, :indicator_filter, :indicator_trend_mode)),   # 1.6.6, Ehlers-Funktionen
    (:Indicators, (:indicator_persistence, :indicator_turbulence, :indicator_variance_ratio)),   # 1.6.6, Persistenz
    (:Bootstrap, (:bootstrap_config, :bootstrap_block_length, :bootstrap, :bootstrap_validate,
                  :bootstrap_data, :bootstrap_study_metrics, :bootstrap_study, :bootstrap_probability)),
    (:Withdrawal, (:withdrawal_rule, :withdrawal_cohorts, :result_index, :withdrawal_paths,
                   :withdrawal_perfect_rate, :withdrawal_simulation, :withdrawal_max_rate, :withdrawal_horizon)),
    (:Dependence, (:copula_fit, :tail_dependence, :dependence_dcc, :dependence_analysis, :quantile_regression,
                   :tail_regression, :tail_covar, :dependence_validate, :regime_subset)),
    (:Vine, (:copula_vine_fit,)),   # seit 1.6.6
    (:Regimes, (:regime_hmm, :regime_states)),
    (:Scenarios, (:view_mean, :view_prob, :view_vol, :view_cor, :view_rank, :scenario_entropy_pooling, :scenario_copula, :scenario_risk,
                  :scenario_crisis)),
    (:Optimize, (:portfolio_optimize, :portfolio_frontier, :portfolio_rolling, :portfolio_risk_contributions,
                 :portfolio_cpcv)),
    (:Tactical, (:signal_state, :momentum_score, :tactical_rules, :tactical_rotation, :tactical_target_volatility,
                 :tactical_conditional_volatility, :tactical_glidepath, :tactical_blend, :tactical_simulation)),
    (:DeepAnalysis, (:result_analysis,)),
    (:Planning, (:series_shift_return, :bootstrap_pooled, :portfolio_returns, :planning_goal)),
    (:AnalysisTests, (:signal_analysis, :sharpe_test, :overfit_reality_check, :sharpe_min_track_record, :result_heatmap)),
    (:Overfitting, (:overfit_pbo, :sharpe_probabilistic, :sharpe_deflated, :overfit_walk_forward, :param_bootstrap,
                    :sharpe_haircut)),
    (:ParamSearch, (:param_space, :param_range, :param_search, :param_plateau)),
    (:Sensitivity, (:sensitivity_grid, :sensitivity_rebalancing, :planning_lumpsum_vs_dca, :series_leverage,
                    :sensitivity_leverage)),
)

for (m, fs) in _MODULE_EXPORTS
    for f in fs
        @eval const $f = $m.$f
        @eval export $f
    end
end

# Zufallszustand der C-Bibliothek slc (src/slib.jl)
const simlev_seed = SLib.simlev_seed
export simlev_seed

# set_seed/rng_kind (Nachbildung von R's Zufall, RRng) sind seit 1.0.0 entfallen
export tax_tariff, tax_tariff_compare, SimLevSummary, format_summary
# Bausteine für simulation() (sim_blocks.jl)
export sim_costs, dca_plan, rebalance_plan, split_rule, tax_profile, income_rate, income_tariff, harvest_rule,
       funds_costs
# Fonds-Wrapper (wrapper.jl)
export wrapper_config, wrapper_nav
