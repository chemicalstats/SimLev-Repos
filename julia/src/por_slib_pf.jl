# julia/src/por_slib_pf.jl – Portfolio-Schätzer (seit 1.7.0; core/slc_por_pf.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Kovarianzschätzer (pf_cov) und Masken der kombinatorischen
# Kreuzvalidierung (pf_cpcv_masks); Aufrufer por_optimize.jl. Gegenstücke: r/src/b_por.cpp, python/src/_ext_por.cpp.
# Die Aufrufer prüfen die Eingaben und bauen die Ergebnisobjekte.

"Kovarianzschätzer (1 sample … 6 gerber_a1) mal `scale`: (S, Code, Warnstellen von cov2cor, Text bei Code 4) (`sl_pf_cov`)."
function pf_cov(R::Matrix{Float64}, type::Int, scale::Float64)
    T, N = size(R)
    S = Matrix{Float64}(undef, N, N)
    code = Ref{Cint}(0); nw = Ref{Cint}(0)
    w = Vector{Cint}(undef, 16)
    cx = _ctx()
    s = ccall((:sl_pf_cov, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Cint, Float64, Int64, Ptr{Float64}, Ref{Cint}, Ptr{Cint},
               Cint, Ref{Cint}), cx, T, N, Int64(length(R)), R, type, scale, Int64(length(S)), S, code, w, 16, nw)
    msg = code[] == 4 ? unsafe_string(ccall((:sl_ctx_msg, LIBSLC), Cstring, (Ptr{Cvoid},), cx)) : ""
    _finish(cx, s)
    return S, Int(code[]), Int[w[i] for i in 1:min(Int(nw[]), 16)], msg
end

"Masken einer Aufteilung von portfolio_cpcv: (test, train) (`sl_pf_cpcv_masks`)."
function pf_cpcv_masks(grp::Vector{Int32}, combo::Vector{Int32}, purge::Integer, embargo::Integer)
    T = length(grp)
    te = Vector{UInt8}(undef, T); tr = Vector{UInt8}(undef, T)
    cx = _ctx()
    s = ccall((:sl_pf_cpcv_masks, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Int32}, Cint, Ptr{Int32}, Int64, Int64, Ptr{UInt8}, Ptr{UInt8}),
              cx, T, grp, length(combo), combo, Int64(purge), Int64(embargo), te, tr)
    _finish(cx, s)
    return te .!= 0, tr .!= 0
end
