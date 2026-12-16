"""
    SimLev

Backtesting für ETF-, Hebel- und Multi-Asset-Strategien mit deutscher
Investmentbesteuerung. Julia-Fassung von SimLev, gleichwertig zu den Fassungen in
R und Python: Die Rechenkerne liegen als gemeinsamer C/C++-Code in `core/` (Bibliothek
`libslc`, `ccall`), Julia bildet die Schnittstelle darum. Alle drei Fassungen rechnen
bitgleich (geprüft unter Linux x86-64).

Exportiert werden auch allgemeine Namen (`NA`, `named`, `nrow`, `ncol`, `rows`, `attrs`, `r_class`, `inherits`).
Exportiert ein daneben geladenes Paket denselben Namen, ist er ohne Präfix nicht eindeutig; dann `SimLev.nrow(x)`
usw. schreiben oder nur die gebrauchten Namen laden (`using SimLev: simulation, asset_config`).
"""
module SimLev

using Dates
using Printf

export simulation, SimLevResult, format_result,
       asset_config, AssetConfig, create_strategy, Strategy, strategy_validate,
       strategy_add_asset, strategy_update_asset, strategy_remove_asset,
       rebalance_trigger, plot_dashboard, export_dashboard,
       SimLevPlot, NA, isna_strict,
       RList, RFrame, RVector, NamedMat, named, nrow, ncol, rows, attrs, r_class, inherits,
       r_summary, r_plot

# R-Interna (R 4.3.3), in Abhängigkeitsreihenfolge (seit 1.0.0 ohne die Nachbildungen von
# R's Zufall, nmath, BLAS/LAPACK/LINPACK, optim/PORT und der Übernahmen evd, rugarch, Rsolnp,
# truncnorm, stinepack, imputeTS; diese Aufgaben rechnet die C-Bibliothek slc, SLib)
include("r/env.jl")          # Umgebungsschalter SIMLEV_* (einzige Lesestelle)
include("slib.jl")           # C-Bibliothek slc: Zufall, Verteilungen; deps/build.jl
include("sim_cabi.jl")           # geteilte C++-Kerne über die C-ABI-Hülle (in libslc)
using .SLib: LIBSLC
include("r/rbase_c.jl")       # Grundfunktionen mit R-Regeln aus libslc (core/slc_g*_rbase*.cpp)
include("r/rbase_c2.jl")      # Teil 2 (seit 1.6.0): dist, hclust, … aus libslc (core/slc_gnu_rbase2.h)
include("r/types.jl")
include("r/rnum.jl")
include("r/libm.jl")
include("r/base.jl")
include("r/parallel.jl")     # .par_lapply (Threads), Ausgaben je Aufgabe
include("r/wctype.jl")       # glibc-Zeichenklassen alpha, alnum, print (seit 1.6.4)
include("r/fmt.jl")
include("r/rformat.jl")      # seit 1.5.2 nach fmt.jl: Runden und formatReal aus RFmt
include("meldungen.jl")       # Meldungstabellen der Kerne (erzeugt aus core/meldungen.tsv, seit 1.6.0)
include("r/stats.jl")
include("r/linalg.jl")
include("r/rexpr.jl")
include("por_util.jl")           # interne Hilfen mehrerer Module (match.arg, which.max; seit 1.6.1)
include("aus_util.jl")
include("reg_util.jl")
include("ent_util.jl")
include("tak_util.jl")
include("kon_util.jl")
include("idx_util.jl")
include("gnu_util.jl")
include("ipr_pruefen.jl")        # einheitliche Eingabeprüfung (Tabelle eingabe; seit 1.6.4)

# Engine: simulation() mit Strategie, Config, Ergebnis und Dashboard
include("grx_dates.jl")
include("iau_dates.jl")
include("sim_dates.jl")
include("dsh_dates.jl")
include("sim_config.jl")
include("dsh_config.jl")
include("pla_config.jl")
include("wra_config.jl")
include("sim_trigger.jl")
include("sim_data.jl")
include("ipr_data.jl")
include("core.jl")
include("sim_result.jl")
include("ipr_result.jl")
include("aus_result.jl")
include("sim_simulation.jl")
include("iau_svg.jl")
include("dsh_svg.jl")
include("dsh_dashboard.jl")
include("iau_dashboard.jl")

# Module (je eine R-Datei r/R/<modul>.R; C++-Kerne vor ihrem Modul)
include("data_prep.jl")
include("backcast.jl")
include("idx_bonds.jl")
include("signals_core.jl")
include("ind_signals.jl")
include("indicators.jl")       # Indikatorbibliothek (seit 1.6.6; Spezifikation indicators_spec.jl)
include("bootstrap.jl")
include("withdrawal_core.jl")
include("withdrawal.jl")
include("dependence_core.jl")
include("dependence.jl")
include("reg_regimes.jl")
include("boo_ms_garch.jl")
include("scenarios.jl")
include("abh_vine.jl")              # Vine-Copulas (seit 1.6.6; copula_vine_fit)
include("optimize_core.jl")
include("por_optimize.jl")
include("tactical.jl")
include("deep_analysis.jl")
include("planning.jl")
include("analysis_tests.jl")
include("overfitting.jl")
include("param_search.jl")
include("sensitivity.jl")
include("pz_por_simlev.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("pz_sim.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen
include("r/pz_irn_simlev.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen

include("exports.jl")
include("precompile.jl")
include("pz_iba.jl")   # Prüfzugang: Einheiten, die nur die Tests erreichen

end # module
