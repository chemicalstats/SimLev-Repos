# julia/src/pz_ind_analysistests.jl – Prüfzugang IND im Modul AnalysisTests: Einheiten, die nur die Tests erreichen (aus ind_analysis_tests.jl).

# Langfristige Kovarianz mit Bartlett-Gewichten (R .sa_lrv, seit 1.6.5; seit 1.7.0 im Kern, ind_sa_lrv)
function _sa_lrv(a, b, L)
    xv = vcat(Float64.(vec(a)), Float64.(vec(b))); out = Vector{Float64}(undef, 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_ind_sa_lrv(xv, length(xv), Float64(length(a)), Float64(L), out, length(out)))
    return out[1]
end

"Newey-West-Kovarianz mit Bartlett-Kern (`.hac_cov`)."
function _hac_cov(Y, lag = nothing)
    Y = Matrix{Float64}(Y isa SimLev.NamedMat ? Y.data : Y)   # seit 1.7.0 im Kern (ind_hac_cov)
    Tn, k = size(Y)
    yv = vec(Y); o = Vector{Float64}(undef, k * k + 1)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_ind_hac_cov(yv, length(yv), Float64(Tn), Float64(k), lag === nothing ? NaN : Float64(lag), o,
                                                         length(o)))
    o[k * k + 1] == 1 && error("subscript out of bounds")      # R: Yc[(l + 1):Tn, ] ab trunc(lag) >= T
    reshape(o[1:k*k], k, k)
end
