# ParamSearch – Gegenstück zu r/R/ueb_param_search.R und python/simlev/_ueb_param_search.py
#
#  param_space() / param_range()   Suchraum (diskret oder kontinuierlich)
#  param_search()                  Raster, Zufallssuche oder Latin Hypercube;
#                                  simulation() je Punkt, Kennzahlen und
#                                  tägliche TWR-Renditen
#  param_plateau()                       Nachbarschafts-Glättung der Zielgröße

const SL = SimLev

const OF = SimLev.Overfitting

export param_space, param_range, param_search, param_plateau

"Eingabe als RFrame (Kopie)."
function _as_frame(df)
    df isa SL.RFrame && return copy(df)
    kv = OF._kv(df)
    isempty(kv) && error("'data' must be a data.frame")
    return SL.RFrame((k => collect(v) for (k, v) in kv)...)
end

_vec(v) = v isa AbstractVector ? (v isa SL.RVector ? v.values : v) : [v]
