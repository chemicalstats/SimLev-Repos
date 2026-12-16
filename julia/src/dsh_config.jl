# ─────────────────────────────────────────────────────────────────────────────
# Asset-Konfiguration und Strategie-Objekte (Gegenstück zu sim_asset_config.R / sim_strategy.R)
#
# AssetConfig, Strategy (und SimLevResult in sim_result.jl) sind dünne Hüllen um
# eine RList: Zugriff wie in R über `x.feld` bzw. `x["feld"]`, `keys(x)` in
# R-Reihenfolge, `r_class(x)` liefert die S3-Klassen, `show(io, MIME"text/plain"(), x)`
# die Druckausgabe der R-Methode.
# ─────────────────────────────────────────────────────────────────────────────

# ── Hilfen (match.arg: seit 1.6.3 nur `_match_arg` aus por_util.jl) ───────────────────

function _pmatch(value::AbstractString, choices)
    i = findfirst(==(value), choices)
    i !== nothing && return i
    isempty(value) && return nothing
    hits = [i for (i, c) in enumerate(choices) if startswith(c, value)]
    return length(hits) == 1 ? hits[1] : nothing
end
