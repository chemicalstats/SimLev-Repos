# julia/src/pz_boo_bootstrap.jl – Prüfzugang BOO im Modul Bootstrap: Einheiten, die nur die Tests erreichen (aus boo_bootstrap.jl).

"Optimale Blocklänge nach Politis & White (2004), R: `.pw_block` (seit 1.7.0 im Kern, research_vec op 31)."
function _pw_block(x)
    x = _dvec(x)
    r = _rv(31, x, [length(x), 1, 0, 0], 2)
    return RVector([r[1], r[2]]; names = ["stationary", "circular"])
end

function _fit_tail(base_ret, prob, side)
    # seit 1.7.0 im Kern (sl_bst_fit_tail)
    prob = Float64(prob)
    out, meth, ne, mask, code = _SL().bst_fit_tail(_dvec(base_ret), prob, side == "left")
    return _tail_fit_list(code, out, meth, ne, mask, prob, side)
end
