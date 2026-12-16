# DependenceCore – .kendall_tau_core, .quantile_reg_core, .hmm_em_core, .goal_dp, .pbo_cscv und seit 1.7.0 die
# Bootstrap-Schleifen von sharpe_test, overfit_reality_check und tail_regression aus
# core/slk_por_research.h (.hmm_forward_backward ohne Aufrufer im Paket entfällt seit 1.6.4): geteilte C++-Kerne
# wie in R und Python über die C-ABI-Hülle core/cabi_*.cpp (CAbi). Der frühere Julia-Port (samt der Nachbildung von libstdc++
# `std::sort` und dem NaN-genauen HMM-Weg) ist seit 1.2.0 entfallen, der Port des DCC-Filters seit
# 1.0.0 (den DCC-Filter rechnet die C-Bibliothek slc, SimLev.SLib.dcc_filter). Gegenstück zu
# python/simlev/_ueb_dependence_core.py.

Base.showerror(io::IO, e::QuantileRegError) = print(io, e.msg)

_fmat(X::SimLev.NamedMat) = Matrix{Float64}(X.data)
_fmat(X::AbstractMatrix) = Matrix{Float64}(X)
_fmat(X::AbstractVector) = reshape(Vector{Float64}(X), :, 1)
_fmat(X::Real) = fill(Float64(X), 1, 1)

"""
    goal_dp(R, grid, cf, goal, wmin, wmax, start_value, tie_score)

Rückwärtsrekursion von `planning_goal()` (R: `.goal_dp`, seit 1.5.0): NamedTuple `(static, policy, value, p_dp,
collapsed)`; `policy` horizon × ng (Int), `value` ng × (horizon + 1), `collapsed` = Zahl der approx-Aufrufe mit
zusammengefassten gleichen log(grid)-Werten.
"""
function goal_dp(R, grid, cf, goal, wmin, wmax, start_value, tie_score)
    Rm = _fmat(R); S, K = size(Rm)
    g = Float64.(collect(grid)); c = Float64.(collect(cf)); tie = Float64.(collect(tie_score))
    ng = length(g); h = length(c)
    (ng >= 2 && h >= 1 && length(tie) == K) || chk_stop("c.m_goal_dp")
    stat = Vector{Float64}(undef, K); pol = Matrix{Int32}(undef, h, ng); val = Matrix{Float64}(undef, ng, h + 1)
    nc = Ref{Int64}(0); pdp = Ref{Float64}(0.0)
    CAbi.check(SimLev.SLib.simlev_c_goal_dp( Rm, Int64(length(Rm)), S, K, g, ng, c, h, Float64(goal), Float64(wmin),
                     Float64(wmax), Float64(start_value), tie, Int64(length(tie)), stat, pol, Int64(length(pol)), val,
                     Int64(length(val)), pdp, nc))
    nc[] < 0 && error(SimLev.chk_msg("m.goal_dp"))
    return (static = stat, policy = Int.(pol), value = val, p_dp = pdp[], collapsed = Int(nc[]))
end

"""
    goal_forward(R, grid, cf, policy, start_value, goal, wmin, n_sim, p_dp, stream)

Vorwärtssimulation von `planning_goal()` aus `stream` (seit 1.7.0; R: `C_goal_forward`): NamedTuple `(terminal,
choice (horizon × n_sim, Int32), success (Int32 0/1), kz = (p_sim, se, tol), warn)`.
"""
function goal_forward(R, grid, cf, policy, start_value, goal, wmin, n_sim, p_dp, stream)
    Rm = _fmat(R); S, K = size(Rm)
    g = Float64.(collect(grid)); c = Float64.(collect(cf)); h = length(c); n = Int(n_sim)
    pol = Matrix{Int32}(policy)
    size(pol) == (h, length(g)) || chk_stop("c.m_goal_dp")
    term = Vector{Float64}(undef, n); ch = Matrix{Int32}(undef, h, n); su = Vector{Int32}(undef, n)
    kz = Vector{Float64}(undef, 3); w = Ref{Int32}(0)
    SimLev.SLib._draw(stream) do st
        _cabi_ctx() do cx
            SimLev.SLib.simlev_c_goal_forward( st, Rm, Int64(length(Rm)), S, K, g, length(g), c, h, pol,
                  Int64(length(pol)), Float64(start_value), Float64(goal), Float64(wmin), n, Float64(p_dp), term, ch,
                  Int64(length(ch)), su, kz, Int64(length(kz)), w, cx)
        end
    end
    return (terminal = term, choice = ch, success = su, kz = kz, warn = w[] != 0)
end
