# DependenceCore – .kendall_tau_core, .quantile_reg_core, .hmm_em_core, .goal_dp, .pbo_cscv und seit 1.7.0 die
# Bootstrap-Schleifen von sharpe_test, overfit_reality_check und tail_regression aus
# core/slk_por_research.h (.hmm_forward_backward ohne Aufrufer im Paket entfällt seit 1.6.4): geteilte C++-Kerne
# wie in R und Python über die C-ABI-Hülle core/cabi_*.cpp (CAbi). Der frühere Julia-Port (samt der Nachbildung von libstdc++
# `std::sort` und dem NaN-genauen HMM-Weg) ist seit 1.2.0 entfallen, der Port des DCC-Filters seit
# 1.0.0 (den DCC-Filter rechnet die C-Bibliothek slc, SimLev.SLib.dcc_filter). Gegenstück zu
# python/simlev/_ueb_dependence_core.py.

"Fehler aus dem Quantilsregressions-Kern (Rcpp `stop`)."
struct QuantileRegError <: Exception
    msg::String
end

_fvec(x::AbstractVector) = Vector{Float64}(x)
_fvec(x::AbstractMatrix) = Vector{Float64}(vec(x isa SimLev.NamedMat ? x.data : x))
_fvec(x::Real) = [Float64(x)]

"`.kendall_tau_core(x, y)`: Kendalls Tau-b in O(n log n); NA bei weniger als zwei Werten oder ohne Streuung."
function kendall_tau_core(x, y)
    x = _fvec(x); y = _fvec(y)
    n = length(x)
    length(y) >= n || chk_stop("c.m_kendall_tau_core", n, length(y))
    out = Ref(0.0)
    CAbi.check(SimLev.SLib.simlev_c_kendall_tau_core(
                     x, n, y, Int64(length(y)), out))
    return out[]
end

"""
    quantile_reg_core(y, X, tau, beta0, sc, tol, maxit) -> (beta, optimal)

`.quantile_reg_core`; `optimal` ist `nothing`, wenn `X` keine Spalten hat (wie
das fehlende Attribut in R).
"""
function quantile_reg_core(y, X, tau::Real, beta0, sc::Real, tol::Real, maxit::Integer)
    y = _fvec(y)
    X = _fmat(X)
    size(X, 1) != length(y) && length(y) > 0 && (X = reshape(vec(X), length(y), :))
    n, p = size(X)
    beta = _fvec(beta0)
    p == 0 && return Float64[], nothing
    length(y) >= n || chk_stop("c.m_quantile_reg_core", length(y), n)
    length(beta) >= p || chk_stop("c.m_quantile_reg_core_2", length(beta), p)
    out = Vector{Float64}(undef, p)
    opt = Ref{Cint}(0)
    CAbi.check(SimLev.SLib.simlev_c_quantile_reg_core(
                     y, length(y), X, Int64(length(X)), n, p, Float64(tau), beta, length(beta), Float64(sc),
                     Float64(tol), Int(maxit), out, opt), QuantileRegError)
    return out, opt[] == 1
end

"Bootstrap von tail_regression aus `stream`: `(se, lo, hi, n_failed)`, je p x nq."
function tail_reg_boot(y::Vector{Float64}, X1::Matrix{Float64}, tau::Vector{Float64}, est::Matrix{Float64}, block::Float64,
                       B::Integer, stream)
    n, p = size(X1); nq = length(tau)
    se = Matrix{Float64}(undef, p, nq); lo = Matrix{Float64}(undef, p, nq); hi = Matrix{Float64}(undef, p, nq)
    nf = Ref{Int64}(0)
    SimLev.SLib._draw(stream) do st
        _cabi_ctx() do cx
            SimLev.SLib.simlev_c_tail_reg_boot(
                  st, y, X1, Int64(length(X1)), n, p, tau, nq, est, Int64(length(est)), block, Int64(B), se,
                  Int64(length(se)), lo, Int64(length(lo)), hi, Int64(length(hi)), nf, cx)
        end
    end
    return se, lo, hi, Int(nf[])
end

"Bootstrap von tail_covar aus `stream` (seit 1.7.0): out 7 x na (sd, 5-, 95-%-Quantil von beta und delta_covar, Ausfälle)."
function tail_covar_boot(ys::Vector{Float64}, Xa::Matrix{Float64}, M::Matrix{Float64}, q::Float64, block::Float64,
                         B::Integer, stream)
    n, na = size(Xa); m = size(M, 2)
    out = Matrix{Float64}(undef, 7, na)
    SimLev.SLib._draw(stream) do st
        _cabi_ctx() do cx
            SimLev.SLib.simlev_c_tail_covar_boot(st, ys, Xa, Int64(length(Xa)), n, na, M, Int64(length(M)), m, q, block,
                                                 Int64(B), out, Int64(length(out)), cx)
        end
    end
    return out
end
