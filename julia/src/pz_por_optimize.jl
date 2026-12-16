# julia/src/pz_por_optimize.jl – Prüfzugang POR im Modul Optimize: Einheiten, die nur die Tests erreichen (aus por_optimize.jl).

"`stats::cov(R)` als Matrix."
_cov(R) = _asmat(SimLev.RStats.cov(_asmat(R)))
_col_means(R) = _colmeans(_asmat(R))

"""
    _opt_cov(R, type = "sample")

`.opt_cov`: Kovarianzschätzer `"sample"`, `"ledoit_wolf"`, `"ewma"`,
`"denoise"`, `"gerber"` oder `"gerber_a1"` (Matrix bzw. `NamedMat` mit den Spaltennamen).
"""
function _opt_cov(R, type = "sample")
    type = _match_arg(type, _COVS)
    S = _opt_cov_m(_asmat(R), type)
    cn = R isa NamedMat ? R.colnames : nothing
    cn === nothing ? S : NamedMat(S; rownames = cn, colnames = cn)
end

"`.qp_simplex`: min 0.5 w'Qw + c'w auf dem beschränkten Simplex; seit 1.6.6 mit L = NaN:
Goldfarb-Idnani im Kern, nur bei nicht positiv definitem Q FISTA wie bisher (L im Kern bestimmt). Seit 1.7.0 ohne
Aufrufer im Paket (bleibt für den Katalog)."
function _qp_simplex(Q, cvec, lo, hi, w0 = nothing; maxit = 20000, tol = 1e-12)
    Qm = _asmat(Q)
    N = size(Qm, 2)
    w0 = w0 === nothing ? fill(1 / N, N) : w0
    SimLev.OptimizeCore.qp_box_simplex(Qm, cvec, lo, hi, w0, NaN, Int(maxit), tol)
end

"`.risk_parity`: Risikobudgets (Spinu 2013, gedämpftes Newton); seit 1.7.0 im Kern (`sl_pf_risk_parity`)."
function _risk_parity(S, b)
    w, code, nsq, nlog, msg = SimLev.SLib.pf_risk_parity(Matrix{Float64}(_asmat(S)), Vector{Float64}(_asvec(b)))
    _rp_meld(nsq, nlog, code, msg)
    w
end

"`.hrp`: Hierarchical Risk Parity (Lopez de Prado 2016); seit 1.7.0 im Kern (`sl_pf_hrp`)."
function _hrp(S)
    S = Matrix{Float64}(_asmat(S))
    size(S, 2) == 1 && return [1.0]
    w, nw, code = SimLev.SLib.pf_hrp(S)
    _hrp_meld(nw, code)
    w
end

"`.cdar_hist`: CDaR der kumulierten, nicht aufgezinsten Rendite (seit 1.7.0 im Kern, por_cdar_hist)."
function _cdar_hist(r, alpha)
    x_r = Vector{Float64}(_asvec(r)); o = Vector{Float64}(undef, 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_por_cdar_hist(x_r, length(x_r), Float64(alpha), o, length(o)))
    _q_meldung(o[2])
    o[1]
end

"`.cvar_hist`: historischer CVaR (Verlust positiv; seit 1.7.0 im Kern, por_cvar_hist)."
function _cvar_hist(r, alpha)
    x_r = Vector{Float64}(_asvec(r)); o = Vector{Float64}(undef, 2)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_por_cvar_hist(x_r, length(x_r), Float64(alpha), o, length(o)))
    _q_meldung(o[2])
    o[1]
end
