# DataPrep – Gegenstück zu r/R/kon_data_prep.R und python/simlev/_kon_data_prep.py
#
#   series_align        Quellen nach Datum zusammenführen, Kalender, Füllung
#   series_check        Prüfbericht (Lücken, Ausreißer, Spikes, Splits, stehende Kurse)
#   series_align_macro         Makroreihen mit Veröffentlichungsverzug auf den Tageskalender
#   series_convert_currency    Währungsumrechnung
#   index_total_return  Kurs- zu Total-Return-Index
#   series_deflate             reale Werte über einen Preisindex
#   series_splice       Ketten aus mehreren Reihen
#   strategy_from_weights, portfolio_template
#
# Datumswerte: R-`Date`-Vektoren entsprechen `Vector{Date}` (mit NA:
# `Vector{Union{Missing,Date}}`). Intern wird mit Tagen seit 1970-01-01 als
# Float64 gerechnet (`_days`, NA = `SimLev.NA`); `_as_dates` wandelt zurück.

"Tage seit 1970-01-01 → (Jahr, Monat, Tag)."
_days_to_civil(z::Integer) = SimLev._rb_civil(z)

function _duplicated(v; from_last::Bool = false)
    out = falses(length(v))
    seen = Set{Any}()
    idx = from_last ? (length(v):-1:1) : (1:length(v))
    for i in idx
        key = v[i] isa AbstractFloat && isnan(v[i]) ? :NA : v[i]
        if key in seen
            out[i] = true
        else
            push!(seen, key)
        end
    end
    out
end

# seit 1.6.4 für Gleitkommafelder mit Set{Float64} (bis 1.6.3 Set{Any}, jeder Wert geboxt): dieselbe
# Gleichheit (isequal: alle NaN ein Schlüssel wie :NA, -0.0 und 0.0 verschieden wie bisher)
function _duplicated(v::AbstractVector{Float64}; from_last::Bool = false)
    out = falses(length(v))
    seen = Set{Float64}()
    idx = from_last ? (length(v):-1:1) : (1:length(v))
    for i in idx
        key = v[i]
        if key in seen
            out[i] = true
        else
            push!(seen, key)
        end
    end
    out
end

# ═══════════════════════════════════════════════════════════════════════════
# Portfolios
# ═══════════════════════════════════════════════════════════════════════════

"Benannter Vektor → (Namen oder `nothing`, Werte)."
_named(x::RVector) = (x.names === nothing ? nothing : copy(x.names), collect(Any, x.values))
_named(x::AbstractVector{<:Pair}) = (String[string(p.first) for p in x], Any[p.second for p in x])
_named(x::Pair) = ([string(x.first)], Any[x.second])
_named(x::NamedTuple) = (String[string(k) for k in keys(x)], collect(Any, values(x)))
_named(x::AbstractDict) = (String[string(k) for k in keys(x)], collect(Any, values(x)))
_named(x::AbstractVector) = (nothing, collect(Any, x))
_named(x) = (nothing, Any[x])

_rlen(v) = v === nothing ? 0 : v isa Union{AbstractVector,NamedTuple,AbstractDict,Tuple} ? length(v) : 1

"""
    strategy_from_weights(weights; kwargs...)

Strategie aus Gewichten.

Baut aus einem benannten Gewichtsvektor eine statische Strategie für `simulation()`, ohne jedes Asset einzeln
mit `asset_config()` anlegen zu müssen. Die Namen müssen den Kursspalten des Datensatzes entsprechen (z. B.
aus `series_align()`). Jedes Asset erhält `share = Gewicht`; alle weiteren Einstellungen kommen aus `...` oder
den Standardwerten von `asset_config()` (ETF, Buy and Hold, ohne Spread).

# Argumente
- `weights`: Benannter numerischer Vektor Spaltenname -> Gewicht als Anteil (0.6 = 60 %), z. B. `(world = 0.6,
  bonds = 0.4)`. Alle Gewichte müssen positiv sein (Assets mit Gewicht 0 weglassen), die Namen eindeutig, und
  die Summe muss 1 sein (wie in `simulation()`; sonst Fehler schon hier).
- `kwargs...`: Weitere Argumente für `asset_config()` (z. B. `asset_class`, `spread` in Prozent,
  `partial_exemption` in Prozent). Ein unbenannter einzelner Wert gilt für alle Assets; benannte Vektoren
  werden je Asset zugeordnet, auch mit einem einzigen Element wie `partial_exemption = (aktien = 30,)`
  (fehlende Assets behalten den Standardwert). Seit 1.6.5 sind Namen, die kein Asset sind, und doppelte Namen
  ein Fehler (bis 1.6.4 still übergangen; ein einzelner benannter Wert mit fremdem Namen galt für alle Assets).
  Seit 1.6.4 ist ein unbekanntes Argument oder share (setzt die Funktion aus weights) ein Fehler mit einheitlicher
  Meldung.

  `wrapper` (Fonds-Wrapper, `wrapper_config`) ist eine Ausnahme, weil ein `SimLevWrapperConfig` selbst eine
  benannte Liste ist: Ein einzelnes `SimLevWrapperConfig` gilt für alle Assets; eine benannte Liste solcher
  Objekte (Name = Asset, z. B. `wrapper = (world = w,)`) gilt je Asset, Assets ohne Eintrag bleiben ohne
  Wrapper. Fehler: Namen, die kein Asset sind, Elemente, die kein `SimLevWrapperConfig` sind, eine Liste ohne
  Namen, und `wrapper` zusammen mit `trading = "signal"` für dasselbe Asset (die Meldung nennt das Asset).

# Rückgabe
Objekt der Klasse `strategy` (wie `create_strategy()`).

# Beispiel
```julia
using SimLev
st = strategy_from_weights((aktien = 0.7, gold = 0.3); asset_class = (aktien = "etf", gold = "etc"),
                           partial_exemption = (aktien = 30, gold = 0))
println(st)
```
"""
function strategy_from_weights(weights; kwargs...)
    nms, vals = _named(weights)
    (nms === nothing || any(k -> k === missing || k == "", nms)) && chk_stop("a.m_strategy_from_weights")
    dup = _duplicated(nms)
    if any(dup)
        u = unique(nms[dup])
        error(chk_msg("m.strategy_from_weights", join(("'" * k * "'" for k in u), ", ")))
    end
    chk_numvec(collect(vals), "strategy_from_weights", "weights")   # seit 1.6.4 (bis 1.6.3: Text MethodError)
    w = Float64[_isna(v) ? NA : Float64(v) for v in vals]
    (any(isnan, w) || any(<=(0), w)) && chk_stop("a.m_strategy_from_weights_2")
    s = SimLev.r_sum(w)
    # seit 1.6.5 mit 8 Stellen (bis 1.6.4 %.4f: "1.0000" bei einer Abweichung von 2e-06)
    abs(s - 1) > 1e-6 && error(chk_msg("m.strategy_from_weights_2", s))
    # seit 1.6.4: Argumente für asset_config() vor dem Aufruf prüfen (bis 1.6.3 eigene Meldung bzw.
    # MethodError); share setzt die Funktion selbst
    SimLev.chk_dots(keys(kwargs), [f for f in SimLev._FIELDS if f != "share"], "strategy_from_weights"; taken = ["share"])
    # Fonds-Wrapper: ein SimLevWrapperConfig gilt für alle Assets, eine benannte Liste je Asset
    wmap = Dict{String,Any}()
    if haskey(kwargs, :wrapper)
        wmap = _sfw_wrappers(kwargs[:wrapper], nms)
        kwargs = pairs((; (k => v for (k, v) in kwargs if k !== :wrapper)...))
    end
    # Benannt -> je Asset (auch bei einem Element); unbenannt ein Wert für alle. Seit 1.6.5
    # sind Namen, die kein Asset sind, und doppelte Namen ein Fehler (bis 1.6.4 still übergangen; ein
    # einzelner benannter Wert mit fremdem Namen galt für alle)
    per_asset(v) = _named(v)[1] !== nothing
    for (key, v) in kwargs
        vn = _named(v)[1]
        vn === nothing && continue
        dv = _duplicated(vn)
        any(dv) && chk_stop("a.sfw_doppelt", "strategy_from_weights", String(key), join(("'" * k * "'" for k in unique(vn[dv])), ", "))
        unk = unique([k for k in vn if !(k in nms)])
        isempty(unk) || chk_stop("a.sfw_fremd", "strategy_from_weights", String(key), join(("'" * k * "'" for k in unk), ", "),
                                 join(nms, ", "))
    end
    scalar(v) = v isa Union{AbstractVector,Tuple} && length(v) == 1 ? first(v) :
                v isa Union{NamedTuple,AbstractDict} && length(v) == 1 ? first(values(v)) :
                v isa Pair ? v.second : v
    assets = Pair{String,Any}[]
    for (i, nm) in enumerate(nms)
        a = Pair{Symbol,Any}[]
        for (key, v) in kwargs
            if per_asset(v)
                vn, vv = _named(v)
                j = findfirst(==(nm), vn)
                val = j === nothing ? missing : vv[j]
            else
                val = scalar(v)
            end
            (_rlen(val) == 1 && _isna(val)) && continue
            push!(a, key => val)
        end
        # seit 1.7.0: für alle Assets angegebene Signalspalten nur bei trading = "signal" weitergeben (bei "bnh" ohne
        # Wirkung; asset_config() warnt sonst)
        it = findfirst(p -> p.first === :trading, a)
        if (it === nothing ? "bnh" : a[it].second) == "bnh"
            filter!(p -> !(p.first in (:signal_buy, :signal_sell) && !per_asset(kwargs[p.first])), a)
        end
        wr = get(wmap, nm, nothing)
        if wr === nothing
            push!(assets, nm => SimLev.asset_config(; share = w[i], a...))
            continue
        end
        ac = try
            SimLev.asset_config(; share = w[i], a..., wrapper = wr)
        catch e
            (e isa ErrorException && e.msg == SimLev._AC_MSG_WRAPPER_SIGNAL) || rethrow()
            chk_stop("a.m_scalar", nm)
        end
        push!(assets, nm => ac)
    end
    return SimLev.create_strategy(; assets = assets)
end

"""
    _sfw_wrappers(wv, assets)

Argument `wrapper` von `strategy_from_weights` je Asset (R: `.sfw_wrappers`): `nothing` oder leer →
ohne Wrapper; ein `SimLevWrapperConfig` → für alle Assets; eine benannte Liste (NamedTuple, `Dict`, `RList`,
Paare) Asset → `SimLevWrapperConfig` → je Asset, Assets ohne Eintrag ohne Wrapper. Sonst Fehler (Reihenfolge:
Art, Namen vorhanden, doppelte Namen, unbekannte Namen, Elemente). Ergebnis: `Dict` Asset → Wrapper.
"""
function _sfw_wrappers(wv, assets::Vector{String})
    @nospecialize
    wv === nothing && return Dict{String,Any}()
    inherits(wv, "SimLevWrapperConfig") && return Dict{String,Any}(nm => wv for nm in assets)
    if wv isa RFrame || !(wv isa Union{AbstractDict,NamedTuple,AbstractVector,Tuple,Pair})
        chk_stop("a.m_sfw_wrappers_2")   # seit 1.6.4 ohne Klasse
    end
    _rlen(wv) == 0 && return Dict{String,Any}()
    nm, vals = wv isa Tuple ? (nothing, collect(Any, wv)) : _named(wv)
    (nm === nothing || any(k -> k == "", nm)) &&
        error(chk_msg("m.sfw_wrappers", assets[1]))
    dup = _duplicated(nm)
    if any(dup)
        u = unique(nm[dup])
        error(chk_msg("m.sfw_wrappers_2", join(("'" * k * "'" for k in u), ", ")))
    end
    unk = [k for k in nm if !(k in assets)]
    isempty(unk) || error("wrapper: $(join(("'" * k * "'" for k in unk), ", ")) $(length(unk) == 1 ? "ist kein Asset der Strategie" : "sind keine Assets der Strategie") (Assets: $(join(assets, ", "))).")
    for (k, v) in zip(nm, vals)
        inherits(v, "SimLevWrapperConfig") ||
            chk_stop("a.m_sfw_wrappers", k)
    end
    return Dict{String,Any}(zip(nm, vals))
end
