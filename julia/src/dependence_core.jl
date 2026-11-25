# DependenceCore – .kendall_tau_core, .quantile_reg_core, .hmm_em_core, .goal_dp, .pbo_cscv und seit 1.6.7 die
# Bootstrap-Schleifen von sharpe_test, overfit_reality_check und tail_regression aus
# core/research_core_impl.h (.hmm_forward_backward ohne Aufrufer im Paket entfällt seit 1.6.4): geteilte C++-Kerne
# wie in R und Python über die C-ABI-Hülle core/simlev_cabi.cpp (CAbi). Der frühere Julia-Port (samt der Nachbildung von libstdc++
# `std::sort` und dem NaN-genauen HMM-Weg) ist seit 1.2.0 entfallen, der Port des DCC-Filters seit
# 1.0.0 (den DCC-Filter rechnet die C-Bibliothek slc, SimLev.SLib.dcc_filter). Gegenstück zu
# python/simlev/_dependence_core.py.
module DependenceCore

import ..SimLev
using ..SimLev: CAbi, LIBSLC
using ..SimLev: chk_stop   # pruefen.jl (seit 1.6.5)

export kendall_tau_core, quantile_reg_core, hmm_em, goal_dp, goal_forward, pbo_cscv, QuantileRegError, sharpe_delta, sharpe_boot,
       reality_check, tail_reg_boot, tail_covar_boot

"Fehler aus dem Quantilsregressions-Kern (Rcpp `stop`)."
struct QuantileRegError <: Exception
    msg::String
end
Base.showerror(io::IO, e::QuantileRegError) = print(io, e.msg)

_fmat(X::SimLev.NamedMat) = Matrix{Float64}(X.data)
_fmat(X::AbstractMatrix) = Matrix{Float64}(X)
_fmat(X::AbstractVector) = reshape(Vector{Float64}(X), :, 1)
_fmat(X::Real) = fill(Float64(X), 1, 1)
_fvec(x::AbstractVector) = Vector{Float64}(x)
_fvec(x::AbstractMatrix) = Vector{Float64}(vec(x isa SimLev.NamedMat ? x.data : x))
_fvec(x::Real) = [Float64(x)]

"`.kendall_tau_core(x, y)`: Kendalls Tau-b in O(n log n); NA bei weniger als zwei Werten oder ohne Streuung."
function kendall_tau_core(x, y)
    x = _fvec(x); y = _fvec(y)
    n = length(x)
    length(y) >= n || chk_stop("c.m_kendall_tau_core", n, length(y))
    out = Ref(0.0)
    CAbi.check(ccall((:simlev_c_kendall_tau_core, LIBSLC), Cint, (Ptr{Float64}, Ptr{Float64}, Int64, Ref{Float64}),
                     x, y, n, out))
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
    CAbi.check(ccall((:simlev_c_quantile_reg_core, LIBSLC), Cint,
                     (Ptr{Float64}, Int64, Ptr{Float64}, Int64, Int64, Float64, Ptr{Float64}, Int64, Float64,
                      Float64, Int64, Ptr{Float64}, Ref{Cint}),
                     y, length(y), X, n, p, Float64(tau), beta, length(beta), Float64(sc), Float64(tol), Int(maxit),
                     out, opt), QuantileRegError)
    return out, opt[] == 1
end

"""
    hmm_em(X, k, mu, S, A, n_iter, tol, ridge)

Baum-Welch-EM aus einem Startwert (R: `.hmm_em_core`, seit 1.5.0): `nothing` bei Fehler, sonst NamedTuple
`(mu, S, A, p0, ll, filtered, smoothed, lB, iter, abbruch)` (S Vektor von k Matrizen; seit 1.7.0 `abbruch` = 1, wenn
die Schleife an der Abbruchschranke endete).
"""
function hmm_em(X, k, mu, S, A, n_iter, tol, ridge)
    Xm = _fmat(X); Tn, d = size(Xm); k = Int(k)
    mum = copy(_fmat(mu)); Am = copy(_fmat(A)); rid = _fmat(ridge)
    (size(mum) == (k, d) && size(Am) == (k, k) && size(rid) == (d, d) && length(S) == k) ||
        chk_stop("c.m_hmm_em")
    Sv = Vector{Float64}(undef, d * d * k)
    for j in 1:k
        Sj = _fmat(S[j]); size(Sj) == (d, d) || chk_stop("c.m_hmm_em")
        Sv[(j - 1) * d * d + 1:j * d * d] = vec(Sj)
    end
    p0 = Vector{Float64}(undef, k)
    f = Matrix{Float64}(undef, Tn, k); sm = Matrix{Float64}(undef, Tn, k); lB = Matrix{Float64}(undef, Tn, k)
    st = Ref{Int32}(0); ll = Ref{Float64}(0.0); it = Ref{Int64}(0); ab = Ref{Int32}(0)
    CAbi.check(ccall((:simlev_c_hmm_em, LIBSLC), Cint,
                     (Ptr{Float64}, Int64, Int64, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Int64,
                      Float64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Int64},
                      Ptr{Int32}),
                     Xm, Tn, d, k, mum, Sv, Am, p0, Int(n_iter), Float64(tol), rid, f, sm, lB, st, ll, it, ab))
    st[] == 0 || return nothing
    Sl = [reshape(Sv[(j - 1) * d * d + 1:j * d * d], d, d) for j in 1:k]
    return (mu = mum, S = Sl, A = Am, p0 = p0, ll = ll[], filtered = f, smoothed = sm, lB = lB, iter = Int(it[]),
            abbruch = Int(ab[]))
end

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
    CAbi.check(ccall((:simlev_c_goal_dp, LIBSLC), Cint,
                     (Ptr{Float64}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Float64, Float64, Float64,
                      Float64, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Float64}, Ptr{Int64}),
                     Rm, S, K, g, ng, c, h, Float64(goal), Float64(wmin), Float64(wmax), Float64(start_value), tie, stat,
                     pol, val, pdp, nc))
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
            ccall((:simlev_c_goal_forward, LIBSLC), Cint,
                  (Ref{SimLev.SLib.Stream}, Ptr{Float64}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
                   Ptr{Int32}, Float64, Float64, Float64, Int64, Float64, Ptr{Float64}, Ptr{Int32}, Ptr{Int32},
                   Ptr{Float64}, Ptr{Int32}, Ptr{Cvoid}),
                  st, Rm, S, K, g, length(g), c, h, pol, Float64(start_value), Float64(goal), Float64(wmin), n,
                  Float64(p_dp), term, ch, su, kz, w, cx)
        end
    end
    return (terminal = term, choice = ch, success = su, kz = kz, warn = w[] != 0)
end

"""
    pbo_cscv(Bs, Ts, combos, half, metric, S, N) -> (lambda, is_best, oos_best, oos_median)

Aufteilungen der CSCV von `overfit_pbo()` (R: `.pbo_cscv`, seit 1.5.0); `Bs` fünf Blocksummen S × N, `Ts` deren
Spaltensummen, `combos` Vektor der Aufteilungen (je S/2 Blöcke, 1-basiert) oder Matrix S/2 × C (`Int32`, seit 1.5.1).
"""
function pbo_cscv(Bs, Ts, combos, half, metric, S, N)
    Bv = reduce(vcat, [vec(_fmat(B)) for B in Bs]); Tv = reduce(vcat, [Float64.(collect(t)) for t in Ts])
    H = S ÷ 2
    if combos isa AbstractMatrix
        size(combos, 1) == H || chk_stop("c.m_pbo_cscv")
        C = size(combos, 2); cb = combos isa Matrix{Int32} ? vec(combos) : Int32.(vec(combos))
    else
        C = length(combos)
        cb = Vector{Int32}(undef, H * C)
        for (c, cmb) in enumerate(combos), (q, b) in enumerate(cmb)
            cb[(c - 1) * H + q] = Int32(b)
        end
    end
    (length(Bv) == 5 * S * N && length(Tv) == 5 * N) || chk_stop("c.m_pbo_cscv")
    out = ntuple(_ -> Vector{Float64}(undef, C), 4)
    m = findfirst(==(String(metric)), ["sharpe", "sortino", "geometric", "mean"]) - 1
    CAbi.check(ccall((:simlev_c_pbo_cscv, LIBSLC), Cint,
                     (Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Int64, Float64, Int64, Int64, Int64, Ptr{Float64},
                      Ptr{Float64}, Ptr{Float64}, Ptr{Float64}),
                     Bv, Tv, cb, C, Float64(half), m, S, N, out[1], out[2], out[3], out[4]))
    return out
end


"""
    wf_windows(R, day, cols, nb_ptr, nb_idx, par) -> (rows, sel, val, n_flat, n_val, tl, code, wo)

Fenster von `overfit_walk_forward()` (seit 1.6.7; core/research_core_impl.h `wf_windows`): `R` n × N, `day` n Tage,
`cols` Zeilen in `x["results"]`, Nachbarn als CSR (`nb_ptr` 0-basiert, `nb_idx` 1-basiert) oder `nothing`, `par` 10 wie R.
`rows` nw × 3 und `sel` 1-basiert, `val` nw × 8.
"""
function wf_windows(R::Matrix{Float64}, day::Vector{Float64}, cols::Vector{Int32}, nb_ptr, nb_idx, par::Vector{Float64})
    n, N = size(R)
    pp = nb_ptr === nothing ? C_NULL : nb_ptr
    ip = nb_idx === nothing ? C_NULL : nb_idx
    info = zeros(5)
    _cabi_ctx() do cx
        ccall((:simlev_c_wf_windows, LIBSLC), Cint,
              (Ptr{Float64}, Int64, Int64, Ptr{Float64}, Ptr{Int32}, Ptr{Int64}, Ptr{Int32}, Ptr{Float64}, Ptr{Int32},
               Ptr{Int32}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Cvoid}),
              R, n, N, day, cols, pp, ip, par, C_NULL, C_NULL, C_NULL, C_NULL, info, cx)
    end
    cap = Int(info[1])
    rows = zeros(Int32, cap, 3); sel = zeros(Int32, cap); val = zeros(cap, 8); tl = zeros(Int32, N)
    fill!(info, 0.0)
    if cap > 0
        info[1] = cap
        _cabi_ctx() do cx
            ccall((:simlev_c_wf_windows, LIBSLC), Cint,
                  (Ptr{Float64}, Int64, Int64, Ptr{Float64}, Ptr{Int32}, Ptr{Int64}, Ptr{Int32}, Ptr{Float64}, Ptr{Int32},
                   Ptr{Int32}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64}, Ptr{Cvoid}),
                  R, n, N, day, cols, pp, ip, par, rows, sel, val, tl, info, cx)
        end
    end
    nw = Int(info[1])
    return rows[1:nw, :], sel[1:nw], val[1:nw, :], Int(info[2]), Int(info[3]), tl, Int(info[4]), Int(info[5])
end

"Reihen und Zusammenfassung von `overfit_walk_forward()` (seit 1.6.7; `wf_series`): `(trow, series m × 3, hind, cagr 3, yrs, smry 5)`."
function wf_series(R::Matrix{Float64}, day::Vector{Float64}, rows::Matrix{Int32}, sel::Vector{Int32}, val::Matrix{Float64})
    n, N = size(R)
    tr = zeros(Int32, n); se = zeros(3 * n); out = zeros(11)
    _cabi_ctx() do cx
        ccall((:simlev_c_wf_series, LIBSLC), Cint,
              (Ptr{Float64}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Ptr{Int32}, Ptr{Float64}, Ptr{Int32}, Ptr{Float64},
               Ptr{Float64}, Ptr{Cvoid}),
              R, n, N, day, length(sel), rows, sel, val, tr, se, out, cx)
    end
    m = Int(out[1])
    return tr[1:m], reshape(se[1:3m], m, 3), Int(out[2]), out[3:5], out[6], out[7:11]
end

# ── seit 1.6.7: sharpe_test, overfit_reality_check, Bootstrap von tail_regression (core/research_core_impl.h) ──
# Zufallszustand über SLib._draw (Rechnung auf einer Kopie, Rückschreiben nur bei Erfolg); Warnungen des Kontexts wie
# SignalsCore.research_vec.
function _cabi_ctx(f)
    cx = SimLev.SLib._ctx()
    st = try
        f(cx)
    catch
        ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx); rethrow()
    end
    st == 0 || ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
    CAbi.check(st)
    SimLev.SLib._finish(cx, Cint(0))
    nothing
end

"sharpe_test bis vor die Ziehungen: `(out 9, aux 4, info 4 = block, fertig, code, flags)` (wie R `C_sharpe_delta`)."
function sharpe_delta(ra::Vector{Float64}, rb::Vector{Float64}, day::Vector{Float64}, par::Vector{Float64})
    out = Vector{Float64}(undef, 9); aux = Vector{Float64}(undef, 4); info = Vector{Float64}(undef, 4)
    _cabi_ctx() do cx
        ccall((:simlev_c_sharpe_delta, LIBSLC), Cint,
              (Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64},
               Ptr{Cvoid}), ra, rb, length(ra), day, length(day), par, out, aux, info, cx)
    end
    return out, aux, info
end

"Wiederholungen von sharpe_test aus `stream`: 10 Werte (9 Ergebnisse, Zahl der Stichproben ohne Schwankung)."
function sharpe_boot(ra::Vector{Float64}, rb::Vector{Float64}, par::Vector{Float64}, stream)
    out = Vector{Float64}(undef, 10)
    SimLev.SLib._draw(stream) do st
        _cabi_ctx() do cx
            ccall((:simlev_c_sharpe_boot, LIBSLC), Cint,
                  (Ref{SimLev.SLib.Stream}, Ptr{Float64}, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Cvoid}),
                  st, ra, rb, length(ra), par, out, cx)
        end
    end
    return out
end

"overfit_reality_check aus `stream`: `(fbar, out 6 = p_rc, p_spa, p_spa_lower, p_spa_upper, best, block)`."
function reality_check(R::Matrix{Float64}, b::Vector{Float64}, block::Float64, B::Integer, stream)
    T, K = size(R)
    fbar = Vector{Float64}(undef, K); out = Vector{Float64}(undef, 6)
    SimLev.SLib._draw(stream) do st
        _cabi_ctx() do cx
            ccall((:simlev_c_reality_check, LIBSLC), Cint,
                  (Ref{SimLev.SLib.Stream}, Ptr{Float64}, Int64, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64},
                   Ptr{Float64}, Ptr{Cvoid}), st, R, T, K, b, block, Int64(B), fbar, out, cx)
        end
    end
    return fbar, out
end

"Bootstrap von tail_regression aus `stream`: `(se, lo, hi, n_failed)`, je p x nq."
function tail_reg_boot(y::Vector{Float64}, X1::Matrix{Float64}, tau::Vector{Float64}, est::Matrix{Float64}, block::Float64,
                       B::Integer, stream)
    n, p = size(X1); nq = length(tau)
    se = Matrix{Float64}(undef, p, nq); lo = Matrix{Float64}(undef, p, nq); hi = Matrix{Float64}(undef, p, nq)
    nf = Ref{Int64}(0)
    SimLev.SLib._draw(stream) do st
        _cabi_ctx() do cx
            ccall((:simlev_c_tail_reg_boot, LIBSLC), Cint,
                  (Ref{SimLev.SLib.Stream}, Ptr{Float64}, Ptr{Float64}, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64},
                   Float64, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ref{Int64}, Ptr{Cvoid}),
                  st, y, X1, n, p, tau, nq, est, block, Int64(B), se, lo, hi, nf, cx)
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
            ccall((:simlev_c_tail_covar_boot, LIBSLC), Cint,
                  (Ref{SimLev.SLib.Stream}, Ptr{Float64}, Ptr{Float64}, Int64, Int64, Ptr{Float64}, Int64, Float64, Float64,
                   Int64, Ptr{Float64}, Ptr{Cvoid}), st, ys, Xa, n, na, M, m, q, block, Int64(B), out, cx)
        end
    end
    return out
end

end # module
