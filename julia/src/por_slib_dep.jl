# julia/src/por_slib_dep.jl – Entropy Pooling (seit 1.7.0; core/slc_por_scen.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Vorbereitung und Lösung des Entropy Pooling (scen_ep_prep,
# scen_ep_solve) und gewichtete Kennzahlen der Szenarien (scen_wstats). Gegenstücke: r/src/b_por.cpp,
# python/src/_ext_por.cpp. Die Aufrufer prüfen die Eingaben und setzen Namen und Texte.

"""Entropy Pooling, Vorbereitung (`sl_scen_ep_prep`): X T x K, prior nothing oder T Werte, own/ctr K
-> (p T, m0 K, sdc K, flat K)."""
function scen_ep_prep(X::Matrix{Float64}, prior, own::Vector{Bool}, ctr::Vector{Float64})
    T, K = size(X)
    (length(own) == K && length(ctr) == K && (prior === nothing || length(prior) == T)) || error("interner Fehler: scen_ep_prep")
    pr = prior === nothing ? Ptr{Float64}(C_NULL) : Vector{Float64}(prior)
    p = Vector{Float64}(undef, T); m0 = Vector{Float64}(undef, K); sdc = Vector{Float64}(undef, K); flat = zeros(UInt8, K)
    ow = UInt8.(own)
    cx = _ctx()
    s = GC.@preserve pr ccall((:sl_scen_ep_prep, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64},
              Ptr{Float64}, Ptr{UInt8}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{UInt8}), cx,
              Int64(T), Cint(K), Int64(length(X)), X, pr isa Vector ? pointer(pr) : pr, ow, Int64(length(ctr)), ctr, p,
              m0, sdc, flat)
    _finish(cx, s)
    return p, m0, sdc, flat .!= 0
end

"""Entropy Pooling, Annahmen und Lösung (`sl_scen_ep_solve`): X T x K, F T x nf, Bauplan je Zeile (art, j1, j2, c1,
c2, val, s1, s2, sg), p T -> (q T, viol m, vmax, effn, code, conv)."""
function scen_ep_solve(X::Matrix{Float64}, F::Matrix{Float64}, art::Vector{Int32}, j1::Vector{Int32}, j2::Vector{Int32},
                       c1::Vector{Float64}, c2::Vector{Float64}, val::Vector{Float64}, s1::Vector{Float64},
                       s2::Vector{Float64}, sg::Vector{Int32}, p::Vector{Float64}; regel::Integer = 0)
    T, K = size(X); m = length(art)
    (size(F, 1) == T && length(p) == T && all(v -> length(v) == m, (j1, j2, c1, c2, val, s1, s2, sg)) && m <= 46340) ||
        error("interner Fehler: scen_ep_solve")
    q = Vector{Float64}(undef, T); viol = Vector{Float64}(undef, m)
    vmax = Ref{Float64}(0.0); effn = Ref{Float64}(0.0); code = Ref{Cint}(0); conv = Ref{Cint}(0)
    cx = _ctx_intr()
    s = ccall((:sl_scen_ep_solve, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Cint, Int64,
              Ptr{Float64}, Cint, Ptr{Int32}, Int64, Ptr{Int32}, Int64, Ptr{Int32}, Int64, Ptr{Float64}, Int64,
              Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Int32},
              Ptr{Float64}, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ref{Float64}, Ref{Float64}, Ref{Cint},
              Ref{Cint}), cx, Int64(T), Cint(K), Int64(length(X)), X, Cint(size(F, 2)), Int64(length(F)), F, Cint(m),
              art, Int64(length(j1)), j1, Int64(length(j2)), j2, Int64(length(c1)), c1, Int64(length(c2)), c2,
              Int64(length(val)), val, Int64(length(s1)), s1, Int64(length(s2)), s2, Int64(length(sg)), sg, p,
              Cint(regel), q, C_NULL, viol, vmax, effn, code, conv)
    if s == _SL_EINTR
        ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
        throw(InterruptException())
    end
    _finish(cx, s)
    return q, viol, vmax[], effn[], Int(code[]), Int(conv[])
end

"""Entropy Pooling, Zusammenfassung (`sl_scen_wstats`): X T x K (die ersten ka Spalten = assets), p, q
-> (summ K x 4, R ka x ka, cw)."""
function scen_wstats(X::Matrix{Float64}, ka::Integer, p::Vector{Float64}, q::Vector{Float64})
    T, K = size(X)
    (1 <= ka <= K && length(p) == T && length(q) == T) || error("interner Fehler: scen_wstats")
    summ = Matrix{Float64}(undef, K, 4); R = Matrix{Float64}(undef, ka, ka); cw = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_scen_wstats, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Cint, Cint, Int64, Ptr{Float64}, Ptr{Float64},
              Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Cint}), cx, Int64(T), Cint(K),
              Cint(ka), Int64(length(X)), X, p, Int64(length(q)), q, Int64(length(summ)), summ, Int64(length(R)), R,
              cw)
    _finish(cx, s)
    return summ, R, Int(cw[])
end
