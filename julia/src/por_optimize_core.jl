# OptimizeCore – Optimierungskerne aus core/slk_por_research.h (geteilte C++-Kerne)
#
#   proj_box_simplex   exakte Projektion auf {w : sum w = 1, lo <= w <= hi}
#                      (Knickpunkt-Verfahren), `.proj_box_simplex`
#   qp_box_simplex     min 0.5 w'Qw + c'w auf dem beschränkten Simplex
#                      (FISTA mit adaptivem Neustart), `.qp_box_simplex`
#   min_cvar_core      minimaler CVaR (geglättete Rockafellar-Uryasev-
#                      Formulierung, FISTA mit Schrittweitensuche), `.min_cvar_core`
#   opt_weights        Gewichte von `.opt_core` (seit 1.7.0; alle Verfahren samt der Suche entlang der
#                      Effizienzgrenze, bis 1.6.6 `qp_max_ratio` und je Programm ein Aufruf), `C_opt_weights`
#   frontier           Effizienzgrenze von `portfolio_frontier` (seit 1.7.0), `C_frontier`
#
# Es rechnen die geteilten Kerne wie in R und Python über die C-ABI-Hülle core/cabi_*.cpp (CAbi).
# Der frühere Julia-Port samt der Nachbildung von libstdc++ `std::sort`/`std::nth_element` und
# `quantile7` ist seit 1.2.0 entfallen. Gegenstück zu python/simlev/_por_optimize_core.py.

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
    # seit 1.7.0 regel 1: max_sharpe ohne Überrendite > 0 -> Minimum-Varianz-Portfolio (info Bit 0)
    par = Float64[ppy, method, risk_free, risk_aversion, alpha, coarse ? 1 : 0, 1]
    w = Vector{Float64}(undef, N); warn = Vector{Float64}(undef, 8); ci = zeros(Int32, 2)
    msg = _ctx_call() do cx
        SimLev.SLib.simlev_c_opt_weights(
              R, Int64(length(R)), T, N, S, Int64(length(S)), muv === nothing ? C_NULL : muv,
              Int64(muv === nothing ? 0 : length(muv)), lo, Int64(length(lo)), hi, Int64(length(hi)),
              bv === nothing ? C_NULL : bv, Int64(bv === nothing ? 0 : length(bv)), par, Int64(length(par)), w, warn,
              Int64(length(warn)), ci, Int64(length(ci)), cx)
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
        SimLev.SLib.simlev_c_frontier(
              R, Int64(length(R)), T, N, S, Int64(length(S)), lo, Int64(length(lo)), hi, Int64(length(hi)), par,
              Int64(length(par)), W, Int64(length(W)), ret, vol, sh, keep, m, av, info, Int64(length(info)), cx)
    end
    code = Int(info[2])
    return W, ret, vol, sh, keep .!= 0, m, av, Int(info[1]), code, code == 4 ? msg : ""
end

# Kontext der C-Bibliothek für den Text bei Code 4 (Fehler eines Bausteins); gibt den Text zurück
function _ctx_call(f)
    cx = SimLev.SLib._ctx()
    try
        rc = f(cx)
        msg = unsafe_string(SimLev.SLib.sl_ctx_msg(cx))
        CAbi.check(rc)
        return msg
    finally
        SimLev.SLib.sl_ctx_free(cx)
    end
end
