"""SimLev – Backtesting für ETF-, Hebel- und Multi-Asset-Strategien mit deutscher
Investmentbesteuerung.

Python-Fassung von SimLev, gleichwertig zu den Fassungen in R und Julia: Die Rechenkerne
liegen als gemeinsamer C/C++-Code in ``core/`` (C-Erweiterung ``simlev._ext``), Python bildet
die Schnittstelle darum. Alle drei Fassungen rechnen bitgleich (geprüft unter Linux x86-64).
"""
import importlib as _importlib

from ._sim_config import (
    AssetConfig,
    Strategy,
    strategy_add_asset,
    asset_config,
    create_strategy,
    strategy_remove_asset,
    strategy_update_asset,
    strategy_validate,
)
from ._sim_simulation import simulation
from ._sim_blocks import (
    sim_costs, rebalance_plan, split_rule, tax_profile, income_rate, income_tariff, harvest_rule, funds_costs,
    SimLevSimCosts, SimLevRebalancePlan, SimLevSplitRule, SimLevTaxProfile, SimLevIncomeRate, SimLevIncomeTariff,
    SimLevHarvestRule, SimLevFundsCosts
)
from ._pla_sim_blocks import dca_plan, SimLevDcaPlan
from ._wra_wrapper import wrapper_config, wrapper_nav, SimLevWrapperConfig, SimLevWrapperNav
from ._sim_result import SimLevResult, SimLevSummary
from . import _dsh_dashboard  # noqa: F401 (registriert SimLevResult.plot)
from ._iau_svg import SimLevPlot
from ._sim_tax_tariff import SimLevTaxTariff, SimLevTaxTariffCompare, tax_tariff, tax_tariff_compare
from ._sim_trigger import rebalance_trigger
# Zufallszustand der C-Bibliothek slc (simlev/_gzu_lib.py)
from ._gzu_lib import simlev_seed
# Warnklasse aller Warnungen des Pakets (seit 1.7.0; bei jedem Aufruf wie in R, filterbar über die Klasse)
from ._irn_warnung import SimLevWarning


# Erweiterungsmodule (R-Dateien gleichen Namens)
from ._kon_data_prep import (  # noqa: E402
    series_align, series_check, series_roles, SimLevDataCheck, series_align_macro, series_convert_currency,
    series_deflate, series_splice
)
from ._idx_data_prep import index_total_return  # noqa: E402
from ._sim_data_prep import strategy_from_weights  # noqa: E402
from ._por_data_prep import portfolio_template  # noqa: E402
from ._kon_backcast import (  # noqa: E402
    backcast_fit,
    backcast,
    SimLevBackcastFit,
    SimLevBackcast,
)
from ._idx_bonds import (  # noqa: E402
    index_bond,
    index_money_market,
    index_currency_hedged,
    RVector,
)
from ._ind_signals import (  # noqa: E402
    signal_sma,
    signal_ema,
    signal_crossover,
    signal_momentum,
    signal_drawdown,
    signal_volatility,
    signal_combine,
    signal_cross,
    signal_threshold,
)
from ._r.rnum import NA_REAL as NA  # noqa: E402,F401  fehlender Wert (nan)

# Analysemodule (Schicht 3) werden erst beim ersten Zugriff auf einen ihrer Namen geladen
# (PEP 562: __getattr__ und __dir__ unten); `from simlev import X`, `simlev.X`, `dir(simlev)`
# und __all__ wirken wie beim sofortigen Laden.
_LAZY = {
    "_ind_indicators": (   # seit 1.6.6
        "indicator_adx", "indicator_aroon", "indicator_atr", "indicator_bands", "indicator_cci",
        "indicator_connors_rsi", "indicator_correlation", "indicator_distance", "indicator_drawdown",
        "indicator_efficiency", "indicator_ichimoku", "indicator_ma", "indicator_macd", "indicator_quantile",
        "indicator_regression", "indicator_roc", "indicator_rolling", "indicator_rsi", "indicator_sar",
        "indicator_schaff", "indicator_sharpe", "indicator_stochastic", "indicator_stop", "indicator_trix",
        "indicator_tsi", "indicator_volatility"
    ),
    "_kon_indicators": ("series_trading_days",),
    "_ind_indicators_ehlers": ("indicator_adaptive_ma", "indicator_cog", "indicator_filter", "indicator_trend_mode"),   # 1.6.6, Ehlers-Funktionen
    "_ind_indicators_persistence": ("indicator_persistence", "indicator_turbulence", "indicator_variance_ratio"),  # 1.6.6, Persistenz
    "_boo_bootstrap": (
        "bootstrap_config", "BootstrapConfig", "bootstrap_block_length", "bootstrap", "BootstrapResult",
        "bootstrap_validate", "bootstrap_data", "bootstrap_probability"
    ),
    "_stu_bootstrap": (
        "bootstrap_study_metrics", "bootstrap_study", "SimLevBootstrapStudy", "SummarySimLevBootstrapStudy"
    ),
    "_ent_withdrawal": (
        "withdrawal_rule", "WithdrawalRule", "withdrawal_cohorts", "WithdrawalPaths", "withdrawal_paths",
        "withdrawal_perfect_rate", "withdrawal_simulation", "SimLevWithdrawal", "SummarySimLevWithdrawal",
        "withdrawal_max_rate", "withdrawal_horizon", "SimLevHorizon"
    ),
    "_aus_withdrawal": ("result_index",),
    "_abh_dependence": (
        "copula_fit", "tail_dependence", "dependence_dcc", "dependence_analysis", "quantile_regression",
        "tail_regression", "tail_covar", "dependence_validate", "SimLevDependence", "SimLevTailRegression",
        "SimLevCoVaR"
    ),
    "_reg_dependence": ("regime_subset",),
    "_abh_vine": ("copula_vine_fit", "SimLevVine"),   # seit 1.6.6
    "_reg_regimes": ("regime_hmm", "regime_states", "SimLevHMM"),
    "_por_scenarios": ("view_mean", "view_prob", "view_vol", "view_cor", "view_rank", "scenario_entropy_pooling"),
    "_abh_scenarios": ("scenario_copula",),
    "_sze_scenarios": ("scenario_risk", "scenario_crisis", "SimLevScenarios"),
    "_por_optimize": ("portfolio_optimize", "portfolio_frontier", "portfolio_rolling", "portfolio_risk_contributions",
                 "portfolio_cpcv", "SimLevOptimization", "SimLevFrontier", "SimLevCPCV",
                 "SimLevBoundsPercent"),
    "_por_tactical": ("SimLevWeights",),
    "_ind_tactical": ("signal_state", "momentum_score"),
    "_tak_tactical": (
        "tactical_rules", "tactical_rotation", "tactical_target_volatility", "tactical_conditional_volatility",
        "tactical_glidepath", "tactical_blend", "tactical_simulation"
    ),
    "_aus_deep_analysis": ("result_analysis", "SimLevAnalysis"),
    "_kon_planning": ("series_shift_return",),
    "_boo_planning": ("bootstrap_pooled",),
    "_por_planning": ("portfolio_returns",),
    "_pla_planning": ("planning_goal", "SimLevGoalPlan"),
    "_ind_analysis_tests": ("signal_analysis", "SimLevSignalAnalysis"),
    "_ueb_analysis_tests": ("sharpe_test", "overfit_reality_check", "sharpe_min_track_record", "SimLevRealityCheck"),
    "_aus_analysis_tests": ("result_heatmap", "SimLevHeatmap"),
    "_ueb_overfitting": ("overfit_pbo", "sharpe_probabilistic", "sharpe_deflated", "overfit_walk_forward", "param_bootstrap",
                    "sharpe_haircut", "SimLevPBO", "SimLevDSR", "SimLevWalkForward"),
    "_ueb_param_search": (
        "param_search", "param_space", "param_range", "param_plateau", "SimLevParamSpace", "SimLevParamRange",
        "SimLevParamSearch", "SummarySimLevParamSearch"
    ),
    "_stu_sensitivity": ("sensitivity_grid", "sensitivity_rebalancing", "sensitivity_leverage", "SimLevSensitivity"),
    "_pla_sensitivity": ("planning_lumpsum_vs_dca", "SimLevLumpSum"),
    "_kon_sensitivity": ("series_leverage",),
}


def isna_strict(x):
    """True für jeden fehlenden Wert (``nan``); Skalar oder elementweise für Arrays.

    Seit dem einen Zustand „fehlend“ unterscheidet SimLev nicht zwischen NA und NaN; ``isna_strict`` ist daher
    gleichbedeutend mit ``numpy.isnan`` (bis 1.6.6 nur für das NaN mit R's NA-Nutzlast 1954).

    Args:
        x: Zahl oder Zahlenfeld (Text und ``None`` sind ein Fehler).

    Beispiel::

        import numpy as np, simlev
        print(simlev.isna_strict(np.array([1.0, np.nan])))
    """
    import numpy as _np
    from ._r.rnum import r_isna, r_isna_arr
    from ._ipr_pruefen import chk_stop
    # seit 1.6.4: nur Zahlen bzw. Zahlenfelder (Text und None mit Meldung statt TypeError/ValueError)
    a = _np.asarray(x) if not isinstance(x, str) else None
    if a is None or a.dtype.kind not in "biuf":
        chk_stop("zahlen", "isna_strict", "x")
    if _np.ndim(x) == 0:
        return r_isna(x)
    return r_isna_arr(x)



_LAZY_NAMES = {name: mod for mod, names in _LAZY.items() for name in names}
# Untermodule, die beim sofortigen Laden als Attribute von simlev entstanden (für dir(simlev))
_LAZY_SUBMODULES = tuple(_LAZY) + ("_abh_dependence_core", "_reg_dependence_core", "_pla_dependence_core", "_ueb_dependence_core", "_sim_wrapper_core", "_gnu_dependence_core", "_por_optimize_core", "_ent_withdrawal_core", "_sim_withdrawal_core")


def __getattr__(name):
    """Lädt das Analysemodul zu ``name`` beim ersten Zugriff (PEP 562)."""
    mod = _LAZY_NAMES.get(name)
    if mod is None:
        if name in _LAZY_SUBMODULES or name.startswith("_pz_"):          # Prüfzugang: nur für Tests, nicht in dir()
            try:
                return _importlib.import_module(__name__ + "." + name)
            except ModuleNotFoundError as e:
                # nur das fehlende Untermodul selbst ist ein fehlendes Attribut; jeder andere Importfehler bleibt
                if e.name != __name__ + "." + name:
                    raise
        raise AttributeError("module %r has no attribute %r" % (__name__, name))
    m = _importlib.import_module(__name__ + "." + mod)
    value = getattr(m, name)
    globals()[name] = value
    return value


# Hilfsnamen des verzögerten Ladens erscheinen nicht in dir(simlev) (wie vorher)
_LAZY_HIDDEN = frozenset({"_importlib", "_LAZY", "_LAZY_NAMES", "_LAZY_SUBMODULES", "_LAZY_HIDDEN",
                          "__getattr__", "__dir__"})


def __dir__():
    return sorted((set(globals()) - _LAZY_HIDDEN) | set(_LAZY_NAMES) | set(_LAZY_SUBMODULES))

__version__ = "1.8.9"

__all__ = [
    "AssetConfig",
    "SimLevResult",
    "SimLevPlot",
    "SimLevSummary",
    "SimLevTaxTariff",
    "SimLevTaxTariffCompare",
    "Strategy",
    "strategy_add_asset",
    "asset_config",
    "rebalance_trigger",
    "create_strategy",
    "export_dashboard",
    "tax_tariff",
    "tax_tariff_compare",
    "strategy_remove_asset",
    "simulation",
    "sim_costs",
    "dca_plan",
    "rebalance_plan",
    "split_rule",
    "tax_profile",
    "income_rate",
    "income_tariff",
    "harvest_rule",
    "funds_costs",
    "SimLevSimCosts",
    "SimLevDcaPlan",
    "SimLevRebalancePlan",
    "SimLevSplitRule",
    "SimLevTaxProfile",
    "SimLevIncomeRate",
    "SimLevIncomeTariff",
    "SimLevHarvestRule",
    "SimLevFundsCosts",
    "wrapper_config",
    "wrapper_nav",
    "SimLevWrapperConfig",
    "SimLevWrapperNav",
    "summary",
    "plot",
    "NA",
    "isna_strict",
    "series_align",
    "series_check",
    "series_roles",
    "SimLevDataCheck",
    "series_align_macro",
    "series_convert_currency",
    "index_total_return",
    "series_deflate",
    "series_splice",
    "strategy_from_weights",
    "portfolio_template",
    "backcast_fit",
    "backcast",
    "SimLevBackcastFit",
    "SimLevBackcast",
    "index_bond",
    "index_money_market",
    "index_currency_hedged",
    "RVector",
    "signal_sma",
    "signal_ema",
    "signal_crossover",
    "signal_momentum",
    "signal_drawdown",
    "signal_volatility",
    "signal_combine",
    "signal_threshold",
    "signal_cross",
    "indicator_adx",
    "indicator_aroon",
    "indicator_correlation",
    "indicator_drawdown",
    "indicator_efficiency",
    "indicator_ichimoku",
    "indicator_ma",
    "indicator_quantile",
    "indicator_regression",
    "indicator_rolling",
    "indicator_sar",
    "indicator_sharpe",
    "indicator_distance",
    "indicator_macd",
    "indicator_trix",
    "indicator_roc",
    "indicator_rsi",
    "indicator_stochastic",
    "indicator_connors_rsi",
    "indicator_tsi",
    "indicator_cci",
    "indicator_schaff",
    "indicator_volatility",
    "indicator_atr",
    "indicator_bands",
    "indicator_stop",
    "indicator_adaptive_ma", "indicator_filter", "indicator_trend_mode", "indicator_cog",   # seit 1.6.6
    "indicator_persistence",   # seit 1.6.6 (Untermodul indicators_persistence)
    "indicator_variance_ratio",
    "indicator_turbulence",
    "series_trading_days",
    "bootstrap_config",
    "BootstrapConfig",
    "bootstrap_block_length",
    "bootstrap",
    "BootstrapResult",
    "bootstrap_validate",
    "bootstrap_data",
    "bootstrap_study_metrics",
    "bootstrap_study",
    "SimLevBootstrapStudy",
    "SummarySimLevBootstrapStudy",
    "bootstrap_probability",
    "withdrawal_rule",
    "WithdrawalRule",
    "withdrawal_cohorts",
    "WithdrawalPaths",
    "result_index",
    "withdrawal_paths",
    "withdrawal_perfect_rate",
    "withdrawal_simulation",
    "SimLevWithdrawal",
    "SummarySimLevWithdrawal",
    "withdrawal_max_rate",
    "withdrawal_horizon",
    "SimLevHorizon",
    "copula_fit",
    "tail_dependence",
    "dependence_dcc",
    "dependence_analysis",
    "quantile_regression",
    "tail_regression",
    "tail_covar",
    "dependence_validate",
    "regime_subset",
    "SimLevDependence",
    "SimLevTailRegression",
    "SimLevCoVaR",
    "copula_vine_fit",
    "SimLevVine",
    "regime_hmm",
    "regime_states",
    "SimLevHMM",
    "view_mean",
    "view_prob",
    "view_vol",
    "view_cor",
    "view_rank",
    "scenario_entropy_pooling",
    "scenario_copula",
    "scenario_risk",
    "scenario_crisis",
    "SimLevScenarios",
    "portfolio_optimize",
    "portfolio_frontier",
    "portfolio_rolling",
    "portfolio_risk_contributions",
    "portfolio_cpcv",
    "SimLevOptimization",
    "SimLevFrontier",
    "SimLevCPCV",
    "SimLevBoundsPercent",
    "SimLevWarning",
    "SimLevWeights",
    "signal_state",
    "momentum_score",
    "tactical_rules",
    "tactical_rotation",
    "tactical_target_volatility",
    "tactical_conditional_volatility",
    "tactical_glidepath",
    "tactical_blend",
    "tactical_simulation",
    "result_analysis",
    "SimLevAnalysis",
    "series_shift_return",
    "bootstrap_pooled",
    "portfolio_returns",
    "planning_goal",
    "SimLevGoalPlan",
    "signal_analysis",
    "sharpe_test",
    "overfit_reality_check",
    "sharpe_min_track_record",
    "result_heatmap",
    "SimLevSignalAnalysis",
    "SimLevRealityCheck",
    "SimLevHeatmap",
    "overfit_pbo",
    "sharpe_probabilistic",
    "sharpe_deflated",
    "overfit_walk_forward",
    "param_bootstrap",
    "sharpe_haircut",
    "SimLevPBO",
    "SimLevDSR",
    "SimLevWalkForward",
    "param_space",
    "param_range",
    "param_search",
    "param_plateau",
    "SimLevParamSpace",
    "SimLevParamRange",
    "SimLevParamSearch",
    "SummarySimLevParamSearch",
    "sensitivity_grid",
    "sensitivity_rebalancing",
    "planning_lumpsum_vs_dca",
    "series_leverage",
    "sensitivity_leverage",
    "SimLevSensitivity",
    "SimLevLumpSum",
    "strategy_update_asset",
    "strategy_validate",
    "simlev_seed",
]


def export_dashboard(x, filename: str = "dashboard.svg", *, width: float = 14, height: float = 10, **kwargs):
    """Speichert das Dashboard als SVG-Datei (Größe in Zoll, 100 px je Zoll; nur Endung ``.svg``).

    Methoden und Export-Funktionen für ``"SimLevResult"``-Objekte, die von ``simulation`` zurückgegeben werden.

    ``plot`` erstellt ein mehrteiliges Dashboard-Layout mit wählbaren Panels (Wertentwicklung, Drawdown,
    Renditeverteilung, rollierende Renditen, Monatsrenditen-Heatmap, Kennzahlen, Korrelation, Strategievergleich).
    Korrelation und Strategievergleich gibt es nur mit ``compare``.

    ``export_dashboard`` speichert das Dashboard als SVG-Datei (in R als PDF).

    ``print`` gibt die wichtigsten Kennzahlen und ggf. die Steuerzusammenfassung auf der Konsole aus. ``summary``
    liefert eine Liste der Klasse ``"summary.SimLevResult"`` und druckt nicht selbst; ihre Methode ``print`` zeigt
    die kompakte Kennzahlentabelle (in der Konsole erscheint sie bei ``summary(x)`` wie bisher, bei ``s <-
    summary(x)`` erst mit ``print(s)`` bzw. ``s``).

    Args:
        x: Ein ``"SimLevResult"``-Objekt (bei ``print.summary.SimLevResult``: das Ergebnis von ``summary``).
        filename: Character. Pfad der Ausgabedatei (Endung ``.svg``). Standard: ``"dashboard.svg"``.
        width: Numerisch. Breite in Zoll. Standard: ``14``.
        height: Numerisch. Höhe in Zoll. Standard: ``10``.
        **kwargs: Für ``plot``, ``print``, ``summary``: wird ignoriert. Für ``export_dashboard``: wird an
            ``plot.SimLevResult`` weitergeleitet.

    Returns:
        - ``plot.SimLevResult``: Unsichtbar ``None`` (Seiteneffekt: Plot).

        - ``print.SimLevResult``: Unsichtbar ``x``.

        - ``summary.SimLevResult``: Sichtbar eine Liste der Klasse ``"summary.SimLevResult"`` mit ``n_days``,
          ``n_years``, ``start_value`` (Depotwert am Starttag in EUR, nach Kaufkosten und mit der Sparrate des
          Starttags; Ausgabe „Depotwert Starttag“), ``start_capital`` (Startkapital in EUR: Argument
          ``start_value`` von ``simulation``, berechnet als ``invested[1]`` minus Einzahlungen des Starttags;
          ``NA`` ohne ``invested``), ``end_value``, ``invested`` (EUR; Startwert plus Einzahlungen, brutto),
          ``total_return_twr`` (zeitgewichtete Gesamtrendite: mit Sparplan letzter Wert von ``twr_index`` minus 1,
          sonst Endwert / ``invested[1]`` - 1, also Bezug Startkapital plus Rate des Starttags brutto; seit 1.6.5
          zählen die Kaufkosten am Starttag mit), ``return_on_invested`` ((Endwert - Eingezahlt) /
          Eingezahlt), ``total_return`` (gleichwertiger Alias für ``total_return_twr``), ``cagr``, ``ttwror``
          (Anteile; mit Sparplan ist ``cagr`` geldgewichtet), den Kennzahlen aus ``statistics`` (``sharpe``,
          ``sortino``, ``calmar``, ``omega``, ``gain_to_pain``, ``serenity``, ``martin_ratio``, ``max_drawdown``,
          ``average_drawdown``, ``ulcer_index``, ``longest_drawdown``, ``avg_recovery_time``) sowie
          ``statistics``, ``tax_report`` (einschließlich ``open_tax_debt``, mit ``tax = tax_profile()``
          ``next_year``, mit ``income_tariff(taxable_income)`` ``tariff_years``), ``undefined_metrics`` (Ursachen nicht
          definierter Kennzahlen, siehe ``simulation``) und ``external_flows``.

        - ``print.summary.SimLevResult``: Unsichtbar ``x``; gibt die kompakte Zusammenfassung aus (nicht
          definierte Kennzahlen als „nicht definiert (Ursache)“).

        - ``export_dashboard``: Unsichtbar ``None`` (die SVG-Datei wird geschrieben; seit 1.6.4 werden ``x``,
          ``filename``, ``width`` und ``height`` (Zahlen von 3 bis 100 Zoll) und die weiteren Argumente vor dem Zeichnen geprüft).

    Details:
        Die Kennzahlen des Dashboards entsprechen ``x["statistics"]``: Die Sharpe Ratio ist
        ``statistics["sharpe"]`` (mit dem in ``simulation`` gewählten ``risk_free``), die annualisierte
        Volatilität ``statistics["sd"]`` mal Wurzel der tatsächlichen Beobachtungen je Jahr (ohne aufgefüllte
        Tage, also rund 252 bei Handelstagsdaten und 365 bei Kalenderdaten). Alle Renditen sind um Einzahlungen
        (Sparplan) bereinigt: Die Verteilungsgrafik zeigt einfache Tagesrenditen in Prozent ohne aufgefüllte
        (LOCF-)Tage, die rollierenden Renditen werden kalendergenau annualisiert (Exponent 365,25 / Kalendertage
        des Fensters), die Monats-Heatmap zeigt Monatsrenditen von Monatsende zu Monatsende (erster Monat ab dem
        Starttag) in Prozent; die Farbskala reicht von -10 bis +10 Prozent, stärkere Monate erhalten die Randfarbe
        (der Wert steht im Feld). Beträge werden in EUR beschriftet (Wertachse in Tsd. bzw. Mio., Einheit im
        Achsentitel; Endwert-Label mit drei gültigen Stellen, Kennzahlentabelle mit vollen Beträgen auf zwei
        Nachkommastellen). Die Ränder richten sich nach der Breite der Beschriftungen; Kennzahlentabelle und
        Strategievergleich verkleinern bei wenig Platz die Schrift (die Kennzahlen ggf. in zwei Spalten). Im
        Strategievergleich ist die Differenz Strategie 1 minus Strategie 2 grün, wenn Strategie 1 besser ist (bei
        Max. DD und Volatilität also kleiner), rot, wenn sie schlechter ist, und grau bei Gleichstand (auf zwei
        Nachkommastellen). Bei sehr kurzen Ergebnissen zeigen Panels ohne ausreichende Daten den Hinweis „Zu
        wenige Daten".

        **Sparplan (Einzahlungen, ``x["external_flows"] = True``).** Die Wertgrafik zeigt weiterhin den Depotwert
        ``x["worth"]`` und zusätzlich die Summe der Einzahlungen (Startwert plus Sparraten, ``x["invested"]``) als
        gepunktete Linie. Drawdown-Grafik und Drawdown-Kennzahlen beruhen auf ``x["drawdowns"]``, also
        nach ``dca_plan(drawdown)`` im Standard auf dem zeitgewichteten Wertindex ``x["twr_index"]``, mit
        ``"worth"`` auf dem Depotwert ``x["worth"]``, die CAGR ist geldgewichtet (interner Zinsfuß) und so
        beschriftet; die Gesamtrendite im Kennzahlen-Panel und im Vergleich ist zeitgewichtet, die Referenzlinie
        der rollierenden Renditen zeigt die TTWROR. ``print`` und ``summary`` kennzeichnen die CAGR als
        geldgewichtet, TTWROR, Gesamtrendite und Drawdowns als zeitgewichtet, nennen die eingezahlte Summe und
        weisen darauf hin, dass Calmar, Serenity und Martin Ratio dann mit der TTWROR rechnen. Ohne Einzahlungen
        bleiben Grafik und Ausgabe unverändert.

    Hinweise (Python):
        Weitere Argumente gehen an :func:`simlev._dsh_dashboard.plot_dashboard`.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 500
        d = pd.DataFrame({"date": pd.date_range("2021-01-01", periods=n)})
        d["ETF"] = 100 * np.cumprod(1 + rng.normal(4e-4, 0.012, n))
        import os, tempfile
        res = simlev.simulation(d, simlev.create_strategy(ETF=simlev.asset_config(asset_class="etf")))
        f = simlev.export_dashboard(res, filename=os.path.join(tempfile.mkdtemp(), "bericht.svg"))
    """
    from ._dsh_dashboard import export_dashboard as _impl
    return _impl(x, filename=filename, width=width, height=height, **kwargs)


def summary(object, *args, **kwargs):  # noqa: A002 - R-Name
    """Generisches ``summary()`` wie in R: ruft die Methode ``object.summary()`` auf.

    Args:
        object: Ergebnisobjekt mit einer Methode ``summary()`` (z. B. aus ``simulation()``).
        args, kwargs: an die Methode weitergereicht; Schlüsselwörter, die sie nicht kennt, werden wie in R übergangen.
    """
    meth = getattr(type(object), "summary", None)
    if callable(meth):
        # seit 1.6.5: Schlüsselwörter, die die Methode nicht kennt, werden wie in R (...) übergangen, wie
        # die Hilfe sagt (bis 1.6.4 roher TypeError)
        if kwargs:
            import inspect
            try:
                ps = inspect.signature(meth).parameters
            except (TypeError, ValueError):
                ps = None
            if ps is not None and not any(p.kind is inspect.Parameter.VAR_KEYWORD for p in ps.values()):
                kwargs = {k: v for k, v in kwargs.items() if k in ps}
        return meth(object, *args, **kwargs)
    from ._ipr_pruefen import chk_stop
    chk_stop("e5.methode", "summary")   # seit 1.6.4 ohne Typ


def plot(x, *args, **kwargs):
    """Generisches ``plot()`` wie in R: ruft die Methode ``x.plot()`` auf.

    Ergebnis ist ein :class:`simlev.SimLevPlot` (SVG in ``svg``, dargestellte Werte je Panel in
    ``data``); geschrieben wird nur mit ``file="….svg"``.

    Args:
        x: Ergebnisobjekt mit einer Methode ``plot()`` (z. B. aus ``simulation()``).
        args, kwargs: an die Methode weitergereicht (z. B. ``style``, ``file`` beim Dashboard).
    """
    meth = getattr(type(x), "plot", None)
    if callable(meth):
        return meth(x, *args, **kwargs)
    from ._ipr_pruefen import chk_stop
    chk_stop("e5.methode", "plot")   # seit 1.6.4 ohne Typ
