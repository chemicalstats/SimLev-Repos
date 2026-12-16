# ─────────────────────────────────────────────────────────────────────────────
# Asset-Konfiguration und Strategie-Objekte (Gegenstück zu sim_asset_config.R / sim_strategy.R)
#
# AssetConfig, Strategy (und SimLevResult in sim_result.jl) sind dünne Hüllen um
# eine RList: Zugriff wie in R über `x.feld` bzw. `x["feld"]`, `keys(x)` in
# R-Reihenfolge, `r_class(x)` liefert die S3-Klassen, `show(io, MIME"text/plain"(), x)`
# die Druckausgabe der R-Methode.
# ─────────────────────────────────────────────────────────────────────────────

"`.wrapper_assets_text`: `\"A 60 %, B 40 %\"` (seit 1.7.0 über `_blk_fmt` wie R und Python, ohne Exponentenschreibweise)."
_wrapper_assets_text(@nospecialize(strategy)) =
    join(("$nm $(_blk_fmt(Float64(100 * a["share"]))) %" for (nm, a) in _strategy_pairs(strategy)), ", ")
