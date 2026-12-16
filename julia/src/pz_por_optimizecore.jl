# julia/src/pz_por_optimizecore.jl – Prüfzugang POR im Modul OptimizeCore: Einheiten, die nur die Tests erreichen (aus por_optimize_core.jl).

"""
    proj_box_simplex(v, lo, hi)

`.proj_box_simplex(v, lo, hi)`: euklidische Projektion von `v` auf
{w : sum(w) = 1, lo <= w <= hi}.
"""
function proj_box_simplex(v, lo, hi)
    vv = _fl(v); n = length(vv)
    lo = _need(_fl(lo), n, "proj_box_simplex", "lo"); hi = _need(_fl(hi), n, "proj_box_simplex", "hi")
    out = Vector{Float64}(undef, n)
    CAbi.check(SimLev.SLib.simlev_c_proj_box_simplex(vv, lo, Int64(length(lo)), hi, Int64(length(hi)), n, out))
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
    nr == n || error(SimLev.chk_msg("m.qp_box_simplex", fn))
    c = _need(_fl(cvec), n, fn, "cvec"); lo = _need(_fl(lo), n, fn, "lo"); hi = _need(_fl(hi), n, fn, "hi")
    w0 = _need(_fl(w0), n, fn, "w0")
    out = Vector{Float64}(undef, n)
    CAbi.check(SimLev.SLib.simlev_c_qp_box_simplex(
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
    CAbi.check(SimLev.SLib.simlev_c_min_cvar_core(
                     Rm, Int64(length(Rm)), T, N, Float64(alpha), lo, length(lo), hi, length(hi), w0, length(w0),
                     Float64(zeta0), sc, length(sc), Int(maxit), out, Int64(length(out))))
    return out
end
