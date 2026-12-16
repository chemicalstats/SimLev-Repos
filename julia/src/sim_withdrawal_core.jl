# WithdrawalCore – .wd_simulate aus core/slk_ent_withdrawal.h: geteilter C++-Kern wie in R und Python über
# die C-ABI-Hülle core/cabi_*.cpp (CAbi). Der frühere Julia-Port (rule_amount, pmt_due,
# FIFO-Steuer) ist seit 1.2.0 entfallen. Seit 1.5.0 auch die Auswertung je Pfad (wd_metrics, wd_pwr,
# wd_tariff_compact). Gegenstück zu python/simlev/_ent_withdrawal_core.py.

"""Zugang zum Tarifkern (seit 1.7.0; R `.wd_tariff_check`): mode 1 ESt, 2 Soli, 4 x nach § 32a, 5 Grenzsteuersatz je
Wert; 6 Beispielwerte (Matrix n x 4: ESt, Soli, Durchschnitt, Grenzsatz); 3 Jahresabschluss (x n x 5, Ergebnis n x 25)."""
function wd_tariff_check(par::Vector{Float64}, x, mode::Integer)
    xm = x isa AbstractMatrix ? Matrix{Float64}(x) : Float64[Float64(z) for z in (x isa Number ? [x] : x)]
    n = mode == 3 ? size(xm, 1) : length(xm)
    out = mode == 3 ? Matrix{Float64}(undef, n, 25) : mode == 6 ? Matrix{Float64}(undef, n, 4) : Vector{Float64}(undef, n)
    CAbi.check(SimLev.SLib.simlev_c_wd_tariff_check(par, length(par), xm, length(xm), n, Int64(mode), out, length(out)))
    return out
end
