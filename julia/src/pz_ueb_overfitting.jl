# julia/src/pz_ueb_overfitting.jl – Prüfzugang UEB im Modul Overfitting: Einheiten, die nur die Tests erreichen (aus ueb_overfitting.jl).

_vf(x) = x === nothing ? Float64[] : x isa AbstractArray ? Float64[Float64(e) for e in vec(x)] : Float64[x]

# seit 1.6.5: Sharpe bzw. Sortino ohne Schwankung (<= 1e-10 je Periode) NA; seit 1.7.0 im Kern (ueb_col_metric, ueb_of_metric,
# dieselbe Kennzahlfunktion wie overfit_pbo), hier nur die Auswahl der Summen
function _of_metric(n, s1, s2, sdn, sl, metric; c1 = s1)
    code, v, c = metric == "sharpe" ? (0, s2, c1) : metric == "sortino" ? (1, sdn, nothing) :
                 metric == "geometric" ? (2, sl, nothing) : metric == "mean" ? (3, nothing, nothing) :
                 SL.chk_stop("b2b.m_flat_na")
    a, b, cc = _vf(s1), _vf(v), _vf(c)
    L = code == 0 ? (isempty(b) || isempty(cc) ? 0 : max(length(b), length(cc))) : code == 3 ? length(a) : length(b)
    x_om = Vector{Float64}(vcat(a, b, cc)); o_om = Vector{Float64}(undef, L + 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_ueb_of_metric(x_om, length(x_om), Float64(n), Float64(length(a)),
                                                         Float64(length(b)), Float64(length(cc)), Float64(code), o_om,
                                                         length(o_om)))
    return o_om[1:L]
end
_of_metric(n, s1::Real, s2::Real, sdn::Real, sl::Real, metric; c1 = s1) =
    _of_metric(n, Float64[s1], Float64[s2], Float64[sdn], Float64[sl], metric; c1 = Float64[c1])[1]

"PSR ohne Prüfung (für `sharpe_deflated`; seit 1.7.0 im Kern, ueb_sharpe_psr)."
function _of_psr(r, benchmark, ppy)
    x_ps = Vector{Float64}(_tofloat(r isa AbstractVector ? r : [r])); o = Vector{Float64}(undef, 2)
    SimLev.DependenceCore._cabi_ctx() do cx
        SimLev.SLib.simlev_c_ueb_sharpe_psr(x_ps, length(x_ps), Float64(benchmark), Float64(ppy), 1.0, o, length(o), cx)
    end
    return o[1]
end

# Hilfen seit 1.6.5: Vergleich mit Toleranz (_near_eq aus ent_sensitivity.jl:
# |a - b| <= 1e-12 * max(1, |a|, |b|); dieselbe Funktion wie in R und Python, das Modul Sensitivity wird erst nach
# Overfitting geladen, der Zugriff geschieht beim Aufruf), Auswahl des ersten Punkts am Höchstwert, Rang mit
# Toleranz (die WFC rechnet seit 1.7.0 der Kern, wf_windows)
# (seit 1.7.0 beide im Kern, por_rank_tol; ohne Treffer nothing wie ohne Wert)
function _of_which_max_tol(v)
    x_v = Vector{Float64}(_vf(v)); o = Vector{Float64}(undef, 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_por_rank_tol(x_v, length(x_v), 0.0, 1e-12, o, length(o)))
    i = o[2]
    return i <= 0 ? nothing : Int(i)
end
function _of_rank_tol(v, j)
    x_v = Vector{Float64}(_vf(v)); o = Vector{Float64}(undef, 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_por_rank_tol(x_v, length(x_v), Float64(j), 1e-12, o, length(o)))
    return o[1]
end

"Attribut `param_ids` eines Ergebnisses von [`param_bootstrap`](@ref) (Strategiename → id)."
param_ids(st) = _has_attrs(st) ? get(SL.attrs(st), "param_ids", nothing) : lock(() -> get(_PARAM_IDS, st, nothing), _PARAM_IDS_LOCK)

# p.adjust(p, method, n = M) ohne die bis 1.6.4 aufgefüllten Tests (R .of_p_adjust): BY-Faktor
# q = sum(1 / (1:M)) aus dem Kern; Bit für Bit wie stats::p.adjust über die aufgefüllten Werte
# (seit 1.7.0 im Kern, por_p_adjust)
function _of_p_adjust(p::Vector{Float64}, method, M)
    x_p = Vector{Float64}(p); o = Vector{Float64}(undef, length(p))
    SimLev.CAbi.check(SimLev.SLib.simlev_c_por_p_adjust(x_p, length(x_p), Float64(M),
                                                        Float64(findfirst(==(method), ("bonferroni", "holm", "BY"))),
                                                        0.0, o, length(o)))
    return o
end
function _of_p_adjust_log(lp::Vector{Float64}, method, M)
    x_p = Vector{Float64}(lp); o = Vector{Float64}(undef, length(lp))
    SimLev.CAbi.check(SimLev.SLib.simlev_c_por_p_adjust(x_p, length(x_p), Float64(M),
                                                        Float64(findfirst(==(method), ("bonferroni", "holm", "BY"))),
                                                        1.0, o, length(o)))
    return o
end
