# julia/src/boo_slib_bst.jl – Hilfsrechnungen des Bootstraps (seit 1.7.0; core/slc_boo_bst.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Zuteilung der Pfade auf ESS-Kombinationen (bst_ess_alloc),
# Vorbereitung von evt/tails (bst_tail_info), Regime aus rollierender Volatilität (bst_regime_info) und Vorbereitung der
# MS-GARCH-Verfahren nach dem Fit (bst_ms_info); Aufrufer boo_bootstrap.jl. Gegenstücke: r/src/b_boo.cpp,
# python/src/_ext_boo.cpp. Die Aufrufer prüfen die Eingaben und setzen Namen und Meldungen aus den Codes.

"Zuteilung: (n_variants, weight_alloc, n_sims, total, weight, n_zero) (`sl_bst_ess_alloc`; group 1..G oder nothing)."
function bst_ess_alloc(ess::Vector{Float64}, group::Union{Nothing,Vector{Int32}}, budget::Float64)
    m = length(ess)
    nv = Vector{Float64}(undef, m); wa = similar(nv); ns = similar(nv); tot = similar(nv); w = similar(nv)
    nz = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_bst_ess_alloc, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Float64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
               Ptr{Float64}, Ptr{Float64}, Ref{Int64}),
              cx, m, ess, Int64(group === nothing ? 0 : length(group)), group === nothing ? C_NULL : group, budget, nv,
              wa, ns, tot, w, nz)
    _finish(cx, s)
    return nv, wa, ns, tot, w, Int(nz[])
end

"evt (art 1) bzw. tails (art 2): (out_l, out_r, Stufen, Überschreitungen, mask_l, mask_r, bulk, Code, Seite) (`sl_bst_tail_info`)."
function bst_tail_info(x::Vector{Float64}, prob::Float64, art::Int, both::Bool)
    n = length(x)
    ol = Vector{Float64}(undef, 3); orr = Vector{Float64}(undef, 3)
    ml = zeros(UInt8, n); mr = zeros(UInt8, n); bk = zeros(UInt8, n)
    meth = zeros(Cint, 2); ne = zeros(Int64, 2); code = Ref{Cint}(0); seite = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_bst_tail_info, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Cint, Cint, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64},
               Int64, Ptr{Cint}, Int64, Ptr{Int64}, Ptr{UInt8}, Ptr{UInt8}, Ptr{UInt8}, Ref{Cint}, Ref{Cint}),
              cx, n, x, prob, art, both ? 1 : 0, 0, Int64(length(ol)), ol, Int64(length(orr)), orr, Int64(length(meth)),
              meth, Int64(length(ne)), ne, ml, mr, bk, code, seite)
    _finish(cx, s)
    return ol, orr, Int.(meth), Int.(ne), ml .!= 0, mr .!= 0, bk .!= 0, Int(code[]), Int(seite[])
end

"Regime aus rollierender Volatilität: (vol, Regime, Übergangsmatrix) (`sl_bst_regime_info`; day nothing = Fenster in Zeilen)."
function bst_regime_info(x::Vector{Float64}, day::Union{Nothing,Vector{Float64}}, window::Float64, K::Int)
    n = length(x)
    vol = Vector{Float64}(undef, n); reg = Vector{Int32}(undef, n); P = Matrix{Float64}(undef, max(K, 0), max(K, 0))
    cx = _ctx()
    s = ccall((:sl_bst_regime_info, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Cint, Ptr{Float64}, Ptr{Int32}, Int64,
               Ptr{Float64}),
              cx, n, x, Int64(day === nothing ? 0 : length(day)), day === nothing ? C_NULL : day, window, K, vol, reg,
              Int64(length(P)), P)
    _finish(cx, s)
    return vol, reg, P
end

"MS-GARCH nach dem Fit: (mu, phi, lambda, unc, delta, z, stat, pool_n, h0, kenn) (`sl_bst_ms_info`; h0 und kenn seit 1.7.1)."
function bst_ms_info(ex::Vector{Float64}, reg::Vector{Int32}, s2::Vector{Float64}, om::Vector{Float64}, al::Vector{Float64},
                     be::Vector{Float64}, ga::Vector{Float64}, P::Matrix{Float64}, ar_gm::Bool, tvtp::Bool)
    n = length(ex); K = length(om)
    mu = Vector{Float64}(undef, K); phi = similar(mu); lam = similar(mu); unc = similar(mu); stat = similar(mu)
    delta = Matrix{Float64}(undef, K, K); z = Vector{Float64}(undef, n); pn = Vector{Int64}(undef, K)
    h0 = Matrix{Float64}(undef, K, K); kenn = Vector{Float64}(undef, 3)
    cx = _ctx()
    s = ccall((:sl_bst_ms_info, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Cint, Ptr{Float64}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Ptr{Float64}, Int64,
               Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Cint, Cint,
               Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
               Ptr{Int64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}),
              cx, n, K, ex, Int64(length(reg)), reg, Int64(length(s2)), s2, om, Int64(length(al)), al,
              Int64(length(be)), be, Int64(length(ga)), ga, Int64(length(P)), P, ar_gm ? 1 : 0, tvtp ? 1 : 0, 1, mu,
              phi, lam, unc, Int64(length(delta)), delta, z, stat, pn, Int64(length(h0)), h0, Int64(length(kenn)), kenn)
    _finish(cx, s)
    return mu, phi, lam, unc, delta, z, stat, pn, h0, kenn
end
