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

_report_items(rep) = rep === nothing ? Any[] : rep isa AbstractDict ? collect(values(rep)) : rep isa NamedTuple ? collect(values(rep)) :
                     rep isa AbstractVector ? collect(rep) : Any[]

"""
    result_index(x; base = 100)

Zeitgewichteter Wertindex eines Simulationsergebnisses.

Bildet aus einem `SimLevResult` den um Ein- und Auszahlungen bereinigten Wertindex (Basis der TTWROR). Damit
lässt sich jedes gespeicherte Ergebnis von `simulation()` als Renditequelle für `withdrawal_simulation()`
verwenden. Verwendet wird der von `simulation()` gespeicherte Index `twr_index`: an Tagen ohne Zahlung I_t =
I_t-1 W_t / W_t-1; an Tagen mit Zahlung wird der Vortagesbestand zum Schlusskurs vor der Zahlung bewertet
(siehe `simulation()`, Abschnitt Kennzahlen), sodass die Zahlung die Rendite nicht verzerrt. W_t ist der
Depotwert. Für ältere Ergebnisse ohne `twr_index` gilt I_t = I_t-1 (W_t - F_t) / W_t-1 mit F_t = Summe der
Ein- und Auszahlungen aller Assets am Tag t; nicht endliche Tagesfaktoren (z. B. bei Depotwert 0) werden dabei
als 1 gesetzt.

# Argumente
- `x`: Objekt der Klasse `SimLevResult` (Ergebnis von `simulation()`).
- `base`: Startwert des Index (einzelne endliche Zahl > 0, Standard 100).

# Eingaben
Seit 1.6.4 geprüft: `base` ist eine einzelne endliche Zahl > 0.

# Rückgabe
Tabelle (RFrame) mit einer Zeile je Simulationstag und den Spalten `date` (Date), `value` (Index, beginnt bei
`base`), `worth` (Depotwert) und `flows` (Summe der Ein-/Auszahlungen je Tag, Geldbetrag).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 400
d = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:n-1))
d["ETF"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
res = simulation(d, create_strategy(ETF = asset_config("etf")); dca = dca_plan(100, 1))
println(result_index(res))
```
"""
function result_index(x; base = 100)
    x = SimLev.as_rframe(x)
    _is_result(x) || SimLev.chk_stop("klasse", "result_index", "x", "simulation()")
    base = chk_num1(base, "result_index", "base"; lo = 0, lo_open = true)   # Startwert des Index (seit 1.6.4 geprüft)
    w = _dvec(_get(x, "worth")); n = length(w)
    # seit 1.6.5: ein Tag mit mehreren Assets ergibt die Summe der Zahlungen (bis 1.6.4 Rohfehler)
    fls = Vector{Float64}[_dvec(_get(a, "flows")) for a in _report_items(_get(x, "report"))]
    twr = _get(x, "twr_index")
    tw = twr !== nothing && _len(twr) == n ? _dvec(twr) : Float64[]
    # seit 1.7.0 im Kern (aus_twr): Summe der Zahlungen je Tag (long double wie R), Index der Engine bzw. bei
    # älteren Ergebnissen ohne twr_index Zahlung zum Tagesende, base * Index
    F = isempty(fls) ? Float64[] : reduce(vcat, fls)
    xtw = Vector{Float64}(vcat(w, F, tw))
    o = Vector{Float64}(undef, 2n)
    SimLev.CAbi.check(SimLev.SLib.simlev_c_aus_twr(xtw, length(xtw), Float64(n), Float64(length(fls)), Float64(length(tw)), 0.0,
                                                   Float64(base), o, length(o)))
    idx = o[1:n]; fl = o[n+1:2n]
    dts = _get(x, "dates")
    dts = eltype(dts) <: Integer ? [Date(1970, 1, 1) + Day(d) for d in dts] : _todate(dts, "dates")
    return RFrame("date" => dts, "value" => idx, "worth" => w, "flows" => fl)
end
