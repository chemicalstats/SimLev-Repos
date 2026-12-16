# Planning – Gegenstück zu r/R/pla_planning.R und python/simlev/_pla_planning.py
#
#   series_shift_return()  verschiebt historische Renditen auf eine eigene
#                          Renditeannahme (Streuung, Abhängigkeiten und
#                          Verlaufsmuster bleiben erhalten)
#   bootstrap_pooled()     stationärer Block-Bootstrap über mehrere Länder
#                          (Anarkulova, Cederburg & O'Doherty 2022)
#   portfolio_returns()    Periodenrenditen von Kandidaten-Portfolios
#   planning_goal()        dynamische Programmierung für Zielwahrscheinlich-
#                          keiten (Das, Ostrov, Radhakrishnan & Srivastav 2020)

# ═══════════════════════════════════════════════════════════════════════════
# portfolio_returns
# ═══════════════════════════════════════════════════════════════════════════

"""
    portfolio_returns(data, candidates; frequency = ["year", "quarter", "month"])

Periodenrenditen von Kandidaten-Portfolios (feste Gewichte, Rebalancing je Periode).

Berechnet aus Kursreihen die Brutto-Periodenrenditen mehrerer Kandidaten-Portfolios mit festen Gewichten
(Rebalancing auf die Gewichte zu Beginn jeder Periode). Eingabe ist ein Tabelle (RFrame) mit Spalte `date`
(Klasse Date) und Kursspalten (Niveaus, keine Renditen); Periodenwerte sind die Kurse am letzten Datum jeder
Kalenderperiode (fehlende Kurse werden fortgeschrieben, eine unvollständige letzte Periode zählt mit). Das
Ergebnis dient als Szenario-Stichprobe für `planning_goal()`.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` und allen in `candidates` genannten Kursspalten (Niveaus).
- `candidates`: Liste von benannten Gewichtsvektoren (Namen = Kursspalten; je Kandidat auf Summe 1 normiert),
  z. B. aus `lapply(seq(0, 1, 0.1), function(a) (aktien = a, anleihen = 1 - a))`. Die Listennamen werden
  Spaltennamen des Ergebnisses; ohne Namen `"P1"`, `"P2"`, ...
- `frequency`: Periodenlänge und Rebalancing-Rhythmus: `"year"` (Standard), `"quarter"` oder `"month"`.

# Eingaben
Seit 1.6.4 geprüft: `data` nur als Tabelle mit aufsteigender Spalte `date` ohne NA; `candidates` nicht leer,
je Kandidat benannte Gewichte (Namen = Zahlenspalten), endlich mit Summe > 0 (einzelne negative Gewichte
erlaubt).

# Rückgabe
Numerische Matrix Perioden x Kandidaten mit Brutto-Renditen (z. B. 1.05 = +5 %); nur Perioden, in denen alle
beteiligten Kursspalten Werte haben.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 3650
d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["anleihen"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.002 .* randn(rng, n))
cand = RList("a20" => RList("aktien" => 0.2, "anleihen" => 0.8), "a60" => RList("aktien" => 0.6, "anleihen" => 0.4))
println(size(portfolio_returns(d, cand)))
```
"""
function portfolio_returns(data, candidates; frequency = ["year", "quarter", "month"])
    _dict_warn(candidates, "portfolio_returns", "candidates")   # seit 1.6.5
    fn = "portfolio_returns"
    frequency = SimLev._e3_match_arg(frequency, ["year", "quarter", "month"], fn, "frequency")
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Tabelle; Kandidaten als benannte Gewichtsvektoren mit endlichen
    # Werten und positiver Summe (einzelne negative Gewichte bleiben erlaubt); Spalten vorhanden und numerisch
    SimLev.chk_df(data, fn, "data")
    data = SimLev.as_rframe(data)
    cn, cands = DA._is_listlike(candidates) ? DA._list_items(candidates) : (nothing, Any[])
    cn === nothing && (cn = ["P$i" for i in eachindex(cands)])
    ws = Tuple{Vector{String},Vector{Float64}}[]
    for w in cands
        wv, wn = _numvals(w)
        if wn === nothing || isempty(wv) || !_all_num(wv) || !all(k -> !isempty(k), wn)
            empty!(ws)
            break
        end
        push!(ws, (wn, _as_num(wv)))
    end
    isempty(ws) && SimLev.chk_stop("e3.kandidaten", fn)
    for ((wn, wv), cnm) in zip(ws, cn)
        (all(isfinite, wv) && SimLev.r_sum(wv) > 0) || SimLev.chk_stop("e3.kandidat_summe", fn, cnm)
    end
    a = unique(vcat([wn for (wn, _) in ws]...))
    SimLev.chk_cols(data, vcat("date", a), fn)
    for k in a
        W._e3_numcol(data[k], k, fn)
    end
    W._e3_datecol(data, fn)
    G = _period_gross(data, a, frequency, fn)
    # seit 1.7.0 im Kern (sl_ret_portfolio): je Kandidat G[, names(w)] %m% (w / sum(w))
    M = SimLev.SLib.ret_portfolio(Matrix{Float64}(G.data), Int64[length(wn) for (wn, _) in ws],
                                  Cint[findfirst(==(k), a) for (wn, _) in ws for k in wn],
                                  Float64[x for (_, wv) in ws for x in wv])
    SimLev.NamedMat(M; colnames = cn)
end
