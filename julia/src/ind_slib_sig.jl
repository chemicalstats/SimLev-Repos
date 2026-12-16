# julia/src/ind_slib_sig.jl – Signal-Bausteine (seit 1.7.0; core/slc_ind_sig.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Abschluss der Signale (sig_run; ind_signals.jl `_sig_out`), Bedingungen
# der signal_* mit Abschluss in einem Aufruf (sig_signal; Arten wie SL_SIG_*: "band", "momentum", "schwelle", "kreuz",
# "drawdown"), signal_state (sig_state; ind_tactical.jl) und signal_combine (sig_combine). Masken und Ergebnisse als
# Vector{Bool}. Gegenstücke: r/src/b_ind.cpp, python/src/_ext_ind.cpp. Die Aufrufer prüfen die Eingaben und bauen
# die Ergebnisobjekte.

const _SIG_ART = Dict("band" => 1, "momentum" => 2, "schwelle" => 3, "kreuz" => 4, "drawdown" => 5)

_sig_cint(v) = Cint[e ? Cint(1) : Cint(0) for e in v]

"Bedingungen bc, sc (Vector{Bool}) um `lag` verzögern; mit Maske `handel` auf deren Zeilen fortgeschrieben (`sl_sig_run`)."
function sig_run(handel, bc::AbstractVector{Bool}, sc::AbstractVector{Bool}, lag::Integer)
    m = length(bc)
    h = handel === nothing ? nothing : _sig_cint(handel)
    n = h === nothing ? m : length(h)
    out = Vector{Cint}(undef, 2n)
    cb = _sig_cint(bc); cs = _sig_cint(sc)
    cx = _ctx()
    s = ccall((:sl_sig_run, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Cint}, Int64, Int64, Ptr{Cint}, Int64, Ptr{Cint}, Int64, Float64, Ptr{Cint},
               Ptr{Cint}),
              cx, n, h === nothing ? C_NULL : h, m, length(cb), cb, length(cs), cs, Int64(lag), 0.0, out,
              pointer(out, n + 1))
    _finish(cx, s)
    return Bool[out[i] != 0 for i in 1:n], Bool[out[n+i] != 0 for i in 1:n]
end

"Bedingungen der Art `art` auf den Handelstagen (x, y je m Werte; y darf `nothing` sein) und Abschluss (`sl_sig_signal`)."
function sig_signal(art::AbstractString, handel, x::Vector{Float64}, y, par::Vector{Float64}, lag::Integer)
    m = length(x)
    h = handel === nothing ? nothing : _sig_cint(handel)
    n = h === nothing ? m : length(h)
    out = Vector{Cint}(undef, 2n)
    yv = y === nothing ? nothing : convert(Vector{Float64}, y)
    cx = _ctx()
    s = ccall((:sl_sig_signal, LIBSLC), Cint,
              (Ptr{Cvoid}, Cint, Int64, Ptr{Cint}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Ptr{Float64},
               Int64, Float64, Ptr{Cint}, Ptr{Cint}),
              cx, Cint(_SIG_ART[art]), n, h === nothing ? C_NULL : h, m, length(x), x,
              yv === nothing ? 0 : length(yv), yv === nothing ? C_NULL : yv, Cint(length(par)), par, Int64(lag), 1.0,
              out, pointer(out, n + 1))   # Gleichstandsregel (seit 1.7.0)
    _finish(cx, s)
    return Bool[out[i] != 0 for i in 1:n], Bool[out[n+i] != 0 for i in 1:n]
end

"signal_state (`sl_sig_state`): buy, sell als Float64 (0/1, fehlend NaN/NA)."
function sig_state(buy::Vector{Float64}, sell::Vector{Float64}, initial::Bool)
    n = length(buy)
    out = Vector{Cint}(undef, n)
    cx = _ctx()
    s = ccall((:sl_sig_state, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Ptr{Cint}),
              cx, n, buy, length(sell), sell, Cint(initial), out)
    _finish(cx, s)
    return Bool[v != 0 for v in out]
end

"signal_combine einer Seite (`sl_sig_combine`): V n × k (0/1, fehlend NaN); alle = and-Seite. (Werte 0/1/typemin(Cint), NA dabei)"
function sig_combine(V::Matrix{Float64}, alle::Bool)
    n, k = size(V)
    out = Vector{Cint}(undef, n); mit_na = Ref{Cint}(0); quelle = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_sig_combine, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Cint, Int64, Ptr{Cint}, Cint, Ptr{Cint}, Ref{Cint},
               Ref{Cint}),
              cx, n, Cint(k), length(V), V, Cint(alle), 0, C_NULL, Cint(0), out, mit_na, quelle)
    _finish(cx, s)
    return out, mit_na[] != 0
end
