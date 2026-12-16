# julia/src/pz_abh_vine.jl – Prüfzugang ABH im Modul Vine: Einheiten, die nur die Tests erreichen (aus abh_vine.jl).

"Für Tests (wie R `.vine_sim_u`): Ziehung der Pseudo-Beobachtungen (U, hits, drawn, flag)."
function _vine_sim_u(fit, N, stress = nothing; seed = 1)
    ed = _vine_edges(fit)
    st, lo, hi = _stress_args(fit, stress)
    rs = SimLev.SLib.main_stream(seed, "scenario_copula")
    U, hits, drawn, flag = SimLev.SLib.vine_sim(ed.M, ed.var1, ed.var2, ed.fam, ed.rot, ed.par, Int(N), st, lo, hi; stream = rs)
    RList("U" => U, "hits" => Float64(hits), "drawn" => drawn, "flag" => flag)
end
