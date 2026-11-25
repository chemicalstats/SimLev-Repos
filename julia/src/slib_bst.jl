# julia/src/slib_bst.jl – Hilfsrechnungen des Bootstraps (seit 1.6.7; core/slc_bst.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Zuteilung der Pfade auf ESS-Kombinationen (bst_ess_alloc), Randschätzung
# (bst_fit_tail), Vorbereitung von evt/tails (bst_tail_info), Regime aus rollierender Volatilität (bst_regime_info),
# Vorbereitung der MS-GARCH-Verfahren nach dem Fit (bst_ms_info) und Richtung der Kennzahlen (bst_richtung); Aufrufer
# bootstrap.jl. Gegenstücke: r/src/bst_r.cpp, python/src/_ext_slc_bst.cpp. Die Aufrufer prüfen die Eingaben und setzen
# Namen und Meldungen aus den Codes.

"Zuteilung: (n_variants, weight_alloc, n_sims, total, weight, n_zero) (`sl_bst_ess_alloc`; group 1..G oder nothing)."
function bst_ess_alloc(ess::Vector{Float64}, group::Union{Nothing,Vector{Int32}}, budget::Float64)
    m = length(ess)
    nv = Vector{Float64}(undef, m); wa = similar(nv); ns = similar(nv); tot = similar(nv); w = similar(nv)
    nz = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_bst_ess_alloc, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Int32}, Float64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
               Ptr{Float64}, Ref{Int64}),
              cx, m, ess, group === nothing ? C_NULL : group, budget, nv, wa, ns, tot, w, nz)
    _finish(cx, s)
    return nv, wa, ns, tot, w, Int(nz[])
end

"Randschätzung: (out = [thresh, scale, shape], Stufe 1–4, Zahl der Überschreitungen, Maske, Code) (`sl_bst_fit_tail`)."
function bst_fit_tail(x::Vector{Float64}, prob::Float64, left::Bool)
    n = length(x)
    out = Vector{Float64}(undef, 3); mask = zeros(UInt8, n)
    meth = Ref{Cint}(0); ne = Ref{Int64}(0); code = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_bst_fit_tail, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Cint, Cint, Ptr{Float64}, Ref{Cint}, Ref{Int64}, Ptr{UInt8}, Ref{Cint}),
              cx, n, x, prob, left ? 1 : 0, 0, out, meth, ne, mask, code)
    _finish(cx, s)
    return out, Int(meth[]), Int(ne[]), mask .!= 0, Int(code[])
end

"evt (art 1) bzw. tails (art 2): (out_l, out_r, Stufen, Überschreitungen, mask_l, mask_r, bulk, Code, Seite) (`sl_bst_tail_info`)."
function bst_tail_info(x::Vector{Float64}, prob::Float64, art::Int, both::Bool)
    n = length(x)
    ol = Vector{Float64}(undef, 3); orr = Vector{Float64}(undef, 3)
    ml = zeros(UInt8, n); mr = zeros(UInt8, n); bk = zeros(UInt8, n)
    meth = zeros(Cint, 2); ne = zeros(Int64, 2); code = Ref{Cint}(0); seite = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_bst_tail_info, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Cint, Cint, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Cint}, Ptr{Int64},
               Ptr{UInt8}, Ptr{UInt8}, Ptr{UInt8}, Ref{Cint}, Ref{Cint}),
              cx, n, x, prob, art, both ? 1 : 0, 0, ol, orr, meth, ne, ml, mr, bk, code, seite)
    _finish(cx, s)
    return ol, orr, Int.(meth), Int.(ne), ml .!= 0, mr .!= 0, bk .!= 0, Int(code[]), Int(seite[])
end

"Regime aus rollierender Volatilität: (vol, Regime, Übergangsmatrix) (`sl_bst_regime_info`; day nothing = Fenster in Zeilen)."
function bst_regime_info(x::Vector{Float64}, day::Union{Nothing,Vector{Float64}}, window::Float64, K::Int)
    n = length(x)
    vol = Vector{Float64}(undef, n); reg = Vector{Int32}(undef, n); P = Matrix{Float64}(undef, max(K, 0), max(K, 0))
    cx = _ctx()
    s = ccall((:sl_bst_regime_info, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Float64, Cint, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}),
              cx, n, x, day === nothing ? C_NULL : day, window, K, vol, reg, P)
    _finish(cx, s)
    return vol, reg, P
end

"MS-GARCH nach dem Fit: (mu, phi, lambda, unc, delta, z, stat, pool_n) (`sl_bst_ms_info`)."
function bst_ms_info(ex::Vector{Float64}, reg::Vector{Int32}, s2::Vector{Float64}, om::Vector{Float64}, al::Vector{Float64},
                     be::Vector{Float64}, ga::Vector{Float64}, P::Matrix{Float64}, ar_gm::Bool, tvtp::Bool)
    n = length(ex); K = length(om)
    mu = Vector{Float64}(undef, K); phi = similar(mu); lam = similar(mu); unc = similar(mu); stat = similar(mu)
    delta = Matrix{Float64}(undef, K, K); z = Vector{Float64}(undef, n); pn = Vector{Int64}(undef, K)
    cx = _ctx()
    s = ccall((:sl_bst_ms_info, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Cint, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
               Ptr{Float64}, Ptr{Float64}, Cint, Cint, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
               Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int64}),
              cx, n, K, ex, reg, s2, om, al, be, ga, P, ar_gm ? 1 : 0, tvtp ? 1 : 0, 1, mu, phi, lam, unc, delta, z, stat, pn)
    _finish(cx, s)
    return mu, phi, lam, unc, delta, z, stat, pn
end

"Richtung einer Kennzahl im gepaarten Vergleich: 1 = kleiner ist besser, 0 = größer ist besser, mit `regel = 1` (seit
1.6.7) 2 = neutral (`sl_bst_richtung`)."
bst_richtung(m::AbstractString; regel::Integer = 0) =
    Int(ccall((:sl_bst_richtung, LIBSLC), Cint, (Cstring, Cint), String(m), Cint(regel)))
