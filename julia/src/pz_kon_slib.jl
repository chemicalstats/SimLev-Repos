# julia/src/pz_kon_slib.jl – Prüfzugang KON im Modul SLib: Einheiten, die nur die Tests erreichen (aus kon_slib_models.jl).

"Zielwert mit Fehlervektoren (`.sl_backcast_err`); (value, level, ret)."
function backcast_err(prob, par)
    x, c1, c2, lev, sp, dr, pos, logp, ob, lo, ho, hw = _bc_args(prob)
    pv = _fv(par); f = Ref{Float64}(0.0); no = length(pos)
    el = zeros(no); er = zeros(max(no - Int(ho), 0))
    cx = _ctx()
    st = GC.@preserve x c2 ccall((:sl_backcast_obj, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64},
                Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Cint, Cint, Cint, Float64, Cint, Int64,
                Ptr{Float64}, Cint, Ptr{Int32}, Ref{Float64}, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}),
               cx, Int64(length(c1)), _bclen(x), _bcptr(x), c1, _bclen(c2), _bcptr(c2), lev, _bclen(sp), sp, _bclen(dr),
               dr, Int64(no), pos, _bclen(logp), logp, ob, lo, ho, hw, Cint(0), _bclen(pv), pv, Cint(0),
               Ptr{Int32}(C_NULL), f, Ptr{Float64}(C_NULL), el, _bclen(er), er)
    _finish(cx, st)
    (value = f[], level = el, ret = er)
end

function backcast_loss(e, loss)
    ev = _fv(e); v = Ref{Float64}(0.0)
    cx = _ctx()
    st = ccall((:sl_backcast_loss, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ref{Float64}), cx, length(ev), ev, Cint(loss), v)
    _finish(cx, st)
    v[]
end

"Beste Spalte je Kennzahl (1-basiert) einer Fehlermatrix (Zeilen = Beobachtungen)."
function backcast_metric_table(err::AbstractMatrix)
    e = Matrix{Float64}(err); b = zeros(Int32, 6)
    cx = _ctx()
    st = ccall((:sl_backcast_metric_table, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Float64}),
               cx, size(e, 1), size(e, 2), _bclen(e), e, _bclen(b), b, Int64(0), Ptr{Float64}(C_NULL))
    _finish(cx, st)
    Int.(b)
end
