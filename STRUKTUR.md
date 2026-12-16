# Struktur: Zuordnung R / Python / Julia

Diese Datei ist erzeugt; nicht von Hand ändern.

- **Erzeugt** mit `tests/schnittstelle/run.py` (Auszüge `api_r.R`, `api_py.py`, `api_jl.jl`, Vergleich `compare_api.py`, diese Datei `make_struktur.py`) aus `tests/schnittstelle/api.json`.
- **Stand:** 2026-12-13.
- **Umfang:** R 157 Exporte und 84 S3-Methoden, Python 160 Funktionen und 81 Methoden, Julia 170 Funktionen und 81 Methoden.
- **Zuordnung:** R `a.b` → `a_b`; S3-Methode `<generic>.<Klasse>` → Python `<Klasse>.<generic>` (print über `.print` bzw. `.format`), Julia registrierte Methode (`show`, `r_summary`, `r_plot`). Regeln: `python/DEVELOPING.md`, `julia/DEVELOPING.md`.
- **Abweichungen** der Argumente und Standardwerte meldet `compare_api.py`; bekannte stehen in `tests/schnittstelle/known_differences.tsv`.
- Dateien relativ zu `r/R/`, `python/simlev/` bzw. `julia/src/`.

## Ordnung: Bereiche, Schichten, Stufen

Jede Datei hat einen Bereich (dreistelliges Kürzel im Dateinamen, Bau-Tabelle `core/dateien.tsv`, je Einheit `register/einheiten.tsv`) und eine Schicht. Geprüft mit `tests/werkzeuge/ordnung/karte_pruefen.py`: je Datei ein Paar Bereich/Schicht, Schichtregel, Frost; mit `--stufen` die Stufenrichtung.

| Schicht | Name | Dateien |
|---|---|---|
| K | Kern | `core/` außer `cabi_*`: Bibliothek slc (`slc.h`, `slc_<ber>_*`), Kopfkerne `slk_<ber>_*.h` |
| B | Bindung | `core/cabi_<ber>.cpp` (C-ABI für Julia), `r/src/b_<ber>.cpp`, `python/src/_ext_<ber>.cpp`, `julia/src/b_<ber>.jl` und Julia-Funktionen mit `ccall` |
| H | Hülle | `r/R/*.R`, `python/simlev/**/*.py`, übrige `julia/src/**/*.jl` |

**Schichtregel:** Hülle → Bindung → Kern, nie zurück (der Kern ruft keine Bindung und keine Hülle, die Bindung keine Hülle); ausgenommen sind Ziele im Wirtsrahmen IHO (Host-Makros und -Typen, die die Bindung für die Kopfkerne festlegt).

| Stufe | Rolle | Bereiche |
|---|---|---|
| -1 | Wirtsrahmen | IHO, GKX |
| 0 | Grundlagen | GEL, GPA, GNU, GFE, GSP, GLA, GOP, GKA, GRE, GZU, GFM |
| 0,5 | Grundlagen: Modelle, Regelinterpreter | GMO, GRX |
| 1 | Daten | KON, IDX, IND |
| 2 | Engine | SIM |
| 3 | Auswertung | AUS |
| 4 | Fachbereiche | BOO, ABH, REG, POR, TAK, ENT, PLA, SZE, UEB, STU, WRA, DSH |
| 5 | Infrastruktur | IPR, IAU, ILS, IRN, IGE, IBA, PRN |

**Stufenrichtung:** Ein Bereich benutzt nur Bereiche derselben oder einer inneren (kleineren) Stufe: Aufrufe und Einbindungen im Kern, Einbindungen und Aufrufe der Bindungen, Importe, `include`/`using` und Aufrufe über Modulgrenzen in den Hüllen. Bereiche derselben Stufe dürfen einander benutzen. Ausgenommen (Tabelle `tests/werkzeuge/ordnung/stufenrichtung_erlaubt.tsv`):

- jeder Bereich → IPR: Infrastruktur Prüfen und Melden (Eingabeprüfung, Meldungstexte, R-Typen und Umgebung der Ports): von jeder Stufe benutzbar, von der Stufenrichtung ausgenommen
- jeder Bereich → IRN: Infrastruktur R-Nachbildungen der Ports (Zahlformat, Sortierung, Statistik, lineare Algebra): von jeder Stufe benutzbar, von der Stufenrichtung ausgenommen
- jeder Bereich → IAU: Infrastruktur Ausgabe (SVG-Grafik, Datumsausgabe): von jeder Stufe benutzbar, von der Stufenrichtung ausgenommen
- jeder Bereich → ILS: Infrastruktur Laufsteuerung (Parallelität, Meldungsstrom, Threadgrenze): von jeder Stufe benutzbar, von der Stufenrichtung ausgenommen

## Öffentliche Funktionen (R-Exporte) (157)

| Name R | Datei R | Name Python | Datei Python | Name Julia | Datei Julia |
|---|---|---|---|---|---|
| `copula_fit` | `abh_dependence.R` | `copula_fit` | `_abh_dependence.py` | `copula_fit` | `abh_dependence.jl` |
| `dependence_analysis` | `abh_dependence.R` | `dependence_analysis` | `_abh_dependence.py` | `dependence_analysis` | `abh_dependence.jl` |
| `dependence_dcc` | `abh_dependence.R` | `dependence_dcc` | `_abh_dependence.py` | `dependence_dcc` | `abh_dependence.jl` |
| `dependence_validate` | `abh_dependence.R` | `dependence_validate` | `_abh_dependence.py` | `dependence_validate` | `abh_dependence.jl` |
| `quantile_regression` | `abh_dependence.R` | `quantile_regression` | `_abh_dependence.py` | `quantile_regression` | `abh_dependence.jl` |
| `tail_covar` | `abh_dependence.R` | `tail_covar` | `_abh_dependence.py` | `tail_covar` | `abh_dependence.jl` |
| `tail_dependence` | `abh_dependence.R` | `tail_dependence` | `_abh_dependence.py` | `tail_dependence` | `abh_dependence.jl` |
| `tail_regression` | `abh_dependence.R` | `tail_regression` | `_abh_dependence.py` | `tail_regression` | `abh_dependence.jl` |
| `scenario_copula` | `abh_scenarios.R` | `scenario_copula` | `_abh_scenarios.py` | `scenario_copula` | `abh_scenarios.jl` |
| `copula_vine_fit` | `abh_vine.R` | `copula_vine_fit` | `_abh_vine.py` | `copula_vine_fit` | `abh_vine.jl` |
| `result_heatmap` | `aus_analysis_tests.R` | `result_heatmap` | `_aus_analysis_tests.py` | `result_heatmap` | `aus_analysis_tests.jl` |
| `result_analysis` | `aus_deep_analysis.R` | `result_analysis` | `_aus_deep_analysis.py` | `result_analysis` | `aus_deep_analysis.jl` |
| `result_index` | `aus_withdrawal.R` | `result_index` | `_aus_withdrawal.py` | `result_index` | `aus_withdrawal.jl` |
| `bootstrap` | `boo_bootstrap.R` | `bootstrap` | `_boo_bootstrap.py` | `bootstrap` | `boo_bootstrap.jl` |
| `bootstrap_block_length` | `boo_bootstrap.R` | `bootstrap_block_length` | `_boo_bootstrap.py` | `bootstrap_block_length` | `boo_bootstrap.jl` |
| `bootstrap_config` | `boo_bootstrap.R` | `bootstrap_config` | `_boo_bootstrap.py` | `bootstrap_config` | `boo_bootstrap.jl` |
| `bootstrap_data` | `boo_bootstrap.R` | `bootstrap_data` | `_boo_bootstrap.py` | `bootstrap_data` | `boo_bootstrap.jl` |
| `bootstrap_probability` | `boo_bootstrap.R` | `bootstrap_probability` | `_boo_bootstrap.py` | `bootstrap_probability` | `boo_bootstrap.jl` |
| `bootstrap_validate` | `boo_bootstrap.R` | `bootstrap_validate` | `_boo_bootstrap.py` | `bootstrap_validate` | `boo_bootstrap.jl` |
| `bootstrap_pooled` | `boo_planning.R` | `bootstrap_pooled` | `_boo_planning.py` | `bootstrap_pooled` | `boo_planning.jl` |
| `export_dashboard` | `dsh_plot_dashboard.R` | `export_dashboard` | `__init__.py` | `export_dashboard` | `dsh_dashboard.jl` |
| `withdrawal_cohorts` | `ent_withdrawal.R` | `withdrawal_cohorts` | `_ent_withdrawal.py` | `withdrawal_cohorts` | `ent_withdrawal.jl` |
| `withdrawal_horizon` | `ent_withdrawal.R` | `withdrawal_horizon` | `_ent_withdrawal.py` | `withdrawal_horizon` | `ent_withdrawal.jl` |
| `withdrawal_max_rate` | `ent_withdrawal.R` | `withdrawal_max_rate` | `_ent_withdrawal.py` | `withdrawal_max_rate` | `ent_withdrawal.jl` |
| `withdrawal_paths` | `ent_withdrawal.R` | `withdrawal_paths` | `_ent_withdrawal.py` | `withdrawal_paths` | `ent_withdrawal.jl` |
| `withdrawal_perfect_rate` | `ent_withdrawal.R` | `withdrawal_perfect_rate` | `_ent_withdrawal.py` | `withdrawal_perfect_rate` | `ent_withdrawal.jl` |
| `withdrawal_rule` | `ent_withdrawal.R` | `withdrawal_rule` | `_ent_withdrawal.py` | `withdrawal_rule` | `ent_withdrawal.jl` |
| `withdrawal_simulation` | `ent_withdrawal.R` | `withdrawal_simulation` | `_ent_withdrawal.py` | `withdrawal_simulation` | `ent_withdrawal.jl` |
| `simlev_seed` | `gzu_slc.R` | `simlev_seed` | `_gzu_lib.py` | `simlev_seed` | `gzu_slib.jl` |
| `index_bond` | `idx_bonds.R` | `index_bond` | `_idx_bonds.py` | `index_bond` | `idx_bonds.jl` |
| `index_currency_hedged` | `idx_bonds.R` | `index_currency_hedged` | `_idx_bonds.py` | `index_currency_hedged` | `idx_bonds.jl` |
| `index_money_market` | `idx_bonds.R` | `index_money_market` | `_idx_bonds.py` | `index_money_market` | `idx_bonds.jl` |
| `index_total_return` | `idx_data_prep.R` | `index_total_return` | `_idx_data_prep.py` | `index_total_return` | `idx_data_prep.jl` |
| `signal_analysis` | `ind_analysis_tests.R` | `signal_analysis` | `_ind_analysis_tests.py` | `signal_analysis` | `ind_analysis_tests.jl` |
| `indicator_adx` | `ind_indicators.R` | `indicator_adx` | `_ind_indicators.py` | `indicator_adx` | `ind_indicators.jl` |
| `indicator_aroon` | `ind_indicators.R` | `indicator_aroon` | `_ind_indicators.py` | `indicator_aroon` | `ind_indicators.jl` |
| `indicator_atr` | `ind_indicators.R` | `indicator_atr` | `_ind_indicators.py` | `indicator_atr` | `ind_indicators.jl` |
| `indicator_bands` | `ind_indicators.R` | `indicator_bands` | `_ind_indicators.py` | `indicator_bands` | `ind_indicators.jl` |
| `indicator_cci` | `ind_indicators.R` | `indicator_cci` | `_ind_indicators.py` | `indicator_cci` | `ind_indicators.jl` |
| `indicator_connors_rsi` | `ind_indicators.R` | `indicator_connors_rsi` | `_ind_indicators.py` | `indicator_connors_rsi` | `ind_indicators.jl` |
| `indicator_correlation` | `ind_indicators.R` | `indicator_correlation` | `_ind_indicators.py` | `indicator_correlation` | `ind_indicators.jl` |
| `indicator_distance` | `ind_indicators.R` | `indicator_distance` | `_ind_indicators.py` | `indicator_distance` | `ind_indicators.jl` |
| `indicator_drawdown` | `ind_indicators.R` | `indicator_drawdown` | `_ind_indicators.py` | `indicator_drawdown` | `ind_indicators.jl` |
| `indicator_efficiency` | `ind_indicators.R` | `indicator_efficiency` | `_ind_indicators.py` | `indicator_efficiency` | `ind_indicators.jl` |
| `indicator_ichimoku` | `ind_indicators.R` | `indicator_ichimoku` | `_ind_indicators.py` | `indicator_ichimoku` | `ind_indicators.jl` |
| `indicator_ma` | `ind_indicators.R` | `indicator_ma` | `_ind_indicators.py` | `indicator_ma` | `ind_indicators.jl` |
| `indicator_macd` | `ind_indicators.R` | `indicator_macd` | `_ind_indicators.py` | `indicator_macd` | `ind_indicators.jl` |
| `indicator_quantile` | `ind_indicators.R` | `indicator_quantile` | `_ind_indicators.py` | `indicator_quantile` | `ind_indicators.jl` |
| `indicator_regression` | `ind_indicators.R` | `indicator_regression` | `_ind_indicators.py` | `indicator_regression` | `ind_indicators.jl` |
| `indicator_roc` | `ind_indicators.R` | `indicator_roc` | `_ind_indicators.py` | `indicator_roc` | `ind_indicators.jl` |
| `indicator_rolling` | `ind_indicators.R` | `indicator_rolling` | `_ind_indicators.py` | `indicator_rolling` | `ind_indicators.jl` |
| `indicator_rsi` | `ind_indicators.R` | `indicator_rsi` | `_ind_indicators.py` | `indicator_rsi` | `ind_indicators.jl` |
| `indicator_sar` | `ind_indicators.R` | `indicator_sar` | `_ind_indicators.py` | `indicator_sar` | `ind_indicators.jl` |
| `indicator_schaff` | `ind_indicators.R` | `indicator_schaff` | `_ind_indicators.py` | `indicator_schaff` | `ind_indicators.jl` |
| `indicator_sharpe` | `ind_indicators.R` | `indicator_sharpe` | `_ind_indicators.py` | `indicator_sharpe` | `ind_indicators.jl` |
| `indicator_stochastic` | `ind_indicators.R` | `indicator_stochastic` | `_ind_indicators.py` | `indicator_stochastic` | `ind_indicators.jl` |
| `indicator_stop` | `ind_indicators.R` | `indicator_stop` | `_ind_indicators.py` | `indicator_stop` | `ind_indicators.jl` |
| `indicator_trix` | `ind_indicators.R` | `indicator_trix` | `_ind_indicators.py` | `indicator_trix` | `ind_indicators.jl` |
| `indicator_tsi` | `ind_indicators.R` | `indicator_tsi` | `_ind_indicators.py` | `indicator_tsi` | `ind_indicators.jl` |
| `indicator_volatility` | `ind_indicators.R` | `indicator_volatility` | `_ind_indicators.py` | `indicator_volatility` | `ind_indicators.jl` |
| `indicator_adaptive_ma` | `ind_indicators_ehlers.R` | `indicator_adaptive_ma` | `_ind_indicators_ehlers.py` | `indicator_adaptive_ma` | `ind_indicators_ehlers.jl` |
| `indicator_cog` | `ind_indicators_ehlers.R` | `indicator_cog` | `_ind_indicators_ehlers.py` | `indicator_cog` | `ind_indicators_ehlers.jl` |
| `indicator_filter` | `ind_indicators_ehlers.R` | `indicator_filter` | `_ind_indicators_ehlers.py` | `indicator_filter` | `ind_indicators_ehlers.jl` |
| `indicator_trend_mode` | `ind_indicators_ehlers.R` | `indicator_trend_mode` | `_ind_indicators_ehlers.py` | `indicator_trend_mode` | `ind_indicators_ehlers.jl` |
| `indicator_persistence` | `ind_indicators_persistence.R` | `indicator_persistence` | `_ind_indicators_persistence.py` | `indicator_persistence` | `ind_indicators_persistence.jl` |
| `indicator_turbulence` | `ind_indicators_persistence.R` | `indicator_turbulence` | `_ind_indicators_persistence.py` | `indicator_turbulence` | `ind_indicators_persistence.jl` |
| `indicator_variance_ratio` | `ind_indicators_persistence.R` | `indicator_variance_ratio` | `_ind_indicators_persistence.py` | `indicator_variance_ratio` | `ind_indicators_persistence.jl` |
| `signal_combine` | `ind_signals.R` | `signal_combine` | `_ind_signals.py` | `signal_combine` | `ind_signals.jl` |
| `signal_cross` | `ind_signals.R` | `signal_cross` | `_ind_signals.py` | `signal_cross` | `ind_signals.jl` |
| `signal_crossover` | `ind_signals.R` | `signal_crossover` | `_ind_signals.py` | `signal_crossover` | `ind_signals.jl` |
| `signal_drawdown` | `ind_signals.R` | `signal_drawdown` | `_ind_signals.py` | `signal_drawdown` | `ind_signals.jl` |
| `signal_ema` | `ind_signals.R` | `signal_ema` | `_ind_signals.py` | `signal_ema` | `ind_signals.jl` |
| `signal_momentum` | `ind_signals.R` | `signal_momentum` | `_ind_signals.py` | `signal_momentum` | `ind_signals.jl` |
| `signal_sma` | `ind_signals.R` | `signal_sma` | `_ind_signals.py` | `signal_sma` | `ind_signals.jl` |
| `signal_threshold` | `ind_signals.R` | `signal_threshold` | `_ind_signals.py` | `signal_threshold` | `ind_signals.jl` |
| `signal_volatility` | `ind_signals.R` | `signal_volatility` | `_ind_signals.py` | `signal_volatility` | `ind_signals.jl` |
| `momentum_score` | `ind_tactical.R` | `momentum_score` | `_ind_tactical.py` | `momentum_score` | `ind_tactical.jl` |
| `signal_state` | `ind_tactical.R` | `signal_state` | `_ind_tactical.py` | `signal_state` | `ind_tactical.jl` |
| `backcast` | `kon_backcast.R` | `backcast` | `_kon_backcast.py` | `backcast` | `kon_backcast.jl` |
| `backcast_fit` | `kon_backcast.R` | `backcast_fit` | `_kon_backcast.py` | `backcast_fit` | `kon_backcast.jl` |
| `series_align` | `kon_data_prep.R` | `series_align` | `_kon_data_prep.py` | `series_align` | `kon_data_prep.jl` |
| `series_align_macro` | `kon_data_prep.R` | `series_align_macro` | `_kon_data_prep.py` | `series_align_macro` | `kon_data_prep.jl` |
| `series_check` | `kon_data_prep.R` | `series_check` | `_kon_data_prep.py` | `series_check` | `kon_data_prep.jl` |
| `series_convert_currency` | `kon_data_prep.R` | `series_convert_currency` | `_kon_data_prep.py` | `series_convert_currency` | `kon_data_prep.jl` |
| `series_deflate` | `kon_data_prep.R` | `series_deflate` | `_kon_data_prep.py` | `series_deflate` | `kon_data_prep.jl` |
| `series_roles` | `kon_data_prep.R` | `series_roles` | `_kon_data_prep.py` | `series_roles` | `kon_data_prep.jl` |
| `series_splice` | `kon_data_prep.R` | `series_splice` | `_kon_data_prep.py` | `series_splice` | `kon_data_prep.jl` |
| `series_trading_days` | `kon_indicators.R` | `series_trading_days` | `_kon_indicators.py` | `series_trading_days` | `kon_indicators.jl` |
| `series_shift_return` | `kon_planning.R` | `series_shift_return` | `_kon_planning.py` | `series_shift_return` | `kon_planning.jl` |
| `series_leverage` | `kon_sensitivity.R` | `series_leverage` | `_kon_sensitivity.py` | `series_leverage` | `kon_sensitivity.jl` |
| `planning_goal` | `pla_planning.R` | `planning_goal` | `_pla_planning.py` | `planning_goal` | `pla_planning.jl` |
| `planning_lumpsum_vs_dca` | `pla_sensitivity.R` | `planning_lumpsum_vs_dca` | `_pla_sensitivity.py` | `planning_lumpsum_vs_dca` | `pla_sensitivity.jl` |
| `dca_plan` | `pla_sim_blocks.R` | `dca_plan` | `_pla_sim_blocks.py` | `dca_plan` | `pla_sim_blocks.jl` |
| `portfolio_template` | `por_data_prep.R` | `portfolio_template` | `_por_data_prep.py` | `portfolio_template` | `por_data_prep.jl` |
| `portfolio_cpcv` | `por_optimize.R` | `portfolio_cpcv` | `_por_optimize.py` | `portfolio_cpcv` | `por_optimize.jl` |
| `portfolio_frontier` | `por_optimize.R` | `portfolio_frontier` | `_por_optimize.py` | `portfolio_frontier` | `por_optimize.jl` |
| `portfolio_optimize` | `por_optimize.R` | `portfolio_optimize` | `_por_optimize.py` | `portfolio_optimize` | `por_optimize.jl` |
| `portfolio_risk_contributions` | `por_optimize.R` | `portfolio_risk_contributions` | `_por_optimize.py` | `portfolio_risk_contributions` | `por_optimize.jl` |
| `portfolio_rolling` | `por_optimize.R` | `portfolio_rolling` | `_por_optimize.py` | `portfolio_rolling` | `por_optimize.jl` |
| `portfolio_returns` | `por_planning.R` | `portfolio_returns` | `_por_planning.py` | `portfolio_returns` | `por_planning.jl` |
| `scenario_entropy_pooling` | `por_scenarios.R` | `scenario_entropy_pooling` | `_por_scenarios.py` | `scenario_entropy_pooling` | `por_scenarios.jl` |
| `view_cor` | `por_scenarios.R` | `view_cor` | `_por_scenarios.py` | `view_cor` | `por_scenarios.jl` |
| `view_mean` | `por_scenarios.R` | `view_mean` | `_por_scenarios.py` | `view_mean` | `por_scenarios.jl` |
| `view_prob` | `por_scenarios.R` | `view_prob` | `_por_scenarios.py` | `view_prob` | `por_scenarios.jl` |
| `view_rank` | `por_scenarios.R` | `view_rank` | `_por_scenarios.py` | `view_rank` | `por_scenarios.jl` |
| `view_vol` | `por_scenarios.R` | `view_vol` | `_por_scenarios.py` | `view_vol` | `por_scenarios.jl` |
| `regime_subset` | `reg_dependence.R` | `regime_subset` | `_reg_dependence.py` | `regime_subset` | `reg_dependence.jl` |
| `regime_hmm` | `reg_regimes.R` | `regime_hmm` | `_reg_regimes.py` | `regime_hmm` | `reg_regimes.jl` |
| `regime_states` | `reg_regimes.R` | `regime_states` | `_reg_regimes.py` | `regime_states` | `reg_regimes.jl` |
| `asset_config` | `sim_asset_config.R` | `asset_config` | `_sim_config.py` | `asset_config` | `sim_config.jl` |
| `funds_costs` | `sim_blocks.R` | `funds_costs` | `_sim_blocks.py` | `funds_costs` | `sim_blocks.jl` |
| `harvest_rule` | `sim_blocks.R` | `harvest_rule` | `_sim_blocks.py` | `harvest_rule` | `sim_blocks.jl` |
| `income_rate` | `sim_blocks.R` | `income_rate` | `_sim_blocks.py` | `income_rate` | `sim_blocks.jl` |
| `income_tariff` | `sim_blocks.R` | `income_tariff` | `_sim_blocks.py` | `income_tariff` | `sim_blocks.jl` |
| `rebalance_plan` | `sim_blocks.R` | `rebalance_plan` | `_sim_blocks.py` | `rebalance_plan` | `sim_blocks.jl` |
| `sim_costs` | `sim_blocks.R` | `sim_costs` | `_sim_blocks.py` | `sim_costs` | `sim_blocks.jl` |
| `split_rule` | `sim_blocks.R` | `split_rule` | `_sim_blocks.py` | `split_rule` | `sim_blocks.jl` |
| `tax_profile` | `sim_blocks.R` | `tax_profile` | `_sim_blocks.py` | `tax_profile` | `sim_blocks.jl` |
| `rebalance_trigger` | `sim_compute_rebal_trigger.R` | `rebalance_trigger` | `_sim_trigger.py` | `rebalance_trigger` | `sim_trigger.jl` |
| `strategy_from_weights` | `sim_data_prep.R` | `strategy_from_weights` | `_sim_data_prep.py` | `strategy_from_weights` | `sim_data_prep.jl` |
| `simulation` | `sim_simulation.R` | `simulation` | `_sim_simulation.py` | `simulation` | `sim_evaluate.jl` |
| `create_strategy` | `sim_strategy.R` | `create_strategy` | `_sim_config.py` | `create_strategy` | `sim_config.jl` |
| `strategy_add_asset` | `sim_strategy.R` | `strategy_add_asset` | `_sim_config.py` | `strategy_add_asset` | `sim_config.jl` |
| `strategy_remove_asset` | `sim_strategy.R` | `strategy_remove_asset` | `_sim_config.py` | `strategy_remove_asset` | `sim_config.jl` |
| `strategy_update_asset` | `sim_strategy.R` | `strategy_update_asset` | `_sim_config.py` | `strategy_update_asset` | `sim_config.jl` |
| `strategy_validate` | `sim_strategy.R` | `strategy_validate` | `_sim_config.py` | `strategy_validate` | `sim_config.jl` |
| `tax_tariff` | `sim_tax_tariff.R` | `tax_tariff` | `_sim_tax_tariff.py` | `tax_tariff` | `sim_tax_tariff.jl` |
| `tax_tariff_compare` | `sim_tax_tariff.R` | `tax_tariff_compare` | `_sim_tax_tariff.py` | `tax_tariff_compare` | `sim_tax_tariff.jl` |
| `bootstrap_study` | `stu_bootstrap.R` | `bootstrap_study` | `_stu_bootstrap.py` | `bootstrap_study` | `stu_bootstrap.jl` |
| `bootstrap_study_metrics` | `stu_bootstrap.R` | `bootstrap_study_metrics` | `_stu_bootstrap.py` | `bootstrap_study_metrics` | `stu_bootstrap.jl` |
| `sensitivity_grid` | `stu_sensitivity.R` | `sensitivity_grid` | `_stu_sensitivity.py` | `sensitivity_grid` | `stu_sensitivity.jl` |
| `sensitivity_leverage` | `stu_sensitivity.R` | `sensitivity_leverage` | `_stu_sensitivity.py` | `sensitivity_leverage` | `stu_sensitivity.jl` |
| `sensitivity_rebalancing` | `stu_sensitivity.R` | `sensitivity_rebalancing` | `_stu_sensitivity.py` | `sensitivity_rebalancing` | `stu_sensitivity.jl` |
| `scenario_crisis` | `sze_scenarios.R` | `scenario_crisis` | `_sze_scenarios.py` | `scenario_crisis` | `sze_scenarios.jl` |
| `scenario_risk` | `sze_scenarios.R` | `scenario_risk` | `_sze_scenarios.py` | `scenario_risk` | `sze_scenarios.jl` |
| `tactical_blend` | `tak_tactical.R` | `tactical_blend` | `_tak_tactical.py` | `tactical_blend` | `tak_tactical.jl` |
| `tactical_conditional_volatility` | `tak_tactical.R` | `tactical_conditional_volatility` | `_tak_tactical.py` | `tactical_conditional_volatility` | `tak_tactical.jl` |
| `tactical_glidepath` | `tak_tactical.R` | `tactical_glidepath` | `_tak_tactical.py` | `tactical_glidepath` | `tak_tactical.jl` |
| `tactical_rotation` | `tak_tactical.R` | `tactical_rotation` | `_tak_tactical.py` | `tactical_rotation` | `tak_tactical.jl` |
| `tactical_rules` | `tak_tactical.R` | `tactical_rules` | `_tak_tactical.py` | `tactical_rules` | `tak_tactical.jl` |
| `tactical_simulation` | `tak_tactical.R` | `tactical_simulation` | `_tak_tactical.py` | `tactical_simulation` | `tak_tactical.jl` |
| `tactical_target_volatility` | `tak_tactical.R` | `tactical_target_volatility` | `_tak_tactical.py` | `tactical_target_volatility` | `tak_tactical.jl` |
| `overfit_reality_check` | `ueb_analysis_tests.R` | `overfit_reality_check` | `_ueb_analysis_tests.py` | `overfit_reality_check` | `ueb_analysis_tests.jl` |
| `sharpe_min_track_record` | `ueb_analysis_tests.R` | `sharpe_min_track_record` | `_ueb_analysis_tests.py` | `sharpe_min_track_record` | `ueb_analysis_tests.jl` |
| `sharpe_test` | `ueb_analysis_tests.R` | `sharpe_test` | `_ueb_analysis_tests.py` | `sharpe_test` | `ueb_analysis_tests.jl` |
| `overfit_pbo` | `ueb_overfitting.R` | `overfit_pbo` | `_ueb_overfitting.py` | `overfit_pbo` | `ueb_overfitting.jl` |
| `overfit_walk_forward` | `ueb_overfitting.R` | `overfit_walk_forward` | `_ueb_overfitting.py` | `overfit_walk_forward` | `ueb_overfitting.jl` |
| `param_bootstrap` | `ueb_overfitting.R` | `param_bootstrap` | `_ueb_overfitting.py` | `param_bootstrap` | `ueb_overfitting.jl` |
| `sharpe_deflated` | `ueb_overfitting.R` | `sharpe_deflated` | `_ueb_overfitting.py` | `sharpe_deflated` | `ueb_overfitting.jl` |
| `sharpe_haircut` | `ueb_overfitting.R` | `sharpe_haircut` | `_ueb_overfitting.py` | `sharpe_haircut` | `ueb_overfitting.jl` |
| `sharpe_probabilistic` | `ueb_overfitting.R` | `sharpe_probabilistic` | `_ueb_overfitting.py` | `sharpe_probabilistic` | `ueb_overfitting.jl` |
| `param_plateau` | `ueb_param_search.R` | `param_plateau` | `_ueb_param_search.py` | `param_plateau` | `ueb_param_search.jl` |
| `param_range` | `ueb_param_search.R` | `param_range` | `_ueb_param_search.py` | `param_range` | `ueb_param_search.jl` |
| `param_search` | `ueb_param_search.R` | `param_search` | `_ueb_param_search.py` | `param_search` | `ueb_param_search.jl` |
| `param_space` | `ueb_param_search.R` | `param_space` | `_ueb_param_search.py` | `param_space` | `ueb_param_search.jl` |
| `wrapper_config` | `wra_wrapper.R` | `wrapper_config` | `_wra_wrapper.py` | `wrapper_config` | `wra_wrapper.jl` |
| `wrapper_nav` | `wra_wrapper.R` | `wrapper_nav` | `_wra_wrapper.py` | `wrapper_nav` | `wra_wrapper.jl` |

## S3-Methoden (84)

| Name R | Datei R | Name Python | Datei Python | Name Julia | Datei Julia |
|---|---|---|---|---|---|
| `plot.SimLevCoVaR` | `abh_dependence.R` | `SimLevCoVaR.plot` | `_abh_dependence.py` | `r_plot(SimLevCoVaR)` | `abh_dependence.jl` |
| `plot.SimLevDependence` | `abh_dependence.R` | `SimLevDependence.plot` | `_abh_dependence.py` | `r_plot(SimLevDependence)` | `abh_dependence.jl` |
| `plot.SimLevTailRegression` | `abh_dependence.R` | `SimLevTailRegression.plot` | `_abh_dependence.py` | `r_plot(SimLevTailRegression)` | `abh_dependence.jl` |
| `print.SimLevCoVaR` | `abh_dependence.R` | `SimLevCoVaR.format` | `_abh_dependence.py` | `show(SimLevCoVaR)` | `abh_dependence.jl` |
| `print.SimLevDependence` | `abh_dependence.R` | `SimLevDependence.format` | `_abh_dependence.py` | `show(SimLevDependence)` | `abh_dependence.jl` |
| `print.SimLevTailRegression` | `abh_dependence.R` | `SimLevTailRegression.format` | `_abh_dependence.py` | `show(SimLevTailRegression)` | `abh_dependence.jl` |
| `print.SimLevVine` | `abh_vine.R` | `SimLevVine.format` | `_abh_vine.py` | `show(SimLevVine)` | `abh_vine.jl` |
| `summary.SimLevVine` | `abh_vine.R` | `SimLevVine.summary` | `_abh_vine.py` | `r_summary(SimLevVine)` | `abh_vine.jl` |
| `plot.SimLevHeatmap` | `aus_analysis_tests.R` | `SimLevHeatmap.plot` | `_aus_analysis_tests.py` | `r_plot(SimLevHeatmap)` | `aus_analysis_tests.jl` |
| `print.SimLevHeatmap` | `aus_analysis_tests.R` | `SimLevHeatmap.format` | `_aus_analysis_tests.py` | `show(SimLevHeatmap)` | `aus_analysis_tests.jl` |
| `plot.SimLevAnalysis` | `aus_deep_analysis.R` | `SimLevAnalysis.plot` | `_aus_deep_analysis.py` | `r_plot(SimLevAnalysis)` | `aus_deep_analysis.jl` |
| `print.SimLevAnalysis` | `aus_deep_analysis.R` | `SimLevAnalysis.format` | `_aus_deep_analysis.py` | `show(SimLevAnalysis)` | `aus_deep_analysis.jl` |
| `summary.SimLevAnalysis` | `aus_deep_analysis.R` | `SimLevAnalysis.summary` | `_aus_deep_analysis.py` | `r_summary(SimLevAnalysis)` | `aus_deep_analysis.jl` |
| `print.bootstrap_config` | `boo_bootstrap.R` | `BootstrapConfig.format` | `_boo_bootstrap.py` | `show(bootstrap_config)` | `boo_bootstrap.jl` |
| `print.bootstrap_result` | `boo_bootstrap.R` | `BootstrapResult.format` | `_boo_bootstrap.py` | `show(bootstrap_result)` | `boo_bootstrap.jl` |
| `plot.SimLevResult` | `dsh_plot_dashboard.R` | `SimLevResult.plot` | `_dsh_dashboard.py` | `r_plot(SimLevResult)` | `dsh_dashboard.jl` |
| `plot.SimLevWithdrawal` | `ent_withdrawal.R` | `SimLevWithdrawal.plot` | `_ent_withdrawal.py` | `r_plot(SimLevWithdrawal)` | `ent_withdrawal.jl` |
| `print.SimLevHorizon` | `ent_withdrawal.R` | `SimLevHorizon.format` | `_ent_withdrawal.py` | `show(SimLevHorizon)` | `ent_withdrawal.jl` |
| `print.SimLevWithdrawal` | `ent_withdrawal.R` | `SimLevWithdrawal.print` | `_ent_withdrawal.py` | `show(SimLevWithdrawal)` | `ent_withdrawal.jl` |
| `print.summary.SimLevWithdrawal` | `ent_withdrawal.R` | `SummarySimLevWithdrawal.format` | `_ent_withdrawal.py` | `show(summary.SimLevWithdrawal)` | `ent_withdrawal.jl` |
| `print.withdrawal_rule` | `ent_withdrawal.R` | `WithdrawalRule.format` | `_ent_withdrawal.py` | `show(withdrawal_rule)` | `ent_withdrawal.jl` |
| `summary.SimLevWithdrawal` | `ent_withdrawal.R` | `SimLevWithdrawal.summary` | `_ent_withdrawal.py` | `r_summary(SimLevWithdrawal)` | `ent_withdrawal.jl` |
| `plot.SimLevSignalAnalysis` | `ind_analysis_tests.R` | `SimLevSignalAnalysis.plot` | `_ind_analysis_tests.py` | `r_plot(SimLevSignalAnalysis)` | `ind_analysis_tests.jl` |
| `print.SimLevSignalAnalysis` | `ind_analysis_tests.R` | `SimLevSignalAnalysis.format` | `_ind_analysis_tests.py` | `show(SimLevSignalAnalysis)` | `ind_analysis_tests.jl` |
| `plot.SimLevBackcast` | `kon_backcast.R` | `SimLevBackcast.plot` | `_kon_backcast.py` | `r_plot(SimLevBackcast)` | `kon_backcast.jl` |
| `plot.SimLevBackcastFit` | `kon_backcast.R` | `SimLevBackcastFit.plot` | `_kon_backcast.py` | `r_plot(SimLevBackcastFit)` | `kon_backcast.jl` |
| `print.SimLevBackcast` | `kon_backcast.R` | `SimLevBackcast.format` | `_kon_backcast.py` | `show(SimLevBackcast)` | `kon_backcast.jl` |
| `print.SimLevBackcastFit` | `kon_backcast.R` | `SimLevBackcastFit.format` | `_kon_backcast.py` | `show(SimLevBackcastFit)` | `kon_backcast.jl` |
| `summary.SimLevBackcastFit` | `kon_backcast.R` | `SimLevBackcastFit.summary` | `_kon_backcast.py` | `r_summary(SimLevBackcastFit)` | `kon_backcast.jl` |
| `[.SimLevRoles` | `kon_data_prep.R` | – | – | – | – |
| `print.SimLevDataCheck` | `kon_data_prep.R` | `SimLevDataCheck.print` | `_kon_data_prep.py` | `show(SimLevDataCheck)` | `kon_data_prep.jl` |
| `plot.SimLevGoalPlan` | `pla_planning.R` | `SimLevGoalPlan.plot` | `_pla_planning.py` | `r_plot(SimLevGoalPlan)` | `pla_planning.jl` |
| `print.SimLevGoalPlan` | `pla_planning.R` | `SimLevGoalPlan.format` | `_pla_planning.py` | `show(SimLevGoalPlan)` | `pla_planning.jl` |
| `print.SimLevLumpSum` | `pla_sensitivity.R` | `SimLevLumpSum.print` | `_r/rlist.py` | `show(SimLevLumpSum)` | `pla_sensitivity.jl` |
| `print.SimLevDcaPlan` | `pla_sim_blocks.R` | `SimLevDcaPlan.format` | `_pla_sim_blocks.py` | `show(SimLevDcaPlan)` | `pla_sim_blocks.jl` |
| `plot.SimLevFrontier` | `por_optimize.R` | `SimLevFrontier.plot` | `_por_optimize.py` | `r_plot(SimLevFrontier)` | `por_optimize.jl` |
| `plot.SimLevOptimization` | `por_optimize.R` | `SimLevOptimization.plot` | `_por_optimize.py` | `r_plot(SimLevOptimization)` | `por_optimize.jl` |
| `print.SimLevCPCV` | `por_optimize.R` | `SimLevCPCV.format` | `_por_optimize.py` | `show(SimLevCPCV)` | `por_optimize.jl` |
| `print.SimLevFrontier` | `por_optimize.R` | `SimLevFrontier.format` | `_por_optimize.py` | `show(SimLevFrontier)` | `por_optimize.jl` |
| `print.SimLevOptimization` | `por_optimize.R` | `SimLevOptimization.format` | `_por_optimize.py` | `show(SimLevOptimization)` | `por_optimize.jl` |
| `plot.SimLevWeights` | `por_tactical.R` | `SimLevWeights.plot` | `_por_tactical.py` | `r_plot(SimLevWeights)` | `por_tactical.jl` |
| `print.SimLevWeights` | `por_tactical.R` | `SimLevWeights.format` | `_por_tactical.py` | `show(SimLevWeights)` | `por_tactical.jl` |
| `plot.SimLevHMM` | `reg_regimes.R` | `SimLevHMM.plot` | `_reg_regimes.py` | `r_plot(SimLevHMM)` | `reg_regimes.jl` |
| `print.SimLevHMM` | `reg_regimes.R` | `SimLevHMM.format` | `_reg_regimes.py` | `show(SimLevHMM)` | `reg_regimes.jl` |
| `print.asset_config` | `sim_asset_config.R` | `AssetConfig.print` | `_r/rlist.py` | `show(asset_config)` | `sim_config.jl` |
| `summary.asset_config` | `sim_asset_config.R` | `AssetConfig.summary` | `_sim_config.py` | `r_summary(asset_config)` | `sim_config.jl` |
| `print.SimLevFundsCosts` | `sim_blocks.R` | `SimLevFundsCosts.format` | `_sim_blocks.py` | `show(SimLevFundsCosts)` | `sim_blocks.jl` |
| `print.SimLevHarvestRule` | `sim_blocks.R` | `SimLevHarvestRule.format` | `_sim_blocks.py` | `show(SimLevHarvestRule)` | `sim_blocks.jl` |
| `print.SimLevIncomeRate` | `sim_blocks.R` | `SimLevIncomeRate.format` | `_sim_blocks.py` | `show(SimLevIncomeRate)` | `sim_blocks.jl` |
| `print.SimLevIncomeTariff` | `sim_blocks.R` | `SimLevIncomeTariff.format` | `_sim_blocks.py` | `show(SimLevIncomeTariff)` | `sim_blocks.jl` |
| `print.SimLevRebalancePlan` | `sim_blocks.R` | `SimLevRebalancePlan.format` | `_sim_blocks.py` | `show(SimLevRebalancePlan)` | `sim_blocks.jl` |
| `print.SimLevSimCosts` | `sim_blocks.R` | `SimLevSimCosts.format` | `_sim_blocks.py` | `show(SimLevSimCosts)` | `sim_blocks.jl` |
| `print.SimLevSplitRule` | `sim_blocks.R` | `SimLevSplitRule.format` | `_sim_blocks.py` | `show(SimLevSplitRule)` | `sim_blocks.jl` |
| `print.SimLevTaxProfile` | `sim_blocks.R` | `SimLevTaxProfile.format` | `_sim_blocks.py` | `show(SimLevTaxProfile)` | `sim_blocks.jl` |
| `$.SimLevResult` | `sim_evaluate.R` | – | – | – | – |
| `print.SimLevResult` | `sim_simulation.R` | `SimLevResult.print` | `_r/rlist.py` | `show(SimLevResult)` | `sim_result.jl` |
| `print.summary.SimLevResult` | `sim_simulation.R` | `SimLevSummary.print` | `_r/rlist.py` | `show(summary.SimLevResult)` | `aus_result.jl` |
| `summary.SimLevResult` | `sim_simulation.R` | `SimLevResult.summary` | `_sim_result.py` | `r_summary(SimLevResult)` | `sim_result.jl` |
| `print.strategy` | `sim_strategy.R` | `Strategy.print` | `_r/rlist.py` | `show(strategy)` | `sim_config.jl` |
| `summary.strategy` | `sim_strategy.R` | `Strategy.summary` | `_sim_config.py` | `r_summary(strategy)` | `sim_config.jl` |
| `print.SimLevTaxTariff` | `sim_tax_tariff.R` | `SimLevTaxTariff.print` | `_sim_tax_tariff.py` | `show(SimLevTaxTariff)` | `sim_tax_tariff.jl` |
| `print.SimLevTaxTariffCompare` | `sim_tax_tariff.R` | `SimLevTaxTariffCompare.format` | `_sim_tax_tariff.py` | `show(SimLevTaxTariffCompare)` | `sim_tax_tariff.jl` |
| `plot.SimLevBootstrapStudy` | `stu_bootstrap.R` | `SimLevBootstrapStudy.plot` | `_stu_bootstrap.py` | `r_plot(SimLevBootstrapStudy)` | `stu_bootstrap.jl` |
| `print.SimLevBootstrapStudy` | `stu_bootstrap.R` | `SimLevBootstrapStudy.format` | `_stu_bootstrap.py` | `show(SimLevBootstrapStudy)` | `stu_bootstrap.jl` |
| `print.summary.SimLevBootstrapStudy` | `stu_bootstrap.R` | `SummarySimLevBootstrapStudy.format` | `_stu_bootstrap.py` | `show(summary.SimLevBootstrapStudy)` | `stu_bootstrap.jl` |
| `summary.SimLevBootstrapStudy` | `stu_bootstrap.R` | `SimLevBootstrapStudy.summary` | `_stu_bootstrap.py` | `r_summary(SimLevBootstrapStudy)` | `stu_bootstrap.jl` |
| `plot.SimLevSensitivity` | `stu_sensitivity.R` | `SimLevSensitivity.plot` | `_stu_sensitivity.py` | `r_plot(SimLevSensitivity)` | `stu_sensitivity.jl` |
| `print.SimLevSensitivity` | `stu_sensitivity.R` | `SimLevSensitivity.print` | `_r/rlist.py` | `show(SimLevSensitivity)` | `stu_sensitivity.jl` |
| `print.SimLevScenarios` | `sze_scenarios.R` | `SimLevScenarios.format` | `_sze_scenarios.py` | `show(SimLevScenarios)` | `sze_scenarios.jl` |
| `print.SimLevRealityCheck` | `ueb_analysis_tests.R` | `SimLevRealityCheck.format` | `_ueb_analysis_tests.py` | `show(SimLevRealityCheck)` | `ueb_analysis_tests.jl` |
| `plot.SimLevPBO` | `ueb_overfitting.R` | `SimLevPBO.plot` | `_ueb_overfitting.py` | `r_plot(SimLevPBO)` | `ueb_overfitting.jl` |
| `plot.SimLevWalkForward` | `ueb_overfitting.R` | `SimLevWalkForward.plot` | `_ueb_overfitting.py` | `r_plot(SimLevWalkForward)` | `ueb_overfitting.jl` |
| `print.SimLevDSR` | `ueb_overfitting.R` | `SimLevDSR.print` | `_r/rlist.py` | `show(SimLevDSR)` | `ueb_overfitting.jl` |
| `print.SimLevPBO` | `ueb_overfitting.R` | `SimLevPBO.print` | `_r/rlist.py` | `show(SimLevPBO)` | `ueb_overfitting.jl` |
| `print.SimLevWalkForward` | `ueb_overfitting.R` | `SimLevWalkForward.print` | `_r/rlist.py` | `show(SimLevWalkForward)` | `ueb_overfitting.jl` |
| `plot.SimLevParamSearch` | `ueb_param_search.R` | `SimLevParamSearch.plot` | `_ueb_param_search.py` | `r_plot(SimLevParamSearch)` | `ueb_param_search.jl` |
| `print.SimLevParamRange` | `ueb_param_search.R` | `SimLevParamRange.format` | `_ueb_param_search.py` | `show(SimLevParamRange)` | `ueb_param_search.jl` |
| `print.SimLevParamSearch` | `ueb_param_search.R` | `SimLevParamSearch.print` | `_ueb_param_search.py` | `show(SimLevParamSearch)` | `ueb_param_search.jl` |
| `print.SimLevParamSpace` | `ueb_param_search.R` | `SimLevParamSpace.print` | `_r/rlist.py` | `show(SimLevParamSpace)` | `ueb_param_search.jl` |
| `print.summary.SimLevParamSearch` | `ueb_param_search.R` | `SummarySimLevParamSearch.print` | `_r/rlist.py` | `show(summary.SimLevParamSearch)` | `ueb_param_search.jl` |
| `summary.SimLevParamSearch` | `ueb_param_search.R` | `SimLevParamSearch.summary` | `_ueb_param_search.py` | `r_summary(SimLevParamSearch)` | `ueb_param_search.jl` |
| `[.SimLevWrapperNav` | `wra_wrapper.R` | – | – | – | – |
| `print.SimLevWrapperConfig` | `wra_wrapper.R` | `SimLevWrapperConfig.print` | `_r/rlist.py` | `show(SimLevWrapperConfig)` | `wra_wrapper.jl` |
| `print.SimLevWrapperNav` | `wra_wrapper.R` | `SimLevWrapperNav.format` | `_wra_wrapper.py` | `show(SimLevWrapperNav)` | `wra_wrapper.jl` |

## Nur in den Ports (13)

| Name R | Datei R | Name Python | Datei Python | Name Julia | Datei Julia |
|---|---|---|---|---|---|
| – | – | – | – | `attrs` | `r/types.jl` |
| – | – | – | – | `format_result` | `sim_result.jl` |
| – | – | – | – | `format_summary` | `aus_result.jl` |
| – | – | – | – | `inherits` | `r/types.jl` |
| – | – | `isna_strict` | `__init__.py` | `isna_strict` | `r/rnum.jl` |
| – | – | – | – | `named` | `r/types.jl` |
| – | – | – | – | `ncol` | `r/types.jl` |
| – | – | – | – | `nrow` | `r/types.jl` |
| – | – | `plot` | `__init__.py` | `r_plot` | `r/types.jl` |
| – | – | – | – | `plot_dashboard` | `dsh_dashboard.jl` |
| – | – | – | – | `r_class` | `r/types.jl` |
| – | – | – | – | `rows` | `r/types.jl` |
| – | – | `summary` | `__init__.py` | `r_summary` | `r/types.jl` |
