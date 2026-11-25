# julia/src/slib_ret.jl – Renditen aus Kursreihen (seit 1.6.7; core/slc_ret.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Periodenrenditen mit verzögerten Zustandsspalten (ret_dep; Aufrufer
# dependence.jl _dep_returns), einfache Periodenrenditen und Fenster (ret_opt, ret_roll_lo; optimize.jl), Planung
# (ret_period_gross, ret_portfolio, ret_target, ret_pooled, ret_shift; planning.jl) und Kursquotienten (ret_paar;
# bootstrap.jl). Gegenstücke: r/src/ret_r.cpp, python/src/_ext_slc_ret.cpp. Der Aufrufer prüft die Eingaben, sortiert,
# prüft die Kurse, holt die Handelstage, setzt die Meldungen und baut die Ergebnisse.

"""Periodenrenditen (`sl_ret_dep`): unit 0 Tag (handel n Werte oder nothing), 1 Woche, 2 Monat; X n x na Kurse,
Z n x nz Zustände -> (rows (1-basiert), R nr x na, Z nr x nz, code). `grenze` (seit 1.6.7): n Werte (true = hier
beginnt ein neuer Abschnitt, Episoden von regime_subset) oder nothing."""
function ret_dep(day::Vector{Float64}, unit::Integer, handel, X::Matrix{Float64}, Z::Matrix{Float64}, drop_flat::Bool;
                 regel::Integer = 0, grenze = nothing)
    n = length(day); na = size(X, 2); nz = size(Z, 2)
    (size(X, 1) == n && size(Z, 1) == n) || error("interner Fehler: ret_dep")
    cap = max(n, 1)
    hd = handel === nothing ? Ptr{Cint}(C_NULL) : Cint[h ? 1 : 0 for h in handel]
    rows = Vector{Int64}(undef, cap); R = Vector{Float64}(undef, cap * max(na, 1)); Zo = Vector{Float64}(undef, cap * max(nz, 1))
    nr = Ref{Int64}(0); code = Ref{Cint}(0); gp = zeros(Int64, max(na, 1))
    cx = _ctx()
    s = ccall((:sl_ret_dep, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Cint}, Int64, Ptr{Float64}, Int64,
              Ptr{Float64}, Ptr{Int64}, Ptr{UInt8}, Cint, Cint, Ref{Int64}, Ptr{Int64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int64},
              Ref{Cint}),
              cx, n, day, unit, hd, na, X, nz, Z, C_NULL, _grenze_ptr(grenze, n), drop_flat ? 1 : 0, regel, nr, rows, R, Zo,
              gp, code)
    _finish(cx, s)
    k = Int(nr[])
    # seit 1.6.7 fünfter Wert gap: Perioden ohne eigenen Kurs je Anlage
    return rows[1:k], reshape(R[1:k * na], k, na), reshape(Zo[1:k * nz], k, nz), Int(code[]), Int.(gp[1:na])
end

_hd_ptr(handel) = handel === nothing ? Ptr{Cint}(C_NULL) : Cint[h ? 1 : 0 for h in handel]

"Abschnittsgrenzen (seit 1.6.7): n Wahrheitswerte -> UInt8-Feld, nothing -> C_NULL."
function _grenze_ptr(g, n)
    g === nothing && return Ptr{UInt8}(C_NULL)
    length(g) == n || error("interner Fehler: grenze")
    return UInt8[x ? 1 : 0 for x in g]
end

"""Renditen je Element (`sl_ret_quot`): Rendite(b[i], a[i]) der Art art (0 einfach, 1 brutto, 2 log, ...); Form von b.
`bruch` (seit 1.6.7): Wahrheitswerte, deren Länge length(b) teilt (wiederholt, je Zeile einer Matrix): Paar über eine
Abschnittsgrenze -> NA (Regel 1)."""
function ret_paar(b::AbstractArray{Float64}, a::AbstractArray{Float64}, art::Integer; bruch = nothing)
    length(a) == length(b) || error("interner Fehler: ret_paar")
    bb = Array{Float64}(b); aa = Array{Float64}(a)
    out = similar(bb)
    n = length(bb)
    br = if bruch === nothing
        Ptr{UInt8}(C_NULL)
    else
        nb = length(bruch)
        (nb >= 1 && n % nb == 0) || error("interner Fehler: ret_paar: bruch")
        UInt8[bruch[mod(i - 1, nb) + 1] ? 1 : 0 for i in 1:n]
    end
    cx = _ctx()
    s = ccall((:sl_ret_quot, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Cint, Ptr{UInt8},
              Cint, Ptr{Float64}, Ptr{Int64}), cx, n, bb, 1, aa, 1, art, br, bruch === nothing ? 0 : 1, out, C_NULL)
    _finish(cx, s)
    out
end

"""Einfache Periodenrenditen (`sl_ret_opt`) auf den Zeilen lo..hi: unit 0 Tag (handel n Werte oder nothing), 1 Woche,
2 Monat -> (R nr x na, rows (1-basiert), ppy, partial, code, bad_col); `grenze` wie ret_dep."""
function ret_opt(day::Vector{Float64}, unit::Integer, handel, X::Matrix{Float64}, lo::Integer, hi::Integer, fenster::Bool,
                 drop_partial::Bool; grenze = nothing)
    n = length(day); na = size(X, 2)
    size(X, 1) == n || error("interner Fehler: ret_opt")
    cap = (n > 0 && hi >= lo) ? hi - lo + 2 : 1
    R = Vector{Float64}(undef, cap * max(na, 1)); rows = Vector{Int64}(undef, cap)
    nr = Ref{Int64}(0); ppy = Ref{Float64}(0.0); partial = Ref{Cint}(0); code = Ref{Cint}(0); bc = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_ret_opt, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Cint}, Int64, Ptr{Float64}, Int64,
              Int64, Cint, Cint, Ptr{UInt8}, Cint, Ref{Int64}, Ptr{Float64}, Ptr{Int64}, Ref{Float64}, Ref{Cint}, Ref{Cint},
              Ref{Int64}), cx, n, day, unit, _hd_ptr(handel), na, X, lo, hi, fenster ? 1 : 0, drop_partial ? 1 : 0,
              _grenze_ptr(grenze, n), 1, nr, R, rows, ppy, partial, code, bc)   # seit 1.6.7 Regel 1 (Lückenregel)
    _finish(cx, s)
    k = Int(nr[])
    return reshape(R[1:k * na], k, na), rows[1:k], ppy[], partial[] != 0, Int(code[]), Int(bc[])
end

"""Fensteranfang je Termin (`sl_ret_roll_lo`): lo (1-basiert, 0 = kein Fenster)."""
function ret_roll_lo(day::Vector{Float64}, unit::Integer, handel, rows::AbstractVector{<:Integer}, periods::Integer)
    r = Int64[x for x in rows]
    lo = Vector{Int64}(undef, length(r))
    cx = _ctx()
    s = ccall((:sl_ret_roll_lo, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Cint}, Int64, Ptr{Int64}, Int64,
              Ptr{Int64}), cx, length(day), day, unit, _hd_ptr(handel), length(r), r, periods, lo)
    _finish(cx, s)
    lo
end

"""Bruttorenditen je Kalenderperiode (`sl_ret_period_gross`): unit 2 Monat, 3 Quartal, 4 Jahr; X n x nc ->
(end, G nrow x nc, code, bad_col, bad_row, gap_n, gap_first, luecke); `grenze` wie ret_dep."""
function ret_period_gross(day::Vector{Float64}, unit::Integer, X::Matrix{Float64}; grenze = nothing)
    n = length(day); nc = size(X, 2)
    size(X, 1) == n || error("interner Fehler: ret_period_gross")
    cap = max(n, 1)
    e = Vector{Int64}(undef, cap); G = Vector{Float64}(undef, cap * max(nc, 1))
    ne = Ref{Int64}(0); nrow = Ref{Int64}(0); code = Ref{Cint}(0)
    bc = Ref{Int64}(0); br = Ref{Int64}(0); gn = Ref{Int64}(0); gf = Ref{Int64}(0); lk = zeros(Int64, max(nc, 1))
    cx = _ctx()
    # seit 1.6.7 Regel 1 (Lückenregel) und luecke je Spalte (achter Wert)
    s = ccall((:sl_ret_period_gross, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}, Ptr{UInt8},
              Cint, Ptr{Int64}, Ref{Int64}, Ptr{Float64}, Ref{Int64}, Ref{Cint}, Ref{Int64}, Ref{Int64}, Ref{Int64}, Ref{Int64},
              Ptr{Int64}), cx, n, day, unit, nc, X, _grenze_ptr(grenze, n), 1, e, ne, G, nrow, code, bc, br, gn, gf, lk)
    _finish(cx, s)
    k = Int(nrow[])
    return e[1:Int(ne[])], reshape(G[1:k * nc], k, nc), Int(code[]), Int(bc[]), Int(br[]), Int(gn[]), Int(gf[]),
           Int.(lk[1:nc])
end

"""Renditen der Kandidaten (`sl_ret_portfolio`): G nr x nall, len (Spalten je Kandidat), col (1-basiert), w -> M."""
function ret_portfolio(G::Matrix{Float64}, len::Vector{Int64}, col::Vector{Cint}, w::Vector{Float64})
    nr, nall = size(G)
    (sum(len) == length(col) == length(w)) || error("interner Fehler: ret_portfolio")
    M = Matrix{Float64}(undef, nr, length(len))
    cx = _ctx()
    s = ccall((:sl_ret_portfolio, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Int64}, Ptr{Cint},
              Ptr{Float64}, Ptr{Float64}), cx, nr, nall, G, length(len), len, col, w, M)
    _finish(cx, s)
    M
end

"""Renditeannahme von bootstrap_pooled (`sl_ret_target`): Kopie von g mal exp(log1p(target / 100) / ppy - mu); ohne
`len` (Zeilen je Land) Regel 0 (mu = Mittel aller Zeilen), sonst Regel 1 mit den Ländergewichten `cw` (oder nothing =
gleich): mu = gewichtete Summe der Mittel je Land."""
function ret_target(g::AbstractVector{Float64}, target::Real, ppy::Real, len = nothing, cw = nothing)
    out = Vector{Float64}(g)
    li = len === nothing ? Int64[] : Vector{Int64}(len)
    wv = cw === nothing ? nothing : Vector{Float64}(cw)
    wv !== nothing && length(wv) != length(li) && error("interner Fehler: ret_target: cw")
    cx = _ctx()
    s = ccall((:sl_ret_target, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cdouble, Cdouble, Int64, Ptr{Int64},
              Ptr{Float64}, Cint), cx, length(out), out, Float64(target), Float64(ppy), length(li),
              len === nothing ? C_NULL : li, wv === nothing ? C_NULL : wv, len === nothing ? 0 : 1)
    _finish(cx, s)
    out
end

"""Auswahl und Mischung von bootstrap_pooled (`sl_ret_pooled`): Gall ntot x nc, land/zeile (1-basiert), off je Land,
wcol (1-basiert), w (oder nothing) -> (A N x nc, Rp)."""
function ret_pooled(Gall::Matrix{Float64}, land::Vector{Float64}, zeile::Vector{Float64}, off::Vector{Int64},
                    wcol::Vector{Cint}, w)
    ntot, nc = size(Gall); N = length(land)
    length(zeile) == N || error("interner Fehler: ret_pooled")
    w === nothing || length(w) == length(wcol) || error("interner Fehler: ret_pooled w")
    A = Matrix{Float64}(undef, N, nc); Rp = Vector{Float64}(undef, N)
    cx = _ctx()
    s = ccall((:sl_ret_pooled, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64},
              Int64, Ptr{Int64}, Int64, Ptr{Cint}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}), cx, ntot, nc, Gall, N, land,
              zeile, length(off), off, length(wcol), wcol, w === nothing ? Ptr{Float64}(C_NULL) : Vector{Float64}(w), A, Rp)
    _finish(cx, s)
    A, Rp
end

"""Verschiebung der Rendite einer Spalte (`sl_ret_shift`): type 0 Renditen, 1 Kurse (o Zeitfolge 1-basiert oder
nothing) -> (out, shift)."""
function ret_shift(v::Vector{Float64}, type::Integer, o, target::Real, ppy::Real)
    n = length(v)
    oo = o === nothing ? Ptr{Int64}(C_NULL) : Int64[x for x in o]
    out = Vector{Float64}(undef, n); sh = Ref{Float64}(0.0)
    cx = _ctx()
    s = ccall((:sl_ret_shift, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Int64}, Cdouble, Cdouble,
              Ptr{Float64}, Ref{Float64}), cx, n, v, type, oo, Float64(target), Float64(ppy), out, sh)
    _finish(cx, s)
    out, sh[]
end
