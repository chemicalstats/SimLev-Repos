# julia/src/pz_boo_bootstrap.jl – Prüfzugang BOO im Modul Bootstrap: Einheiten, die nur die Tests erreichen (aus boo_bootstrap.jl).

"Optimale Blocklänge nach Politis & White (2004), R: `.pw_block` (seit 1.7.0 im Kern, boo_block_length)."
function _pw_block(x)
    x = _dvec(x)
    x_bl = Vector{Float64}(x); r = Vector{Float64}(undef, 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_boo_block_length(x_bl, length(x_bl), Float64(length(x)), 1.0, 0.0, 0.0, r,
                                                            length(r)))
    return RVector([r[1], r[2]]; names = ["stationary", "circular"])
end

function _fit_tail(base_ret, prob, side)
    # seit 1.7.0 im Kern (sl_bst_fit_tail)
    prob = Float64(prob)
    out, meth, ne, mask, code = _SL().bst_fit_tail(_dvec(base_ret), prob, side == "left")
    return _tail_fit_list(code, out, meth, ne, mask, prob, side)
end
