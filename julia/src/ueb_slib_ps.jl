# julia/src/ueb_slib_ps.jl – Parametersuche (seit 1.7.0; core/slc_ueb_ps.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Rasterwerte (ps_levels), Abbildung (ps_map), Ziehung des Versuchsplans
# (ps_lhs) und Nachbarschaften (ps_nb_grid, ps_nb_knn); Aufrufer ueb_param_search.jl. Gegenstücke: r/src/b_ueb.cpp,
# python/src/_ext_ueb.cpp. Die Aufrufer prüfen die Eingaben und bilden Stufen und Faktorcodes.

"Rasterwerte (`sl_ps_levels`; kind 1 step, 2 log, 3 linear)."
function ps_levels(lower::Float64, upper::Float64, step::Float64, n::Int, kind::Int, integer::Bool)
    cnt = Ref{Int64}(0); rint = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_ps_levels, LIBSLC), Cint,
              (Ptr{Cvoid}, Float64, Float64, Float64, Int64, Cint, Cint, Cint, Cint, Int64, Ptr{Float64}, Ref{Int64},
               Ref{Cint}), cx, lower, upper, step, n, kind, integer ? 1 : 0, 0, 0, Int64(0), C_NULL, cnt, rint)
    _finish(cx, s)
    out = Vector{Float64}(undef, cnt[])
    cx = _ctx()
    s = ccall((:sl_ps_levels, LIBSLC), Cint,
              (Ptr{Cvoid}, Float64, Float64, Float64, Int64, Cint, Cint, Cint, Cint, Int64, Ptr{Float64}, Ref{Int64},
               Ref{Cint}), cx, lower, upper, step, n, kind, integer ? 1 : 0, 0, 0, Int64(length(out)), out, cnt, rint)
    _finish(cx, s)
    return out[1:cnt[]]
end

"Abbildung (`sl_ps_map`; kind 0 diskret: Stellen 1..L, 1 linear, 2 log)."
function ps_map(u::Vector{Float64}, kind::Int, L::Int, lower::Float64, upper::Float64, integer::Bool)
    out = Vector{Float64}(undef, length(u))
    cx = _ctx()
    s = ccall((:sl_ps_map, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Int64, Float64, Float64, Cint, Cint, Ptr{Float64}),
              cx, length(u), u, kind, L, lower, upper, integer ? 1 : 0, 1, out)   # Regel 1 seit 1.7.0
    _finish(cx, s)
    return out
end

"Zufallszahlen des Versuchsplans `m x p` (`sl_ps_lhs`; je Spalte sample und runif bzw. runif)."
function ps_lhs(m::Int, p::Int, lhs::Bool; stream = nothing)
    _draw(stream) do st
        U = Matrix{Float64}(undef, m, p)
        cx = _ctx()
        s = ccall((:sl_ps_lhs, LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Int64, Cint, Cint, Int64, Ptr{Float64}),
                  cx, st, m, p, lhs ? 1 : 0, Int64(length(U)), U)
        _finish(cx, s)
        U
    end
end

"Rasternachbarn je Punkt (`sl_ps_neighbours_grid`; L n x d Stufen, 0 = fehlt)."
function ps_nb_grid(L::Matrix{Int32}, nl::Vector{Int64}, radius::Float64)
    n, d = size(L)
    ptr = Vector{Int64}(undef, n + 1)
    cx = _ctx()
    s = ccall((:sl_ps_neighbours_grid, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Int32}, Int64, Ptr{Int64},
              Float64, Int64, Ptr{Int64}, Int64, Ptr{Int32}), cx, n, d, Int64(length(L)), L, Int64(length(nl)), nl,
              radius, Int64(length(ptr)), ptr, Int64(0), C_NULL)
    _finish(cx, s)
    idx = Vector{Int32}(undef, ptr[n + 1])
    cx = _ctx()
    s = ccall((:sl_ps_neighbours_grid, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Int32}, Int64, Ptr{Int64},
              Float64, Int64, Ptr{Int64}, Int64, Ptr{Int32}), cx, n, d, Int64(length(L)), L, Int64(length(nl)), nl,
              radius, Int64(length(ptr)), ptr, Int64(length(idx)), idx)
    _finish(cx, s)
    return [Int[Int(v) for v in view(idx, ptr[i]+1:ptr[i+1])] for i in 1:n]
end

"Nachbarn bei Zufallssuche (`sl_ps_neighbours_knn`; X n x p Zahlen bzw. Faktorcodes)."
function ps_nb_knn(X::Matrix{Float64}, k::Float64)
    n, p = size(X)
    kk = k < n ? Int(k) : n
    idx = Vector{Int32}(undef, n * kk)
    cx = _ctx()
    s = ccall((:sl_ps_neighbours_knn, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Float64, Int64,
              Ptr{Int32}), cx, n, p, Int64(length(X)), X, k, Int64(length(idx)), idx)
    _finish(cx, s)
    return [Int[Int(v) for v in view(idx, (i-1)*kk+1:i*kk)] for i in 1:n]
end
