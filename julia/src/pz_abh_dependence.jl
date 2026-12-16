# julia/src/pz_abh_dependence.jl – Prüfzugang ABH im Modul Dependence: Einheiten, die nur die Tests erreichen (aus abh_dependence.jl).

"`rank(x, ties.method = \"average\")` (`RStats.r_rank`, -0 und 0 gleichrangig)."
function _rank_avg(x)
    r = SimLev.RStats.r_rank(_fvec_r(x))
    Float64[Float64(t) for t in (r isa RVector ? r.values : r isa AbstractVector ? r : [r])]
end

"`seq(a, b, length.out = n)` (seq.default; seit 1.7.0 C-Kern `sl_r_seq_out` über `RStats.seq_out`)."
_seq_len_out(a::Float64, b::Float64, n::Int) = SimLev.RStats.seq_out(a, b, n)

"""Log-Dichte einer Copula (Summe) der fünf alten Familien inkl. Rotationen (`.cop_ll`); seit 1.7.0 im Kern
(`sl_cop_loglik`): nicht endlich oder Parameter außerhalb des Bereichs -1e10."""
function _cop_ll(family::AbstractString, par, u, v)
    (split(family, "_"; limit = 2)[1] in ("gaussian", "t", "clayton", "gumbel", "frank") && _cop_name_ok(family)) ||
        error(chk_msg("m.cop_ll", family))
    c = _cop_code(family)
    return SimLev.SLib.cop_loglik(c[1], c[2], _cop_par2(par), _cop_vec(u), _cop_vec(v))
end

"Tail-Koeffizienten einer Copula (unten, oben) als benannter Vektor (`.cop_lambda`); seit 1.7.0 im Kern (`sl_cop_tail`)."
_cop_lambda(family::AbstractString, par) = RVector(_cop_tail(family, par); names = ["lower", "upper"])

# Kern von tail_dependence für ein p auf endlichen Paaren (seit 1.6.4; R `.tail_dep_core`): je Reihe ein
# Quantilaufruf für p und 1 - p (dieselben Ordnungsstatistiken; die Quantile gehen nur in Vergleiche ein).
# Ergebnis (lower, upper, exceed_lower, exceed_upper, n_lower, n_upper).
# Seit 1.7.0 Hülle auf sl_dep_tail mit gegebenen Rängen.
function _tail_dep_core(x, y, u, v, n, p::Float64)
    tb, _, _ = SimLev.SLib.dep_tail(_num(x), _num(y), _num(u), _num(v), Float64(n), [p]; regel = 1)
    return (tb[1], tb[2], tb[3], tb[4], Int(tb[5]), Int(tb[6]))
end

"""
    _dep_reg_cor(X, reg, nlev, pairs; rank = false)

Korrelationen je Regime (Codes `reg` = 1..nlev) für alle Paare → Matrix Paare × Regime.
"""
function _dep_reg_cor(X, reg, nlev::Integer, pairs; rank::Bool = false)
    pi, pj = _pairs_cols(pairs)                               # seit 1.7.0 Hülle auf sl_dep_regime_cor
    SimLev.SLib.dep_regime_cor(Matrix{Float64}(_fmat_r(X)), _i32(reg), Int(nlev), pi, pj, rank)
end
