# julia/src/pz_ind_indicators.jl – Prüfzugang IND im Modul Indicators: Einheiten, die nur die Tests erreichen (aus ind_indicators.jl).

"""
Nur für Proben und Gleichlauf: Handelstage, Zähler und ppy einer Spalte direkt aus dem Kern (R `.ind_mask`; seit 1.7.0
mit `regel` "keine", "wert", "positiv"). Zähler wie bis 1.6.6 die ersten fünf (ohne die Zeilen ohne Wert).
"""
function _ind_mask(x; filled = nothing, day = nothing, mode = "auto", regel = "keine")
    mask, cn, ppy = _mask(DP._as_numeric(x), filled === nothing ? nothing : Vector{Bool}(filled),
                          day === nothing ? nothing : Vector{Float64}(day), _MASK[mode], _HANDEL[regel])
    return (mask = mask === nothing ? nothing : Bool[v != 0 for v in mask], counts = Float64.(cn[1:5]), ppy = ppy)
end
