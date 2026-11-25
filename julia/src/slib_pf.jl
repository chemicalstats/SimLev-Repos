# julia/src/slib_pf.jl – Portfolio-Schätzer (seit 1.6.7; core/slc_pf.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Kovarianzschätzer (pf_cov), Risikoparität (pf_risk_parity), Hierarchical
# Risk Parity (pf_hrp) und die Masken einer Aufteilung von portfolio_cpcv (pf_cpcv_masks); Aufrufer optimize.jl.
# Gegenstücke: r/src/pf_r.cpp, python/src/_ext_slc_pf.cpp. Die Aufrufer prüfen die Eingaben und setzen Namen und
# Meldungen aus den Codes.

"Kovarianzschätzer (1 sample … 6 gerber_a1) mal `scale`: (S, Code, Warnstellen von cov2cor, Text bei Code 4) (`sl_pf_cov`)."
function pf_cov(R::Matrix{Float64}, type::Int, scale::Float64)
    T, N = size(R)
    S = Matrix{Float64}(undef, N, N)
    code = Ref{Cint}(0); nw = Ref{Cint}(0)
    w = Vector{Cint}(undef, 16)
    cx = _ctx()
    s = ccall((:sl_pf_cov, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Cint, Float64, Ptr{Float64}, Ref{Cint}, Ptr{Cint}, Cint, Ref{Cint}),
              cx, T, N, R, type, scale, S, code, w, 16, nw)
    msg = code[] == 4 ? unsafe_string(ccall((:sl_ctx_msg, LIBSLC), Cstring, (Ptr{Cvoid},), cx)) : ""
    _finish(cx, s)
    return S, Int(code[]), Int[w[i] for i in 1:min(Int(nw[]), 16)], msg
end

"Risikoparität: (w, Code, sqrt-Warnung, Zahl der log-Warnungen, Text bei Code 4) (`sl_pf_risk_parity`)."
function pf_risk_parity(S::Matrix{Float64}, b::Vector{Float64})
    N = length(b)
    size(S) == (N, N) || error("interner Fehler: pf_risk_parity: S")
    w = Vector{Float64}(undef, N)
    code = Ref{Cint}(0)
    nw = zeros(Int64, 2)
    cx = _ctx()
    s = ccall((:sl_pf_risk_parity, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ref{Cint}, Ptr{Int64}),
              cx, N, S, b, w, code, nw)
    msg = code[] == 4 ? unsafe_string(ccall((:sl_ctx_msg, LIBSLC), Cstring, (Ptr{Cvoid},), cx)) : ""
    _finish(cx, s)
    return w, Int(code[]), Int(nw[1]), Int(nw[2]), msg
end

"Hierarchical Risk Parity: (w, cov2cor-Warnung, Code) (`sl_pf_hrp`)."
function pf_hrp(S::Matrix{Float64})
    N = size(S, 2)
    size(S, 1) == N || error("interner Fehler: pf_hrp: S")
    w = Vector{Float64}(undef, N)
    nw = Ref{Cint}(0); code = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_pf_hrp, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Float64}, Ptr{Float64}, Ref{Cint}, Ref{Cint}),
              cx, N, S, w, nw, code)
    _finish(cx, s)
    return w, nw[] != 0, Int(code[])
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
