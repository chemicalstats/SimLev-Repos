# julia/src/pz_sim.jl – Prüfzugang SIM im Modul SimLev: Einheiten, die nur die Tests erreichen (aus sim_simulation.jl, sim_tax_tariff.jl).

"""Schiefe und Kurtosis im Kern (seit 1.7.0: gnu_moments, `sl_num_moments` in core/slc_gnu_num.h, dieselbe Rechnung
wie die Auswertung von simulation() und result_analysis(), seit 1.7.0 auch deren Rauschschwelle: eine Streuung im
Rundungsrauschen gilt als 0) -> (Schiefe, Kurtosis, NA-Merker je)."""
function _skew_kurt(x::AbstractVector, na_rm::Bool, excess::Bool)
    xv = collect(Float64, x); out = Vector{Float64}(undef, 4)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_gnu_moments(xv, length(xv), na_rm ? 1.0 : 0.0, excess ? 1.0 : 0.0, 1.0,
                                                         out, length(out)))
    return out
end

"Stichproben-Schiefe wie `calculate_skewness(x, na.rm = TRUE)`."
function calculate_skewness(x::AbstractVector; na_rm::Bool = true)
    o = _skew_kurt(x, na_rm, true)
    return o[3] != 0 ? NA : o[1]
end

"Stichproben-Kurtosis wie `calculate_kurtosis(x, na.rm = TRUE, excess = TRUE)`."
function calculate_kurtosis(x::AbstractVector; na_rm::Bool = true, excess::Bool = true)
    o = _skew_kurt(x, na_rm, excess)
    return o[4] != 0 ? NA : o[2]
end

"x nach § 32a EStG in der Tarifwährung (R `.tariff_x`; seit 1.7.0 im Tarifkern)."
_tariff_x(t, zve) = _tariff_kern(t, zve, 4)[1]

"Tarifliche Einkommensteuer in EUR (R `.tariff_income_tax`; seit 1.7.0 im Tarifkern `core/slk_sim_tariff.h`)."
_tariff_income_tax(t, zve) = _tariff_kern(t, zve, 1)[1]

"Solidaritätszuschlag in EUR (R `.tariff_soli`; seit 1.7.0 im Tarifkern)."
_tariff_soli(t, est) = _tariff_kern(t, est, 2)[1]

"Grenzsteuersatz in Prozent (R `.tariff_marginal`; seit 1.7.0 im Tarifkern)."
_tariff_marginal(t, zve) = _tariff_kern(t, zve, 5)[1]
