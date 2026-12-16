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

const RList = SimLev.RList
const RFrame = SimLev.RFrame
const RVector = SimLev.RVector
const NamedMat = SimLev.NamedMat

# Gemeinsame Hilfen aus Bootstrap
const B = SimLev.Bootstrap

import ..Bootstrap: _stop, _warn, _message, _sp, _keep_count, _fmt1, _fmtstrs, _round0, _isnum, _numvec, _num1, _f1,
                    _dvec, _ivec, _mat, _matro, _get, _names, _len, _rval, _rsum,
                    _median, _quantile7, _weighted_mean, _wquantile,
                    _todate, _days, _is_boot_result, _is_study, _is_result, _deparse,
                    _quiet, _no_messages, _aux_type_of, _cfg_list, _as_numeric_col, _istrue

# --- Eingabeprüfung Entnahme und Planung (seit 1.6.4; Hilfen in ipr_pruefen.jl) ----------------------------
using ..SimLev: chk_bool1, chk_date1, chk_df, chk_msg, chk_name1, chk_num1, chk_scalar, chk_stop

"Spalte `date` (Tage seit 1970) aufsteigend und ohne NA (R `.e3_dates_sorted`)."
function _e3_dates_sorted(d, fn, land = nothing)
    bad = any(isnan, d) || any(i -> d[i] < d[i-1], 2:length(d))
    if bad
        land === nothing && chk_stop("e3.datum", fn)
        chk_stop("e3.datum_land", fn, land)
    end
    return d
end
