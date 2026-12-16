# julia/src/pz_ueb_overfitting.jl – Prüfzugang UEB im Modul Overfitting: Einheiten, die nur die Tests erreichen (aus ueb_overfitting.jl).

_vf(x) = x === nothing ? Float64[] : x isa AbstractArray ? Float64[Float64(e) for e in vec(x)] : Float64[x]

# seit 1.6.5: Sharpe bzw. Sortino ohne Schwankung (<= 1e-10 je Periode) NA; seit 1.7.0 im Kern (research_vec op 16,
# dieselbe Kennzahlfunktion wie overfit_pbo), hier nur die Auswahl der Summen
function _of_metric(n, s1, s2, sdn, sl, metric; c1 = s1)
    code, v, c = metric == "sharpe" ? (0, s2, c1) : metric == "sortino" ? (1, sdn, nothing) :
                 metric == "geometric" ? (2, sl, nothing) : metric == "mean" ? (3, nothing, nothing) :
                 SL.chk_stop("b2b.m_flat_na")
    a, b, cc = _vf(s1), _vf(v), _vf(c)
    L = code == 0 ? (isempty(b) || isempty(cc) ? 0 : max(length(b), length(cc))) : code == 3 ? length(a) : length(b)
    return _rv(16, vcat(a, b, cc), [1, n, length(a), length(b), length(cc), code], L + 1)[1:L]
end
_of_metric(n, s1::Real, s2::Real, sdn::Real, sl::Real, metric; c1 = s1) =
    _of_metric(n, Float64[s1], Float64[s2], Float64[sdn], Float64[sl], metric; c1 = Float64[c1])[1]

"PSR ohne Prüfung (für `sharpe_deflated`; seit 1.7.0 im Kern, research_vec op 14)."
_of_psr(r, benchmark, ppy) = _rv(14, _tofloat(r isa AbstractVector ? r : [r]), [benchmark, ppy, 1], 2)[1]

# Hilfen seit 1.6.5: Vergleich mit Toleranz (_near_eq aus ent_sensitivity.jl:
# |a - b| <= 1e-12 * max(1, |a|, |b|); dieselbe Funktion wie in R und Python, das Modul Sensitivity wird erst nach
# Overfitting geladen, der Zugriff geschieht beim Aufruf), Auswahl des ersten Punkts am Höchstwert, Rang mit
# Toleranz (die WFC rechnet seit 1.7.0 der Kern, wf_windows)
# (seit 1.7.0 beide im Kern, research_vec op 20; ohne Treffer nothing wie ohne Wert)
function _of_which_max_tol(v)
    i = _rv(20, _vf(v), [0, 1e-12], 2)[2]
    return i <= 0 ? nothing : Int(i)
end
_of_rank_tol(v, j) = _rv(20, _vf(v), [j, 1e-12], 2)[1]

"Attribut `param_ids` eines Ergebnisses von [`param_bootstrap`](@ref) (Strategiename → id)."
param_ids(st) = _has_attrs(st) ? get(SL.attrs(st), "param_ids", nothing) : lock(() -> get(_PARAM_IDS, st, nothing), _PARAM_IDS_LOCK)

# p.adjust(p, method, n = M) ohne die bis 1.6.4 aufgefüllten Tests (R .of_p_adjust): BY-Faktor
# q = sum(1 / (1:M)) aus dem Kern; Bit für Bit wie stats::p.adjust über die aufgefüllten Werte
# (seit 1.7.0 im Kern, research_vec op 19)
_of_p_adjust(p::Vector{Float64}, method, M) =
    _rv(19, p, [M, findfirst(==(method), ("bonferroni", "holm", "BY")), 0], length(p))
_of_p_adjust_log(lp::Vector{Float64}, method, M) =
    _rv(19, lp, [M, findfirst(==(method), ("bonferroni", "holm", "BY")), 1], length(lp))
