# julia/src/pz_kon_backcast.jl – Prüfzugang KON im Modul Backcast: Einheiten, die nur die Tests erreichen (aus kon_backcast.jl).

const _BC_LOSS = ("rmse", "mse", "mae", "median", "max")

"Verlustfunktionen für den Fit (R: `.bc_loss`; seit 1.7.0 im Kern, kompensierte Summen wie die Zielfunktion)."
function _bc_loss(e, loss)
    any(isfinite, e) || return Inf
    k = findfirst(==(loss), _BC_LOSS)
    k === nothing && error(chk_msg("m.bc_loss", loss))
    return SimLev.SLib.backcast_loss(Float64.(collect(e)), k)
end

"Grid-Search-Metriken (R: `.bc_metric_table`): bestes Gitterelement je Metrik (seit 1.7.0 im Kern)."
function _bc_metric_table(err_mat::AbstractMatrix, grid)
    b = SimLev.SLib.backcast_metric_table(err_mat)
    return RVector(Float64[Float64(grid[k]) for k in b]; names = _BC_METRIK)
end

# Problem der Zielfunktion aus gegebenen Modellrenditen r[win] (Basis, ohne spread und drag)
function _bc_rprob(r, win, obs, objective, horizon, loss, hybrid_weight)
    rr = Float64[r[i] for i in win]; z = zeros(length(rr))
    o = objective == "level" ? 1 : objective == "return" ? 2 : 3
    h = horizon === nothing ? 1 : max(1, Int(trunc(horizon)))
    return (nothing, rr, nothing, 1.0, z, z, collect(obs.pos), Float64.(obs.logp), (o, loss, h), Float64(hybrid_weight))
end

"Abweichungsvektor(en) im Fit-Fenster (R: `.bc_errors`; seit 1.7.0 im Kern)."
function _bc_errors(r, win, obs, objective, horizon)
    e = SimLev.SLib.backcast_err(_bc_rprob(r, win, obs, objective, horizon, 1, 0.5), [0.0, 0.0, 1.0])
    objective == "level" && return e.level
    objective == "return" && return e.ret
    return (level = e.level, ret = e.ret)
end

"Zielfunktion (R: `.bc_objective`; seit 1.7.0 im Kern, kompensierte Summen)."
function _bc_objective(r, win, obs, objective, horizon, loss, hybrid_weight)
    l = objective == "hybrid" ? 1 : findfirst(==(loss), _BC_LOSS)
    l === nothing && return _bc_loss(_bc_errors(r, win, obs, objective, horizon), loss)
    return SimLev.SLib.backcast_obj(_bc_rprob(r, win, obs, objective, horizon, l, hybrid_weight), [0.0, 0.0, 1.0], Int[])["value"]
end
