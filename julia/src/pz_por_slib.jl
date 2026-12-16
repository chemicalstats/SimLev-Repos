# julia/src/pz_por_slib.jl – Prüfzugang POR im Modul SLib: Einheiten, die nur die Tests erreichen (aus por_slib_pf.jl).

"Risikoparität: (w, Code, sqrt-Warnung, Zahl der log-Warnungen, Text bei Code 4) (`sl_pf_risk_parity`)."
function pf_risk_parity(S::Matrix{Float64}, b::Vector{Float64})
    N = length(b)
    size(S) == (N, N) || error("interner Fehler: pf_risk_parity: S")
    w = Vector{Float64}(undef, N)
    code = Ref{Cint}(0)
    nw = zeros(Int64, 2)
    cx = _ctx()
    s = ccall((:sl_pf_risk_parity, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64},
              Ptr{Float64}, Ref{Cint}, Int64, Ptr{Int64}), cx, N, Int64(length(S)), S, Int64(length(b)), b, w, code,
              Int64(length(nw)), nw)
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
    s = ccall((:sl_pf_hrp, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Int64, Ptr{Float64}, Ptr{Float64}, Ref{Cint}, Ref{Cint}),
              cx, N, Int64(length(S)), S, w, nw, code)
    _finish(cx, s)
    return w, nw[] != 0, Int(code[])
end

function simlev_c_min_cvar_core(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17)
    ccall((:simlev_c_min_cvar_core, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Int64, Float64, Ptr{Float64}, Int64,
          Ptr{Float64}, Int64, Ptr{Float64}, Int64, Float64, Ptr{Float64}, Int64, Int64, Ptr{Float64}, Int64), x1, x2,
          x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16, x17)
end

function simlev_c_proj_box_simplex(x1, x2, x3, x4, x5, x6, x7)
    ccall((:simlev_c_proj_box_simplex, LIBSLC), Cint, (Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Int64,
          Ptr{Float64}), x1, x2, x3, x4, x5, x6, x7)
end

function simlev_c_qp_box_simplex(x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15)
    ccall((:simlev_c_qp_box_simplex, LIBSLC), Cint, (Ptr{Float64}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64},
          Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Float64, Int64, Float64, Ptr{Float64}), x1, x2, x3, x4, x5,
          x6, x7, x8, x9, x10, x11, x12, x13, x14, x15)
end
