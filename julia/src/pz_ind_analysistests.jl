# julia/src/pz_ind_analysistests.jl – Prüfzugang IND im Modul AnalysisTests: Einheiten, die nur die Tests erreichen (aus ind_analysis_tests.jl).

# Langfristige Kovarianz mit Bartlett-Gewichten (R .sa_lrv, seit 1.6.5; seit 1.7.0 im Kern, research_vec op 11)
_sa_lrv(a, b, L) = SimLev.SignalsCore.research_vec(11, vcat(Float64.(vec(a)), Float64.(vec(b))), Float64[length(a), L], 1)[1]

"Newey-West-Kovarianz mit Bartlett-Kern (`.hac_cov`)."
function _hac_cov(Y, lag = nothing)
    Y = Matrix{Float64}(Y isa SimLev.NamedMat ? Y.data : Y)   # seit 1.7.0 im Kern (research_vec op 12)
    Tn, k = size(Y)
    o = SimLev.SignalsCore.research_vec(12, vec(Y), Float64[Tn, k, lag === nothing ? NaN : lag], k * k + 1)
    o[k * k + 1] == 1 && error("subscript out of bounds")      # R: Yc[(l + 1):Tn, ] ab trunc(lag) >= T
    reshape(o[1:k*k], k, k)
end
