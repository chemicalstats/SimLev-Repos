# julia/src/pz_ent_withdrawal.jl – Prüfzugang ENT im Modul Withdrawal: Einheiten, die nur die Tests erreichen (aus ent_withdrawal.jl).

"Letzte Zeile je Kalenderperiode (1-basiert), R: `.period_ends` (seit 1.7.0 im Kern `sl_kal_period_last`)."
_period_ends(dates, frequency) = SimLev.SLib.kal_period_last(Float64[_days(x) for x in _todate(dates, "dates")],
                                                           frequency in ("year", "quarter") ? frequency : "month")
