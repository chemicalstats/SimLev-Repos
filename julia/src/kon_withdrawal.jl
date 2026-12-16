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

"Datumsspalte kein Faktor (R `.e3_datecol`)."
function _e3_datecol(@nospecialize(data), fn)
    data isa RFrame && "date" in names(data) && data["date"] isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", fn, "date")
    return data
end

"""Zahlenspalte (kein Faktor, kein Text, kein Datum); eine Spalte nur aus NA gilt als Zahlenspalte (
R `.e3_numcol`). `v` ist die Spalte."""
function _e3_numcol(@nospecialize(v), col, fn)
    v isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", fn, col)
    k, a = SimLev._column(v)
    (k == :numeric || all(z -> z === missing || (z isa AbstractFloat && isnan(z)), a)) ||
        chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    return nothing
end

"Vektor nicht leerer Namen (Spalten), mindestens einer; Ergebnis als `Vector{String}` (R `.e3_names`)."
function _e3_names(@nospecialize(x), fn, arg)
    SimLev.chk_nofactor(x, fn, arg)
    v = x isa AbstractString ? Any[x] : x isa Union{AbstractVector,Tuple} ? Any[e for e in x] : nothing
    (v === nothing || isempty(v) || !all(c -> c isa AbstractString && !isempty(c), v)) && chk_stop("e3.namen", fn, arg)
    return String[String(c) for c in v]
end
