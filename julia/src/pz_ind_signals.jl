# julia/src/pz_ind_signals.jl – Prüfzugang IND im Modul Signals: Einheiten, die nur die Tests erreichen (aus ind_signals.jl).

"Rollierender Mittelwert (Fenster `n` inkl. aktueller Zeile; NA bei fehlendem Wert im Fenster)."
_roll_mean(x, n) = SC.roll_mean_core(DP._as_numeric(x), _asint(n))

"Rollierende Varianz (Populationsform, Zwei-Pass)."
_roll_var(x, n) = (v = DP._as_numeric(x); SC.roll_cov_core(v, v, _asint(n)))

"Rollierende Kovarianz (Populationsform, Zwei-Pass)."
_roll_cov(x, y, n) = SC.roll_cov_core(DP._as_numeric(x), DP._as_numeric(y), _asint(n))

# seit 1.6.5: führende NA werden übersprungen (Start mit dem SMA der ersten n vorhandenen Werte); seit 1.7.0 im Kern
# (ind_sig_ema)
function _ema(x, n)
    x = DP._as_numeric(x)
    xv = Float64[Float64(v) for v in x]; out = Vector{Float64}(undef, length(x))
    SimLev.CAbi.check(SimLev.SLib.simlev_c_ind_sig_ema(xv, length(xv), Float64(_asint(n)), 1.0, out, length(out)))
    return out
end

_lglvec(v) = v isa AbstractVector ? v : [v]

"""
    _sig_out(buy, sell, lag = 0)

Signale um `lag` Zeilen verzögern und NA durch `false` ersetzen.
"""
function _sig_out(buy, sell, lag = 0)
    # seit 1.6.4: lag >= Länge ergibt nur false; seit 1.7.0 im Kern (sl_sig_run)
    tf(v) = Bool[!(e === missing || e === nothing || (e isa AbstractFloat && isnan(e))) && Bool(e) for e in _lglvec(v)]
    b, s = SimLev.SLib.sig_run(nothing, tf(buy), tf(sell), max(_asint(lag), 0))
    return RList("buy" => b, "sell" => s)
end
