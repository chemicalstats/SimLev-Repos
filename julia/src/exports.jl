# Exporte der Erweiterungsmodule: die Funktionen der R-Exporte (r/NAMESPACE)
# stehen nach `using SimLev` direkt zur Verfügung.

const _MODULE_EXPORTS = (
    # KON Konstruktion
    (:DataPrep, (:series_align, :series_check, :series_align_macro, :series_convert_currency, :series_deflate,
                 :series_splice, :series_roles)),
    (:Backcast, (:backcast_fit, :backcast)),
    (:Indicators, (:series_trading_days,)),   # seit 1.6.6
    (:Planning, (:series_shift_return,)),
    (:Sensitivity, (:series_leverage,)),
    # IDX Indexreihen
    (:DataPrep, (:index_total_return,)),
    (:Bonds, (:index_bond, :index_money_market, :index_currency_hedged)),
    # IND Indikatoren und Signale
    (:Signals, (:signal_sma, :signal_ema, :signal_crossover, :signal_momentum, :signal_drawdown, :signal_volatility,
                :signal_combine, :signal_threshold, :signal_cross)),
    (:Indicators, (:indicator_adx, :indicator_aroon, :indicator_atr, :indicator_bands, :indicator_cci,
                   :indicator_connors_rsi, :indicator_correlation, :indicator_distance, :indicator_drawdown,
                   :indicator_efficiency, :indicator_ichimoku, :indicator_ma, :indicator_macd, :indicator_quantile,
                   :indicator_regression, :indicator_roc, :indicator_rolling, :indicator_rsi, :indicator_sar,
                   :indicator_schaff, :indicator_sharpe, :indicator_stochastic, :indicator_stop, :indicator_trix,
                   :indicator_tsi, :indicator_volatility)),   # seit 1.6.6
    (:Indicators, (:indicator_adaptive_ma, :indicator_cog, :indicator_filter, :indicator_trend_mode)),   # 1.6.6, Ehlers-Funktionen
    (:Indicators, (:indicator_persistence, :indicator_turbulence, :indicator_variance_ratio)),   # 1.6.6, Persistenz
    (:Tactical, (:signal_state, :momentum_score)),
    (:AnalysisTests, (:signal_analysis,)),
    # SIM Simulation
    (:DataPrep, (:strategy_from_weights,)),
    # AUS Auswertung fertiger Ergebnisse
    (:Withdrawal, (:result_index,)),
    (:DeepAnalysis, (:result_analysis,)),
    (:AnalysisTests, (:result_heatmap,)),
    # TAK Taktik
    (:Tactical, (:tactical_rules, :tactical_rotation, :tactical_target_volatility, :tactical_conditional_volatility,
                 :tactical_glidepath, :tactical_blend, :tactical_simulation)),
    # BOO Bootstrap
    (:Bootstrap, (:bootstrap_config, :bootstrap_block_length, :bootstrap, :bootstrap_validate, :bootstrap_data,
                  :bootstrap_probability)),
    (:Planning, (:bootstrap_pooled,)),
    # ENT Entnahme
    (:Withdrawal, (:withdrawal_rule, :withdrawal_cohorts, :withdrawal_paths, :withdrawal_perfect_rate,
                   :withdrawal_simulation, :withdrawal_max_rate, :withdrawal_horizon)),
    # PLA Planung
    (:Planning, (:planning_goal,)),
    (:Sensitivity, (:planning_lumpsum_vs_dca,)),
    # POR Portfolio
    (:DataPrep, (:portfolio_template,)),
    (:Scenarios, (:view_mean, :view_prob, :view_vol, :view_cor, :view_rank, :scenario_entropy_pooling)),
    (:Optimize, (:portfolio_optimize, :portfolio_frontier, :portfolio_rolling, :portfolio_risk_contributions,
                 :portfolio_cpcv)),
    (:Planning, (:portfolio_returns,)),
    # ABH Abhängigkeit
    (:Dependence, (:copula_fit, :tail_dependence, :dependence_dcc, :dependence_analysis, :quantile_regression,
                   :tail_regression, :tail_covar, :dependence_validate)),
    (:Vine, (:copula_vine_fit,)),   # seit 1.6.6
    (:Scenarios, (:scenario_copula,)),
    # REG Regime
    (:Dependence, (:regime_subset,)),
    (:Regimes, (:regime_hmm, :regime_states)),
    # SZE Szenarien
    (:Scenarios, (:scenario_risk, :scenario_crisis)),
    # UEB Überanpassung, Sharpe-Tests, Parametersuche
    (:AnalysisTests, (:sharpe_test, :overfit_reality_check, :sharpe_min_track_record)),
    (:Overfitting, (:overfit_pbo, :sharpe_probabilistic, :sharpe_deflated, :overfit_walk_forward, :param_bootstrap,
                    :sharpe_haircut)),
    (:ParamSearch, (:param_space, :param_range, :param_search, :param_plateau)),
    # STU Studien und Sensitivität
    (:Bootstrap, (:bootstrap_study_metrics, :bootstrap_study)),
    (:Sensitivity, (:sensitivity_grid, :sensitivity_rebalancing, :sensitivity_leverage)),
)

for (m, fs) in _MODULE_EXPORTS
    for f in fs
        @eval const $f = $m.$f
        @eval export $f
    end
end

# Weitere Exporte in Blöcken je Bereich (register/exporte.tsv)
# GZU Zufall: Zufallszustand der C-Bibliothek slc (src/slib.jl); set_seed/rng_kind (Nachbildung von R's Zufall, RRng)
# sind seit 1.0.0 entfallen
const simlev_seed = SLib.simlev_seed
export simlev_seed
# SIM Simulation: Steuertarif und Bausteine für simulation() (sim_blocks.jl)
export tax_tariff, tax_tariff_compare
export sim_costs, rebalance_plan, split_rule, tax_profile, income_rate, income_tariff, harvest_rule, funds_costs
# AUS Auswertung fertiger Ergebnisse
export SimLevSummary, format_summary
# PLA Planung: Sparplan für simulation() (sim_blocks.jl)
export dca_plan
# WRA Wrapper: Fonds-Wrapper (sim_wrapper.jl)
export wrapper_config, wrapper_nav
