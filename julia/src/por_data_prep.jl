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

const _PORTFOLIO_TEMPLATES = [
    "60_40" => ["stocks" => 0.60, "bonds" => 0.40],
    "permanent" => ["stocks" => 0.25, "long_bonds" => 0.25, "cash" => 0.25, "gold" => 0.25],
    "all_weather" => ["stocks" => 0.30, "long_bonds" => 0.40, "inter_bonds" => 0.15, "gold" => 0.075, "commodities" => 0.075],
    "golden_butterfly" => ["stocks" => 0.20, "small_value" => 0.20, "long_bonds" => 0.20, "short_bonds" => 0.20, "gold" => 0.20],
    "three_fund" => ["stocks" => 0.48, "intl_stocks" => 0.32, "bonds" => 0.20],
    "hfea" => ["stocks_3x" => 0.55, "long_bonds_3x" => 0.45],
    "stocks_gold" => ["stocks" => 0.80, "gold" => 0.20],
]

"""
    portfolio_template(name = nothing; map = nothing, kwargs...)

Portfolio-Vorlagen.

Bekannte statische Allokationen mit Rollen-Namen (z. B. `stocks`, `long_bonds`, `gold`). Über `map` werden die
Rollen den Spalten des Datensatzes zugeordnet. Die Vorlagen sind Ausgangspunkte zum Vergleich, keine
Empfehlungen.

# Argumente
- `name`: Name der Vorlage als Zeichenkette (siehe Tabelle). Ohne `name` (Standard `nothing`) liefert
  `portfolio_template()` die Liste aller Vorlagen; `map` und `...` sind dann nicht erlaubt.
- `map`: Benannter Zeichenvektor Rolle -> Spaltenname im Datensatz, z. B. `(stocks = "msci_world",)`. Standard
  `nothing`; Rollen ohne Eintrag behalten ihren Namen und müssen dann als Spalte vorliegen. Unbekannte Rollen
  und mehrere Rollen auf derselben Spalte sind ein Fehler.
- `kwargs...`: Weitere Argumente für `strategy_from_weights()` bzw. `asset_config()` (z. B. `spread`,
  `partial_exemption`, `wrapper`). Benannte Werte je Asset, auch die Namen einer `wrapper`-Liste, beziehen
  sich auf die Namen nach `map` (Spaltennamen); Rollen ohne `map`-Eintrag behalten ihren Namen.

# Rückgabe
Mit `name`: Objekt der Klasse `strategy` für `simulation()`; ohne `name`: Tabelle (RFrame) aller Vorlagen mit
`template`, `role` und `weight` (Anteil, 0.6 = 60 %).

# Details
- `60_40` | Aktien 60, Anleihen 40
- `permanent` | Permanent Portfolio (H. Browne): je 25 Aktien, lange Anleihen, Geldmarkt, Gold
- `all_weather` | vereinfachtes All Weather: 30/40/15/7.5/7.5
- `golden_butterfly` | je 20 Aktien, Small Value, lange und kurze Anleihen, Gold
- `three_fund` | Aktien Heimat 48, international 32, Anleihen 20
- `hfea` | 55 3x-Aktien, 45 3x-lange Anleihen
- `stocks_gold` | Aktien 80, Gold 20

Gewichte in der Tabelle in Prozent; in der Strategie als Anteile.

# Beispiel
```julia
using SimLev
st = portfolio_template("permanent"; map = (stocks = "msci_world", long_bonds = "bund_10y", cash = "geldmarkt",
                                           gold = "gold_eur"))
println(st)
```
"""
function portfolio_template(name_pos = nothing; name = name_pos, map = nothing, kwargs...)
    if name === nothing
        (map !== nothing || !isempty(kwargs)) &&
            chk_stop("a.m_portfolio_template")
        return _template_list()
    end
    name = chk_name1(name, "portfolio_template", "name")   # seit 1.6.4
    i = findfirst(p -> p.first == name, _PORTFOLIO_TEMPLATES)
    i === nothing && chk_stop("a.m_portfolio_template_2", name, join(first.(_PORTFOLIO_TEMPLATES), ", "))
    w = _PORTFOLIO_TEMPLATES[i].second
    roles = String[p.first for p in w]
    vals = Float64[p.second for p in w]
    if map !== nothing
        mn, mv = _named(map)
        (mn === nothing || any(k -> k == "", mn) || any(v -> !(v isa AbstractString) || isempty(v), mv)) &&
            chk_stop("a.m_portfolio_template_3")
        unk = unique([k for k in mn if !(k in roles)])
        isempty(unk) || error(chk_msg("a.m_portfolio_template_4", join(("'" * k * "'" for k in unk), ", "), name, join(roles, ", ")))
        roles = [(j = findfirst(==(r), mn); j === nothing ? r : string(mv[j])) for r in roles]
        dup = _duplicated(roles)
        if any(dup)
            u = unique(roles[dup])
            chk_stop("a.m_portfolio_template_5", join(("'" * k * "'" for k in u), ", "))
        end
    end
    return strategy_from_weights(RVector(vals; names = roles); kwargs...)
end

"Alle Portfolio-Vorlagen als `RFrame(template, role, weight)`."
function _template_list()
    t = String[]; r = String[]; w = Float64[]
    for (n, d) in _PORTFOLIO_TEMPLATES, (k, v) in d
        push!(t, n); push!(r, k); push!(w, v)
    end
    return RFrame("template" => t, "role" => r, "weight" => w)
end
