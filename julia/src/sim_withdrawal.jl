# Withdrawal – Gegenstück zu r/R/ent_withdrawal.R und python/simlev/_ent_withdrawal.py
#
# Entnahme-Simulationen (Ruhestand / Decumulation):
#   withdrawal_rule        Regel-Objekt (14 Regeln)
#   withdrawal_cohorts     historische rollierende Kohorten (Bengen/Trinity)
#   withdrawal_paths       Periodenrenditen aus Bootstrap-Pfaden, Ergebnislisten oder Studien
#   result_index           zeitgewichteter Wertindex eines Simulationsergebnisses
#   withdrawal_simulation  schneller Kern über viele Pfade, optional mit Steuern
#   withdrawal_perfect_rate, withdrawal_max_rate, withdrawal_horizon
#
# PROZENT-KONVENTION: rate, ceiling, floor, cut, raise, exp_return usw. in
# Prozent (rate = 4 bedeutet 4 % p. a.), wie im restlichen Paket.

"Tarifparameter für den Kern (R: `.wd_tariff_par`, `core/slk_sim_tariff.h`)."
function _wd_tariff_par(tt, church_k::Float64, use_gp)
    z = tt["zones"]; so = tt["soli"]
    out = Float64[use_gp === true ? 1.0 : 0.0, church_k, _wd_rv(13, Float64[], [church_k], 1)[1], Float64(so["freigrenze"]),
                  Float64(so["satz"]), Float64(so["milderung"]), Float64(length(z["ab"]))]
    for c in ("ab", "bezug", "teiler", "a", "b", "c")
        append!(out, Float64[Float64(v) for v in z[c]])
    end
    append!(out, SimLev._tariff_par_ext(tt))   # seit 1.6.6: Tarifwährung und Tabellenstufen (vier Werte mehr)
    return out
end

"Rechnungen der Entnahme im Kern (seit 1.7.0; `research_vec` op 57, Arten in `core/slk_iba_verteiler.h`)."
_wd_rv(art, x, par, nout) = SimLev.SignalsCore.research_vec(57, Float64[Float64(v) for v in x],
                                                            Float64[Float64(art); Float64[Float64(v) for v in par]], nout)
