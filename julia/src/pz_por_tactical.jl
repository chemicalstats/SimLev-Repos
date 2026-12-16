# julia/src/pz_por_tactical.jl – Prüfzugang POR im Modul Tactical: Einheiten, die nur die Tests erreichen (aus por_tactical.jl).

"""
    _hold_rows(n, rows, M)

`.hold_rows`: Werte der Zeilen von `M` an den Entscheidungszeilen `rows` bis
zur nächsten Entscheidung halten (`NamedMat` mit den Spaltennamen von `M`).
"""
function _hold_rows(n, rows, M)
    cn = M isa NamedMat ? M.colnames : M isa RFrame ? names(M) : nothing
    A = M isa NamedMat ? Float64.(M.data) : M isa RFrame ? reduce(hcat, [_num(M[c]) for c in names(M)]) : Float64.(M)
    out = _hold_rows_m(Int(n), Int[Int(r) for r in (rows isa Real ? [rows] : rows)], A)
    cn === nothing ? out : NamedMat(out; colnames = cn)
end
