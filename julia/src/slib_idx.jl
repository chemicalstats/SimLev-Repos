# julia/src/slib_idx.jl – Indexreihen (seit 1.6.7; core/slc_idx.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Anleihe-Index (idx_bond), Geldmarkt-Index (idx_money_market),
# währungsgesicherte Reihe (idx_hedged; bonds.jl), Total-Return-Index (idx_total_return; data_prep.jl) und gehebelte
# Reihe (idx_leverage; sensitivity.jl). Gegenstücke: r/src/idx_r.cpp, python/src/_ext_slc_idx.cpp. Die Aufrufer prüfen
# die Eingaben, lösen die Zinsangaben auf, setzen die Meldungen und bauen die Ergebnisobjekte.

_idx_ptr(v) = v === nothing ? C_NULL : v

"Anleihe-Index: (Index, Duration, Konvexität, erste Zeile mit Rendite je Kuponperiode <= -100 % oder 0) (`sl_idx_bond`)."
function idx_bond(y::Vector{Float64}, day::Vector{Float64}, maturity::Float64, m::Float64, exact::Bool, start::Float64)
    n = length(y)
    length(day) == n || error("interner Fehler: idx_bond: day")
    out = Vector{Float64}(undef, n); dur = Vector{Float64}(undef, n); cvx = Vector{Float64}(undef, n)
    bad = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_idx_bond, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Float64, Float64, Cint, Float64, Ptr{Float64}, Ptr{Float64},
               Ptr{Float64}, Ptr{Int64}),
              cx, n, y, day, maturity, m, Cint(exact), start, out, dur, cvx, bad)
    _finish(cx, s)
    return out, dur, cvx, Int(bad[])
end

"Geldmarkt-Index: (Index, erste Zeile mit nicht positivem Tagesfaktor oder 0) (`sl_idx_money_market`)."
function idx_money_market(i::Vector{Float64}, day::Vector{Float64}, spread::Float64, basis::Float64, start::Float64)
    n = length(i)
    length(day) == n || error("interner Fehler: idx_money_market: day")
    out = Vector{Float64}(undef, n)
    bad = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_idx_money_market, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Float64, Float64, Float64, Ptr{Float64}, Ptr{Int64}),
              cx, n, i, day, spread, basis, start, out, bad)
    _finish(cx, s)
    return out, Int(bad[])
end

"Währungsgesicherte Reihe; `start === nothing`: erster Kurs (`sl_idx_hedged`)."
function idx_hedged(x::Vector{Float64}, id::Vector{Float64}, ifr::Vector{Float64}, day::Vector{Float64}, cost::Float64,
                    basis::Float64, start::Union{Nothing,Float64})
    n = length(x)
    (length(id) == n && length(ifr) == n && length(day) == n) || error("interner Fehler: idx_hedged: Längen")
    out = Vector{Float64}(undef, n)
    cx = _ctx()
    s = ccall((:sl_idx_hedged, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Float64, Float64, Cint, Float64,
               Ptr{Float64}),
              cx, n, x, id, ifr, day, cost, basis, Cint(start !== nothing), start === nothing ? 0.0 : start, out)
    _finish(cx, s)
    return out
end

"Total-Return-Index; `D`, `y`, `day` dürfen `nothing` sein, `start === nothing`: erster Kurs (`sl_idx_total_return`)."
function idx_total_return(p::Vector{Float64}, D::Union{Nothing,Vector{Float64}}, y::Union{Nothing,Vector{Float64}},
                          withholding::Float64, day::Union{Nothing,Vector{Float64}}, start::Union{Nothing,Float64})
    n = length(p)
    ny = y === nothing ? 0 : length(y)
    (D === nothing || length(D) == n) && (day === nothing || length(day) == n) && (ny in (0, 1, n)) ||
        error("interner Fehler: idx_total_return: Längen")
    out = Vector{Float64}(undef, n)
    cx = _ctx()
    s = ccall((:sl_idx_total_return, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Ptr{Float64}, Cint, Float64,
               Ptr{Float64}),
              cx, n, p, _idx_ptr(D), Int64(ny), _idx_ptr(y), withholding, _idx_ptr(day), Cint(start !== nothing),
              start === nothing ? 0.0 : start, out)
    _finish(cx, s)
    return out
end

"Gehebelte Reihe (Lücken des Index füllt der Kern; `handel` Handelstage des Index oder `nothing`) (`sl_idx_leverage`)."
function idx_leverage(idx::Vector{Float64}, day::Vector{Float64}, rt::Vector{Float64}, handel::Union{Nothing,Vector{Int32}},
                      leverage::Float64, expense::Float64, spread::Float64, start::Float64)
    n = length(idx)
    (length(day) == n && length(rt) == n && (handel === nothing || length(handel) == n)) ||
        error("interner Fehler: idx_leverage: Längen")
    out = Vector{Float64}(undef, n)
    hp = handel === nothing ? Ptr{Int32}(C_NULL) : pointer(handel)
    cx = _ctx()
    s = GC.@preserve handel ccall((:sl_idx_leverage, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Float64, Float64, Float64,
               Float64, Ptr{Float64}),
              cx, n, idx, day, rt, hp, leverage, expense, spread, start, out)
    _finish(cx, s)
    return out
end
