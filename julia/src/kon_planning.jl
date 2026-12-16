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

"Werte und Namen eines numerischen Arguments (Skalar, Vektor, RVector, Dict, Paare)."
function _numvals(x)
    x isa SimLev.RVector && return Any[v for v in x.values], x.names
    x isa AbstractDict && return Any[v for v in values(x)], String[String(string(k)) for k in keys(x)]
    x isa AbstractVector{<:Pair} && return Any[p.second for p in x], String[String(string(p.first)) for p in x]
    x isa NamedTuple && return Any[v for v in values(x)], String[String(k) for k in keys(x)]
    x isa Union{AbstractVector,Tuple} && return Any[v for v in x], nothing
    Any[x], nothing
end
_all_num(a) = all(DA._isnum_el, a)
_as_num(a) = Float64[Float64(e) for e in a]

# ═══════════════════════════════════════════════════════════════════════════
# series_shift_return
# ═══════════════════════════════════════════════════════════════════════════

"""
    series_shift_return(data, columns, target; type = ["returns", "prices"], ppy = nothing)

Historische Renditen auf eine Renditeannahme verschieben.

Historische Mittelwerte sind für die Zukunft oft zu optimistisch (z. B. US-Aktien des 20. Jahrhunderts). Diese
Funktion verschiebt die logarithmierten Renditen jeder Spalte um eine Konstante, so dass die geometrische
Rendite der Historie der Annahme entspricht. Streuung der Log-Renditen, Schiefe, Abhängigkeiten und zeitliche
Muster bleiben unverändert; ein anschließender `bootstrap()` zieht dann Pfade, deren geometrische
Rendite im Mittel der Annahme entspricht (die arithmetische Rendite liegt um einen von der Streuung abhängigen
Betrag höher). Eingabe ist ein Tabelle (RFrame) mit Brutto-Renditen je Zeile oder mit Kursniveaus; zurück
kommt derselbe Tabelle (RFrame) mit verschobenen Spalten.

# Argumente
- `data`: Tabelle (RFrame) mit den Spalten aus `columns`; die Spalte `date` (Klasse Date oder in Date
  umwandelbar) wird für den Standardwert von `ppy` und bei `type = "prices"` für die zeitliche Reihenfolge
  gebraucht (Zeilen müssen nicht sortiert sein, die Zeilenreihenfolge des Ergebnisses bleibt erhalten; ohne
  `date` gilt die Zeilenreihenfolge als Zeitfolge). Eine Matrix ist nicht zulässig.
- `columns`: Zeichenvektor mit den Namen der zu verschiebenden Spalten.
- `target`: Geometrische Zielrendite in Prozent p. a. (4 = 4 % p. a.): Skalar (gilt für alle `columns`) oder
  benannter Vektor mit einem Eintrag je Spalte aus `columns` (z. B. `(us = 5, eu = 5)`); fehlt eine Spalte,
  bricht die Funktion ab.
- `type`: Art der Spalten: `"returns"` (Standard; Brutto-Renditen je Zeile, z. B. 1.001 für +0,1 %, wie für
  `bootstrap()`) oder `"prices"` (Kursniveaus; die Verschiebung wird dann als Trend über die Zeilen
  aufmultipliziert).
- `ppy`: Renditen (Zeilen) je Jahr. `nothing` (Standard): bei einem Tabelle (RFrame) mit `date` Anzahl der
  Zeilen minus 1 geteilt durch die Spanne von `date` in Jahren (Tage / 365.25; Zeilen mit fehlenden Werten zählen
  mit), sonst 252.

# Eingaben
Seit 1.6.4 geprüft: `data` nur als Tabelle; `columns` nicht leere Namen von Zahlenspalten; `target` endlich
und > -100; `ppy` eine Zahl > 0.

# Rückgabe
`data` mit angepassten Spalten. Attribut `shift`: benannter Vektor der angewendeten Verschiebung je Spalte in
Prozent p. a. (geometrisch; negativ = Rendite abgesenkt). Fehlende Werte werden bei der Mittelwertbildung
ignoriert.

# Beispiel
```julia
using SimLev, Dates, Random
d = RFrame("date" => Date(2000, 1, 1) .+ Day.(0:3649), "us" => exp.(3e-4 .+ 0.01 .* randn(MersenneTwister(1), 3650)))
d2 = series_shift_return(d, "us", 4)
println(prod(d2["us"])^(365.25 / 3650) - 1)   # etwa 0.04 = 4 % p. a.
```
"""
function series_shift_return(data, columns, target; type = ["returns", "prices"], ppy = nothing)
    fn = "series_shift_return"
    type = SimLev._e3_match_arg(type, ["returns", "prices"], fn, "type")
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Tabelle, Spaltennamen, Zahlenspalten, target endlich > -100,
    # ppy > 0
    SimLev.chk_df(data, fn, "data")
    data = DA._as_frame(SimLev.as_rframe(data))
    columns = W._e3_names(columns, fn, "columns")
    nms = names(data)
    miss = [c for c in unique(columns) if !(c in nms)]
    isempty(miss) || SimLev.chk_stop("spalten", fn, join(["'$m'" for m in miss], ", "))
    for k in columns
        W._e3_numcol(data[k], k, fn)
    end
    W._e3_datecol(data, fn)
    tv, tn = _numvals(target)
    (_all_num(tv) && !any(isnan, _as_num(tv))) || SimLev.chk_stop("ut2.target_zahlen", "series_shift_return")
    tvf = _as_num(tv)
    all(v -> isfinite(v) && v > -100, tvf) ||
        SimLev.chk_stop("e3.werte_bereich", fn, "target", SimLev.chk_range_text(-100, nothing, true))
    ppy = SimLev.chk_num1(ppy, fn, "ppy"; lo = 0, lo_open = true, null_ok = true)
    tg = Dict{String,Float64}()
    if length(tvf) == 1 && tn === nothing
        for c in columns
            tg[c] = tvf[1]
        end
    elseif tn === nothing || any(c -> !(c in tn), columns)
        lst = tn === nothing ? columns : [c for c in columns if !(c in tn)]
        SimLev.chk_stop("rs.target_spalten", fn, join(lst, ", "))
    else
        for (k, v) in zip(tn, tvf)
            haskey(tg, k) || (tg[k] = v)
        end
    end
    n = SimLev.nrow(data)
    dd = "date" in nms ? DA._to_date_days(data["date"], "series_shift_return: data\$date") : nothing
    # seit 1.7.0 order() im Kern (kon_order_stable)
    o = collect(1:n)
    if dd !== nothing
        dv = Float64[Float64(v) for v in dd]; ov = Vector{Float64}(undef, n)
        SimLev.CAbi.check(SimLev.SLib.simlev_c_kon_order_stable(dv, length(dv), ov, length(ov)))
        o = Int[Int(v) for v in ov]
    end
    if type == "prices" && dd !== nothing
        keys_ = [isnan(v) ? :NA : v for v in dd]
        length(unique(keys_)) < length(keys_) &&
            SimLev.chk_stop("rs.preise_doppelt", fn)
    end
    # seit 1.6.5: Werte > 0, bei Renditen Median >= 0.5, mindestens 2 Kurse bzw. eine Datumsspanne > 0
    for k in columns
        v = filter(!isnan, DA._f64(DA._as_numeric_col(data[k])))
        any(<=(0), v) && SimLev.chk_stop("b1.ssr_werte", fn, k, SimLev.chk_msg(type == "returns" ? "b1.ssr_brutto" : "b1.ssr_kurse"))
        type == "returns" && !isempty(v) && SimLev.r_median(v) < 0.5 &&
            SimLev.chk_stop("b1.ssr_median", fn, k, SimLev.chk_msg("b1.ssr_brutto"))
        type == "prices" && length(v) < 2 && SimLev.chk_stop("b1.ssr_kurz", fn)
    end
    span = nothing
    if dd !== nothing
        okd = filter(!isnan, dd)
        span = isempty(okd) ? NaN : maximum(okd) - minimum(okd)
    end
    ppy === nothing && dd !== nothing && !(span > 0) && SimLev.chk_stop("b1.ssr_kurz", fn)
    # seit 1.6.5: n - 1 Abstände auch bei Renditen (bis 1.6.4 n Renditen auf n - 1 Abstände)
    # seit 1.7.0: ppy im Kern (sl_kal_ppy, (n - 1) / Spanne der vorhandenen Daten in Jahren)
    if ppy === nothing
        ppy = dd !== nothing ? SimLev.SLib.kal_ppy(Vector{Float64}(dd), nothing, 3) : 252.0
    end
    ppy = Float64(ppy)
    out = copy(data)
    ucol = unique(columns)
    shift = Dict{String,Float64}()
    for k in columns
        # seit 1.7.0 im Kern (core/slc_gre_ret.cpp, sl_ret_shift): mittlere Log-Rendite (Renditen: Mittel der
        # Logarithmen; Kurse seit 1.6.5 aus erstem und letztem vorhandenen Kurs in Zeitfolge über ihren Abstand),
        # Verschiebung je Zeile bzw. als Trend nach Zeitfolge, shift = 100 expm1(delta ppy)
        v = Vector{Float64}(DA._f64(DA._as_numeric_col(data[k])))
        out[k], shift[k] = SimLev.SLib.ret_shift(v, type == "returns" ? 0 : 1, type == "prices" ? o : nothing, tg[k], ppy)
    end
    SimLev.attrs(out)["shift"] = SimLev.RVector(Float64[shift[k] for k in ucol]; names = ucol)
    out
end
