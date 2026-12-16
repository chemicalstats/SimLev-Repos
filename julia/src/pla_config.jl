# ─────────────────────────────────────────────────────────────────────────────
# Asset-Konfiguration und Strategie-Objekte (Gegenstück zu sim_asset_config.R / sim_strategy.R)
#
# AssetConfig, Strategy (und SimLevResult in sim_result.jl) sind dünne Hüllen um
# eine RList: Zugriff wie in R über `x.feld` bzw. `x["feld"]`, `keys(x)` in
# R-Reihenfolge, `r_class(x)` liefert die S3-Klassen, `show(io, MIME"text/plain"(), x)`
# die Druckausgabe der R-Methode.
# ─────────────────────────────────────────────────────────────────────────────

"Feld `k` eines Assets (asset_config, Dict, RList, NamedTuple) oder `nothing`."
function _aget(@nospecialize(a), k::String)
    a isa NamedTuple && return get(a, Symbol(k), nothing)
    a isa AbstractDict && return get(a, k, nothing)
    a isa AbstractVector{<:Pair} && (i = findfirst(p -> String(string(p.first)) == k, a); return i === nothing ? nothing : a[i].second)
    return nothing
end

"Assets einer Strategie als Paare (Name => Asset)."
_strategy_pairs(@nospecialize(st)) = st isa AbstractVector{<:Pair} ? [String(string(p.first)) => p.second for p in st] :
                                     _kvpairs(st isa Union{Strategy,AssetConfig} ? collect(st) : st)
