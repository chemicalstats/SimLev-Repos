# julia/src/pz_tak.jl – Prüfzugang TAK im Modul Tactical: Einheiten, die nur die Tests erreichen (aus tak_tactical.jl).

"""
    _as_weights(dates, W, source = "")

`.as_weights`: Gewichts-Frame bauen und prüfen (nicht endliche und negative
Werte → 0, Zeilen auf Summe 1); `W` Matrix, `NamedMat` oder `RFrame`.
"""
function _as_weights(dates, W, source = "")
    if W isa RFrame
        return _as_weights_m(dates, reduce(hcat, [_num(W[c]) for c in names(W)]), names(W), source)
    elseif W isa NamedMat
        return _as_weights_m(dates, Matrix{Float64}(W.data), W.colnames, source)
    end
    M = W isa AbstractVector ? reshape(_num(W), :, 1) : Float64[_isna(v) ? NA : Float64(v) for v in W]
    _as_weights_m(dates, M, nothing, source)
end
