# ─────────────────────────────────────────────────────────────────────────────
# Eingabedaten der Engine: spaltenorientierte Sicht mit R-Spaltenarten
#
# Akzeptiert werden RFrame, NamedTuples von Vektoren, Dicts (String/Symbol =>
# Vektor) und Pair-Vektoren. Spaltenarten wie in R:
#   :numeric   Vector{Float64} (NA bleibt NA, NaN bleibt NaN)
#   :logical   Vector{Union{Missing,Bool}}
#   :character Vector{Union{Missing,String}}   (:factor ebenso)
#   :date      Vector{Float64} Tage seit 1970-01-01 (NA = fehlend)
#   :posixct   wie :date (aus Datum-Uhrzeit)
#   :other     Vector{Any}
#   :filled    Vector{Bool} (interne Spalte ".filled")
# ─────────────────────────────────────────────────────────────────────────────

_to_frame(data::_Frame) = _fcopy(data)   # schon normalisiert (Fonds-Wrapper, innere Rechnung)
function _to_frame(data)
    nms, vals, fa = _raw_columns(data)
    for (i, nm) in enumerate(nms)
        if nm in nms[1:i-1]
            chk_stop("a.m_sim_check_inputs_5", nm)
        end
    end
    cols = Dict{String,AbstractVector}(); kinds = Dict{String,Symbol}()
    for (nm, v) in zip(nms, vals)
        k, a = _column(v)
        cols[nm] = a; kinds[nm] = k
    end
    lens = unique([length(a) for a in values(cols)])
    length(lens) > 1 && chk_stop("a.m_to_frame")
    return _Frame(collect(String, nms), cols, kinds, fa)
end
