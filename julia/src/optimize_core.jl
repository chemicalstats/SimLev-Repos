# OptimizeCore – Optimierungskerne aus core/research_core_impl.h (geteilte C++-Kerne)
#
#   proj_box_simplex   exakte Projektion auf {w : sum w = 1, lo <= w <= hi}
#                      (Knickpunkt-Verfahren), `.proj_box_simplex`
#   qp_box_simplex     min 0.5 w'Qw + c'w auf dem beschränkten Simplex
#                      (FISTA mit adaptivem Neustart), `.qp_box_simplex`
#   min_cvar_core      minimaler CVaR (geglättete Rockafellar-Uryasev-
#                      Formulierung, FISTA mit Schrittweitensuche), `.min_cvar_core`
#   min_cdar_core      minimaler CDaR (projizierter Subgradient), `.min_cdar_core`
#   opt_weights        Gewichte von `.opt_core` (seit 1.6.7; alle Verfahren samt der Suche entlang der
#                      Effizienzgrenze, bis 1.6.6 `qp_max_ratio` und je Programm ein Aufruf), `C_opt_weights`
#   frontier           Effizienzgrenze von `portfolio_frontier` (seit 1.6.7), `C_frontier`
#
# Es rechnen die geteilten Kerne wie in R und Python über die C-ABI-Hülle core/simlev_cabi.cpp (CAbi).
# Der frühere Julia-Port samt der Nachbildung von libstdc++ `std::sort`/`std::nth_element` und
# `quantile7` ist seit 1.2.0 entfallen. Gegenstück zu python/simlev/_optimize_core.py.
module OptimizeCore

import ..SimLev
using ..SimLev: CAbi, LIBSLC
using ..SimLev: chk_stop   # pruefen.jl (seit 1.6.5)

export proj_box_simplex, qp_box_simplex, min_cvar_core, min_cdar_core, opt_weights, frontier

# ── Eingaben ────────────────────────────────────────────────────────────────

_fl(x::Real) = Float64[Float64(x)]
_fl(x::AbstractVector) = Float64[Float64(v) for v in x]
_fl(x::SimLev.RVector) = Float64[Float64(v) for v in x.values]
_fl(x::AbstractMatrix) = Float64[Float64(v) for v in vec(x)]
_fl(x::Tuple) = Float64[Float64(v) for v in x]

_mat(x::SimLev.NamedMat) = Matrix{Float64}(x.data)
_mat(x::AbstractMatrix) = Matrix{Float64}(x)
_mat(x::AbstractVector) = reshape(Float64[Float64(v) for v in x], :, 1)
_mat(x::Real) = fill(Float64(x), 1, 1)

# Schutz vor Zugriffen außerhalb der Felder (Meldungen wie die Python-Hülle)
function _need(v::Vector{Float64}, n::Int, fn::String, name::String)
    length(v) >= n || chk_stop("c.m_need", fn, name, length(v), n)
    return v
end

"""
    proj_box_simplex(v, lo, hi)

`.proj_box_simplex(v, lo, hi)`: euklidische Projektion von `v` auf
{w : sum(w) = 1, lo <= w <= hi}.
"""
function proj_box_simplex(v, lo, hi)
    vv = _fl(v); n = length(vv)
    lo = _need(_fl(lo), n, "proj_box_simplex", "lo"); hi = _need(_fl(hi), n, "proj_box_simplex", "hi")
    out = Vector{Float64}(undef, n)
    CAbi.check(ccall((:simlev_c_proj_box_simplex, LIBSLC), Cint,
                     (Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}), vv, lo, hi, n, out))
    return out
end

"""
    qp_box_simplex(Q, cvec, lo, hi, w0, L, maxit, tol)

`.qp_box_simplex`: FISTA mit adaptivem Neustart für min 0.5 w'Qw + c'w auf
dem beschränkten Simplex; `L` Lipschitz-Konstante (größter Eigenwert von Q).
"""
function qp_box_simplex(Q, cvec, lo, hi, w0, L, maxit, tol)
    Qm = _mat(Q)
    nr, n = size(Qm)
    fn = "qp_box_simplex"
    nr >= n || error(SimLev.chk_msg("m.qp_box_simplex", fn))
    c = _need(_fl(cvec), n, fn, "cvec"); lo = _need(_fl(lo), n, fn, "lo"); hi = _need(_fl(hi), n, fn, "hi")
    w0 = _need(_fl(w0), n, fn, "w0")
    out = Vector{Float64}(undef, n)
    CAbi.check(ccall((:simlev_c_qp_box_simplex, LIBSLC), Cint,
                     (Ptr{Float64}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
                      Ptr{Float64}, Int64, Float64, Int64, Float64, Ptr{Float64}),
                     Qm, nr, n, c, length(c), lo, length(lo), hi, length(hi), w0, length(w0), Float64(L),
                     Int(maxit), Float64(tol), out))
    return out
end

"""
    min_cvar_core(R, alpha, lo, hi, w0, zeta0, scales, maxit)

`.min_cvar_core`: minimaler CVaR der Renditematrix `R` (Zeilen = Perioden)
mit geglätteter Rockafellar-Uryasev-Formulierung; je Glättung aus `scales`
FISTA mit Schrittweitensuche, Start `w0`, `zeta0`.
"""
function min_cvar_core(R, alpha, lo, hi, w0, zeta0, scales, maxit)
    Rm = _mat(R)
    T, N = size(Rm)
    fn = "min_cvar_core"
    lo = _need(_fl(lo), N, fn, "lo"); hi = _need(_fl(hi), N, fn, "hi"); w0 = _need(_fl(w0), N, fn, "w0")
    sc = _fl(scales)
    out = Vector{Float64}(undef, N + 1)        # seit 1.6.5: N Gewichte + Grenzmerker
    CAbi.check(ccall((:simlev_c_min_cvar_core, LIBSLC), Cint,
                     (Ptr{Float64}, Int64, Int64, Float64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
                      Int64, Float64, Ptr{Float64}, Int64, Int64, Ptr{Float64}),
                     Rm, T, N, Float64(alpha), lo, length(lo), hi, length(hi), w0, length(w0), Float64(zeta0),
                     sc, length(sc), Int(maxit), out))
    return out
end

"""
    min_cdar_core(R, alpha, lo, hi, iters)

`.min_cdar_core`: minimaler Conditional Drawdown at Risk (projizierter
Subgradient, bestes Iterat).
"""
function min_cdar_core(R, alpha, lo, hi, iters)
    Rm = _mat(R)
    T, N = size(Rm)
    fn = "min_cdar_core"
    lo = _need(_fl(lo), N, fn, "lo"); hi = _need(_fl(hi), N, fn, "hi")
    out = Vector{Float64}(undef, N)
    CAbi.check(ccall((:simlev_c_min_cdar_core, LIBSLC), Cint,
                     (Ptr{Float64}, Int64, Int64, Float64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Int64,
                      Ptr{Float64}),
                     Rm, T, N, Float64(alpha), lo, length(lo), hi, length(hi), Int(iters), out))
    return out
end

# Kontext der C-Bibliothek für den Text bei Code 4 (Fehler eines Bausteins); gibt den Text zurück
function _ctx_call(f)
    cx = SimLev.SLib._ctx()
    try
        rc = f(cx)
        msg = unsafe_string(ccall((:sl_ctx_msg, LIBSLC), Cstring, (Ptr{Cvoid},), cx))
        CAbi.check(rc)
        return msg
    finally
        ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
    end
end

"""
    opt_weights(R, S, mu, lo, hi, budget, ppy, method, risk_free, risk_aversion, alpha, coarse)

Gewichte eines Optimierungsschritts (seit 1.7.0, Kern `opt_weights`): `(w, code, warn 8, info, Text bei Code 4)` wie R
`C_opt_weights`; `mu` (Prozent, je Spalte) und `budget` je `nothing` oder ein Wert je Spalte.
"""
function opt_weights(R::Matrix{Float64}, S::Matrix{Float64}, mu, lo, hi, budget, ppy, method::Int, risk_free, risk_aversion,
                     alpha, coarse::Bool)
    T, N = size(R)
    size(S) == (N, N) || error("interner Fehler: opt_weights: S")
    lo = _need(_fl(lo), N, "opt_weights", "lo"); hi = _need(_fl(hi), N, "opt_weights", "hi")
    muv = mu === nothing ? nothing : _need(_fl(mu), N, "opt_weights", "mu")
    bv = budget === nothing ? nothing : _need(_fl(budget), N, "opt_weights", "budget")
    # seit 1.6.7 regel 1: max_sharpe ohne Überrendite > 0 -> Minimum-Varianz-Portfolio (info Bit 0)
    par = Float64[ppy, method, risk_free, risk_aversion, alpha, coarse ? 1 : 0, 1]
    w = Vector{Float64}(undef, N); warn = Vector{Float64}(undef, 8); ci = zeros(Int32, 2)
    msg = _ctx_call() do cx
        ccall((:simlev_c_opt_weights, LIBSLC), Cint,
              (Ptr{Float64}, Int64, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
               Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Ptr{Cvoid}),
              R, T, N, S, muv === nothing ? C_NULL : muv, lo, hi, bv === nothing ? C_NULL : bv, par, w, warn, ci, cx)
    end
    return w, Int(ci[1]), Int[Int(v) for v in warn], Int(ci[2]), ci[1] == 4 ? msg : ""
end

"""
    frontier(R, S, lo, hi, ppy, n, risk_free)

Effizienzgrenze (seit 1.7.0, Kern `frontier`): `(W n x N, ret, vol, sharpe, keep, m, avol, nneg, code, Text)` wie R
`C_frontier`.
"""
function frontier(R::Matrix{Float64}, S::Matrix{Float64}, lo, hi, ppy, n::Int, risk_free)
    T, N = size(R)
    size(S) == (N, N) || error("interner Fehler: frontier: S")
    lo = _need(_fl(lo), N, "frontier", "lo"); hi = _need(_fl(hi), N, "frontier", "hi")
    W = Matrix{Float64}(undef, n, N)
    ret = Vector{Float64}(undef, n); vol = Vector{Float64}(undef, n); sh = Vector{Float64}(undef, n)
    keep = zeros(Int32, n); m = Vector{Float64}(undef, N); av = Vector{Float64}(undef, N); info = zeros(2)
    par = Float64[ppy, n, risk_free]
    msg = _ctx_call() do cx
        ccall((:simlev_c_frontier, LIBSLC), Cint,
              (Ptr{Float64}, Int64, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
               Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Cvoid}),
              R, T, N, S, lo, hi, par, W, ret, vol, sh, keep, m, av, info, cx)
    end
    code = Int(info[2])
    return W, ret, vol, sh, keep .!= 0, m, av, Int(info[1]), code, code == 4 ? msg : ""
end

end # module
